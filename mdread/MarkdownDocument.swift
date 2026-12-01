import Foundation

nonisolated struct MarkdownDocument: Equatable, Identifiable {
    let id = UUID()
    let url: URL
    let source: String
    let blocks: [MarkdownBlock]
    /// Auto-generated table of contents from the top-level `#`–`####` headings.
    let toc: [TOCEntry]
    /// How long reading the file and parsing it into blocks took.
    let parseDuration: TimeInterval
    /// When parsing finished — the baseline for measuring time-to-view.
    let parsedAt: Date

    var title: String {
        url.deletingPathExtension().lastPathComponent
    }
}

/// One line of the auto-generated table of contents.
nonisolated struct TOCEntry: Equatable, Hashable {
    let level: Int
    /// Heading text with inline Markdown/HTML stripped.
    let title: String
    /// Index of the heading in the document's top-level `blocks` — also the
    /// scroll id `MarkdownView` assigns to that block.
    let blockIndex: Int

    /// Highest heading level included in the contents.
    static let maxLevel = 4

    static func entries(for blocks: [MarkdownBlock]) -> [TOCEntry] {
        blocks.enumerated().compactMap { index, block in
            guard case .heading(let level, let text) = block, level <= maxLevel else { return nil }
            let title = InlineMarkdown.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return TOCEntry(level: level, title: title, blockIndex: index)
        }
    }
}
