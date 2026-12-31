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
  @State inputHint: string = '';
  @State focused: boolean = false;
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
    if (this.wide && !this.focused) {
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

  build() {
    Column() {
      // Top bar
      Row() {
        Text('‹ 笔记库')
          .fontSize(14)
          .fontColor('#3b64dc')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .onClick(() => {
            this.onBack();
          })
        Column() {
          Text(this.notebookName)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1f2328')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.saveLabel)
            .fontSize(10)
            .fontColor(this.controller.persistenceFailed ? '#d1242f' : '#687790')
            .margin({ top: 1 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.wide) {
          Text('仅手写笔').fontSize(14).fontColor('#52617a')
          Toggle({ type: ToggleType.Switch, isOn: this.stylusOnly })
            .selectedColor('#3b64dc')
            .onChange((isOn: boolean) => { this.toggleStylusOnly(isOn); })
          this.barButton(this.fitWidth ? '整页' : '适宽', true, () => { this.fitWidth = !this.fitWidth; })
        }
        this.barButton('撤销', this.canUndo, () => {
          this.undo();
        })
        this.barButton('重做', this.canRedo, () => {
          this.redo();
        })
        this.barButton('清空', this.strokes.length > 0, () => {
          this.confirmClear();
        })
      }
      .width('100%')
      .padding({ left: 4, right: 10, top: 6, bottom: 6 })
      .backgroundColor('#ffffff')
      .border({ width: { bottom: 1 }, color: '#e2e7f0' })

      Column({ space: 4 }) {
        // Input hint + page controls
        if (!this.focused && !this.wide) {
          Row() {
            Text(this.inputHint.length > 0 ? this.inputHint : '页面')
              .fontSize(11)
              .fontColor('#687790')
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            this.barButton('‹', this.pageIndex > 0, () => {
              this.goToPage(this.pageIndex - 1);
            })
            Text(`${this.pageIndex + 1} / ${this.pageCount}`)
              .fontSize(12)
              .fontColor('#1f2328')
              .margin({ left: 6, right: 2 })
            this.barButton('›', this.pageIndex < this.pageCount - 1, () => {
              this.goToPage(this.pageIndex + 1);
            })
            this.barButton('＋页', true, () => {
              this.addPage();
            })
            this.barButton('删页', this.pageCount > 1, () => {
              this.deletePage();
            })
          }
          .width('100%')
        }

        Flex({
          direction: this.wide ? FlexDirection.Row : FlexDirection.Column,
          alignItems: ItemAlign.Center,
          justifyContent: FlexAlign.SpaceBetween
        }) {
          // Tools
          Row() {
            ForEach(ALL_TOOLS, (item: ToolKind) => {
              Button(toolShortLabel(item))
                .fontSize(13)
                .height(36)
                .layoutWeight(1)
                .margin({ left: 3, right: 3 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(this.tool === item ? '#3b64dc' : '#edf1f8')
                .fontColor(this.tool === item ? '#ffffff' : '#1f2328')
                .borderRadius(10)
                .onClick(() => {
                  this.selectTool(item);
                })
            }, (item: ToolKind) => item.toString())
            Button(this.focused ? '展开' : '专注')
              .fontSize(13)
              .height(36)
              .layoutWeight(1)
              .padding(0)
              .backgroundColor('#ffffff')
              .fontColor('#3b64dc')
              .onClick(() => { this.focused = !this.focused; })
          }
          .width(this.wide && !this.focused ? '43%' : '100%')

          // Palette + size slider
          if (!this.focused) {
            Row() {
              ForEach(PALETTE, (hex: string) => {
                Row() {
                }
                .width(24)
                .height(24)
                .borderRadius(12)
                .backgroundColor(hex)
                .border({
                  width: this.color === hex ? 3 : 1,
                  color: this.color === hex ? '#1f2328' : '#d4dbe7'
                })
                .margin({ right: 5 })
                .onClick(() => {
                  this.selectColor(hex);
                })
              }, (hex: string) => hex)

              Slider({
                value: this.strokeSize,
                min: MIN_SIZE,
                max: MAX_SIZE,
                step: 0.1,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor('#3b64dc')
                .trackColor('#e2e7f0')
                .blockColor('#ffffff')
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.changeSize(value, mode);
                })

              Text(this.sizeLabel())
                .fontSize(11)
                .fontColor('#687790')
                .width(58)
                .textAlign(TextAlign.End)
            }
            .width(this.wide ? '55%' : '100%')

          }
          if (!this.wide && !this.focused) {
            Row() {
              Text('仅手写笔 · 防止手掌误触')
                .fontSize(12)
                .fontColor('#52617a')
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.stylusOnly })
                .selectedColor('#3b64dc')
                .onChange((isOn: boolean) => {
                  this.toggleStylusOnly(isOn);
                })
            }
            .width('100%')
          }
        }
        .width('100%')
        .height(this.wide || this.focused ? 46 : 128)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 })
      .backgroundColor('#ffffff')

      Row() {
        if (this.wide && !this.focused) {
          this.pageRail()
        }
        Stack() {
          InkCanvas({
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
            onInputHint: (hint: string) => {
              this.inputHint = hint;
            }
          })
        }
        .layoutWeight(1)
        .height('100%')
        .margin({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(10)
        .clip(true)

        if (this.wide && this.fitWidth) {
          Slider({ value: this.scrollFraction, min: 0, max: 1, step: 0.001, direction: Axis.Vertical })
            .width(44)
            .height('96%')
            .selectedColor('#3b64dc')
            .trackColor('#cdd8eb')
            .accessibilityText('上下滚动纸张')
            .onChange((value: number) => { this.scrollFraction = value; })
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#e8edf6')
    .onAreaChange((_old: Area, area: Area) => {
      this.wide = Number(area.width) >= 800 && Number(area.width) > Number(area.height);
    })
  }
}
