@Component
export struct ShelfSwitch {
  @Prop comic: boolean = false;
  @Prop novels: number = 0;
  @Prop comics: number = 0;
  @Prop selected: number = 0;
  @Prop selecting: boolean = false;
  @Prop group: string = '分组';
  @Prop accent: ResourceColor = Color.Blue;
  switchTo: (comic: boolean) => void = () => {};
  action: (action: string) => void = () => {};

  @Builder
  private tab(label: string, active: boolean, count: number, target: boolean) {
    Row({ space: 5 }) {
      Text(label).fontSize(15).fontWeight(active ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(active ? Color.White : $r('app.color.ui_text_body'))
      Text(String(count)).fontSize(12).fontColor(active ? Color.White : $r('app.color.ui_text_muted'))
    }.layoutWeight(1).justifyContent(FlexAlign.Center).borderRadius(18).height(36)
      .backgroundColor(active ? this.accent : Color.Transparent)
      .accessibilityText(label + '书架，共 ' + count + ' 本').onClick(() => this.switchTo(target))
  }

  @Builder
  private actionText(name: string, key: string) {
    Text(name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.accent)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).height(42)
      .constraintSize({ maxWidth: 94 }).onClick(() => this.action(key))
  }

  build() {
    Row({ space: 10 }) {
      if (this.selecting) {
        Text('已选 ' + this.selected).fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        this.actionText('全选', 'all')
        this.actionText('移动', 'move')
        this.actionText('更多', 'batch')
        this.actionText('完成', 'end')
      } else {
        Row() {
          this.tab('小说', !this.comic, this.novels, false)
          this.tab('漫画', this.comic, this.comics, true)
        }.padding(3).layoutWeight(1).borderRadius(22).backgroundColor($r('app.color.ui_surface_subtle'))
        this.actionText(this.group, 'groups')
        this.actionText('管理', 'select')
      }
    }.width('100%').margin({ bottom: 12 })
  }
}
