import AppKit

/// "Copy Passage…": a few blocks either side of the one the reader right-clicked,
/// formatted as rich text so a single drag can cross paragraphs. It is built from
/// the same parsed blocks as the reader, so the words match what is on screen.
nonisolated enum PassageCopy {
    /// How many top-level blocks to include on each side of the chosen block.
    static let radius = 10

    /// The block indices to include around `index`, clamped to the document.
    static func range(around index: Int, count: Int, radius: Int = PassageCopy.radius) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let centre = min(max(index, 0), count - 1)
        return max(0, centre - radius)..<min(count, centre + radius + 1)
    }

    @MainActor
    static func attributedString(for blocks: [MarkdownBlock], textScale: Double) -> NSAttributedString {
        let builder = PassageBuilder(scale: CGFloat(textScale))
        builder.emitAll(blocks, indent: 0, color: .labelColor)
        return builder.result
    }}

/// Turns blocks into one `NSAttributedString`, one paragraph per block line.
/// Sizes follow the reader's metrics; layout is simplified where a copied
/// passage doesn't need the on-screen treatment (no card around code, no bar
/// beside quotes).
@MainActor
private final class PassageBuilder {
    private static let headingSizes: [CGFloat] = [0, 36, 28, 22, 19, 17, 14]

    let scale: CGFloat
    let result = NSMutableAttributedString()

    init(scale: CGFloat) {
        self.scale = scale
    }

    func emitAll(_ blocks: [MarkdownBlock], indent: CGFloat, color: NSColor) {
        for block in blocks {
            emit(block, indent: indent, color: color)
        }
    }

    private func emit(_ block: MarkdownBlock, indent: CGFloat, color: NSColor) {
        switch block {
        case .heading(let level, let text):
            let index = min(max(level, 1), 6)
            let font = serif(Self.headingSizes[index] * scale, weight: index <= 2 ? .bold : .semibold)
            append(
                inline(text, font: font, color: color),
                indent: indent,
                before: result.length == 0 ? 0 : (index <= 2 ? 24 : 16) * scale,
                after: 8 * scale
            )

        case .paragraph(let text):
            append(inline(text, font: bodyFont, color: color), indent: indent, after: 14 * scale, lineSpacing: 4 * scale)

        case .codeBlock(_, let code):
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 14 * scale, weight: .regular),
                .foregroundColor: color,
                .backgroundColor: NSColor.labelColor.withAlphaComponent(0.06),
            ]
            append(
                NSAttributedString(string: code, attributes: attributes),
                indent: indent + 12 * scale,
                after: 14 * scale,
                lineSpacing: 2 * scale
            )

        case .blockquote(let inner):
            emitAll(inner, indent: indent + 18 * scale, color: .secondaryLabelColor)

        case .list(let list):
            for (index, item) in list.items.enumerated() {
                let textIndent = indent + 24 * scale
                let line = NSMutableAttributedString(
                    string: Self.marker(for: item, in: list, at: index) + "\t",
                    attributes: [.font: bodyFont, .foregroundColor: color]
                )
                line.append(inline(item.text, font: bodyFont, color: color))
                append(
                    line,
                    indent: textIndent,
                    firstLineIndent: indent,
                    after: 8 * scale,
                    lineSpacing: 4 * scale,
                    tabStop: textIndent
                )
                emitAll(item.children, indent: textIndent, color: color)
            }

        case .image(_, let alt, _, _):
            let text = alt.isEmpty ? "[Image]" : "[Image: \(alt)]"
            append(
                NSAttributedString(string: text, attributes: [.font: bodyFont, .foregroundColor: NSColor.secondaryLabelColor]),
                indent: indent,
                after: 14 * scale
            )

        case .table(let headers, _, let rows):
            // Cells are tab-separated, so a pasted table lands in a spreadsheet
            // with one cell per column.
            let headerFont = serif(16 * scale, weight: .semibold)
            let cellFont = serif(16 * scale)
            if !headers.isEmpty {
                append(
                    joined(headers.map { inline($0, font: headerFont, color: color) }),
                    indent: indent,
                    after: 4 * scale
                )
            }
            for (index, row) in rows.enumerated() {
                let isLast = index == rows.count - 1
                append(
                    joined(row.map { inline($0, font: cellFont, color: color) }),
                    indent: indent,
                    after: isLast ? 14 * scale : 4 * scale
                )
            }

        case .divider:
            append(NSAttributedString(string: ""), indent: indent, after: 14 * scale)
        }
    }

    private static func marker(for item: ListItem, in list: MarkdownList, at index: Int) -> String {
        if let task = item.task {
            return task == .done ? "☑" : "☐"
        }
        return list.ordered ? "\(list.start + index)." : "•"
    }

    private var bodyFont: NSFont {
        serif(17 * scale)
    }

    private func serif(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    /// Inline Markdown as styled text. Bold, italics, code and web links are
    /// kept; other link targets (relative paths) are shown as plain text.
    private func inline(_ source: String, font: NSFont, color: NSColor) -> NSMutableAttributedString {
        let output = NSMutableAttributedString()
        let attributed = InlineMarkdown.attributed(source)
        for run in attributed.runs {
            let piece = String(attributed[run.range].characters)
            let intent = run.inlinePresentationIntent
            var runFont = font
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if intent?.contains(.code) == true {
                runFont = NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
                attributes[.backgroundColor] = NSColor.labelColor.withAlphaComponent(0.08)
            } else {
                if intent?.contains(.stronglyEmphasized) == true {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask)
                }
                if intent?.contains(.emphasized) == true {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask)
                }
            }
            attributes[.font] = runFont
            if let link = run.link, ["http", "https", "mailto"].contains(link.scheme?.lowercased() ?? "") {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            output.append(NSAttributedString(string: piece, attributes: attributes))
        }
        return output
    }

    private func joined(_ parts: [NSAttributedString]) -> NSMutableAttributedString {
        let output = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            if index > 0 {
                output.append(NSAttributedString(string: "\t"))
            }
            output.append(part)
        }
        return output
    }

    /// Adds `text` as one paragraph (with its trailing newline) carrying the
    /// given indents and spacing.
    private func append(
        _ text: NSAttributedString,
        indent: CGFloat,
        firstLineIndent: CGFloat? = nil,
        before: CGFloat = 0,
        after: CGFloat = 0,
        lineSpacing: CGFloat = 0,
        tabStop: CGFloat? = nil
    ) {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = firstLineIndent ?? indent
        style.headIndent = indent
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        style.lineSpacing = lineSpacing
        if let tabStop {
            style.tabStops = [NSTextTab(textAlignment: .left, location: tabStop)]
        }
        let line = NSMutableAttributedString(attributedString: text)
        line.append(NSAttributedString(string: "\n"))
        line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
        result.append(line)
    }
}
