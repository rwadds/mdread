import AppKit
import SwiftUI

/// One entry in a block's right-click menu.
struct RightClickMenuItem {
    let title: String
    let action: () -> Void
}

/// A right-click menu for a block. SwiftUI's `.contextMenu` never appears over
/// selectable `Text`, because the text takes the right-click for its own menu.
/// So this transparent view sits on top and claims only right-clicks; left
/// clicks and drags fall through to the text beneath, so selection still works.
struct RightClickMenu: NSViewRepresentable {
    let items: [RightClickMenuItem]

    func makeNSView(context: Context) -> ContextClickView {
        ContextClickView()
    }

    func updateNSView(_ view: ContextClickView, context: Context) {
        view.items = items
    }
}

final class ContextClickView: NSView {
    var items: [RightClickMenuItem] = []

    /// Only right-clicks (and control-clicks) land here. Everything else is
    /// passed to the views underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent, Self.isContextClick(event) else { return nil }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        // A control-click that reached us as a left click is still a context click.
        if event.modifierFlags.contains(.control) {
            showMenu(for: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    private static func isContextClick(_ event: NSEvent) -> Bool {
        event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    }

    private func showMenu(for event: NSEvent) {
        let menu = NSMenu()
        for (index, item) in items.enumerated() {
            let menuItem = NSMenuItem(title: item.title, action: #selector(chooseItem(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.tag = index
            menu.addItem(menuItem)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func chooseItem(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].action()
    }
}
