import { common } from '@kit.AbilityKit';
import { HarmonyReleases, InstalledBuild, ReleaseStatus } from '../data/HarmonyReleases';

@Component
export struct VersionPanel {
  @Prop tint: ResourceColor = $r('app.color.ui_accent');
  @State private current: InstalledBuild = InstalledBuild.read();
  @State private status?: ReleaseStatus = undefined;
  @State private busy: boolean = false;
  @State private failure: string = '';
  private client: HarmonyReleases = new HarmonyReleases();
  private generation: number = 0;

  aboutToDisappear(): void { this.generation++; this.client.cancel(); }

  private async check(): Promise<void> {
    if (this.busy) {
      this.generation++;
      this.client.cancel();
      this.busy = false;
      return;
    }
    const token = ++this.generation;
    this.busy = true;
    this.failure = '';
    this.status = undefined;
    try {
      const result = await this.client.check(this.current);
      if (token === this.generation) this.status = result;
    } catch (error) {
      if (token === this.generation) this.failure = (error as Error).message || '请稍后重试';
    } finally { if (token === this.generation) this.busy = false; }
  }

  private open(): void {
    const uri = this.status?.link || HarmonyReleases.REPOSITORY;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.startAbility({action:'ohos.want.action.viewData',uri:uri}).catch((): void => {
      this.getUIContext().getPromptAction().showToast({message:'无法打开发布页，请检查系统浏览器'});
    });
  }

  @Builder
  private paragraph(text: string) {
    Text(text).fontSize(14).fontColor($r('app.color.ui_text_secondary')).width('100%')
  }

  build() {
    Scroll() {
      Column({space:13}) {
        Column({space:7}) {
          Text('Zeroria  ' + (this.current.version || 'HarmonyOS')).fontSize(23).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).width('100%')
          this.paragraph('HarmonyOS · API ' + this.current.api + ' · ' + this.current.channel +
            (this.current.signed ? ' · 本机已签名' : ''))
          this.paragraph('番茄原生阅读 · 可选自建服务 · 未内置 Tomato')
        }.padding(18).width('100%').borderRadius(20).backgroundColor($r('app.color.ui_surface_subtle'))
        this.paragraph('手动向 GitHub 查询鸿蒙正式版。不会发送书架、账号或设备签名，也不会自动下载文件。')
        Button(this.busy ? '取消检查' : this.failure ? '重试' : '检查软件更新')
          .fontColor($r('app.color.ui_text_on_accent')).backgroundColor(this.tint)
          .width('100%').constraintSize({minHeight:46}).onClick(() => { this.check(); })
        if (this.busy) {
          Row({space:10}) {
            LoadingProgress().width(21).height(21).color(this.tint)
            Text('正在检查鸿蒙版本').fontSize(14).fontColor($r('app.color.ui_text_secondary'))
          }
        } else if (this.failure) {
          Text(this.failure).fontColor($r('app.color.ui_text_error')).fontSize(14).width('100%')
        } else if (this.status) {
          Column({space:9}) {
            Text(this.status.message).fontWeight(FontWeight.Bold).fontSize(17)
              .fontColor($r('app.color.ui_text_primary')).width('100%')
            this.paragraph('公开版本 ' + this.status.version)
            this.paragraph(this.status.help)
          }.padding(16).width('100%').borderRadius(18).backgroundColor($r('app.color.ui_surface_success'))
        }
        Button('在浏览器查看鸿蒙发布页').fontColor($r('app.color.ui_text_primary'))
          .backgroundColor($r('app.color.ui_surface_button')).width('100%').constraintSize({minHeight:46})
          .onClick(() => this.open())
        if (this.status) {
          Text(this.status.title).fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).width('100%')
          this.paragraph(this.status.notes)
        }
      }.width('100%').padding({top:12,bottom:18}).alignItems(HorizontalAlign.Start)
    }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
  }
}
