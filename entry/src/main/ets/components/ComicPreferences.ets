import { ComicOptions } from '../model/Models';

@Component
export struct ComicPreferences {
  @Link options: ComicOptions;
  done: () => void = () => {};

  private set(key: string, value: number): void {
    if (key === 'rotation') this.options.rotation = value;
    if (key === 'mode') this.options.mode = value;
    if (key === 'quality') this.options.quality = value;
    if (key === 'gap') this.options.gap = [0,6,14][value];
    if (key === 'speed') this.options.speed = [0,12,26,42][value];
  }

  @Builder
  private selector(label: string, labels: string[], index: number, key: string) {
    Column({space: 8}) {
      Text(label).fontSize(13).width('100%').fontColor($r('app.color.ui_text_secondary'))
      Row({space:6}) {
        ForEach(labels,(name: string,i: number) => {
          Button(name).fontSize(14).height(36).layoutWeight(1)
            .fontColor(index === i ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
            .backgroundColor(index === i ? $r('sys.color.brand') : $r('app.color.ui_surface_button'))
            .onClick(() => this.set(key,i))
        },(title: string): string => key + title + index)
      }.width('100%')
    }.width('100%')
  }

  @Builder
  private toggle(title: string, checked: boolean, key: string) {
    Row({space:12}) {
      Text(title).fontSize(15).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
      Toggle({type: ToggleType.Switch,isOn:checked}).onChange((v: boolean): void => {
        if (key === 'keep') this.options.keepAwake = v;
        if (key === 'rtl') this.options.rtl = v;
        if (key === 'trim') this.options.trim = v;
        if (key === 'volume') this.options.volume = v;
      })
    }.width('100%')
  }

  build() {
    Column({space:12}) {
      Row() {
        Text('漫画阅读').fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Blank()
        Text('完成').fontSize(16).padding(6).fontColor($r('sys.color.brand')).onClick(() => this.done())
      }.width('100%')
      Scroll() {
        Column({space:18}) {
          this.selector('翻页方式',['单页','连续滚动','双页'],this.options.mode,'mode')
          if (this.options.mode === 1) {
            this.selector('自动滚动',['关','慢','中','快'],[0,12,26,42].indexOf(this.options.speed),'speed')
          } else {
            this.toggle('从右向左阅读',this.options.rtl,'rtl')
          }
          this.selector('屏幕方向',['跟随系统','竖屏','横屏'],this.options.rotation,'rotation')
          this.selector('画质',['省内存','标准','清晰'],this.options.quality,'quality')
          this.selector('页面间距',['紧贴','适中','宽松'],[0,6,14].indexOf(this.options.gap),'gap')
          Row() {
            Text('亮度').fontSize(14).fontColor($r('app.color.ui_text_primary'))
            Slider({value:this.options.brightness,min:20,max:100,step:5}).layoutWeight(1)
              .onChange((v: number): void => { this.options.brightness = v; })
            Text(this.options.brightness + '%').fontSize(13).fontColor($r('app.color.ui_text_secondary'))
          }.width('100%')
          this.toggle('收窄白边',this.options.trim,'trim')
          this.toggle('阅读时保持亮屏',this.options.keepAwake,'keep')
          this.toggle('音量键翻页',this.options.volume,'volume')
          Text('设置仅用于这本漫画。亮度只调整阅读画面。音量键翻页需要系统将按键传递给应用。')
            .fontSize(12).lineHeight(19).fontColor($r('app.color.ui_text_muted'))
        }.width('100%').padding({bottom:30})
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.padding({left:20,right:20,top:18}).backgroundColor($r('app.color.ui_surface'))
      .borderRadius({topLeft:24,topRight:24})
  }
}
