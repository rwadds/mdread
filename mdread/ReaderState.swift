import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class ReaderState {
    var document: MarkdownDocument?
    var errorMessage: String?
    var textScale: Double
    /// Whether the auto-generated contents panel is shown above the document.
    var showsTableOfContents: Bool {
        didSet { UserDefaults.standard.set(showsTableOfContents, forKey: Self.showsTOCKey) }
    }
    /// Whether the table of contents is shown in the left sidebar.
    var showsTOCSidebar: Bool {
        didSet { UserDefaults.standard.set(showsTOCSidebar, forKey: Self.showsTOCSidebarKey) }
    }
    /// Row spacing for the table of contents (sidebar and inline panel).
    var navigationSpacing: NavigationSpacing {
        didSet { UserDefaults.standard.set(navigationSpacing.rawValue, forKey: Self.navigationSpacingKey) }
    }
    /// Folder to ask the user for when the open document's local images lie
    /// outside every folder granted so far. Nil when nothing is needed.
    var imageFolderNeedingAccess: URL?
    /// Heading anchor to scroll to once a document opened from a link has
    /// rendered (`other.md#section`).
    var pendingAnchor: String?
    /// Block to scroll to once a reloaded document has laid out. The view
    /// stays hidden until it has, so there is no flash of the top.
    private(set) var pendingScrollBlock: Int?
    /// Index of the first block on screen, remembered for Reload.
    @ObservationIgnored private var firstVisibleBlock: Int?
    /// Block index of the heading for the section currently on screen, kept
    /// up to date as the reader scrolls. Drives the sidebar highlight.
    private(set) var currentHeadingBlock: Int?
    /// Latest request to scroll the reader to a heading. A fresh value (new
    /// `id`) is issued per click, so re-selecting the same entry still jumps.
    var headingJump: HeadingJump?
    /// Time from parse completion to the rendered document appearing on screen.
    /// Nil until the view reports it for the current document.
    var viewDuration: TimeInterval?

    @ObservationIgnored private var loadGeneration = 0

    static let minScale: Double = 0.7
    static let maxScale: Double = 2.0
    private static let textScaleKey = "textScale"
    private static let showsTOCKey = "showsTableOfContents"
    private static let showsTOCSidebarKey = "showsTOCSidebar"
    private static let navigationSpacingKey = "navigationSpacing"
    private static let didRegisterDefaultKey = "didRegisterMarkdownDefault"
    private static let markdownUTI = "net.daringfireball.markdown"

    init() {
        if let saved = UserDefaults.standard.object(forKey: Self.textScaleKey) as? Double {
            self.textScale = saved.clamped(to: Self.minScale...Self.maxScale)
        } else {
            self.textScale = 1.0
        }
        self.showsTableOfContents = UserDefaults.standard.object(forKey: Self.showsTOCKey) as? Bool ?? true
        self.showsTOCSidebar = UserDefaults.standard.bool(forKey: Self.showsTOCSidebarKey)
        self.navigationSpacing = UserDefaults.standard.string(forKey: Self.navigationSpacingKey)
            .flatMap(NavigationSpacing.init(rawValue:)) ?? .looser
    }

    func jump(to entry: TOCEntry) {
        headingJump = HeadingJump(blockIndex: entry.blockIndex)
    }

    /// Where the reader was before a reload, so the new copy can open there.
    private struct ScrollRestore {
        let oldBlocks: [MarkdownBlock]
        let firstVisible: Int
    }

    func load(url: URL) {
        load(url: url, restoring: nil)
    }

    private func load(url: URL, restoring: ScrollRestore?) {
        loadGeneration += 1
        let generation = loadGeneration
        Task { await performLoad(url: url, generation: generation, restoring: restoring) }
    }

    /// Applies the result of an off-main load, discarding it if a newer load
    /// has been started in the meantime.
    private func performLoad(url: URL, generation: Int, restoring: ScrollRestore?) async {
        let outcome = await readAndParse(url: url)
        guard generation == loadGeneration else { return }
        switch outcome {
        case .loaded(let document):
            self.viewDuration = nil
            self.currentHeadingBlock = nil
            // A reload reopens where the reader was; anything else starts at the top.
            self.pendingScrollBlock = restoring.flatMap { restore in
                restore.firstVisible > 0
                    ? HeadingAnchor.restoredBlock(
                        oldBlocks: restore.oldBlocks,
                        firstVisible: restore.firstVisible,
                        newBlocks: document.blocks)
                    : nil
            }
            if restoring == nil { self.firstVisibleBlock = nil }
            self.imageFolderNeedingAccess = Self.folderNeedingAccess(for: document)
            self.document = document
            self.errorMessage = nil
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        case .failed(let message):
            self.errorMessage = message
        case .notText:
            break // e.g. an image dropped on the window — ignore it quietly
        }
    }

    /// Records how long it took from parse completion until the rendered
    /// document first appeared on screen. Called once per loaded document.
    func markViewed() {
        guard let document, viewDuration == nil else { return }
        viewDuration = Date().timeIntervalSince(document.parsedAt)
    }

    /// Reads and parses the file off the main actor, so a large document
    /// never blocks the UI.
    private nonisolated func readAndParse(url: URL) async -> LoadOutcome {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }

        guard TextFileCheck.isText(at: url) else { return .notText }

        do {
            let startedAt = Date()
            let source = try readString(at: url)
            let blocks = MarkdownParser.parse(source)
            let toc = TOCEntry.entries(for: blocks)
            let parsedAt = Date()
            let parseDuration = parsedAt.timeIntervalSince(startedAt)
            return .loaded(MarkdownDocument(
                url: url,
                source: source,
                blocks: blocks,
                toc: toc,
                parseDuration: parseDuration,
                parsedAt: parsedAt
            ))
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The folder to request when some of `document`'s local images aren't
    /// readable under the sandbox yet.
    private static func folderNeedingAccess(for document: MarkdownDocument) -> URL? {
        let images = ImageSource.localImageURLs(in: document.blocks, baseURL: document.url)
        let access = FolderAccess.shared
        let uncovered = images.filter { !access.covers($0) }
        guard !uncovered.isEmpty else { return nil }
        return FolderAccess.commonFolder(for: document.url, files: uncovered)
    }

    /// Asks the user to grant the folder holding the document's images, then
    /// reloads so they render.
    func grantImageFolderAccess() {
        guard let folder = imageFolderNeedingAccess else { return }
        if FolderAccess.shared.requestAccess(to: folder) {
            reload()
        }
    }

    /// Opens a Markdown file linked from the current document, e.g.
    /// `[guide](docs/guide.md#install)`. Asks for folder access first when
    /// the sandbox doesn't yet allow reading it.
    func openLinkedDocument(_ target: URL, anchor: String?) {
        var granted = FileManager.default.isReadableFile(atPath: target.path)
        if !granted {
            granted = FolderAccess.shared.requestAccess(
                to: target.deletingLastPathComponent(),
                reason: "to open “\(target.lastPathComponent)”"
            ) && FileManager.default.isReadableFile(atPath: target.path)
        }
        guard granted else {
            errorMessage = "mdread can't read “\(target.lastPathComponent)”. It may not exist, or access to its folder wasn't allowed."
            return
        }
        pendingAnchor = anchor
        load(url: target)
    }

    /// Called as the visible blocks change: the current section is the last
    /// heading at or above the first block in view.
    func visibleBlocksChanged(firstVisible: Int?) {
        firstVisibleBlock = firstVisible
        let current: Int? = firstVisible.flatMap { first in
            document?.toc.last(where: { $0.blockIndex <= first })?.blockIndex
        }
        if current != currentHeadingBlock { currentHeadingBlock = current }
    }

    /// The view calls this once it has scrolled a reloaded document into place.
    func scrollRestored() {
        pendingScrollBlock = nil
    }

    func dismissImageAccessBanner() {
        imageFolderNeedingAccess = nil
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.openableTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Open Markdown File"
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url {
            load(url: url)
        }
    }

    func close() {
        document = nil
        errorMessage = nil
    }

    func reload() {
        guard let url = document?.url else { return }
        // Pick up images edited on disk, and re-fetch remote ones.
        ImageCache.images.removeAllObjects()
        let restore = document.flatMap { document in
            firstVisibleBlock.map { ScrollRestore(oldBlocks: document.blocks, firstVisible: $0) }
        }
        load(url: url, restoring: restore)
    }

    func registerAsDefaultMarkdownHandlerIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.didRegisterDefaultKey) else { return }
        guard let mdType = UTType(Self.markdownUTI) else { return }
        defaults.set(true, forKey: Self.didRegisterDefaultKey)
        let bundleURL = Bundle.main.bundleURL
        Task.detached {
            try? await NSWorkspace.shared.setDefaultApplication(
                at: bundleURL,
                toOpen: mdType
            )
        }
    }

    func zoom(by step: Int) {
        let delta = 0.1 * Double(step)
        setTextScale((textScale + delta).clamped(to: Self.minScale...Self.maxScale))
    }

    func resetZoom() {
        setTextScale(1.0)
    }

    private func setTextScale(_ value: Double) {
        guard value != textScale else { return }
        textScale = value
        UserDefaults.standard.set(value, forKey: Self.textScaleKey)
    }

    private nonisolated func readString(at url: URL) throws -> String {
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
            return utf8
        }
        let data = try Data(contentsOf: url)
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .isoLatin1) { return s }
        if let s = String(data: data, encoding: .macOSRoman) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    static let openableTypes: [UTType] = {
        let candidates: [UTType?] = [
            UTType(filenameExtension: "md"),
            UTType(filenameExtension: "markdown"),
            UTType(filenameExtension: "mdown"),
            UTType(filenameExtension: "mkdn"),
            UTType(filenameExtension: "mkd"),
            UTType(filenameExtension: "txt"),
            .plainText,
            .text
        ]
        return candidates.compactMap { $0 }
    }()
}

enum NavigationSpacing: String, CaseIterable {
    case looser
    case tighter
}

struct HeadingJump: Equatable {
    let id = UUID()
    let blockIndex: Int
}

/// Result of an off-main document load, carried back to the main actor.
private nonisolated enum LoadOutcome {
    case loaded(MarkdownDocument)
    case failed(String)
    /// The file isn't text (an image, PDF, folder…); nothing should change.
    case notText
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
