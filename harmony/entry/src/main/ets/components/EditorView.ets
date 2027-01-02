// Notebook editor screen: canvas + page controls + tools + autosave status.

import { deviceInfo } from '@kit.BasicServicesKit';
import { NotebookController } from '../model/NotebookController';
import { StudyAccount, StudyAssistant, StudyPage } from '../model/StudyAssistant';
import { StudyTurn } from '../model/StudyService';
import { Panorama, parsePageNumber, Viewpoint } from '../model/Panorama';
import { DividerGrip, PanoramaBar } from './PanoramaBar';
import { QuestionClip, QuestionSource } from '../ink/QuestionSelection';
import { StudyPanel } from './StudyPanel';
import {
  InkStroke,
  NotePage,
  Paper,
  PAPERS,
  paperName,
  ToolKind,
  ALL_TOOLS,
  PALETTE,
  DEFAULT_COLORS,
  DEFAULT_SIZES,
  toolLabel
} from '../model/Types';
import { eraserRadiusForSize, MAX_ZOOM } from '../ink/InkGeometry';
import { InkCanvas } from './InkCanvas';

const MIN_SIZE: number = 0.5;
const MAX_SIZE: number = 3.0;
// Use a single 40 vp strip and keep the full-size illustrations in the popover.
const TIP_SYMBOLS: Resource[] = [
  $r('sys.symbol.marker_tip'), $r('sys.symbol.ballpointpen_tip'), $r('sys.symbol.pen_tip'),
  $r('sys.symbol.highlighter_tip'), $r('sys.symbol.eraser_line')
];
const NIBS: Resource[] = [
  $r('app.media.nib_pen'), $r('app.media.nib_ballpoint'), $r('app.media.nib_fountain'),
  $r('app.media.nib_highlighter'), $r('app.media.nib_eraser')
];
const INK_MASKS: Resource[] = [
  $r('app.media.nib_pen_ink'), $r('app.media.nib_ballpoint_ink'),
  $r('app.media.nib_fountain_ink'), $r('app.media.nib_highlighter_ink')
];

// Only the white mask is tinted. The base retains the nib's metal and paper.
function inkTint(hex: string): ColorFilter {
  const rgb = parseInt(hex.slice(1), 16);
  return new ColorFilter([
    ((rgb >> 16) & 255) / 255, 0, 0, 0, 0,
    0, ((rgb >> 8) & 255) / 255, 0, 0, 0,
    0, 0, (rgb & 255) / 255, 0, 0,
    0, 0, 0, 1, 0
  ]);
}

// Keep the enabled and selected states on the actual Button. Passing them
// as value parameters to a @Builder freezes them at first render.
@Extend(Button)
function toolbarAction(label: string) {
  .width(40).height(40).buttonStyle(ButtonStyleMode.TEXTUAL).accessibilityText(label)
}

@Extend(SymbolGlyph)
function toolbarIcon() {
  .fontSize(20).fontColor([$r('sys.color.icon_primary')])
}

@Component
export struct EditorView {
  @Consume('mathnoteController') controller: NotebookController;
  onBack: () => void = () => {};
  registerBack: (handler?: () => boolean) => void = () => {};

  @State notebookName: string = '';
  @State documentId: string = '';
  @State jumpRequest: number = 0;
  @State pageIndex: number = 0;
  @State pageCount: number = 1;
  @State pageKey: string = '';
  @State strokeCount: number = 0;
  @State renderVersion: number = 0;

  @State tool: number = ToolKind.Pen;
  @State toolColors: string[] = DEFAULT_COLORS.slice();
  @State strokeSize: number = 1;
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State stylusOnly: boolean = false;
  @State saveFailed: boolean = false;
  @State focused: boolean = false;
  @State pagesOpen: boolean = false;
  @State account: StudyAccount = new StudyAccount();
  @State assistant: StudyAssistant = new StudyAssistant();
  @State side: StudyAssistant = new StudyAssistant();
  @State panorama: Panorama = new Panorama();
  private selectSide: boolean = false;
  @State selecting: boolean = false;
  @State singleRow: boolean = false;
  @State showBrush: boolean = false;
  @State showPaper: boolean = false;
  @State paper: Paper = Paper.Plain;
  @State windowWidth: number = 0;
  @State fitWidth: boolean = true;
  @State fitRequest: number = 0;
  @State zoomSteps: number = 0;
  @State revealSource: QuestionSource = new QuestionSource('', '', 0, 0);
  @State revealRequest: number = 0;
  @State zoomPercent: number = 100;
  @State showWidths: boolean = true;
  @State showColors: boolean = true;
  @State pageIds: string[] = [];
  private pageScroller: Scroller = new Scroller();
  private lastBrush: number = ToolKind.Pen;
  private visible: boolean = false;
  private stopListening?: () => void;

  // Per-tool color and size memory (as in the desktop app).
  private toolSizes: number[] = DEFAULT_SIZES.slice();

  aboutToAppear(): void {
    const c = this.controller;
    this.stylusOnly = c.getPrefBool('stylusOnly', deviceInfo.deviceType === 'tablet');
    this.paper = c.currentNotebook().paper;
    const savedTool = c.getPrefNumber('currentTool', ToolKind.Pen);
    this.tool = savedTool >= 0 && savedTool < ALL_TOOLS.length ? savedTool : ToolKind.Pen;
    const savedBrush = c.getPrefNumber('lastBrush', ToolKind.Pen);
    this.lastBrush = this.tool !== ToolKind.Eraser ? this.tool :
      (savedBrush >= 0 && savedBrush < ToolKind.Eraser ? savedBrush : ToolKind.Pen);
    for (let i = 0; i < ALL_TOOLS.length; i++) {
      const tool = ALL_TOOLS[i];
      const defColor = DEFAULT_COLORS[tool];
      const defSize = DEFAULT_SIZES[tool];
      const storedColor = c.getPrefString(`tool_color_${tool}`, defColor);
      this.toolColors[tool] = /^#[0-9a-f]{6}$/i.test(storedColor) ? storedColor : defColor;
      const storedSize = c.getPrefNumber(`tool_size_${tool}`, defSize);
      this.toolSizes[tool] = storedSize >= MIN_SIZE && storedSize <= MAX_SIZE ? storedSize : defSize;
    }
    this.strokeSize = this.toolSizes[this.tool];
    this.syncAll();
    this.visible = true;
    this.account.load();
    this.registerBack((): boolean => {
      if (this.selecting) {
        this.selecting = false;
      } else if (this.panorama.open) {
        const side = this.panorama.focus === Viewpoint.Side;
        const active = side ? this.side : this.assistant;
        if (active.page !== StudyPage.Conversation) {
          active.page = StudyPage.Conversation;
        } else if (side) {
          this.closePanel(true);
        } else {
          this.closePanel(false);
        }
      } else if (this.pagesOpen) {
        this.pagesOpen = false;
      } else if (this.focused) {
        this.focused = false;
      } else {
        return false;
      }
      return true;
    });
    if (deviceInfo.sdkApiVersion >= 19 && canIUse('SystemCapability.Stylus.StylusService')) {
      import('../ink/PenShortcuts').then((kit) => {
        if (this.visible) {
          this.stopListening = kit.listenToPen(() => {
            if (this.visible) {
              this.showBrush = false;
              this.selectTool(this.tool === ToolKind.Eraser ? this.lastBrush : ToolKind.Eraser);
            }
          });
        }
      }).catch(() => {
        // A tablet without the optional kit can still use the toolbar.
      });
    }
  }

  aboutToDisappear(): void {
    this.visible = false;
    this.registerBack(undefined);
    this.assistant.stop();
    this.side.stop();
    this.stopListening?.();
    this.stopListening = undefined;
  }

  private syncAll(): void {
    const c = this.controller;
    const notebook = c.currentNotebook();
    const page = c.currentPage();
    const oldPage = this.pageKey;
    this.notebookName = notebook.name;
    this.documentId = notebook.id;
    this.pageIndex = c.currentPageIndex();
    this.pageCount = notebook.pages.length;
    if (this.pageKey !== page.id) {
      this.pageKey = page.id;
    }
    if (this.pageIds.length !== notebook.pages.length || this.pageIds[this.pageIndex] !== page.id) {
      this.pageIds = notebook.pages.map((p: NotePage) => p.id);
    }
    if (this.pagesOpen && oldPage !== page.id) {
      this.pageScroller.scrollToIndex(this.pageIndex, false, ScrollAlign.AUTO);
    }
    this.strokeCount = page.strokes.length;
    this.canUndo = c.canUndo();
    this.canRedo = c.canRedo();
    this.renderVersion = this.renderVersion + 1;
    this.saveFailed = c.persistenceFailed;
  }

  // ---- Canvas callbacks ----

  private followPage(index: number, settled: boolean): void {
    const page = this.controller.currentNotebook().pages[index];
    if (!page || !this.controller.selectPage(page.id, settled)) {
      return;
    }
    if (this.pageIndex !== index) {
      this.pageIndex = index;
      this.pageKey = page.id;
      this.strokeCount = page.strokes.length;
      if (this.pagesOpen) {
        this.pageScroller.scrollToIndex(index, false, ScrollAlign.AUTO);
      }
    }
    this.saveFailed = this.controller.persistenceFailed;
  }

  private handleStrokeCommitted(id: string, stroke: InkStroke): void {
    if (this.controller.selectPage(id, false)) {
      this.controller.addStroke(stroke);
      this.syncAll();
    }
  }

  private handleEraseStrokes(id: string, ids: string[]): void {
    if (this.controller.selectPage(id, false)) {
      this.controller.eraseStrokes(ids);
      this.syncAll();
    }
  }

  // ---- Tool / color / size ----

  private selectTool(next: number): void {
    this.selecting = false;
    if (next < 0 || next >= ALL_TOOLS.length) {
      return;
    }
    this.tool = next;
    if (next !== ToolKind.Eraser) {
      this.lastBrush = next;
      this.controller.setPrefNumber('lastBrush', next);
    }
    this.strokeSize = this.toolSizes[next];
    this.controller.setPrefNumber('currentTool', next);
  }

  private selectColor(hex: string): void {
    this.selecting = false;
    this.toolColors[this.tool] = hex;
    this.controller.setPrefString(`tool_color_${this.tool}`, hex);
  }

  private changeSize(value: number, mode: SliderChangeMode): void {
    this.selecting = false;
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
    try {
      this.getUIContext().getPromptAction().showToast({
        message: isOn ? '仅手写笔书写 · 单指上下滑动' : '可用手指书写 · 双指移动或缩放',
        duration: 1600
      });
    } catch (_) {
      // A closing window cannot present a toast; the switch is already saved.
    }
  }

  private startSelection(side: boolean = false): void {
    this.selectSide = side;
    this.selecting = true;
    if (this.panorama.open) {
      this.navigate(Viewpoint.Notes);
    }
    this.hint('用笔或手指圈住题目，或沿对角线拖动框选');
  }

  private hint(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1600 });
    } catch (_) {
      // A closing window cannot present a toast.
    }
  }

  private attach(clip?: QuestionClip): void {
    if (!clip) {
      this.hint('请确认页面已加载，再圈选一个更大的区域');
      return;
    }
    this.selecting = false;
    const target = this.selectSide ? this.side : this.assistant;
    target.error = '';
    target.clip = clip;
    target.page = StudyPage.Conversation;
    this.pagesOpen = false;
    this.navigate(this.selectSide ? Viewpoint.Side : Viewpoint.Reading);
  }

  private navigate(target: Viewpoint): void {
    this.getUIContext().getFocusController().clearFocus();
    this.panorama.show(target);
  }

  private closePanel(side: boolean): void {
    this.getUIContext().getFocusController().clearFocus();
    if (side) {
      if (this.panorama.fit) {
        this.panorama.toggleFit();
      }
      this.panorama.show(Viewpoint.Reading);
    } else {
      this.panorama.hide();
    }
  }

  private branch(turn: StudyTurn): void {
    if (!this.side.pending) {
      this.side.reference = turn;
      this.side.page = StudyPage.Conversation;
      this.side.error = '';
      this.navigate(Viewpoint.Side);
    }
  }

  private ensureVisible(side: boolean): void {
    const frame = this.panorama.layout;
    if (side && frame.offset < frame.range - 1) {
      this.panorama.show(Viewpoint.Side);
    } else if (!side && (frame.offset > frame.mainX + 1 ||
      frame.offset + frame.width < frame.mainX + frame.main - 1)) {
      this.panorama.show(Viewpoint.Main);
    }
  }

  private reveal(source: QuestionSource): void {
    if (this.controller.selectPage(source.pageId)) {
      this.syncAll();
      this.revealSource = source;
      this.revealRequest++;
      this.navigate(Viewpoint.Notes);
    } else {
      this.hint('原页已被删除');
    }
  }

  private trackWidth(): number {
    if (!this.panorama.open) {
      return 0;
    }
    return this.windowWidth >= 1050 ? 120 : this.windowWidth >= 560 ? 102 : 88;
  }

  private showRedo(): boolean {
    return this.windowWidth - this.trackWidth() >= (this.singleRow && !this.focused ? 648 : 340);
  }

  private togglePages(): void {
    this.pagesOpen = !this.pagesOpen;
    if (this.pagesOpen && this.panorama.open) {
      this.navigate(Viewpoint.Notes);
    }
  }

  // ---- Page operations ----

  private jumpController?: CustomDialogController;

  private openJumpDialog(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.jumpController = new CustomDialogController({
      builder: PageJumpDialog({
        total: this.pageCount,
        initial: String(this.pageIndex + 1),
        onJump: (page: number): void => { this.goToPage(page - 1); }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.jumpController.open();
  }

  private goToPage(index: number): void {
    const pages = this.controller.currentNotebook().pages;
    if (index < 0 || index >= pages.length) {
      return;
    }
    if (this.controller.selectPage(pages[index].id)) {
      this.syncAll();
      this.jumpRequest++;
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
    this.getUIContext().showAlertDialog({
      title: `删除第 ${this.pageIndex + 1} 页？`,
      message: '这一页及其全部笔迹将从笔记中移除。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: $r('sys.color.warning'),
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
    if (this.strokeCount === 0) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清空本页',
      message: '将删除当前页的全部笔迹，可使用撤销恢复。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: $r('sys.color.warning'),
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
  pageRail() {
    Column({ space: 10 }) {
      Text(`页面 · ${this.pageCount}`).fontSize(15).fontColor($r('sys.color.font_secondary'))
      List({ space: 12, scroller: this.pageScroller }) {
        ForEach(this.pageIds, (id: string, index: number) => {
          ListItem() {
            Column({ space: 5 }) {
              Stack() {
                InkCanvas({
                  documentId: this.documentId,
                  paper: this.paper,
                  readPages: (): NotePage[] => this.controller.currentNotebook().pages.slice(index, index + 1),
                  renderVersion: this.renderVersion
                })
              }
              .width(104)
              .height(144)
              .hitTestBehavior(HitTestMode.None)
              Text(`第 ${index + 1} 页`)
                .fontSize(13)
                .fontColor(this.pageKey === id ? $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
            }
            .padding(8)
            .borderRadius(12)
            .backgroundColor(this.pageKey === id ? $r('sys.color.comp_emphasize_secondary') :
              $r('sys.color.comp_background_list_card'))
            .onClick(() => { this.goToPage(index); })
          }
        }, (id: string, index: number) => `${id}-${index}`)
      }
      .layoutWeight(1)
      .width(120)
      .onAppear(() => { this.pageScroller.scrollToIndex(this.pageIndex); })
      Button('＋ 新建页').width(120).height(44)
        .onClick(() => { this.addPage(); })
      Button('删除本页').height(44).fontSize(14).buttonStyle(ButtonStyleMode.TEXTUAL)
        .fontColor($r('sys.color.warning')).enabled(this.pageCount > 1)
        .onClick(() => { this.deletePage(); })
    }
    .width(148)
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .padding({ top: 14, bottom: 12 })
  }

  private strokeSample(): string {
    // ArkUI Path coordinates are physical pixels; the frame and stroke are vp.
    const d = this.getUIContext().vp2px(1);
    return `M${2*d} ${11*d} C${7*d} ${6*d} ${11*d} ${3*d} ${11*d} ${7*d} S${11*d} ${14*d} ${20*d} ${5*d}`;
  }

  @Builder
  widthPresets() {
    ForEach([0.6, 1.0, 1.8], (width: number) => {
      Stack() {
        if (width === this.strokeSize) {
          Circle().width(30).height(30).fill($r('sys.color.comp_emphasize_secondary'))
        }
        if (this.tool === ToolKind.Eraser) {
          Circle().width(width * 7 + 3).height(width * 7 + 3)
            .fill(Color.Transparent).stroke(width === this.strokeSize ?
              $r('sys.color.icon_emphasize') : $r('sys.color.icon_secondary')).strokeWidth(1.5)
        } else {
          Path().width(22).height(16)
            .commands(this.strokeSample())
            .fill(Color.Transparent).strokeLineCap(LineCapStyle.Round)
            .strokeWidth(width * 2.25)
            .stroke(width === this.strokeSize ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_primary'))
        }
      }
      .width(40).height(40)
      .accessibilityDescription(width === this.strokeSize ? '已选中' : '')
      .accessibilityText(this.tool === ToolKind.Eraser ? `半径 ${Math.round(eraserRadiusForSize(width))}` : `粗细 ${width}`)
      .onClick(() => { this.changeSize(width, SliderChangeMode.Click); })
    }, (width: number) => width.toString())
  }

  @Builder
  colorPresets() {
    Row() {
      ForEach(PALETTE, (hex: string) => {
        Stack() {
          Circle().width(18).height(18).fill(hex)
            .stroke($r('sys.color.comp_divider')).strokeWidth(0.75)
          if (this.toolColors[this.tool] === hex) {
            Circle().width(25).height(25).fill(Color.Transparent)
              .stroke($r('sys.color.icon_primary')).strokeWidth(1.5)
          }
        }
        .width(40).height(40)
        .accessibilityDescription(this.toolColors[this.tool] === hex ? '已选中' : '')
        .accessibilityText(`笔色 ${hex}`)
        .onClick(() => {
          this.selectColor(hex);
          this.showBrush = false;
        })
      }, (hex: string) => hex)
    }
  }

  @Builder
  brushSettings() {
    Column({ space: 8 }) {
      Row() {
        Text(toolLabel(this.tool)).fontSize(18).fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary')).layoutWeight(1)
        Button('完成').height(40).fontSize(15).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => { this.showBrush = false; })
      }
      .width('100%').padding({ left: 6 })
      Row() {
        ForEach(ALL_TOOLS, (item: ToolKind) => {
          Stack() {
            Stack() {
              Image(NIBS[item]).objectFit(ImageFit.Contain).width(47).height(78)
              if (item !== ToolKind.Eraser) {
                Image(INK_MASKS[item]).objectFit(ImageFit.Contain)
                  .width(47).height(78).colorFilter(inkTint(this.toolColors[item]))
              }
            }
            .translate({ y: this.tool === item ? 2 : 20 })
            .animation({ duration: 150 }).hitTestBehavior(HitTestMode.None)
          }
          .width(50).height(78).clip(true)
          .accessibilityText(toolLabel(item))
          .accessibilityDescription(this.tool === item ? '已选中' : '')
          .onClick(() => { this.selectTool(item); })
        }, (item: ToolKind) => item.toString())
      }
      Column() {
        Row() {
          Text(this.sizeLabel()).fontSize(14).fontColor($r('sys.color.font_primary')).layoutWeight(1)
          this.widthPresets()
        }
        .width('100%').padding({ left: 12 })
        Slider({ value: this.strokeSize, min: MIN_SIZE, max: MAX_SIZE, step: 0.1 })
          .width('100%').accessibilityText(this.tool === ToolKind.Eraser ? '橡皮大小' : '笔刷粗细')
          .onChange((value: number, mode: SliderChangeMode) => { this.changeSize(value, mode); })
      }
      .width('100%').borderRadius(16).backgroundColor($r('sys.color.comp_background_tertiary'))
      if (this.tool !== ToolKind.Eraser) {
        this.colorPresets()
      } else {
        Text('轻触或划过笔迹，整笔擦除').fontSize(14).height(40).fontColor($r('sys.color.font_secondary'))
      }
    }
    .width(282).padding({ left: 16, right: 16, top: 10, bottom: 14 })
  }

  @Builder
  selectionButton() {
    Button({ type: ButtonType.Circle }) {
      Stack() {
        if (this.selecting) {
          Circle().width(32).height(32).fill($r('sys.color.comp_emphasize_secondary'))
        }
        SymbolGlyph($r('sys.symbol.circle_dashed')).fontSize(21)
          .fontColor([this.selecting ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_primary')])
      }
    }
    .toolbarAction('圈选提问').id('select-question').enabled(this.selecting || !this.assistant.pending)
    .accessibilityDescription(this.selecting ? '已开启' : '')
    .onClick(() => {
      if (this.selecting) {
        this.selecting = false;
      } else {
        this.startSelection();
      }
    })
  }

  @Builder
  writingBar() {
    Row() {
      ForEach(ALL_TOOLS, (item: ToolKind) => {
        Stack() {
          if (this.tool === item && !this.selecting) {
            Circle().width(32).height(32).fill($r('sys.color.comp_emphasize_secondary'))
          }
          SymbolGlyph(TIP_SYMBOLS[item]).fontSize(21)
            .fontColor([this.tool === item && !this.selecting ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_primary')])
        }
        .width(40).height(40).id(`tool-${item}`)
        .accessibilityText(toolLabel(item))
        .accessibilityDescription(this.tool === item && !this.selecting ? '已选中，再点一次调整' : '')
        .onClick(() => {
          if (this.tool === item && !this.selecting) {
            this.showBrush = !this.showBrush;
          } else {
            this.selectTool(item);
            this.showBrush = false;
          }
        })
      }, (item: ToolKind) => item.toString())
      this.selectionButton()
      if (this.windowWidth >= 1112) {
        // Keep the tablet's system multi-window handle clear.
        Blank().width(46)
      } else {
        Divider().vertical(true).height(18).margin({ left: 5, right: 5 })
      }
      if (this.showWidths && (!this.singleRow || this.windowWidth - this.trackWidth() >= 780)) {
        this.widthPresets()
        Divider().vertical(true).height(18).margin({ left: 5, right: 5 })
      }
      if (this.tool === ToolKind.Eraser) {
        // Keep every nib in place when switching between a pen and the eraser.
        Row({ space: 8 }) {
          Circle().width(14 + this.strokeSize * 6).height(14 + this.strokeSize * 6)
            .fill($r('sys.color.comp_emphasize_secondary')).stroke($r('sys.color.icon_emphasize')).strokeWidth(1.5)
          if (this.showColors && this.windowWidth - this.trackWidth() >= 976) {
            Text(`整笔擦除 · ${this.sizeLabel()}`).fontSize(14).fontColor($r('sys.color.font_secondary'))
            SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(14).fontColor([$r('sys.color.icon_secondary')])
          }
        }
        .width(this.showColors && this.windowWidth - this.trackWidth() >= 976 ? PALETTE.length * 40 : 48).height(40)
        .justifyContent(FlexAlign.Center).accessibilityText(`橡皮 · ${this.sizeLabel()}`)
        .onClick(() => { this.showBrush = true; })
      } else if (this.showColors && this.windowWidth - this.trackWidth() >= 976) {
        this.colorPresets()
      } else {
        Row({ space: 3 }) {
          Circle().width(19).height(19).fill(this.toolColors[this.tool]).stroke($r('sys.color.comp_divider')).strokeWidth(1)
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(12).fontColor([$r('sys.color.icon_secondary')])
        }
        .width(48).height(40).justifyContent(FlexAlign.Center).accessibilityText(`选择笔色 ${this.toolColors[this.tool]}`)
        .onClick(() => { this.showBrush = true; })
      }
    }
    .height(40)
    .bindPopup(this.showBrush, {
      builder: this.brushSettings,
      placement: Placement.BottomLeft,
      enableArrow: false,
      onStateChange: (state) => { this.showBrush = state.isVisible; }
    })
  }

  @Builder
  paperSettings() {
    Column({ space: 10 }) {
      Text('笔记纸张').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
        .width('100%').padding({ left: 6 })
      Row({ space: 8 }) {
        ForEach(PAPERS, (item: Paper) => {
          Column({ space: 8 }) {
            Stack() {
              if (item !== Paper.Plain) {
                ForEach([-20, -10, 0, 10, 20], (n: number) => {
                  Divider().color(item === Paper.Cream ? '#dfcfa5' : '#cedcec').translate({ y: n })
                  Divider().vertical(true).color(item === Paper.Cream ? '#dfcfa5' : '#cedcec').translate({ x: n })
                }, (n: number) => n.toString())
              }
              if (item === this.paper) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(22)
                  .fontColor([$r('sys.color.icon_emphasize')]).backgroundColor(Color.White).borderRadius(12)
              }
            }
            .width(56).height(68).backgroundColor(item === Paper.Cream ? '#fff6d7' : '#ffffff')
            .border({ width: item === this.paper ? 2 : 0.5, radius: 6,
              color: item === this.paper ? $r('sys.color.icon_emphasize') : '#b4b9c4' })
            Text(paperName(item)).fontSize(13).fontColor(item === this.paper ?
              $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
          }
          .width(76).padding({ top: 4, bottom: 4 }).id(`paper-${item}`)
          .accessibilityDescription(this.paper === item ? '已选中' : '')
          .onClick(() => {
            this.paper = item;
            this.controller.setPaper(item);
            this.saveFailed = this.controller.persistenceFailed;
            this.showPaper = false;
          })
        }, (item: Paper) => item)
      }
      Divider()
      Row() {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.minus')).toolbarIcon()
        }
        .toolbarAction('缩小纸张').id('zoom-out').onClick(() => { this.zoomSteps--; })
        Text(`${this.zoomPercent}%`).fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary')).id('paper-zoom')
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus')).toolbarIcon()
        }
        .toolbarAction('放大纸张').id('zoom-in').enabled(this.zoomPercent < MAX_ZOOM * 100)
        .onClick(() => { this.zoomSteps++; })
      }
      .width('100%').justifyContent(FlexAlign.SpaceBetween)
      Row({ space: 10 }) {
        Button('适宽书写').height(40).layoutWeight(1).fontSize(15).buttonStyle(ButtonStyleMode.NORMAL)
          .onClick(() => { this.fitWidth = true; this.fitRequest++; this.showPaper = false; })
        Button('显示整页').height(40).layoutWeight(1).fontSize(15).buttonStyle(ButtonStyleMode.NORMAL)
          .onClick(() => { this.fitWidth = false; this.fitRequest++; this.showPaper = false; })
      }
      .width('100%')
    }
    .width(278).padding(16)
  }

  @Builder
  moreActions() {
    Menu() {
      if (this.panorama.open) {
        if (this.windowWidth >= 920) {
          MenuItem({ content: this.panorama.layout.fitted ? '全景滚动' : '三栏同屏' })
            .onClick(() => { this.panorama.toggleFit(); })
        }
        MenuItem({ content: '回到笔记' }).onClick(() => { this.navigate(Viewpoint.Notes); })
        MenuItem({ content: '主对话' }).onClick(() => { this.navigate(Viewpoint.Main); })
        MenuItem({ content: '旁聊' }).onClick(() => { this.navigate(Viewpoint.Side); })
        MenuItem({ content: '恢复默认宽度' }).onClick(() => { this.panorama.reset(); })
        if (this.windowWidth < 390) {
          MenuItem({ content: '页面缩略图' }).onClick(() => { this.togglePages(); })
        }
      }
      if (!this.showRedo()) {
        MenuItem({ content: '重做' }).enabled(this.canRedo).onClick(() => { this.redo(); })
      }
      MenuItem({ content: '跳转到页码' }).onClick(() => { this.openJumpDialog(); })
      MenuItem({ content: '新建页面' }).onClick(() => { this.addPage(); })
      MenuItem({ content: this.stylusOnly ? '允许手指书写' : '仅手写笔' })
        .onClick(() => { this.toggleStylusOnly(!this.stylusOnly); })
      MenuItem({ content: this.focused ? '显示工具栏' : '专注书写' })
        .onClick(() => {
          this.focused = !this.focused;
          this.showBrush = false;
          this.pagesOpen = false;
        })
      MenuItem({ content: '清空笔迹' }).enabled(this.strokeCount > 0)
        .onClick(() => { this.confirmClear(); })
      MenuItem({ content: '删除本页' }).enabled(this.pageCount > 1)
        .onClick(() => { this.deletePage(); })
    }
  }

  @Builder
  historyActions() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.undo')).toolbarIcon()
    }
    .toolbarAction('撤销').id('undo').enabled(this.canUndo).onClick(() => { this.undo(); })
    if (this.showRedo()) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.redo')).toolbarIcon()
      }
      .toolbarAction('重做').id('redo').enabled(this.canRedo).onClick(() => { this.redo(); })
    }
  }

  @Styles
  workspacePane() {
    .height('100%')
    .border({ width: this.panorama.open ? 1 : 0, radius: this.panorama.open ? 16 : 0,
      color: $r('sys.color.comp_divider') })
    .clip(true)
  }

  build() {
    Column() {
      Row() {
        Row() {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left')).toolbarIcon()
          }
          .toolbarAction('返回笔记库').id('library').onClick(() => { this.onBack(); })
          if (!this.panorama.open || this.windowWidth >= 390) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph(this.pagesOpen ? $r('sys.symbol.close_sidebar') : $r('sys.symbol.open_sidebar')).toolbarIcon()
            }
            .toolbarAction('页面缩略图').id('pages').onClick(() => { this.togglePages(); })
          }
          if (this.panorama.open) {
            PanoramaBar({ panorama: this.panorama, span: this.trackWidth() })
          } else if (this.windowWidth >= 1112 || (!this.singleRow && this.windowWidth >= 506) || (this.focused && this.windowWidth >= 550)) {
            Column() {
              Text(this.notebookName).fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`第 ${this.pageIndex + 1} / ${this.pageCount} 页`).fontSize(11).fontColor($r('sys.color.font_secondary'))
            }
            .alignItems(HorizontalAlign.Start).width(this.windowWidth >= 1200 ? 160 : 120)
          }
        }
        if (this.singleRow && !this.focused) {
          Row() {
            this.historyActions()
            Divider().vertical(true).height(18).margin({ left: 5, right: 5 })
            this.writingBar()
          }
        }
        Row() {
          if (this.focused && this.windowWidth - this.trackWidth() >= 380) {
            this.selectionButton()
          }
          if (!this.singleRow || this.focused) {
            this.historyActions()
          }
          if (this.windowWidth - this.trackWidth() >= (this.singleRow && !this.focused ? 601 : 260)) {
            Button({ type: ButtonType.Circle }) {
              Stack() {
                if (this.stylusOnly) {
                  Circle().width(32).height(32).fill($r('sys.color.comp_emphasize_secondary'))
                }
                SymbolGlyph(this.stylusOnly ? $r('sys.symbol.hand_slash') : $r('sys.symbol.hand_draw'))
                  .fontSize(20).fontColor([this.stylusOnly ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_primary')])
              }
            }
            .toolbarAction('仅手写笔').id('pen-only').accessibilityDescription(this.stylusOnly ? '已开启' : '已关闭')
            .onClick(() => { this.toggleStylusOnly(!this.stylusOnly); })
          }
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.grid')).toolbarIcon()
          }
          .toolbarAction('纸张与缩放').id('paper').onClick(() => { this.showPaper = !this.showPaper; })
          .bindPopup(this.showPaper, {
            builder: this.paperSettings, placement: Placement.BottomRight, enableArrow: false,
            onStateChange: (state) => { this.showPaper = state.isVisible; }
          })
          if (this.windowWidth >= 1200) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.plus_square')).toolbarIcon()
            }
            .toolbarAction('新建页面').id('add-page').onClick(() => { this.addPage(); })
          }
          Button({ type: ButtonType.Circle }) {
            Stack() {
              if (this.panorama.open) {
                Circle().width(32).height(32).fill($r('sys.color.comp_emphasize_secondary'))
              }
              SymbolGlyph($r('sys.symbol.wand_and_stars')).fontSize(21).fontColor([$r('sys.color.icon_emphasize')])
            }
          }
          .toolbarAction('AI 助手').id('assistant').onClick(() => {
            if (this.panorama.open) {
              this.closePanel(false);
            } else {
              this.pagesOpen = false;
              this.navigate(Viewpoint.Reading);
            }
          })
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle')).toolbarIcon()
          }
          .toolbarAction('更多').id('more').bindMenu(this.moreActions)
        }
      }
      .width('100%').height(40).justifyContent(FlexAlign.SpaceBetween).padding({ left: 6, right: 6 })
      if (!this.singleRow && !this.focused) {
        Scroll() {
          this.writingBar()
        }
        .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .height(40).constraintSize({ maxWidth: '100%' })
      }
      Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5)
      if (this.saveFailed) {
        Text('保存失败，请检查存储空间').fontSize(13).fontColor($r('sys.color.warning'))
      }
      // No horizontal scroll container around the canvas. The navigator owns
      // movement of the view, so the paper keeps its stylus and pinch gestures.
      Stack({ alignContent: Alignment.Start }) {
        Row() {
          if (this.pagesOpen) {
            this.pageRail()
          }
          this.paperCanvas()
        }
        .width(this.windowWidth > 0 ? this.panorama.layout.note : '100%').workspacePane()
        .id(this.panorama.open ? 'pane-notes' : '')
        .translate({ x: -this.panorama.layout.offset })
        .animation({ duration: this.panorama.glide ? 220 : 0, curve: Curve.EaseInOut })
        if (this.panorama.open) {
          Column() {
            StudyPanel({
              assistant: this.assistant, peer: this.side, account: this.account,
              onBranch: (turn: StudyTurn) => { this.branch(turn); },
              onFocusPane: () => { this.ensureVisible(false); },
              onSelect: () => { this.startSelection(); },
              onReveal: (source: QuestionSource) => { this.reveal(source); },
              onClose: () => { this.closePanel(false); }
            })
          }
          .width(this.panorama.layout.main).workspacePane().id('pane-main')
          .translate({ x: this.panorama.layout.mainX - this.panorama.layout.offset })
          .animation({ duration: this.panorama.glide ? 220 : 0, curve: Curve.EaseInOut })
          Column() {
            StudyPanel({
              assistant: this.side, peer: this.assistant, account: this.account, side: true,
              onBranch: (turn: StudyTurn) => { this.branch(turn); },
              onLocate: (turn: StudyTurn) => {
                this.assistant.page = StudyPage.Conversation;
                this.assistant.locate = this.assistant.turns.indexOf(turn);
                this.navigate(Viewpoint.Main);
              },
              onFocusPane: () => { this.ensureVisible(true); },
              onSelect: () => { this.startSelection(true); },
              onReveal: (source: QuestionSource) => { this.reveal(source); },
              onClose: () => { this.closePanel(true); }
            })
          }
          .width(this.panorama.layout.side).workspacePane().id('pane-side')
          .translate({ x: this.panorama.layout.sideX - this.panorama.layout.offset })
          .animation({ duration: this.panorama.glide ? 220 : 0, curve: Curve.EaseInOut })
          DividerGrip({ panorama: this.panorama, first: true })
          DividerGrip({ panorama: this.panorama, first: false })
        }
      }
      .layoutWeight(1)
      .width(this.windowWidth > 0 ? this.panorama.layout.width : '100%').clip(true)
      .margin({ top: this.panorama.layout.inset, bottom: this.panorama.layout.inset })
      .backgroundColor($r('sys.color.background_primary'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_primary'))
    .onAreaChange((_old: Area, area: Area) => {
      this.windowWidth = Number(area.width);
      this.panorama.reflow(this.windowWidth);
      this.singleRow = this.windowWidth >= 648;
      this.showWidths = this.singleRow ? this.windowWidth >= 780 : this.windowWidth >= 434;
      this.showColors = this.windowWidth >= 976;
    })
  }

  @Builder
  paperCanvas() {
    Stack() {
      InkCanvas({
        paper: this.paper,
        documentId: this.documentId,
        readPages: (): NotePage[] => this.controller.currentNotebook().pages,
        jumpRequest: this.jumpRequest,
        selecting: this.selecting,
        onSelection: (clip?: QuestionClip) => { this.attach(clip); },
        interactive: true,
        fitWidth: this.fitWidth,
        fitRequest: this.fitRequest,
        zoomSteps: this.zoomSteps,
        revealSource: this.revealSource,
        revealRequest: this.revealRequest,
        onZoom: (value: number) => { this.zoomPercent = value; },
        pageIndex: this.pageIndex,
        onRead: (index: number, settled: boolean) => { this.followPage(index, settled); },
        onAppend: () => { this.addPage(); },
        renderVersion: this.renderVersion,
        tool: this.tool,
        color: this.toolColors[this.tool],
        strokeSize: this.strokeSize,
        stylusOnly: this.stylusOnly,
        onStrokeCommitted: (id: string, stroke: InkStroke) => { this.handleStrokeCommitted(id, stroke); },
        onEraseStrokes: (id: string, ids: string[]) => { this.handleEraseStrokes(id, ids); }
      })
    }
    .layoutWeight(1)
    .height('100%')
    .clip(true)
  }
}

@CustomDialog
struct PageJumpDialog {
  controller?: CustomDialogController;
  @Prop total: number = 1;
  @Prop initial: string = '';
  onJump: (page: number) => void = () => {};
  @State text: string = '';
  @State error: string = '';

  aboutToAppear(): void {
    this.text = this.initial;
  }

  private submit(): void {
    const n = parsePageNumber(this.text, this.total);
    if (n < 1) {
      this.error = `请输入 1 到 ${this.total} 之间的整数页码`;
      return;
    }
    this.onJump(n);
    this.controller?.close();
  }

  build() {
    Column({ space: 12 }) {
      Text('跳转到页码').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
        .width('100%')
      TextInput({ placeholder: `1 - ${this.total}`, text: $$this.text })
        .type(InputType.Number).width('100%').height(44).id('jump-page-input')
        .accessibilityText('目标页码')
        .onSubmit(() => { this.submit(); })
      if (this.error) {
        Text(this.error).fontSize(12).fontColor($r('sys.color.warning')).width('100%')
      }
      Row({ space: 12 }) {
        Button('取消').layoutWeight(1).height(40).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => { this.controller?.close(); })
        Button('跳转').layoutWeight(1).height(40).onClick(() => { this.submit(); })
      }.width('100%')
    }
    .padding(20).width(290)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .borderRadius(20)
  }
}
