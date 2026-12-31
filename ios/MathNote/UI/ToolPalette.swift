import SwiftUI

struct ToolPalette: View {
    @EnvironmentObject private var settings: ToolSettings
    @Binding var showSettings: Bool
    let isRegular: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tools.fixedSize()
            ScrollView(.horizontal, showsIndicators: false) { tools }
        }
        .frame(height: 56)
        .clipShape(Capsule())
        .modifier(PaletteMaterial())
    }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(EditorTool.allCases) { tool in
                let active = settings.tool == tool
                Button {
                    if active { showSettings = true } else { settings.tool = tool }
                } label: {
                    Image("nib_\(tool.rawValue)")
                        .resizable().scaledToFit().frame(width: 36, height: 60)
                        .offset(y: active ? 4 : 15)
                        .frame(width: 44, height: 56)
                        .contentShape(Rectangle())
                        .animation(.easeOut(duration: 0.17), value: active)
                }
                .accessibilityLabel(tool.label)
                .accessibilityHint("再点一次调整笔刷")
                .accessibilityAddTraits(active ? .isSelected : [])
                .popover(isPresented: Binding(get: { active && showSettings },
                    set: { showSettings = $0 })) {
                    ToolSettingsView(isRegular: isRegular)
                        .presentationDetents([.height(tool == .eraser ? 340 : 455)])
                }
            }
            Divider().frame(height: 22).padding(.horizontal, 6)
            if let brush = settings.activeBrush {
                ForEach([0.6, 1.0, 1.8], id: \.self) { width in
                    let selected = abs(width - settings.currentSize) < 0.01
                    Button { settings.setSize(width) } label: {
                        Circle().fill(selected ? Theme.accent : Theme.text2)
                            .frame(width: 1 + width * 7, height: 1 + width * 7)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(selected ? Theme.accentSoft : .clear))
                            .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .accessibilityLabel("粗细 \(width, specifier: "%.1f") 倍")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Divider().frame(height: 22).padding(.horizontal, 6)
                ForEach(settings.palette(for: brush), id: \.self) { hex in
                    let selected = settings.currentColorHex.lowercased() == hex.lowercased()
                    Button { settings.setColor(hex) } label: {
                        Circle().fill(Color(hex: hex)).frame(width: 22, height: 22)
                            .padding(4)
                            .overlay(Circle().stroke(selected ? Color(hex: hex) : .clear, lineWidth: 2))
                            .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .accessibilityLabel("笔色 \(hex)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            } else {
                Slider(value: $settings.eraserRadius, in: ToolSettings.eraserRadiusRange, step: 1)
                    .frame(width: 180).padding(.horizontal, 14)
                    .accessibilityLabel("橡皮半径")
            }
        }
        .padding(.horizontal, 16)
        .buttonStyle(.plain)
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
