import Foundation
import UniformTypeIdentifiers

/// Decides whether a file is something mdread should try to read as text, so
/// dropping an image, PDF or app onto the window is ignored rather than
/// rendered as garbage.
nonisolated enum TextFileCheck {
    /// Bytes inspected when the file's type doesn't settle the question.
    private static let sniffLength = 8192

    static func isText(at url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        if values?.isDirectory == true || values?.isPackage == true { return false }

        // A known, non-text type (png, pdf, zip, …) is rejected outright.
        // Unknown types, and extensionless files like README, fall through.
        if !url.pathExtension.isEmpty,
           let type = UTType(filenameExtension: url.pathExtension),
           !type.isDynamic,
           !type.conforms(to: .text) {
            return false
        }

        // Otherwise sniff: text doesn't contain NUL bytes.
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        // An empty file reads as nil; it's still a valid (blank) document.
        let head = (try? handle.read(upToCount: sniffLength)) ?? nil
        return !(head?.contains(0) ?? false)
    }
}
