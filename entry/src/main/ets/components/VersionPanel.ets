import { UiFeedback } from '../data/UiFeedback';
import { preferences } from '@kit.ArkData';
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
  @State private automatic: boolean = false;
  @State private ignored: string = '';
  private db?: preferences.Preferences;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      this.db = preferences.getPreferencesSync(context, { name: 'plaza' });
      this.automatic = this.db.getSync('releaseAuto', false) as boolean;
      this.ignored = this.db.getSync('releaseSkip', '') as string;
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '未能读取更新设置，仍可手动检查更新');
    }
  }

  private skip(version: string): void {
    this.ignored = version;
    UiFeedback.save(this.getUIContext(), this.db, 'releaseSkip', version);
  }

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

  private async open(): Promise<void> {
    const uri = this.status?.link || HarmonyReleases.REPOSITORY;
    const ui = this.getUIContext();
    try {
      const context = ui.getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', uri: uri });
    } catch (_) {
      UiFeedback.toast(ui, '无法打开发布页，请检查系统浏览器');
    }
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
        Row() {
          Text('启动时检查更新').fontSize(16).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
          Toggle({type:ToggleType.Switch,isOn:this.automatic}).selectedColor(this.tint)
            .accessibilityText('启动时检查更新').onChange((on:boolean) => {
              this.automatic = on;
              UiFeedback.save(this.getUIContext(), this.db, 'releaseAuto', on);
            })
        }.width('100%').height(48)
        this.paragraph('开启后每天最多向 GitHub 查询一次鸿蒙正式版。不会发送书架、账号或设备签名，也不会自动下载。')
        if (this.ignored) {
          Button('恢复 ' + this.ignored + ' 的更新提醒').fontSize(14).height(44).backgroundColor(Color.Transparent)
            .fontColor(this.tint).onClick(() => this.skip(''))
        }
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
            if (this.status.newer && this.ignored !== this.status.version) {
              Button('忽略此版本').height(44).backgroundColor(Color.Transparent)
                .fontColor(this.tint).onClick(() => this.skip(this.status?.version ?? ''))
            }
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
