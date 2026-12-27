import Foundation
import CoreGraphics

/// Hex color helpers shared by ink strokes, the palette, the model layer and the settings popover.
/// Kept free of UIKit/SwiftUI so the persistence layer can be unit-tested on the host.
enum InkColor {
    static let defaultInk = "#23262b"

    /// Normalizes "#RGB", "RRGGBB", "#RRGGBB" (and drops alpha from 8-digit hex) to "#rrggbb".
    static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 3 || text.count == 6 || text.count == 8,
              text.allSatisfy({ $0.isHexDigit }) else { return nil }
        if text.count == 3 {
            text = text.map { "\($0)\($0)" }.joined()
        } else if text.count == 8 {
            text = String(text.prefix(6))
        }
        return "#" + text.lowercased()
    }

    static func components(of hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
        guard let normalized = normalize(hex) else { return nil }
        let digits = String(normalized.dropFirst())
        guard let value = UInt32(digits, radix: 16) else { return nil }
        return (CGFloat((value >> 16) & 0xFF) / 255.0,
                CGFloat((value >> 8) & 0xFF) / 255.0,
                CGFloat(value & 0xFF) / 255.0)
    }

    /// Relative luminance (0...1) used to pick a readable checkmark on color swatches.
    static func luminance(of hex: String) -> CGFloat {
        guard let c = components(of: hex) else { return 0 }
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    }
}
