import { UiFeedback } from '../data/UiFeedback';
import { preferences } from '@kit.ArkData';
import { batteryInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { window, UIContext } from '@kit.ArkUI';
import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';
import { ReaderTypography } from '../data/ReaderTypography';
import { AppTheme } from '../data/AppTheme';

// Reader chrome must stay legible over every paper and full-bleed image.
export const READER_CONTROL: string = '#26FFFFFF';
export const READER_TRACK: string = '#42FFFFFF';
export const READER_HIGHLIGHT: string = '#CDD3E1';

// Keep the status bar available on all non-reader routes. An asynchronous
// window lookup must not hide it after the reader has already been closed.
export class ReaderFullscreen {
  private host?: window.Window;
  private visible: boolean = false;
  private showStatus: boolean = false;
  private styled: boolean = false;

  controls(visible: boolean): void {
    this.showStatus = visible;
    if (this.visible && this.host) {
      if (visible) {
        this.host.setWindowSystemBarProperties({statusBarContentColor:'#FFFFFF',statusBarColor:'#FF262B3A'}).catch(() => {});
        this.styled = true;
      }
      this.host.setWindowSystemBarEnable(visible ? ['status','navigation'] : ['navigation']).catch(() => {});
    }
  }

  private priorFullLayout: boolean = false;

  async enter(context: UIContext): Promise<void> {
    this.visible = true;
    try {
      const host = await window.getLastWindow(context.getHostContext() as common.UIAbilityContext);
      if (!this.visible) return;
      this.priorFullLayout = host.getWindowProperties().isLayoutFullScreen;
      this.host = host;
      if (!this.priorFullLayout) await host.setWindowLayoutFullScreen(true);
      if (this.visible) this.controls(this.showStatus);
    } catch (_) { /* Multi-window mode can keep the system controls visible. */ }
  }

  leave(): void {
    this.visible = false;
    if (this.styled) {
      const dark = AppStorage.get<boolean>('systemDarkMode') ?? false;
      this.host?.setWindowSystemBarProperties({ statusBarContentColor:dark ? '#FFFFFF' : '#202027',
        statusBarColor:dark ? '#121317' : '#F5F5F7' }).catch(() => {});
      this.styled = false;
    }
    this.host?.setWindowSystemBarEnable(['status','navigation']).catch(() => {});
    if (!this.priorFullLayout) this.host?.setWindowLayoutFullScreen(false).catch(() => {});
    this.host = undefined;
  }
}

@Component
export struct ReaderStatus {
  @Prop positionText: string = '';
  @Prop ink: ResourceColor = Color.White;
  @State private level: string = '';

  private refreshBattery(): void {
    try {
      const charge = batteryInfo.batterySOC;
      this.level = charge >= 0 && charge <= 100 ? String(charge) + '%' : '--%';
    } catch (_) { this.level = '--%'; }
  }

  aboutToAppear(): void { this.refreshBattery(); }

  build() {
    Row() {
      TextClock().format('HH:mm').fontSize(12).fontColor(this.ink).width(46)
        .onDateChange(() => this.refreshBattery())
      Text(this.positionText).fontSize(12).fontColor(this.ink).textAlign(TextAlign.Center)
        .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis}).layoutWeight(1).opacity(0.68)
      Text(this.level).fontSize(12).fontColor(this.ink).textAlign(TextAlign.End).width(46)
    }.width('100%').padding({left:22,right:22}).height(24)
      .position({left:0,bottom:8}).hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct ReaderTopBar {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop title: string = '';
  @Prop top: number = 32;
  @Prop backLabel: string = '返回书架';
  back: () => void = () => {};
  private fullscreen: ReaderFullscreen = new ReaderFullscreen();

  @Prop @Watch('applyStatus') systemStatus: boolean = false;
  private applyStatus(): void { this.fullscreen.controls(this.systemStatus); }
  aboutToAppear(): void { this.applyStatus(); this.fullscreen.enter(this.getUIContext()); }
  aboutToDisappear(): void { this.fullscreen.leave(); }

  build() {
    Row() {
      Button({type: ButtonType.Normal}) {
        InkIcon({symbol:10, side:24, tint:Color.White})
      }.width(48).height(48).backgroundColor(Color.Transparent).borderRadius(14)
        .accessibilityText(this.backLabel).onClick(() => this.back())
      Text(this.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(Color.White)
        .layoutWeight(1).textAlign(TextAlign.Center).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
      Blank().width(48)
    }.width('100%').padding({top:Math.max(this.top,58),bottom:6,left:10,right:10})
      .backgroundColor(InkTheme.panel(this.tint)).hitTestBehavior(HitTestMode.Default)
  }
}

@Component
export struct ReaderTray {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop progress: number = 0;
  @Prop pageLabel: string = '';
  @Prop previous: string = '上一章';
  @Prop next: string = '下一章';
  @Prop canPrevious: boolean = false;
  @Prop canNext: boolean = false;
  @Prop bookmarked: boolean = false;
  @Prop online: boolean = false;
  @Prop trial: boolean = false;
  @Prop comic: boolean = false;
  @Prop favorite: boolean = false;
  @Prop compact: boolean = false;
  @State private light: number = 0;
  private pref?: preferences.Preferences;
  private hostWindow?: window.Window;
  private priorLight: number = -1;
  private adjusted: boolean = false;
  private mounted: boolean = false;
  turn: (direction: number) => void = () => {};
  action: (index: number) => void = () => {};

  aboutToAppear(): void {
    if (this.comic) return;
    this.mounted = true;
    this.attachWindow();
  }

  private async attachWindow(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const host = await window.getLastWindow(ctx);
      if (!this.mounted) return;
      this.priorLight = host.getWindowProperties().brightness;
      this.hostWindow = host;
      this.pref = preferences.getPreferencesSync(ctx,{name:'plaza'});
      const saved = this.pref.getSync('novelLight',0) as number;
      if (saved >= 2 && saved <= 100) this.changeLight(saved);
    } catch (_) { /* An embedded window may not expose brightness. */ }
  }

  private changeLight(value: number): void {
    const host = this.hostWindow;
    if (!host || !this.mounted) return;
    this.adjusted = true;
    this.light = value;
    host.setWindowBrightness(value === 0 ? -1 : Math.max(0.02,value / 100)).catch(() => {
      if (this.mounted) this.light = this.priorLight < 0 ? 0 : Math.round(this.priorLight * 100);
    });
  }

  aboutToDisappear(): void {
    this.mounted = false;
    if (this.adjusted) {
      const ui = this.getUIContext();
      try {
        if (!this.pref) throw new Error('Preferences unavailable');
        this.pref.putSync('novelLight',this.light);
        this.pref.flush().catch(() => UiFeedback.toast(ui, '本次阅读亮度未能保存'));
      } catch (_) {
        UiFeedback.toast(ui, '本次阅读亮度未能保存');
      }
    }
    try {
      if (this.adjusted) this.hostWindow?.setWindowBrightness(this.priorLight)
        .catch(() => console.warn('Cannot restore window brightness'));
    } catch (_) {
      console.warn('Window unavailable for brightness restoration');
    }
    this.hostWindow = undefined;
  }

  private active(index: number): boolean {
    return (index === 1 && this.bookmarked) || (index === 4 && this.favorite);
  }

  private label(index: number): string {
    if (index === 0) return '目录';
    if (index === 1) {
      if (this.online) return this.trial ? '返回搜索' : '网页模式';
      if (this.comic) return this.bookmarked ? '已书签' : '书签';
      return this.bookmarked ? '已收藏' : '收藏';
    }
    if (index === 4) return this.favorite ? '已收藏' : '收藏';
    return '设置';
  }

  @Builder
  private tool(index: number, icon: number) {
    Button({ type:ButtonType.Normal }) {
      Column({space:4}) {
        InkIcon({symbol:this.active(index) ? 23 : icon, side:21,
          tint:this.active(index) ? InkTheme.panel(this.tint) : Color.White})
        Text(this.label(index)).fontSize(14).fontWeight(FontWeight.Medium).maxLines(1)
          .fontColor(this.active(index) ? InkTheme.panel(this.tint) : Color.White)
          .textOverflow({overflow:TextOverflow.Ellipsis})
      }.justifyContent(FlexAlign.Center).width('100%')
    }.layoutWeight(1).height(this.compact ? 52 : 64).padding(0).borderRadius(14)
      .backgroundColor(this.active(index) ? READER_HIGHLIGHT : READER_CONTROL)
      .id('guide_reader_' + index)
      .accessibilityText(this.label(index)).accessibilitySelected(this.active(index))
      .onClick(() => this.action(index))
      .gesture(LongPressGesture().onAction(() => {
        if (index === 1 && !this.online && !this.comic) this.action(2);
      }))
  }

  @Builder
  private turnButton(direction: number) {
    Button(direction < 0 ? this.previous : this.next, {type: ButtonType.Normal})
      .fontSize(14).fontColor(Color.White).backgroundColor(Color.Transparent)
      .height(this.compact ? 40 : 48).width(68).padding(0).borderRadius(12)
      .enabled(direction < 0 ? this.canPrevious : this.canNext).onClick(() => this.turn(direction))
  }

  build() {
    Column() {
      Row() {
        this.turnButton(-1)
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear }).layoutWeight(1)
          .style({strokeWidth:4}).color(READER_HIGHLIGHT).backgroundColor(READER_TRACK)
        this.turnButton(1)
      }.width('100%')
      if (this.pageLabel.length > 0 && !this.compact) {
        Text(this.pageLabel).fontSize(12).fontColor('#EEEEF2').margin({top:-6})
      }
      if (!this.comic) {
      Row() {
        Text(this.light === 0 ? '跟随系统' : '亮度 ' + this.light + '%').fontSize(14).fontColor('#EEEEF2').margin({left:10,right:6})
        Slider({value:this.light,min:0,max:100,step:1}).layoutWeight(1).trackThickness(4)
          .selectedColor(READER_HIGHLIGHT).trackColor(READER_TRACK).blockColor(READER_HIGHLIGHT)
          .blockSize({width:12,height:12}).accessibilityText('阅读亮度')
          .onChange((value: number) => this.changeLight(value < 2 ? 0 : value))
      }.width('100%').height(this.compact ? 36 : 48)
      }
      Row({space:6}) {
        if (this.online) { this.tool(1,10) } else { this.tool(1,11) }
        this.tool(0,22)
        if (this.comic) { this.tool(4,11) }
        this.tool(3,13)
      }.width('100%').padding({left:3,right:3,top:7,bottom:3})
    }.width('100%').padding({left:12,right:12,top:6,bottom:10})
      .backgroundColor(InkTheme.panel(this.tint)).border({width:0.6,color:'#35FFFFFF'}).borderRadius(22)
  }
}

@Component
export struct ReaderSettingsSheet {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop mode: number = 0;
  @Prop fontPoints: number = 19;
  @Prop line: number = 1.55;
  @Prop font: number = 0;
  @Prop theme: number = 0;
  @Prop spacing: number = 0;
  @Prop indent: number = 2;
  @Prop marginValue: number = 22;
  @Prop curl: boolean = false;
  @Prop online: boolean = false;
  @Prop canSplit: boolean = false;
  @StorageLink('readerVolume') private volume: boolean = false;
  @StorageLink('readerFollowSystem') private follow: boolean = false;

  private toggleReader(key: string, enabled: boolean): void {
    if (key === 'readerVolume') this.volume = enabled;
    else this.follow = enabled;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      const db = preferences.getPreferencesSync(context, { name: 'plaza' });
      UiFeedback.save(this.getUIContext(), db, key, enabled);
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '本次阅读设置未能保存');
    }
  }

  @Builder
  private readerSwitch(label: string, key: string) {
    Row() {
      Text(label).layoutWeight(1).fontSize(15).fontColor(Color.White)
      Toggle({type:ToggleType.Switch,isOn:key === 'readerVolume' ? this.volume : this.follow}).selectedColor('#6079A9').accessibilityText(label)
        .onChange((on:boolean) => this.toggleReader(key,on))
    }.width('100%').height(46)
  }
  change: (key: string, value: number) => void = () => {};
  done: () => void = () => {};

  private choice(key: string): number {
    if (key === 'mode') return this.mode;
    if (key === 'curl') return this.curl ? 1 : 0;
    if (key === 'font') return this.font;
    return this.theme;
  }

  @Builder
  private option(key: string, value: number, label: string) {
    Button({type:ButtonType.Normal}) {
      Stack() {
        Text(label).fontSize(14).textAlign(TextAlign.Center)
          .fontFamily(key !== 'font' ? 'HarmonyOS Sans' : value === 1 ? 'serif' : value === 2 ? 'monospace' : 'HarmonyOS Sans')
          .fontColor(key === 'theme' ? AppTheme.readerTextColor(value,false) :
            this.choice(key) === value ? InkTheme.panel(this.tint) : Color.White)
        if (key === 'theme' && this.theme === value) {
          InkIcon({symbol:23,side:16,tint:AppTheme.readerTextColor(value,false)})
            .position({left:4,top:14})
        }
      }.width('100%').height('100%')
    }.layoutWeight(1).height(48).padding(0)
      .backgroundColor(key === 'theme' ? AppTheme.readerBackground(value,false) :
        this.choice(key) === value ? READER_HIGHLIGHT : READER_CONTROL)
      .border({width:key === 'theme' ? (this.theme === value ? 2 : 0.6) : 0, color:this.theme === value ?
        AppTheme.readerTextColor(value,false) : '#35FFFFFF'}).borderRadius(14)
      .accessibilityText(label).accessibilitySelected(this.choice(key) === value)
      .onClick(() => this.change(key,value))
  }

  private metric(key: string): number {
    if (key === 'size') return this.fontPoints;
    if (key === 'line') return this.line;
    if (key === 'indent') return this.indent;
    if (key === 'spacing') return this.spacing;
    return this.marginValue;
  }

  @Builder
  private slider(name: string, key: string, min: number, max: number, step: number) {
    Row() {
      Text(name + '：' + (key === 'line' ? this.line.toFixed(1) : String(Math.round(this.metric(key)))) +
        (key === 'indent' ? '字' : '')).fontSize(14).fontColor(Color.White).layoutWeight(2)
        .padding({left:6}).maxLines(2)
      Slider({value:this.metric(key),min:min,max:max,step:step}).layoutWeight(3).height(42).margin({left:8,right:4})
        .selectedColor(READER_HIGHLIGHT).trackColor(READER_TRACK).trackThickness(2)
        .blockColor(READER_HIGHLIGHT).blockSize({width:12,height:12}).accessibilityText(name)
        .onChange((v: number) => this.change(key,v))
    }.width('100%')
  }

  @Builder
  private heading(name: string) {
    Text(name).fontSize(14).fontWeight(FontWeight.Bold).fontColor(Color.White).width('100%')
      .padding({left:6,top:12,bottom:6})
  }

  build() {
    Column() {
      Row() {
        Text('阅读设置').fontSize(20).fontWeight(FontWeight.Bold).fontColor(Color.White).layoutWeight(1)
        Button('完成',{type:ButtonType.Normal}).fontSize(15).fontWeight(FontWeight.Bold).height(48)
          .padding({left:18,right:18}).borderRadius(14).backgroundColor(READER_HIGHLIGHT)
          .fontColor(InkTheme.panel(this.tint)).onClick(() => this.done())
      }.width('100%').padding({left:6,right:4,bottom:10})
      Scroll() {
        Column({space:6}) {
          Row({space:6}) {
            this.option('mode',0,'翻页')
            this.option('mode',1,'滚动')
          }.width('100%')
          this.slider('字号','size',14,32,1)
          this.slider('行距','line',1.2,2.2,0.1)
          this.heading('字体')
          Row({space:6}) {
            this.option('font',0,'系统')
            this.option('font',1,'衬线')
            this.option('font',2,'等宽')
          }.width('100%')
          this.readerSwitch('音量键翻页','readerVolume')
          this.readerSwitch('阅读主题跟随系统','readerFollowSystem')
          this.heading('阅读纸张')
          Row({space:6}) {
            this.option('theme',0,'浅色')
            this.option('theme',3,'深色')
            this.option('theme',2,'护眼')
          }.width('100%')
          Row({space:6}) {
            this.option('theme',1,'纸张')
            this.option('theme',4,'灰白')
            this.option('theme',5,'墨绿')
          }.width('100%')
          this.heading('段落与页边距')
          this.slider('段距','spacing',0,36,1)
          this.slider('首行缩进','indent',0,4,1)
          this.slider('页边距','margin',12,40,1)
          this.heading('翻页方式')
          Row({space:6}) {
            this.option('curl',0,'滑动')
            this.option('curl',1,'仿真')
          }.width('100%')
          if (!this.online) {
            this.heading(this.canSplit ? '选择分章关键词' : '选择分章关键词（仅 TXT）')
            Button(this.canSplit ? '重新分章' : '使用内置目录',{type:ButtonType.Normal}).width('100%').height(48)
              .borderRadius(14).backgroundColor(READER_CONTROL).fontColor(Color.White)
              .enabled(this.canSplit).onClick(() => this.change('split',0))
          } else {
            Text('从书源试读时会保存最近阅读位置。加入书架后可使用书签和笔记。')
              .fontSize(12).fontColor('#DADBE3').width('100%').margin({top:12})
          }
        }.width('100%').padding({left:3,right:3,bottom:14})
      }.width('100%').scrollBar(BarState.Off).layoutWeight(1)
    }.width('100%').height('100%').padding({left:14,right:14,top:10,bottom:20})
      .backgroundColor(InkTheme.panel(this.tint)).borderRadius({topLeft:22,topRight:22})
  }
}

@Component
export struct ReaderPageText {
  @Prop glyphs: string = '';
  @Prop ink: ResourceColor = Color.Black;
  @Prop line: number = 42;
  @Prop gap: number = 0;
  @Prop fontPoints: number = 19;
  @Prop face: string = 'HarmonyOS Sans';

  build() {
    Text() {
      ForEach(ReaderTypography.runs(this.glyphs,this.gap),(run: string) => {
        if (run === '\n') {
          Span(run).lineHeight(this.gap).fontSize(1)
        } else {
          Span(run).lineHeight(this.line)
        }
      },(run: string, index: number):string => index + '_' + run)
    }.width('100%').fontColor(this.ink).fontSize(this.fontPoints).fontFamily(this.face)
      .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE).copyOption(CopyOptions.LocalDevice)
  }
}
