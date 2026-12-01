import AppKit

/// The "Copy Passage…" window: one selectable text view, so a drag or ⌘A
/// selects across the passage's paragraphs and ⌘C copies them with their
/// formatting. Close it with ⌘W (or the red button) when the copy is done.
@MainActor
final class PassageWindowController: NSWindowController, NSWindowDelegate {
    /// Keeps each open passage window alive until its window closes.
    private static var openPassages: Set<PassageWindowController> = []

    static func show(blocks: [MarkdownBlock], textScale: Double, documentTitle: String) {
        let controller = PassageWindowController(blocks: blocks, textScale: textScale, documentTitle: documentTitle)
        openPassages.insert(controller)
        controller.showWindow(nil)
    }

    private init(blocks: [MarkdownBlock], textScale: Double, documentTitle: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Copy Passage — \(documentTitle)"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = Self.makeScrollView(
            attributed: PassageCopy.attributedString(for: blocks, textScale: textScale)
        )
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("PassageWindowController is not restored from coder")
    }

    func windowWillClose(_ notification: Notification) {
        Self.openPassages.remove(self)
    }

    private static func makeScrollView(attributed: NSAttributedString) -> NSScrollView {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 680, height: 560))
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 48, height: 40)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(attributed)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = textView
        return scrollView
    }
}
