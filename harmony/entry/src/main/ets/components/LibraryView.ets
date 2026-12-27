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
        Column() {
          Text('MathNote')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor('#1f2328')
          Text('手写数学笔记 · 鸿蒙版')
            .fontSize(13)
            .fontColor('#8a8577')
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('＋ 新建')
          .fontSize(14)
          .height(38)
          .backgroundColor('#1f2328')
          .fontColor('#ffffff')
          .onClick(() => {
            this.handleCreate();
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 12 })

      if (this.storageHint.length > 0) {
        Text(this.storageHint)
          .fontSize(12)
          .fontColor('#d1242f')
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 8 })
      }

      List({ space: 10 }) {
        ForEach(this.notebooks, (item: Notebook) => {
          ListItem() {
            Row() {
              Column() {
                Text(item.name)
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#1f2328')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${item.pages.length} 页 · 更新于 ${formatDateTime(item.updatedAt)}`)
                  .fontSize(12)
                  .fontColor('#8a8577')
                  .margin({ top: 4 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .onClick(() => {
                this.onOpen(item.id);
              })

              Button('打开')
                .fontSize(13)
                .height(34)
                .backgroundColor('#eef3ff')
                .fontColor('#1a56db')
                .margin({ left: 8 })
                .onClick(() => {
                  this.onOpen(item.id);
                })
              Button('删除')
                .fontSize(13)
                .height(34)
                .backgroundColor('#f1efe9')
                .fontColor('#d1242f')
                .margin({ left: 2 })
                .onClick(() => {
                  this.confirmDelete(item);
                })
            }
            .width('100%')
            .padding(14)
            .backgroundColor('#ffffff')
            .borderRadius(14)
            .border({ width: 1, color: '#ece8de' })
          }
        }, (item: Notebook) => `${item.id}-${item.updatedAt}-${item.pages.length}`)
      }
      .layoutWeight(1)
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

      Text('820 × 1160 文档坐标 · 压感笔 / 圆珠笔 / 钢笔 / 荧光笔 / 橡皮 · 自动保存')
        .fontSize(11)
        .fontColor('#a09a8c')
        .padding({ left: 16, right: 16, top: 6, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#f6f4ef')
  }
}
