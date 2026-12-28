import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';

@Component
export struct ShelfSwitch {
  @Prop comic: boolean = false;
  @Prop novels: number = 0;
  @Prop comics: number = 0;
  @StorageProp('readerTint') private tint: number = 0;
  switchTo: (comic: boolean) => void = () => {};

  // Read changing props in the nodes so ArkUI can refresh a mounted tab.
  @Builder
  private tab(label: string, target: boolean) {
    Row({ space: 7 }) {
      InkIcon({ symbol: target ? 29 : 34, side: 18,
        tint: this.comic === target ? InkTheme.accent(this.tint) : $r('app.color.ui_text_muted') })
      Text(label).fontSize(16).fontWeight(this.comic === target ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.comic === target ? InkTheme.accent(this.tint) : $r('app.color.ui_text_muted'))
    }.layoutWeight(1).justifyContent(FlexAlign.Center).borderRadius(15).constraintSize({minHeight:48})
      .backgroundColor(this.comic === target ? $r('app.color.ui_surface') : Color.Transparent)
      .animation({ duration: 160, curve: Curve.EaseOut })
      .accessibilitySelected(this.comic === target)
      .accessibilityText(label + '书架，共 ' + (target ? this.comics : this.novels) + ' 本')
      .onClick(() => { if (this.comic !== target) this.switchTo(target); })
  }

  build() {
    Row() {
      this.tab('小说', false)
      this.tab('漫画', true)
    }.padding(3).width('100%').borderRadius(18).backgroundColor(InkTheme.soft(this.tint))
      .margin({bottom:12})
  }
}
