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
    @State private var pagesOpen = false
    @AppStorage("mathnote.grid") private var grid = false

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
            paperGrid: grid,
            bottomClearance: 12,
            sidePadding: isRegular ? 36 : 12
        )
    }

    private var showEmptyHint: Bool {
        !focused && currentPage.strokes.isEmpty && !isDrawing && settings.tool != .eraser && !showSettings
    }

    var body: some View {
        GeometryReader { geo in
            let sidebar = geo.size.width >= 700
            VStack(spacing: 0) {
                if !focused {
                    ToolPalette(showSettings: $showSettings, isRegular: isRegular)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                }
                HStack(spacing: 0) {
                    if sidebar && pagesOpen {
                        PageBar(notebook: notebook, isRegular: isRegular, sidebar: true)
                    }
                    canvasArea
                }
                if !sidebar && pagesOpen {
                    PageBar(notebook: notebook, isRegular: false)
                }
            }
        }
        .background(Theme.desk.ignoresSafeArea())
        .navigationTitle(notebook.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar { editorTools }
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

    @ToolbarContentBuilder
    private var editorTools: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Toggle(isOn: $pagesOpen) {
                Label("页面缩略图", systemImage: "sidebar.left")
            }
            .toggleStyle(.button)
        }
        if isRegular {
            ToolbarItem(placement: .principal) {
                Button {
                    renameDraft = notebook.name
                    showRename = true
                } label: {
                    VStack(spacing: 1) {
                        Text(notebook.name).font(.headline).lineLimit(1)
                        Text("第 \(notebook.currentPageIndex + 1) / \(notebook.pages.count) 页")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("撤销", systemImage: "arrow.uturn.backward") { controller.undo() }
                .disabled(!controller.canUndo).keyboardShortcut("z")
            Button("重做", systemImage: "arrow.uturn.forward") { controller.redo() }
                .disabled(!controller.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
            if isRegular {
                Button("新建页面", systemImage: "doc.badge.plus") { controller.addPage() }
            }
            Menu("更多", systemImage: "ellipsis.circle") {
                Section {
                    Button("重命名笔记", systemImage: "pencil") { renameDraft = notebook.name; showRename = true }
                    Button("新建页面", systemImage: "doc.badge.plus") { controller.addPage() }
                }
                Section {
                    Toggle("仅 Apple Pencil", systemImage: "applepencil", isOn: Binding(
                        get: { !settings.allowFingerDrawing }, set: { settings.allowFingerDrawing = !$0 }))
                    Toggle("显示方格", systemImage: "square.grid.3x3", isOn: $grid)
                    Button(focused ? "显示工具栏" : "专注书写", systemImage: "pencil.tip") {
                        pagesOpen = false; focused.toggle()
                    }
                }
                Button("清空笔迹", systemImage: "trash", role: .destructive) { showClearConfirm = true }
                    .disabled(currentPage.strokes.isEmpty)
            }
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
        .environment(\.colorScheme, .light)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .allowsHitTesting(false)
    }
}
