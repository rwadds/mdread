import SwiftUI

@main
struct mdreadApp: App {
    @State private var reader = ReaderState()
    @State private var find = FindState()

    var body: some Scene {
        Window("mdread", id: "main") {
            ContentView()
                .environment(reader)
                .environment(find)
                .frame(minWidth: 520, minHeight: 380)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 880, height: 720)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Find…") {
                    find.present(for: reader.document)
                }
                .keyboardShortcut("f", modifiers: [.command])
                .disabled(reader.document == nil)

                Button("Find Next") {
                    find.next()
                }
                .keyboardShortcut("g", modifiers: [.command])
                .disabled(reader.document == nil || !find.isPresented)

                Button("Find Previous") {
                    find.previous()
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(reader.document == nil || !find.isPresented)
            }

            CommandGroup(replacing: .newItem) {
                Button("Open…") {
                    reader.presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Reload") {
                    reader.reload()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(reader.document == nil)

                Divider()

                Button("Close Document") {
                    reader.close()
                }
                .keyboardShortcut("w", modifiers: [.command])
                .disabled(reader.document == nil)
            }

            CommandGroup(after: .toolbar) {
                Toggle("Show Table of Contents", isOn: $reader.showsTableOfContents)
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(reader.showsTOCSidebar)

                Toggle("Show Table of Contents in Sidebar", isOn: $reader.showsTOCSidebar)
                    .keyboardShortcut("s", modifiers: [.command, .control])

                Picker("Navigation Spacing", selection: $reader.navigationSpacing) {
                    Text("Looser").tag(NavigationSpacing.looser)
                    Text("Tighter").tag(NavigationSpacing.tighter)
                }

                Divider()

                Button("Increase Text Size") {
                    reader.zoom(by: 1)
                }
                .keyboardShortcut("=", modifiers: [.command])
                .disabled(reader.document == nil)

                Button("Decrease Text Size") {
                    reader.zoom(by: -1)
                }
                .keyboardShortcut("-", modifiers: [.command])
                .disabled(reader.document == nil)

                Button("Actual Size") {
                    reader.resetZoom()
                }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(reader.document == nil)
            }
        }
    }
}
