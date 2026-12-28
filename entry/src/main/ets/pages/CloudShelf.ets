import { InkDialog } from '../components/InkDialog';
import { common } from '@kit.AbilityKit';
import { BookRecord, WebDavConfig } from '../model/Models';
import { CloudAction, CloudJob, CloudSession, CloudView } from '../data/CloudSession';
import { CloudBook, CloudDevice, CloudEvent } from '../data/CloudLedger';
import { CloudDisplay, CloudOption, CloudRow } from '../data/CloudDisplay';
import { WebDavSyncService } from '../data/WebDavSyncService';

import { InkTheme } from '../data/InkTheme';
import { InkIcon } from '../components/InkIcon';
import { InkTool } from '../components/InkControls';
import { discoverySheet } from '../components/NovelDownloads';

const CLOUD_TYPES: string[] = ['全部类型', '小说', '漫画'];
const CLOUD_SORTS: string[] = ['默认顺序', '书名升序', '书名降序', '章节进度优先'];
const CLOUD_TABS: string[] = ['cloud', 'local', 'devices', 'records'];

class CloudShelfParams {
  localTitle?: string;
  localIds?: string[];
}

class ShelfEntry {
  row: CloudRow;
  cover: string = '';
  comic: boolean = false;
  excluded: boolean = false;
  remote: boolean = false;
  chapter: number = -1;
  summary: string = '';

  constructor(row: CloudRow) { this.row = row; }
}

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
  @State private localPreview: boolean = false;
  @State private limit: number = 50;
  @State private bookId: string = '';
  @State private deviceId: string = '';
  @State private deviceName: string = '';
  @State private options: Record<string,boolean> = {};
  @State private privacy: Record<string,boolean> = {};
  @State private surfaceWidth: number = 360;
  @State private generation: number = 0;
  @State private surfaceHeight: number = 720;
  @State private selecting: boolean = false;
  @State private order: number = 0;
  @State private kind: number = 0;
  @State private scope: number = 0;
  @State private pane: string = '';
  @State private showing: boolean = false;
  @State private assignment: string = '';
  @State private subjects: string[] = [];
  @State private single: ShelfEntry | undefined = undefined;
  private searchInput: TextInputController = new TextInputController();
  private rowKey: string = '';
  private resultKey: string = '';
  private entries: ShelfEntry[] = [];
  private visibleRows: ShelfEntry[] = [];
  private scroller: Scroller = new Scroller();
  private session?: CloudSession;
  private live: boolean = true;
  private config: WebDavConfig = new WebDavConfig();

  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }
  private accent(): ResourceColor { return InkTheme.accent(this.tint); }
  private soft(): ResourceColor { return InkTheme.soft(this.tint); }
  private fill(): ResourceColor { return InkTheme.fill(this.tint); }

  private title(): string {
    if (this.page === 'assign') return this.view.ledger.devices.get(this.assignment)?.name || '分配书单';
    const titles: Record<string, string> = { 'history': '版本历史', 'trash': '回收站', 'legacy': '旧库预览',
      'queue': '待传任务', 'conflict': '待处理冲突' };
    return titles[this.page] || '云端书架';
  }

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as CloudShelfParams;
    const title = params?.localTitle?.trim();
    const ids = params?.localIds ?? [];
    if (title || ids.length) {
      this.localPreview = true;
      this.page = 'local';
      this.query = title || '';
    }
    try {
      this.config = new WebDavSyncService(this.context()).loadConfig();
      this.view = new CloudSession(this.context(),this.config).offline();
      if (this.localPreview) {
        // A book menu opens the eligible local titles only. Do not start a DAV request or register this device.
        this.ready = !!this.config.url;
        const chosen = new Set<string>(ids);
        this.picked = this.view.local.filter((b:BookRecord)=>chosen.has(b.id)).map((b:BookRecord)=>b.id);
        this.selecting = this.picked.length > 0 && this.view.state.enabled;
        if (ids.length && ids.length !== this.picked.length) {
          this.notice = '已跳过 ' + (ids.length-this.picked.length) + ' 本不支持同步或已移除的书';
        }
      } else this.perform(new CloudAction('refresh'));
    } catch (_) { this.letter = '请返回检查 WebDAV 配置与本机凭据'; }
  }
  aboutToDisappear(): void {
    this.live = false;
    this.session?.cancel();
  }
  onBackPress(): boolean {
    if (this.showing) { this.showing = false; return true; }
    if (this.busy) {
      this.confirm('取消当前任务？', '已完成的更改会保留。取消后可重新刷新书架。', '取消任务', () => this.cancelTask());
      return true;
    }
    if (this.selecting) { this.stopSelection(); return true; }
    if (this.stack.length) { this.back(); return true; }
    if (this.filtered()) { this.resetFilters(); return true; }
    return false;
  }

  private cancelTask(): void {
    this.session?.cancel();
    this.notice = '正在安全停止';
  }

  private back(): void {
    if (!this.stack.length) { this.getUIContext().getRouter().back(); return; }
    const last = this.stack[this.stack.length - 1];
    this.stack = this.stack.slice(0, -1);
    this.switchTo(last);
  }

  private switchTo(to: string): void {
    this.showing = false;
    this.stopSelection();
    this.resetFilters();
    this.page = to;
    this.letter = '';
  }

  private open(to: string): void {
    if (this.busy) return;
    this.showing = false;
    if (this.page === to) return;
    if (CLOUD_TABS.includes(to)) {
      this.stack = [];
      this.bookId = '';
      this.deviceId = this.view.me;
    } else if (to === 'assign') {
      this.assignment = this.deviceId;
      this.stack = ['devices'];
    } else if (to === 'trash') this.stack = ['records'];
    else this.stack = this.stack.concat([this.page]);
    this.switchTo(to);
    if (to === 'legacy') this.perform(new CloudAction('preview'));
    else if (this.localPreview && to !== 'local' && to !== 'queue') this.refresh();
  }

  private showPane(name: string): void {
    if (this.busy) return;
    if (this.bookPage() && this.allRows().length) this.searchInput.stopEditing();
    this.pane = name;
    this.showing = true;
  }

  private device(): CloudDevice | undefined { return this.view.ledger.devices.get(this.deviceId || this.view.me); }
  private current(): CloudBook | undefined { return this.view.ledger.books.get(this.bookId); }
  private local(): BookRecord | undefined { return this.view.local.find((b: BookRecord): boolean => b.syncId === this.bookId); }
  private bins(): string[] {
    if (this.localPreview) return ['全部状态'];
    if (this.page === 'cloud') return ['全部状态', '持续同步', '未开启同步', '本机已有', '仅在云端', '进度冲突'];
    if (this.page === 'local') return ['全部状态', '持续同步', '未开启同步', '云端已有', '尚未上传', '仅留本机'];
    if (this.page === 'assign') return ['全部状态', '已分配', '未分配'];
    return ['全部状态'];
  }

  private filtered(): boolean {
    return this.kind !== 0 || this.scope !== 0 || this.order !== 0 || !!this.query.trim();
  }

  private resetFilters(): void {
    this.query = '';
    this.kind = this.scope = this.order = 0;
    this.limit = 50;
    this.scroller.scrollEdge(Edge.Top);
  }

  private bookPage(): boolean {
    return ['cloud', 'local', 'assign', 'legacy', 'trash', 'conflict'].includes(this.page);
  }

  private selectable(): boolean {
    return ['cloud', 'local', 'assign', 'legacy', 'trash'].includes(this.page);
  }

  // Keep search, sorting and cover resolution local to the current immutable view.
  private allRows(): ShelfEntry[] {
    const key = JSON.stringify([this.generation.toString(), this.assignment, this.page]);
    if (this.rowKey === key) return this.entries;
    const fromLocal = this.page === 'local';
    const target = this.page === 'assign' ? this.view.ledger.devices.get(this.assignment) : this.view.device();
    const locals = new Map<string, BookRecord>();
    this.view.local.forEach((book: BookRecord): void => {
      const id = fromLocal ? book.id : book.syncId;
      if (id) locals.set(id, book);
    });
    const excluded = new Set<string>(this.view.state.excluded);
    const root = this.context().filesDir + '/';
    this.entries = CloudDisplay.rows(this.view, this.page, '', target).map((row: CloudRow): ShelfEntry => {
      const item = new ShelfEntry(row);
      const book = locals.get(row.key);
      const remote = this.view.ledger.books.get(row.id);
      const data = this.page === 'legacy' ? this.view.legacy.books.get(row.id) : remote?.data;
      // Never display a path or a URL provided by a WebDAV record.
      if (book?.coverPath && book.coverPath.startsWith(root) && !book.coverPath.includes('/../')) {
        item.cover = 'file://' + book.coverPath;
      }
      item.comic = !!(row.images || data?.comic || data?.archive || book?.fileType === 'remote-manga');
      item.remote = !!remote && !remote.trash;
      item.excluded = excluded.has(row.id);
      item.chapter = fromLocal ? book?.currentChapterIndex ?? -1 : data?.progress?.currentChapterIndex ?? -1;
      if (fromLocal && this.localPreview) item.summary = '本机书籍';
      else if (this.page === 'trash') item.summary = row.detail;
      else if (this.page === 'legacy') item.summary = '旧版书架';
      else if (this.page === 'assign') item.summary = row.selected ? '已分配' : '未分配';
      else if (row.conflict) item.summary = '请选择保留的版本';
      else if (row.selected) item.summary = '持续同步';
      else if (fromLocal) item.summary = remote?.trash ? '在云端回收站' :
        item.excluded ? '仅留本机' : item.remote ? '云端已有' : '未上传';
      else item.summary = row.local ? '本机副本' : '仅在云端';
      if (item.chapter >= 0 && !row.conflict && this.page !== 'trash') {
        item.summary += '  ·  第 ' + (item.chapter + 1) + (item.comic ? ' 话' : ' 章');
      }
      return item;
    });
    this.rowKey = key;
    this.resultKey = '';
    return this.entries;
  }

  private rows(): ShelfEntry[] {
    const all = this.allRows();
    const word = this.query.trim().toLowerCase();
    const key = JSON.stringify([this.rowKey, word, String(this.kind), String(this.scope), String(this.order)]);
    if (this.resultKey === key) return this.visibleRows;
    this.visibleRows = all.filter((item: ShelfEntry): boolean => {
      const row = item.row;
      if (word && !(row.title + ' ' + row.author + ' ' + row.format).toLowerCase().includes(word)) return false;
      if (this.kind && item.comic !== (this.kind === 2)) return false;
      if (!this.scope) return true;
      if (this.scope <= 2) return row.selected === (this.scope === 1);
      if (this.scope === 5) return this.page === 'local' ? item.excluded : row.conflict;
      return (this.page === 'local' ? item.remote : row.local) === (this.scope === 3);
    });
    if (this.order === 3) this.visibleRows.sort((a: ShelfEntry, b: ShelfEntry): number => b.chapter - a.chapter);
    else if (this.order) this.visibleRows.sort((a: ShelfEntry, b: ShelfEntry): number =>
      (this.order === 1 ? 1 : -1) * a.row.title.localeCompare(b.row.title, 'zh-CN'));
    this.resultKey = key;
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
    InkDialog.show(this.getUIContext(),{title:title,message:text,
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:label,action:action}});
  }

  private async perform(a: CloudAction, after: string = ''): Promise<void> {
    if (this.busy) return;
    this.showing = false;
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
        this.localPreview = false;
        this.ready = true;
      }
      this.generation++;
      this.stopSelection();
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

  private editDevice(id: string, pane: string = 'device'): void {
    this.deviceId = id;
    const d = this.device();
    if (!d) return;
    this.deviceName = d.name;
    this.options = JSON.parse(JSON.stringify(d.options)) as Record<string,boolean>;
    this.privacy = JSON.parse(JSON.stringify(this.view.state.extras.allow)) as Record<string,boolean>;
    this.showPane(d.removed ? 'device' : pane);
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
    this.showPane('fields');
  }
  private saveSettings(inherit: boolean = false): void {
    const fields = this.pane === 'fields';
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
      this.confirm('允许同步个人内容','开启' + items.join('、') + '。同一 WebDAV 账号的设备可读取上传的数据。关闭开关会停止后续同步，已上传的数据仍会保留。','允许',() => this.perform(a));
    } else this.perform(a);
  }

  private stopSelection(): void {
    this.picked = [];
    this.selecting = false;
  }

  private allSelected(): boolean {
    const ids = new Set<string>(this.picked);
    return this.rows().length > 0 && this.rows().every((item: ShelfEntry): boolean => ids.has(item.row.key));
  }

  private selectResults(shownOnly:boolean = false): void {
    if (this.busy || !this.view.state.enabled) return;
    if (!this.selecting) { this.selecting = true; return; }
    const rows = shownOnly ? this.rows().slice(0,this.limit) : this.rows();
    const remove = rows.length > 0 && rows.every((item:ShelfEntry)=>this.picked.includes(item.row.key));
    const set = new Set<string>(this.picked);
    rows.forEach((entry: ShelfEntry): void => {
      if (remove) set.delete(entry.row.key);
      else set.add(entry.row.key);
    });
    this.picked = Array.from(set);
  }

  private pick(row: CloudRow): void {
    if (!this.view.state.enabled || this.busy || !this.selectable()) return;
    this.selecting = true;
    this.picked = this.picked.includes(row.key) ? this.picked.filter((id: string): boolean => id !== row.key) :
      this.picked.concat([row.key]);
  }

  private batch(): void {
    const selected = new Set<string>(this.picked);
    this.bookMenu(this.allRows().filter((item: ShelfEntry): boolean => selected.has(item.row.key)));
  }

  private bookMenu(books: ShelfEntry[]): void {
    if (this.busy || !books.length) return;
    if (!this.view.state.enabled) { this.enable(); return; }
    this.subjects = books.map((item: ShelfEntry): string => item.row.key);
    this.single = books.length === 1 ? books[0] : undefined;
    this.bookId = this.single?.row.id ?? '';
    this.deviceId = this.page === 'assign' ? this.assignment : this.view.me;
    if (this.page === 'trash') {
      this.confirmBatch('restore','');
    } else if (this.page === 'legacy') this.transfer('migrate', '', this.subjects);
    else this.showPane('book');
  }

  private confirmBatch(op: string, mode: string): void {
    const action = new CloudAction(op,this.subjects.slice(),mode);
    const devices = new Set<string>();
    for (const id of action.ids) {
      const book = this.view.ledger.books.get(id);
      if (!book) { this.letter = '书单已变化，请刷新'; return; }
      action.stamps.set(id,op === 'restore' ? book.trash?.id || '' : CloudView.token(book));
      this.view.ledger.devices.forEach((device:CloudDevice) => {
        if (!device.removed && device.selected.has(id)) devices.add(device.name);
      });
    }
    const label = op === 'restore' ? '恢复到云端' : mode === 'all' ? '从全部设备移除' : '移出云端';
    const affected = Array.from(devices).slice(0,4).join('、') + (devices.size > 4 ? ' 等' : '');
    const detail = op === 'restore' ? '恢复后需重新为设备选书。' :
      '移入 30 天回收站并停止同步。' + (affected ? '已分配给 ' + affected + '。' : '') +
      (mode === 'all' ? '各设备同步时也将尝试移除未经修改且可恢复的本机副本。' : '所有本机副本都会保留。');
    const hidden = this.hiddenCount();
    this.confirm(label,'共 ' + action.ids.length + ' 本' + (hidden ? '，其中 ' + hidden + ' 本不在当前筛选中' : '') +
      '。' + detail + '如中途断网，请刷新并核对已处理的书。',label,
      () => this.perform(action,op === 'trash' ? 'cloud' : ''));
  }

  private hiddenCount(): number {
    const visible = new Set<string>(this.rows().map((entry: ShelfEntry): string => entry.row.key));
    return this.subjects.filter((key: string): boolean => !visible.has(key)).length;
  }

  private transfer(op: string, mode: string, ids: string[], target: string = ''): void {
    // Local preselection is intentionally offline. Only the user's choice of an
    // upload mode starts a read-only refresh, before displaying the confirmation.
    if (op === 'upload' && this.localPreview) {
      const chosen = ids.slice();
      this.perform(new CloudAction('refresh')).then(() => {
        if (this.live && !this.localPreview && !this.letter) this.transfer(op,mode,chosen,target);
      });
      return;
    }
    const action = new CloudAction(op,ids,mode);
    if (target) action.target = target;
    if (op === 'upload') {
      for (const id of ids) {
        const local = this.view.local.find((item): boolean => item.id === id);
        if (!local) { this.letter = '书单已变化，请刷新'; return; }
        const book = this.view.ledger.books.get(local.syncId);
        action.stamps.set(id,book ? CloudView.token(book) : 'absent');
      }
      const selected = this.view.local.filter((b):boolean => ids.includes(b.id));
      const images = CloudDisplay.rows(this.view,'local','').some((r: CloudRow): boolean => r.images && ids.includes(r.key));
      const summary = selected.slice(0,2).map((b):string => '《' + b.title.slice(0,32) + '》').join('、') +
        (selected.length > 2 ? '等 ' + selected.length + ' 本' : '') + '\n';
      const text = mode === 'sync' ? '上传并加入本机持续同步。' : '上传一次，并停止本机对这些书的持续同步。';
      action.images = images;
      this.confirm('上传 ' + ids.length + ' 本',summary + text + (images ? '所选本地漫画的图片或 EPUB 原件也将上传到此账号，请确认你有权保存。' :
        selected.some((b):boolean => !!b.subscription) ? '公开在线漫画只传目录和选中的阅读数据。' : '正文及选中的阅读数据会保存在此账号。'),images ? '允许上传图片' : '确认上传',() => this.perform(action,'cloud'));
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
    this.confirm(label,device.name + ' 的书单会保留。此操作不会删除已下载的文件，也不会撤销 WebDAV 账号的访问权限。',label,() => this.perform(a));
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

  private refresh(): void {
    this.perform(new CloudAction(this.page === 'legacy' ? 'preview' : 'refresh'));
  }

  private summary(): string {
    if (this.busy) return this.notice;
    if (this.letter) return this.letter;
    if (!this.view.state.enabled) return this.ready ? '启用后即可按书同步' : '请先配置 WebDAV';
    if (this.page === 'queue') return '仅取消尚未完成的手动传输，已保存的副本会保留。';
    if (this.page === 'history') return '恢复会追加新版本，可再次选择旧版本撤销。';
    if (this.page === 'records') return Math.min(200, this.view.ledger.events.length) + ' 条记录';
    if (this.page === 'devices') return this.devices().length + ' 台设备';
    let info = this.rows().length + ' 本';
    if (this.kind) info += ' · ' + CLOUD_TYPES[this.kind];
    if (this.scope) info += ' · ' + this.bins()[this.scope];
    if (this.filtered()) return info + ' · 点此重置';
    if (this.page === 'legacy') return info + ' · 仅迁移选中书籍' +
      (this.view.legacy.skipped ? ' · 已跳过 ' + this.view.legacy.skipped + ' 条' : '');
    if (this.page === 'assign') return info + ' · 已分配 ' + (this.view.ledger.devices.get(this.assignment)?.selected.size || 0) + ' 本';
    if (this.view.state.queued.length) return info + ' · ' + this.view.state.queued.length + ' 项待处理';
    if (this.page === 'cloud') return info + ' · 最近同步 ' + CloudDisplay.date(this.view.state.last);
    return info;
  }

  private auxiliary(): string {
    if (this.busy) return '';
    if (this.letter) return '刷新';
    if (!this.view.state.enabled) return '';
    if (this.page === 'records') return '回收站';
    if (this.page === 'devices' && this.view.device()) return '本机设置';
    if (!this.selectable() || !this.allRows().length) return '';
    return !this.selecting ? '多选' : this.allSelected() ? '取消全选' : '全选结果';
  }

  private secondary(): void {
    if (this.letter) this.refresh();
    else if (this.page === 'records') this.open('trash');
    else if (this.page === 'devices') this.editDevice(this.view.me, 'settings');
    else this.selectResults();
  }

  private primary(): void {
    if (this.busy) this.cancelTask();
    else if (!this.view.state.enabled) this.enable();
    else this.perform(new CloudAction('sync'));
  }

  private emptyTitle(): string {
    if (this.letter) return '暂时无法更新';
    if (this.filtered()) return '没有匹配的书';
    if (!this.view.state.enabled) return '让书架跟着你走';
    const titles: Record<string, string> = { 'records': '暂无同步记录', 'devices': '暂无设备', 'trash': '回收站为空',
      'legacy': '没有可迁移的书', 'local': '还没有可上传的书', 'conflict': '没有待处理的冲突',
      'queue': '所有传输已处理', 'history': '暂无历史版本' };
    return titles[this.page] || '云端还没有书';
  }

  private emptyDescription(): string {
    if (this.letter) return this.letter;
    if (this.filtered()) return '换个关键词，或查看全部书籍。';
    if (!this.view.state.enabled) return '按设备选择书籍，也可以只保存一个独立副本。';
    const descriptions: Record<string, string> = { 'records': '完成同步后，可在这里查看操作记录。',
      'devices': '刷新后查看使用这个云端书架的设备。', 'trash': '移出云端的书籍会在这里显示。',
      'legacy': '请确认使用了原来的 WebDAV 账号和目录。', 'local': '先将书籍加入本机书架，完成下载后再来选择。',
      'conflict': '本机和云端没有需要手动选择的版本。', 'queue': '没有等待上传或下载的书籍。',
      'history': '书籍更新后的版本会显示在这里。' };
    return descriptions[this.page] || '从本机选择书籍上传，或预览旧版书架再迁移。';
  }

  private paneTitle(): string {
    if (this.pane === 'book') return this.single?.row.title || '已选 ' + this.subjects.length + ' 本';
    if (this.pane === 'device' || this.pane === 'target') return this.device()?.name || '设备';
    const names: Record<string, string> = { 'filters': '筛选与排序', 'kind': '类型', 'order': '排序', 'scope': '状态',
      'settings': '同步设置', 'fields': '本书同步设置', 'guide': '认识云端书架', 'rename': '设备名称',
      'destinations': '选择同步设备', 'conflict': '选择要保留的版本', 'remove': '移除书籍' };
    return names[this.pane] || '云端书架';
  }

  private choose(index: number): void {
    if (this.pane === 'order') this.order = index;
    else if (this.pane === 'kind') this.kind = index;
    else this.scope = index;
    this.limit = 50;
    this.showing = false;
    this.scroller.scrollEdge(Edge.Top);
  }

  private optionsForFilter(): string[] {
    return this.pane === 'order' ? CLOUD_SORTS : this.pane === 'kind' ? CLOUD_TYPES : this.bins();
  }

  private selectedFilter(): number {
    return this.pane === 'order' ? this.order : this.pane === 'kind' ? this.kind : this.scope;
  }

  private eventName(event: CloudEvent): string {
    const labels: Record<string, string> = { 'device': '更新设备', 'select': '调整书单', 'options': '单书设置',
      'book': '更新书籍', 'import': '迁移旧书', 'revert': '恢复版本', 'trash': '移出云端', 'restore': '恢复书籍',
      'statistics': '同步阅读时长', 'settings': '同步偏好' };
    const title = this.view.ledger.books.get(event.target)?.data.title || this.view.ledger.devices.get(event.target)?.name;
    return (labels[event.kind] || '同步记录') + (title ? '  ·  ' + title : '');
  }

  private isBookEvent(event: CloudEvent): boolean {
    return ['book', 'import', 'revert'].includes(event.kind) && !!this.view.ledger.books.get(event.target) &&
      !this.view.ledger.books.get(event.target)?.trash;
  }

  private eventSelected(event: CloudEvent): void {
    if (this.busy || !this.view.state.enabled) return;
    if (this.page === 'history') this.bookCommand('revert', '', event.id);
    else if (this.isBookEvent(event)) {
      this.bookId = event.target;
      this.open('history');
    }
  }

  @Styles
  private group() {
    .width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(19)
    .border({ width: 0.65, radius: 19, color: $r('app.color.ui_border') }).clip(true)
  }

  @Builder
  private button(text: string, go: () => void, primary: boolean = false, batch: boolean = false) {
    Button({ type: ButtonType.Normal }) {
      Text(batch ? text + ' (' + this.picked.length + ')' : text).fontSize(15).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center)
        .fontColor(primary ? Color.White : this.accent()).padding({ left: 10, right: 10, top: 11, bottom: 11 })
    }.width('100%').constraintSize({ minHeight: 48 }).borderRadius(14).padding(0)
      .backgroundColor(primary ? this.fill() : this.soft()).enabled(!this.busy).onClick(go)
  }

  @Builder
  private link(text: () => string, go: () => void) {
    Button(text(), { type: ButtonType.Normal }).height(48).constraintSize({ minWidth: 48 })
      .padding({ left: 8, right: 8 }).fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14)
      .fontColor(this.accent()).backgroundColor(Color.Transparent).onClick(go)
  }

  @Builder
  private heading() {
    Row() {
      InkTool({ symbol: 10, label: '返回', plain: true, run: () => {
        if (!this.onBackPress()) this.getUIContext().getRouter().back();
      } })
      Text(this.title()).fontSize(22).fontFamily('serif').fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      this.link(() => this.busy ? '取消' : !this.view.state.enabled ? '启用' : '同步', () => this.primary())
      InkTool({ symbol: 7, label: '更多操作与同步设置', plain: true, run: () => this.showPane('more') })
        .enabled(!this.busy)
    }.width('100%')
    if (CLOUD_TABS.includes(this.page) || this.page === 'trash') {
      Row() {
        ForEach(CLOUD_TABS, (key: string, i: number) => {
          Button(['云端', '本机', '设备', '记录'][i], { type: ButtonType.Normal })
            .height(44).layoutWeight(1).padding(1).fontSize(15).fontWeight(FontWeight.Bold)
            .fontColor(key === (this.page === 'trash' ? 'records' : this.page) ? this.accent() : $r('app.color.ui_text_muted'))
            .backgroundColor(key === (this.page === 'trash' ? 'records' : this.page) ? this.soft() : Color.Transparent)
            .borderRadius(14).animation({ duration: 190, curve: Curve.EaseOut })
            .enabled(!this.busy).onClick(() => this.open(key))
        }, (key: string): string => key)
      }.width('100%').padding(4).margin({ top: 6 }).backgroundColor($r('app.color.ui_surface'))
        .border({ width: 0.65, radius: 18, color: $r('app.color.ui_border') }).borderRadius(18)
    }
    if (this.bookPage() && this.allRows().length) {
      Row() {
        InkIcon({ symbol: 5, side: 19, tint: $r('app.color.ui_text_muted') })
        TextInput({ text: this.query, placeholder: '搜索书名或作者', controller: this.searchInput })
          .layoutWeight(1).height(48).fontSize(15).padding({ left: 9, right: 8 })
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent())
          .backgroundColor(Color.Transparent).enabled(!this.busy).enterKeyType(EnterKeyType.Search).onSubmit(() => this.searchInput.stopEditing())
          .onChange((word: string) => { this.query = word; this.limit = 50; this.scroller.scrollEdge(Edge.Top); })
        Button({ type: ButtonType.Normal }) {
          InkIcon({ symbol: 13, side: 22, tint: this.filtered() ? this.accent() : $r('app.color.ui_text_primary') })
        }.width(48).height(48).borderRadius(14).padding(0).backgroundColor(this.filtered() ? this.soft() : Color.Transparent)
          .enabled(!this.busy).accessibilityText('筛选和排序').onClick(() => this.showPane('filters'))
      }.width('100%').padding({ left: 14 }).margin({ top: 10 }).backgroundColor($r('app.color.ui_surface'))
        .border({ width: 0.65, radius: 16, color: $r('app.color.ui_border') }).borderRadius(16)
    }
    Row() {
      Text(this.summary()).fontSize(13).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor(this.letter ? $r('app.color.ui_text_error') : $r('app.color.ui_text_muted'))
        .layoutWeight(1).constraintSize({ minHeight: 48 }).onClick(() => {
          if (this.busy) return;
          if (this.filtered()) this.resetFilters();
          else this.showPane('more');
        })
      if (this.selecting && this.rows().length > this.limit) {
        this.link(() => this.rows().slice(0,this.limit).every((item:ShelfEntry)=>this.picked.includes(item.row.key)) ?
          '取消已显示' : '选已显示', () => this.selectResults(true))
      }
      if (this.auxiliary()) { this.link(() => this.auxiliary(), () => this.secondary()) }
    }.width('100%').padding({ left: 4 })
    if (this.busy) {
      Progress({ value: 35, total: 100, type: ProgressType.Linear }).width('100%').color(this.accent())
        .style({ enableScanEffect: true }).margin({ bottom: 6 })
    }
  }

  @Builder
  private empty() {
    if (!this.busy) {
      Column() {
        Text(this.emptyTitle()).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).width('100%')
        Text(this.emptyDescription()).fontSize(15).lineHeight(23).fontColor($r('app.color.ui_text_muted'))
          .width('100%').margin({ top: 8 })
        if (this.letter || this.filtered() || !this.view.state.enabled || ['devices','cloud','assign'].includes(this.page)) {
          Column({ space: 8 }) {
            if (this.letter) { this.button('重新加载', () => this.refresh(), true) }
            else if (this.filtered()) { this.button('清除筛选', () => this.resetFilters(), true) }
            else if (!this.view.state.enabled) { this.button('启用云端书架', () => this.enable(), true) }
            else if (this.page === 'devices') { this.button('刷新', () => this.refresh(), true) }
            else {
              this.button('选择本机书籍', () => this.open('local'), true)
              this.button('预览旧版书架', () => this.open('legacy'))
            }
          }.width('100%').margin({ top: 18 })
        }
      }.group().padding({ left: 20, right: 20, top: 22, bottom: 20 })
    }
  }

  @Builder
  private labels(title: string, byline: string, detail: string, warning: boolean = false) {
    Column({ space: 3 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (byline) {
        Text(byline).fontSize(13).fontColor($r('app.color.ui_text_muted')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (detail) {
        Text(detail).fontSize(13).fontColor(warning ? $r('app.color.ui_text_error') : this.accent())
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({ left: 12, right: 8 })
  }

  @Builder
  private bookRow(item: ShelfEntry) {
    Row() {
      Stack() {
        Text(Array.from(item.row.title.trim())[0] || '书').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.accent())
        if (item.cover) { Image(item.cover).width('100%').height('100%').objectFit(ImageFit.Cover) }
      }.width(44).height(59).borderRadius(7).clip(true)
      this.labels(item.row.title, item.row.format + '  ·  ' + item.row.author, item.summary,
        item.row.conflict && this.page !== 'assign')
      if (this.selecting) {
        Stack() {
          if (this.picked.includes(item.row.key)) { InkIcon({ symbol: 23, side: 16, tint: Color.White }) }
        }.width(22).height(22).borderRadius(11)
          .backgroundColor(this.picked.includes(item.row.key) ? this.fill() : $r('app.color.ui_surface'))
          .border({ width: 0.8, color: this.picked.includes(item.row.key) ? this.fill() : $r('app.color.ui_border'), radius: 11 })
          .animation({ duration: 145, curve: Curve.EaseOut })
      } else {
        InkIcon({ symbol: 20, side: 16, tint: $r('app.color.ui_text_muted') }).margin(3)
      }
    }.width('100%').constraintSize({ minHeight: 74 }).padding({ top: 12, bottom: 12, left: 14, right: 12 })
      .border({ width: 0.65, radius: 18, color: $r('app.color.ui_border') }).borderRadius(18)
      .backgroundColor(this.picked.includes(item.row.key) ? this.soft() : $r('app.color.ui_surface'))
      .animation({ duration: 145, curve: Curve.EaseOut }).accessibilityGroup(true)
      .accessibilityText((this.picked.includes(item.row.key) ? '已选中，' : '') + item.row.title + '，' + item.summary)
      .onClick(() => {
        if (this.selecting) this.pick(item.row);
        else this.bookMenu([item]);
      }).gesture(LongPressGesture({ repeat: false }).onAction(() => this.pick(item.row)))
  }

  @Builder
  private selection() {
    if (this.selecting && !this.busy && this.view.state.enabled) {
      Row({ space: 8 }) {
        Column() { this.button('取消选择', () => this.stopSelection()) }.layoutWeight(1)
        Column() {
          this.button(this.page === 'legacy' ? '迁移' : this.page === 'local' ? '上传' : '操作',
            () => this.batch(), true, true)
        }.layoutWeight(1).enabled(this.picked.length > 0).opacity(this.picked.length ? 1 : 0.5)
      }.width('100%').padding({ top: 6, bottom: 4 })
        .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
          .animation({ duration: 190, curve: Curve.EaseOut }))
    }
  }

  @Builder
  private badge(symbol: number) {
    Stack() {
      InkIcon({ symbol: symbol, side: 22, tint: this.accent() })
    }.width(40).height(40).backgroundColor(this.soft()).borderRadius(13)
  }

  @Builder
  private deviceRow(device: CloudDevice) {
    Row() {
      this.badge(device.id === this.view.me ? 19 : 26)
      this.labels((device.name || '未命名设备') + (device.id === this.view.me ? ' · 本机' : ''),
        '最近连接  ' + CloudDisplay.date(device.time), device.removed ? '已移除' :
        (device.paused ? '已暂停' : '可同步') + '  ·  ' + device.selected.size + ' 本', device.removed || device.paused)
      InkIcon({ symbol: 20, side: 16, tint: $r('app.color.ui_text_muted') }).margin(3)
    }.group().constraintSize({ minHeight: 74 }).padding({ left: 14, right: 12, top: 12, bottom: 12 })
      .accessibilityGroup(true).onClick(() => {
        if (this.busy) return;
        if (this.view.state.enabled) this.editDevice(device.id);
        else this.enable();
      })
  }

  @Builder
  private eventRow(event: CloudEvent) {
    Row() {
      this.badge(24)
      this.labels(this.page === 'history' ? CloudDisplay.groups(event) || '书籍更新' : this.eventName(event),
        CloudDisplay.date(event.time) + '  ·  ' + (this.view.ledger.devices.get(event.device)?.name || '其他设备'),
        this.page === 'history' ? event.data.progress ? CloudDisplay.position(event.data.progress, !!this.current()?.data.archive) :
        '恢复此版本' : this.isBookEvent(event) ? '查看历史版本' : '')
      if (this.isBookEvent(event)) {
        InkIcon({ symbol: 20, side: 16, tint: $r('app.color.ui_text_muted') }).margin(3)
      }
    }.group().constraintSize({ minHeight: 74 }).padding({ left: 14, right: 12, top: 12, bottom: 12 })
      .accessibilityGroup(true).onClick(() => this.eventSelected(event))
  }

  @Builder
  private rowsContent() {
    if (this.bookPage()) {
      if (!this.rows().length) { this.empty() }
      ForEach(this.rows().slice(0, this.limit), (item: ShelfEntry) => {
        this.bookRow(item)
      }, (item: ShelfEntry): string => this.page + '-' + item.row.key + '-' + this.generation)
      if (this.rows().length > this.limit) { this.button('再显示 50 本', () => { this.limit += 50; }) }
    } else if (this.page === 'devices') {
      if (!this.devices().length) { this.empty() }
      ForEach(this.devices(), (device: CloudDevice) => { this.deviceRow(device) },
        (device: CloudDevice): string => device.id + '-' + this.generation)
    } else if (this.page === 'queue') {
      if (!this.view.state.queued.length) { this.empty() }
      else {
        this.button('重试同步', () => this.perform(new CloudAction('sync')), true)
        ForEach(this.view.state.queued, (job: CloudJob) => {
          Row() {
            this.badge(job.mode === 'download' ? 17 : 27)
            this.labels(job.title, job.mode === 'download' ? '下载副本' : job.mode === 'sync' ? '上传并同步' : '只上传一次', '')
            this.link(() => '取消任务', () => this.perform(new CloudAction('cancel', [job.book])))
          }.group().padding({ left: 14, right: 8, top: 12, bottom: 12 })
        }, (job: CloudJob): string => job.book + '-' + this.generation)
      }
    } else if (this.page === 'history') {
      if (!CloudDisplay.history(this.view.ledger, this.bookId).length) { this.empty() }
      ForEach(CloudDisplay.history(this.view.ledger, this.bookId), (event: CloudEvent) => {
        this.eventRow(event)
      }, (event: CloudEvent): string => 'version-' + event.id + '-' + this.generation)
    } else if (this.page === 'records') {
      if (!this.view.ledger.events.length) { this.empty() }
      ForEach(this.view.ledger.events.slice(-200).reverse(), (event: CloudEvent) => {
        this.eventRow(event)
      }, (event: CloudEvent): string => 'record-' + event.id + '-' + this.generation)
    }
  }

  @Builder
  private option(symbol: number, title: string, note: string = '', action?: () => void) {
    Row() {
      if (symbol >= 0) {
        Stack() {
          InkIcon({ symbol: symbol, side: 20, tint: symbol === 23 ? Color.White : this.accent() })
        }.width(34).height(34).borderRadius(11).backgroundColor(symbol === 23 ? this.fill() : this.soft()).margin({ right: 12 })
      }
      Column({ space: 3 }) {
        Text(title).fontSize(16).fontColor(symbol === 23 ? this.accent() : $r('app.color.ui_text_primary'))
          .fontWeight(symbol === 23 ? FontWeight.Bold : FontWeight.Regular)
        if (note) { Text(note).fontSize(13).lineHeight(19).fontColor($r('app.color.ui_text_muted')) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({ right: 8 })
      if (action) { InkIcon({ symbol: 20, side: 16, tint: $r('app.color.ui_text_muted') }) }
    }.width('100%').constraintSize({ minHeight: note ? 70 : 56 }).padding({ left: 13, right: 14, top: 10, bottom: 10 })
      .accessibilityGroup(true).onClick(() => { if (action) action(); })
      .stateStyles({ pressed: { .backgroundColor($r('app.color.ui_surface_subtle')) },
        normal: { .backgroundColor($r('app.color.ui_surface')) } })
    Divider().strokeWidth(0.55).color($r('app.color.ui_border')).margin({ left: 16, right: 16 })
  }

  @Builder
  private more() {
    if (this.view.state.enabled) {
      this.option(9, '刷新书架', '查看云端最新状态', () => this.refresh())
      if (this.view.state.queued.length) {
        this.option(17, '待传任务', this.view.state.queued.length + ' 项 · 支持离线取消', () => this.open('queue'))
      }
      if (this.count('conflict')) {
        this.option(35, '待处理冲突', this.count('conflict') + ' 本 · 仅处理有分歧的内容', () => this.open('conflict'))
      }
      if (this.view.device()) {
        this.option(13, '本机同步设置', '同步内容、自动同步与网络偏好', () => this.editDevice(this.view.me, 'settings'))
      }
      this.option(27, '从本机上传', '', () => this.open('local'))
      this.option(19, '管理设备', '', () => this.open('devices'))
      this.option(24, '历史记录', '', () => this.open('records'))
      this.option(28, '回收站', '', () => this.open('trash'))
      this.option(18, '迁移旧版书架', '先预览，再选择要迁移的书籍', () => this.open('legacy'))
    } else {
      this.option(35, '启用云端书架', '', () => this.enable())
    }
    this.option(34, '使用指南', '', () => this.showPane('guide'))
  }

  @Builder
  private guide() {
    this.option(27, '从本机挑选', '在「本机」长按多选，可仅上传一次，也可持续同步。')
    this.option(17, '按需下载', '在「云端」点书名，选择下载副本或持续同步。长按可批量操作。')
    this.option(19, '分配给不同设备', '在「设备」为手机、平板设置不同书单和同步内容。')
    this.option(24, '保留旧书架', '从右上角更多菜单预览旧库。启用新版后，旧版设备仍使用原书架。')
    this.option(13, '同步范围与隐私', '同一账号可以读取云端目录、笔记和已授权的个人资料。请使用可信的 HTTPS 服务。私人漫画服务器、登录信息与临时缓存不上传。')
  }

  @Builder
  private deviceMenu(device: CloudDevice) {
    if (device.removed) {
      this.option(9, '恢复设备', '重新启用这台设备的同步书单', () => this.deviceCommand('remove'))
    } else {
      if (this.view.me !== device.id) {
        this.option(26, '远程管理', '修改在目标设备下次同步时生效。')
      }
      this.option(0, '分配书单', '添加或取消书籍，单独设置每本书的同步内容', () => this.open('assign'))
      this.option(13, '同步设置', '选择这台设备的默认同步内容', () => this.showPane('settings'))
      this.option(31, '重命名', '', () => this.showPane('rename'))
      this.option(35, device.paused ? '继续同步' : '暂停同步', '保留书单和本地副本', () => this.deviceCommand('pause'))
      this.option(8, '移除设备', '', () => this.deviceCommand('remove'))
    }
  }

  private bookDescription(item: ShelfEntry): string {
    const b = this.current();
    let text = item.summary;
    if (!b) return text;
    if (b.data.size) text += '  ·  ' + (b.data.size / 1048576).toFixed(2) + ' MiB';
    text += '\n' + this.getSubtitle(b);
    if (b.data.progress) text += '\n云端进度  ' + CloudDisplay.position(b.data.progress, !!b.data.archive);
    if (b.data.content?.publicComic) text += '\n公开在线漫画只同步目录和阅读记录。打开时仍需访问原站。';
    return text;
  }

  private localProgress(): string {
    const book = this.local();
    if (!book) return '暂无本机进度';
    if (this.current()?.data.archive) return '第 ' + (book.currentChapterIndex + 1) + ' 页';
    return '第 ' + (book.currentChapterIndex + 1) + ' 章 · 第 ' + (book.currentPageIndex + 1) +
      ' 页' + (book.position?.offset ? ' · 位置 ' + book.position.offset : '');
  }

  @Builder
  private bookOptions() {
    if (this.single) {
      this.option(this.single.comic ? 29 : 34, this.single.row.format + ' · ' + this.single.row.author,
        this.bookDescription(this.single))
      if (this.single.row.conflict && this.local() && this.page !== 'assign') {
        this.option(35, '解决版本冲突', '对比本机与云端进度', () => this.showPane('conflict'))
      }
    } else if (this.hiddenCount()) {
      this.option(13, '包含筛选外的 ' + this.hiddenCount() + ' 本', '将一起处理')
    }
    if (this.page === 'local') {
      this.option(27, '仅上传一次', '在云端保存副本', () => this.transfer('upload', 'once', this.subjects))
      this.option(35, '上传并持续同步', '按本机设置同步后续变化', () => this.transfer('upload', 'sync', this.subjects))
      if (this.single?.remote) {
        this.option(19, '仅留本机', '停止本机同步，保留云端副本', () => this.transfer('select', 'stop', [this.bookId]))
        this.option(13, '本书同步设置', '单独设置这本书在本机的同步内容', () => this.editFields())
      }
    } else if (this.page === 'assign' || this.pane === 'target') {
      this.option(6, '加入这台设备', this.device()?.name || '所选设备',
        () => this.transfer('select', 'sync', this.subjects, this.deviceId))
      this.option(8, '取消分配', '保留云端书籍和已有本地副本',
        () => this.transfer('select', 'stop', this.subjects, this.deviceId))
      if (this.single) { this.option(13, '本书同步设置', '', () => this.editFields()) }
    } else {
      if (!this.single || !this.single.row.local) {
        this.option(17, '只下载副本', '保存到本机，不开启持续同步', () => this.transfer('download', '', this.subjects))
      }
      if (!this.single?.row.selected) {
        this.option(35, '在本机持续同步', '按本机设置同步后续变化', () => this.transfer('select', 'sync', this.subjects))
      }
      if (!this.single || this.single.row.selected) {
        this.option(8, '取消本机同步', '保留已有副本', () => this.transfer('select', 'stop', this.subjects))
      }
      if (this.count('devices')) {
        this.option(19, '选择同步设备', '分配给其他设备或取消分配', () => this.showPane('destinations'))
      }
      if (this.single) {
        this.option(13, '本书同步设置', this.device()?.overrides.has(this.bookId) ? '使用自定义同步内容' :
          '跟随本机默认设置', () => this.editFields())
        this.option(24, '版本历史', '查看过去的正文、进度和标注', () => this.open('history'))
      }
      this.option(28, '移除书籍', '选择移除范围', () => this.showPane('remove'))
    }
  }

  @Builder
  private resolveOptions(book: CloudBook) {
    this.option(19, '保留本机版本', this.localProgress(), () => this.bookCommand('resolve', 'local'))
    if (this.view.conflicts(book.id).includes('content')) {
      this.option(26, '采用云端正文', '仅选择正文版本，其他字段将独立合并。', () => this.bookCommand('resolve', 'cloud'))
    } else {
      ForEach(book.heads, (event: CloudEvent) => {
        this.option(26, this.view.ledger.devices.get(event.device)?.name || '云端',
          CloudDisplay.position(event.data.progress, !!book.data.archive), () => this.bookCommand('resolve', 'cloud', event.id))
      }, (event: CloudEvent): string => event.id)
    }
  }

  @Builder
  private toggle(option: CloudOption, personal: boolean = false) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(option.label).fontSize(16).fontColor($r('app.color.ui_text_primary'))
        if (option.hint) { Text(option.hint).fontSize(13).lineHeight(19).fontColor($r('app.color.ui_text_muted')) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({ type: ToggleType.Switch, isOn: !!(personal ? this.privacy[option.key] : this.options[option.key]) })
        .selectedColor(this.fill()).accessibilityText(option.label).enabled(!this.busy)
        .onChange((on: boolean) => this.setting(option.key, on, personal))
    }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: 14, right: 12, top: 8, bottom: 8 })
    Divider().strokeWidth(0.55).color($r('app.color.ui_border')).margin({ left: 16, right: 16 })
  }

  @Builder
  private sectionTitle(title: string) {
    Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
      .width('100%').padding({ left: 4, top: 19, right: 4, bottom: 9 })
  }

  private settingGroup(reading: boolean): CloudOption[] {
    const list = this.pane === 'fields' && this.current() ? CloudDisplay.options(this.current()!.data) : CloudDisplay.CONTENT;
    return list.filter((o: CloudOption): boolean => ['progress', 'bookmarks', 'notes', 'finished'].includes(o.key) === reading);
  }

  @Builder
  private settings(device: CloudDevice) {
    Column() {
      this.option(this.pane === 'fields' ? 34 : 19, this.pane === 'fields' ? this.current()?.data.title || '本书设置' :
        device.name || '本机', (this.pane === 'fields' ? '仅对 ' + device.name + ' 有效。未单独设置的项目跟随设备。' :
          '更改默认设置不会改写单书的独立设置。') + (device.id !== this.view.me ? '下次在目标设备同步时生效。' : ''))
    }.group()
    this.sectionTitle('书籍与漫画')
    Column() {
      ForEach(this.settingGroup(false), (option: CloudOption) => { this.toggle(option) }, (o: CloudOption): string => o.key)
    }.group()
    this.sectionTitle('阅读数据')
    Column() {
      ForEach(this.settingGroup(true), (option: CloudOption) => { this.toggle(option) }, (o: CloudOption): string => o.key)
      if (this.pane === 'settings' && device.id === this.view.me) { this.toggle(CloudDisplay.PRIVATE[2], true) }
    }.group()
    if (this.pane === 'settings') {
      this.sectionTitle('偏好与资料')
      Column() {
        if (device.id === this.view.me) {
          this.toggle(CloudDisplay.PRIVATE[0], true)
          this.toggle(CloudDisplay.PRIVATE[1], true)
        }
        ForEach(CloudDisplay.PREFERENCES, (option: CloudOption) => { this.toggle(option) }, (o: CloudOption): string => o.key)
      }.group()
      this.sectionTitle('传输方式')
      Column() {
        this.toggle(new CloudOption('auto', '前台自动同步', '进入书架后合并近期变动，后台不持续运行'))
        this.toggle(new CloudOption('wifi', '仅在 Wi-Fi 下传输正文', '目录和进度仍可能使用移动网络'))
        if (device.id === this.view.me) { this.toggle(CloudDisplay.PRIVATE[3], true) }
      }.group()
    }
    Row({ space: 8 }) {
      if (this.pane === 'fields') {
        Column() { this.button('跟随设备', () => this.saveSettings(true)) }.layoutWeight(1)
      }
      Column() { this.button('保存设置', () => this.saveSettings(), true) }.layoutWeight(1)
    }.width('100%').margin({ top: 16 })
  }

  @Builder
  private optionsPanel() {
    if (this.pane === 'more') { this.more() }
    else if (this.pane === 'guide') { this.guide() }
    else if (this.pane === 'filters') {
      this.option(34, '类型', CLOUD_TYPES[this.kind], () => this.showPane('kind'))
      if (this.bins().length > 1) { this.option(35, '状态', this.bins()[this.scope], () => this.showPane('scope')) }
      this.option(16, '排序', CLOUD_SORTS[this.order], () => this.showPane('order'))
      this.option(9, '重置筛选与搜索', '', () => { this.resetFilters(); this.showing = false; })
    } else if (['scope', 'kind', 'order'].includes(this.pane)) {
      ForEach(this.optionsForFilter(), (choice: string, i: number) => {
        this.option(this.selectedFilter() === i ? 23 : -1, choice, '', () => this.choose(i))
      }, (choice: string): string => choice)
    } else if (this.pane === 'device' && this.device()) { this.deviceMenu(this.device()!) }
    else if (this.pane === 'destinations') {
      ForEach(this.devices().filter((device: CloudDevice): boolean => !device.removed), (device: CloudDevice) => {
        this.option(device.id === this.view.me ? 19 : 26, device.name + (device.id === this.view.me ? ' · 本机' : ''),
          device.selected.size + ' 本', () => { this.deviceId = device.id; this.showPane('target'); })
      }, (device: CloudDevice): string => device.id)
    } else if (this.pane === 'book' || this.pane === 'target') { this.bookOptions() }
    else if (this.pane === 'conflict' && this.current()) { this.resolveOptions(this.current()!) }
    else if (this.pane === 'remove') {
      if (this.local()) { this.option(19, '仅移除本机同步副本', '保留云端版本', () => this.bookCommand('removeLocal')) }
      this.option(28, '移出云端，保留本机', '30 天内可恢复', () => this.confirmBatch('trash','cloud'))
      this.option(8, '从全部设备移除', '仅移除已验证可恢复的同步副本', () => this.confirmBatch('trash','all'))
    }
  }

  @Builder
  private sheetContent() {
    Column() {
      Row() {
        Text(this.paneTitle()).fontSize(22).fontFamily('serif').fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          .layoutWeight(1).padding({ left: 4, right: 8, top: 6, bottom: 6 }).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        InkTool({ symbol: 8, label: '关闭', plain: true, run: () => { this.showing = false; } })
      }.width('100%').margin({ bottom: 10 })
      if (this.pane === 'rename') {
        TextInput({ text: this.deviceName, placeholder: '例如 我的平板' }).height(48).fontSize(15)
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent())
          .backgroundColor($r('app.color.ui_surface')).borderRadius(14).maxLength(40).margin({ bottom: 12 })
          .onChange((name: string) => { this.deviceName = name; })
        this.button('保存名称', () => {
          if (this.deviceName.trim()) this.saveSettings();
          else this.getUIContext().getPromptAction().showToast({ message: '请填写设备名称' });
        }, true)
      } else if ((this.pane === 'settings' || this.pane === 'fields') && this.device()) {
        this.settings(this.device()!)
      } else {
        Column() { this.optionsPanel() }.group()
        if (this.pane === 'guide') {
          Column() { this.button('知道了', () => { this.showing = false; }, true) }.width('100%').margin({ top: 14 })
        }
      }
    }.width('100%').padding({ top: 6, left: 16, right: 16, bottom: 18 })
      .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
        .animation({ duration: 190, curve: Curve.EaseOut }))
  }

  @Builder
  private sheet() {
    Column() {
      Column() {
        Row().width(36).height(4).borderRadius(2).opacity(0.45)
          .backgroundColor($r('app.color.ui_text_muted')).margin({ top: 10, bottom: 4 })
        ForEach([this.pane], (name: string) => {
          Scroll() { this.sheetContent() }.width('100%').constraintSize({ maxHeight: this.surfaceHeight * 0.8 })
        }, (name: string): string => name)
      }.width('100%').constraintSize({ maxWidth: 560 }).borderRadius(26).clip(true)
        .backgroundColor($r('app.color.ui_background'))
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  build() {
    Column() {
      this.heading()
      Scroll(this.scroller) {
        Column({ space: 8 }) {
          ForEach([this.page + '-' + this.generation], (revision: string) => {
            this.rowsContent()
          }, (revision: string): string => revision)
        }.width('100%').padding({ bottom: 26 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
      this.selection()
    }.width('100%').height('100%').padding({ top: 20, bottom: 8,
      left: Math.max(14, (this.surfaceWidth - 640) / 2), right: Math.max(14, (this.surfaceWidth - 640) / 2) })
      .backgroundColor($r('app.color.ui_background'))
      .onAreaChange((_: Area, area: Area) => {
        this.surfaceWidth = Number(area.width) || 360;
        this.surfaceHeight = Number(area.height) || 720;
      })
      .bindSheet($$this.showing, this.sheet(), discoverySheet(SheetSize.FIT_CONTENT))
  }
}
