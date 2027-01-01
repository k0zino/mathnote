import { StudyAccount, StudyAssistant, StudyPage } from '../model/StudyAssistant';
import { QuestionSource } from '../ink/QuestionSelection';
import { PRESETS, StudyService, StudyTurn } from '../model/StudyService';

@Component
struct StudySettings {
  @ObjectLink account: StudyAccount;
  @ObjectLink assistant: StudyAssistant;
  @State base: string = '';
  @State model: string = '';
  @State secret: string = '';
  @State saving: boolean = false;
  @State error: string = '';

  aboutToAppear(): void {
    this.base = this.account.service.base;
    this.model = this.account.service.model;
    this.secret = this.account.service.key;
  }

  private preset(index: number): void {
    if (this.base !== PRESETS[index].base) {
      this.secret = '';
    }
    this.base = PRESETS[index].base;
    this.model = PRESETS[index].model;
  }

  private async save(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      await this.account.configure(new StudyService(this.base.trim(), this.model.trim(), this.secret.trim()));
      this.assistant.error = '';
      this.assistant.page = StudyPage.Conversation;
    } catch (err) {
      this.error = (err as Error).message;
      this.saving = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('AI 设置').fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1)
          .fontColor($r('sys.color.font_primary'))
        Button('使用预设').buttonStyle(ButtonStyleMode.TEXTUAL).height(44).fontSize(15)
          .bindMenu([
            { value: 'OpenAI', action: () => this.preset(0) },
            { value: '通义千问', action: () => this.preset(1) },
            { value: '智谱', action: () => this.preset(2) }
          ])
      }
      .width('100%')
      Scroll() {
        Column({ space: 8 }) {
          Text('接口地址（含版本路径）').fontSize(14).fontColor($r('sys.color.font_secondary'))
          TextInput({ text: this.base, placeholder: 'https://…/v1' })
            .id('study-base').width('100%').height(46).fontSize(15)
            .onChange((value: string) => { this.base = value; this.secret = ''; })
          Text('模型名称').fontSize(14).fontColor($r('sys.color.font_secondary'))
          TextInput({ text: this.model, placeholder: '支持图片的模型' })
            .id('study-model').width('100%').height(46).fontSize(15)
            .onChange((value: string) => { this.model = value; })
          Text('API Key').fontSize(14).fontColor($r('sys.color.font_secondary'))
          TextInput({ text: this.secret, placeholder: '输入密钥' })
            .id('study-key').width('100%').height(46).fontSize(15).type(InputType.Password)
            .enableAutoFill(false).showPasswordIcon(false)
            .onChange((value: string) => { this.secret = value; })
          Text('使用兼容 OpenAI Chat Completions 的图像模型。密钥保存在本机安全资产中，留空保存可移除。更改接口后需重新输入。')
            .fontSize(13).fontColor($r('sys.color.font_secondary')).lineHeight(19)
          if (this.error) {
            Text(this.error).fontSize(14).fontColor($r('sys.color.warning'))
          }
        }
        .width('100%').alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      Row({ space: 12 }) {
        Button('取消').height(44).layoutWeight(1).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => { this.assistant.page = StudyPage.Conversation; })
        Button('保存').height(44).layoutWeight(1).id('study-save')
          .onClick(() => { this.save(); })
      }
      .width('100%')
    }
    .width('100%').height('100%').padding(16).enabled(!this.saving)
  }
}

@Component
struct StudyPreview {
  @ObjectLink assistant: StudyAssistant;
  @State private magnification: number = 1;
  @State private x: number = 0;
  @State private y: number = 0;
  private zoom: number = 1;
  private startX: number = 0;
  private startY: number = 0;
  private viewWidth: number = 0;
  private viewHeight: number = 0;

  private move(x: number, y: number): void {
    const maxX = (this.magnification - 1) * this.viewWidth / 2;
    const maxY = (this.magnification - 1) * this.viewHeight / 2;
    this.x = Math.min(maxX, Math.max(-maxX, x));
    this.y = Math.min(maxY, Math.max(-maxY, y));
  }

  build() {
    Column() {
      Row() {
        Text(this.assistant.clip?.label || '').layoutWeight(1).fontColor($r('sys.color.font_secondary'))
        Button('完成').buttonStyle(ButtonStyleMode.TEXTUAL).height(44)
          .onClick(() => { this.assistant.page = StudyPage.Conversation; })
      }
      .padding({ left: 20, right: 8, top: 4, bottom: 4 }).width('100%')
      Stack() {
        if (this.assistant.clip) {
          Image(this.assistant.clip.bitmap).objectFit(ImageFit.Contain).width('100%').height('100%')
            .scale({ x: this.magnification, y: this.magnification }).translate({ x: this.x, y: this.y })
        }
      }
      .width('100%').layoutWeight(1).clip(true)
      .onAreaChange((_old: Area, area: Area) => {
        this.viewWidth = Number(area.width);
        this.viewHeight = Number(area.height);
        this.move(this.x, this.y);
      })
      .gesture(GestureGroup(GestureMode.Parallel,
        PinchGesture().onActionStart(() => { this.zoom = this.magnification; })
          .onActionUpdate((event: GestureEvent) => {
            this.magnification = Math.min(5, Math.max(1, this.zoom * event.scale));
            this.move(this.x, this.y);
          }),
        PanGesture().onActionStart(() => { this.startX = this.x; this.startY = this.y; })
          .onActionUpdate((event: GestureEvent) => { this.move(this.startX + event.offsetX, this.startY + event.offsetY); }),
        TapGesture({ count: 2 }).onAction(() => {
          this.magnification = this.magnification === 1 ? 2 : 1;
          this.move(0, 0);
        })
      ))
    }
    .width('100%').height('100%')
  }
}

@Component
export struct StudyPanel {
  @ObjectLink @Watch('conversationChanged') assistant: StudyAssistant;
  @ObjectLink account: StudyAccount;
  @ObjectLink peer: StudyAssistant;
  side: boolean = false;
  onBranch: (turn: StudyTurn) => void = () => {};
  onLocate: (turn: StudyTurn) => void = () => {};
  onFocusPane: () => void = () => {};
  onSelect: () => void = () => {};
  onClose: () => void = () => {};
  onReveal: (source: QuestionSource) => void = () => {};
  private scroller: Scroller = new Scroller();
  @State private compact: boolean = false;
  private lastTurn: string = '';
  private scrollTimer: number = -1;

  aboutToAppear(): void {
    this.conversationChanged();
  }

  aboutToDisappear(): void {
    clearTimeout(this.scrollTimer);
  }

  conversationChanged(): void {
    const current = `${this.assistant.turns.length}:${!!this.assistant.pending}`;
    if (current === this.lastTurn && this.assistant.locate < 0) {
      return;
    }
    this.lastTurn = current;
    clearTimeout(this.scrollTimer);
    const count = this.assistant.turns.length + (this.assistant.pending ? 1 : 0);
    if (count) {
      this.scrollTimer = setTimeout(() => {
        if (this.assistant.page === StudyPage.Conversation || this.assistant.page === StudyPage.Confirm) {
          const index = this.assistant.locate;
          this.scroller.scrollToIndex(index >= 0 ? index : count - 1, false, ScrollAlign.START);
          this.assistant.locate = -1;
        }
      }, 0);
    }
  }

  private settings(): void {
    this.onFocusPane();
    this.assistant.page = StudyPage.Settings;
  }

  private preview(): void {
    if (this.assistant.clip) {
      this.onFocusPane();
      this.assistant.page = StudyPage.Preview;
    }
  }

  private clear(): void {
    this.assistant.clear();
    if (!this.side) {
      this.peer.reference = undefined;
    }
  }

  private send(): void {
    if (!this.account.service.key) {
      this.settings();
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.assistant.send(this.account.service);
  }

  @Builder
  header() {
    Row() {
      SymbolGlyph(this.side ? $r('sys.symbol.ellipsis_message') : $r('sys.symbol.wand_and_stars'))
        .fontSize(21).fontColor([$r('sys.color.icon_emphasize')])
      Text(this.side ? '旁聊' : '主对话').margin({ left: 8 }).fontSize(17).fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary')).layoutWeight(1)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.gearshape')).fontSize(20).fontColor([$r('sys.color.icon_primary')])
      }
      .buttonStyle(ButtonStyleMode.TEXTUAL).width(44).height(44).id(this.side ? 'side-settings' : 'study-settings')
      .accessibilityText(this.side ? '旁聊 AI 设置' : 'AI 设置').enabled(this.account.ready && !this.assistant.pending)
      .onClick(() => { this.settings(); })
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.trash')).fontSize(20).fontColor([$r('sys.color.icon_primary')])
      }
      .buttonStyle(ButtonStyleMode.TEXTUAL).width(44).height(44).id(this.side ? 'side-clear' : 'study-clear')
      .accessibilityText(this.side ? '清空旁聊' : '清空主对话')
      .enabled(this.assistant.turns.length > 0 || !!this.assistant.clip || !!this.assistant.draft || !!this.assistant.reference)
      .onClick(() => { this.onFocusPane(); this.assistant.page = StudyPage.Confirm; })
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(19).fontColor([$r('sys.color.icon_primary')])
      }
      .buttonStyle(ButtonStyleMode.TEXTUAL).width(44).height(44).id(this.side ? 'side-close' : 'study-close')
      .accessibilityText(this.side ? '收起旁聊' : '关闭助手')
      .onClick(() => { this.onClose(); })
    }
    .width('100%').height(this.compact ? 44 : 48).padding({ left: 16, right: 6 })
  }

  @Builder
  confirmClear() {
    Row() {
      Text(this.side ? '清空旁聊？' : '清空主对话？').fontSize(15).layoutWeight(1).fontColor($r('sys.color.font_primary'))
      Button('取消').height(44).fontSize(15).buttonStyle(ButtonStyleMode.TEXTUAL)
        .onClick(() => { this.assistant.page = StudyPage.Conversation; })
      Button('清空').height(44).fontSize(15).buttonStyle(ButtonStyleMode.TEXTUAL)
        .fontColor($r('sys.color.warning')).onClick(() => { this.clear(); })
    }
    .width('100%').height(this.compact ? 44 : 48).padding({ left: 16, right: 6 })
  }

  @Builder
  empty() {
    Column({ space: 10 }) {
      Text(this.assistant.reference ? '想追问哪一步？' : this.assistant.clip ? '想先弄懂哪一步？' :
        this.side ? '单独聊一个问题' : '从一道题开始')
        .fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
      if (this.assistant.reference || this.assistant.clip) {
        ForEach(this.assistant.reference ? ['这一步为什么成立？', '换一种方法讲解', '举一个类似的例子'] :
          ['分步讲解这道题', '只给提示，先不说答案', '检查我的推导，指出第一处错误'], (prompt: string) => {
          Button(prompt).fontSize(14).height(44).buttonStyle(ButtonStyleMode.NORMAL)
            .onClick(() => { this.assistant.draft = prompt; })
        }, (prompt: string) => prompt)
      } else {
        Text(this.side ? '从主对话引用一条回答，或在这里另起话题。旁聊内容只留在这里。' :
          '在 PDF 或手写笔记上圈出题目，也可以直接输入问题。').fontSize(15).lineHeight(23)
          .fontColor($r('sys.color.font_secondary'))
        if (this.side && this.peer.turns.length > 0) {
          Button('引用主对话最新回答').fontSize(15).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
            .onClick(() => { this.onBranch(this.peer.turns[this.peer.turns.length - 1]); })
        }
        Button('圈选提问').fontSize(15).height(44).buttonStyle(ButtonStyleMode.NORMAL)
          .onClick(() => { this.onSelect(); })
      }
      if (this.account.error) {
        Text(this.account.error).fontSize(14).fontColor($r('sys.color.warning'))
      }
      if (this.account.ready && !this.account.service.key) {
        Button('设置图像模型').fontSize(15).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => { this.settings(); })
      }
    }
    .width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  question(text: string, source?: QuestionSource) {
    Column({ space: 5 }) {
      if (source) {
        Button(`${source.label} ↗`).fontSize(13).height(40).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText(`回到题目，${source.label}`)
          .onClick(() => { if (source) { this.onReveal(source); } })
      }
      Text(text).fontSize(16).fontColor($r('sys.color.font_primary')).copyOption(CopyOptions.LocalDevice)
        .backgroundColor($r('sys.color.comp_emphasize_secondary')).borderRadius(16)
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    }
    .width('100%').alignItems(HorizontalAlign.End)
  }

  @Builder
  conversation() {
    List({ scroller: this.scroller, space: 20 }) {
      if (this.assistant.turns.length === 0 && !this.assistant.pending) {
        ListItem() { this.empty() }
      }
      ForEach(this.assistant.turns, (turn: StudyTurn, index: number) => {
        ListItem() {
          Column({ space: 12 }) {
            this.question(turn.question, turn.source)
            Text(turn.answer).width('100%').fontSize(16).lineHeight(25).fontColor($r('sys.color.font_primary'))
              .copyOption(CopyOptions.LocalDevice)
            if (!this.side) {
              Button('在旁聊追问').fontSize(14).height(40).buttonStyle(ButtonStyleMode.TEXTUAL)
                .enabled(!this.peer.pending).onClick(() => { this.onBranch(turn); })
            }
          }
          .width('100%').alignItems(HorizontalAlign.Start)
        }
      }, (turn: StudyTurn, index: number) => `${index}-${turn.question.slice(0, 32)}`)
      if (this.assistant.pending) {
        ListItem() {
          Column({ space: 12 }) {
            this.question(this.assistant.pending, this.assistant.clip?.source)
            Row({ space: 10 }) {
              LoadingProgress().width(20).height(20)
              Text('正在思考…').fontSize(14).fontColor($r('sys.color.font_secondary'))
            }
            .width('100%')
          }
        }
      }
    }
    .width('100%').layoutWeight(1).padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  @Builder
  composer() {
    Column({ space: 7 }) {
      if (this.assistant.error) {
        Row() {
          Text(this.assistant.error).fontSize(13).fontColor($r('sys.color.warning')).layoutWeight(1)
          Button('重试').buttonStyle(ButtonStyleMode.TEXTUAL).height(44)
            .onClick(() => { this.send(); })
        }.width('100%')
      }
      if (this.assistant.reference) {
        Row() {
          Column({ space: 3 }) {
            Text('引用主对话 · 查看原回答').fontSize(13).fontColor($r('sys.color.font_emphasize'))
            Text(this.assistant.reference.answer).fontSize(12).fontColor($r('sys.color.font_secondary'))
              .maxLines(this.compact ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1).alignItems(HorizontalAlign.Start).id('side-reference')
          .onClick(() => { if (this.assistant.reference) { this.onLocate(this.assistant.reference); } })
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill')).fontSize(18).fontColor([$r('sys.color.icon_secondary')])
          }
          .buttonStyle(ButtonStyleMode.TEXTUAL).height(44).width(44).id('remove-reference').accessibilityText('移除引用')
          .enabled(!this.assistant.pending).onClick(() => { this.assistant.reference = undefined; })
        }
        .width('100%')
      }
      if (this.assistant.clip) {
        Row({ space: 10 }) {
          Image(this.assistant.clip.bitmap).width(this.compact ? 62 : 92).height(this.compact ? 42 : 64)
            .objectFit(ImageFit.Contain).borderRadius(7).backgroundColor(Color.White)
            .id(this.side ? 'side-preview' : 'study-preview').accessibilityText(this.side ? '预览旁聊选区' : '预览选区')
            .onClick(() => { this.preview(); })
          Column({ space: 2 }) {
            Text(this.assistant.clip.label).fontSize(14).fontColor($r('sys.color.font_emphasize'))
            Text('定位原页').fontSize(12).fontColor($r('sys.color.font_secondary'))
          }
          .layoutWeight(1).height(44).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
          .onClick(() => { if (this.assistant.clip) { this.onReveal(this.assistant.clip.source); } })
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill')).fontSize(18).fontColor([$r('sys.color.icon_secondary')])
          }
          .buttonStyle(ButtonStyleMode.TEXTUAL).height(44).width(44).id(this.side ? 'side-remove' : 'study-remove')
          .accessibilityText(this.side ? '移除旁聊选区' : '移除选区')
          .enabled(!this.assistant.pending).onClick(() => { this.assistant.clip = undefined; })
        }
        .width('100%')
      }
      Column() {
        TextArea({ text: this.assistant.draft, placeholder: this.side ? '输入旁聊问题…' :
          this.assistant.clip ? '这道题怎么做？' : '输入问题或追问…' })
          .width('100%').constraintSize({ minHeight: 44, maxHeight: this.compact ? 48 : 104 })
          .backgroundColor(Color.Transparent).fontSize(16).id(this.side ? 'side-input' : 'study-input')
          .onFocus(() => { this.onFocusPane(); })
          .enabled(!this.assistant.pending).onChange((value: string) => { this.assistant.draft = value; })
        Row() {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.circle_dashed')).fontSize(22).fontColor([$r('sys.color.icon_primary')])
          }
          .width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL).id(this.side ? 'side-reselect' : 'study-reselect')
          .accessibilityText(this.side ? '为旁聊圈选' : '重新圈选')
          .enabled(!this.assistant.pending).onClick(() => { this.onSelect(); })
          Text(this.account.service.model).fontSize(12).fontColor($r('sys.color.font_secondary'))
            .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.assistant.pending) {
            Button('停止').height(44).buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => { this.assistant.stop(); })
          } else {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_up_circle_fill')).fontSize(34).fontColor([$r('sys.color.icon_emphasize')])
            }
            .width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL).id(this.side ? 'side-send' : 'study-send')
            .accessibilityText(this.side ? '发送旁聊' : '发送')
            .enabled(this.account.ready && (!!this.assistant.draft.trim() || !!this.assistant.clip))
            .onClick(() => { this.send(); })
          }
        }
        .width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      .width('100%').backgroundColor($r('sys.color.comp_background_tertiary')).borderRadius(20)
      Text(this.assistant.reference ? (this.assistant.clip ? '发送引用、此选区和最近 2 轮旁聊' : '发送引用和最近 2 轮旁聊') :
        this.assistant.clip ? '发送此选区和最近 3 轮对话 · 不上传整份 PDF' : '发送问题与最近 3 轮对话')
        .width('100%').fontSize(11).fontColor($r('sys.color.font_secondary'))
    }
    .width('100%').padding({ left: 12, right: 12, bottom: 10 })
  }

  build() {
    Column() {
      if (this.assistant.page === StudyPage.Settings) {
        StudySettings({ assistant: this.assistant, account: this.account })
      } else if (this.assistant.page === StudyPage.Preview && this.assistant.clip) {
        StudyPreview({ assistant: this.assistant })
      } else {
        if (this.assistant.page === StudyPage.Confirm) {
          this.confirmClear()
        } else {
          this.header()
        }
        Divider()
        this.conversation()
        this.composer()
      }
    }
    .width('100%').height('100%').backgroundColor($r('sys.color.background_primary'))
    .onAreaChange((_old: Area, area: Area) => { this.compact = Number(area.height) < 420; })
  }
}
