import SwiftUI

/// Bottom page bar: page indicator, scrollable live thumbnails, add/delete page controls.
/// The page bar renders real miniature previews of each page (shared core geometry).
struct PageBar: View {
    @EnvironmentObject private var controller: NotebookController
    let notebook: Notebook
    let isRegular: Bool

    private var thumbHeight: CGFloat { isRegular ? 58 : 44 }
    private var thumbWidth: CGFloat {
        (thumbHeight * CGFloat(PageMetrics.width / PageMetrics.height)).rounded()
    }

    var body: some View {
        let pages = notebook.pages
        let currentIndex = notebook.currentPageIndex

        HStack(spacing: isRegular ? 14 : 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("页面")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.text3)
                    .tracking(1)
                Text("第 \(currentIndex + 1) / \(pages.count) 页")
                    .font(.system(size: isRegular ? 13 : 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .fixedSize(horizontal: true, vertical: false)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: isRegular ? 8 : 6) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                            thumbnail(page: page,
                                      index: index,
                                      isCurrent: page.id == notebook.currentPageId,
                                      canDelete: pages.count > 1)
                                .id(page.id)
                        }
                        addTile
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 2)
                }
                .onChange(of: notebook.currentPageId) { _, newValue in
                    // Let the strip lay out a freshly added page before scrolling to it.
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
                .onAppear {
                    let current = notebook.currentPageId
                    DispatchQueue.main.async {
                        proxy.scrollTo(current, anchor: .center)
                    }
                }
            }

            if isRegular {
                deleteButton(pagesCount: pages.count)
                addButton
            } else {
                Menu {
                    Button {
                        controller.addPage()
                    } label: {
                        Label("新建页面", systemImage: "plus")
                    }
                    Button(role: .destructive) {
                        controller.deleteCurrentPage()
                    } label: {
                        Label("删除当前页", systemImage: "trash")
                    }
                    .disabled(pages.count <= 1)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text2)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface2)
                        )
                }
                .accessibilityLabel("页面操作")
            }
        }
        .padding(.horizontal, isRegular ? 18 : 12)
        .frame(height: isRegular ? 96 : 70)
        .frame(maxWidth: .infinity)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func thumbnail(page: NotePage, index: Int, isCurrent: Bool, canDelete: Bool) -> some View {
        Button {
            controller.selectPage(page.id)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                InkThumbnailView(page: page)
                    .frame(width: thumbWidth, height: thumbHeight)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(isCurrent ? Theme.accent : Theme.borderStrong.opacity(0.85),
                                          lineWidth: isCurrent ? 2 : 1)
                    )
                if isCurrent {
                    Text("\(index + 1)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.accent))
                        .offset(x: 3, y: 3)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isCurrent ? Theme.accent.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
        .contextMenu {
            Button(role: .destructive) {
                controller.deletePage(page.id)
            } label: {
                Label("删除页面", systemImage: "trash")
            }
            .disabled(!canDelete)
        }
        .accessibilityLabel("第 \(index + 1) 页")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var addTile: some View {
        Button {
            controller.addPage()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: isRegular ? 15 : 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: thumbWidth, height: thumbHeight)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Theme.accent.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
        .accessibilityLabel("新建页面")
    }

    private func deleteButton(pagesCount: Int) -> some View {
        let enabled = pagesCount > 1
        return Button {
            controller.deleteCurrentPage()
        } label: {
            Label("删除本页", systemImage: "trash")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? Theme.text2 : Theme.text3.opacity(0.45))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface2)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
        .disabled(!enabled)
        .accessibilityLabel("删除本页")
    }

    private var addButton: some View {
        Button {
            controller.addPage()
        } label: {
            Label("新建页面", systemImage: "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
        .accessibilityLabel("新建页面")
    }
}
