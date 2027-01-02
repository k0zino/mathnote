import SwiftUI

/// Keep tools above the page and move thumbnails to the side in wide windows.
struct EditorView: View {
    @EnvironmentObject private var controller: NotebookController
    @EnvironmentObject private var settings: ToolSettings
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dynamicTypeSize) private var typeSize

    let notebook: Notebook

    @State private var showSettings = false
    @State private var showClearConfirm = false
    @State private var showRename = false
    @State private var showJump = false
    @State private var jumpText = ""
    @State private var renameDraft = ""
    @State private var isDrawing = false
    @State private var focused = false
    @State private var pagesOpen = false
    @State private var showPaper = false
    @State private var fitWidth = true
    @State private var fitRequest = 0
    @State private var zoomSteps = 0
    @State private var zoomPercent = 100
    @State private var revealSource: QuestionSource?
    @State private var revealRequest = 0
    @StateObject private var account = StudyAccount()
    @StateObject private var assistant = StudyAssistant()
    @StateObject private var side = StudyAssistant()
    @State private var panorama = Panorama()
    @State private var selectSide = false
    @State private var selecting = false
    @State private var selectionError = false

    private var isRegular: Bool { hSize == .regular }
    private var currentPage: NotePage { notebook.currentPage }

    private var canvasConfig: InkCanvasConfig {
        InkCanvasConfig(
            tool: settings.tool,
            colorHex: settings.currentColorHex,
            size: settings.currentSize,
            eraserRadius: settings.eraserRadius,
            allowFingerDrawing: settings.allowFingerDrawing,
            selecting: selecting,
            paper: notebook.paper,
            fitWidth: fitWidth,
            fitRequest: fitRequest,
            zoomSteps: zoomSteps,
            revealSource: revealSource,
            revealRequest: revealRequest,
            sidePadding: isRegular ? 20 : 12
        )
    }

    private var showEmptyHint: Bool {
        !focused && notebook.pages.count == 1 && currentPage.pdf == nil && currentPage.strokes.isEmpty && !isDrawing
            && settings.tool != .eraser && !showSettings && !selecting
    }

    var body: some View {
        GeometryReader { geo in
            let inline = isRegular && geo.size.width >= 840 && typeSize <= .xLarge
            let short = inline && geo.size.width < (panorama.open ? 1390 : 1260)
            VStack(spacing: 0) {
                if !focused && !inline {
                    ToolPalette(showSettings: $showSettings, selecting: $selecting, isRegular: isRegular)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                }
                PanoramaWorkspace(state: $panorama) { width in
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            if width >= 660 && pagesOpen {
                                PageBar(notebook: notebook, isRegular: isRegular, sidebar: true)
                            }
                            canvasArea
                        }
                        if width < 660 && pagesOpen {
                            PageBar(notebook: notebook, isRegular: false)
                        }
                    }
                } chat: { isSide, visible in
                    studyPanel(isSide: isSide, visible: visible)
                }
            }
            .toolbar { editorTools(inline: inline, short: short, width: geo.size.width) }
        }
        .onDisappear { assistant.stop(); side.stop() }
        .onChange(of: pagesOpen) { if pagesOpen && panorama.open { panorama.show(.notes) } }
        .background(Theme.desk.ignoresSafeArea())
        .background {
            if #available(iOS 26.0, *) {
                WritingNavigationGuard().allowsHitTesting(false)
            }
        }
        .navigationTitle(notebook.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .alert("没有取得选区", isPresented: $selectionError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请确认页面已加载，在题目周围画圈或沿对角线拖动框选。")
        }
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
        .alert("跳转到页码", isPresented: $showJump) {
            TextField("1 – \(notebook.pages.count)", text: $jumpText)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("跳转") {
                let trimmed = jumpText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let n = Int(trimmed), n >= 1, n <= notebook.pages.count {
                    controller.selectPage(notebook.pages[n - 1].id)
                }
            }
        } message: {
            Text("输入 1 到 \(notebook.pages.count) 之间的页码")
        }
    }

    // MARK: Top bar

    private func startSelection(forSide: Bool) {
        if panorama.open { panorama.show(.notes) }
        selectSide = forSide
        selecting = true
    }

    private func studyPanel(isSide: Bool, visible: Bool) -> some View {
        let chat = isSide ? side : assistant
        return StudyPanel(assistant: chat, account: account, side: isSide, visible: visible,
                          canBranch: side.pending == nil, latest: assistant.turns.last,
                          branch: { turn in
            side.reference = turn
            side.showSettings = false
            side.error = nil
            panorama.show(.side)
        }, locate: { turn in
            assistant.locate = turn.id
            assistant.showSettings = false
            panorama.show(.main)
        }, select: { startSelection(forSide: isSide) }, reveal: { source in
            guard notebook.pages.contains(where: { $0.id == source.pageID }) else {
                chat.error = "原页已被删除"
                return
            }
            controller.followPage(source.pageID, settled: true)
            revealSource = source
            revealRequest += 1
            panorama.show(.notes)
        }, clear: {
            chat.clear()
            if !isSide { side.reference = nil }
        }, close: {
            if isSide { panorama.fit = false; panorama.show(.reading) } else { panorama.open = false }
        }, bringForward: {
            if !visible { panorama.show(isSide ? .side : .main) }
        })
    }

    @ToolbarContentBuilder
    private func editorTools(inline: Bool, short: Bool, width: CGFloat) -> some ToolbarContent {
        if !panorama.open || width >= 510 {
            ToolbarItem(placement: .topBarLeading) {
                Toggle(isOn: $pagesOpen) {
                    Label("页面缩略图", systemImage: "sidebar.left")
                }
                .toggleStyle(.button)
                .tint(pagesOpen ? Theme.accent : .primary)
            }
        }
        if panorama.open {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .topBarLeading) {
                    PanoramaSlider(state: $panorama, width: width)
                }.sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarLeading) {
                    PanoramaSlider(state: $panorama, width: width)
                }
            }
        }
        if isRegular && (!short || focused) && (!panorama.open || width >= 1150) {
            ToolbarItem(placement: .principal) {
                Button {
                    renameDraft = notebook.name
                    showRename = true
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(notebook.name).font(.adwaita(.headline)).lineLimit(1).truncationMode(.middle)
                        Text("第 \(notebook.currentPageIndex + 1) / \(notebook.pages.count) 页")
                            .font(.adwaita(.caption2)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: inline ? 112 : 236, alignment: .leading)
                }.buttonStyle(.plain)
            }
        }
        if inline && !focused {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .secondaryAction) {
                    ToolPalette(showSettings: $showSettings, selecting: $selecting, isRegular: isRegular, compactInline: short).fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .secondaryAction) {
                    ToolPalette(showSettings: $showSettings, selecting: $selecting, isRegular: isRegular, compactInline: short).fixedSize()
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Toggle("圈选提问", systemImage: "lasso", isOn: Binding(
                get: { selecting },
                set: { enabled in
                    if enabled { startSelection(forSide: false) }
                    else { selecting = false }
                }))
                .toggleStyle(.button)
                .tint(selecting ? Theme.accent : .primary)
                .disabled(!selecting && assistant.pending != nil)
            if !isRegular { assistantButton }
            Button("撤销", systemImage: "arrow.uturn.backward") { controller.undo() }
                .disabled(!controller.canUndo).keyboardShortcut("z").tint(.primary)
            if isRegular {
                Button("重做", systemImage: "arrow.uturn.forward") { controller.redo() }
                    .disabled(!controller.canRedo).keyboardShortcut("z", modifiers: [.command, .shift]).tint(.primary)
                Toggle("仅 Apple Pencil", systemImage: settings.allowFingerDrawing ? "hand.draw" : "applepencil",
                       isOn: pencilOnly)
                    .toggleStyle(.button)
                    .accessibilityHint("开启后，单指上下滚动，双指移动或缩放纸张")
                    .tint(settings.allowFingerDrawing ? .primary : Theme.accent)
            }
            Button("纸张与缩放", systemImage: "square.grid.3x3") { showPaper = true }
                .tint(.primary)
                .accessibilityValue("\(notebook.paper.label)，\(zoomPercent)%")
                .popover(isPresented: $showPaper) {
                    paperPicker.presentationCompactAdaptation(.popover)
                }
            if isRegular { assistantButton }
            Menu("更多", systemImage: "ellipsis.circle") {
                if panorama.open {
                    Section {
                        if width >= 920 {
                            Button(panorama.fit ? "全景滚动" : "三栏同屏",
                                   systemImage: panorama.fit ? "rectangle.split.2x1" : "rectangle.split.3x1") {
                                panorama.fit.toggle()
                                panorama.progress = nil
                            }
                        }
                        Button("回到笔记", systemImage: "book") { panorama.show(.notes) }
                        Button("主对话", systemImage: "sparkles") { panorama.show(.main) }
                        Button("旁聊", systemImage: "arrow.turn.down.right") { panorama.show(.side) }
                        Button("恢复默认宽度", systemImage: "arrow.counterclockwise") {
                            if panorama.fit && width >= 920 { panorama.fitted = .zero }
                            else { panorama.wide = .zero }
                            panorama.show(.reading)
                        }
                    }
                }
                Section {
                    if panorama.open && width < 510 {
                        Toggle("页面缩略图", systemImage: "sidebar.left", isOn: $pagesOpen)
                    }
                    if !isRegular {
                        Button("重做", systemImage: "arrow.uturn.forward") { controller.redo() }
                            .disabled(!controller.canRedo)
                    }
                    Button("跳转到页码", systemImage: "arrow.right.to.line") { jumpText = "\(notebook.currentPageIndex + 1)"; showJump = true }
                    Button("重命名笔记", systemImage: "pencil") { renameDraft = notebook.name; showRename = true }
                    Button("新建页面", systemImage: "doc.badge.plus") { controller.addPage() }
                }
                Section {
                    Toggle("仅 Apple Pencil", systemImage: "applepencil", isOn: pencilOnly)
                    Button(focused ? "显示工具栏" : "专注书写", systemImage: "pencil.tip") {
                        pagesOpen = false; focused.toggle()
                    }
                }
                Button("清空笔迹", systemImage: "trash", role: .destructive) { showClearConfirm = true }
                    .disabled(currentPage.strokes.isEmpty)
            }
            .tint(.primary)
        }
    }

    private var pencilOnly: Binding<Bool> {
        Binding(get: { !settings.allowFingerDrawing }, set: { settings.allowFingerDrawing = !$0 })
    }

    private var assistantButton: some View {
        Toggle("AI 助手", systemImage: "sparkles", isOn: Binding(
            get: { panorama.open },
            set: { open in
                if open { pagesOpen = false; panorama.show(.reading) }
                else { panorama.open = false }
            }))
            .toggleStyle(.button)
            .tint(Theme.accent)
    }

    private var paperPicker: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("笔记纸张").font(.adwaita(.headline))
            if currentPage.pdf != nil {
                Text("仅应用于空白页和新增页，保留 PDF 原稿。").font(.adwaita(.caption)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(Paper.allCases) { paper in
                    let selected = notebook.paper == paper
                    Button {
                        controller.setPaper(paper)
                        showPaper = false
                    } label: {
                        VStack(spacing: 8) {
                            InkThumbnailView(page: NotePage.blank(), paper: paper)
                                .frame(width: 52, height: 74)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(selected ? Theme.accent : Color.secondary.opacity(0.4),
                                                      lineWidth: selected ? 2 : 0.75)
                                }
                            Text(paper.label).font(.adwaita(.subheadline)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(selected ? Theme.accent : Color.primary)
                        .frame(width: 78)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(paper.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Divider()
            HStack {
                Button { zoomSteps -= 1 } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }
                .accessibilityLabel("缩小纸张")
                Spacer()
                Text("\(zoomPercent)%").font(.adwaita(.body).monospacedDigit())
                Spacer()
                Button { zoomSteps += 1 } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }
                .accessibilityLabel("放大纸张")
                .disabled(zoomPercent >= Int(InkCanvasView.maxZoom * 100))
            }
            .buttonStyle(.borderless)
            HStack {
                Button("适宽书写") { setFitWidth(true) }.frame(maxWidth: .infinity)
                Button("显示整页") { setFitWidth(false) }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .frame(width: 250)
        .padding(18)
    }

    private func setFitWidth(_ wide: Bool) {
        fitWidth = wide
        fitRequest &+= 1
        showPaper = false
    }

    private func handlePencil(_ action: UIPencilPreferredAction) {
        selecting = false
        if action == .switchEraser {
            showSettings = false
            settings.toggleEraser()
        } else if action == .switchPrevious {
            showSettings = false
            settings.switchPrevious()
        } else if action == .showColorPalette || action == .showInkAttributes {
            if action == .showColorPalette && settings.tool == .eraser { settings.toggleEraser() }
            focused = false
            showSettings = true
        } else if #available(iOS 17.5, *), action == .showContextualPalette {
            focused = false
            showSettings = true
        }
    }

    // MARK: Canvas + overlays

    private var canvasArea: some View {
        ZStack(alignment: .bottom) {
            InkCanvasRepresentable(
                notebook: controller.currentNotebook ?? notebook,
                token: controller.canvasRevision,
                jump: controller.pageJump,
                config: canvasConfig,
                onCommit: { pageID, strokes in controller.commitPageStrokes(strokes, on: pageID) },
                onRead: { pageID, settled in controller.followPage(pageID, settled: settled) },
                onAppend: { controller.addPage() },
                onZoom: { zoomPercent = $0 },
                onSelection: { page, index, points, scale in
                    if let clip = QuestionClip(page: page, number: index + 1,
                                               paper: notebook.paper, points: points, pageScale: scale) {
                        controller.followPage(page.id, settled: true)
                        let chat = selectSide ? side : assistant
                        chat.clip = clip
                        chat.error = nil
                        chat.showSettings = false
                        selecting = false
                        pagesOpen = false
                        panorama.show(selectSide ? .side : .reading)
                    } else {
                        selectionError = true
                    }
                },
                onPencilAction: handlePencil,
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
            if selecting && !isDrawing {
                Button { selecting = false } label: {
                    HStack {
                        Image(systemName: "lasso")
                        Text("用笔或手指圈住题目或拖动框选")
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .font(.adwaita(.subheadline)).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain).padding(.bottom, 12)
                .accessibilityLabel("取消圈选")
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
                .font(.adwaita(.subheadline).weight(.semibold))
                .foregroundStyle(Theme.text2)
            Text(settings.allowFingerDrawing
                 ? "使用手指或 Apple Pencil 均可书写"
                 : "使用 Apple Pencil 书写，手指拖动页面")
                .font(.adwaita(.caption))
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

/// iPadOS 26 can treat a horizontal stroke anywhere on the paper as Back.
/// Suspend only the full-content gesture while editing; keep edge navigation.
@available(iOS 26.0, *)
private struct WritingNavigationGuard: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        private weak var suspended: UIGestureRecognizer?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let pop = navigationController?.interactiveContentPopGestureRecognizer,
                  pop.isEnabled else { return }
            suspended = pop
            pop.isEnabled = false
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restoreGesture()
        }

        func restoreGesture() {
            suspended?.isEnabled = true
            suspended = nil
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreGesture()
    }
}
