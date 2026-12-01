import Foundation

/// GitHub-style heading anchors, so `[see setup](#setup)` jumps to
/// `## Setup` — lowercase, punctuation dropped, spaces to hyphens, and
/// repeated headings numbered `-1`, `-2`, ….
nonisolated enum HeadingAnchor {
    static func slug(_ title: String) -> String {
        var slug = ""
        for scalar in title.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-" {
                slug.unicodeScalars.append(scalar)
            } else if scalar == " " || scalar == "\t" {
                slug.append("-")
            }
        }
        return slug
    }

    /// Maps each anchor to the index of its top-level heading block.
    static func index(for blocks: [MarkdownBlock]) -> [String: Int] {
        var result: [String: Int] = [:]
        var seen: [String: Int] = [:]
        for (blockIndex, block) in blocks.enumerated() {
            guard case .heading(_, let text) = block else { continue }
            let base = slug(InlineMarkdown.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines))
            let count = seen[base, default: 0]
            seen[base] = count + 1
            let anchor = count == 0 ? base : "\(base)-\(count)"
            if result[anchor] == nil { result[anchor] = blockIndex }
        }
        return result
    }
}
