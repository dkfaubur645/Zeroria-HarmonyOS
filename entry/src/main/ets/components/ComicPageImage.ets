import { fileIo as fs } from '@kit.CoreFileKit';
import { ChapterRecord } from '../model/Models';
import { ComicDisplay } from '../data/ComicDisplay';

export type ComicResolver = (chapter: ChapterRecord, retry: boolean) => Promise<string>;

@Component
export struct ComicPageImage {
  @Prop @Watch('reload') chapter: ChapterRecord = new ChapterRecord();
  @Prop fullHeight: boolean = true;
  @Prop fitMode: number = -1;
  @State private frameWidth: number = 0;
  @State private frameHeight: number = 0;
  @State private decodedWidth: number = 0;
  @State private decodedHeight: number = 0;
  @Prop @Watch('reload') trim: boolean = false;
  @Prop @Watch('reload') quality: number = 1;
  ready: () => void = () => {};
  @Prop backdrop: string = '#121212';
  @Prop foreground: string = '#EAEAEA';
  resolver?: ComicResolver;
  @State private uri: string = '';
  @State private reason: string = '';
  @State private scaleValue: number = 1;
  @State private attempt: number = 0;
  private ticket: number = 0;

  aboutToAppear(): void { this.load(false); }
  aboutToDisappear(): void { this.ticket++; }
  private reload(): void { this.load(false); }

  private async load(retry: boolean): Promise<void> {
    const id = ++this.ticket;
    this.uri = '';
    this.reason = '';
    this.scaleValue = 1;
    this.decodedWidth = 0;
    this.decodedHeight = 0;
    this.attempt++;
    try {
      const p = this.chapter;
      let file = p.content.startsWith('image:') ? p.content.substring(6) : '';
      if (p.remoteKey && this.resolver) file = await this.resolver(p,retry);
      if (this.ticket !== id) return;
      if (file.startsWith('file://')) file = file.substring(7);
      if (!file.startsWith('/') || file.includes('/../') || !fs.accessSync(file)) throw new Error('本页图片暂不可用');
      this.uri = 'file://' + file;
      if (this.trim) {
        try {
          const scale = await ComicDisplay.trimScale(file);
          if (id === this.ticket) this.scaleValue = scale;
        } catch (_) { /* Keep the untrimmed asset. */ }
      }
    } catch (e) {
      if (this.ticket === id) this.reason = String(e.message).slice(0,100) || '页面读取失败';
    }
  }

  private imageHeight(): number {
    const width = this.chapter.imageWidth ?? 0;
    const height = this.chapter.imageHeight ?? 0;
    return width > 0 && height > 0 ? Math.min(6000,Math.ceil(this.imageWidth() * height / width)) : 0;
  }
  private imageWidth(): number {
    const target = this.quality === 0 ? 800 : this.quality === 1 ? 1520 : 2880;
    return Math.min(target,this.chapter.imageWidth || target);
  }

  private scaleFactor(): number {
    if (!this.fullHeight || this.fitMode < 0) return 0;
    return ComicDisplay.fitScale(this.fitMode,this.decodedWidth,this.decodedHeight,this.frameWidth,this.frameHeight);
  }

  @Builder
  private imageBody() {
    Image(this.uri)
      .id('comic-page-' + this.attempt)
      .width(this.scaleFactor() ? this.decodedWidth * this.scaleFactor() : '100%')
      .height(this.scaleFactor() ? this.decodedHeight * this.scaleFactor() : this.fullHeight ? '100%' : undefined)
      .objectFit(ImageFit.Contain)
      .sourceSize(this.imageHeight() ? {width:this.imageWidth(),height:this.imageHeight()} : undefined)
      .interpolation(this.quality === 2 ? ImageInterpolation.High : ImageInterpolation.Medium)
      .autoResize(true).scale({x:this.scaleValue,y:this.scaleValue})
      .onComplete((event) => {
        if (event && this.fitMode >= 0 && this.fullHeight && !this.decodedWidth && event.width > 0 && event.height > 0) {
          this.decodedWidth = this.getUIContext().px2vp(this.chapter.imageWidth || event.width);
          this.decodedHeight = this.getUIContext().px2vp(this.chapter.imageHeight || event.height);
        }
        this.ready();
      })
      .onError(() => { this.reason = '无法解码本页，请重试或检查原文件'; })
  }

  build() {
    Stack({alignContent:Alignment.Center}) {
      if (this.reason) {
        Column({ space: 12 }) {
          Text(this.reason).fontColor(this.foreground).fontSize(14).textAlign(TextAlign.Center)
          Button('重试此页').fontSize(14).height(36).onClick(() => this.load(true))
        }.padding(20).width('100%').constraintSize({minHeight:150}).justifyContent(FlexAlign.Center)
      } else if (!this.uri) {
        LoadingProgress().width(26).height(26).color(this.foreground).margin(60)
      } else if (this.fullHeight && this.fitMode >= 0) {
        Scroll() {
          this.imageBody()
        }.width('100%').height('100%').scrollBar(BarState.Off)
          .scrollable(this.decodedHeight * this.scaleFactor() > this.frameHeight + 1 ?
            (this.decodedWidth * this.scaleFactor() > this.frameWidth + 1 ? ScrollDirection.FREE : ScrollDirection.Vertical) :
            this.decodedWidth * this.scaleFactor() > this.frameWidth + 1 ? ScrollDirection.Horizontal : ScrollDirection.None)
          .edgeEffect(EdgeEffect.None)
          .onAreaChange((_,area):void => {
            this.frameWidth = Number(area.width);
            this.frameHeight = Number(area.height);
          })
      } else {
        this.imageBody()
      }
    }.width('100%').height(this.fullHeight ? '100%' : undefined)
      .aspectRatio(!this.fullHeight && this.chapter.imageWidth && this.chapter.imageHeight ?
        this.chapter.imageWidth / this.chapter.imageHeight : undefined)
      .backgroundColor(this.backdrop).clip(true)
  }
}
