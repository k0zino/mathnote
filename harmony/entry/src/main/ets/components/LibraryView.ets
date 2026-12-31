// Notebook library screen: create, open and delete notebooks.

import { NotebookController } from '../model/NotebookController';
import { Notebook } from '../model/Types';
import { formatDateTime } from '../model/Format';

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
        Text('笔记库').fontSize(16).fontColor('#52617a')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 12 })

      Search({ value: this.query, placeholder: '搜索笔记' })
        .backgroundColor('#ffffff')
        .borderRadius(14)
        .height(46)
        .border({ width: 1, color: '#e2e7f0' })
        .margin({ bottom: 14 })
        .onChange((value: string) => {
          this.query = value;
          this.editingId = '';
        })
        .width('100%')
        .padding({ left: 16, right: 16 })

      if (this.storageHint.length > 0) {
        Text(this.storageHint)
          .fontSize(12)
          .fontColor('#d1242f')
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 8 })
      }

      List({ space: 10 }) {
        ListItem() {
          Row() {
            Column({ space: 8 }) {
              Text('新建笔记').fontSize(20).fontWeight(FontWeight.Bold).fontColor('#18243c')
              Text('空白竖版 · A4').fontSize(14).fontColor('#52617a')
              Text('＋').fontSize(21).textAlign(TextAlign.Center).fontColor('#3b64dc')
                .width(32).height(32).borderRadius(16).backgroundColor('#ffffff')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 20 })
            Image($r('app.media.notepaper'))
              .width('55%')
              .constraintSize({ maxWidth: 192 })
              .aspectRatio(192 / 132)
              .alignSelf(ItemAlign.End)
          }
          .width('100%')
          .height(132)
          .linearGradient({ angle: 90, colors: [['#ebf2ff', 0], ['#d6e5ff', 1]] })
          .borderRadius(20)
          .clip(true)
          .onClick(() => { this.handleCreate(); })
        }
        ListItem() {
          Text(`${this.query.trim() ? '搜索结果' : '我的笔记'} · ${this.matches().length}`)
            .fontSize(17).fontWeight(FontWeight.Medium).fontColor('#18243c')
            .margin({ top: 12, bottom: 4 })
        }
        if (this.matches().length === 0) {
          ListItem() {
            Text(this.notebooks.length ? '没有匹配的笔记' : '新建第一本笔记，开始书写')
              .width('100%').textAlign(TextAlign.Center).padding(32).fontColor('#52617a')
          }
        }
        ForEach(this.matches(), (item: Notebook) => {
          ListItem() {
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

                Button('改名')
                  .fontSize(13)
                  .height(40)
                  .backgroundColor('#eef3ff')
                  .fontColor('#1a56db')
                  .margin({ left: 8 })
                  .onClick(() => {
                    this.draft = item.name;
                    this.editingId = item.id;
                  })
                Button('删除')
                  .fontSize(13)
                  .height(40)
                  .backgroundColor('#fff2f3')
                  .fontColor('#d1242f')
                  .margin({ left: 2 })
                  .onClick(() => {
                    this.confirmDelete(item);
                  })
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor('#ffffff')
            .borderRadius(14)
            .border({ width: 1, color: '#e2e7f0' })
          }
        }, (item: Notebook) => `${item.id}-${item.updatedAt}-${item.pages.length}`)
      }
      .layoutWeight(1)
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

    }
    .width('100%')
    .constraintSize({ maxWidth: 1024 })
    .height('100%')
    .backgroundColor('#f7f9fd')
  }
}
