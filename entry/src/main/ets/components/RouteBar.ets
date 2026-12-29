import { deviceInfo } from '@kit.BasicServicesKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { ReaderControlMaterial } from './ReaderControlMaterial';
import { InkTheme } from '../data/InkTheme';
import { InkIcon } from './InkIcon';

// Routed pages share the home navigation destination without duplicating the shelf.
@Component
export struct RouteBar {
  @Prop current: number = 1;
  @StorageProp('readerTint') private tint: number = 0;
  private glass: ReaderControlMaterial = new ReaderControlMaterial(true);
  private labels: string[] = ['书架','发现','广场','足迹','我的'];
  private symbols: Resource[] = [$r('sys.symbol.bookshelf'),$r('sys.symbol.magnifyingglass'),
    $r('sys.symbol.square_grid_2x2'),$r('sys.symbol.clock'),$r('sys.symbol.person')];

  private go(i: number): void {
    AppStorage.setOrCreate<number>('routedMainTab',i);
    this.getUIContext().getRouter().back({url:'pages/Index'});
  }

  private item(i: number): BottomTabBarStyle {
    return BottomTabBarStyle.of({
      normal:new SymbolGlyphModifier(this.symbols[i]).fontColor([$r('sys.color.font_primary')]),
      selected:new SymbolGlyphModifier(this.symbols[i]).fontColor([InkTheme.accent(this.tint)])
    },this.labels[i]).layoutMode(LayoutMode.VERTICAL)
      .labelStyle({ font:{size:11},selectedColor:InkTheme.accent(this.tint),unselectedColor:$r('sys.color.font_primary') });
  }

  build() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Tabs({ barPosition: BarPosition.End, index: this.current }) {
        ForEach([0,1,2,3,4], (i: number) => {
          TabContent() { Column() }.tabBar(this.item(i))
        })
      }.width('100%').height(82).safeAreaPadding({bottom:8}).scrollable(false).barOverlap(true)
      .barFloatingStyle({
        barWidth: { smallBarWidth: 344, mediumBarWidth: 360, largeBarWidth: 440 },
        barSideMargin: 20, barBottomMargin: 12, systemMaterial:this.glass.getMaterial()
      }).onTabBarClick((i:number) => this.go(i))
    } else {
      Row() {
        ForEach(this.labels, (label:string,i:number) => {
          Column({space:3}) {
            InkIcon({symbol:i,side:20,tint:i===this.current ? InkTheme.accent(this.tint) : $r('app.color.ui_text_primary')})
            Text(label).fontSize(11).fontColor(i===this.current ? InkTheme.accent(this.tint) : $r('app.color.ui_text_secondary'))
          }.layoutWeight(1).height(54).justifyContent(FlexAlign.Center).onClick(() => this.go(i))
        })
      }.height(64).borderRadius(28).backgroundColor($r('app.color.ui_surface'))
        .margin({left:20,right:20,bottom:12}).padding({left:6,right:6})
    }
  }
}
