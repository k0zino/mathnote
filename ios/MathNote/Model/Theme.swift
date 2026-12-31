import SwiftUI
import UIKit

/// MathNote paper-like light theme, aligned with the desktop stylesheet (`src/styles.css`).
enum Theme {
    static let accentHex = "#3b64dc"
    static let accent = Color(hex: "#3b64dc")
    static let accentSoft = Color(hex: "#3b64dc").opacity(0.11)
    static let surface = Color(hex: "#ffffff")
    static let surface2 = Color(hex: "#f7f9fd")
    static let surface3 = Color(hex: "#edf1f8")
    static let desk = Color(hex: "#e8edf6")
    static let border = Color(hex: "#e2e7f0")
    static let borderStrong = Color(hex: "#d4dbe7")
    static let text = Color(hex: "#18243c")
    static let text2 = Color(hex: "#52617a")
    static let text3 = Color(hex: "#687790")
    static let danger = Color(hex: "#d1483b")
    static let dangerSoft = Color(hex: "#fdeceb")

    /// Highlighter ink is drawn as one translucent fill (desktop: 0.35, iOS: 0.45 per product spec).
    static let highlighterAlpha: CGFloat = 0.45

    static let uiAccent = UIColor(hex: "#3b64dc") ?? .systemBlue
    static let uiText = UIColor(hex: "#18243c") ?? .label
    static let uiText2 = UIColor(hex: "#52617a") ?? .secondaryLabel
    static let uiBorder = UIColor(hex: "#e2e7f0") ?? .separator
    static let uiDesk = UIColor(hex: "#e8edf6") ?? .systemGray6
}

/// Subtle press feedback for custom buttons.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.95
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

enum DateText {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    private static let fullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f
    }()

    /// Epoch seconds -> "今天 14:32" / "昨天 09:10" / "12月20日" / "2025年11月3日".
    static func updated(_ epochSeconds: Double, now: Date = Date()) -> String {
        let date = Date(timeIntervalSince1970: epochSeconds)
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return "今天 " + timeFormatter.string(from: date)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 " + timeFormatter.string(from: date)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return dayFormatter.string(from: date)
        }
        return fullFormatter.string(from: date)
    }
}
