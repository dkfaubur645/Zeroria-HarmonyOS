import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { ComicRows } from './ComicRows';
import { KeyCode } from '@kit.InputKit';
import { ComicPageImage, ComicResolver } from './ComicPageImage';
import { ComicDisplay } from '../data/ComicDisplay';
import { ChapterRecord } from '../model/Models';

@Component
export struct ComicReader {
  @Prop @Watch('refreshLayout') chapters: Array<ChapterRecord> = new Array<ChapterRecord>();
  @Link @Watch('onExternalIndexChanged') chapterIndex: number;
  @Prop @Watch('refreshLayout') readMode: number = 0;
  @Prop @Watch('refreshLayout') rtl: boolean = false;
  @Prop @Watch('applyWindow') rotation: number = 0;
  @Prop @Watch('applyWindow') keepAwake: boolean = false;
  @Prop gap: number = 6;
  @Prop fitMode: number = -1;
  @Prop showPage: boolean = true;
  @Prop @Watch('applyWindow') lightLevel: number = 0;
  @Prop quality: number = 1;
  @Prop trim: boolean = false;
  @Prop volume: boolean = false;
  @Prop @Watch('autoScroll') speed: number = 0;
  @Prop @Watch('autoScroll') paused: boolean = false;
  @StorageLink('appInForeground') @Watch('autoScroll') foreground: boolean = true;
  @State private touching: boolean = false;
  private timer: number = -1;
  private visible: boolean = false;
  resolver?: ComicResolver;
  onReachEnd: () => void = () => {};
  onPageReady: (item: ChapterRecord) => void = () => {};
  @Prop backgroundColorValue: string = '#121212';
  @Prop textColorValue: string = '#EAEAEA';
  @Prop safeTop: number = 44;
  onToggleControls: () => void = () => {};
  onPageChanged: (index: number) => void = () => {};

  @State private zoomScale: number = 1;
  @State private baseZoomScale: number = 1;
  @State private offsetX: number = 0;
  @State private offsetY: number = 0;
  @State private panStartX: number = 0;
  @State private panStartY: number = 0;
  private swiperController: SwiperController = new SwiperController();
  private listScroller: Scroller = new Scroller();
  private syncingFromInternal: boolean = false;
  // Lists may emit page zero while asynchronous image items still have zero height.
  // Keep the requested page until the reader actually starts scrolling.
  private anchored: boolean = true;

  private alignList(): void {
    if (!this.visible || this.readMode !== 1 || !this.anchored) return;
    try { this.listScroller.scrollToIndex(this.chapterIndex, false, ScrollAlign.START); }
    catch (_) { /* next page decode will align the list */ }
  }

  private rows: ComicRows = new ComicRows();

  private rowsChanged(): void {
    this.rows.reset(this.chapters,this.readMode === 2,this.rtl && this.readMode !== 1);
  }
  private stage?: window.Window;
  private priorRotation: window.Orientation = window.Orientation.UNSPECIFIED;
  private priorLight: number = -1;
  private appliedLight: number = -1;
  private priorAwake: boolean = false;
  private adjustedRotation: boolean = false;
  private adjustedAwake: boolean = false;

  private async prepareWindow(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const stage = await window.getLastWindow(ctx);
      if (!this.visible) return;
      this.stage = stage;
      this.priorLight = stage.getWindowProperties().brightness;
      this.appliedLight = this.priorLight;
      this.priorAwake = stage.getWindowProperties().isKeepScreenOn;
      this.priorRotation = stage.getPreferredOrientation();
      this.applyWindow();
    } catch (_) { /* multi-window devices can disallow orientation changes */ }
  }

  private applyWindow(): void {
    const stage = this.stage;
    if (!stage) return;
    const light = !this.visible ? this.priorLight : this.lightLevel <= 0 ? -1 : Math.max(0.02,this.lightLevel / 100);
    if (light !== this.appliedLight) {
      this.appliedLight = light;
      stage.setWindowBrightness(light).catch(() => { this.appliedLight = this.priorLight; });
    }
    const rotation = this.visible && this.rotation ? this.rotation as window.Orientation : this.priorRotation;
    const awake = this.priorAwake || (this.visible && this.keepAwake);
    if (this.adjustedRotation || rotation !== this.priorRotation) {
      this.adjustedRotation = rotation !== this.priorRotation;
      stage.setPreferredOrientation(rotation).catch(() => {});
    }
    if (this.adjustedAwake || awake !== this.priorAwake) {
      this.adjustedAwake = awake !== this.priorAwake;
      stage.setWindowKeepScreenOn(awake).catch(() => {});
    }
  }

  aboutToAppear(): void {
    this.visible = true;
    this.rowsChanged();
    this.autoScroll();
    this.prepareWindow();
  }
  aboutToDisappear(): void {
    this.visible = false;
    this.applyWindow();
    this.stage = undefined;
    if (this.timer >= 0) clearInterval(this.timer);
    this.timer = -1;
  }

  private refreshLayout(): void {
    this.rowsChanged();
    this.anchored = true;
    this.autoScroll();
    this.resetZoom();
    setTimeout((): void => {
      if (!this.visible) return;
      this.syncingFromInternal = false;
      this.onExternalIndexChanged();
    },60);
  }

  private autoScroll(): void {
    if (this.timer >= 0) clearInterval(this.timer);
    this.timer = -1;
    if (!this.visible || !this.foreground || this.paused || this.readMode !== 1 || this.speed <= 0) return;
    this.timer = setInterval((): void => {
      if (this.touching || !this.visible || this.paused || !this.foreground) return;
      this.anchored = false;
      try { this.listScroller.scrollBy(0,this.speed/12); } catch (_) { /* changing layouts */ }
    },83);
  }

  private onKey(event: KeyEvent): boolean {
    if (!this.volume || this.paused || !this.foreground || event.type !== KeyType.Down) return false;
    if (event.keyCode !== KeyCode.KEYCODE_VOLUME_UP && event.keyCode !== KeyCode.KEYCODE_VOLUME_DOWN) return false;
    const step = event.keyCode === KeyCode.KEYCODE_VOLUME_DOWN ? 1 : -1;
    const next = this.chapterIndex + step * (this.readMode === 2 ? 2 : 1);
    if (next < 0 || next >= this.chapters.length) return false;
    this.chapterIndex = next;
    this.onPageChanged(next);
    return true;
  }

  private currentSpread(): number {
    return ComicDisplay.index(this.chapterIndex,this.chapters.length,this.readMode === 2,this.rtl);
  }

  private firstPage(index: number): number {
    return ComicDisplay.page(index,this.chapters.length,this.readMode === 2,this.rtl);
  }

  private onExternalIndexChanged(): void {
    if (this.syncingFromInternal) {
      this.syncingFromInternal = false;
      return;
    }
    this.resetZoom();
    if (this.readMode === 1) {
      this.anchored = true;
      this.alignList();
    } else {
      try {
        this.swiperController.changeIndex(this.currentSpread(), false);
      } catch (_) {
        // Swiper may not be attached yet.
      }
    }
  }

  private resetZoom(): void {
    this.zoomScale = 1;
    this.baseZoomScale = 1;
    this.offsetX = 0;
    this.offsetY = 0;
    this.panStartX = 0;
    this.panStartY = 0;
  }

  private toggleDoubleTapZoom(): void {
    if (this.zoomScale > 1.05) {
      this.resetZoom();
    } else {
      this.zoomScale = 2.0;
      this.baseZoomScale = 2.0;
      this.offsetX = 0;
      this.offsetY = 0;
    }
  }

  private textBodyOf(chapter: ChapterRecord): string {
    if (chapter.content.startsWith('text:')) {
      return chapter.content.substring(5);
    }
    return chapter.content;
  }

  private commitPage(index: number): void {
    if (index < 0 || index >= this.chapters.length || index === this.chapterIndex) {
      return;
    }
    this.syncingFromInternal = true;
    this.chapterIndex = index;
    this.resetZoom();
    this.onPageChanged(index);
  }

  @Builder
  private ComicPageItem(chapter: ChapterRecord, fullHeight: boolean) {
    if (chapter.content.startsWith('image:') || chapter.remoteKey) {
      Stack({ alignContent: Alignment.Center }) {
        ComicPageImage({chapter:chapter,fullHeight:fullHeight,trim:this.trim,quality:this.quality,
          fitMode:this.readMode === 0 ? this.fitMode : -1,
          backdrop:this.backgroundColorValue,foreground:this.textColorValue,resolver:this.resolver,ready: (): void => { this.alignList(); this.onPageReady(chapter); }})
          .scale({ x: fullHeight ? this.zoomScale : 1, y: fullHeight ? this.zoomScale : 1 })
          .translate({ x: fullHeight ? this.offsetX : 0, y: fullHeight ? this.offsetY : 0 })
      }
      .width('100%')
      .height(fullHeight ? '100%' : undefined)
      .clip(true)
      .gesture(
        GestureGroup(GestureMode.Exclusive,
          TapGesture({ count: 2 }).onAction((): void => {
            if (fullHeight) {
              this.getUIContext().animateTo({duration:190,curve:Curve.EaseOut}, () => this.toggleDoubleTapZoom());
            }
          }),
          TapGesture({ count: 1 }).onAction((): void => {
            this.onToggleControls();
          }),
          PinchGesture({ fingers: 2 })
            .onActionStart((): void => {
              this.baseZoomScale = this.zoomScale;
            })
            .onActionUpdate((event: GestureEvent): void => {
              if (!fullHeight) return;
              const next = Math.max(1, Math.min(3.5, this.baseZoomScale * event.scale));
              this.zoomScale = next;
              if (next <= 1.01) {
                this.offsetX = 0;
                this.offsetY = 0;
              }
            })
            .onActionEnd((): void => {
              this.baseZoomScale = this.zoomScale;
            }),
          PanGesture({ fingers: 1 })
            .onActionStart((): void => {
              this.panStartX = this.offsetX;
              this.panStartY = this.offsetY;
            })
            .onActionUpdate((event: GestureEvent): void => {
              if (!fullHeight || this.zoomScale <= 1.05) return;
              const maxOffset = 220 * (this.zoomScale - 1);
              this.offsetX = Math.max(-maxOffset, Math.min(maxOffset, this.panStartX + event.offsetX));
              this.offsetY = Math.max(-maxOffset, Math.min(maxOffset, this.panStartY + event.offsetY));
            })
        )
      )
      .onGestureJudgeBegin((info: GestureInfo): GestureJudgeResult => {
        if (info.type === GestureControl.GestureType.PAN_GESTURE && (!fullHeight || this.zoomScale <= 1.05)) {
          return GestureJudgeResult.REJECT;
        }
        return GestureJudgeResult.CONTINUE;
      })
    } else {
      Scroll() {
        Column({ space: 14 }) {
          Text(chapter.title)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.textColorValue)
            .width('100%')
            .textAlign(TextAlign.Center)
          Text(this.textBodyOf(chapter))
            .fontSize(17)
            .lineHeight(28)
            .fontColor(this.textColorValue)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: this.safeTop + 20, bottom: 80 })
      }
      .width('100%')
      .height(fullHeight ? '100%' : undefined)
      .onClick((): void => this.onToggleControls())
    }
  }

  @Builder
  private pair(first: number) {
    Row({space: this.gap}) {
      if (this.rtl && first+1 < this.chapters.length) {
        Stack() { this.ComicPageItem(this.chapters[first+1],true) }.layoutWeight(1).height('100%')
      }
      Stack() { this.ComicPageItem(this.chapters[first],true) }.layoutWeight(1).height('100%')
      if (!this.rtl && first+1 < this.chapters.length) {
        Stack() { this.ComicPageItem(this.chapters[first+1],true) }.layoutWeight(1).height('100%')
      }
    }.width('100%').height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.readMode === 1) {
        List({ scroller: this.listScroller, initialIndex: this.chapterIndex, space: this.gap }) {
          LazyForEach(this.rows, (chapter: ChapterRecord, index: number) => {
            ListItem() {
              this.ComicPageItem(chapter, false)
            }
            .width('100%')
          }, (chapter: ChapterRecord, index: number): string => `comic_v_${index}_${chapter.remoteKey || chapter.title}`)
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop, bottom: 48 })
        .backgroundColor(this.backgroundColorValue)
        .scrollBar(BarState.Off)
        .cachedCount(2)
        .onAppear((): void => this.alignList())
        .onReachEnd((): void => { if (!this.anchored) this.onReachEnd(); })
        .onScrollIndex((firstIndex: number): void => {
          if (!this.anchored) this.commitPage(firstIndex);
        })
      } else {
        Swiper(this.swiperController) {
          LazyForEach(this.rows,
            (chapter: ChapterRecord, index: number) => {
              Stack() {
                if (this.readMode === 2) { this.pair(this.firstPage(index)) }
                else { this.ComicPageItem(this.chapters[this.firstPage(index)], true) }
              }.width('100%').height('100%')
            }, (c: ChapterRecord, index: number): string => this.readMode + '_' + this.rtl + '_' + index + '_' + (c.remoteKey || c.title))
        }
        .index(this.currentSpread())
        .cachedCount(1)
        .loop(false)
        .indicator(false)
        .disableSwipe(this.zoomScale > 1.05)
        .width('100%')
        .height('100%')
        .backgroundColor(this.backgroundColorValue)
        .onChange((index: number): void => {
          const next = this.firstPage(index);
          if (this.readMode !== 2 || Math.floor(this.chapterIndex/2) !== Math.floor(next/2)) this.commitPage(next);
          if (next+(this.readMode === 2 ? 2 : 1) >= this.chapters.length) this.onReachEnd();
        })
      }

      if (this.showPage) {
        Text(`${this.chapterIndex + 1} / ${Math.max(1, this.chapters.length)}`)
          .fontSize(12)
          .fontColor('#FFFFFF')
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor('#88000000')
          .borderRadius(12)
          .margin({ right: 16, bottom: 20 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.backgroundColorValue)
    .focusable(true).defaultFocus(true)
    .onKeyEvent((event: KeyEvent): boolean => this.onKey(event))
    .onTouch((event: TouchEvent): void => {
      if (event.type === TouchType.Down) this.touching = true;
      if (event.type === TouchType.Move) this.anchored = false;
      if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.touching = false;
    })
  }
}
