import { PaneLayout, Panorama } from '../model/Panorama';

// Some ArkUI versions round fractional steps to whole slider units. Keep the
// native control's range integral and convert to the workspace fraction here.
const STEPS: number = 1000;

@Component
export struct PanoramaBar {
  @ObjectLink panorama: Panorama;
  @Prop span: number = 120;

  build() {
    Slider({ value: this.panorama.position() * STEPS, min: 0, max: STEPS, step: 1, style: SliderStyle.OutSet })
      .width(this.span).height(40).trackThickness(1.5)
      .trackColor($r('sys.color.icon_secondary')).selectedColor($r('sys.color.icon_secondary'))
      .blockSize({ width: 15, height: 15 }).blockColor($r('sys.color.background_primary'))
      .blockBorderColor($r('sys.color.icon_primary')).blockBorderWidth(1.75)
      .id('view-track').accessibilityText('左右移动视角')
      .onChange((value: number, mode: SliderChangeMode) => {
        if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Click) {
          this.getUIContext().getFocusController().clearFocus();
        }
        this.panorama.pan(value / STEPS);
        if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
          this.panorama.settleSlider();
        }
      })
  }
}

@Component
export struct DividerGrip {
  @ObjectLink panorama: Panorama;
  first: boolean = true;
  @State private active: boolean = false;
  private start?: PaneLayout;

  build() {
    Stack() {
      Row().width(this.active ? 6 : 4).height(36).borderRadius(3)
        .backgroundColor(this.active ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_secondary'))
    }
    .width(34).height(92).id(this.first ? 'grip-notes' : 'grip-side')
    .accessibilityText(this.first ? '调整笔记与主对话宽度' : '调整主对话与旁聊宽度')
    .translate({ x: (this.first ? this.panorama.layout.mainX : this.panorama.layout.sideX) -
      this.panorama.layout.offset - this.panorama.layout.gap / 2 - 17 })
    .animation({ duration: this.panorama.glide ? 220 : 0, curve: Curve.EaseInOut })
    .gesture(GestureGroup(GestureMode.Exclusive,
      PanGesture({ direction: PanDirection.Horizontal, distance: 2 })
        .onActionStart(() => {
          this.getUIContext().getFocusController().clearFocus();
          this.active = true;
          this.start = this.panorama.layout;
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.start) {
            this.panorama.resize(this.start, this.first, event.offsetX);
          }
        })
        .onActionCancel(() => { this.active = false; })
        .onActionEnd(() => { this.active = false; }),
      TapGesture({ count: 2 }).onAction(() => { this.panorama.reset(); })
    ))
  }
}
