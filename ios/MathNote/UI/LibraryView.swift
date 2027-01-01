import SwiftUI
import UniformTypeIdentifiers

/// Home screen: all saved notebooks as paper-like cards with live page previews.
struct LibraryView: View {
    @EnvironmentObject private var controller: NotebookController
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var renameTarget: NotebookSummary?
    @State private var renameDraft = ""
    @State private var deleteTarget: NotebookSummary?
    @State private var query = ""
    @State private var choosingPDF = false
    @State private var importingPDF = false
    @State private var importError: String?

    private var matches: [NotebookSummary] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return controller.summaries.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }
    }

    private var isRegular: Bool { hSize == .regular }
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: isRegular ? 190 : 158, maximum: 244), spacing: 18, alignment: .top)]
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } })
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isRegular ? 20 : 14) {
                if controller.persistenceFailed {
                    NoticeBanner(text: "保存失败，请检查设备存储空间")
                }

                if matches.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                LazyVGrid(columns: columns, spacing: 16) {
                    if query.isEmpty {
                        Button { controller.createNotebook() } label: {
                            VStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12).fill(Theme.surface2)
                                    Image("cover_orbit").resizable().scaledToFit()
                                        .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                                        .padding(isRegular ? 14 : 10)
                                }
                                .aspectRatio(0.82, contentMode: .fit)
                                Label("新建笔记", systemImage: "plus")
                                    .font(.adwaita(.headline)).foregroundStyle(Theme.accent)
                                Text("空白竖版 · A4").font(.adwaita(.caption)).foregroundStyle(Theme.text2)
                            }
                            .padding(10)
                            .cardBackground(cornerRadius: 16)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.98))
                    }
                    ForEach(matches) { summary in
                        NotebookCard(
                            summary: summary,
                            isRegular: isRegular,
                            onOpen: { controller.openNotebook(summary.id) },
                            onRename: { beginRename(summary) },
                            onDelete: { deleteTarget = summary }
                        )
                    }
                }
            }
            .padding(.horizontal, isRegular ? 32 : 16)
            .padding(.top, isRegular ? 24 : 12)
            .padding(.bottom, 36)
            .frame(maxWidth: 1160, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.surface2.ignoresSafeArea())
        .navigationTitle("笔记库")
        .searchable(text: $query, prompt: "搜索笔记")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    choosingPDF = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.badge.arrow.up")
                        Text("导入 PDF").font(.adwaita(.subheadline).weight(.medium))
                    }
                }
                .accessibilityLabel("导入 PDF")
                .disabled(importingPDF)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("新建笔记", systemImage: "square.and.pencil") {
                    controller.createNotebook()
                }
            }
        }
        .fileImporter(isPresented: $choosingPDF, allowedContentTypes: [.pdf]) { result in
            do { importPDF(try result.get()) }
            catch { importError = "无法打开所选文件，请检查访问权限。" }
        }
        .overlay {
            if importingPDF {
                ZStack {
                    Color.black.opacity(0.04).ignoresSafeArea()
                    ProgressView("正在导入 PDF…").padding(24).background(.regularMaterial, in: .rect(cornerRadius: 18))
                }
            }
        }
        .alert("导入失败", isPresented: Binding(get: { importError != nil },
            set: { if !$0 { importError = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(importError ?? "") }
        .alert("重命名笔记", isPresented: renameAlertBinding, presenting: renameTarget) { target in
            TextField("笔记名称", text: $renameDraft)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") {
                controller.renameNotebook(target.id, to: renameDraft)
                renameTarget = nil
            }
        } message: { _ in
            Text("输入新的笔记名称")
        }
        .alert("删除这本笔记？", isPresented: deleteAlertBinding, presenting: deleteTarget) { target in
            Button("取消", role: .cancel) { deleteTarget = nil }
            Button("删除", role: .destructive) {
                controller.deleteNotebook(target.id)
                deleteTarget = nil
            }
        } message: { target in
            Text("“\(target.name)”的 \(target.pageCount) 页内容将被永久删除，无法撤销。")
        }
    }

    private func beginRename(_ summary: NotebookSummary) {
        renameDraft = summary.name
        renameTarget = summary
    }

    private func importPDF(_ url: URL) {
        importingPDF = true
        Task {
            defer { importingPDF = false }
            do {
                let notebook = try await Task.detached(priority: .userInitiated) {
                    try PDFPaper.prepare(url)
                }.value
                do { try controller.addImportedNotebook(notebook) }
                catch {
                    try? NotebookStore().deleteNotebook(id: notebook.id)
                    throw error
                }
            } catch {
                importError = (error as? PDFImportError)?.errorDescription ?? "请检查文件权限与设备剩余空间。"
            }
        }
    }
}

private struct NotebookCard: View {
    let summary: NotebookSummary
    let isRegular: Bool
    let onOpen: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.surface2)
                    InkThumbnailView(page: summary.previewPage, paper: summary.paper)
                        .aspectRatio(CGFloat(summary.previewPage.width / max(1, summary.previewPage.height)),
                                     contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.11), radius: 5, x: 0, y: 2)
                        .padding(isRegular ? 14 : 10)
                }
                .aspectRatio(0.82, contentMode: .fit)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
            .accessibilityLabel("打开 \(summary.name)")

            HStack(alignment: .top, spacing: 6) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.name)
                            .font(.adwaita(.subheadline).weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                        Text((summary.previewPage.pdf == nil ? "" : "PDF · ") + "\(summary.pageCount) 页 · \(summary.strokeCount) 笔迹")
                            .font(.adwaita(.caption))
                            .foregroundStyle(Theme.text2)
                        Text((summary.isLastOpened ? "上次编辑 " : "更新于 ") + DateText.updated(summary.updatedAt))
                            .font(.adwaita(.caption2))
                            .foregroundStyle(summary.isLastOpened ? Theme.accent : Theme.text3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开 \(summary.name)")

                Menu {
                    Button {
                        onRename()
                    } label: {
                        Label("重命名", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text2)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.surface2))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("更多操作")
            }
        }
        .padding(10)
        .cardBackground(cornerRadius: 16)
    }
}
