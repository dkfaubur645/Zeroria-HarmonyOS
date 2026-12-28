import { InkIcon } from './InkIcon';
import { InkRow, JacketArt } from './InkControls';
import { InkTheme } from '../data/InkTheme';
import { BookRecord } from '../model/Models';
import { ShelfService } from '../data/ShelfService';

@Component
export struct ShelfIntro {
  @Prop comic: boolean = false;
  @Prop recent: BookRecord[] = [];
  @Prop widthVp: number = 360;
  @StorageProp('readerTint') private tint: number = 0;
  @StorageProp('systemDarkMode') private dark: boolean = false;
  show: (book: BookRecord) => void = () => {};
  cover: (book: BookRecord) => string = () => '';
  progress: (book: BookRecord) => number = () => 0;
  action: (key: string) => void = () => {};

  @Builder
  private card(symbol: number, angle: number, x: number) {
    Stack() {
      InkIcon({symbol:symbol,side:27,tint:x === 0 ? Color.White : InkTheme.accent(this.tint)})
    }.width(44).height(58).borderRadius(8)
    .backgroundColor(x === 0 ? InkTheme.fill(this.tint) : InkTheme.soft(this.tint))
    .border({width:0.7,color:$r('app.color.ui_border')})
    .rotate({angle:angle}).translate({x:x, y:x===0 ? 0 : 8})
  }

  @Builder
  private welcome() {
    Row() {
      Column({space:5}) {
        Text('漫画与插画').fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Text('搜索作品、作者或标签').fontSize(13).fontColor(InkTheme.accent(this.tint))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.widthVp >= 350) {
        Stack() {
          this.card(2,-14,-31)
          this.card(11,14,31)
          this.card(0,0,0)
        }.width(150).height(88)
      }
    }.width('100%').padding({left:18,right:16,top:16,bottom:16})
      .borderRadius(20).backgroundColor(InkTheme.soft(this.tint)).onClick(() => this.action('search'))
    Column() {
      InkRow({symbol:5,label:'寻找第一部漫画',detail:'在线搜索、查看目录或收藏',run:()=>this.action('search')})
      InkRow({symbol:18,label:'添加已有漫画',detail:'导入本地文件或连接个人书库',last:true,run:()=>this.action('add')})
    }.border({width:0.65,color:$r('app.color.ui_border')}).borderRadius(20).clip(true).margin({top:12})
  }

  @Builder
  private hero() {
    Stack({alignContent:Alignment.Start}) {
      Image($r('app.media.river')).width('100%').height('100%').objectFit(ImageFit.Cover)
      Column() {
        if (this.recent.length) {
          Text('继续阅读').fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.dark ? Color.White : '#252330')
        }
        Text(this.recent.length ? this.recent[0].title : '开卷，入山海')
          .fontSize(this.recent.length ? 22 : 26).fontFamily('serif').fontWeight(FontWeight.Bold)
          .fontColor(this.dark ? Color.White : '#252330').maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(this.recent.length ? '第 ' + (this.recent[0].currentChapterIndex+1) + ' 章' +
          (this.recent[0].author ? '  ·  ' + this.recent[0].author : '') : '从文件添加 TXT 或 EPUB')
          .fontColor(this.dark ? Color.White : '#252330').fontSize(13).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
          .margin({top:3,bottom:12})
        Row({space:9}) {
          Text(this.recent.length ? '接着读' : '导入书籍').fontSize(14).fontWeight(FontWeight.Bold).fontColor(Color.White)
          InkIcon({symbol:this.recent.length ? 20 : 6,side:16,tint:Color.White})
        }.backgroundColor(InkTheme.fill(this.tint)).padding({left:14,right:12,top:9,bottom:9}).borderRadius(13)
      }.width('100%').height('100%').padding({left:18,right:18}).justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start).linearGradient({angle:90,colors:this.dark ?
        [['#EF242538',0],['#CC242538',0.5],['#26242538',1]] :
        [['#FBEDD8',0],['#DAFBEFDE',0.5],['#00FBEFDE',1]]})
    }.width('100%').height(this.recent.length ? 154 : 142).borderRadius(20).clip(true)
      .onClick(() => { if (this.recent.length) this.show(this.recent[0]); else this.action('add'); })
  }

  @Builder
  private carousel() {
    Swiper() {
      ForEach(this.recent, (book: BookRecord, i:number) => {
        Row({space:14}) {
          Stack() {
            if (this.cover(book)) {
              Image(this.cover(book)).width('100%').height('100%').objectFit(ImageFit.Cover)
            } else { JacketArt({title:book.title,compact:true}) }
          }.width(66).height(88).borderRadius(10).clip(true)
          Column({space:6}) {
            Text(this.recent.length === 1 ? '继续阅读' : '继续阅读    ' + (i+1) + ' / ' + this.recent.length).fontSize(12)
              .fontWeight(FontWeight.Bold).fontColor(InkTheme.accent(this.tint))
            Text(book.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
              .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
            Text(ShelfService.comicPosition(book)).fontSize(13).fontColor($r('app.color.ui_text_muted')).maxLines(1)
            if (ShelfService.comicPercent(book)) {
              Progress({value:ShelfService.comicPercent(book),total:100}).color(InkTheme.fill(this.tint))
                .backgroundColor(InkTheme.soft(this.tint)).width('100%')
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Stack() { InkIcon({symbol:20,side:20,tint:Color.White}) }
            .width(40).height(40).borderRadius(20).backgroundColor(InkTheme.fill(this.tint))
        }.width('100%').padding({left:14,right:14,top:10,bottom:10})
        .linearGradient({angle:135,colors:[[InkTheme.soft(this.tint),0],[$r('app.color.ui_surface'),1]]}).borderRadius(20)
        .border({width:0.65,color:$r('app.color.ui_border')}).onClick(()=>this.show(book))
      },(b:BookRecord)=>b.id + ':' + b.updatedAt + ':' + b.currentPageIndex + ':' + this.recent.length)
    }.width('100%').height(112).indicator(false).loop(false)
  }

  build() {
    Column() {
      if (!this.comic) { this.hero() }
      else if (!this.recent.length) { this.welcome() }
      else { this.carousel() }
    }.width('100%')
  }
}
