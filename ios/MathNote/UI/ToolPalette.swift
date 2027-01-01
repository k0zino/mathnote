import SwiftUI

struct ToolPalette: View {
    @EnvironmentObject private var settings: ToolSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showSettings: Bool
    @Binding var selecting: Bool
    let isRegular: Bool
    var compactInline = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(EditorTool.allCases) { tool in
                let active = settings.tool == tool && !selecting
                Button {
                    selecting = false
                    if active { showSettings = true } else { settings.tool = tool }
                } label: {
                    ZStack {
                        Image("nib_\(tool.rawValue)").resizable()
                        if let brush = tool.brush {
                            Image("nib_\(tool.rawValue)_ink").renderingMode(.template).resizable()
                                .foregroundStyle(Color(hex: settings.style(for: brush).colorHex))
                        }
                    }
                    .frame(width: 31, height: 51.15)
                    .offset(y: active ? 5 : 15)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: active)
                }
                .accessibilityLabel(tool.label)
                .accessibilityValue(tool.brush.map { settings.style(for: $0).colorHex } ?? "")
                .accessibilityHint("再点一次调整笔刷")
                .accessibilityAddTraits(active ? .isSelected : [])
                .popover(isPresented: Binding(get: { active && showSettings },
                    set: { showSettings = $0 })) {
                    ToolSettingsView(isRegular: isRegular)
                        .presentationDetents([.height(tool == .eraser ? 340 : 455)])
                }
            }
            separator
            // Only collapse the style controls. Every nib keeps its position,
            // so a second tap on the same spot always opens the inspector.
            if compactInline {
                inspectorButton(showSize: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    styleControls(allColors: true)
                    styleControls(allColors: false)
                    inspectorButton(showSize: true)
                    inspectorButton(showSize: false)
                }
            }
        }
        .padding(.horizontal, 12)
        .buttonStyle(.plain)
        .frame(height: 48)
        .clipShape(Capsule())
        .modifier(PaletteMaterial())
    }

    private var separator: some View {
        Divider().frame(width: 1, height: 22).padding(.horizontal, 6)
    }

    private func styleControls(allColors: Bool) -> some View {
        let brush = settings.styleBrush
        let palette = settings.palette(for: brush)
        let slots = ToolSettings.presetSizes.count + (allColors ? palette.count : 1)
        return HStack(spacing: 0) {
            if settings.activeBrush != nil {
                ForEach(ToolSettings.presetSizes) { preset in
                    let width = preset.size
                    let selected = abs(width - settings.currentSize) < 0.01
                    Button { selecting = false; settings.setSize(width) } label: {
                        Capsule().fill(Color(uiColor: .label).opacity(selected ? 1 : 0.60))
                            .frame(width: 19, height: width * 3)
                            .frame(width: 34, height: 32)
                            .background(Color(uiColor: .label).opacity(selected ? 0.10 : 0), in: Capsule())
                            .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .accessibilityLabel("粗细 \(width, specifier: "%.1f") 倍")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                separator
                if allColors {
                    ForEach(palette, id: \.self) { hex in
                        let selected = settings.currentColorHex == hex
                        Button { selecting = false; settings.setColor(hex) } label: {
                            swatch(hex, selected: selected)
                                .frame(width: 44, height: 48).contentShape(Rectangle())
                        }
                        .accessibilityLabel("笔色 \(hex)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                } else {
                    inspectorButton(showSize: false)
                }
            } else {
                Image(systemName: "circle").accessibilityHidden(true)
                    .font(.system(size: 14)).padding(.leading, 10)
                Slider(value: $settings.eraserRadius, in: ToolSettings.eraserRadiusRange, step: 1)
                    .padding(.horizontal, 10)
                    .accessibilityLabel("橡皮半径")
                Text("\(Int(settings.eraserRadius))").font(.adwaita(.callout).monospacedDigit())
                    .padding(.trailing, 8).accessibilityHidden(true)
            }
        }
        .frame(width: CGFloat(slots) * 44 + 13)
    }

    private func swatch(_ hex: String, selected: Bool) -> some View {
        Circle().fill(Color(hex: hex)).frame(width: 19, height: 19)
            .overlay(Circle().strokeBorder(.primary.opacity(0.22), lineWidth: 0.75))
            .padding(4)
            .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 1.5))
    }

    private func inspectorButton(showSize: Bool) -> some View {
        let erasing = settings.tool == .eraser
        return Button { selecting = false; showSettings = true } label: {
            HStack(spacing: 2) {
                if showSize {
                    if erasing {
                        Text("\(Int(settings.eraserRadius))")
                    } else {
                        Text("\(settings.currentSize, specifier: "%.1f")×")
                    }
                }
                if erasing {
                    Image(systemName: "circle").font(.title3).frame(width: 30)
                } else {
                    swatch(settings.currentColorHex, selected: false)
                }
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .font(.adwaita(.footnote).monospacedDigit())
            .frame(width: showSize ? 88 : 44, height: 48)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(erasing ? "调整橡皮大小" : "调整笔色和粗细")
    }
}

private struct PaletteMaterial: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.09), radius: 6, y: 2)
        }
    }
}
