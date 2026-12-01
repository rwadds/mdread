import AppKit
import Foundation

/// Turns a Markdown image destination into a loadable URL. Shared by the image
/// view and the folder-access check so both agree on which files are needed.
nonisolated enum ImageSource {
    /// Remote URLs pass through; local paths resolve against the document's
    /// directory. Percent-escapes (`my%20diagram.png`) are decoded for files.
    static func resolve(_ raw: String, baseURL: URL?) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = URL(string: trimmed), let scheme = parsed.scheme?.lowercased() {
            if scheme == "http" || scheme == "https" || scheme == "file" {
                return parsed
            }
        }
        let path = trimmed.removingPercentEncoding ?? trimmed
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        if let baseURL {
            return URL(fileURLWithPath: path, relativeTo: baseURL.deletingLastPathComponent()).absoluteURL
        }
        return nil
    }

    /// Every local image file referenced by `blocks`, including those nested
    /// in blockquotes and list items.
    static func localImageURLs(in blocks: [MarkdownBlock], baseURL: URL?) -> [URL] {
        var result: [URL] = []
        func visit(_ block: MarkdownBlock) {
            switch block {
            case .image(let url, _, _, _):
                if let resolved = resolve(url, baseURL: baseURL), resolved.isFileURL {
                    result.append(resolved)
                }
            case .blockquote(let inner):
                inner.forEach(visit)
            case .list(let list):
                list.items.forEach { $0.children.forEach(visit) }
            default:
                break
            }
        }
        blocks.forEach(visit)
        return result
    }
}

/// Folders the user has granted mdread read access to, so a document's local
/// images can load inside the App Sandbox. Grants are kept as security-scoped
/// bookmarks and re-activated at launch, so each folder is asked about once.
@MainActor
final class FolderAccess {
    static let shared = FolderAccess()

    private static let defaultsKey = "grantedFolderBookmarks"
    /// Canonical paths of folders currently being accessed.
    private var grantedPaths: [String] = []

    private init() {
        activateSavedGrants()
    }

    /// True when `url` lies inside a granted folder.
    func covers(_ url: URL) -> Bool {
        let path = Self.canonicalPath(url)
        return grantedPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Shows a folder picker preselected on `folder`. Returns true when the
    /// user granted a folder (which is then remembered).
    func requestAccess(
        to folder: URL,
        reason: String = "to show this document's images"
    ) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.title = "Allow Access to Folder"
        panel.message = "mdread needs permission to read “\(folder.lastPathComponent)” \(reason)."
        panel.prompt = "Allow Access"
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        if let bookmark = try? url.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            var saved = Self.savedBookmarks
            saved[Self.canonicalPath(url)] = bookmark
            Self.savedBookmarks = saved
        }
        _ = url.startAccessingSecurityScopedResource()
        grantedPaths.append(Self.canonicalPath(url))
        return true
    }

    /// The deepest folder containing the document and all `files` — the
    /// natural folder to suggest in the picker.
    static func commonFolder(for document: URL, files: [URL]) -> URL {
        let folders = [document.deletingLastPathComponent()] + files.map { $0.deletingLastPathComponent() }
        var common = folders[0].standardizedFileURL.pathComponents
        for folder in folders.dropFirst() {
            let parts = folder.standardizedFileURL.pathComponents
            common = Array(zip(common, parts).prefix { $0 == $1 }.map(\.0))
        }
        return URL(fileURLWithPath: NSString.path(withComponents: common.isEmpty ? ["/"] : common),
                   isDirectory: true)
    }

    // MARK: - Persistence

    private func activateSavedGrants() {
        var saved = Self.savedBookmarks
        for (key, data) in saved {
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ), url.startAccessingSecurityScopedResource() else {
                saved[key] = nil // folder gone or grant revoked — forget it
                continue
            }
            if isStale, let refreshed = try? url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                saved[key] = nil
                saved[Self.canonicalPath(url)] = refreshed
            }
            grantedPaths.append(Self.canonicalPath(url))
        }
        Self.savedBookmarks = saved
    }

    private static var savedBookmarks: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// Symlink-resolved, standardized path (so /tmp and /private/tmp match).
    private static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
