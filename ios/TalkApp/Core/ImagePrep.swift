import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo ready for the outbox: downscaled, rotated, re-encoded (metadata such as GPS dropped).
struct PreparedImage: Identifiable {
    let url: URL
    let name: String
    let width: Int
    let height: Int
    var id: URL { url }
}

enum ImagePrep {
    static let maxEdge: CGFloat = 2048
    /// `kCGImageSourceUseHardwareAcceleration` (not exported to Swift): false = software.
    nonisolated static let softwareDecode = "kCGImageSourceUseHardwareAcceleration" as CFString

    nonisolated static func prepare(data: Data, into dir: URL) -> PreparedImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return prepare(src, into: dir)
    }

    /// From a file, without reading it into memory (share extension). `hardware: false`
    /// decodes in software: in the share extension the hardware decoder never returns for
    /// large JPEGs (iOS 26, iPhone 11), while software takes a tenth of a second.
    /// `edge`: the longest side (the extension takes 2016, docs/sharing.md "Sendebildschirm").
    nonisolated static func prepare(url: URL, into dir: URL, hardware: Bool = true, edge: CGFloat = maxEdge) -> PreparedImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return prepare(src, into: dir, hardware: hardware, edge: edge)
    }

    /// Downscales to `edge` (2048 px), applies the EXIF orientation and writes a JPEG (quality 0.85)
    /// into `dir`; metadata such as GPS is dropped. The full image is never decoded.
    nonisolated private static func prepare(_ src: CGImageSource, into dir: URL, hardware: Bool = true,
                                            edge: CGFloat = maxEdge) -> PreparedImage? {
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = props?[kCGImagePropertyPixelWidth] as? CGFloat ?? edge
        let h = props?[kCGImagePropertyPixelHeight] as? CGFloat ?? edge
        var opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(min(edge, max(w, h))),
        ]
        if !hardware { opts[softwareDecode] = false }
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let url = dir.appendingPathComponent(UUID().uuidString.lowercased() + ".jpg")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        return PreparedImage(url: url, name: "IMG_\(stamp).jpg", width: cg.width, height: cg.height)
    }
}
