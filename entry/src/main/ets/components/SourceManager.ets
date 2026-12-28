import { InkDialog } from './InkDialog';
import { InkIcon } from './InkIcon';
import { InkTool, InkRow } from './InkControls';
import { InkTheme } from '../data/InkTheme';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { SourceCatalog, SourceTransfer, SourceCheck, RuleSettings } from '../data/SourceCatalog';
import { SourceHealth } from '../data/SourceHealth';
import { OnlineSource } from '../data/SourceModel';
import { SourceMeta } from '../data/SourceProtocol';

@Component
export struct SourceManager {
  onClose: () => void = () => {};
  @State private sources: OnlineSource[] = [];
  @State private preferences: RuleSettings = new RuleSettings();
  @State private found: SourceCheck = new SourceCheck();
  @State private status: Record<string, string> = {};
  @State private action: string = '';
  @State private message: string = '';
  @State private completed: number = 0;
  @State private filter: string = '';
  @State private showAll: boolean = false;
  @StorageLink('readerTint') private tint: number = 0;
  @State private failed: boolean = false;
  private back(): void {
    if (this.showAll) {
      this.filter = '';
      this.showAll = false;
    } else this.onClose();
  }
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
    this.failed = false;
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
      this.failed = !token.cancelled;
      if (this.active) this.message = token.cancelled ? '已取消，保留已完成的结果' : String(e.message);
    } finally {
      this.token = undefined;
      if (this.active) { this.action = ''; this.reload(); }
    }
  }

  private reset(builtin: boolean): void {
    InkDialog.show(this.getUIContext(),{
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

  private statusTitle(): string {
    if (this.action) return this.message;
    if (this.failed) return '操作未完成';
    if (this.found.pending.length) return this.found.pending.length + ' 项规则可更新';
    if (this.found.incompatible.length) return '有规则需要新版应用';
    if (this.found.revision && this.found.message) return '书源规则已是最新';
    return this.notice || (this.preferences.checked ? '已检查书源规则' : '尚未检查更新');
  }

  private statusDetail(): string {
    const count = '已安装 ' + this.sources.length + ' 个书源';
    if (!this.preferences.checked) return count;
    const d = new Date(this.preferences.checked);
    return count + '\n上次检查 ' + (d.getMonth() + 1) + '月' + d.getDate() + '日 ' +
      String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
  }

  private version(src: OnlineSource): string {
    if (src.id === 'fanqie') return '随应用更新';
    const remote = this.found.index.novels.find((item: SourceMeta): boolean => item.id === src.id);
    return (src.historic ? '旧书兼容   ·   ' : '') + '本地 v' + src.version +
      (remote ? '   ·   仓库 v' + remote.version : '') + (src.mayRequireVerification ? ' · 可能需验证' : '');
  }

  @Styles
  private card() {
    .width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(18).clip(true)
    .border({ width: 0.65, radius: 18, color: $r('app.color.ui_border') })
  }

  @Builder
  private sectionTitle(label: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Bold).fontColor(InkTheme.accent(this.tint))
      .width('100%').padding({ left: 4, top: 18, bottom: 9 })
  }

  @Builder
  private toggle(title: string, note: string, key: string) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(title).fontSize(16).fontColor($r('app.color.ui_text_primary'))
        Text(note).fontSize(13).lineHeight(19).fontColor($r('app.color.ui_text_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({ type: ToggleType.Switch, isOn: key === 'check' ? this.preferences.checkDaily :
        key === 'update' ? this.preferences.installDaily : this.preferences.retestDaily })
        .accessibilityText(title).selectedColor(InkTheme.fill(this.tint))
        .onChange((v: boolean): void => this.configure(key,v))
    }.width('100%').padding({ left: 14, right: 14, top: 12, bottom: 12 }).enabled(!this.action)
  }

  @Builder
  private summary() {
    Column() {
      Row({ space: 12 }) {
        if (this.action) {
          LoadingProgress().width(42).height(42).padding(6).color(InkTheme.accent(this.tint))
        } else {
          Stack() {
            InkIcon({ symbol: this.found.pending.length ? 17 : this.found.revision && !this.failed ? 23 : 26,
              side: 22, tint: InkTheme.accent(this.tint) })
          }.width(42).height(42).borderRadius(15).backgroundColor(InkTheme.soft(this.tint))
        }
        Column({ space: 4 }) {
          Text(this.statusTitle()).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          Text(this.statusDetail()).fontSize(13).lineHeight(19).fontColor($r('app.color.ui_text_muted'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')
      if (!this.action && this.message) {
        Text(this.message).fontSize(14).margin({ top: 12 }).width('100%')
          .fontColor(this.failed ? $r('app.color.ui_text_error') : $r('app.color.ui_text_muted'))
      }
      Row({ space: 8 }) {
        Button(this.action ? '取消' : '检查更新', { type: ButtonType.Normal }).layoutWeight(1).height(48)
          .fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14)
          .backgroundColor(this.found.pending.length ? InkTheme.soft(this.tint) : InkTheme.fill(this.tint))
          .fontColor(this.found.pending.length ? InkTheme.accent(this.tint) : Color.White)
          .onClick(() => { if (this.action) this.token?.cancel(); else this.run('check'); })
        if (this.found.pending.length && !this.action) {
          Button('全部更新', { type: ButtonType.Normal }).layoutWeight(1).height(48)
            .fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14)
            .backgroundColor(InkTheme.fill(this.tint)).fontColor(Color.White)
            .onClick(() => this.run('install'))
        }
      }.width('100%').margin({ top: 16 })
    }.padding({ top: 18, left: 16, right: 16, bottom: 16 }).width('100%')
      .backgroundColor($r('app.color.ui_surface')).borderRadius(22)
      .border({ width: 0.65, radius: 22, color: $r('app.color.ui_border') })
  }

  @Builder
  private settings() {
    Scroll() {
      Column() {
        this.summary()
        if (this.found.pending.length) {
          this.sectionTitle('可用更新')
          Column() {
            ForEach(this.found.pending, (m: SourceMeta) => {
              InkRow({ symbol: 17, label: m.name, detail: '仓库 v' + m.version,
                run: () => { this.run('install', m.id); } })
            }, (m: SourceMeta): string => m.id + '-' + m.version)
          }.card().enabled(!this.action)
        }
        if (this.found.incompatible.length) {
          this.sectionTitle('需升级应用')
          Text(this.found.incompatible.join('、')).fontSize(15).fontColor($r('app.color.ui_text_muted'))
            .padding(14).card()
        }
        this.sectionTitle('更新设置')
        Column() {
          InkRow({ symbol: 0, label: '全部书源', detail: '检测站点可用性，查看本地版本和仓库版本',
            run: () => { this.showAll = true; } })
          this.toggle('自动检查','启动时检查，成功后 24 小时内不重复检查','check')
          Divider().color($r('app.color.ui_border')).strokeWidth(0.65)
          this.toggle('自动更新','自动检查时安装已通过签名和兼容性检查的书源规则','update')
          Divider().color($r('app.color.ui_border')).strokeWidth(0.65)
          this.toggle('自动复查站点','使用应用时检查站点首页，每站至少间隔 24 小时，不发送搜索词或登录信息。','test')
        }.card()
        this.sectionTitle('规则恢复')
        Column() {
          InkRow({ symbol: 24, label: '回退上次更新', run: () => this.reset(false) })
          InkRow({ symbol: 12, label: '恢复内置规则', last: true, run: () => this.reset(true) })
        }.card().enabled(!this.action)
        Text('规则来自 Zeroria-Sources，验证签名后生效。').width('100%').fontSize(13)
          .fontColor($r('app.color.ui_text_muted')).padding({ top: 14, left: 4 })
      }.width('100%').padding({ top: 4, bottom: 36 })
    }.width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.Top)
  }

  @Builder
  private sourceRow(src: OnlineSource) {
    Column() {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(src.name).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          Text(this.version(src)).fontSize(13).fontColor($r('app.color.ui_text_muted'))
          if (this.status[src.id] && this.status[src.id] !== '尚未检测') {
            Text(this.status[src.id]).fontSize(13).fontColor(InkTheme.accent(this.tint))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button(this.pending(src.id) ? '更新' : '复测', { type: ButtonType.Normal }).height(48).fontSize(14)
          .fontWeight(FontWeight.Bold).borderRadius(14).enabled(!this.action)
          .backgroundColor(this.pending(src.id) ? InkTheme.fill(this.tint) : InkTheme.soft(this.tint))
          .fontColor(this.pending(src.id) ? Color.White : InkTheme.accent(this.tint))
          .onClick(() => this.run(this.pending(src.id) ? 'install' : 'test',src.id))
      }.width('100%')
      if (src.comment) {
        Text(src.comment).fontSize(13).lineHeight(19).width('100%')
          .fontColor($r('app.color.ui_text_muted')).margin({ top: 6 })
      }
    }.padding(14).card()
  }

  @Builder
  private allSources() {
    Column({ space: 10 }) {
      Column({ space: 10 }) {
        Row() {
          Text('站点可用性').fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          Button(this.action ? '取消' : '检测全部', { type: ButtonType.Normal }).height(48)
            .fontSize(15).fontWeight(FontWeight.Bold).fontColor(Color.White)
            .backgroundColor(InkTheme.fill(this.tint)).borderRadius(14)
            .onClick(() => { if (this.action) this.token?.cancel(); else this.run('test'); })
        }.width('100%')
        Text(this.message || '首页可达仅代表站点有响应，搜索与阅读需分别验证。')
          .fontSize(13).lineHeight(19).fontColor($r('app.color.ui_text_muted')).width('100%')
      }.padding(14).card()
      TextInput({ placeholder: '按书源名称筛选', text: this.filter }).height(48)
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(InkTheme.accent(this.tint)).backgroundColor($r('app.color.ui_surface')).borderRadius(14)
        .onChange((v: string): void => { this.filter = v; })
      List({ space: 9 }) {
        ForEach(this.sources.filter((s: OnlineSource): boolean => !this.filter.trim() ||
          s.name.includes(this.filter.trim()) || s.id.includes(this.filter.trim().toLowerCase())), (src: OnlineSource) => {
          ListItem() { this.sourceRow(src) }
        }, (s: OnlineSource): string => s.id + '-' + s.version + '-' + this.status[s.id] + '-' + this.pending(s.id))
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    }.width('100%').layoutWeight(1)
      .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
        .animation({ duration: 190, curve: Curve.EaseOut }))
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        InkTool({ symbol: 10, label: '返回', run: () => this.back() })
        Text(this.showAll ? '全部书源' : '小说书源更新').fontSize(22).fontFamily('serif')
          .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      }.padding({ top: 24, bottom: 10 }).width('100%')
      if (this.showAll) { this.allSources() }
      else { this.settings() }
    }.width('100%').height('100%').padding({ left: 18, right: 18 })
      .backgroundColor($r('app.color.ui_background'))
  }
}
