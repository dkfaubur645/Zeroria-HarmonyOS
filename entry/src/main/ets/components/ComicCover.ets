import { ComicWork, comicKey } from '../comic/Comics';
import { ComicService } from '../comic/ComicService';
import { InkTheme } from '../data/InkTheme';

@Component
export struct ComicCover {
  @Prop @Watch('reload') work: ComicWork = new ComicWork();
  @Prop radius: number = 12;
  @Prop naturalWidth: number = 0;
  @State private ratio: number = 1;
  @Prop backdrop: boolean = false;
  @StorageLink('readerTint') private tint: number = 0;
  service?: ComicService;
  @State private file: string = '';
  @State private opacityValue: number = 0.15;
  private request: number = 0;
  private loaded: string = '';
  private visible: boolean = false;

  aboutToDisappear(): void {
    this.request++;
    this.loaded = '';
    this.visible = false;
  }

  private reload(): void {
    if (this.loaded && this.loaded === comicKey(this.work) + '|' + this.work.cover) return;
    this.request++;
    this.file = '';
    this.loaded = '';
    this.opacityValue = 0.15;
    this.ratio = 1;
    if (this.visible) this.fetch();
  }

  private async fetch(): Promise<void> {
    if (this.loaded || !this.service || !this.work.cover) return;
    this.loaded = comicKey(this.work) + '|' + this.work.cover;
    const id = ++this.request;
    try {
      const path = await this.service.cover(this.work);
      if (path && id === this.request) this.file = 'file://' + path;
    } catch (_) { /* Keep the title jacket available without a network connection. */ }
  }

  build() {
    Stack() {
      if (!this.backdrop && (!this.file || this.opacityValue < 1)) {
        Text(this.work.title || '漫画').width('100%').padding({left:6,right:6})
          .fontSize(19).fontWeight(FontWeight.Bold).fontColor(InkTheme.accent(this.tint)).maxLines(2)
          .textOverflow({overflow:TextOverflow.Ellipsis}).textAlign(TextAlign.Center)
      }
      if (this.file) {
        Image(this.file).width('100%').height('100%').objectFit(ImageFit.Cover).autoResize(true)
          .opacity(this.opacityValue).onComplete((event) => {
            if (event && this.naturalWidth && event.width > 0 && event.height > 0) {
              this.ratio = Math.max(0.78,Math.min(1.45,event.height / event.width));
            }
            if (this.file && this.opacityValue < 1) {
              this.getUIContext().animateTo({duration:170,curve:Curve.EaseOut},() => { this.opacityValue = 1; });
            }
          }).onError(() => { this.file = ''; })
      }
    }.width('100%').height(this.naturalWidth ? Math.round(this.naturalWidth * this.ratio) : '100%')
      .backgroundColor(this.backdrop ? Color.Transparent : InkTheme.soft(this.tint))
      .borderRadius(this.radius).clip(true).onVisibleAreaChange([0],(visible: boolean): void => {
        this.visible = visible;
        if (visible) this.fetch();
      })
  }
}
