import SwiftUI

/// Table of contents shown in the window's left sidebar. Clicking an entry
/// scrolls the reader to that heading.
struct TOCSidebar: View {
    let entries: [TOCEntry]
    let onSelect: (TOCEntry) -> Void

    /// Shallowest heading level present, so a document that starts at `##`
    /// isn't indented one step for nothing.
    private var baseLevel: Int { entries.map(\.level).min() ?? 1 }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Headings",
                    systemImage: "list.bullet.indent",
                    description: Text("This document has no # – ### headings.")
                )
            } else {
                List {
                    Section("Contents") {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            SidebarRow(entry: entry, depth: entry.level - baseLevel) {
                                onSelect(entry)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }
}

private struct SidebarRow: View {
    let entry: TOCEntry
    let depth: Int
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(entry.title)
                .font(.system(size: 13, weight: depth == 0 ? .semibold : .regular))
                .foregroundStyle(isHovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(depth == 0 ? .primary : .secondary))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(depth) * 14)
        .onHover { isHovering = $0 }
        .help(entry.title)
    }
}
