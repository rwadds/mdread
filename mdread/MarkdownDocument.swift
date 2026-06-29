import Foundation

nonisolated struct MarkdownDocument: Equatable, Identifiable {
    let id = UUID()
    let url: URL
    let source: String
    let blocks: [MarkdownBlock]
    /// How long reading the file and parsing it into blocks took.
    let parseDuration: TimeInterval
    /// When parsing finished — the baseline for measuring time-to-view.
    let parsedAt: Date

    var title: String {
        url.deletingPathExtension().lastPathComponent
    }
}
