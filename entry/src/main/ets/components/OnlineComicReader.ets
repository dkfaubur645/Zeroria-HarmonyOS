import { batteryInfo } from '@kit.BasicServicesKit';
import { ComicRows } from './ComicRows';
import { ComicReader } from './ComicReader';
import { ComicPageImage, ComicResolver } from './ComicPageImage';
import { ComicPreferences, comicChoice, COMIC_MODES } from './ComicPreferences';
import { ComicOptions, ChapterRecord } from '../model/Models';
import { ComicDisplay } from '../data/ComicDisplay';
import { ReaderFullscreen, READER_HIGHLIGHT, READER_TRACK } from './ReaderChrome';
import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';

@Component
export struct OnlineComicReader {
  @StorageProp('readerTint') private tint: number = 0;
  @StorageProp('systemDarkMode') private dark: boolean = false;
  @Prop @Watch('refreshRows') chapters: ChapterRecord[] = [];
  @Prop title: string = '';
  @Prop issueTitle: string = '';
  @Prop issueGroup: string = '';
  @Prop issueNumber: number = 0;
  @Prop issueCount: number = 0;
  @Prop source: string = '';
  @Prop guiding: boolean = false;
  @Prop canNext: boolean = false;
  @Prop canPrev: boolean = false;
  @Link page: number;
  @Link options: ComicOptions;
  @Link @Watch('layerChanged') readerLayer: string;
  resolver?: ComicResolver;
  ready: (row: ChapterRecord) => void = () => {};
  move: (step: number) => void = () => {};
  change: (index: number) => void = () => {};
  action: (kind: string) => void = () => {};
  @State private hint: boolean = false;
  private settingsOpen: boolean = false;
  private endReady: boolean = false;
  private advanced: boolean = false;
  private rows: ComicRows = new ComicRows();
  @State private pageList: boolean = false;
  private directory: Scroller = new Scroller();

  aboutToAppear(): void {
    this.refreshRows();
    this.readerLayer = 'bar';
  }

  private layerChanged(): void {
    if (this.settingsOpen && this.readerLayer !== 'settings') this.change(this.page);
    this.settingsOpen = this.readerLayer === 'settings';
  }

  private refreshRows(): void {
    this.rows.reset(this.chapters);
    this.advanced = false;
    this.endReady = false;
    this.hint = false;
  }

  private caption(): string {
    const source = this.source === 'mangadex' ? '未知汉化组' : this.source === 'pixiv' ? 'Pixiv' :
      this.source === 'komga' ? 'Komga' : this.source === 'kavita' ? 'Kavita' : this.source;
    const numbered = !this.options.hidePage && this.source !== 'pixiv' && this.issueCount > 1 && this.issueNumber > 0;
    return (numbered ? this.issueNumber + '/' + this.issueCount + '  ·  ' : '') +
      this.issueTitle + '  ·  ' + (this.issueGroup || source);
  }

  private backgroundInk(): string {
    if (this.options.paper === 1) return '#F7F6F2';
    return this.options.paper === 2 && !this.dark ? '#F5F5F7' : '#101014';
  }

  private go(index: number): void {
    if (index >= 0 && index < this.chapters.length) {
      this.page = index;
      this.change(index);
      this.hint = false;
    }
  }

  private step(value: number): void {
    const size = this.options.mode === 2 ? 2 : 1;
    const next = (Math.floor(this.page / size) + value) * size;
    if (next < 0 && this.canPrev) this.move(-1);
    else if (next >= this.chapters.length && this.canNext) this.move(1);
    else this.go(next);
  }

  private reachedEnd(): void {
    this.hint = this.canNext;
    if (!this.endReady || this.advanced || !this.options.cross || !this.canNext || this.options.mode !== 1 ||
      this.guiding || this.readerLayer !== '') return;
    this.advanced = true;
    this.move(1);
  }

  private async activate(kind: string): Promise<void> {
    if (kind === 'contents') {
      this.readerLayer = 'contents';
      return;
    }
    if (kind === 'mode') {
      const selected = await comicChoice(this.getUIContext(),'阅读模式',COMIC_MODES,ComicDisplay.modeIndex(this.options));
      if (selected < 0) return;
      ComicDisplay.setMode(this.options,selected);
      this.change(this.page);
      return;
    }
    if (this.source === 'pixiv' || this.source === 'komga') {
      const labels = this.source === 'pixiv' ? ['阅读设置与画质','保存当前页'] : ['阅读设置','读取进度','发送页码'];
      const selected = await comicChoice(this.getUIContext(),'设置',labels,-1);
      if (selected < 0) return;
      if (selected > 0) {
        this.action(this.source === 'pixiv' ? 'export' : selected === 1 ? 'pull' : 'send');
        return;
      }
    }
    this.readerLayer = 'settings';
  }

  @Builder
  private indexPanel() {
    Column({space:12}) {
      Row() {
        Text('目录').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Button({type:ButtonType.Normal}) {
          InkIcon({symbol:this.pageList ? 2 : 22,side:20,tint:$r('app.color.ui_text_primary')})
        }.width(44).height(48).backgroundColor(Color.Transparent).accessibilityText(this.pageList ? '缩略图' : '列表')
          .onClick(() => { this.pageList = !this.pageList; })
        if (this.canPrev) {
          Button('上一话',{type:ButtonType.Normal}).height(46).fontSize(14).borderRadius(14)
            .backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint)).onClick(() => this.move(-1))
        }
        if (this.canNext) {
          Button('下一话',{type:ButtonType.Normal}).height(46).fontSize(14).borderRadius(14).margin({left:6})
            .backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint)).onClick(() => this.move(1))
        }
        Button({type:ButtonType.Normal}) {
          InkIcon({symbol:8,side:20,tint:$r('app.color.ui_text_primary')})
        }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('收起目录')
          .onClick(() => { this.readerLayer = 'bar'; })
      }.width('100%')
      if (this.pageList) {
        List({scroller:this.directory,space:4}) {
          LazyForEach(this.rows,(c:ChapterRecord,i:number) => {
            ListItem() {
              Text('第 ' + (i+1) + ' 页').minFontSize(14).maxFontSize(16).maxLines(1)
                .fontWeight(i === this.page ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(i === this.page ? InkTheme.accent(this.tint) : $r('app.color.ui_text_primary'))
                .height(48).padding({left:12,right:12}).width('100%')
                .backgroundColor(i === this.page ? InkTheme.soft(this.tint) : Color.Transparent).borderRadius(14)
            }.accessibilitySelected(i === this.page).onClick(() => { this.go(i); this.readerLayer = ''; })
          },(c:ChapterRecord):string => c.remoteKey || c.title)
        }.layoutWeight(1).width('100%')
          .onAppear(() => this.directory.scrollToIndex(this.page,false,ScrollAlign.CENTER))
      } else {
      Grid(this.directory) {
        LazyForEach(this.rows,(c: ChapterRecord,i: number) => {
          GridItem() {
            Column({space:6}) {
              ComicPageImage({chapter:c,resolver:this.resolver,quality:0,fullHeight:true})
                .layoutWeight(1).width('100%').borderRadius(10).clip(true)
              Text(String(i+1)).fontSize(13).fontWeight(i === this.page ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(i === this.page ? InkTheme.accent(this.tint) : $r('app.color.ui_text_secondary'))
            }.padding(4).height(156).width('100%').borderRadius(12)
              .backgroundColor(i === this.page ? InkTheme.soft(this.tint) : Color.Transparent)
          }.height(156).accessibilitySelected(i === this.page).onClick(() => { this.go(i); this.readerLayer = ''; })
        },(c: ChapterRecord): string => c.remoteKey || c.title)
      }.columnsTemplate('1fr 1fr 1fr').columnsGap(10).rowsGap(10).cachedCount(1).layoutWeight(1)
        .onAppear(() => this.directory.scrollToIndex(this.page,false,ScrollAlign.CENTER))
      }
    }.height('75%').width('100%').padding({left:18,right:18,top:8,bottom:24})
      .backgroundColor($r('app.color.ui_page_background')).borderRadius({topLeft:26,topRight:26})
      .transition(TransitionEffect.translate({y:32}).combine(TransitionEffect.OPACITY)
        .animation({duration:190,curve:Curve.EaseOut}))
  }

  build() {
    Stack({alignContent:Alignment.Bottom}) {
      ComicReader({
        chapters:this.chapters,chapterIndex:$page,rtl:this.options.rtl,readMode:this.options.mode,
        rotation:this.options.rotation,keepAwake:this.options.keepAwake,showPage:false,
        backgroundColorValue:this.backgroundInk(),textColorValue:this.backgroundInk() === '#101014' ? '#F4F4F5' : '#24211D',
        gap:this.options.gap,lightLevel:this.options.brightness,quality:ComicDisplay.quality(this.options,this.source),trim:this.options.trim,
        fitMode:this.options.fitMode,safeTop:0,
        speed:this.options.speed,volume:this.options.volume,paused:this.readerLayer !== '' || this.guiding,resolver:this.resolver,
        onPageChanged:(index: number): void => { this.change(index); this.hint = false; },
        onPageReady:(item: ChapterRecord): void => {
          if (item.remoteKey === this.chapters[this.chapters.length-1]?.remoteKey) this.endReady = true;
          this.ready(item);
        },
        onToggleControls:(): void => { this.readerLayer = this.readerLayer ? '' : 'bar'; },
        onReachEnd:(): void => this.reachedEnd()
      })
      ComicBars({title:this.title,subtitle:this.issueTitle ? this.caption() : '',readerLayer:this.readerLayer,
        canPrev:this.canPrev,canNext:this.canNext,count:this.chapters.length,page:this.page,options:$options,
        go:(index:number):void => this.go(index),step:(delta:number):void => this.step(delta),
        activate:(key:string):void => { this.activate(key); },action:(key:string):void => this.action(key)})
      if (this.readerLayer === 'contents' || this.readerLayer === 'settings') {
        Column().width('100%').height('100%').backgroundColor('#66000000').onClick(() => { this.readerLayer = 'bar'; })
          .transition(TransitionEffect.OPACITY.animation({duration:160}))
        if (this.readerLayer === 'contents') { this.indexPanel() }
        else {
          Column() {
            ComicPreferences({options:$options,online:true,source:this.source,done:(): void => { this.readerLayer = 'bar'; }})
              .width('100%').height('100%').constraintSize({maxWidth:560})
          }.width('100%').height('90%').padding({left:10,right:10}).margin({bottom:32})
            .transition(TransitionEffect.translate({y:32}).combine(TransitionEffect.OPACITY)
              .animation({duration:190,curve:Curve.EaseOut}))
        }
      } else if (!this.readerLayer && this.hint && this.canNext) {
        Button('下一话  ›').fontSize(14).height(44).margin({bottom:26}).backgroundColor(InkTheme.panel(this.tint))
          .onClick(() => this.move(1))
      }
    }.height('100%').width('100%').backgroundColor(this.backgroundInk())
  }
}

@Component
export struct ComicBars {
  @StorageProp('readerTint') private tint:number = 0;
  @StorageProp('readerTopInsetPx') private topInset:number = 0;
  @Prop title:string = '';
  @Prop subtitle:string = '';
  @Prop @Watch('layerChanged') readerLayer:string = '';
  @Prop canPrev:boolean = false;
  @Prop canNext:boolean = false;
  @Prop count:number = 0;
  @Prop page:number = 0;
  @Link options:ComicOptions;
  @State private preview:number = -1;
  @State private battery:string = '';
  private fullscreen:ReaderFullscreen = new ReaderFullscreen();
  go:(index:number)=>void = () => {};
  step:(delta:number)=>void = () => {};
  activate:(key:string)=>void = () => {};
  action:(key:string)=>void = () => {};

  aboutToAppear():void {
    this.layerChanged();
    this.fullscreen.enter(this.getUIContext());
    this.updateBattery();
  }

  aboutToDisappear():void { this.fullscreen.leave(); }

  private layerChanged():void {
    this.fullscreen.controls(!!this.readerLayer);
    this.preview = -1;
  }

  private updateBattery(): void {
    try {
      const charge = batteryInfo.batterySOC;
      this.battery = charge >= 0 && charge <= 100 ? charge + '%' : '--%';
    } catch (_) { this.battery = '--%'; }
  }

  @Builder
  private tool(label: string, icon: number, kind: string) {
    Button({type:ButtonType.Normal}) {
      Column({space:3}) {
        InkIcon({symbol:icon,side:20,tint:READER_HIGHLIGHT})
        Text(label).fontSize(12).fontColor(Color.White)
      }.justifyContent(FlexAlign.Center)
    }.width(48).height(58).padding(0).backgroundColor(Color.Transparent).borderRadius(12)
      .id('guide_comic_' + kind).accessibilityText(label).onClick(() => this.activate(kind))
  }

  @Builder
  private arrow(icon: number, label: string, step: number) {
    Button({type:ButtonType.Normal}) {
      InkIcon({symbol:icon,side:22,tint:Color.White})
    }.width(48).height(step === 0 ? 58 : 48).padding(0).backgroundColor(Color.Transparent).borderRadius(12)
      .enabled(step === 0 || (step < 0 ? this.page > 0 || this.canPrev : this.page+1 < this.count || this.canNext))
      .accessibilityText(label).onClick(() => {
        if (step === 0) this.action('back');
        else this.step(step);
      })
  }

  @Builder
  private bars() {
    Stack().width(78).height(52).align(Alignment.Center)
      .position({x:'50%',y:'50%'}).translate({x:-39,y:-26}).id('guide_comic_center')
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
    Row() {
      this.arrow(10,'返回',0)
      Column({space:2}) {
        Text(this.title)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
          .fontColor(Color.White).fontSize(16).fontWeight(FontWeight.Bold)
        if (this.subtitle) {
          Text(this.subtitle).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
            .fontColor('#C8C6C8').fontSize(12)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({right:8})
      this.tool('设置',13,'settings')
      this.tool('模式',19,'mode')
      this.tool('目录',22,'contents')
    }.width('100%').padding({top:Math.max(28,this.getUIContext().px2vp(this.topInset)),left:8,right:8})
      .backgroundColor(InkTheme.panel(this.tint)).position({left:0,top:0})
      .opacity(this.readerLayer ? 1 : 0).translate({y:this.readerLayer ? 0 : -16})
      .animation({duration:this.readerLayer ? 190 : 140,curve:Curve.EaseOut})
      .accessibilityLevel(this.readerLayer === 'bar' ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.readerLayer === 'bar' ? HitTestMode.Default : HitTestMode.None)
    Row() {
      Row() {
        if (this.options.clock) {
          Column() {
            TextClock().format('HH:mm').fontSize(10).fontColor(Color.White).onDateChange(() => this.updateBattery())
            Text(this.battery).fontSize(10).fontColor(Color.White)
          }.width(44).accessibilityGroup(true)
        }
        this.arrow(10,'上一页',-1)
        Slider({value:this.page,min:0,max:Math.max(1,this.count-1),step:1}).layoutWeight(1)
          .selectedColor(READER_HIGHLIGHT).trackColor(READER_TRACK).blockColor(READER_HIGHLIGHT)
          .blockSize({width:12,height:12}).trackThickness(2).id('guide_comic_slider').accessibilityText('阅读进度')
          .enabled(this.count > 1)
          .onChange((v: number,m: SliderChangeMode): void => {
            if (m === SliderChangeMode.End || m === SliderChangeMode.Click) {
              this.preview = -1;
              this.go(Math.round(v));
            } else this.preview = Math.round(v);
          })
        if (!this.options.hidePage) {
          Text(((this.preview >= 0 ? this.preview : this.page)+1) + ' / ' + this.count)
            .fontSize(13).fontColor(READER_HIGHLIGHT).height(48).textAlign(TextAlign.Center)
            .constraintSize({minWidth:48,maxWidth:84}).onClick(() => { this.activate('contents'); })
        }
        this.arrow(20,'下一页',1)
      }.width('100%').padding(4).backgroundColor(InkTheme.panel(this.tint))
        .border({radius:22,width:0.6,color:'#35FFFFFF'})
    }.width('100%').padding({left:14,right:14,bottom:36})
      .opacity(this.readerLayer === 'bar' ? 1 : 0).translate({y:this.readerLayer === 'bar' ? 0 : 18})
      .animation({duration:this.readerLayer === 'bar' ? 190 : 140,curve:Curve.EaseOut})
      .accessibilityLevel(this.readerLayer === 'bar' ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.readerLayer === 'bar' ? HitTestMode.Default : HitTestMode.None)
  }

  build() {
    Stack({alignContent:Alignment.Bottom}) {
      this.bars()
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
  }
}
