import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';

@Component
export struct InkTool {
  @Prop symbol: number = 0;
  @Prop label: string = '';
  @Prop plain: boolean = false;
  run: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      InkIcon({ symbol: this.symbol })
    }.width(48).height(48).padding(0).borderRadius(16)
    .backgroundColor(this.plain ? Color.Transparent : $r('app.color.ui_surface'))
    .border({ width: this.plain ? 0 : 0.65, radius:16, color: $r('app.color.ui_border') })
    .accessibilityText(this.label).onClick(() => this.run())
  }
}

@Component
export struct InkRow {
  @StorageProp('readerTint') private tint: number = 0;
  @Prop symbol: number = 0;
  @Prop label: string = '';
  @Prop detail: string = '';
  @Prop compact: boolean = false;
  @Prop checked: boolean = false;
  @Prop last: boolean = false;
  run: () => void = () => {};

  build() {
    Column() {
      Row({space: 12}) {
        Stack() {
          InkIcon({ symbol:this.symbol, side: this.compact ? 21 : 19, tint:InkTheme.accent(this.tint) })
        }.width(this.compact ? 22 : 34).height(34).borderRadius(12)
        .backgroundColor(this.compact ? Color.Transparent : InkTheme.soft(this.tint))
        Column({space:4}) {
          Text(this.label).fontSize(16).fontColor($r('app.color.ui_text_primary'))
          if (this.detail.length) {
            Text(this.detail).fontSize(13).fontColor($r('app.color.ui_text_muted'))
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        InkIcon({symbol:this.checked ? 23 : 20,side:16,tint:this.checked ? InkTheme.accent(this.tint) : $r('app.color.ui_text_muted')})
      }.width('100%').constraintSize({minHeight:this.detail ? 69 : 55}).padding({top:9,bottom:9})
      if (!this.last) { Divider().strokeWidth(0.55).color($r('app.color.ui_border')) }
    }.width('100%').padding({left:this.compact ? 16 : 12,right:13})
    .stateStyles({ pressed: { .backgroundColor($r('app.color.ui_surface_subtle')) },
      normal: { .backgroundColor($r('app.color.ui_surface')) } })
    .accessibilityGroup(true).onClick(() => this.run())
  }
}

@Component
export struct JacketArt {
  @Prop title: string = '';
  @Prop showTitle: boolean = true;
  @Prop compact: boolean = false;

  private index(): number {
    const index = ['赤壁赋','记承天寺夜游','桃花源记'].indexOf(this.title);
    if (index >= 0) return index;
    let hash = 0;
    for (let i = 0; i < this.title.length; i++) hash = (31 * hash + this.title.charCodeAt(i)) | 0;
    return (hash % 3 + 3) % 3;
  }

  build() {
    Stack({alignContent:Alignment.TopStart}) {
      Image($r('app.media.jackets')).width('304%').height('100%').objectFit(ImageFit.Fill)
        .translate({x: this.index() === 0 ? '-0.3%' : this.index() === 1 ? '-33.55%' : '-66.9%'})
      if (this.showTitle) {
        Text(this.title === '记承天寺夜游' ? '记承天寺\n夜游' : this.title)
          .fontWeight(FontWeight.Bold).fontSize(this.compact ? 12 : this.index() === 1 ? 15 : 17)
          .textAlign(TextAlign.Center).fontColor(this.index() === 1 ? Color.White : '#202027')
          .maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
          .width('100%').padding({top:this.compact ? 9 : 15,left:7,right:7})
      }
    }.width('100%').height('100%').borderRadius(8).clip(true)
  }
}
