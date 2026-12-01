import SwiftUI

enum InlineMarkdown {
    nonisolated private static let parsingOptions = AttributedString.MarkdownParsingOptions(
        allowsExtendedAttributes: false,
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible,
        languageCode: nil
    )

    /// Tags are stripped outside code spans; entities are left for the
    /// Markdown parser to decode (see `HTMLText.plainText(from:decodeEntities:)`).
    nonisolated private static func cleaned(_ source: String) -> String {
        HTMLText.outsideCodeSpans(source) { HTMLText.plainText(from: $0, decodeEntities: false) }
    }

    /// The rendered plain text for `source`, matching the characters of
    /// `attributed(_:)` exactly. `nonisolated` so the find index can be built
    /// off the main actor.
    nonisolated static func plainText(_ source: String) -> String {
        let cleaned = cleaned(source)
        let attr = (try? AttributedString(markdown: cleaned, options: parsingOptions))
            ?? AttributedString(cleaned)
        return String(attr.characters)
    }

    static func attributed(_ source: String) -> AttributedString {
        let cleaned = cleaned(source)
        var attr = (try? AttributedString(markdown: cleaned, options: parsingOptions)) ?? AttributedString(cleaned)

        let codeRanges = attr.runs
            .filter { $0.inlinePresentationIntent?.contains(.code) == true }
            .map(\.range)
        for range in codeRanges {
            attr[range].backgroundColor = Color.primary.opacity(0.08)
        }

        let linkRanges = attr.runs
            .filter { $0.link != nil }
            .map(\.range)
        for range in linkRanges {
            attr[range].underlineStyle = .single
            attr[range].foregroundColor = .accentColor
        }

        return attr
    }
}
