import SwiftUI

/// A slim bar pinned below the window toolbar, reporting two distinct phases:
/// how long the document took to read and parse, and how long it then took to
/// render on screen.
struct StatusBarView: View {
    let document: MarkdownDocument
    /// Time from parse completion to the rendered view appearing. Nil until
    /// the view has reported it.
    var viewDuration: TimeInterval?

    var body: some View {
        HStack(spacing: 6) {
            Text(Self.versionText)
            Text("·")
            Image(systemName: "stopwatch")
                .font(.system(size: 10, weight: .medium))
            Text("Time to parse: \(Self.format(document.parseDuration))")
            Text("·")
            Text("Time to view: \(viewDuration.map(Self.format) ?? "…")")
            Spacer(minLength: 0)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// "v2.3 (14)" — marketing version and build number from the bundle.
    private static let versionText: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "v\(version) (\($0))" } ?? "v\(version)"
    }()

    private static func format(_ seconds: TimeInterval) -> String {
        if seconds < 1 {
            let milliseconds = seconds * 1000
            let formatted = milliseconds < 10
                ? String(format: "%.1f", milliseconds)
                : String(format: "%.0f", milliseconds)
            return "\(formatted) ms"
        }
        return "\(String(format: "%.2f", seconds)) s"
    }
}
