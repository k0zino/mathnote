import SwiftUI
import UIKit

extension UIColor {
    convenience init?(hex: String) {
        guard let c = InkColor.components(of: hex) else { return nil }
        self.init(red: c.r, green: c.g, blue: c.b, alpha: 1)
    }
}

extension Color {
    init(hex: String) {
        self.init(uiColor: UIColor(hex: hex) ?? UIColor(red: 0.137, green: 0.149, blue: 0.169, alpha: 1))
    }

    /// Converts a picked SwiftUI color back to "#rrggbb" in sRGB.
    var hexString: String? {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if !uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            // Grayscale / catalog colors: convert to sRGB and read the components directly.
            guard let converted = uiColor.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                            intent: .defaultIntent,
                                                            options: nil),
                  let comps = converted.components else { return nil }
            if comps.count >= 3 {
                r = comps[0]; g = comps[1]; b = comps[2]
            } else if comps.count == 2 {
                r = comps[0]; g = comps[0]; b = comps[0]
            } else {
                return nil
            }
        }
        let clamp: (CGFloat) -> Int = { Int(round(min(max($0, 0), 1) * 255)) }
        return String(format: "#%02x%02x%02x", clamp(r), clamp(g), clamp(b))
    }
}
