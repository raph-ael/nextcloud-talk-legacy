import SwiftUI
import UIKit

/// Initials and name colours of avatars, shared by the app and the share extension (same
/// hash as Android and desktop).
enum NameMark {
    private static let palette: [UInt32] = [
        0xD0463B, 0xD9822B, 0x3D9A50, 0x2C7BD6, 0x6B5BD2, 0xC2408F, 0x2A9A9E, 0x8A7350,
    ]

    /// Stable colour per name.
    nonisolated static func color(for name: String) -> UInt32 {
        var h: Int64 = 0
        for scalar in name.unicodeScalars {
            h = (h &* 31 &+ Int64(scalar.value)) & 0x7fff_ffff
        }
        return palette[Int(h % Int64(palette.count))]
    }

    nonisolated static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "." }).prefix(2)
        let letters = words.compactMap { $0.first.map(String.init) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(UIColor(hex: hex))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// A note sheet with three lines, in lines only (24 grid; the same drawing on all platforms).
struct NoteGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path(roundedRect: CGRect(origin: p(5, 3.5), size: CGSize(width: 14 * s, height: 17 * s)),
                        cornerRadius: 2.5 * s)
        for (y, end) in [(8.5, 15.5), (12, 15.5), (15.5, 12.5)] as [(CGFloat, CGFloat)] {
            path.move(to: p(8.5, y))
            path.addLine(to: p(end, y))
        }
        return path
    }
}
