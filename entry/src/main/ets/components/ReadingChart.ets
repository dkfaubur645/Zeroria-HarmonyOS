import { InkTheme } from '../data/InkTheme';
import { InkIcon } from './InkIcon';
import { DailyReadingRecord } from '../model/Models';
import { ShelfService } from '../data/ShelfService';
import { ReadingDuration } from '../data/ReadingDuration';

@Component
export struct ReadingChart {
  @Prop days: DailyReadingRecord[] = [];
  @StorageProp('readerTint') private tint: number = 0;
  @State private mode: number = 0;
  @State private picked: number = -1;
  private periods: string[] = ['日','周','月'];

  private groupKey(d:Date):string {
    if (this.mode === 1) d.setDate(d.getDate() - (d.getDay()+6)%7);
    if (this.mode === 2) d.setDate(1);
    return ShelfService.date(d.getTime());
  }

  private bars():DailyReadingRecord[] {
    const now = new Date();
    const periods:DailyReadingRecord[] = [];
    const totals = new Map<string,number>();
    this.days.forEach((item:DailyReadingRecord)=>{
      const key = this.groupKey(new Date(item.date + 'T12:00:00'));
      totals.set(key,(totals.get(key) || 0) + item.readingMillis);
    });
    if (this.mode !== 0) {
      Array.from(totals.keys()).sort().slice(-8).forEach((key: string) => {
        periods.push(new DailyReadingRecord(key,totals.get(key) || 0));
      });
      return periods;
    }
    for (let i=6; i>=0; i--) {
      const d = new Date(now.getTime());
      d.setDate(d.getDate()-i);
      const key = this.groupKey(d);
      periods.push(new DailyReadingRecord(key,totals.get(key) || 0));
    }
    return periods;
  }

  private maxTime(): number {
    return this.bars().reduce((v:number,item:DailyReadingRecord)=>Math.max(v,item.readingMillis),0);
  }

  private summary(): string {
    const periods = this.bars();
    const item = periods[this.picked];
    if (item) return item.date + (this.mode === 1 ? ' 起一周' : this.mode === 2 ? ' 所在月' : '') +
      ' · ' + ReadingDuration.summary(item.readingMillis);
    return '合计 ' + ReadingDuration.summary(periods.reduce((n:number,d:DailyReadingRecord)=>n+d.readingMillis,0));
  }

  @Builder
  private chart() {
    if (this.maxTime() > 0) {
      Text(this.summary()).fontSize(14).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).width('100%')
      Stack() {
        Column() {
          ForEach([0,1,2,3], () => { Divider().color($r('app.color.ui_border')).strokeWidth(0.5) })
        }.width('100%').height(126).justifyContent(FlexAlign.SpaceBetween)
        Row() {
        ForEach(this.bars(),(d:DailyReadingRecord,i:number)=>{
          Column({space:8}) {
            Text(ReadingDuration.chart(d.readingMillis)).fontSize(11)
              .fontColor($r('app.color.ui_text_muted'))
            Row().width(23).height(96*d.readingMillis/this.maxTime()).borderRadius(7)
              .backgroundColor(InkTheme.fill(this.tint))
              .opacity(this.picked < 0 || this.picked===i ? 1 : 0.45)
              .animation({duration:190,curve:Curve.EaseOut})
            Text(this.mode===2 ? d.date.slice(5,7)+'月' : d.date.slice(5))
              .fontSize(11).maxLines(1).fontColor($r('app.color.ui_text_muted'))
          }.layoutWeight(1).height(177).justifyContent(FlexAlign.End).onClick(()=>this.picked=this.picked===i ? -1 : i)
        },(d:DailyReadingRecord)=>this.mode+':'+d.date+':'+d.readingMillis)
        }.width('100%').alignItems(VerticalAlign.Bottom)
      }.width('100%')
    } else {
      InkIcon({symbol:3,side:32,tint:InkTheme.accent(this.tint)})
      Text('暂无记录').fontSize(16).fontColor($r('app.color.ui_text_muted')).margin({top:12})
    }
  }

  build() {
    Column({space:10}) {
      Row({space:8}) {
        Text('阅读时长').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Row() {
          ForEach(this.periods,(name:string,i:number)=>{
            Text(name).fontSize(15).fontWeight(FontWeight.Bold).width(48).height(48).textAlign(TextAlign.Center)
              .fontColor(this.mode===i ? InkTheme.accent(this.tint) : $r('app.color.ui_text_muted'))
              .backgroundColor(this.mode===i ? InkTheme.soft(this.tint) : Color.Transparent)
              .borderRadius(14).animation({duration:190,curve:Curve.EaseOut})
              .accessibilitySelected(this.mode===i).onClick(()=>{this.mode=i;this.picked=-1})
          })
        }.padding(4).backgroundColor($r('app.color.ui_surface')).border({width:0.65,color:$r('app.color.ui_border'),radius:18})
      }.width('100%')
      Column() { this.chart() }.padding(16).width('100%').constraintSize({minHeight:218})
        .justifyContent(FlexAlign.Center).backgroundColor($r('app.color.ui_surface'))
        .border({width:0.65,color:$r('app.color.ui_border'),radius:20})
    }.width('100%')
  }
}
