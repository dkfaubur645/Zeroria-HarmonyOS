import { ComicWork } from '../comic/Comics';
import { ComicService } from '../comic/ComicService';

@Component
export struct ComicCover {
  @Prop @Watch('reload') work: ComicWork = new ComicWork();
  service?: ComicService;
  @State private file: string = '';
  @State private failed: boolean = false;
  private request: number = 0;
  private loaded: boolean = false;

  aboutToDisappear(): void { this.request++; this.loaded = false; }
  private reload(): void {
    this.file = '';
    this.loaded = false;
    this.fetch();
  }

  private async fetch(): Promise<void> {
    if (this.loaded || !this.service || !this.work.cover) return;
    this.loaded = true;
    this.failed = false;
    const id = ++this.request;
    try {
      const path = await this.service.cover(this.work);
      if (path && id === this.request) this.file = 'file://' + path;
    } catch (_) { if (id === this.request) this.failed = true; }
  }

  build() {
    Stack() {
      if (this.file && !this.failed) {
        Image(this.file).width('100%').height('100%').objectFit(ImageFit.Cover).autoResize(true)
          .onError(() => { this.failed = true; })
      } else {
        Column({space:6}) {
          Text(this.work.directory ? '▤' : this.work.title.substring(0,1) || '漫')
            .fontSize(30).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_body')).maxLines(1)
          if (this.failed) {
            Text('暂无封面').fontSize(11).fontColor($r('app.color.ui_text_muted'))
          }
        }
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_surface_button'))
      .borderRadius(14).clip(true).onVisibleAreaChange([0],(visible: boolean): void => { if (visible) this.fetch(); })
  }
}
