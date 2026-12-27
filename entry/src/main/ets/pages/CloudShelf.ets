import { common } from '@kit.AbilityKit';
import { BookRecord, WebDavConfig } from '../model/Models';
import { CloudAction, CloudJob, CloudSession, CloudView } from '../data/CloudSession';
import { CloudBook, CloudDevice, CloudEvent } from '../data/CloudLedger';
import { CloudDisplay, CloudOption, CloudRow } from '../data/CloudDisplay';
import { WebDavSyncService } from '../data/WebDavSyncService';

@Entry
@Component
struct CloudShelf {
  @StorageLink('readerTint') private tint: number = 0;
  @State private view: CloudView = new CloudView();
  @State private page: string = 'cloud';
  @State private stack: string[] = [];
  @State private query: string = '';
  @State private picked: string[] = [];
  @State private letter: string = '';
  @State private notice: string = '';
  @State private busy: boolean = false;
  @State private ready: boolean = false;
  @State private limit: number = 50;
  @State private bookId: string = '';
  @State private deviceId: string = '';
  @State private deviceName: string = '';
  @State private options: Record<string,boolean> = {};
  @State private privacy: Record<string,boolean> = {};
  @State private surfaceWidth: number = 360;
  @State private generation: number = 0;
  private rowKey: string = '';
  private visibleRows: CloudRow[] = [];
  private scroller: Scroller = new Scroller();
  private session?: CloudSession;
  private live: boolean = true;
  private config: WebDavConfig = new WebDavConfig();

  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }
  private accent(): ResourceColor {
    const palette: ResourceColor[] = [$r('app.color.ui_accent'),'#64748B','#2972C6','#7952BA','#C04F75','#B85C37'];
    return palette[this.tint] || palette[0];
  }
  private title(): string {
    const titles: Record<string,string> = {'cloud':'云端书架','local':'本机书架','devices':'同步设备','more':'管理',
      'device':'设备设置','detail':'书籍同步','history':'版本历史','trash':'回收站','legacy':'迁移旧书','queue':'待传任务',
      'conflict':'待处理冲突','assign':'分配书单','fields':'单书设置'};
    return titles[this.page] || '云端书架';
  }

  aboutToAppear(): void {
    try {
      this.config = new WebDavSyncService(this.context()).loadConfig();
      this.view = new CloudSession(this.context(),this.config).offline();
      this.perform(new CloudAction('refresh'));
    } catch (_) { this.letter = '请返回检查 WebDAV 配置与本机凭据'; }
  }
  aboutToDisappear(): void {
    this.live = false;
    this.session?.cancel();
  }
  onBackPress(): boolean {
    if (this.busy) { this.session?.cancel(); this.notice = '正在安全停止'; return true; }
    if (this.picked.length) { this.picked = []; return true; }
    if (this.stack.length) { this.back(); return true; }
    return false;
  }
  private back(): void {
    if (this.busy) { this.session?.cancel(); return; }
    if (!this.stack.length) { this.getUIContext().getRouter().back(); return; }
    const last = this.stack[this.stack.length-1];
    this.stack = this.stack.slice(0,-1);
    this.switchTo(last);
    if (last === 'device') this.editDevice(this.deviceId,false);
  }
  private switchTo(to: string): void {
    this.query = '';
    this.picked = [];
    this.limit = 50;
    this.page = to;
    this.letter = '';
    this.scroller.scrollEdge(Edge.Top);
  }
  private open(to: string): void {
    if (this.busy || this.page === to) return;
    if (['cloud','local','devices','more'].includes(to)) {
      this.stack = [];
      this.bookId = '';
      this.deviceId = this.view.me;
    } else this.stack = this.stack.concat([this.page]);
    this.switchTo(to);
    if (to === 'legacy') this.perform(new CloudAction('preview'));
  }
  private device(): CloudDevice | undefined { return this.view.ledger.devices.get(this.deviceId || this.view.me); }
  private current(): CloudBook | undefined { return this.view.ledger.books.get(this.bookId); }
  private local(): BookRecord | undefined { return this.view.local.find((b: BookRecord): boolean => b.syncId === this.bookId); }
  private rows(): CloudRow[] {
    const key = JSON.stringify([this.generation.toString(),this.deviceId,this.page,this.query]);
    if (this.rowKey !== key) {
      this.visibleRows = CloudDisplay.rows(this.view,this.page,this.query,this.page === 'assign' ? this.device() : this.view.device());
      this.rowKey = key;
    }
    return this.visibleRows;
  }
  private devices(): CloudDevice[] {
    return Array.from(this.view.ledger.devices.values()).sort((a: CloudDevice,b: CloudDevice): number =>
      Number(b.id === this.view.me)-Number(a.id === this.view.me) || b.time-a.time);
  }
  private count(kind: string): number {
    if (kind === 'queue') return this.view.state.queued.length;
    if (kind === 'devices') return this.devices().filter((d: CloudDevice): boolean => !d.removed).length;
    let count = 0;
    this.view.ledger.books.forEach((b: CloudBook): void => {
      if (kind === 'trash' ? b.restorable() : !b.trash && (kind !== 'conflict' || this.view.conflicts(b.id).length > 0)) count++;
    });
    return count;
  }

  private confirm(title: string, text: string, label: string, action: () => void): void {
    this.getUIContext().showAlertDialog({title:title,message:text,
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:label,action:action}});
  }

  private async perform(a: CloudAction, after: string = ''): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.letter = '';
    this.notice = ['preview','refresh'].includes(a.op) ? '正在读取目录' : '正在核对书单和文件';
    try {
      const session = new CloudSession(this.context(),this.config);
      this.session = session;
      const result = await session.run(a);
      if (!this.live) return;
      if (a.op === 'cancel') {
        this.view.state = result.state;
      } else {
        this.view = result;
        this.ready = true;
      }
      this.generation++;
      this.picked = [];
      this.notice = result.message;
      if (after && !result.waiting) {
        this.busy = false;
        if (after === 'back') this.back();
        else this.open(after);
      }
      if (!['refresh','preview'].includes(a.op)) this.getUIContext().getPromptAction().showToast({message:result.message});
    } catch (error) {
      if (!this.live) return;
      try { this.view.state = new CloudSession(this.context(),this.config).offline().state; } catch (_) {}
      this.generation++;
      this.notice = '';
      const message = (error as Error).message || '';
      this.letter = /[\u4e00-\u9fa5]/.test(message) && !/https?:|\/data\/|\n|password|token/i.test(message) ?
        message.slice(0,100) : '同步未完成，请检查网络、账号和存储空间';
      if (this.view.state.queued.length && a.op !== 'cancel') this.letter += '。可在待传任务中重试或取消';
      this.scroller.scrollEdge(Edge.Top);
    } finally {
      this.session = undefined;
      if (this.live) this.busy = false;
    }
  }

  private enable(): void {
    this.confirm('启用云端书架','只登记本机，之后自行选书。新版会保留旧清单，旧客户端不会收到新版进度。' +
      '同一账号能读取已同步的标题、目录和标注，设备书单不限制访问权限。建议使用自己的 HTTPS 服务。','启用',() => {
      this.perform(new CloudAction('enable'));
    });
  }

  private editDevice(id: string,open: boolean = true): void {
    this.deviceId = id;
    const d = this.device();
    if (!d) return;
    this.deviceName = d.name;
    this.options = JSON.parse(JSON.stringify(d.options)) as Record<string,boolean>;
    this.privacy = JSON.parse(JSON.stringify(this.view.state.extras.allow)) as Record<string,boolean>;
    if (open) this.open('device');
  }

  private editFields(): void {
    this.deviceId = this.deviceId || this.view.me;
    const d = this.device();
    const b = this.current();
    if (!b || !d) return;
    const inherited = d.overrides.get(b.id);
    const chosen: Record<string,boolean> = {};
    for (const opt of CloudDisplay.options(b.data)) chosen[opt.key] = inherited?.[opt.key] ?? d.options[opt.key];
    this.options = chosen;
    this.open('fields');
  }
  private saveSettings(inherit: boolean = false): void {
    const fields = this.page === 'fields';
    const a = new CloudAction(fields ? 'options' : 'device',fields ? [this.bookId] : []);
    a.target = this.deviceId;
    const empty: Record<string,boolean> = {};
    a.data.options = inherit ? empty : this.options;
    if (!fields) {
      a.data.name = this.deviceName.trim() || '未命名设备';
      if (a.target === this.view.me) a.allow = this.privacy;
    }
    const added = Object.keys(a.allow).filter((k: string): boolean => a.allow[k] && !this.view.state.extras.allow[k]);
    if (added.length) {
      const items = CloudDisplay.PRIVATE.filter((o: CloudOption): boolean => added.includes(o.key)).map((o: CloudOption): string => o.label);
      this.confirm('允许同步个人内容','开启' + items.join('、') + '。同一 WebDAV 账号的设备可读取上传的数据。关闭开关会停止后续同步，已上传的数据仍会保留。','允许',() => this.perform(a,'back'));
    } else this.perform(a,'back');
  }

  private pick(row: CloudRow): void {
    if (!this.view.state.enabled || this.busy) return;
    this.picked = this.picked.includes(row.key) ? this.picked.filter((id: string): boolean => id !== row.key) : this.picked.concat([row.key]);
  }
  private selectBook(row: CloudRow): void {
    if (this.busy) return;
    if (this.page === 'trash') {
      if (!this.view.state.enabled) return;
      const action = new CloudAction('restore',[row.id]);
      action.version = this.view.ledger.books.get(row.id)?.trash?.id || '';
      this.confirm('恢复到云端','《' + row.title + '》会回到云端书架，需要重新分配给设备。','恢复',() => this.perform(action));
    } else if (this.page === 'legacy' || this.page === 'local' || this.page === 'assign' || this.picked.length) this.pick(row);
    else {
      this.bookId = row.id;
      this.deviceId = this.view.me;
      this.open('detail');
    }
  }

  private transfer(op: string,mode: string,ids: string[]): void {
    const action = new CloudAction(op,ids,mode);
    if (this.page === 'assign') action.target = this.deviceId;
    if (op === 'upload') {
      const images = CloudDisplay.rows(this.view,'local','').some((r: CloudRow): boolean => r.images && ids.includes(r.key));
      const text = mode === 'sync' ? '上传并加入本机持续同步。' : '上传一次，并停止本机对这些书的持续同步。';
      action.images = images;
      this.confirm('上传 ' + ids.length + ' 本',text + (images ? '所选本地漫画的图片或 EPUB 原件也将上传到此账号，请确认你有权保存。' :
        '公开在线漫画只传目录和选中的阅读数据。'),images ? '允许上传图片' : '确认上传',() => this.perform(action,'cloud'));
    } else if (op === 'migrate') {
      action.stamp = this.view.legacy.stamp();
      this.confirm('迁移 ' + ids.length + ' 本','只将选中书籍加入云端书架，保留旧文件。相同标题的不同版本可以并存。','迁移',() => this.perform(action,'cloud'));
    } else if (op === 'select') {
      const d = this.view.ledger.devices.get(action.target || this.view.me);
      this.confirm(mode === 'sync' ? '加入持续同步' : '停止持续同步',
        (d?.name || '本机') + ' · ' + ids.length + ' 本。' + (mode === 'sync' ?
          '按设备及单书设置传输选中内容，正文可能占用存储空间。' : '两端副本都会保留。'), '确认',() => this.perform(action));
    } else this.perform(action);
  }

  private deviceCommand(op: string): void {
    const a = new CloudAction('device');
    const device = this.device();
    if (!device) return;
    a.target = device.id;
    if (op === 'pause') a.data.paused = !device.paused;
    else a.data.removed = !device.removed;
    const label = op === 'pause' ? device.paused ? '恢复同步' : '暂停同步' : device.removed ? '恢复设备' : '移除设备';
    this.confirm(label,device.name + ' 的书单会保留。此操作不会删除已下载的文件，也不会撤销 WebDAV 账号的访问权限。',label,() => this.perform(a,'back'));
  }
  private bookCommand(op: string,mode: string = '',version: string = ''): void {
    const book = this.current();
    if (!book) return;
    const a = new CloudAction(op,[book.id],mode);
    a.stamp = CloudView.token(book);
    a.version = version;
    const label = op === 'removeLocal' ? '移除本机副本' : op === 'trash' ?
      mode === 'all' ? '从全部设备移除' : '移出云端' : op === 'resolve' ?
        mode === 'cloud' ? '采用云端版本' : '采用本机版本' : '恢复历史版本';
    let description = '只移除已验证可恢复的同步副本，保留云端版本和本机恢复点。';
    if (op === 'trash') description = (mode === 'all' ? '也请求其他设备移除未修改、可恢复的同步副本。' :
      '保留每台设备上的本机副本。') + '云端书籍将移入 30 天回收站，所有设备停止同步这本书。';
    if (op === 'resolve') {
      const content = this.view.conflicts(book.id).includes('content');
      description = content ? '仅选择正文版本，笔记和书签将按设置独立合并。保留本机恢复点和云端历史。' : '将所选阅读位置同步给订阅本书的设备。';
      a.images = !!(mode === 'local' && content && (book.data.archive || book.data.fileType === 'epub-comic'));
      if (a.images) description += '将上传本机漫画图片，请确认已获授权。';
    }
    if (op === 'revert') description = '把这个时间点的正文、进度和标注保存为新的云端版本。如需撤销，可再选恢复前的版本。';
    this.confirm(label,'《' + book.data.title + '》\n' + description,a.images ? '允许上传图片' : label,
      () => this.perform(a,op === 'trash' ? 'cloud' : op === 'revert' ? 'back' : ''));
  }
  private setting(key: string,value: boolean,personal: boolean): void {
    const next = JSON.parse(JSON.stringify(personal ? this.privacy : this.options)) as Record<string,boolean>;
    next[key] = value;
    if (personal) this.privacy = next;
    else this.options = next;
  }
  private getSubtitle(b: CloudBook): string {
    const names = this.devices().filter((d: CloudDevice): boolean => !d.removed && d.selected.has(b.id))
      .map((d: CloudDevice): string => d.name || '未命名设备');
    return names.length ? '同步至 ' + names.join('、') : '尚未分配设备';
  }

  @Builder
  private hint(text: string) {
    Text(text).width('100%').fontSize(13).lineHeight(21).fontColor($r('app.color.ui_text_secondary'))
  }
  @Builder
  private label(text: string) {
    Text(text).width('100%').fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      .margin({top:8,bottom:2})
  }
  @Builder
  private button(text: string,go: () => void,primary: boolean = false,danger: boolean = false) {
    Button({type:ButtonType.Capsule}) {
      Text(text).fontSize(15).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
        .fontColor(danger ? $r('app.color.ui_text_error') : primary ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
        .padding({left:12,right:12,top:11,bottom:11})
    }.constraintSize({minHeight:44}).width('100%')
      .backgroundColor(danger ? $r('app.color.ui_surface_error') : primary ? this.accent() : $r('app.color.ui_surface_button'))
      .enabled(!this.busy).onClick(go)
  }
  @Builder
  private small(text: string,go: () => void) {
    Button(text,{type:ButtonType.Capsule}).height(40).fontSize(14).fontWeight(FontWeight.Medium)
      .fontColor(this.accent()).backgroundColor(Color.Transparent).onClick(go)
  }
  @Builder
  private entry(name: string,desc: string,go: () => void) {
    Row({space:12}) {
      Column({space:4}) {
        Text(name).fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
        if (desc) { this.hint(desc) }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([$r('app.color.ui_text_muted')])
    }.width('100%').padding(16).borderRadius(18).backgroundColor($r('app.color.ui_surface'))
      .enabled(!this.busy).onClick(go)
  }
  @Builder
  private toggle(o: CloudOption,personal: boolean = false) {
    Row({space:12}) {
      Column({space:4}) {
        Text(o.label).fontSize(15).fontColor($r('app.color.ui_text_primary'))
        if (o.hint) { this.hint(o.hint) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type:ToggleType.Switch,isOn:!!(personal ? this.privacy[o.key] : this.options[o.key])})
        .selectedColor(this.accent()).accessibilityText(o.label).enabled(!this.busy)
        .onChange((on: boolean): void => this.setting(o.key,on,personal))
    }.width('100%').constraintSize({minHeight:52}).padding({left:16,right:12,top:8,bottom:8})
      .borderRadius(16).backgroundColor($r('app.color.ui_surface'))
  }
  @Builder
  private heading() {
    Row({space:4}) {
      Button({type:ButtonType.Circle}) {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([$r('app.color.ui_text_primary')])
      }.width(42).height(42).backgroundColor($r('app.color.ui_surface')).accessibilityText('返回').onClick(() => this.back())
      Text(this.title()).fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        .layoutWeight(1).textAlign(TextAlign.Center).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
      if (this.busy) {
        this.small('停止',() => { this.session?.cancel(); this.notice = '正在安全停止'; })
      } else if (this.page === 'device' || this.page === 'fields') {
        this.small('保存',() => this.saveSettings())
      } else {
        this.small('刷新',() => this.perform(new CloudAction(this.page === 'legacy' ? 'preview' : 'refresh')))
      }
    }.width('100%').padding({left:16,right:8,top:4,bottom:8})
    if (!this.stack.length) {
      Row({space:3}) {
        ForEach(['cloud','local','devices','more'],(key: string,i: number) => {
          Text(['云端','本机','设备','管理'][i]).fontSize(14).fontWeight(key === this.page ? FontWeight.Bold : FontWeight.Medium)
            .layoutWeight(1).textAlign(TextAlign.Center).fontColor(key === this.page ? this.accent() : $r('app.color.ui_text_secondary'))
            .padding({top:10,bottom:10}).borderRadius(16)
            .backgroundColor(key === this.page ? $r('app.color.ui_surface') : Color.Transparent)
            .onClick(() => this.open(key))
        },(key: string): string => key)
      }.padding(4).margin({left:16,right:16,bottom:8}).backgroundColor($r('app.color.ui_surface_button')).borderRadius(21)
    }
    if (this.busy) {
      Progress({value:0,total:100,type:ProgressType.Linear}).color(this.accent()).style({enableScanEffect:true}).width('94%')
    }
  }

  @Builder
  private status() {
    if (this.letter || this.busy || this.notice && !['device','fields'].includes(this.page)) {
      Row({space:10}) {
        if (this.busy) { LoadingProgress().width(20).height(20).color(this.accent()) }
        Text(this.letter || this.notice).fontSize(13).fontColor(this.letter ?
          $r('app.color.ui_text_error') : $r('app.color.ui_text_secondary')).lineHeight(20).layoutWeight(1)
      }.padding(12).backgroundColor(this.letter ? $r('app.color.ui_surface_error') : $r('app.color.ui_surface_subtle'))
        .width('100%').borderRadius(16)
    }
    if (!this.view.state.enabled && this.ready && !this.stack.length) {
      Column({space:12}) {
        this.label('选择需要的书')
        this.hint('先看云端内容，再决定是否启用。新设备的同步书单默认是空的，未选中的书会留在原处。')
        this.button('在本机启用',() => this.enable(),true)
      }.padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.ui_surface'))
    }
    if (this.view.state.queued.length && this.page !== 'queue') {
      this.entry('待传任务 · ' + this.view.state.queued.length,'查看或取消等待中的传输',() => this.open('queue'))
    }
  }

  @Builder
  private row(item: CloudRow) {
    Row({space:12}) {
      if (this.view.state.enabled && ['cloud','local','assign','legacy'].includes(this.page)) {
        Checkbox().select(this.picked.includes(item.key)).selectedColor(this.accent()).accessibilityText('选择' + item.title)
          .onChange((checked: boolean): void => { if (this.picked.includes(item.key) !== checked) this.pick(item); })
      }
      Column({space:6}) {
        Text(item.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
          .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(item.format + ' · ' + item.author).fontSize(13).fontColor($r('app.color.ui_text_secondary'))
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(item.conflict ? '有冲突，点此选择版本' : item.detail).fontSize(12)
          .fontColor(item.conflict ? $r('app.color.ui_text_error') : item.selected ? this.accent() : $r('app.color.ui_text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .onClick(() => this.selectBook(item))
      if (this.page === 'trash' && this.view.state.enabled) { this.small('恢复',() => this.selectBook(item)) }
      else if (this.page === 'cloud' || this.page === 'conflict') {
        Button({type:ButtonType.Circle}) {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([$r('app.color.ui_text_secondary')])
        }.width(40).height(40).backgroundColor(Color.Transparent).accessibilityText('查看详情')
          .onClick(() => { this.bookId = item.id; this.deviceId = this.view.me; this.open('detail'); })
      } else if (this.page === 'assign') {
        this.small('设置',() => { this.bookId = item.id; this.editFields(); })
      }
    }.width('100%').padding({top:14,bottom:14,left:14,right:8}).borderRadius(18)
      .backgroundColor(this.picked.includes(item.key) ? $r('app.color.ui_surface_success') : $r('app.color.ui_surface'))
      .enabled(!this.busy)
  }

  @Builder
  private books() {
    if (this.page === 'cloud' && this.view.state.enabled) {
      Column({space:12}) {
        Row({space:12}) {
          Column({space:6}) {
            Text(this.view.device()?.name || '本机').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
            this.hint((this.view.device()?.removed ? '已移除' : this.view.device()?.paused ? '已暂停' : '持续同步 ' + (this.view.device()?.selected.size ?? 0) + ' 本') +
              ' · ' + CloudDisplay.date(this.view.state.last))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.small('设置',() => this.editDevice(this.view.me))
        }.width('100%')
        this.button('立即同步',() => this.perform(new CloudAction('sync')),true)
      }.padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.ui_surface'))
      if (this.count('conflict')) {
        this.entry('待处理冲突 · ' + this.count('conflict'),'其余内容可继续同步',() => this.open('conflict'))
      }
    } else if (this.page === 'local') {
      this.hint('选择要上传的书。未完成的下载和私人书库仅留在本机，公开在线漫画不上传图片。')
    } else if (this.page === 'assign') {
      this.label(this.device()?.name || '选择设备')
      this.hint('选书后可以加入或移出该设备的书单。点设置可单独调整每本书的同步内容。')
    } else if (this.page === 'legacy') {
      this.hint('仅迁移选中的书籍，旧清单保留。已跳过 ' + this.view.legacy.skipped + ' 条已迁移、已删除或不可用的记录。')
    } else if (this.page === 'trash') {
      this.hint('移出云端后保留 30 天，恢复后请重新为设备分配书籍。')
    }
    if (this.ready || this.page === 'local' && this.view.state.enabled) {
      TextInput({text:this.query,placeholder:'筛选书名、作者或格式'}).height(46)
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent())
        .backgroundColor($r('app.color.ui_surface')).borderRadius(16)
        .onChange((word: string): void => { this.query = word; this.limit = 50; })
      Row() {
        Text(this.rows().length + ' 本').fontSize(14).fontColor($r('app.color.ui_text_secondary'))
        Blank()
        if (this.view.state.enabled && this.rows().length && ['cloud','local','assign','legacy'].includes(this.page)) {
          if (this.picked.length) { this.small('取消选择',() => { this.picked = []; }) }
          this.small('选中当前列表',() => { this.picked = this.rows().slice(0,this.limit).map((r: CloudRow): string => r.key); })
        }
      }.width('100%').constraintSize({minHeight:32})
      if (!this.rows().length && !this.busy) {
        Column({space:14}) {
          Text(this.query ? '没有匹配的书籍' : this.page === 'cloud' ? '云端还没有书' :
            this.page === 'trash' ? '回收站是空的' : this.page === 'legacy' ? '没有可迁移的旧书' : '暂无项目')
            .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_secondary'))
          if (this.page === 'cloud' && !this.query && this.view.state.enabled) {
            this.button('从本机选书',() => this.open('local'))
            this.small('查看旧版清单',() => this.open('legacy'))
          }
        }.padding(24).width('100%').borderRadius(20).backgroundColor($r('app.color.ui_surface'))
      }
      ForEach(this.rows().slice(0,this.limit),(r: CloudRow) => {
        this.row(r)
      },(r: CloudRow): string => this.page + '-' + r.key + '-' + this.generation)
      if (this.rows().length > this.limit) { this.button('再显示 50 本',() => { this.limit += 50; }) }
    }
  }

  @Builder
  private selection() {
    if (this.picked.length) {
      Column({space:6}) {
        Row() {
          Text('已选 ' + this.picked.length + ' 本').fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
          Blank()
          this.small('取消',() => { this.picked = []; })
        }.width('100%')
        if (this.page === 'legacy') { this.button('迁移到云端',() => this.transfer('migrate','',this.picked),true) }
        else {
          Row({space:10}) {
            Column() {
              if (this.page === 'local') { this.button('只上传一次',() => this.transfer('upload','once',this.picked)) }
              else if (this.page === 'assign') { this.button('停止同步',() => this.transfer('select','stop',this.picked)) }
              else { this.button('下载副本',() => this.transfer('download','',this.picked)) }
            }.layoutWeight(1)
            Column() {
              this.button(this.page === 'local' ? '上传并同步' : '持续同步',() =>
                this.transfer(this.page === 'local' ? 'upload' : 'select','sync',this.picked),true)
            }.layoutWeight(1)
          }.width('100%')
          if (this.page === 'cloud') {
            this.small('停止所选书籍的持续同步',() => this.transfer('select','stop',this.picked))
          }
        }
      }.padding({left:20,right:20,top:4,bottom:12}).width('100%').backgroundColor($r('app.color.ui_surface_overlay'))
    }
  }


  @Builder
  private details(b: CloudBook) {
    Column({space:8}) {
      this.label(b.data.title || '书籍详情')
      this.hint((b.data.author || '未知作者') + ' · ' + CloudDisplay.type(b.data))
      this.hint(this.getSubtitle(b))
      this.hint('云端进度  ' + CloudDisplay.position(b.data.progress,!!b.data.archive))
      if (this.local()) {
        this.hint('本机进度  ' + (b.data.archive ? '第 ' + ((this.local()?.currentChapterIndex ?? 0)+1) + ' 页' :
          '第 ' + ((this.local()?.currentChapterIndex ?? 0)+1) + ' 章 · 第 ' + ((this.local()?.currentPageIndex ?? 0)+1) + ' 页' +
          (this.local()?.position?.offset ? ' · 位置 ' + this.local()?.position?.offset : '')))
      }
      if (b.data.size) { this.hint('正文 ' + (b.data.size / 1048576).toFixed(2) + ' MiB') }
      if (b.data.content?.publicComic) { this.hint('公开在线漫画只同步目录和阅读记录。打开时仍需访问原站。') }
    }.padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.ui_surface'))
    if (this.view.state.enabled && !b.trash) {
      if (this.view.conflicts(b.id).length && this.local()) {
        this.label('选择要保留的版本')
        this.hint('其他字段会独立合并。选择后将追加一条记录，其他设备在下次同步时读取。')
        this.button('保留本机版本',() => this.bookCommand('resolve','local'))
        if (this.view.conflicts(b.id).includes('content')) {
          this.button('采用云端正文',() => this.bookCommand('resolve','cloud'))
        } else {
          ForEach(b.heads,(h: CloudEvent) => {
            this.button((this.view.ledger.devices.get(h.device)?.name || '云端') + ' · ' +
              CloudDisplay.position(h.data.progress,!!b.data.archive),() => this.bookCommand('resolve','cloud',h.id))
          },(h: CloudEvent): string => h.id)
        }
      }
      this.label('本机同步')
      if (!this.local()) { this.button('下载副本',() => this.transfer('download','',[b.id]),true) }
      this.button(this.view.device()?.selected.has(b.id) ? '停止同步，保留两端副本' : '加入持续同步',
        () => this.transfer('select',this.view.device()?.selected.has(b.id) ? 'stop' : 'sync',[b.id]),!this.view.device()?.selected.has(b.id))
      this.entry('单书设置',this.device()?.overrides.has(b.id) ? '使用自定义同步内容' : '跟随本机默认设置',() => this.editFields())
      this.entry('版本历史','查看过去的正文、进度和标注',() => this.open('history'))
      this.label('移除')
      if (this.local()) { this.button('仅移除本机同步副本',() => this.bookCommand('removeLocal')) }
      this.button('移出云端，保留本机',() => this.bookCommand('trash','cloud'),false,true)
      this.button('从全部设备移除',() => this.bookCommand('trash','all'),false,true)
    }
  }

  @Builder
  private settings(device: CloudDevice) {
    if (this.page === 'fields' && this.current()) {
      this.label(this.current()?.data.title || '单书设置')
      this.hint('以下设置只作用于 ' + device.name + ' 上的这本书。手动首次下载或上传会包含正文。')
      ForEach(CloudDisplay.options(this.current()!.data),(option: CloudOption) => {
        this.toggle(option)
      },(o: CloudOption): string => o.key)
      this.button('保存单书设置',() => this.saveSettings(),true)
      this.button('恢复跟随设备',() => this.saveSettings(true))
    } else {
      if (device.removed) {
        this.hint('这台设备已移除，不会自动同步。')
        this.button('恢复设备',() => this.deviceCommand('remove'))
      } else {
        this.entry('分配书单',device.selected.size + ' 本 · 按书选择同步内容',() => this.open('assign'))
        this.label('设备名称')
        TextInput({text:this.deviceName,placeholder:'给设备起一个易认的名字'}).height(46)
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent())
          .backgroundColor($r('app.color.ui_surface')).maxLength(40).onChange((v: string): void => { this.deviceName = v; })
        this.label('同步条件')
        this.toggle(new CloudOption('auto','前台自动同步','进入书架后合并近期变动，后台不持续运行'))
        this.toggle(new CloudOption('wifi','仅在 Wi-Fi 下传输正文','目录和进度仍可能使用移动网络'))
        this.label('默认同步内容')
        ForEach(CloudDisplay.CONTENT,(o: CloudOption) => { this.toggle(o) },(o: CloudOption): string => o.key)
        this.label('阅读偏好')
        ForEach(CloudDisplay.PREFERENCES,(o: CloudOption) => { this.toggle(o) },(o: CloudOption): string => o.key)
        if (device.id === this.view.me) {
          this.label('仅可在本机授权')
          ForEach(CloudDisplay.PRIVATE,(o: CloudOption) => { this.toggle(o,true) },(o: CloudOption): string => o.key)
        }
        this.button('保存设备设置',() => this.saveSettings(),true)
        this.button(device.paused ? '恢复同步' : '暂停同步',() => this.deviceCommand('pause'))
        this.button('移除设备',() => this.deviceCommand('remove'),false,true)
      }
    }
  }

  @Builder
  private management() {
    if (this.page === 'devices') {
      this.hint('每台设备有自己的书单。分配只决定同步哪些内容，同一账号的设备仍可看到云端清单。')
      ForEach(this.devices(),(d: CloudDevice) => {
        this.entry((d.name || '未命名设备') + (d.id === this.view.me ? ' · 本机' : ''),
          (d.removed ? '已移除' : d.paused ? '已暂停' : d.selected.size + ' 本') + ' · ' + CloudDisplay.date(d.time),
          () => { if (this.view.state.enabled) this.editDevice(d.id); })
      },(d: CloudDevice): string => d.id + ':' + this.generation)
    } else if (this.page === 'queue') {
      if (this.view.state.queued.length) {
        this.hint('断网时保留明确选择的传输，取消只移除等待任务。重试会同时检查本机持续同步书单。')
        this.button('重试同步',() => this.perform(new CloudAction('sync')),true)
        ForEach(this.view.state.queued,(j: CloudJob) => {
          Row({space:8}) {
            Column({space:5}) {
              Text(j.title).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary')).maxLines(2)
              this.hint(j.mode === 'download' ? '下载副本' : j.mode === 'sync' ? '上传并同步' : '只上传一次')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            this.small('取消任务',() => this.perform(new CloudAction('cancel',[j.book])))
          }.width('100%').padding(14).borderRadius(16).backgroundColor($r('app.color.ui_surface'))
        },(j: CloudJob): string => j.book + ':' + this.generation)
      } else { this.hint('所有传输已处理') }
    } else if (this.page === 'history') {
      this.hint('仅显示最近 200 次变更。恢复后会增加一条新记录，可再选择先前的版本撤销。')
      ForEach(CloudDisplay.history(this.view.ledger,this.bookId),(e: CloudEvent) => {
        this.entry(CloudDisplay.groups(e), (this.view.ledger.devices.get(e.device)?.name || '其他设备') + ' · ' +
          CloudDisplay.date(e.time) + (e.data.progress ? '\n' + CloudDisplay.position(e.data.progress) : ''),
          () => this.bookCommand('revert','',e.id))
      },(e: CloudEvent): string => e.id)
    } else {
      this.entry('待传任务',this.view.state.queued.length + ' 项 · 支持离线取消',() => this.open('queue'))
      this.entry('待处理冲突',this.count('conflict') + ' 本 · 仅处理有分歧的内容',() => this.open('conflict'))
      this.entry('回收站',this.count('trash') + ' 本 · 30 天内可恢复',() => this.open('trash'))
      this.entry('迁移旧书','预览旧版小说和漫画清单，按需选书',() => this.open('legacy'))
      this.label('同步范围与隐私')
      this.hint('同一账号可以读取云端目录、笔记和已授权的个人资料。请使用可信的 HTTPS 服务。私人漫画服务器、登录信息与临时缓存不上传。')
      this.hint('新版保留旧清单，旧版客户端不会继续收到新版进度。需要撤销本机操作时，可从「我的」查看本机恢复点。')
    }
  }

  build() {
    Column() {
      this.heading()
      Scroll(this.scroller) {
        Column({space:10}) {
          // Builder arguments are captured by value. Rebuild the snapshot-bound rows
          // after refresh, keeping the scroller and search state outside this subtree.
          ForEach([this.generation], (revision: number) => {
            this.status()
            if (['cloud','local','assign','legacy','trash','conflict'].includes(this.page)) {
              this.books()
            } else if (this.page === 'detail' && this.current()) {
              this.details(this.current()!)
            } else if ((this.page === 'fields' || this.page === 'device') && this.device()) {
              this.settings(this.device()!)
            } else { this.management() }
          }, (revision: number): string => revision.toString())
        }.width('100%').padding({top:6,bottom:36,left:16,right:16})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
      this.selection()
    }.width('100%').height('100%').safeAreaPadding({top:6,bottom:8})
      .padding({left:Math.max(0,(this.surfaceWidth-760)/2),right:Math.max(0,(this.surfaceWidth-760)/2)})
      .backgroundColor($r('app.color.ui_background')).onAreaChange((_,a: Area): void => { this.surfaceWidth = Number(a.width) || 360; })
  }
}
