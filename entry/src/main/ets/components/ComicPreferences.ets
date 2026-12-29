import { UiFeedback } from '../data/UiFeedback';
import { promptAction, UIContext } from '@kit.ArkUI';
import { ComicOptions } from '../model/Models';
import { ComicDisplay } from '../data/ComicDisplay';
import { InkTheme } from '../data/InkTheme';
import { InkIcon } from './InkIcon';

export const COMIC_MODES: string[] = ['从左向右','从右向左','纵向连续滚动','双页阅读'];
const GAPS: number[] = [0,6,10,14];
const SPEEDS: number[] = [0,12,26,42];
const ROTATIONS: number[] = [0,2,1];

export async function comicChoice(context: UIContext, label: string, choices: string[], active: number): Promise<number> {
  const buttons: promptAction.Button[] = choices.map((name: string,i: number): promptAction.Button => {
    return {text:(active === i ? '✓  ' : '') + name,color:$r('app.color.ui_text_primary')};
  });
  try {
    if (!buttons.length) return -1;
    const menu: promptAction.ActionMenuOptions = {title:label,buttons:[buttons[0]]};
    for (let i=1; i<buttons.length && i<6; i++) menu.buttons.push(buttons[i]);
    const choice = await context.getPromptAction().showActionMenu(menu);
    return choice.index;
  } catch (_) { return -1; }
}

@Component
export struct ComicPreferences {
  @StorageProp('readerTint') private tint: number = 0;
  @Link options: ComicOptions;
  @Prop online: boolean = false;
  @Prop source: string = '';
  done: () => void = () => {};

  private selected(key: string): number {
    if (key === 'paper') return this.options.paper;
    if (key === 'fit') return this.options.fitMode;
    if (key === 'rotation') return ROTATIONS.indexOf(this.options.rotation);
    if (key === 'mode') return ComicDisplay.modeIndex(this.options);
    if (key === 'pixiv') return [1,0,2].indexOf(ComicDisplay.quality(this.options,'pixiv'));
    if (key === 'quality') return this.options.quality;
    if (key === 'gap') return GAPS.indexOf(this.options.gap);
    return SPEEDS.indexOf(this.options.speed);
  }

  private async choose(key: string, label: string, choices: string[]): Promise<void> {
    const value = await comicChoice(this.getUIContext(),label,choices,this.selected(key));
    if (value < 0 || value >= choices.length) return;
    if (key === 'paper') this.options.paper = value;
    if (key === 'fit') this.options.fitMode = value;
    if (key === 'rotation') this.options.rotation = ROTATIONS[value];
    if (key === 'mode') ComicDisplay.setMode(this.options,value);
    if (key === 'pixiv') this.options.pixivQuality = [1,0,2][value];
    if (key === 'quality') this.options.quality = value;
    if (key === 'gap') this.options.gap = GAPS[value];
    if (key === 'speed') {
      this.options.speed = SPEEDS[value];
      if (value > 0 && this.options.mode !== 1) {
        UiFeedback.toast(this.getUIContext(), '自动滚动在纵向连续模式生效');
      }
    }
  }

  private checked(key: string): boolean {
    if (key === 'keep') return this.options.keepAwake;
    if (key === 'rtl') return this.options.rtl;
    if (key === 'trim') return this.options.trim;
    if (key === 'volume') return this.options.volume;
    if (key === 'cross') return this.options.cross;
    if (key === 'saver') return ComicDisplay.quality(this.options,'mangadex') === 0;
    if (key === 'clock') return this.options.clock;
    return this.options.hidePage;
  }

  @Builder
  private selector(label: string, labels: string[], key: string) {
    Row({space:6}) {
      Text(label).fontSize(15).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
      Text(labels[this.selected(key)] ?? labels[0]).fontSize(15).fontWeight(FontWeight.Bold)
        .fontColor(InkTheme.accent(this.tint))
      InkIcon({symbol:20,side:16,tint:$r('app.color.ui_text_muted')})
    }.width('100%').constraintSize({minHeight:50}).padding({left:14,right:12,top:8,bottom:8})
      .stateStyles({pressed:{.backgroundColor($r('app.color.ui_surface_subtle'))}})
      .accessibilityGroup(true).onClick(() => this.choose(key,label,labels))
  }

  @Builder
  private toggle(title: string, key: string) {
    Row({space:10}) {
      Text(title).fontSize(15).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
      Toggle({type: ToggleType.Switch,isOn:this.checked(key)})
        .accessibilityText(title).selectedColor(InkTheme.fill(this.tint))
        .switchPointColor(this.checked(key) ? Color.White : $r('app.color.ui_text_muted'))
        .onChange((v: boolean): void => {
          if (key === 'keep') this.options.keepAwake = v;
          if (key === 'rtl') this.options.rtl = v;
          if (key === 'trim') this.options.trim = v;
          if (key === 'volume') this.options.volume = v;
          if (key === 'cross') this.options.cross = v;
          if (key === 'saver') this.options.saver = v;
          if (key === 'clock') this.options.clock = v;
          if (key === 'hidePage') this.options.hidePage = v;
        })
    }.width('100%').constraintSize({minHeight:50}).padding({left:14,right:12,top:8,bottom:8})
  }

  @Builder
  private heading(title: string) {
    Text(title).fontSize(14).fontWeight(FontWeight.Bold).width('100%')
      .padding({top:14,bottom:8,left:6}).fontColor($r('app.color.ui_text_muted'))
  }

  build() {
    Column() {
      Row().width(36).height(4).borderRadius(2).backgroundColor($r('app.color.ui_text_muted'))
        .opacity(0.45).margin({bottom:10}).accessibilityLevel('no')
      Row() {
        Text('阅读设置').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Blank()
        Button('完成',{type:ButtonType.Normal}).height(48).fontSize(15).fontWeight(FontWeight.Bold)
          .padding({left:18,right:18}).fontColor(Color.White).backgroundColor(InkTheme.fill(this.tint))
          .borderRadius(14).onClick(() => this.done())
      }.width('100%').padding({left:4,bottom:8})
      Scroll() {
        Column() {
          Column() {
            Row() {
              Text('亮度').fontSize(15).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
              Text(this.options.brightness ? this.options.brightness + '%' : '跟随系统').fontSize(15).fontWeight(FontWeight.Bold).fontColor(InkTheme.accent(this.tint))
            }.width('100%').padding({left:14,right:14})
            Slider({value:this.options.brightness,min:0,max:100,step:1}).height(48).width('100%')
              .selectedColor(InkTheme.accent(this.tint)).blockColor(InkTheme.accent(this.tint))
              .blockSize({width:12,height:12}).trackThickness(4).trackColor($r('app.color.ui_border'))
              .accessibilityText('亮度').onChange((v: number): void => { this.options.windowLight = true; this.options.brightness = v < 2 ? 0 : v; })
            this.selector('背景',['深黑','米白','跟随主题'],'paper')
            this.selector('屏幕方向',['跟随系统','横屏','竖屏'],'rotation')
            this.toggle('阅读时保持屏幕常亮','keep')
          }.width('100%').padding({top:12,bottom:4}).backgroundColor($r('app.color.ui_surface'))
            .border({radius:18,width:0.6,color:$r('app.color.ui_border')}).clip(true)
          this.heading('画面')
          Column() {
            this.selector('单页缩放',['智能适应','适应宽度','适应高度','原始比例'],'fit')
            this.selector('页间距',['无','小','中','大'],'gap')
            this.toggle('裁剪白边','trim')
            if (this.source === 'pixiv') {
              this.selector('图片画质',['标准','省流','高清原图'],'pixiv')
            } else if (this.source === 'mangadex') {
              this.toggle('MangaDex 节流画质','saver')
            } else if (!this.online) {
              this.selector('本地解码清晰度',['省内存','标准','清晰'],'quality')
            }
          }.width('100%').padding({top:4,bottom:4}).backgroundColor($r('app.color.ui_surface'))
            .border({radius:18,width:0.6,color:$r('app.color.ui_border')}).clip(true)
          this.heading('翻页与显示')
          Column() {
            if (!this.online) { this.selector('阅读模式',COMIC_MODES,'mode') }
            if (this.options.mode === 2) { this.toggle('从右向左阅读','rtl') }
            this.selector('自动滚动',['关闭','慢速','中速','快速'],'speed')
            this.toggle('使用音量键翻页','volume')
            if (this.online) { this.toggle('滚动到底后继续下一话','cross') }
            this.toggle('显示时间和电量','clock')
            this.toggle('隐藏页码','hidePage')
          }.width('100%').padding({top:4,bottom:4}).backgroundColor($r('app.color.ui_surface'))
            .border({radius:18,width:0.6,color:$r('app.color.ui_border')}).clip(true)
        }.width('100%').padding({bottom:22})
      }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    }.width('100%').height('100%').padding({left:14,right:14,top:10,bottom:14})
      .backgroundColor($r('app.color.ui_page_background')).borderRadius(26)
  }
}
