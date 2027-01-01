import SwiftUI
import UIKit

extension Font {
    /// Use the iOS base size for each style and let Dynamic Type scale it once.
    static func adwaita(_ style: Font.TextStyle, size: CGFloat? = nil) -> Font {
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let uiStyle: UIFont.TextStyle
        switch style {
        case .headline: uiStyle = .headline
        case .subheadline: uiStyle = .subheadline
        case .callout: uiStyle = .callout
        case .footnote: uiStyle = .footnote
        case .caption: uiStyle = .caption1
        case .caption2: uiStyle = .caption2
        case .title3: uiStyle = .title3
        default: uiStyle = .body
        }
        let points = size ?? UIFont.preferredFont(forTextStyle: uiStyle, compatibleWith: standard).pointSize
        let font = Font.custom("AdwaitaSans", size: points, relativeTo: style)
        return style == .headline ? font.weight(.semibold) : font
    }
}

/// System colors follow the window's appearance; ink and paper stay color-accurate.
enum Theme {
    static let accentHex = "#3b64dc"
    static let accent = Color(uiColor: .systemBlue)
    static let accentSoft = accent.opacity(0.13)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let surface2 = Color(uiColor: .systemGroupedBackground)
    static let surface3 = Color(uiColor: .tertiarySystemGroupedBackground)
    static let desk = Color(uiColor: .systemGray6)
    static let border = Color(uiColor: .separator)
    static let borderStrong = Color(uiColor: .opaqueSeparator)
    static let text = Color.primary
    static let text2 = Color(uiColor: .secondaryLabel)
    static let text3 = Color(uiColor: .secondaryLabel)
    static let danger = Color.red
    static let dangerSoft = Color.red.opacity(0.12)

    /// Highlighter ink is drawn as one translucent fill (desktop: 0.35, iOS: 0.45 per product spec).
    static let highlighterAlpha: CGFloat = 0.45

    static let uiAccent = UIColor.systemBlue
    static let uiText = UIColor.label
    static let uiText2 = UIColor.secondaryLabel
    static let uiBorder = UIColor.separator
    static let uiDesk = UIColor.systemGray6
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
