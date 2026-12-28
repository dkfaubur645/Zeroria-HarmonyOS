import { InkDialog } from './InkDialog';
import { common } from '@kit.AbilityKit';
import { LibraryStore } from '../data/LibraryStore';

@Component
export struct BlockedShelf {
  onRetry: () => void = (): void => {};
  @State private points: string[] = [];
  @State private error: string = '';
  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }

  aboutToAppear(): void {
    try { this.points = LibraryStore.history(this.context()); }
    catch (_) { this.error = '暂时无法读取本机恢复点'; }
  }

  private confirm(point: string): void {
    InkDialog.show(this.getUIContext(),{
      title:'恢复本机书库？',
      message:'先单独保留原索引，再从所选时间恢复。云端不会改动，恢复后请重新确认同步范围。',
      primaryButton:{value:'取消',action:(): void => {}},
      secondaryButton:{value:'恢复',action:(): void => {
        try {
          LibraryStore.rescue(this.context(),point);
          this.onRetry();
        } catch (_) { this.error = '恢复未完成，请检查存储空间、重试读取或选择其他恢复点。'; }
      }}
    });
  }

  build() {
    Column({space:16}) {
      Text('暂时无法打开书架').fontSize(23).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).width('100%')
      Text('已暂停书架写入。请先检查设备存储空间并重试。请勿清除应用数据或卸载应用。')
        .fontSize(16).fontColor($r('app.color.ui_text_secondary')).width('100%')
      if (this.error) {
        Text(this.error).fontColor($r('app.color.ui_text_error')).width('100%')
      }
      Button('重试读取').onClick(() => {
        this.error = '仍无法读取书架';
        this.onRetry();
      }).width('100%').constraintSize({minHeight:46}).backgroundColor($r('app.color.ui_accent'))
      if (this.points.length) {
        Text('本机恢复点').fontSize(18).fontWeight(FontWeight.Medium).width('100%')
          .fontColor($r('app.color.ui_text_primary'))
        List({space:8}) {
          ForEach(this.points,(point: string) => {
            ListItem() {
              Button(new Date(Number(point.split('-')[0])).toLocaleString()).width('100%').constraintSize({minHeight:46})
                .backgroundColor($r('app.color.ui_surface')).fontColor($r('app.color.ui_text_body'))
                .onClick(() => this.confirm(point))
            }
          },(point: string): string => point)
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_background'))
      .padding({left:24,right:24,top:42,bottom:24})
  }
}
