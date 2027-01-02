import SwiftUI

/// The paper's own UIScrollView continues to own every touch that starts on the
/// sheet. Only the toolbar slider and the divider grips move the workspace.
struct PanoramaWorkspace<Notes: View, Chat: View>: View {
    @Binding var state: Panorama
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let notes: (_ width: CGFloat) -> Notes
    @ViewBuilder let chat: (_ side: Bool, _ visible: Bool) -> Chat

    var body: some View {
        GeometryReader { geometry in
            let frame = PaneLayout(width: geometry.size.width, state: state)
            HStack(spacing: frame.gap) {
                notes(frame.note)
                    .workspacePane(width: frame.note, framed: state.open, identifier: "pane-notes")
                    .accessibilityHidden(frame.offset >= frame.note)
                if state.open {
                    chat(false, frame.offset <= frame.mainX + 1 && frame.offset + frame.width >= frame.mainX + frame.main - 1)
                        .workspacePane(width: frame.main, identifier: "pane-main")
                        .accessibilityHidden(frame.offset + frame.width <= frame.mainX ||
                                             frame.offset >= frame.mainX + frame.main)
                    chat(true, frame.offset >= frame.range - 1)
                        .workspacePane(width: frame.side, identifier: "pane-side")
                        .accessibilityHidden(frame.offset + frame.width <= frame.sideX)
                }
            }
            .overlay(alignment: .leading) {
                if state.open {
                    DividerGrip(state: $state, layout: frame, first: true)
                        .offset(x: frame.mainX - frame.gap / 2 - 17)
                    DividerGrip(state: $state, layout: frame, first: false)
                        .offset(x: frame.sideX - frame.gap / 2 - 17)
                }
            }
            .frame(width: frame.total, height: max(0, geometry.size.height - 2 * frame.inset))
            .offset(x: -frame.offset)
            .animation(state.progress != nil || reduceMotion || !state.open || frame.fitted
                       ? nil : .easeInOut(duration: 0.22), value: frame.offset)
            .frame(width: frame.width, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .padding(frame.inset)
        }
        .clipped()
    }
}

private extension View {
    func workspacePane(width: CGFloat, framed: Bool = true, identifier: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: framed ? 16 : 0, style: .continuous)
        return frame(width: width)
            .frame(maxHeight: .infinity)
            .clipShape(shape)
            .contentShape(shape)
            .overlay {
                if framed {
                    shape.strokeBorder(Theme.borderStrong, lineWidth: 1).allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
    }
}

private struct DividerGrip: View {
    @Binding var state: Panorama
    let layout: PaneLayout
    let first: Bool
    @GestureState private var start: PaneLayout?

    var body: some View {
        Capsule().fill(start != nil ? Theme.accent : Color(uiColor: .systemGray2))
            .frame(width: start != nil ? 6 : 4, height: 38)
            .frame(width: 34, height: 92)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($start) { _, initial, _ in initial = initial ?? layout }
                .onChanged { value in
                    state.resize(start ?? layout, first: first, delta: value.translation.width)
                })
            .onTapGesture(count: 2) {
                if layout.fitted { state.fitted = .zero } else { state.wide = .zero }
                state.show(.reading)
            }
            .accessibilityElement()
            .accessibilityLabel(first ? "调整笔记与主对话宽度" : "调整主对话与旁聊宽度")
            .accessibilityValue("\(Int(first ? layout.note : layout.main)) 点")
            .accessibilityAdjustableAction { direction in
                state.resize(layout, first: first, delta: direction == .increment ? 48 : -48)
            }
    }
}

/// The whole 44-point row accepts touches. A drag that begins near the thumb
/// keeps the finger's offset; tapping farther away seeks to the tapped point.
struct PanoramaSlider: View {
    @Binding var state: Panorama
    let width: CGFloat
    @GestureState private var start: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let frame = PaneLayout(width: width, state: state)
        let position = frame.range > 0 ? frame.offset / frame.range :
            (state.focus == .side ? 1 : state.focus == .main || state.focus == .mainStart ? 0.5 : 0)
        let nearSnap = state.progress != nil && Panorama.nearSnapPoint(frame)
        GeometryReader { geometry in
            let track = max(1, geometry.size.width - 24)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(uiColor: .secondaryLabel).opacity(0.78))
                    .frame(width: track, height: 1.5).offset(x: 12)
                ZStack {
                    Circle().fill(Theme.surface)
                        .overlay(Circle().strokeBorder(start == nil && !nearSnap ? Theme.text : Theme.accent, lineWidth: 1.7))
                    if nearSnap {
                        Circle().fill(Theme.accent).frame(width: 4.5, height: 4.5)
                    }
                }
                    .frame(width: 15, height: 15)
                    .scaleEffect(start == nil ? 1 : 1.16)
                    .offset(x: 4.5 + track * position)
                    .animation(reduceMotion || state.progress != nil ? nil : .easeInOut(duration: 0.22), value: position)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($start) { _, origin, _ in origin = origin ?? position }
                .onChanged { value in
                    let base = start ?? position
                    let near = abs(value.startLocation.x - 12 - base * track) <= 12
                    let fraction = near ? base + value.translation.width / track : (value.location.x - 12) / track
                    state.slide(width: width, fraction: fraction)
                }
                .onEnded { _ in state.settleSlider(width: width) })
        }
        .frame(width: width >= 1050 ? 142 : width >= 510 ? 116 : 94, height: 44)
        .accessibilityElement()
        .accessibilityLabel("左右移动视角")
        .accessibilityValue("\(Int(position * 100))%")
        .accessibilityHint("向左看笔记，向右看旁聊。靠近栏边松手可自动对齐")
        .accessibilityAdjustableAction { direction in
            state.slide(width: width, fraction: position + (direction == .increment ? 0.1 : -0.1))
        }
    }
}
