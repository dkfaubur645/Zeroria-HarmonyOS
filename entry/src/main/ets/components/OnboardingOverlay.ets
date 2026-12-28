import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';
import { LengthMetrics } from '@kit.ArkUI';
import { OnboardingManager, OnboardingStepInfo } from '../data/OnboardingManager';

@Component
export struct OnboardingOverlay {
  @Prop @Watch('measureTarget') step: OnboardingStepInfo = OnboardingManager.STEPS[0];
  @StorageProp('readerTint') private palette: number = 0;
  @Prop tint: ResourceColor = $r('sys.color.brand');
  onNext: () => void = () => {};
  onPrev: () => void = () => {};
  onSkip: () => void = () => {};

  private textScroller: Scroller = new Scroller();
  private measureTimer: number = -1;
  @State private panelWidth: number = 360;
  @State private panelHeight: number = 760;
  @State private hasTargetRect: boolean = false;
  @State private targetX: number = 0;
  @State private targetY: number = 0;
  @State private targetW: number = 0;
  @State private targetH: number = 0;

  aboutToAppear(): void {
    this.measureTarget();
  }

  aboutToDisappear(): void { clearTimeout(this.measureTimer); }

  private measureTarget(): void {
    clearTimeout(this.measureTimer);
    this.hasTargetRect = false;
    try { this.textScroller.scrollEdge(Edge.Top); } catch (_) {}
    const id = this.step.targetId;
    if (id.length === 0) {
      return;
    }
    this.measureTimer = setTimeout((): void => {
      if (this.step.targetId !== id) return;
      try {
        const rect = this.getUIContext().getComponentUtils().getRectangleById(id);
        const w = this.getUIContext().px2vp(rect.size.width);
        const h = this.getUIContext().px2vp(rect.size.height);
        const own = this.getUIContext().getComponentUtils().getRectangleById('zeroria_guide_overlay');
        const x = this.getUIContext().px2vp(rect.windowOffset.x - own.windowOffset.x);
        const y = this.getUIContext().px2vp(rect.windowOffset.y - own.windowOffset.y);
        if (w > 12 && h > 12 && h < this.panelHeight * 0.7 && y >= 0 && y+h < this.panelHeight && x+w > 0 && x < this.panelWidth) {
          this.targetX = Math.max(4, x - 4);
          this.targetY = Math.max(4, y - 4);
          this.targetW = Math.min(this.panelWidth - this.targetX - 4,w + 8);
          this.targetH = h + 8;
          this.hasTargetRect = true;
        }
      } catch (_) {
        this.hasTargetRect = false;
      }
    }, 120);
  }

  private counterLabel(): string {
    if (this.step.id === 'EMPTY') {
      return '阅读提示';
    }
    return `${this.step.indexInSection} / ${this.step.sectionTotal}`;
  }

  private isLastStep(): boolean {
    return this.step.id === 'SETTINGS' || this.step.id.startsWith('ADD_') && this.step.indexInSection === this.step.sectionTotal;
  }

  private canGoBack(): boolean {
    return (this.step.isWelcome || this.step.id.startsWith('ADD_')) && this.step.indexInSection > 1;
  }

  build() {
    Stack({ alignContent: !this.hasTargetRect || this.panelHeight < 460 ? Alignment.Center :
      this.step.targetId.startsWith('guide_comic_') ? (this.targetY < this.panelHeight*0.3 ? Alignment.Top : Alignment.Bottom) :
      this.targetY < this.panelHeight * 0.45 ? Alignment.Bottom : Alignment.Top }) {
      // Scrim absorbs all touch events so highlighted UI is visual-only during the guide.
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#A610131C')
        .onClick((): void => {})

      if (this.hasTargetRect) {
        Column()
          .width(this.targetW)
          .height(this.targetH)
          .position({ x: this.targetX, y: this.targetY })
          .borderRadius(16)
          .border({ width: 2, color: '#FFFFFF' })
          .backgroundColor('#18FFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: this.panelHeight < 420 ? 6 : 12 }) {
        Row() {
          InkIcon({symbol:this.step.isWelcome ? [0,6,1,4,0,4][this.step.indexInSection-1] : 34,side:18,tint:this.tint})
          Text(this.step.section).margin({left:8})
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tint)
            .layoutWeight(1)
          Text(this.counterLabel())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ui_text_muted'))
        }
        .width('100%')

        if ((this.step.isWelcome || this.step.targetId.startsWith('guide_comic_')) && this.panelHeight > 420) {
          Row({ space: 5 }) {
            ForEach([1,2,3,4,5,6].slice(0,this.step.sectionTotal), (segment: number) => {
              Blank()
                .layoutWeight(1)
                .height(4)
                .borderRadius(2)
                .backgroundColor(segment <= this.step.indexInSection ? this.tint : $r('app.color.ui_border'))
            }, (segment: number): string => `seg_${segment}`)
          }
          .width('100%')
          .margin({ top: 2, bottom: 2 })
        }

        Scroll(this.textScroller) {
          Column({space:10}) {
        Text(this.step.title)
          .fontSize(this.step.isWelcome ? 24 : 20).fontFamily('serif')
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary'))
          .width('100%')

        Text(this.step.body)
          .fontSize(15)
          .fontColor($r('app.color.ui_text_body'))
          .lineSpacing(LengthMetrics.vp(5))
          .width('100%')
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').constraintSize({maxHeight:Math.max(62,this.panelHeight - 200)})
          .scrollBar(BarState.Auto)

        Row({ space: 6 }) {
          Text('跳过')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_muted'))
            .fontWeight(FontWeight.Bold).textAlign(TextAlign.Center).height(48).layoutWeight(1)
            .onClick((): void => this.onSkip())

          if (this.canGoBack()) {
            Button('上一步')
              .height(48).layoutWeight(1)
              .fontSize(14)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .borderRadius(14)
              .onClick((): void => this.onPrev())
          }

          Button(this.isLastStep() ? '完成' : '下一步')
            .height(48).layoutWeight(1)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(InkTheme.fill(this.palette))
            .borderRadius(14)
            .onClick((): void => this.onNext())
        }
        .width('100%')
        .margin({ top: 6 })
      }
      .width('91%')
      .constraintSize({ maxWidth: 420 })
      .padding({ left: 18, right: 18, top: 16, bottom: 14 })
      .backgroundColor($r('app.color.ui_surface'))
      .borderRadius(24)
      .shadow({ radius: 22, color: '#55000000', offsetY: 8 })
      .margin({top:this.panelHeight < 460 ? 8 : this.hasTargetRect && this.step.targetId.startsWith('guide_comic_') ?
        Math.min(this.panelHeight-320,this.targetY+this.targetH+16) : 48,
        bottom:this.panelHeight < 460 ? 8 : this.step.targetId === 'guide_comic_slider' ? 110 : 36})
      .transition(TransitionEffect.OPACITY.animation({duration:190,curve:Curve.EaseOut}))
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_,area: Area): void => {
      const width = Number(area.width) || 360;
      const height = Number(area.height) || 760;
      if (this.panelWidth !== width || this.panelHeight !== height) {
        this.panelWidth = width;
        this.panelHeight = height;
        this.measureTarget();
      }
    })
    .id('zeroria_guide_overlay')
    .zIndex(999)
  }
}
