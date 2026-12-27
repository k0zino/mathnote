// Notebook editor screen: canvas + page controls + tools + autosave status.

import { NotebookController } from '../model/NotebookController';
import {
  InkStroke,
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
    this.pageKey = page.id;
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
  }

  private deletePage(): void {
    if (this.pageCount <= 1) {
      return;
    }
    this.controller.deleteCurrentPage();
    this.syncAll();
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
      .height(30)
      .padding({ left: 10, right: 10 })
      .backgroundColor(enabled ? '#ffffff' : '#f1efe9')
      .fontColor(enabled ? '#1f2328' : '#b8b3a6')
      .borderRadius(8)
      .margin({ left: 4 })
      .enabled(enabled)
      .onClick(() => {
        action();
      })
  }

  build() {
    Column() {
      // Top bar
      Row() {
        Text('‹ 笔记库')
          .fontSize(14)
          .fontColor('#1a56db')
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
            .fontColor(this.controller.persistenceFailed ? '#d1242f' : '#8a8577')
            .margin({ top: 1 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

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
      .backgroundColor('#faf8f3')
      .border({ width: { bottom: 1 }, color: '#e3dfd5' })

      // Canvas area
      Stack() {
        InkCanvas({
          pageKey: this.pageKey,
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
      .width('100%')
      .margin({ left: 8, right: 8, top: 4, bottom: 4 })
      .borderRadius(10)
      .clip(true)

      // Bottom tool panel
      Column({ space: 8 }) {
        // Input hint + page controls
        Row() {
          Text(this.inputHint.length > 0 ? `输入：${this.inputHint}` : '手写区：请选择工具后书写')
            .fontSize(11)
            .fontColor('#8a8577')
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

        // Tools
        Row() {
          ForEach(ALL_TOOLS, (item: ToolKind) => {
            Button(toolShortLabel(item))
              .fontSize(13)
              .height(36)
              .layoutWeight(1)
              .margin({ left: 3, right: 3 })
              .padding({ left: 0, right: 0 })
              .backgroundColor(this.tool === item ? '#1f2328' : '#f1efe9')
              .fontColor(this.tool === item ? '#ffffff' : '#1f2328')
              .borderRadius(10)
              .onClick(() => {
                this.selectTool(item);
              })
          }, (item: ToolKind) => item.toString())
        }
        .width('100%')

        // Palette + size slider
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
              color: this.color === hex ? '#1f2328' : '#d6d0c2'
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
            .selectedColor('#1f2328')
            .trackColor('#e3dfd5')
            .blockColor('#ffffff')
            .onChange((value: number, mode: SliderChangeMode) => {
              this.changeSize(value, mode);
            })

          Text(this.sizeLabel())
            .fontSize(11)
            .fontColor('#8a8577')
            .width(58)
            .textAlign(TextAlign.End)
        }
        .width('100%')

        // Stylus-only switch
        Row() {
          Text('仅手写笔（开启后手指不落墨，防误触）')
            .fontSize(12)
            .fontColor('#5c574c')
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.stylusOnly })
            .selectedColor('#1a56db')
            .onChange((isOn: boolean) => {
              this.toggleStylusOnly(isOn);
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 10 })
      .backgroundColor('#faf8f3')
      .border({ width: { top: 1 }, color: '#e3dfd5' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#f6f4ef')
  }
}
