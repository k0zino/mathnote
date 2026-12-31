// Notebook editor screen: canvas + page controls + tools + autosave status.

import { NotebookController } from '../model/NotebookController';
import {
  InkStroke,
  NotePage,
  ToolKind,
  ALL_TOOLS,
  PALETTE,
  DEFAULT_COLORS,
  DEFAULT_SIZES,
  toolShortLabel
} from '../model/Types';
import { formatClock } from '../model/Format';
import { eraserRadiusForSize } from '../ink/InkGeometry';
import { InkCanvas } from './InkCanvas';

const MIN_SIZE: number = 0.5;
const MAX_SIZE: number = 3.0;
const NIBS: Resource[] = [
  $r('app.media.nib_pen'), $r('app.media.nib_ballpoint'), $r('app.media.nib_fountain'),
  $r('app.media.nib_highlighter'), $r('app.media.nib_eraser')
];

@Component
export struct EditorView {
  @Consume('mathnoteController') controller: NotebookController;
  onBack: () => void = () => {};

  @State notebookName: string = '';
  @State pageIndex: number = 0;
  @State pageCount: number = 1;
  @State pageKey: string = '';
  @State strokes: InkStroke[] = [];
  @State renderVersion: number = 0;

  @State tool: number = ToolKind.Pen;
  @State color: string = '#1f2328';
  @State strokeSize: number = 1;
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State stylusOnly: boolean = false;
  @State saveLabel: string = '';
  @State focused: boolean = false;
  @State pagesOpen: boolean = false;
  @State singleRow: boolean = false;
  @State showBrush: boolean = false;
  @State grid: boolean = false;
  @State wide: boolean = false;
  @State fitWidth: boolean = true;
  @State scrollFraction: number = 0;
  @State pageIds: string[] = [];
  private pageScroller: Scroller = new Scroller();

  // Per-tool color and size memory (as in the desktop app).
  private toolColors: string[] = DEFAULT_COLORS.slice();
  private toolSizes: number[] = DEFAULT_SIZES.slice();

  aboutToAppear(): void {
    const c = this.controller;
    this.stylusOnly = c.getPrefBool('stylusOnly', false);
    this.grid = c.getPrefBool('paperGrid', false);
    const savedTool = c.getPrefNumber('currentTool', ToolKind.Pen);
    this.tool = savedTool >= 0 && savedTool < ALL_TOOLS.length ? savedTool : ToolKind.Pen;
    for (let i = 0; i < ALL_TOOLS.length; i++) {
      const tool = ALL_TOOLS[i];
      const defColor = DEFAULT_COLORS[tool];
      const defSize = DEFAULT_SIZES[tool];
      const storedColor = c.getPrefString(`tool_color_${tool}`, defColor);
      this.toolColors[tool] = storedColor.length > 0 ? storedColor : defColor;
      const storedSize = c.getPrefNumber(`tool_size_${tool}`, defSize);
      this.toolSizes[tool] = storedSize >= MIN_SIZE && storedSize <= MAX_SIZE ? storedSize : defSize;
    }
    this.color = this.toolColors[this.tool];
    this.strokeSize = this.toolSizes[this.tool];
    this.syncAll();
  }

  private syncAll(): void {
    const c = this.controller;
    const notebook = c.currentNotebook();
    const page = c.currentPage();
    this.notebookName = notebook.name;
    this.pageIndex = c.currentPageIndex();
    this.pageCount = notebook.pages.length;
    if (this.pageKey !== page.id) {
      this.scrollFraction = 0;
      this.pageKey = page.id;
    }
    if (this.pageIds.length !== notebook.pages.length) {
      this.pageIds = notebook.pages.map((p: NotePage) => p.id);
    }
    this.strokes = page.strokes.slice();
    this.canUndo = c.canUndo();
    this.canRedo = c.canRedo();
    this.renderVersion = this.renderVersion + 1;
    if (c.persistenceFailed) {
      this.saveLabel = '保存失败';
    } else if (c.lastSavedAt > 0) {
      this.saveLabel = `已自动保存 ${formatClock(c.lastSavedAt)}`;
    } else {
      this.saveLabel = '已自动保存';
    }
  }

  // ---- Canvas callbacks ----

  private handleStrokeCommitted(stroke: InkStroke): void {
    this.controller.addStroke(stroke);
    this.syncAll();
  }

  private handleEraseStrokes(ids: string[]): void {
    this.controller.eraseStrokes(ids);
    this.syncAll();
  }

  // ---- Tool / color / size ----

  private selectTool(next: number): void {
    if (next < 0 || next >= ALL_TOOLS.length) {
      return;
    }
    this.tool = next;
    this.color = this.toolColors[next];
    this.strokeSize = this.toolSizes[next];
    this.controller.setPrefNumber('currentTool', next);
  }

  private selectColor(hex: string): void {
    this.color = hex;
    this.toolColors[this.tool] = hex;
    this.controller.setPrefString(`tool_color_${this.tool}`, hex);
  }

  private changeSize(value: number, mode: SliderChangeMode): void {
    const clamped = Math.min(MAX_SIZE, Math.max(MIN_SIZE, value));
    this.strokeSize = clamped;
    this.toolSizes[this.tool] = clamped;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.controller.setPrefNumber(`tool_size_${this.tool}`, clamped);
    }
  }

  private toggleStylusOnly(isOn: boolean): void {
    this.stylusOnly = isOn;
    this.controller.setPrefBool('stylusOnly', isOn);
  }

  // ---- Page operations ----

  private goToPage(index: number): void {
    const pages = this.controller.currentNotebook().pages;
    if (index < 0 || index >= pages.length || index === this.pageIndex) {
      return;
    }
    if (this.controller.selectPage(pages[index].id)) {
      this.syncAll();
    }
  }

  private addPage(): void {
    this.controller.addPage();
    this.syncAll();
    if (this.pagesOpen) {
      this.pageScroller.scrollEdge(Edge.Bottom);
    }
  }

  private deletePage(): void {
    if (this.pageCount <= 1) {
      return;
    }
    AlertDialog.show({
      title: `删除第 ${this.pageIndex + 1} 页？`,
      message: '这一页及其全部笔迹将从笔记中移除。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: '#d1242f',
        action: () => {
          this.controller.deleteCurrentPage();
          this.syncAll();
        }
      }
    });
  }

  // ---- History / clear ----

  private undo(): void {
    if (this.controller.undo()) {
      this.syncAll();
    }
  }

  private redo(): void {
    if (this.controller.redo()) {
      this.syncAll();
    }
  }

  private confirmClear(): void {
    if (this.strokes.length === 0) {
      return;
    }
    AlertDialog.show({
      title: '清空本页',
      message: '将删除当前页的全部笔迹，可使用撤销恢复。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: '#d1242f',
        action: () => {
          this.controller.clearCurrentPage();
          this.syncAll();
        }
      }
    });
  }

  private sizeLabel(): string {
    if (this.tool === ToolKind.Eraser) {
      return `半径 ${Math.round(eraserRadiusForSize(this.strokeSize))}`;
    }
    return `粗细 ${this.strokeSize.toFixed(1)}`;
  }

  @Builder
  barButton(label: string, enabled: boolean, action: () => void) {
    Button(label)
      .fontSize(12)
      .height(38)
      .padding({ left: 10, right: 10 })
      .backgroundColor(enabled ? '#ffffff' : '#edf1f8')
      .fontColor(enabled ? '#1f2328' : '#8894aa')
      .borderRadius(8)
      .margin({ left: 4 })
      .enabled(enabled)
      .onClick(() => {
        action();
      })
  }

  @Builder
  pageRail() {
    Column({ space: 10 }) {
      Text(`页面 · ${this.pageCount}`).fontSize(15).fontColor('#52617a')
      List({ space: 12, scroller: this.pageScroller }) {
        ForEach(this.pageIds, (id: string, index: number) => {
          ListItem() {
            Column({ space: 5 }) {
              Stack() {
                InkCanvas({
                  pageKey: id,
                  strokes: this.pageKey === id ? this.strokes : this.previewStrokes(id)
                })
              }
              .width(104)
              .height(144)
              .hitTestBehavior(HitTestMode.None)
              Text(`第 ${index + 1} 页`)
                .fontSize(13)
                .fontColor(this.pageKey === id ? '#3b64dc' : '#52617a')
            }
            .padding(8)
            .borderRadius(12)
            .backgroundColor(this.pageKey === id ? '#dbe8ff' : '#ffffff')
            .onClick(() => { this.goToPage(index); })
          }
        }, (id: string, index: number) => `${id}-${index}`)
      }
      .layoutWeight(1)
      .width(120)
      .onAppear(() => { this.pageScroller.scrollToIndex(this.pageIndex); })
      Button('＋ 新建页').width(120).height(42).borderRadius(12).backgroundColor('#3b64dc')
        .onClick(() => { this.addPage(); })
      this.barButton('删除本页', this.pageCount > 1, () => { this.deletePage(); })
    }
    .width(148)
    .height('100%')
    .backgroundColor('#f7f9fd')
    .padding({ top: 14, bottom: 12 })
  }

  private previewStrokes(id: string): InkStroke[] {
    const page = this.controller.currentNotebook().pages.find((page: NotePage) => page.id === id);
    return page ? page.strokes : [];
  }

  @Builder
  iconButton(icon: Resource, hint: string, enabled: boolean, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(icon).fontSize(22)
    }
      .width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
      .accessibilityText(hint)
      .enabled(enabled)
      .onClick(() => { action(); })
  }

  @Builder
  writingBar() {
    Row() {
      ForEach(ALL_TOOLS, (item: ToolKind) => {
        Image(NIBS[item]).objectFit(ImageFit.Contain)
          .width(44).height(60)
          .translate({ y: this.tool === item ? 5 : 16 })
          .animation({ duration: 150 })
          .accessibilityText(toolShortLabel(item))
          .onClick(() => {
            if (this.tool === item) {
              this.showBrush = !this.showBrush;
            } else {
              this.selectTool(item);
              this.showBrush = false;
            }
          })
      }, (item: ToolKind) => item.toString())
      Divider().vertical(true).height(24).margin({ left: 6, right: 6 })
      ForEach([0.6, 1.0, 1.8], (width: number) => {
        Row() {
          Circle().width(width * 7 + 1).height(width * 7 + 1)
            .fill(width === this.strokeSize ? '#3b64dc' : '#52617a')
        }
        .width(38).height(38).borderRadius(19).justifyContent(FlexAlign.Center)
        .backgroundColor(width === this.strokeSize ? '#edf2ff' : Color.Transparent)
        .accessibilityText(`粗细 ${width}`)
        .onClick(() => { this.changeSize(width, SliderChangeMode.Click); })
      }, (width: number) => width.toString())
      if (this.tool !== ToolKind.Eraser) {
        Divider().vertical(true).height(24).margin({ left: 6, right: 6 })
        ForEach(PALETTE, (hex: string) => {
          Row() {
            Circle().width(22).height(22).fill(hex)
          }
          .justifyContent(FlexAlign.Center).width(30).height(30).borderRadius(15)
          .border({ width: 2, color: this.color === hex ? hex : Color.Transparent })
          .margin({ left: 6, right: 6 })
          .accessibilityText(`笔色 ${hex}`)
          .onClick(() => { this.selectColor(hex); })
        }, (hex: string) => hex)
      }
    }
    .height(60).padding({ left: 14, right: 14 })
    .borderRadius(30).backgroundBlurStyle(BlurStyle.COMPONENT_THICK).clip(true)
  }

  @Builder
  moreActions() {
    Menu() {
      MenuItem({ content: this.stylusOnly ? '允许手指书写' : '仅手写笔' })
        .onClick(() => { this.toggleStylusOnly(!this.stylusOnly); })
      MenuItem({ content: this.grid ? '隐藏方格' : '显示方格' })
        .onClick(() => {
          this.grid = !this.grid;
          this.controller.setPrefBool('paperGrid', this.grid);
        })
      if (this.wide) {
        MenuItem({ content: this.fitWidth ? '显示整页' : '适宽书写' })
          .onClick(() => { this.fitWidth = !this.fitWidth; })
      }
      MenuItem({ content: this.focused ? '显示工具栏' : '专注书写' })
        .onClick(() => {
          this.focused = !this.focused;
          this.showBrush = false;
          this.pagesOpen = false;
        })
      MenuItem({ content: '清空笔迹' }).enabled(this.strokes.length > 0)
        .onClick(() => { this.confirmClear(); })
      MenuItem({ content: '删除本页' }).enabled(this.pageCount > 1)
        .onClick(() => { this.deletePage(); })
    }
  }

  build() {
    Column() {
      Row() {
        Row() {
          this.iconButton($r('sys.symbol.chevron_left'), '返回笔记库', true, () => { this.onBack(); })
          this.iconButton(this.pagesOpen ? $r('sys.symbol.close_sidebar') : $r('sys.symbol.open_sidebar'),
            '页面缩略图', true, () => { this.pagesOpen = !this.pagesOpen; })
          if (this.wide) {
            Column() {
              Text(this.notebookName).fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`第 ${this.pageIndex + 1} / ${this.pageCount} 页`).fontSize(11).fontColor($r('sys.color.font_secondary'))
            }
            .alignItems(HorizontalAlign.Start).width(106)
          }
        }
        .padding({ left: 5, right: 5 }).height(52)
        if (this.singleRow && !this.focused) {
          this.writingBar()
        }
        Row() {
          this.iconButton($r('sys.symbol.undo'), '撤销', this.canUndo, () => { this.undo(); })
          this.iconButton($r('sys.symbol.redo'), '重做', this.canRedo, () => { this.redo(); })
          this.iconButton($r('sys.symbol.plus_square'), '新建页面', true, () => { this.addPage(); })
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.more')).fontSize(22)
          }
          .width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('更多').bindMenu(this.moreActions)
        }
        .height(52).padding({ left: 6, right: 6 }).borderRadius(26).backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      }
      .width('100%').justifyContent(FlexAlign.SpaceBetween).padding(10)
      if (!this.singleRow && !this.focused) {
        Scroll() {
          this.writingBar()
        }
        .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .height(60).constraintSize({ maxWidth: '96%' })
      }
      if (this.showBrush) {
        Row() {
          Text(`${toolShortLabel(this.tool)} · ${this.sizeLabel()}`).fontSize(13).fontColor('#52617a')
          Slider({ value: this.strokeSize, min: MIN_SIZE, max: MAX_SIZE, step: 0.1 })
            .layoutWeight(1).selectedColor('#3b64dc')
            .onChange((value: number, mode: SliderChangeMode) => { this.changeSize(value, mode); })
          this.barButton('完成', true, () => { this.showBrush = false; })
        }
        .width('94%').constraintSize({ maxWidth: 480 }).height(48).borderRadius(16)
        .backgroundColor('#ffffff').padding({ left: 14, right: 8 })
      }
      if (this.controller.persistenceFailed) {
        Text(this.saveLabel).fontSize(13).fontColor('#d1242f')
      }
      Row() {
        if (this.pagesOpen) {
          this.pageRail()
        }
        Stack() {
          InkCanvas({
            paperGrid: this.grid,
            pageKey: this.pageKey,
            fitWidth: this.wide && this.fitWidth,
            scrollFraction: this.scrollFraction,
            strokes: this.strokes,
            renderVersion: this.renderVersion,
            tool: this.tool,
            color: this.color,
            strokeSize: this.strokeSize,
            stylusOnly: this.stylusOnly,
            onStrokeCommitted: (stroke: InkStroke) => {
              this.handleStrokeCommitted(stroke);
            },
            onEraseStrokes: (ids: string[]) => {
              this.handleEraseStrokes(ids);
            },
          })
        }
        .layoutWeight(1)
        .height('100%')
        .margin({ left: this.wide && this.fitWidth ? 48 : 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(10)
        .clip(true)

        if (this.wide && this.fitWidth) {
          Slider({ value: this.scrollFraction, min: 0, max: 1, step: 0.001, direction: Axis.Vertical })
            .width(44)
            .height('96%')
            .selectedColor('#dce2ed')
            .trackColor('#dce2ed').trackThickness(3).blockColor('#adb8c8')
            .blockSize({ width: 10, height: 24 })
            .accessibilityText('上下滚动纸张')
            .onChange((value: number) => { this.scrollFraction = value; })
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_primary'))
    .onAreaChange((_old: Area, area: Area) => {
      this.singleRow = Number(area.width) >= 1120;
      this.wide = Number(area.width) >= 800 && Number(area.width) > Number(area.height);
    })
  }
}
