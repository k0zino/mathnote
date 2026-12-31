import SwiftUI

/// Home screen: all saved notebooks as paper-like cards with live page previews.
struct LibraryView: View {
    @EnvironmentObject private var controller: NotebookController
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var renameTarget: NotebookSummary?
    @State private var renameDraft = ""
    @State private var deleteTarget: NotebookSummary?
    @State private var query = ""

    private var matches: [NotebookSummary] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return controller.summaries.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }
    }

    private var isRegular: Bool { hSize == .regular }
    private let columns = [
        GridItem(.adaptive(minimum: 140, maximum: 232), spacing: 12, alignment: .top)
    ]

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
                header

                if controller.persistenceFailed {
                    NoticeBanner(text: "保存失败，请检查设备存储空间")
                }

                Text(query.isEmpty ? "我的笔记 · \(controller.summaries.count)" : "搜索结果 · \(matches.count)")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                if matches.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: controller.summaries.isEmpty ? "book.closed" : "magnifyingglass")
                            .font(.title)
                        Text(controller.summaries.isEmpty ? "新建第一本笔记，开始书写" : "没有匹配的笔记")
                        if !query.isEmpty {
                            Button("清除搜索") { query = "" }
                        }
                    }
                    .foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .cardBackground(cornerRadius: 18)
                }
                LazyVGrid(columns: columns, spacing: 16) {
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image("BrandMark").resizable().frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                Text("MathNote").font(.title2.bold()).foregroundStyle(Theme.text)
                Spacer()
                Text("笔记库").font(.headline).foregroundStyle(Theme.text2)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.text2)
                TextField("搜索笔记", text: $query)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 40, height: 44)
                    }
                    .foregroundStyle(Theme.text2)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .cardBackground(cornerRadius: 14)
            Button {
                controller.createNotebook()
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("新建笔记").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("空白竖版 · A4").font(.subheadline).foregroundStyle(Theme.text2)
                    Image(systemName: "plus").font(.headline)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.white))
                }
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: isRegular ? 156 : 132, alignment: .leading)
                .background(alignment: .bottomTrailing) {
                    GeometryReader { geo in
                        Image("NotePaper").resizable().scaledToFit()
                            .frame(width: min(geo.size.width * 0.56, 212))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                }
                .background(LinearGradient(colors: [Color(hex: "#ebf2ff"), Color(hex: "#d6e5ff")],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
            .accessibilityLabel("新建笔记")
        }
        .padding(.top, isRegular ? 8 : 6)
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
                    InkThumbnailView(page: summary.previewPage)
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
                .overlay(alignment: .topLeading) {
                    if summary.isLastOpened {
                        Text("上次编辑")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.accent.opacity(0.13)))
                            .padding(8)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
            .accessibilityLabel("打开 \(summary.name)")

            HStack(alignment: .top, spacing: 6) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Text("\(summary.pageCount) 页 · \(summary.strokeCount) 笔迹")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text2)
                        Text("更新于 " + DateText.updated(summary.updatedAt))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.text3)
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
                        .contentShape(Circle())
                }
                .accessibilityLabel("更多操作")
            }
        }
        .padding(10)
        .cardBackground(cornerRadius: 16)
    }
}
