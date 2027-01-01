import SwiftUI

/// Inline warning shown when autosave fails (disk full, permissions, ...).
struct NoticeBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.adwaita(.caption).weight(.semibold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.danger)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.dangerSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.danger.opacity(0.25), lineWidth: 1)
        )
    }
}

/// Accent-tinted icon button used in top bars.
struct BarIconButton: View {
    let symbol: String
    let label: String
    var showsLabel: Bool = false
    var enabled: Bool = true
    var tint: Color = Theme.text2
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                if showsLabel {
                    Text(label)
                        .font(.adwaita(.footnote).weight(.semibold))
                }
            }
            .foregroundStyle(enabled ? tint : Theme.text3.opacity(0.45))
            .padding(.horizontal, showsLabel ? 10 : 0)
            .frame(minWidth: 36, minHeight: 36)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surface2.opacity(showsLabel ? 1 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.93))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// Soft card background used across the library and popovers.
struct CardBackground: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
    }
}

extension View {
    func cardBackground(cornerRadius: CGFloat = 16) -> some View {
        modifier(CardBackground(cornerRadius: cornerRadius))
    }
}
