import { ComicRows } from './ComicRows';
import { ComicReader } from './ComicReader';
import { ComicPageImage, ComicResolver } from './ComicPageImage';
import { ComicPreferences } from './ComicPreferences';
import { ComicOptions, ChapterRecord } from '../model/Models';

@Component
export struct OnlineComicReader {
  @Prop @Watch('refreshRows') chapters: ChapterRecord[] = [];
  @Prop title: string = '';
  @Prop source: string = '';
  @Prop guiding: boolean = false;
  @Prop canNext: boolean = false;
  @Prop canPrev: boolean = false;
  @Link page: number;
  @Link options: ComicOptions;
  @Link readerLayer: string;
  resolver?: ComicResolver;
  ready: (row: ChapterRecord) => void = () => {};
  move: (step: number) => void = () => {};
  change: (index: number) => void = () => {};
  action: (kind: string) => void = () => {};
  @State private hint: boolean = false;

  private rows: ComicRows = new ComicRows();
  aboutToAppear(): void { this.refreshRows(); }
  private refreshRows(): void { this.rows.reset(this.chapters); }

  private go(index: number): void {
    if (index >= 0 && index < this.chapters.length) {
      this.page = index;
      this.change(index);
    }
  }
  private step(value: number): void {
    const next = this.page + value * (this.options.mode === 2 ? 2 : 1);
    if (next < 0 && this.canPrev) this.move(-1);
    else if (next >= this.chapters.length && this.canNext) this.move(1);
    else this.go(next);
  }

  @Builder
  private tool(label: string, kind: string) {
    Button(label).fontSize(14).height(38).fontColor(Color.White).backgroundColor('#393D49')
      .onClick(() => {
        if (kind === 'prev' || kind === 'next') this.move(kind === 'next' ? 1 : -1);
        else if (kind === 'contents' || kind === 'settings') this.readerLayer = kind;
        else this.action(kind);
      })
  }

  @Builder
  private bars() {
    Column() {
      Row({space:12}) {
        Text('‹ 返回').fontSize(16).height(44).fontColor(Color.White).onClick(() => this.action('back'))
        Text(this.title).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
          .fontColor(Color.White).fontSize(15).fontWeight(FontWeight.Medium)
        Text((this.page+1) + ' / ' + this.chapters.length).fontSize(12).fontColor('#CAD1DF')
      }.width('100%').padding({top:48,bottom:10,left:18,right:18}).backgroundColor('#EA10121B')
      Blank()
      Column({space:12}) {
        Row({space:12}) {
          Text('‹').fontSize(26).fontColor(Color.White).width(36).textAlign(TextAlign.Center).onClick(() => this.step(-1))
          Slider({value:this.page,min:0,max:Math.max(1,this.chapters.length-1),step:1}).layoutWeight(1)
            .enabled(this.chapters.length > 1)
            .onChange((v: number,m: SliderChangeMode): void => {
              if (m === SliderChangeMode.End || m === SliderChangeMode.Click) this.go(Math.round(v));
            })
          Text('›').fontSize(26).fontColor(Color.White).width(36).textAlign(TextAlign.Center).onClick(() => this.step(1))
        }.width('100%')
        Scroll() {
          Row({space:8}) {
            this.tool('目录','contents')
            this.tool('设置','settings')
            if (this.canPrev) { this.tool('上一话','prev') }
            if (this.canNext) { this.tool('下一话','next') }
            if (this.source === 'pixiv') { this.tool('保存当前页','export') }
            if (this.source === 'komga') { this.tool('读取进度','pull'); this.tool('发送页码','send') }
          }
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      }.width('100%').padding({left:16,right:16,bottom:34,top:12}).backgroundColor('#EA10121B')
    }.width('100%').height('100%').transition(TransitionEffect.OPACITY)
  }

  @Builder
  private indexPanel() {
    Column({space:14}) {
      Row() {
        Text('选择页面').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Blank()
        Text('收起').height(42).fontSize(16).fontColor($r('sys.color.brand')).onClick(() => { this.readerLayer = 'bar'; })
      }.width('100%')
      Grid() {
        LazyForEach(this.rows,(c: ChapterRecord,i: number) => {
          GridItem() {
            Column({space:6}) {
              ComicPageImage({chapter:c,resolver:this.resolver,quality:0,fullHeight:true})
                .layoutWeight(1).width('100%').borderRadius(10).clip(true)
              Text(String(i+1)).fontSize(13).fontWeight(i === this.page ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(i === this.page ? $r('sys.color.brand') : $r('app.color.ui_text_secondary'))
            }.padding(4).height(156).width('100%').borderRadius(12)
              .backgroundColor(i === this.page ? $r('app.color.ui_surface_button') : Color.Transparent)
          }.height(156).onClick(() => { this.go(i); this.readerLayer = ''; })
        },(c: ChapterRecord): string => c.remoteKey || c.title)
      }.columnsTemplate('1fr 1fr 1fr').columnsGap(10).rowsGap(10).cachedCount(1).layoutWeight(1)
    }.height('75%').width('100%').padding({left:18,right:18,top:12,bottom:32})
      .backgroundColor($r('app.color.ui_surface')).borderRadius({topLeft:22,topRight:22})
  }

  build() {
    Stack({alignContent:Alignment.Bottom}) {
      ComicReader({
        chapters:this.chapters,chapterIndex:$page,rtl:this.options.rtl,readMode:this.options.mode,
        rotation:this.options.rotation,keepAwake:this.options.keepAwake,
        gap:this.options.gap,lightLevel:this.options.brightness,quality:this.options.quality,trim:this.options.trim,
        speed:this.options.speed,volume:this.options.volume,paused:this.readerLayer !== '' || this.guiding,resolver:this.resolver,
        onPageChanged:(index: number): void => { this.change(index); this.hint = false; },
        onPageReady:(item: ChapterRecord): void => this.ready(item),
        onToggleControls:(): void => { this.readerLayer = this.readerLayer ? '' : 'bar'; },
        onReachEnd:(): void => { this.hint = this.canNext; }
      })
      if (this.readerLayer === 'bar') { this.bars() }
      else if (this.readerLayer === 'contents' || this.readerLayer === 'settings') {
        Column().width('100%').height('100%').backgroundColor('#66000000').onClick(() => { this.readerLayer = 'bar'; })
        if (this.readerLayer === 'contents') { this.indexPanel() }
        else {
          ComicPreferences({options:$options,done:(): void => {
            this.change(this.page);
            this.readerLayer = 'bar';
          }}).width('100%').height('70%')
        }
      } else if (this.hint && this.canNext && this.page >= this.chapters.length - (this.options.mode === 2 ? 2 : 1)) {
        Button('下一话  ›').fontSize(14).margin({bottom:26}).backgroundColor('#CF272A32').onClick(() => this.move(1))
      }
    }.height('100%').width('100%').backgroundColor('#10121B')
      .animation({duration:190,curve:Curve.EaseOut})
  }
}
