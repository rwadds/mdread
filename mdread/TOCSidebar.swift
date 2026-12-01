import SwiftUI

/// Table of contents shown in the window's left sidebar. Clicking an entry
/// scrolls the reader to that heading.
struct TOCSidebar: View {
    let entries: [TOCEntry]
    var spacing: NavigationSpacing = .looser
    let onSelect: (TOCEntry) -> Void
    @Environment(\.defaultMinListRowHeight) private var defaultRowHeight
    @Environment(\.sidebarRowSize) private var sidebarRowSize

    private var isTight: Bool { spacing == .tighter }

    /// Shallowest heading level present, so a document that starts at `##`
    /// isn't indented one step for nothing.
    private var baseLevel: Int { entries.map(\.level).min() ?? 1 }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Headings",
                    systemImage: "list.bullet.indent",
                    description: Text("This document has no # – #### headings.")
                )
            } else {
                List {
                    Section("Contents") {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            SidebarRow(entry: entry, depth: entry.level - baseLevel, isTight: isTight) {
                                onSelect(entry)
                            }
                            .listRowInsets(isTight ? EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8) : nil)
                        }
                    }
                }
                .listStyle(.sidebar)
                .environment(\.defaultMinListRowHeight, isTight ? 16 : defaultRowHeight)
                .environment(\.sidebarRowSize, isTight ? .small : sidebarRowSize)
            }
        }
    }
}

private struct SidebarRow: View {
    let entry: TOCEntry
    let depth: Int
    var isTight = false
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
