import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { SourceCatalog, SourceTransfer, SourceCheck, RuleSettings } from '../data/SourceCatalog';
import { SourceHealth } from '../data/SourceHealth';
import { OnlineSource } from '../data/SourceModel';
import { SourceMeta } from '../data/SourceProtocol';

@Component
export struct SourceManager {
  @State private sources: OnlineSource[] = [];
  @State private preferences: RuleSettings = new RuleSettings();
  @State private found: SourceCheck = new SourceCheck();
  @State private status: Record<string, string> = {};
  @State private action: string = '';
  @State private message: string = '';
  @State private completed: number = 0;
  @State private filter: string = '';
  @State private options: boolean = false;
  @StorageLink('novelRuleNotice') private notice: string = '';
  private catalogue?: SourceCatalog;
  private health?: SourceHealth;
  private token?: SourceTransfer;
  private active: boolean = true;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.catalogue = new SourceCatalog(context);
    this.health = new SourceHealth(context);
    this.reload();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.token?.cancel();
  }

  private reload(): void {
    if (!this.catalogue || !this.health) return;
    this.preferences = this.catalogue.settings();
    this.sources = this.catalogue.list();
    this.status = this.health.summaries(this.sources);
  }

  private configure(key: string, selected: boolean): void {
    if (!this.catalogue) return;
    const settings = this.catalogue.settings();
    if (key === 'check') {
      settings.checkDaily = selected;
      if (!selected) settings.installDaily = false;
    } else if (key === 'update') {
      settings.installDaily = selected;
      if (selected) settings.checkDaily = true;
    } else settings.retestDaily = selected;
    try {
      this.catalogue.configure(settings);
      if (!selected) SourceHealth.pause();
      this.preferences = settings;
    } catch (_) { this.message = '设置未保存，请检查剩余空间'; }
  }

  private pending(id: string): boolean {
    return this.found.pending.some((m: SourceMeta): boolean => m.id === id);
  }

  private async run(action: string, id: string = ''): Promise<void> {
    if (!this.catalogue || !this.health || this.action) return;
    SourceHealth.pause();
    const token = new SourceTransfer();
    this.token = token;
    this.action = action;
    this.completed = 0;
    try {
      if (action === 'check') {
        this.message = '正在核对目录签名…';
        this.found = await this.catalogue.check(token);
        this.message = this.found.message;
      } else if (action === 'install') {
        this.message = '正在下载并核对规则…';
        const ids = id ? [id] : this.found.pending.map((m: SourceMeta): string => m.id);
        const count = await this.catalogue.install(this.found,ids,token);
        this.found = this.catalogue.inspect(new util.TextEncoder().encodeInto(this.found.receipt.index),this.found.receipt.signature);
        this.message = '已更新 ' + count + ' 个书源。进行中的任务保持原规则';
      } else {
        const selected = this.sources.filter((s: OnlineSource): boolean => (id ? s.id === id : s.enabled !== false));
        this.message = '正在检测首页…';
        await this.health.test(selected,token,(key: string, result: string, count: number): void => {
          if (!this.active) return;
          this.status[key] = result;
          this.completed = count;
          this.message = '已检查 ' + count + ' / ' + selected.length + ' · ' + result;
        });
        this.message = selected.length === 1 ? this.status[id] : '已检查 ' + this.completed + ' 个首页';
      }
    } catch (e) {
      if (this.active) this.message = token.cancelled ? '已取消，保留已完成的结果' : String(e.message);
    } finally {
      this.token = undefined;
      if (this.active) { this.action = ''; this.reload(); }
    }
  }

  private reset(builtin: boolean): void {
    this.getUIContext().showAlertDialog({
      title: builtin ? '恢复内置书源？' : '回退到上一套规则？',
      message: '仅切换可用于新任务的规则，保留书架、阅读记录和书源勾选。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '切换', action: (): void => {
        try {
          this.catalogue?.reset(builtin);
          this.found = new SourceCheck();
          this.reload();
          this.message = builtin ? '已恢复内置规则' : '已回退到上一套规则';
        } catch (e) { this.message = String(e.message); }
      } }
    });
  }

  @Builder
  private toggle(title: string, key: string, checked: boolean) {
    Row({ space: 8 }) {
      Text(title).fontSize(14).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: checked }).onChange((v: boolean): void => this.configure(key,v))
    }.width('100%')
  }

  @Builder
  private sourceRow(src: OnlineSource) {
    Row({ space: 8 }) {
      Column({ space: 4 }) {
        Text(src.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
        Text((src.historic ? '旧书兼容' : src.id === 'fanqie' ? '内置适配器' : '规则 ' + src.version + ' · API ' + src.api)
          + (src.mayRequireVerification ? ' · 可能需要验证' : ''))
          .fontSize(12).fontColor($r('app.color.ui_text_muted'))
        if (this.status[src.id] !== '尚未检测') {
          Text(this.status[src.id]).fontSize(12).fontColor($r('app.color.ui_text_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.pending(src.id)) {
        Button('更新').fontSize(13).height(34).enabled(!this.action).onClick(() => this.run('install',src.id))
      } else {
        Button('复测').fontSize(13).height(34).enabled(!this.action).backgroundColor($r('app.color.ui_surface_button'))
          .fontColor($r('sys.color.brand')).onClick(() => this.run('test',src.id))
      }
    }.padding(14).width('100%').borderRadius(16).backgroundColor($r('app.color.ui_surface'))
  }

  build() {
    Column({ space: 12 }) {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          if (this.action) {
            LoadingProgress().width(22).height(22)
            Blank()
            Button('取消').height(36).fontSize(14).onClick(() => this.token?.cancel())
          } else {
            Button(this.found.pending.length ? '全部更新' : '检查更新').layoutWeight(1).height(38).fontSize(14)
              .onClick(() => this.run(this.found.pending.length ? 'install' : 'check'))
            Button('检测首页').layoutWeight(1).height(38).fontSize(14).backgroundColor($r('app.color.ui_surface_button'))
              .fontColor($r('sys.color.brand')).onClick(() => this.run('test'))
            Text(this.options ? '收起' : '设置').fontSize(14).fontColor($r('sys.color.brand'))
              .padding(6).onClick(() => { this.options = !this.options; })
          }
        }.width('100%')
        Text(this.message || this.notice || '共 ' + this.sources.length + ' 个来源。首页可达仅代表站点有响应，搜索与阅读需分别验证。')
          .fontSize(13).fontColor($r('app.color.ui_text_secondary')).width('100%')
      }.padding({ top: 8, bottom: 2 })
      List({ space: 9 }) {
        if (this.options) {
          ListItem() {
            Column({ space: 8 }) {
              this.toggle('每天检查一次签名目录','check',this.preferences.checkDaily)
              this.toggle('自动安装兼容规则','update',this.preferences.installDaily)
              this.toggle('在前台自动复查首页','test',this.preferences.retestDaily)
              Text('更新只访问 GitHub。自动复查会连接各个站点，同一来源至少间隔 24 小时。')
                .fontSize(12).fontColor($r('app.color.ui_text_muted'))
              Row({ space: 8 }) {
                Button('回退上次').layoutWeight(1).fontSize(14).enabled(!this.action).onClick(() => this.reset(false))
                Button('恢复内置').layoutWeight(1).fontSize(14).enabled(!this.action).onClick(() => this.reset(true))
              }
            }.padding(14).borderRadius(16).backgroundColor($r('app.color.ui_surface'))
          }
        }
        ListItem() {
          TextInput({ placeholder: '按书源名称筛选', text: this.filter }).height(42)
            .onChange((v: string): void => { this.filter = v; })
        }
        ForEach(this.found.pending.filter((m: SourceMeta): boolean => !this.sources.some((s: OnlineSource): boolean => s.id === m.id)),
          (m: SourceMeta) => {
            ListItem() {
              Button('添加新源 · ' + m.name).width('100%').enabled(!this.action).onClick(() => this.run('install',m.id))
            }
          }, (m: SourceMeta): string => m.id)
        ForEach(this.sources.filter((s: OnlineSource): boolean => !this.filter.trim() ||
          s.name.includes(this.filter.trim()) || s.id.includes(this.filter.trim().toLowerCase())), (src: OnlineSource) => {
          ListItem() { this.sourceRow(src) }
        }, (s: OnlineSource): string => s.id + '-' + s.version + '-' + this.status[s.id] + '-' + this.pending(s.id))
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    }.width('100%')
  }
}
