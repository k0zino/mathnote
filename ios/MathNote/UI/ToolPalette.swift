import SwiftUI

/// Floating tool palette (bottom-center of the canvas). On regular-width iPad it shows icon +
/// Chinese label and hosts a modeless settings popover; on iPhone it collapses to icons only
/// and the popover adapts to a sheet.
struct ToolPalette: View {
    @EnvironmentObject private var settings: ToolSettings
    @Binding var showSettings: Bool
    let isRegular: Bool

    var body: some View {
        HStack(spacing: isRegular ? 4 : 0) {
            ForEach(EditorTool.allCases) { tool in
                toolButton(tool)
            }
            Rectangle()
                .fill(Theme.border)
                .frame(width: 1, height: 30)
                .padding(.horizontal, isRegular ? 6 : 4)
            palmToggleButton
            settingsButton
        }
        .padding(.horizontal, isRegular ? 8 : 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private func toolButton(_ tool: EditorTool) -> some View {
        let selected = settings.tool == tool
        return Button {
            settings.tool = tool
        } label: {
            VStack(spacing: 2) {
                Image(systemName: tool.symbol)
                    .font(.system(size: isRegular ? 18 : 17, weight: .medium))
                    .frame(height: 22)
                if isRegular {
                    Text(tool.label)
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(selected ? Theme.accent : Theme.text2)
            .frame(width: isRegular ? 58 : 42, height: isRegular ? 50 : 42)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.12) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .accessibilityLabel(tool.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Visible palm-rejection toggle: when on (accent), only Apple Pencil draws and fingers
    /// scroll; when off, fingers draw too. Mirrored in the settings popover.
    private var palmToggleButton: some View {
        let pencilOnly = !settings.allowFingerDrawing
        return Button {
            settings.allowFingerDrawing.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: pencilOnly ? "hand.raised.fill" : "hand.draw.fill")
                    .font(.system(size: isRegular ? 17 : 16, weight: .medium))
                    .frame(height: 22)
                if isRegular {
                    Text("防误触")
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(pencilOnly ? Theme.accent : Theme.text2)
            .frame(width: isRegular ? 58 : 42, height: isRegular ? 50 : 42)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(pencilOnly ? Theme.accent.opacity(0.12) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .accessibilityLabel("仅 Apple Pencil 书写")
        .accessibilityValue(pencilOnly ? "开启" : "关闭")
        .accessibilityHint(pencilOnly ? "手掌防误触，手指只滚动页面" : "手指也可以书写")
        .accessibilityAddTraits(pencilOnly ? .isSelected : [])
    }

    private var settingsButton: some View {
        Button {
            showSettings = true
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if settings.tool == .eraser {
                        Circle().fill(Theme.surface3).frame(width: 20, height: 20)
                        Image(systemName: "eraser.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.text2)
                    } else {
                        Circle()
                            .fill(Color(hex: settings.currentColorHex))
                            .frame(width: 20, height: 20)
                    }
                }
                .overlay(Circle().strokeBorder(Theme.borderStrong.opacity(0.75), lineWidth: 1))
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text2)
            }
            .padding(.horizontal, isRegular ? 10 : 0)
            .frame(width: isRegular ? 70 : 44, height: isRegular ? 50 : 42)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Theme.surface2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
        .popover(isPresented: $showSettings) {
            ToolSettingsView(isRegular: isRegular)
                .presentationDetents([.height(settings.tool == .eraser ? 340 : 455)])
                .presentationDragIndicator(.visible)
        }
        .accessibilityLabel("笔刷设置")
    }
}
