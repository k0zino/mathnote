import SwiftUI

/// Keep tools above the page and move thumbnails to the side in wide windows.
struct EditorView: View {
    @EnvironmentObject private var controller: NotebookController
    @EnvironmentObject private var settings: ToolSettings
    @Environment(\.horizontalSizeClass) private var hSize

    let notebook: Notebook

    @State private var showSettings = false
    @State private var showClearConfirm = false
    @State private var showRename = false
    @State private var renameDraft = ""
    @State private var isDrawing = false
    @State private var focused = false

    private var isRegular: Bool { hSize == .regular }
    private var currentPage: NotePage { notebook.currentPage }
    private var pageKey: String { "\(notebook.id)|\(notebook.currentPageId)" }

    private var canvasConfig: InkCanvasConfig {
        InkCanvasConfig(
            tool: settings.tool,
            colorHex: settings.currentColorHex,
            size: settings.currentSize,
            eraserRadius: settings.eraserRadius,
            allowFingerDrawing: settings.allowFingerDrawing,
            bottomClearance: 12,
            sidePadding: isRegular ? 36 : 12
        )
    }

    private var showEmptyHint: Bool {
        !focused && currentPage.strokes.isEmpty && !isDrawing && settings.tool != .eraser && !showSettings
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ToolPalette(showSettings: $showSettings, isRegular: isRegular)
            GeometryReader { geo in
                let sidebar = geo.size.width >= 780 && geo.size.width > geo.size.height
                let layout = sidebar ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    if sidebar && !focused {
                        PageBar(notebook: notebook, isRegular: isRegular, sidebar: true)
                    }
                    canvasArea
                    if !sidebar && !focused {
                        PageBar(notebook: notebook, isRegular: isRegular)
                    }
                }
            }
        }
        .background(Theme.desk.ignoresSafeArea())
        .alert("清空当前页？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                controller.clearCurrentPage()
            }
        } message: {
            Text("当前页的 \(currentPage.strokes.count) 条笔迹将被清除，之后可用“撤销”恢复。")
        }
        .alert("重命名笔记", isPresented: $showRename) {
            TextField("笔记名称", text: $renameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                controller.renameCurrentNotebook(to: renameDraft)
            }
        } message: {
            Text("输入新的笔记名称")
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: isRegular ? 8 : 4) {
            Button {
                controller.closeNotebook()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                    if isRegular {
                        Text("笔记库")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .foregroundStyle(Theme.text2)
                .padding(.horizontal, isRegular ? 10 : 4)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.surface2.opacity(isRegular ? 1 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .accessibilityLabel("返回笔记库")

            Button {
                renameDraft = notebook.name
                showRename = true
            } label: {
                HStack(spacing: 4) {
                    Text(notebook.name)
                        .font(.system(size: isRegular ? 18 : 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.text3)
                }
                .padding(.horizontal, 6)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.97))
            .accessibilityLabel("重命名笔记 \(notebook.name)")

            Spacer(minLength: 4)

            BarIconButton(symbol: focused ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                          label: focused ? "显示页面" : "专注书写", tint: Theme.accent) {
                focused.toggle()
            }
            BarIconButton(symbol: "arrow.uturn.backward", label: "撤销",
                          showsLabel: isRegular, enabled: controller.canUndo, tint: Theme.text) {
                controller.undo()
            }
            BarIconButton(symbol: "arrow.uturn.forward", label: "重做",
                          showsLabel: isRegular, enabled: controller.canRedo, tint: Theme.text) {
                controller.redo()
            }
            BarIconButton(symbol: "trash", label: "清空",
                          showsLabel: isRegular, enabled: !currentPage.strokes.isEmpty, tint: Theme.danger) {
                showClearConfirm = true
            }
        }
        .padding(.horizontal, isRegular ? 14 : 8)
        .frame(height: isRegular ? 54 : 48)
        .frame(maxWidth: .infinity)
        .background(Theme.surface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    // MARK: Canvas + overlays

    private var canvasArea: some View {
        ZStack(alignment: .bottom) {
            InkCanvasRepresentable(
                pageKey: pageKey,
                page: currentPage,
                token: controller.canvasRevision,
                config: canvasConfig,
                onCommit: { strokes in
                    controller.commitPageStrokes(strokes)
                },
                onDrawingActive: { active in
                    // UIKit can report state changes while SwiftUI is updating the view
                    // (e.g. a page reload aborting an in-flight stroke), so hop to the next turn.
                    DispatchQueue.main.async {
                        if isDrawing != active {
                            isDrawing = active
                        }
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showEmptyHint {
                emptyHint
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if controller.persistenceFailed {
                NoticeBanner(text: "保存失败，请检查设备存储空间")
                    .frame(maxWidth: 430)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                    .allowsHitTesting(false)
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.15), value: showEmptyHint)
    }

    private var emptyHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(Theme.text3)
            Text("在纸面上书写")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text2)
            Text(settings.allowFingerDrawing
                 ? "使用手指或 Apple Pencil 均可书写"
                 : "使用 Apple Pencil 书写，手指拖动页面")
                .font(.system(size: 12))
                .foregroundStyle(Theme.text3)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .allowsHitTesting(false)
    }
}
