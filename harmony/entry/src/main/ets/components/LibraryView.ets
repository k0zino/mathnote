// Notebook library: browse page previews, search titles and manage notebooks.

import { common } from '@kit.AbilityKit';
import { NotebookController } from '../model/NotebookController';
import { choosePdf, importPdf, PdfImportError } from '../model/PdfPaper';
import { Notebook, NotePage } from '../model/Types';
import { formatDateTime } from '../model/Format';
import { InkCanvas } from './InkCanvas';

// The system repositions the whole dialog above the input method, including
// both actions. In a grid, keyboard avoidance only protects the TextInput.
@CustomDialog
struct RenameNotebookDialog {
  controller?: CustomDialogController;
  @State draft: string = '';
  onSave: (name: string) => void = () => {};

  private submit(): void {
    const name = this.draft.trim();
    if (name) {
      this.onSave(name);
      this.controller?.close();
    }
  }

  build() {
    Column({ space: 16 }) {
      Text('重命名笔记').fontSize(20).fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
      TextInput({ text: this.draft, placeholder: '笔记名称' })
        .width('100%').height(48).defaultFocus(true).selectAll(true).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { this.draft = value; })
        .onSubmit(() => { this.submit(); })
      Row({ space: 12 }) {
        Button('取消').layoutWeight(1).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => { this.controller?.close(); })
        Button('保存').layoutWeight(1).height(44).enabled(this.draft.trim().length > 0)
          .onClick(() => { this.submit(); })
      }
      .width('100%')
    }
    .width('100%').padding({ left: 24, right: 24, top: 24, bottom: 16 })
  }
}

@Component
export struct LibraryView {
  @Consume('mathnoteController') controller: NotebookController;
  @Prop @Watch('onLibraryVersionChanged') libraryVersion: number = 0;
  onOpen: (notebookId: string) => void = (notebookId: string) => {};

  @State notebooks: Notebook[] = [];
  @State storageHint: string = '';
  @State query: string = '';
  @State importing: boolean = false;
  private choosing: boolean = false;
  private renameDialog?: CustomDialogController;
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

  private async openPdf(): Promise<void> {
    if (this.choosing) {
      return;
    }
    this.choosing = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const uri = await choosePdf(context);
      if (!uri) {
        return;
      }
      this.importing = true;
      const notebook = await importPdf(context.filesDir, uri);
      if (!this.controller.addImportedNotebook(notebook)) {
        throw new PdfImportError('保存失败，请检查设备存储空间');
      }
      this.onOpen(notebook.id);
    } catch (err) {
      this.getUIContext().showAlertDialog({
        title: '导入失败',
        message: err instanceof PdfImportError ? err.message : '无法读取 PDF，请检查文件是否完整、未加密且允许访问。',
        confirm: { value: '好', action: () => {} }
      });
    } finally {
      this.importing = false;
      this.choosing = false;
    }
  }

  private rename(item: Notebook): void {
    this.renameDialog = new CustomDialogController({
      builder: RenameNotebookDialog({
        draft: item.name,
        onSave: (name: string) => {
          this.controller.renameNotebook(item.id, name);
          this.query = '';
          this.reload();
        }
      }),
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.renameDialog.open();
  }

  private matchStart(name: string): number {
    return name.toLowerCase().indexOf(this.query.trim().toLowerCase());
  }

  private matchEnd(name: string): number {
    return this.matchStart(name) + this.query.trim().length;
  }

  private confirmDelete(item: Notebook): void {
    this.getUIContext().showAlertDialog({
      title: '删除笔记',
      message: `确定删除「${item.name}」吗？删除后无法恢复。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('sys.color.warning'),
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
      .backgroundColor($r('sys.color.comp_background_list_card'))
      .borderRadius(16)
      .height(46)
      .onChange((value: string) => { this.query = value; })
      .width(this.columns > 1 ? 280 : '94%')
  }

  @Builder
  title(name: string) {
    Text() {
      if (this.query.trim()) {
        Span(name.slice(0, this.matchStart(name)))
        Span(name.slice(this.matchStart(name), this.matchEnd(name))).fontColor($r('sys.color.font_emphasize'))
        Span(name.slice(this.matchEnd(name)))
      } else {
        Span(name)
      }
    }
    .fontSize(17)
    .fontWeight(FontWeight.Medium)
    .fontColor($r('sys.color.font_primary'))
    .maxLines(this.query.trim() ? 2 : 1)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  build() {
    Column() {
      Row() {
        Image($r('app.media.icon')).width(36).height(36)
        Text('MathNote')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .margin({ left: 10 })
          .layoutWeight(1)
        if (this.columns >= 3) {
          this.searchField()
        }
        Button('导入 PDF').fontSize(15).height(44).margin({ left: 10 }).id('import-pdf')
          .buttonStyle(ButtonStyleMode.NORMAL).onClick(() => { this.openPdf(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 12 })

      if (this.columns < 3) {
        this.searchField()
      }

      if (this.importing) {
        Progress({ value: 0, type: ProgressType.Linear }).width('96%')
        Text('正在导入 PDF…').fontSize(14).fontColor($r('sys.color.font_secondary')).padding(6)
      }
      if (this.storageHint.length > 0) {
        Text(this.storageHint)
          .fontSize(12)
          .fontColor($r('sys.color.warning'))
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 8 })
      }

      Text(this.query.trim() ? `找到 ${this.matches().length} 本笔记` : '笔记库')
        .fontSize(23).fontWeight(FontWeight.Bold).fontColor($r('sys.color.font_primary'))
        .width('100%').padding(20)
      List({ space: this.query.trim() ? 8 : 18 }) {
        if (!this.query.trim()) {
          ListItem() {
            Column({ space: 6 }) {
              if (this.columns > 1) {
                Image($r('app.media.cover_orbit')).width('100%').height(210)
                  .objectFit(ImageFit.Contain).padding(16).backgroundColor($r('sys.color.comp_background_tertiary'))
                  .borderRadius(14)
              }
              Text('＋ 新建笔记').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_emphasize'))
              Text('空白竖版 · A4').fontSize(12).fontColor($r('sys.color.font_secondary'))
            }
            .width('100%').padding({ bottom: 12, top: this.columns > 1 ? 0 : 14 })
            .backgroundColor($r('sys.color.comp_background_list_card')).borderRadius(14)
            .onClick(() => { this.handleCreate(); })
          }
        }
        if (this.matches().length === 0 && this.query.trim()) {
          ListItem() {
            Text(this.notebooks.length ? '没有匹配的笔记' : '新建第一本笔记，开始书写')
              .width('100%').textAlign(TextAlign.Center).padding(32).fontColor($r('sys.color.font_secondary'))
          }
        }
        ForEach(this.matches(), (item: Notebook) => {
          ListItem() {
            Column() {
              if (this.columns > 1 && !this.query.trim()) {
                Stack() {
                  InkCanvas({ documentId: item.id, readPages: (): NotePage[] => [item.pages[0]], paper: item.paper })
                    .hitTestBehavior(HitTestMode.None)
                }
                .width('100%').height(210).padding(12).borderRadius(14).clip(true)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .onClick(() => { this.onOpen(item.id); })
              }
              Row() {
                // Keep the result title above the keyboard in landscape.
                if (this.query.trim()) {
                  Stack() {
                    InkCanvas({ documentId: item.id, readPages: (): NotePage[] => [item.pages[0]], paper: item.paper })
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .width(48).height(64).margin({ right: 12 })
                  .onClick(() => { this.onOpen(item.id); })
                }
                Column() {
                  this.title(item.name)
                  Text(`${item.pages[0].pdfIndex >= 0 ? 'PDF · ' : ''}${item.pages.length} 页 · 更新于 ${formatDateTime(item.updatedAt)}`)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                    .margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .justifyContent(FlexAlign.Center)
                .constraintSize({ minHeight: this.query.trim() ? 64 : 44 })
                .layoutWeight(1)
                .onClick(() => { this.onOpen(item.id); })

                SymbolGlyph($r('sys.symbol.more')).fontSize(22).width(44).height(44)
                  .fontColor([$r('sys.color.icon_primary')])
                  .accessibilityText('更多操作')
                  .bindMenu([
                    { value: '重命名', action: () => { this.rename(item); } },
                    { value: '删除笔记', action: () => { this.confirmDelete(item); } }
                  ])
              }
              .width('100%')
              .padding({ left: 12, right: 4, top: 8, bottom: 8 })
            }
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(14)
          }
        }, (item: Notebook) => `${item.id}-${item.updatedAt}-${item.pages.length}`)
      }
      .lanes(this.query.trim() ? 1 : this.columns, 16)
      .layoutWeight(1)
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

    }
    .width('100%')
    .constraintSize({ maxWidth: 1024 })
    .enabled(!this.importing)
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .onAreaChange((_old: Area, area: Area) => {
      this.columns = Math.max(1, Math.floor(Number(area.width) / 250));
    })
  }
}
