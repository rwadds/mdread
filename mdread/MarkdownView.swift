import AppKit
import SwiftUI

struct MarkdownView: View {
    let blocks: [MarkdownBlock]
    var toc: [TOCEntry] = []
    let textScale: Double
    var baseURL: URL?
    /// Show the "↑ Top" links on headings. Off while the sidebar contents are
    /// visible, since the sidebar already gives a way to navigate.
    var showsTopLinks = true
    /// After a reload: the block to scroll to. The reader stays hidden until
    /// it has, so the page doesn't flash at the top first.
    var restoreBlock: Int?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(FindState.self) private var find
    @Environment(ReaderState.self) private var reader
    /// Top-level blocks currently on screen (so find knows their contents exist).
    @State private var visibleBlocks: Set<Int> = []

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id(Self.topAnchor)
                    if toc.count >= 2 {
                        TableOfContentsView(entries: toc, textScale: textScale, spacing: reader.navigationSpacing) { entry in
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(entry.blockIndex, anchor: .top)
                            }
                        }
                        .padding(.bottom, 40)
                    }
                    ForEach(Array(blocks.enumerated()), id: \.offset) { offset, block in
                        BlockView(block: block, textScale: textScale, baseURL: baseURL, path: [offset])
                            .padding(.top, topSpacing(for: block, isFirst: offset == 0))
                            .id(offset)
                            .overlay {
                                RightClickMenu(items: [
                                    RightClickMenuItem(title: "Copy Passage…") { copyPassage(around: offset) },
                                ])
                            }
                    }
                }
                .scrollTargetLayout()
                .environment(\.scrollToTop, showsTopLinks ? {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(Self.topAnchor, anchor: .top)
                    }
                } : nil)
                .frame(maxWidth: ReaderMetrics.columnMaxWidth, alignment: .leading)
                .padding(.horizontal, ReaderMetrics.horizontalPadding)
                .padding(.vertical, ReaderMetrics.verticalPadding)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.01) { visible in
                visibleBlocks = Set(visible)
                reader.visibleBlocksChanged(firstVisible: visible.min())
            }
            .background(ReaderTheme.background(for: colorScheme))
            .environment(\.openURL, OpenURLAction { url in handleLink(url, proxy: proxy) })
            .opacity(restoreBlock == nil ? 1 : 0)
            .task {
                if let block = restoreBlock {
                    // Let the page lay out, jump, then reveal it.
                    try? await Task.sleep(for: .milliseconds(60))
                    proxy.scrollTo(block, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(40))
                    reader.scrollRestored()
                    return
                }
                // Arrived via `other.md#section`: jump once the page has laid out.
                guard let anchor = reader.pendingAnchor else { return }
                reader.pendingAnchor = nil
                try? await Task.sleep(for: .milliseconds(150))
                scroll(toAnchor: anchor, proxy: proxy)
            }
            .onChange(of: reader.headingJump) { _, jump in
                guard let jump else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(jump.blockIndex, anchor: .top)
                }
            }
            .onChange(of: find.scrollGeneration) { _, _ in
                guard let match = find.currentMatch else { return }
                scroll(toMatch: match, proxy: proxy)
            }
        }
    }

    private static let topAnchor = "mdread.top"

    private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkdn", "mkd"]

    /// Routes a tapped link: web links go to the browser, `#section` links
    /// scroll within the document, and links to other Markdown files open
    /// them here.
    private func handleLink(_ url: URL, proxy: ScrollViewProxy) -> OpenURLAction.Result {
        if let scheme = url.scheme?.lowercased() {
            if ["http", "https", "mailto"].contains(scheme) { return .systemAction }
            guard scheme == "file" else { return .discarded }
        }
        let anchor = url.fragment?.removingPercentEncoding
        if url.path.isEmpty {
            if let anchor { scroll(toAnchor: anchor, proxy: proxy) }
            return .handled
        }
        guard let base = baseURL, Self.markdownExtensions.contains(url.pathExtension.lowercased()) else {
            return .discarded
        }
        let target = url.isFileURL
            ? url
            : URL(fileURLWithPath: url.path, relativeTo: base.deletingLastPathComponent())
        reader.openLinkedDocument(target.standardizedFileURL, anchor: anchor)
        return .handled
    }

    /// Scrolls the current find match into view. A match inside a quote, list
    /// or table is centred on its own line, not on the (possibly huge) block
    /// that contains it.
    private func scroll(toMatch match: FindMatch, proxy: ScrollViewProxy) {
        guard match.path.count > 1 else {
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(match.topBlock, anchor: .center)
            }
            return
        }
        // The leaf only exists once its block has been created by the lazy
        // stack. If the block isn't on screen, bring it in first.
        let blockIsRealized = visibleBlocks.contains(match.topBlock)
        if !blockIsRealized {
            proxy.scrollTo(match.topBlock, anchor: .top)
        }
        Task { @MainActor in
            if !blockIsRealized { try? await Task.sleep(for: .milliseconds(60)) }
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(match.path, anchor: .center)
            }
        }
    }

    private func scroll(toAnchor anchor: String, proxy: ScrollViewProxy) {
        let wanted = anchor.lowercased()
        guard let index = HeadingAnchor.index(for: blocks)[wanted] else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(index, anchor: .top)
        }
    }

    /// Opens a copy window with the block at `index` and up to
    /// `PassageCopy.radius` blocks either side of it.
    private func copyPassage(around index: Int) {
        let range = PassageCopy.range(around: index, count: blocks.count)
        PassageWindowController.show(
            blocks: Array(blocks[range]),
            textScale: textScale,
            documentTitle: reader.document?.title ?? "Document"
        )
    }
    private func topSpacing(for block: MarkdownBlock, isFirst: Bool) -> CGFloat {
        guard !isFirst else { return 0 }
        switch block {
        case .heading(let level, _):
            switch level {
            case 1: return 40
            case 2: return 32
            case 3: return 26
            default: return 22
            }
        case .codeBlock, .blockquote, .image, .table:
            return 22
        case .divider:
            return 24
        default:
            return 18
        }
    }
}

extension EnvironmentValues {
    /// Scrolls the reader back to the top of the document (above the contents
    /// panel). `nil` outside a `MarkdownView`.
    @Entry var scrollToTop: (() -> Void)? = nil
}

private enum ReaderMetrics {
    static let columnMaxWidth: CGFloat = 720
    static let horizontalPadding: CGFloat = 56
    static let verticalPadding: CGFloat = 64
    static let baseBodySize: CGFloat = 17
    static let baseCodeSize: CGFloat = 14
    static let baseLineSpacing: CGFloat = 7
}

private struct BlockView: View {
    let block: MarkdownBlock
    let textScale: Double
    let baseURL: URL?
    let path: [Int]

    var body: some View {
        switch block {
        case .heading(let level, let text):
            HeadingView(level: level, text: text, textScale: textScale, path: path)
        case .paragraph(let text):
            ParagraphView(text: text, textScale: textScale, path: path)
        case .codeBlock(let language, let code):
            CodeBlockView(language: language, code: code, textScale: textScale, path: path)
        case .blockquote(let inner):
            BlockquoteView(blocks: inner, textScale: textScale, baseURL: baseURL, path: path)
        case .list(let list):
            ListView(list: list, baseURL: baseURL, textScale: textScale, path: path)
        case .image(let url, let alt, let title, let link):
            ImageBlockView(url: url, alt: alt, title: title, link: link, baseURL: baseURL, textScale: textScale)
        case .table(let headers, let alignments, let rows):
            TableView(headers: headers, alignments: alignments, rows: rows, textScale: textScale, path: path)
        case .divider:
            DividerLine()
        }
    }
}

/// The auto-generated contents panel shown above the document. Each entry
/// scrolls the reader to its heading.
private struct TableOfContentsView: View {
    let entries: [TOCEntry]
    let textScale: Double
    var spacing: NavigationSpacing = .looser
    let onSelect: (TOCEntry) -> Void

    private var isTight: Bool { spacing == .tighter }

    /// Shallowest heading level present, so a document that starts at `##`
    /// isn't indented one step for nothing.
    private var baseLevel: Int { entries.map(\.level).min() ?? 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: (isTight ? 2 : 6) * textScale) {
            Text("Contents")
                .font(.system(size: 12 * textScale, weight: .semibold))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .padding(.bottom, 4 * textScale)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                TOCRow(entry: entry, depth: entry.level - baseLevel, textScale: textScale, isTight: isTight) {
                    onSelect(entry)
                }
            }
        }
        .padding(.vertical, isTight ? 12 : 18)
        .padding(.horizontal, isTight ? 18 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

private struct TOCRow: View {
    let entry: TOCEntry
    let depth: Int
    let textScale: Double
    var isTight = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(entry.title)
                .font(.system(size: size, weight: depth == 0 ? .semibold : .regular, design: .serif))
                .foregroundStyle(isHovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(depth == 0 ? .primary : .secondary))
                .underline(isHovering)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(depth) * 20 * textScale)
        .onHover { isHovering = $0 }
        .help("Jump to “\(entry.title)”")
    }

    private var size: CGFloat {
        (depth == 0 ? 16 : 15) * textScale
    }
}

private struct ParagraphView: View {
    let text: String
    let textScale: Double
    let path: [Int]
    @Environment(FindState.self) private var find

    var body: some View {
        Text(find.highlighted(text, path: path))
            .font(.system(size: ReaderMetrics.baseBodySize * textScale, design: .serif))
            .lineSpacing(ReaderMetrics.baseLineSpacing * textScale)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(path)
    }
}

private struct HeadingView: View {
    let level: Int
    let text: String
    let textScale: Double
    let path: [Int]
    @Environment(FindState.self) private var find
    @Environment(\.scrollToTop) private var scrollToTop

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(find.highlighted(text, path: path))
                .font(.system(size: size, weight: weight, design: .serif))
                .lineSpacing(2 * textScale)
                .tracking(tracking)
                .textCase(textCase)
                .foregroundStyle(foregroundStyle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsTopLink, let scrollToTop {
                BackToTopLink(textScale: textScale, action: scrollToTop)
            }
        }
        .id(path)
        .padding(.bottom, bottomPadding)
    }

    /// `#` through `####` get a link back to the top — except the very first
    /// block of the document, which is already at the top.
    private var showsTopLink: Bool {
        level <= 4 && path != [0]
    }

    private var size: CGFloat {
        let base: CGFloat
        switch level {
        case 1: base = 36
        case 2: base = 28
        case 3: base = 22
        case 4: base = 19
        case 5: base = 17
        default: base = 14
        }
        return base * textScale
    }

    private var weight: Font.Weight {
        switch level {
        case 1, 2: return .bold
        case 3, 4: return .semibold
        default: return .semibold
        }
    }

    private var tracking: CGFloat {
        level >= 6 ? 1.0 : 0
    }

    private var textCase: Text.Case? {
        level >= 6 ? .uppercase : nil
    }

    private var foregroundStyle: HierarchicalShapeStyle {
        level >= 6 ? .secondary : .primary
    }

    private var bottomPadding: CGFloat {
        switch level {
        case 1: return 8
        case 2: return 6
        default: return 4
        }
    }
}

private struct BackToTopLink: View {
    let textScale: Double
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label("Top", systemImage: "arrow.up")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11.5 * textScale, weight: .medium))
                .foregroundStyle(isHovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isHovering = $0 }
        .help("Back to top")
    }
}

private struct CodeBlockView: View {
    let language: String?
    let code: String
    let textScale: Double
    let path: [Int]
    @Environment(FindState.self) private var find
    @State private var isHovering = false
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let language, !language.isEmpty {
                Text(language)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
            }
            Text(find.highlightedPlain(code, path: path))
                .font(.system(size: ReaderMetrics.baseCodeSize * textScale, design: .monospaced))
                .lineSpacing(3 * textScale)
                .foregroundStyle(.primary.opacity(0.9))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(path)
        .background(Color.codeBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.codeBorder, lineWidth: 0.5)
        )
        .overlay(alignment: .topTrailing) {
            copyButton
                .padding(8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onHover { isHovering = $0 }
    }

    private var copyButton: some View {
        Button(action: copy) {
            Label(didCopy ? "Copied" : "Copy",
                  systemImage: didCopy ? "checkmark" : "doc.on.doc")
                .labelStyle(.iconOnly)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(didCopy ? Color.green : Color.secondary)
                .frame(width: 26, height: 22)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(didCopy ? "Copied to clipboard" : "Copy code")
        .opacity(isHovering || didCopy ? 1 : 0)
        .animation(.easeInOut(duration: 0.15), value: isHovering)
        .animation(.easeInOut(duration: 0.15), value: didCopy)
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        didCopy = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            didCopy = false
        }
    }
}

private struct BlockquoteView: View {
    let blocks: [MarkdownBlock]
    let textScale: Double
    let baseURL: URL?
    let path: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { offset, block in
                BlockView(block: block, textScale: textScale, baseURL: baseURL, path: path + [offset])
            }
        }
        .padding(.leading, 18)
        .padding(.vertical, 4)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Color.accentColor.opacity(0.55))
                .frame(width: 3)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ListView: View {
    let list: MarkdownList
    let baseURL: URL?
    let textScale: Double
    let path: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * textScale) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
                ListItemView(
                    item: item,
                    marker: marker(for: index),
                    baseURL: baseURL,
                    textScale: textScale,
                    path: path + [index]
                )
            }
        }
    }

    private func marker(for index: Int) -> String {
        list.ordered ? "\(list.start + index)." : "•"
    }
}

private struct ListItemView: View {
    let item: ListItem
    let marker: String
    let baseURL: URL?
    let textScale: Double
    let path: [Int]
    @Environment(FindState.self) private var find

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * textScale) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                markerView
                Text(find.highlighted(item.text, path: path))
                    .font(.system(size: ReaderMetrics.baseBodySize * textScale, design: .serif))
                    .lineSpacing(ReaderMetrics.baseLineSpacing * textScale)
                    .foregroundStyle(item.task == .done ? .secondary : .primary)
                    .strikethrough(item.task == .done, color: .secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(path)
            if !item.children.isEmpty {
                VStack(alignment: .leading, spacing: 8 * textScale) {
                    ForEach(Array(item.children.enumerated()), id: \.offset) { offset, child in
                        BlockView(block: child, textScale: textScale, baseURL: baseURL, path: path + [offset])
                    }
                }
                .padding(.leading, 28)
            }
        }
    }

    @ViewBuilder
    private var markerView: some View {
        switch item.task {
        case .open:
            Image(systemName: "square")
                .font(.system(size: ReaderMetrics.baseBodySize * textScale * 0.95))
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        case .done:
            Image(systemName: "checkmark.square.fill")
                .font(.system(size: ReaderMetrics.baseBodySize * textScale * 0.95))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, alignment: .trailing)
        case .none:
            Text(marker)
                .font(.system(size: ReaderMetrics.baseBodySize * textScale, design: .serif))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 28, alignment: .trailing)
        }
    }
}

private struct ImageBlockView: View {
    let url: String
    let alt: String
    let title: String?
    var link: String? = nil
    let baseURL: URL?
    let textScale: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let destination = linkURL {
                Link(destination: destination) { imageContent }
                    .buttonStyle(.plain)
                    .pointerStyle(.link)
                    .help(destination.absoluteString)
            } else {
                imageContent
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 12.5 * textScale, design: .serif))
                    .italic()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Web links only — relative targets (e.g. a repo's `LICENSE`) have
    /// nothing to open from a local reader.
    private var linkURL: URL? {
        guard let link, let url = URL(string: link.trimmingCharacters(in: .whitespaces)),
              let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme)
        else { return nil }
        return url
    }

    private var caption: String? {
        if let title, !title.isEmpty { return title }
        return alt.isEmpty ? nil : alt
    }

    @ViewBuilder
    private var imageContent: some View {
        if let resolved = resolvedURL {
            LoadedImageView(url: resolved) {
                placeholder(alt.isEmpty ? "Couldn't load image" : alt)
            }
        } else {
            placeholder("Image unavailable")
        }
    }

    private func placeholder(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "photo")
                .font(.system(size: 20))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 13 * textScale, design: .serif))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var resolvedURL: URL? {
        ImageSource.resolve(url, baseURL: baseURL)
    }
}

/// Decoded images (local and remote), keyed by URL, so re-renders (find
/// keystrokes, zoom, scrolling back into view) don't re-read, re-download or
/// re-decode them.
enum ImageCache {
    static let images = NSCache<NSURL, NSImage>()

    /// Reads a local file or downloads a remote image, off the main actor.
    nonisolated static func load(_ url: URL) async -> NSImage? {
        if url.isFileURL {
            return NSImage(contentsOf: url)
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return NSImage(data: data)
    }
}

/// Shows an image at its natural size (never upscaled past it, shrunk to fit
/// the column), loading it in the background on first use and serving it from
/// `ImageCache` thereafter. SVGs, such as README badges, work too.
private struct LoadedImageView<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: NSImage?
    @State private var failed = false

    init(url: URL, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.placeholder = placeholder
        _image = State(initialValue: ImageCache.images.object(forKey: url as NSURL))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: image.size.width)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else if failed {
                placeholder()
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
        }
        .task(id: url) {
            guard image == nil else { return }
            if let loaded = await ImageCache.load(url) {
                ImageCache.images.setObject(loaded, forKey: url as NSURL)
                image = loaded
            } else {
                failed = true
            }
        }
    }
}

private struct TableView: View {
    let headers: [String]
    let alignments: [ColumnAlignment]
    let rows: [[String]]
    let textScale: Double
    let path: [Int]
    @Environment(FindState.self) private var find
    /// Width offered to the table, measured from the reading column. Drives how
    /// wide each cell may grow before its text wraps, so the whole table fits
    /// on screen rather than scrolling off the right edge.
    @State private var availableWidth: CGFloat = 0

    private static let cellHorizontalPadding: CGFloat = 14

    private var columnCount: Int {
        max(headers.count, rows.map(\.count).max() ?? 0)
    }

    /// The most a cell's text may occupy: an even share of the available width,
    /// minus padding. Falls back to a sensible width before the first measure.
    private var cellMaxWidth: CGFloat {
        guard availableWidth > 0, columnCount > 0 else { return 380 }
        let perColumn = availableWidth / CGFloat(columnCount)
        return max(perColumn - Self.cellHorizontalPadding * 2, 48)
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(headers.enumerated()), id: \.offset) { index, value in
                    cell(value, column: index, isHeader: true, cellPath: path + [-1, index])
                        .gridColumnAlignment(columnAlignment(index))
                }
            }
            Divider()
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { index, value in
                        cell(value, column: index, isHeader: false, cellPath: path + [rowIndex, index])
                    }
                }
                if rowIndex < rows.count - 1 {
                    Divider().opacity(0.5)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { availableWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, newWidth in
                        availableWidth = newWidth
                    }
            }
        }
    }

    private func cell(_ text: String, column: Int, isHeader: Bool, cellPath: [Int]) -> some View {
        let alignment = column < alignments.count ? alignments[column] : ColumnAlignment.leading
        return Text(find.highlighted(text, path: cellPath))
            .font(.system(size: ReaderMetrics.baseBodySize * textScale * 0.95,
                           weight: isHeader ? .semibold : .regular,
                           design: .serif))
            .multilineTextAlignment(textAlignment(alignment))
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .frame(maxWidth: cellMaxWidth, alignment: frameAlignment(alignment))
            .padding(.horizontal, Self.cellHorizontalPadding)
            .padding(.vertical, 8)
            .id(cellPath)
    }

    private func frameAlignment(_ alignment: ColumnAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func columnAlignment(_ column: Int) -> HorizontalAlignment {
        let alignment = column < alignments.count ? alignments[column] : ColumnAlignment.leading
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func textAlignment(_ alignment: ColumnAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

private struct DividerLine: View {
    var body: some View {
        HStack {
            Spacer()
            Rectangle()
                .fill(.secondary.opacity(0.3))
                .frame(width: 80, height: 1)
            Spacer()
        }
        .padding(.vertical, 12)
    }
}

private extension Color {
    static let codeBackground = Color.primary.opacity(0.05)
    static let codeBorder = Color.primary.opacity(0.08)
}

enum ReaderTheme {
    static func background(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .dark:
            return Color(red: 0.11, green: 0.105, blue: 0.10)
        default:
            return Color(red: 0.995, green: 0.987, blue: 0.965)
        }
    }
}
