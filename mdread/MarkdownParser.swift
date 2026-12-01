import Foundation

nonisolated struct MarkdownParser {
    private let lines: [String]
    private var idx: Int = 0

    private init(_ source: String) {
        self.lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        var parser = MarkdownParser(source)
        return parser.parseBlocks()
    }

    private mutating func parseBlocks() -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                idx += 1
                continue
            }
            // Four+ columns of indent starts an indented code block. (A line
            // indented under a paragraph or list item never gets here — those
            // consume it first — so it can't interrupt them.)
            if leadingIndent(of: line) >= 4 {
                blocks.append(consumeIndentedCodeBlock())
                continue
            }
            if isHorizontalRule(trimmed) {
                blocks.append(.divider)
                idx += 1
                continue
            }
            if let heading = matchHeading(trimmed) {
                // An empty heading ("#" on its own line) has nothing to show.
                if case .heading(_, let text) = heading, text.isEmpty {
                    idx += 1
                    continue
                }
                blocks.append(heading)
                idx += 1
                continue
            }
            if let code = consumeFencedCodeBlock() {
                blocks.append(code)
                continue
            }
            if let htmlBlocks = consumeHTMLBlock() {
                blocks.append(contentsOf: htmlBlocks)
                continue
            }
            if let quote = consumeBlockquote() {
                blocks.append(quote)
                continue
            }
            if let table = consumeTable() {
                blocks.append(table)
                continue
            }
            if let list = consumeList() {
                blocks.append(list)
                continue
            }
            blocks.append(contentsOf: consumeParagraph())
        }
        return blocks
    }

    // MARK: - Block matchers

    private func isHorizontalRule(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        for marker: Character in ["-", "*", "_"] {
            let stripped = trimmed.filter { !$0.isWhitespace }
            if stripped.count >= 3, stripped.allSatisfy({ $0 == marker }) {
                return true
            }
        }
        return false
    }

    private func matchHeading(_ trimmed: String) -> MarkdownBlock? {
        var level = 0
        var iterator = trimmed.makeIterator()
        while let ch = iterator.next(), ch == "#", level < 6 {
            level += 1
        }
        guard level > 0 else { return nil }
        let afterHashes = trimmed.index(trimmed.startIndex, offsetBy: level)
        // Hashes alone ("#", "###") are an empty heading, not text.
        guard afterHashes < trimmed.endIndex else { return .heading(level: level, text: "") }
        let firstAfter = trimmed[afterHashes]
        guard firstAfter == " " || firstAfter == "\t" else { return nil }
        var content = String(trimmed[trimmed.index(after: afterHashes)...])
        // Strip an optional closing sequence (e.g. "## foo ##"). Per CommonMark
        // it must be preceded by whitespace, so "## Why C#" keeps its "#".
        content = content.trimmingCharacters(in: .whitespaces)
        if let lastNonHash = content.lastIndex(where: { $0 != "#" }) {
            let ch = content[lastNonHash]
            if ch == " " || ch == "\t" {
                content = String(content[...lastNonHash])
            }
        } else {
            content = ""
        }
        content = content.trimmingCharacters(in: .whitespaces)
        return .heading(level: level, text: content)
    }

    /// Returns the heading level for a Setext underline (`===` → 1, `---` → 2),
    /// or `nil` when the line is not an underline.
    private func setextUnderlineLevel(_ trimmed: String) -> Int? {
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        if trimmed.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    /// An opening code fence: a run of 3+ backticks or tildes.
    private struct Fence {
        let marker: Character
        let length: Int
        /// Columns the fence is indented by — stripped from each code line.
        let indent: Int
        let info: String
    }

    private func openingFence(_ line: String) -> Fence? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let marker = trimmed.first, marker == "`" || marker == "~" else { return nil }
        let length = trimmed.prefix(while: { $0 == marker }).count
        guard length >= 3 else { return nil }
        let info = trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces)
        // "```foo```" on one line is inline code, not a fence.
        if marker == "`", info.contains("`") { return nil }
        return Fence(marker: marker, length: length, indent: leadingIndent(of: line), info: info)
    }

    /// A closing fence uses the same character, is at least as long as the
    /// opening one, and has nothing else on the line.
    private func isClosingFence(_ line: String, for fence: Fence) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let run = trimmed.prefix(while: { $0 == fence.marker }).count
        return run >= fence.length && run == trimmed.count
    }

    private mutating func consumeFencedCodeBlock() -> MarkdownBlock? {
        guard let fence = openingFence(lines[idx]) else { return nil }
        idx += 1
        var codeLines: [String] = []
        while idx < lines.count {
            let current = lines[idx]
            if isClosingFence(current, for: fence) {
                idx += 1
                break
            }
            codeLines.append(Self.removingIndent(current, upTo: fence.indent))
            idx += 1
        }
        return .codeBlock(language: fence.info.isEmpty ? nil : fence.info,
                          code: codeLines.joined(separator: "\n"))
    }

    /// Drops up to `columns` of leading indentation (tabs count as 4).
    private static func removingIndent(_ line: String, upTo columns: Int) -> String {
        var removed = 0
        var index = line.startIndex
        while index < line.endIndex, removed < columns {
            let ch = line[index]
            if ch == " " { removed += 1 } else if ch == "\t" { removed += 4 } else { break }
            index = line.index(after: index)
        }
        return String(line[index...])
    }

    /// A run of lines indented 4+ columns; blank lines between them belong to
    /// the block, trailing ones don't. One indent level is stripped.
    private mutating func consumeIndentedCodeBlock() -> MarkdownBlock {
        let start = idx
        var codeLines: [String] = []
        var lastCodeLine = start
        var cursor = start
        while cursor < lines.count {
            let line = lines[cursor]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                codeLines.append(Self.removingIndent(line, upTo: 4))
            } else if leadingIndent(of: line) >= 4 {
                codeLines.append(Self.removingIndent(line, upTo: 4))
                lastCodeLine = cursor
            } else {
                break
            }
            cursor += 1
        }
        idx = lastCodeLine + 1
        let kept = codeLines.prefix(lastCodeLine - start + 1)
        return .codeBlock(language: nil, code: kept.joined(separator: "\n"))
    }

    private mutating func consumeBlockquote() -> MarkdownBlock? {
        let line = lines[idx]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(">") else { return nil }

        var quoted: [String] = []
        while idx < lines.count {
            let current = lines[idx]
            let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
            if currentTrimmed.hasPrefix(">") {
                var stripped = currentTrimmed
                stripped.removeFirst()
                if stripped.hasPrefix(" ") { stripped.removeFirst() }
                quoted.append(stripped)
                idx += 1
            } else if currentTrimmed.isEmpty {
                break
            } else if let last = quoted.last,
                      !last.trimmingCharacters(in: .whitespaces).isEmpty,
                      !startsNonParagraphBlock(current) {
                // Lazy continuation: wrapped paragraph text without a ">".
                quoted.append(currentTrimmed)
                idx += 1
            } else {
                // A heading, list, fence, rule or HTML ends the quote.
                break
            }
        }

        let nestedSource = quoted.joined(separator: "\n")
        let nestedBlocks = MarkdownParser.parse(nestedSource)
        return .blockquote(blocks: nestedBlocks)
    }

    /// True when `line` opens a block that can't be lazy paragraph
    /// continuation text (so it ends a blockquote it follows).
    private func startsNonParagraphBlock(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return isHorizontalRule(trimmed)
            || matchHeading(trimmed) != nil
            || openingFence(line) != nil
            || isHTMLBlockStart(line)
            || listMarker(in: line) != nil
    }

    // MARK: - HTML passthrough

    /// True when the line begins an HTML block — a `<tag`, `</tag`, or `<!--`
    /// at the start of the line. Autolinks like `<https://…>` are excluded.
    private func isHTMLBlockStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("<") else { return false }
        if trimmed.hasPrefix("<!--") { return true }

        var rest = trimmed.dropFirst()
        if rest.first == "/" { rest = rest.dropFirst() }
        guard let firstChar = rest.first, firstChar.isLetter else { return false }

        var nameEnd = rest.startIndex
        while nameEnd < rest.endIndex,
              rest[nameEnd].isLetter || rest[nameEnd].isNumber || rest[nameEnd] == "-" {
            nameEnd = rest.index(after: nameEnd)
        }
        guard nameEnd < rest.endIndex else { return true }
        let after = rest[nameEnd]
        return after == ">" || after == "/" || after == " " || after == "\t"
    }

    /// Consumes a run of raw HTML lines (until a blank line) and returns it
    /// with tags stripped. Returns `[]` when the block strips to nothing, or
    /// `nil` when the current line does not begin an HTML block.
    private mutating func consumeHTMLBlock() -> [MarkdownBlock]? {
        guard isHTMLBlockStart(lines[idx]) else { return nil }
        var htmlLines: [String] = []
        while idx < lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces).isEmpty { break }
            htmlLines.append(lines[idx])
            idx += 1
        }
        // Tags are stripped from the text around any <img>, which becomes a
        // real image block (README headers and badges are often HTML).
        return Self.splitImageBlocks(htmlLines.joined(separator: "\n")).compactMap { block in
            guard case .paragraph(let raw) = block else { return block }
            // Entities stay encoded: the text is rendered as Markdown later,
            // which decodes them (decoding here too would do it twice).
            let text = HTMLText.plainText(from: raw, decodeEntities: false)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .paragraph(text: text)
        }
    }

    // MARK: - Tables

    /// True when the line at `index` is a table header followed by a valid
    /// GFM delimiter row with a matching column count.
    private func isTableStart(at index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        guard lines[index].contains("|") else { return false }
        guard let alignments = parseDelimiterRow(lines[index + 1]) else { return false }
        let headers = splitTableRow(lines[index])
        return !headers.isEmpty && headers.count == alignments.count
    }

    private mutating func consumeTable() -> MarkdownBlock? {
        guard isTableStart(at: idx) else { return nil }
        let headers = splitTableRow(lines[idx])
        guard let alignments = parseDelimiterRow(lines[idx + 1]) else { return nil }
        idx += 2

        var rows: [[String]] = []
        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.contains("|") else { break }
            var cells = splitTableRow(lines[idx])
            if cells.count < headers.count {
                cells += Array(repeating: "", count: headers.count - cells.count)
            } else if cells.count > headers.count {
                cells = Array(cells.prefix(headers.count))
            }
            rows.append(cells)
            idx += 1
        }
        return .table(headers: headers, alignments: alignments, rows: rows)
    }

    /// Splits a table row into trimmed cells, honoring `\|` escapes and the
    /// optional leading/trailing pipes.
    private func splitTableRow(_ line: String) -> [String] {
        var content = line.trimmingCharacters(in: .whitespaces)
        if content.hasPrefix("|") {
            content.removeFirst()
        }
        if content.hasSuffix("|"), !content.hasSuffix("\\|") {
            content.removeLast()
        }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in content {
            if escaped {
                if character == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// Parses a GFM delimiter row (`| :--- | :--: | ---: |`) into per-column
    /// alignments, or `nil` when the line is not a delimiter row.
    private func parseDelimiterRow(_ line: String) -> [ColumnAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return nil }
        let allowed: Set<Character> = ["|", ":", "-", " ", "\t"]
        guard trimmed.allSatisfy({ allowed.contains($0) }) else { return nil }

        let cells = splitTableRow(line)
        guard !cells.isEmpty else { return nil }

        var alignments: [ColumnAlignment] = []
        for cell in cells {
            let spec = cell.trimmingCharacters(in: .whitespaces)
            let left = spec.hasPrefix(":")
            let right = spec.hasSuffix(":")
            let dashes = spec.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            switch (left, right) {
            case (true, true): alignments.append(.center)
            case (false, true): alignments.append(.trailing)
            default: alignments.append(.leading)
            }
        }
        return alignments
    }

    // MARK: - Lists

    private struct ListMarker {
        let markerIndent: Int
        /// Column where the item's text begins — content indented at least
        /// this far after a blank line still belongs to the item.
        let contentIndent: Int
        let ordered: Bool
        let number: Int
        let text: String
        let task: TaskState?
    }

    private mutating func consumeList() -> MarkdownBlock? {
        guard let first = listMarker(in: lines[idx]) else { return nil }
        return .list(parseList(at: first.markerIndent))
    }

    /// Parses one list whose item markers sit at `indent` columns, recursing
    /// for any more-indented markers as nested lists. Stops when a line dedents
    /// out of the list or is no longer list content.
    private mutating func parseList(at indent: Int) -> MarkdownList {
        var items: [ListItem] = []
        var ordered = false
        var start = 1
        var sawFirstItem = false
        /// Content column of the most recent item.
        var itemContentIndent = indent + 2
        /// Whether a blank line separates the current line from the previous.
        var afterBlank = false

        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                // Blank lines stay inside the list when it resumes afterwards —
                // with another item, or with content indented under the item.
                if let next = nextNonBlankIndex(after: idx) {
                    if let nextMarker = listMarker(in: lines[next]) {
                        if nextMarker.markerIndent >= indent {
                            idx += 1
                            afterBlank = true
                            continue
                        }
                    } else if !items.isEmpty, leadingIndent(of: lines[next]) >= itemContentIndent {
                        idx += 1
                        afterBlank = true
                        continue
                    }
                }
                break
            }

            guard let marker = listMarker(in: line) else {
                // A non-marker line indented under the list belongs to the item.
                guard leadingIndent(of: line) > indent, var last = items.popLast() else { break }
                if openingFence(line) != nil, let code = consumeFencedCodeBlock() {
                    last.children.append(code)
                } else if afterBlank || !last.children.isEmpty {
                    // A new paragraph inside the item, or more of the one
                    // already following its code block / nested list.
                    if !afterBlank, case .paragraph(let text)? = last.children.last {
                        last.children[last.children.count - 1] = .paragraph(text: text + " " + trimmed)
                    } else {
                        last.children.append(.paragraph(text: trimmed))
                    }
                    idx += 1
                } else {
                    // A wrapped continuation of the item's first line.
                    last.text += last.text.isEmpty ? trimmed : " " + trimmed
                    idx += 1
                }
                items.append(last)
                afterBlank = false
                continue
            }
            afterBlank = false

            if marker.markerIndent < indent {
                break
            }

            if marker.markerIndent > indent {
                // A deeper marker: a nested list belonging to the last item.
                if var last = items.popLast() {
                    last.children.append(.list(parseList(at: marker.markerIndent)))
                    items.append(last)
                    continue
                }
                break
            }

            if !sawFirstItem {
                sawFirstItem = true
                ordered = marker.ordered
                start = marker.number
            } else if marker.ordered != ordered {
                // Switching between bullets and numbers starts a new list.
                break
            }
            items.append(ListItem(text: marker.text, task: marker.task, children: []))
            itemContentIndent = marker.contentIndent
            idx += 1
        }

        return MarkdownList(ordered: ordered, start: start, items: items)
    }

    /// Parses a list-item marker (`-`, `*`, `+`, or `1.` / `1)`) at the start
    /// of `line`, including any `[ ]` / `[x]` task checkbox.
    private func listMarker(in line: String) -> ListMarker? {
        let indent = leadingIndent(of: line)
        var index = line.startIndex
        while index < line.endIndex, line[index] == " " || line[index] == "\t" {
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }

        let ordered: Bool
        let number: Int
        let afterMarker: String.Index

        let first = line[index]
        if first == "-" || first == "*" || first == "+" {
            ordered = false
            number = 1
            afterMarker = line.index(after: index)
        } else if first.isNumber {
            var digits = ""
            var cursor = index
            while cursor < line.endIndex, line[cursor].isNumber, digits.count < 9 {
                digits.append(line[cursor])
                cursor = line.index(after: cursor)
            }
            guard cursor < line.endIndex, line[cursor] == "." || line[cursor] == ")" else {
                return nil
            }
            ordered = true
            number = Int(digits) ?? 1
            afterMarker = line.index(after: cursor)
        } else {
            return nil
        }

        // The marker must be followed by whitespace, unless it is an empty item.
        var contentStart = afterMarker
        if contentStart < line.endIndex {
            guard line[contentStart] == " " || line[contentStart] == "\t" else { return nil }
            while contentStart < line.endIndex,
                  line[contentStart] == " " || line[contentStart] == "\t" {
                contentStart = line.index(after: contentStart)
            }
        }

        // An empty item's content would start one space past the marker.
        let contentIndent = contentStart < line.endIndex
            ? indent + line.distance(from: index, to: contentStart)
            : indent + line.distance(from: index, to: afterMarker) + 1
        var text = String(line[contentStart...]).trimmingCharacters(in: .whitespaces)
        let task = parseTaskPrefix(&text)
        return ListMarker(markerIndent: indent, contentIndent: contentIndent, ordered: ordered,
                          number: number, text: text, task: task)
    }

    /// Detects and strips a leading `[ ]`, `[x]`, or `[X]` task checkbox,
    /// returning its state and removing it from `text`.
    private func parseTaskPrefix(_ text: inout String) -> TaskState? {
        let chars = Array(text)
        guard chars.count >= 3, chars[0] == "[", chars[2] == "]" else { return nil }
        let state: TaskState
        switch chars[1] {
        case " ": state = .open
        case "x", "X": state = .done
        default: return nil
        }
        if chars.count == 3 {
            text = ""
            return state
        }
        guard chars[3] == " " || chars[3] == "\t" else { return nil }
        text = String(chars[4...]).trimmingCharacters(in: .whitespaces)
        return state
    }

    private func leadingIndent(of line: String) -> Int {
        var indent = 0
        for character in line {
            if character == " " {
                indent += 1
            } else if character == "\t" {
                indent += 4
            } else {
                break
            }
        }
        return indent
    }

    private func nextNonBlankIndex(after index: Int) -> Int? {
        var cursor = index + 1
        while cursor < lines.count {
            if !lines[cursor].trimmingCharacters(in: .whitespaces).isEmpty {
                return cursor
            }
            cursor += 1
        }
        return nil
    }

    private mutating func consumeParagraph() -> [MarkdownBlock] {
        var pieces: [String] = []
        while idx < lines.count {
            let current = lines[idx]
            let trimmed = current.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if !pieces.isEmpty, let level = setextUnderlineLevel(trimmed) {
                idx += 1
                return [.heading(level: level, text: pieces.joined(separator: " "))]
            }
            if isHorizontalRule(trimmed) { break }
            if matchHeading(trimmed) != nil { break }
            if openingFence(current) != nil { break }
            if trimmed.hasPrefix(">") { break }
            if isHTMLBlockStart(current) { break }
            if isTableStart(at: idx) { break }
            if listMarker(in: current) != nil { break }
            pieces.append(trimmed)
            idx += 1
        }
        return Self.splitImageBlocks(pieces.joined(separator: " "))
    }

    // MARK: - Inline images

    /// Matches, in order of preference:
    /// - a linked Markdown image `[![alt](src)](link)` (groups 1–3);
    /// - a Markdown image `![alt](src)` (groups 4–5);
    /// - an HTML image wrapped in a link `<a href="…"><img …></a>` (groups 6–8:
    ///   double-quoted href, single-quoted href, the `<img>` tag);
    /// - a bare HTML `<img …>` tag (group 9).
    /// Linked forms come first so their surrounding markup isn't left behind
    /// as stray text.
    private static let imageRegex = try! NSRegularExpression(
        pattern: #"\[!\[([^\]]*)\]\(([^)]*)\)\]\(([^)]*)\)"#
            + #"|!\[([^\]]*)\]\(([^)]*)\)"#
            + #"|<a\s[^>]*?href\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>\s*(<img\b[^>]*>)\s*</a>"#
            + #"|(<img\b[^>]*>)"#,
        options: [.caseInsensitive]
    )

    /// Inline code spans (`` `…` ``), so an image shown *as code* — e.g.
    /// `` `<img src="x">` `` in documentation — isn't turned into a real one.
    private static let codeSpanRegex = try! NSRegularExpression(
        pattern: #"(?<!`)(`+)(?!`)[\s\S]*?(?<!`)\1(?!`)"#
    )

    /// Splits paragraph text into an ordered run of text paragraphs and image
    /// blocks. A paragraph that is solely an image becomes one `.image` block;
    /// an image embedded in prose splits the prose around it.
    private static func splitImageBlocks(_ text: String) -> [MarkdownBlock] {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let codeRanges = text.contains("`")
            ? codeSpanRegex.matches(in: text, range: whole).map(\.range)
            : []
        let matches = imageRegex.matches(in: text, range: whole).filter { match in
            !codeRanges.contains { NSIntersectionRange($0, match.range).length > 0 }
        }
        guard !matches.isEmpty else { return [.paragraph(text: text)] }

        func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }

        var blocks: [MarkdownBlock] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let gap = NSRange(location: cursor, length: match.range.location - cursor)
                appendParagraph(ns.substring(with: gap), to: &blocks)
            }
            cursor = match.range.location + match.range.length

            if let alt = group(match, 1), let dest = group(match, 2) {
                // [![alt](src)](link)
                let (url, title) = parseImageDestination(dest)
                let link = parseImageDestination(group(match, 3) ?? "").url
                blocks.append(.image(url: url, alt: alt, title: title, link: link))
            } else if let alt = group(match, 4), let dest = group(match, 5) {
                // ![alt](src)
                let (url, title) = parseImageDestination(dest)
                blocks.append(.image(url: url, alt: alt, title: title, link: nil))
            } else if let tag = group(match, 8) ?? group(match, 9) {
                // <img …> or <a href><img …></a> — skipped when there is no src.
                guard let src = htmlAttribute("src", in: tag), !src.isEmpty else { continue }
                let link = group(match, 8) != nil
                    ? (group(match, 6) ?? group(match, 7)).map { HTMLText.plainText(from: $0) }
                    : nil
                let title = htmlAttribute("title", in: tag)
                blocks.append(.image(
                    url: src,
                    alt: htmlAttribute("alt", in: tag) ?? "",
                    title: (title?.isEmpty ?? true) ? nil : title,
                    link: link
                ))
            }
        }
        if cursor < ns.length {
            appendParagraph(ns.substring(from: cursor), to: &blocks)
        }
        return blocks.isEmpty ? [.paragraph(text: text)] : blocks
    }

    /// Reads attribute `name` from an HTML tag, double-, single- or
    /// un-quoted, with entities decoded (`&amp;` in URLs).
    private static func htmlAttribute(_ name: String, in tag: String) -> String? {
        let pattern = #"(?<![\w-])"# + name + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length))
        else { return nil }
        for index in 1...3 {
            let range = match.range(at: index)
            if range.location != NSNotFound {
                return HTMLText.plainText(from: (tag as NSString).substring(with: range))
            }
        }
        return nil
    }

    private static func appendParagraph(_ text: String, to blocks: inout [MarkdownBlock]) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        blocks.append(.paragraph(text: trimmed))
    }

    private static func parseImageDestination(_ source: String) -> (url: String, title: String?) {
        let dest = source.trimmingCharacters(in: .whitespaces)
        if let range = dest.range(of: #"\s+["'][^"']*["']$"#, options: .regularExpression) {
            let quoted = dest[range].trimmingCharacters(in: .whitespaces)
            let title = String(quoted.dropFirst().dropLast())
            let url = cleanImageURL(String(dest[dest.startIndex..<range.lowerBound]))
            return (url, title.isEmpty ? nil : title)
        }
        return (cleanImageURL(dest), nil)
    }

    private static func cleanImageURL(_ raw: String) -> String {
        var url = raw.trimmingCharacters(in: .whitespaces)
        if url.hasPrefix("<"), url.hasSuffix(">"), url.count >= 2 {
            url = String(url.dropFirst().dropLast())
        }
        return url
    }

}
