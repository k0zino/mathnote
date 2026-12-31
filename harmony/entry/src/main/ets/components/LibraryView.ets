// Notebook library screen: create, open and delete notebooks.

import { NotebookController } from '../model/NotebookController';
import { Notebook } from '../model/Types';
import { formatDateTime } from '../model/Format';
import { InkCanvas } from './InkCanvas';

@Component
export struct LibraryView {
  @Consume('mathnoteController') controller: NotebookController;
  @Prop @Watch('onLibraryVersionChanged') libraryVersion: number = 0;
  onOpen: (notebookId: string) => void = (notebookId: string) => {};

  @State notebooks: Notebook[] = [];
  @State storageHint: string = '';
  @State query: string = '';
  @State editingId: string = '';
  @State draft: string = '';
  @State columns: number = 1;

  private matches(): Notebook[] {
    const term = this.query.trim().toLowerCase();
    return this.notebooks.filter((item: Notebook) => item.name.toLowerCase().includes(term));
  }

  aboutToAppear(): void {
    this.reload();
  }

  onLibraryVersionChanged(): void {
    this.reload();
  }

  private reload(): void {
    const list = this.controller.notebooks.slice();
    list.sort((a: Notebook, b: Notebook) => b.updatedAt - a.updatedAt);
    this.notebooks = list;
    this.storageHint = this.controller.persistenceFailed ? '本地存储不可用，修改可能无法保存' : '';
  }

  private handleCreate(): void {
    const notebook = this.controller.createNotebook();
    this.onOpen(notebook.id);
  }

  private confirmDelete(item: Notebook): void {
    AlertDialog.show({
      title: '删除笔记',
      message: `确定删除「${item.name}」吗？删除后无法恢复。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#d1242f',
        action: () => {
          this.controller.deleteNotebook(item.id);
          this.reload();
        }
      }
    });
  }

  @Builder
  searchField() {
    Search({ value: this.query, placeholder: '搜索笔记' })
      .backgroundColor('#ffffff')
      .borderRadius(16)
      .height(46)
      .onChange((value: string) => {
        this.query = value;
        this.editingId = '';
      })
      .width(this.columns > 1 ? 280 : '94%')
  }

  build() {
    Column() {
      Row() {
        Image($r('app.media.icon')).width(36).height(36)
        Text('MathNote')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor('#18243c')
          .margin({ left: 10 })
          .layoutWeight(1)
        if (this.columns > 1) {
          this.searchField()
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 12 })

      if (this.columns === 1) {
        this.searchField()
      }

      if (this.storageHint.length > 0) {
        Text(this.storageHint)
          .fontSize(12)
          .fontColor('#d1242f')
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 8 })
      }

      Text(this.query.trim() ? `搜索结果 · ${this.matches().length}` : '笔记库')
        .fontSize(23).fontWeight(FontWeight.Bold).fontColor('#18243c')
        .width('100%').padding(20)
      List({ space: 18 }) {
        if (!this.query.trim()) {
          ListItem() {
            Column({ space: 6 }) {
              if (this.columns > 1) {
                Image($r('app.media.cover_orbit')).width('100%').height(210)
                  .objectFit(ImageFit.Contain).padding(16).backgroundColor('#ebeef4').borderRadius(14)
              }
              Text('＋ 新建笔记').fontSize(17).fontWeight(FontWeight.Medium).fontColor('#3b64dc')
              Text('空白竖版 · A4').fontSize(12).fontColor('#52617a')
            }
            .width('100%').padding({ bottom: 12, top: this.columns > 1 ? 0 : 14 })
            .backgroundColor('#ffffff').borderRadius(14)
            .onClick(() => { this.handleCreate(); })
          }
        }
        if (this.matches().length === 0 && this.query.trim()) {
          ListItem() {
            Text(this.notebooks.length ? '没有匹配的笔记' : '新建第一本笔记，开始书写')
              .width('100%').textAlign(TextAlign.Center).padding(32).fontColor('#52617a')
          }
        }
        ForEach(this.matches(), (item: Notebook) => {
          ListItem() {
            Column() {
              if (this.columns > 1) {
                Stack() {
                  InkCanvas({ pageKey: item.pages[0].id, strokes: item.pages[0].strokes })
                    .hitTestBehavior(HitTestMode.None)
                }
                .width('100%').height(210).borderRadius(14).clip(true)
                .onClick(() => { this.onOpen(item.id); })
              }
              Row() {
                if (this.editingId === item.id) {
                  TextInput({ text: this.draft, placeholder: '笔记名称' })
                    .layoutWeight(1)
                    .onChange((value: string) => { this.draft = value; })
                  Button('取消').fontSize(13).backgroundColor('#edf1f8').fontColor('#52617a')
                    .onClick(() => { this.editingId = ''; })
                  Button('保存').fontSize(13).backgroundColor('#3b64dc')
                    .enabled(this.draft.trim().length > 0)
                    .onClick(() => {
                      this.controller.renameNotebook(item.id, this.draft);
                      this.editingId = '';
                      this.query = '';
                      this.reload();
                    })
                } else {
                  Column() {
                    Text(item.name)
                      .fontSize(17)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#18243c')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${item.pages.length} 页 · 更新于 ${formatDateTime(item.updatedAt)}`)
                      .fontSize(12)
                      .fontColor('#52617a')
                      .margin({ top: 4 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.onOpen(item.id);
                  })

                  SymbolGlyph($r('sys.symbol.more')).fontSize(22).width(44).height(44)
                    .accessibilityText('更多操作')
                    .bindMenu([
                      { value: '重命名', action: () => { this.draft = item.name; this.editingId = item.id; } },
                      { value: '删除笔记', action: () => { this.confirmDelete(item); } }
                    ])
                }
              }
              .width('100%')
              .padding({ left: 12, right: 4, top: 8, bottom: 8 })
            }
            .backgroundColor('#ffffff')
            .borderRadius(14)
          }
        }, (item: Notebook) => `${item.id}-${item.updatedAt}-${item.pages.length}`)
      }
      .lanes(this.columns, 16)
      .layoutWeight(1)
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

    }
    .width('100%')
    .constraintSize({ maxWidth: 1024 })
    .height('100%')
    .backgroundColor('#f7f9fd')
    .onAreaChange((_old: Area, area: Area) => {
      this.columns = Math.max(1, Math.floor(Number(area.width) / 250));
    })
  }
}
