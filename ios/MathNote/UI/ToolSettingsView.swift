import SwiftUI

/// Modeless brush inspector shown as a popover on iPad (and an adaptive sheet on iPhone).
/// Color palette + custom picker + thickness slider + eraser radius + Apple Pencil palm-rejection toggle.
struct ToolSettingsView: View {
    @EnvironmentObject private var settings: ToolSettings
    @Environment(\.dismiss) private var dismiss
    let isRegular: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let brush = settings.tool.brush {
                StrokePreview(tool: brush, colorHex: settings.currentColorHex, size: settings.currentSize)
                    .frame(height: 54)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border, lineWidth: 1)
                    )
                    .accessibilityHidden(true)
                colorSection(brush: brush)
                sizeSection(brush: brush)
            } else {
                eraserSection
            }

            Divider().overlay(Theme.border)
            pencilToggle
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: isRegular ? 336 : nil, alignment: .leading)
        .frame(maxWidth: isRegular ? nil : .infinity, maxHeight: isRegular ? nil : .infinity, alignment: .topLeading)
        .background(Theme.surface.ignoresSafeArea())
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(settings.tool.label)设置")
                    .font(.adwaita(.headline).bold())
                    .foregroundStyle(Theme.text)
                Text(subtitle(for: settings.tool))
                    .font(.adwaita(.caption))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.text2)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.surface3))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel("关闭")
        }
    }

    private func subtitle(for tool: EditorTool) -> String {
        switch tool {
        case .pen: return "压力越大笔画越粗，适合日常书写"
        case .ballpoint: return "等宽细线，落笔干脆，适合快速演算"
        case .fountain: return "压感对比更强，适合练字和写标题"
        case .highlighter: return "半透明扁平笔触，适合标记重点"
        case .eraser: return "整条擦除：碰到的笔迹会被整条移除，可随时撤销"
        }
    }

    // MARK: Color

    private func colorSection(brush: InkBrush) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("颜色")
                .font(.adwaita(.caption).weight(.semibold))
                .foregroundStyle(Theme.text3)
            HStack(spacing: 4) {
                ForEach(settings.palette(for: brush), id: \.self) { hex in
                    swatch(hex: hex)
                }
                ColorPicker("自定义颜色", selection: customColorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("自定义颜色")
                Spacer(minLength: 0)
            }
        }
    }

    private func swatch(hex: String) -> some View {
        let selected = settings.currentColorHex == hex
        return Button {
            settings.setColor(hex)
        } label: {
            ZStack {
                Circle().fill(Color(hex: hex))
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(InkColor.luminance(of: hex) > 0.62 ? Color.black : Color.white)
                }
            }
            .frame(width: 26, height: 26)
            .overlay(Circle().strokeBorder(Theme.text.opacity(0.22), lineWidth: 0.75))
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.9))
        .accessibilityLabel("颜色 \(hex)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Size

    private func sizeSection(brush: InkBrush) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("粗细")
                    .font(.adwaita(.caption).weight(.semibold))
                    .foregroundStyle(Theme.text3)
                Spacer()
                Text(String(format: "%.1f×", settings.currentSize))
                    .font(.adwaita(.caption).weight(.semibold))
                    .foregroundStyle(Theme.text2)
                    .monospacedDigit()
            }
            HStack(spacing: 10) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.text3)
                Slider(value: sizeBinding, in: settings.sizeRange(for: brush))
                    .tint(Theme.accent)
                    .accessibilityLabel("笔刷粗细")
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.text3)
            }
            HStack(spacing: 0) {
                ForEach(ToolSettings.presetSizes) { preset in
                    let selected = abs(settings.currentSize - preset.size) < 0.01
                    Button {
                        settings.setSize(preset.size)
                    } label: {
                        HStack(spacing: 8) {
                            Capsule().fill(Color(uiColor: .label).opacity(selected ? 1 : 0.60))
                                .frame(width: 19, height: preset.size * 3)
                            Text(preset.label).font(.adwaita(.subheadline))
                        }
                        .foregroundStyle(selected ? Theme.text : Theme.text2)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(Color(uiColor: .label).opacity(selected ? 0.10 : 0), in: Capsule())
                        .frame(height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))
                    .accessibilityLabel("粗细\(preset.label)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Eraser

    private var eraserSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.surface2)
                        .frame(width: 62, height: 62)
                    Circle()
                        .strokeBorder(Theme.accent.opacity(0.65), lineWidth: 1.5)
                        .background(Circle().fill(Theme.accent.opacity(0.12)))
                        .frame(width: eraserPreviewDiameter, height: eraserPreviewDiameter)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("橡皮大小")
                            .font(.adwaita(.caption).weight(.semibold))
                            .foregroundStyle(Theme.text3)
                        Spacer()
                        Text("\(Int(settings.eraserRadius.rounded()))")
                            .font(.adwaita(.caption).weight(.semibold))
                            .foregroundStyle(Theme.text2)
                            .monospacedDigit()
                    }
                    Slider(value: eraserRadiusBinding, in: ToolSettings.eraserRadiusRange)
                        .tint(Theme.accent)
                        .accessibilityLabel("橡皮大小")
                }
            }
            Text("用橡皮划过要移除的笔迹，松开后可一次撤销。")
                .font(.adwaita(.caption))
                .foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var eraserPreviewDiameter: CGFloat {
        let t = (settings.eraserRadius - ToolSettings.eraserRadiusRange.lowerBound) /
            (ToolSettings.eraserRadiusRange.upperBound - ToolSettings.eraserRadiusRange.lowerBound)
        return 12 + CGFloat(min(max(t, 0), 1)) * 34
    }

    // MARK: Palm rejection

    private var pencilToggle: some View {
        Toggle(isOn: pencilOnlyBinding) {
            VStack(alignment: .leading, spacing: 3) {
                Text("仅 Apple Pencil 书写")
                    .font(.adwaita(.subheadline, size: 14).weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text(settings.allowFingerDrawing
                     ? "已关闭：手指也能书写，双指拖动页面"
                     : "已开启：单指滚动，点「圈选提问」后也能用手指圈题")
                    .font(.adwaita(.caption))
                    .foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.accent)
        .accessibilityLabel("仅 Apple Pencil 书写")
    }

    // MARK: Bindings

    private var sizeBinding: Binding<Double> {
        Binding(get: { settings.currentSize },
                set: { settings.setSize($0) })
    }

    private var eraserRadiusBinding: Binding<Double> {
        Binding(get: { settings.eraserRadius },
                set: { settings.eraserRadius = $0 })
    }

    private var pencilOnlyBinding: Binding<Bool> {
        Binding(get: { !settings.allowFingerDrawing },
                set: { settings.allowFingerDrawing = !$0 })
    }

    private var customColorBinding: Binding<Color> {
        Binding(get: { Color(hex: settings.currentColorHex) },
                set: { newValue in
                    if let hex = newValue.hexString {
                        settings.setColor(hex)
                    }
                })
    }
}
