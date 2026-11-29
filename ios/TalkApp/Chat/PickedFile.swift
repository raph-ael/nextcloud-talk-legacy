import Foundation
import UniformTypeIdentifiers

/// A file picked in the system's file picker, read from its security-scoped URL when sent.
struct PickedFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let name: String
    let size: Int64
    let mime: String

    /// Name, size and MIME type from the system; nil when the file cannot be read.
    nonisolated static func read(_ url: URL) -> PickedFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let v = try? url.resourceValues(forKeys: [.nameKey, .fileSizeKey, .contentTypeKey, .isDirectoryKey]),
              v.isDirectory != true,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        try? handle.close()
        return PickedFile(
            url: url,
            name: v.name ?? url.lastPathComponent,
            size: Int64(v.fileSize ?? 0),
            mime: v.contentType?.preferredMIMEType ?? "application/octet-stream"
        )
    }
}
