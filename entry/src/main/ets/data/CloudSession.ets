import { common } from '@kit.AbilityKit';
import { StorageIO } from './StorageIO';
import { connection } from '@kit.NetworkKit';
import { BookRecord, LibrarySnapshot, WebDavConfig } from '../model/Models';
import { CloudDav } from './CloudDav';
import { CloudBooks } from './CloudBooks';
import { CloudBook, CloudData, CloudDevice, CloudEvent, CloudLedger } from './CloudLedger';
import { CloudMerge, BookBase } from './CloudMerge';
import { CloudIdentity } from './CloudIdentity';
import { CloudLegacy } from './CloudLegacy';
import { CloudExtras, ExtraState } from './CloudExtras';
import { LibraryStore } from './LibraryStore';
import { WebDavClient } from './WebDavSyncService';

export class CloudAction {
  op: string;
  ids: string[];
  mode: string;
  target: string = '';
  stamps: Map<string,string> = new Map<string,string>();
  stamp: string = '';
  version: string = '';
  images: boolean = false;
  data: CloudData = new CloudData();
  allow: Record<string,boolean> = {};
  constructor(op: string,ids: string[] = [],mode: string = '') {
    this.op = op;
    this.ids = ids;
    this.mode = mode;
  }
}

export class CloudJob {
  book: string = '';
  local: string = '';
  mode: string = '';
  images: boolean = false;
  title: string = '';
  automatic?: boolean;
  requestedAtSeq?: number;
  expected?: string;
  batch?: string;
}

export class CloudState {
  enabled: boolean = false;
  auto: boolean = false;
  bookBase: Record<string,BookBase> = {};
  conflicts: Record<string,string[]> = {};
  extras: ExtraState = new ExtraState();
  queued: CloudJob[] = [];
  handled: string[] = [];
  imageBooks: string[] = [];
  known: string[] = [];
  excluded: string[] = [];
  last: number = 0;
  sequence?: number;
}

export class CloudView {
  ledger: CloudLedger = new CloudLedger();
  local: BookRecord[] = [];
  state: CloudState = new CloudState();
  me: string = '';
  legacy: CloudLegacy = new CloudLegacy();
  message: string = '';
  waiting: boolean = false;
  device(): CloudDevice | undefined { return this.ledger.devices.get(this.me); }
  conflicts(id: string): string[] {
    const list = this.state.conflicts[id] ?? [];
    if (this.ledger.books.get(id)?.conflict() && !list.includes('progress')) return list.concat(['progress']);
    return list;
  }

  static token(book: CloudBook): string {
    return CloudLedger.digest(book.data) + ':' + book.heads.map((e: CloudEvent): string => e.id).join(',') +
      ':' + (book.trash?.id ?? '');
  }
}

export class CloudSession {
  private static busy: boolean = false;
  private context: common.UIAbilityContext;
  private account: string;
  private dir: string;
  private dav: CloudDav;
  private books: CloudBooks;
  private wifi: () => boolean;
  private state: CloudState = new CloudState();
  private shelf: LibrarySnapshot = new LibrarySnapshot();
  private me: string = '';
  private stateFile: string = '';
  private before: string = '';
  private message: string = '';
  private waiting: boolean = false;
  private legacy: CloudLegacy = new CloudLegacy();
  private kept: string[] = [];

  constructor(context: common.UIAbilityContext,config: WebDavConfig,client?: WebDavClient,wifi?: () => boolean) {
    this.context = context;
    this.account = CloudIdentity.account(config);
    this.dir = LibraryStore.rootDir(context) + '/cloud/' + this.account;
    this.dav = new CloudDav(client ?? new WebDavClient(config),this.dir + '/events');
    this.books = new CloudBooks(context,this.dav);
    this.wifi = wifi ?? CloudSession.onWifi;
  }

  static onWifi(): boolean {
    try {
      const networks = connection.getNetCapabilitiesSync(connection.getDefaultNetSync()).bearerTypes;
      return networks.includes(connection.NetBearType.BEARER_WIFI) || networks.includes(connection.NetBearType.BEARER_ETHERNET);
    } catch (_) { return false; }
  }

  static running(): boolean { return CloudSession.busy; }
  cancel(): void { this.dav.cancel(); }

  private load(create: boolean): void {
    this.shelf = LibraryStore.load(this.context);
    this.before = JSON.stringify(this.shelf);
    this.me = CloudIdentity.id(this.account,this.shelf.cloudEpoch,create);
    this.state = new CloudState();
    this.stateFile = '';
    if (!this.me) return;
    this.stateFile = this.dir + '/' + this.me + '.json';
    if (StorageIO.exists(this.stateFile)) {
      const text = StorageIO.readText(this.stateFile);
      let state: CloudState;
      try {
        state = JSON.parse(text) as CloudState;
      } catch (_) {
        throw new Error('本机同步记录损坏，已保留原队列。请先检查恢复点');
      }
      if (!state || !Array.isArray(state.queued) || !state.bookBase || !state.extras || !state.conflicts) throw new Error('本机同步记录不完整，请先检查恢复点');
      this.state = state;
    }
  }

  private save(): void {
    if (this.stateFile) LibraryStore.writeAtomic(this.stateFile,JSON.stringify(this.state));
  }

  private assertCurrent(): void {
    this.dav.check();
    if (LibraryStore.load(this.context).revision !== this.shelf.revision) throw new Error('同步期间书架有变化，已保留本机修改，请刷新后重试');
  }

  private commit(): void {
    this.assertCurrent();
    if (this.before !== JSON.stringify(this.shelf)) {
      LibraryStore.commit(this.context,this.shelf,'cloud');
      this.before = JSON.stringify(this.shelf);
    }
    this.save();
  }

  private view(): CloudView {
    const result = new CloudView();
    result.local = this.shelf.books.filter(CloudBooks.eligible);
    result.me = this.me;
    result.ledger = this.dav.ledger;
    result.state = this.state;
    result.legacy = this.legacy;
    result.waiting = this.waiting;
    result.message = this.message || (this.waiting ? '等待 Wi-Fi 后传输正文，已保留待传任务' : '操作已完成');
    if (this.kept.length) result.message = '已保留 ' + this.kept.length + ' 本有改动或无法确认可恢复的本机书籍';
    return result;
  }

  offline(): CloudView {
    this.load(false);
    this.message = '可离线查看和取消待传任务';
    return this.view();
  }

  async run(action: CloudAction): Promise<CloudView> {
    if (CloudSession.busy) throw new Error('书架正在同步，请稍候');
    CloudSession.busy = true;
    try {
      this.message = '';
      this.waiting = false;
      this.kept = [];
      this.legacy = new CloudLegacy();
      this.load(action.op === 'enable');
      const preview = ['refresh','preview'].includes(action.op);
      if (action.op === 'cancel') {
        this.state.queued = this.state.queued.filter((job: CloudJob): boolean => !action.ids.includes(job.book));
        this.save();
        this.message = '待传任务已取消，两端副本保留';
        return this.view();
      }
      if (action.op !== 'enable' && !preview && (!this.me || !this.state.enabled)) throw new Error('请先预览并在本机启用新版同步');
      if (action.op === 'automatic' && (!this.state.auto || CloudIdentity.active() !== this.account)) return this.view();
      if (['upload','download'].includes(action.op)) this.queue(action);
      if (action.op === 'select' && action.mode === 'stop' && (!action.target || action.target === this.me)) {
        // Revoke the queued intent even if the network drops during the stop request.
        this.state.queued = this.state.queued.filter((job: CloudJob): boolean => !action.ids.includes(job.book));
        this.save();
      }
      // An enabled account already has its directories. Automatic checks are read-only
      // until there is an actual change to publish.
      await this.dav.open(!preview,action.op !== 'automatic');
      if (preview) {
        if (action.op === 'preview') await this.legacy.preview(this.dav);
        if (this.state.enabled) {
          this.state.sequence = this.dav.ledger.seq;
          this.save();
        }
        this.message = this.state.enabled ? '云端书架已刷新' : '只读预览，尚未登记本机或上传书籍';
        return this.view();
      }
      if (action.op === 'enable') {
        const device = this.dav.ledger.devices.get(this.me);
        if (!device || device.removed) {
          const info = new CloudData();
          info.name = action.data.name?.trim().slice(0,40) || '我的鸿蒙设备';
          info.removed = false;
          info.paused = false;
          await this.send('device',this.me,info);
        }
        CloudIdentity.choose(this.account);
        this.state.enabled = true;
        this.state.known = this.shelf.books.map((b: BookRecord): string => b.id);
        this.message = '已登记本机。仅同步选中的书籍，旧清单保留且不再跟随更新';
      }
      if (CloudIdentity.active() !== this.account) {
        this.state.known = this.shelf.books.map((b: BookRecord): string => b.id);
        CloudIdentity.activate(this.account);
      }
      const me = this.device();
      if ((me.removed || me.paused) && action.op !== 'device') throw new Error('此设备已暂停或移除，请先在设备页恢复');
      if (action.op === 'automatic' && !me.options.auto) {
        this.state.auto = false;
        this.save();
        return this.view();
      }
      if (action.op !== 'enable') await this.execute(action);
      const current = this.device();
      this.state.auto = !!current.options.auto && !current.removed && !current.paused;
      this.state.last = Date.now();
      this.state.sequence = this.dav.ledger.seq;
      this.commit();
      return this.view();
    } finally { CloudSession.busy = false; }
  }

  private device(): CloudDevice {
    const device = this.dav.ledger.devices.get(this.me);
    if (!device) throw new Error('没有找到本机登记信息，请核对账号后重新启用');
    return device;
  }

  private book(id: string, stamp: string = ''): CloudBook {
    const b = this.dav.ledger.books.get(id);
    if (!b || b.trash) throw new Error('云端书籍已移入回收站或不存在');
    if (stamp && stamp !== CloudView.token(b)) throw new Error('另一台设备已更新这本书，请刷新并重新确认');
    return b;
  }

  private async send(kind: string,target: string,data: CloudData): Promise<void> {
    this.assertCurrent();
    const event = this.dav.ledger.event(this.me,kind,target,data);
    const path = this.dir + '/' + this.me + '.pending';
    // Retry only the same intent, preserving the original ID and bytes.
    if (StorageIO.exists(path)) {
      const bytes = StorageIO.readText(path);
      let pending: CloudEvent;
      try {
        pending = JSON.parse(bytes) as CloudEvent;
        if (!pending || !CloudLedger.UUID.test(pending.id)) throw new Error('待发记录编号无效');
      } catch (_) {
        throw new Error('本机待发记录损坏，已保留原文件并停止同步');
      }
      const previous = this.dav.ledger.events.find((e: CloudEvent): boolean => e.id === pending.id);
      if (previous && JSON.stringify(previous) !== JSON.stringify(pending)) throw new Error('之前的同步事件与远端不符');
      if (!previous && pending.device === this.me && pending.kind === kind && pending.target === target &&
        CloudLedger.digest(pending.data) === CloudLedger.digest(data) &&
        CloudLedger.digest(pending.parents) === CloudLedger.digest(event.parents) &&
        CloudLedger.digest(pending.annotationBase) === CloudLedger.digest(event.annotationBase) &&
        !['trash','restore','revert'].includes(kind)) {
        await this.dav.append(pending,bytes);
        StorageIO.remove(path);
        return;
      }
    }
    LibraryStore.writeAtomic(path,JSON.stringify(event));
    await this.dav.append(event);
    StorageIO.remove(path);
  }

  private static without<T>(record: Record<string,T>, id: string): Record<string,T> {
    const result: Record<string,T> = {};
    Object.keys(record).forEach((key: string): void => { if (key !== id) result[key] = record[key]; });
    return result;
  }

  private queue(action: CloudAction): void {
    if (!action.ids.length) throw new Error('请至少选择一本书');
    const batch = Date.now().toString() + '-' + Math.random().toString(36).substring(2);
    for (const id of Array.from(new Set<string>(action.ids))) {
      const task = new CloudJob();
      task.images = action.images;
      task.requestedAtSeq = this.state.sequence ?? 0;
      if (action.op === 'upload') {
        const book = this.shelf.books.find((b: BookRecord): boolean => b.id === id);
        if (!book || !CloudBooks.eligible(book)) throw new Error('这本书暂不支持同步');
        if ((CloudBooks.imageBook(book) || book.fileType === 'epub-comic') && !task.images) throw new Error('请明确允许上传本地漫画图片');
        CloudBooks.identify(this.shelf,book);
        task.mode = action.mode === 'sync' ? 'sync' : 'once';
        task.book = book.syncId;
        task.title = book.title;
        task.local = id;
        task.expected = action.stamps.get(id);
        if (task.expected) task.batch = batch;
      } else {
        if (!CloudLedger.validId(id)) throw new Error('书籍编号无效');
        task.mode = 'download';
        task.book = id;
        task.title = this.dav.ledger.books.get(id)?.data.title || '云端副本';
      }
      this.state.queued = this.state.queued.filter((job: CloudJob): boolean => job.book !== task.book);
      this.state.queued.push(task);
    }
    this.commit();
  }

  private canTransfer(d: CloudData): boolean {
    if (d.content?.publicComic || (d.fileType === 'remote-manga' && !d.archive)) return true;
    if (!this.device().options.wifi || this.wifi()) return true;
    this.waiting = true;
    return false;
  }

  private async assign(target: string, ids: string[], on: boolean): Promise<void> {
    const device = this.dav.ledger.devices.get(target);
    if (!device || device.removed) throw new Error('设备已移除');
    const data = new CloudData();
    data.ids = ids.filter((id: string): boolean => device.selected.has(id) !== on);
    if (on) ids.forEach((id: string): void => { this.book(id); });
    data.on = on;
    if (data.ids.length) await this.send('select',target,data);
    if (target === this.me) {
      if (!on) this.state.queued = this.state.queued.filter((job: CloudJob): boolean => !ids.includes(job.book));
      for (const id of ids) {
        if (on) this.state.excluded = this.state.excluded.filter((key: string): boolean => key !== id);
        else {
          if (!this.state.excluded.includes(id)) this.state.excluded.push(id);
          this.state.imageBooks = this.state.imageBooks.filter((key: string): boolean => key !== id);
        }
      }
    }
  }

  private remember(local: BookRecord,remote: CloudBook,fields: string[]): void {
    const base = this.state.bookBase[remote.id] ?? new BookBase();
    base.localId = local.id;
    CloudMerge.remember(base,CloudBooks.snapshot(this.shelf,local,fields),remote,fields);
    this.state.bookBase[remote.id] = base;
  }

  private async transfer(job: CloudJob): Promise<boolean> {
    const id = job.book;
    const cloud = this.dav.ledger.books.get(id);
    if (cloud?.trash) throw new Error('所选书籍在回收站，请恢复后重试或取消该任务');
    const local = this.shelf.books.find((b: BookRecord): boolean => b.syncId === id);
    if (job.mode === 'download') {
      if (local) return true;
      const remote = this.book(id);
      if (!this.canTransfer(remote.data)) return false;
      const fields = this.device().fields(id,remote.data);
      if (!fields.includes('content')) fields.push('content');
      if (remote.conflict()) {
        this.state.conflicts[id] = ['progress'];
        const position = fields.indexOf('progress');
        if (position >= 0) fields.splice(position,1);
      }
      const saved = await this.books.install(this.shelf,id,remote.data,fields);
      this.remember(saved,remote,fields);
      this.forgetDeletion(id);
      return true;
    }
    if (!local || local.id !== job.local || !CloudBooks.eligible(local)) throw new Error('待传的本机书籍不存在或已更换，请取消此任务');
    if ((CloudBooks.imageBook(local) || local.fileType === 'epub-comic') && !job.images) throw new Error('上传本地漫画需要授权');
    if (!this.canTransfer(CloudBooks.header(local))) return false;
    if (job.images && job.mode === 'sync' && !this.state.imageBooks.includes(id)) this.state.imageBooks.push(id);
    if (!cloud) {
      CloudBooks.identify(this.shelf,local);
      const fields = this.device().fields(id,CloudBooks.header(local));
      if (!fields.includes('content')) fields.push('content');
      const data = CloudBooks.snapshot(this.shelf,local,fields);
      await this.books.publish(local,data);
      // A disconnect can follow a successful PUT. Persist the verified digest while
      // the original transfer and the same local ID are still in the queue.
      this.commit();
      await this.send('book',id,data);
      this.remember(local,this.book(id),fields);
    } else await this.one(id,'',true);
    await this.assign(this.me,[id],job.mode === 'sync');
    return true;
  }

  private forgetDeletion(id: string): void {
    this.shelf.syncTombstones = this.shelf.syncTombstones.filter((t): boolean =>
      t.type !== 'book' || t.syncId !== id || t.account !== this.account);
  }

  private reserveIds(local: BookRecord): void {
    const unassigned = !local.syncId || this.shelf.notes.some((n): boolean => n.bookId === local.id && !n.syncId) ||
      this.shelf.bookmarks.some((m): boolean => m.bookId === local.id && !m.syncId);
    CloudBooks.identify(this.shelf,local);
    if (unassigned) this.commit();
  }

  private async one(id: string, prefer: string = '', explicit: boolean = false): Promise<void> {
    let remote = this.book(id);
    let fields = this.device().fields(id,remote.data);
    if (explicit && !fields.includes('content')) fields.push('content');
    const removed = new Set<string>(this.shelf.syncTombstones.filter((t): boolean =>
      t.account === this.account).map((t): string => t.type + ':' + t.syncId));
    let local = this.shelf.books.find((book: BookRecord): boolean => book.syncId === id);
    if (!local && !explicit && removed.has('book:' + id)) {
      await this.assign(this.me,[id],false);
      return;
    }
    if (!local) {
      if (!fields.includes('content') || !this.canTransfer(remote.data)) return;
      if (remote.conflict()) {
        fields = fields.filter((f: string): boolean => f !== 'progress');
        this.state.conflicts[id] = ['progress'];
      }
      local = await this.books.install(this.shelf,id,remote.data,fields);
      this.remember(local,remote,fields);
      this.forgetDeletion(id);
      return;
    }
    if (!CloudBooks.eligible(local)) throw new Error('本机书籍暂不可同步，已保留原书');
    this.reserveIds(local);
    const base = this.state.bookBase[id] ?? new BookBase();
    if (base.localId && base.localId !== local.id) throw new Error('已更换本机副本，请检查书籍身份');
    const here = CloudBooks.snapshot(this.shelf,local,fields);
    if (fields.includes('content') && !here.content?.publicComic && !here.content?.contentHash) {
      if (!this.canTransfer(here)) return;
      if (!explicit && (here.archive || local.fileType === 'epub-comic') && !this.state.imageBooks.includes(id)) {
        this.state.conflicts[id] = ['content'];
        return;
      }
      if (!base.fields['content'] || base.fields['content'].there !== CloudLedger.digest(remote.data.content)) {
        this.state.conflicts[id] = ['content'];
        return;
      }
    }
    const merged = new CloudMerge(here,remote,base,fields,removed,prefer);
    if (merged.blocked.length) this.state.conflicts[id] = merged.blocked;
    else this.state.conflicts = CloudSession.without(this.state.conflicts,id);
    if (merged.blocked.includes('content')) return;
    if (merged.patch.content || merged.pull.includes('content')) {
      if (!this.canTransfer(remote.data)) return;
      if (merged.patch.content) {
        if (!explicit && (here.archive || local.fileType === 'epub-comic') && !this.state.imageBooks.includes(id)) {
          this.state.conflicts[id] = ['content'];
          return;
        }
        await this.books.publish(local,merged.patch,remote.data.content);
      }
    }
    if (CloudMerge.modified(merged.patch)) {
      await this.send('book',id,merged.patch);
      remote = this.book(id);
    }
    if (merged.pull.length) local = await this.books.install(this.shelf,id,remote.data,merged.pull);
    this.remember(local,remote,fields.filter((field: string): boolean => !merged.blocked.includes(field)));
  }

  private revoked(job: CloudJob): boolean {
    if (job.automatic && (!this.device().options.newBooks || !this.state.extras.allow.newBooks)) return true;
    if (this.dav.ledger.books.get(job.book)?.trash) return true;
    if (job.mode !== 'sync' || this.device().selected.has(job.book)) return false;
    return this.dav.ledger.events.some((e: CloudEvent): boolean =>
      e.seq > (job.requestedAtSeq ?? 0) && ((e.kind === 'select' && e.target === this.me &&
        !e.data.on && !!e.data.ids?.includes(job.book)) || (e.kind === 'trash' && e.target === job.book)));
  }

  private async drain(only: string[] = []): Promise<void> {
    // Validate the whole confirmed selection against the fresh ledger, including after a retry.
    const stale = new Set<string>();
    for (const job of this.state.queued) {
      if (!job.batch || !job.expected || (only.length && !only.includes(job.local))) continue;
      const book = this.dav.ledger.books.get(job.book);
      if (job.expected !== (book ? CloudView.token(book) : 'absent')) stale.add(job.batch);
    }
    if (stale.size > 0) {
      this.state.queued = this.state.queued.filter((j):boolean => !j.batch || !stale.has(j.batch));
      this.save();
      throw new Error('另一台设备已更新书籍，本批剩余上传已停止。请刷新后重新确认');
    }
    for (const job of this.state.queued.slice()) {
      if (only.length && !only.includes(job.book) && !only.includes(job.local)) continue;
      if (this.revoked(job)) {
        this.state.queued = this.state.queued.filter((other: CloudJob): boolean => other.book !== job.book);
        if (!this.state.excluded.includes(job.book)) this.state.excluded.push(job.book);
        this.message = '书单或授权已更改，已取消对应的待传任务';
        this.save();
        continue;
      }
      if (await this.transfer(job)) {
        this.state.queued = this.state.queued.filter((other: CloudJob): boolean => other.book !== job.book);
        this.commit();
      }
    }
  }

  private async safeRemove(remote: CloudBook, fromOther: boolean): Promise<boolean> {
    const id = remote.id;
    const local = this.shelf.books.find((b: BookRecord): boolean => b.syncId === id);
    if (!local) return true;
    const base = this.state.bookBase[id];
    if (!base || base.localId !== local.id || this.state.conflicts[id]?.length || remote.conflict() ||
      !CloudBooks.eligible(local) || !CloudMerge.unchanged(base,CloudBooks.snapshot(this.shelf,local)) ||
      this.state.queued.some((q: CloudJob): boolean => q.book === id) ||
      (fromOther && !remote.restorable()) || !this.canTransfer(remote.data)) return false;
    if ((!base.fields['notes'] && this.shelf.notes.some((n): boolean => n.bookId === local.id)) ||
      (!base.fields['bookmarks'] && this.shelf.bookmarks.some((n): boolean => n.bookId === local.id)) ||
      (!base.fields['pin'] && local.pinnedAt > 0) || (!base.fields['finished'] && local.finishedAt > 0) ||
      (!base.fields['progress'] && (local.currentChapterIndex > 0 || local.currentPageIndex > 0 || !!local.position?.offset)) ||
      (!base.fields['category'] && local.category !== '未分类')) return false;
    const c = CloudBooks.validate(id,remote.data);
    if (!c.publicComic && c.contentHash !== local.syncContentHash) return false;
    const scratch = new LibrarySnapshot();
    const verified = await this.books.install(scratch,id,remote.data,['content']);
    if (verified.chapterFilePath) LibraryStore.deleteBookFiles(this.context,verified.id);
    this.shelf.books = this.shelf.books.filter((b: BookRecord): boolean => b.id !== local.id);
    this.shelf.notes = this.shelf.notes.filter((m): boolean => m.bookId !== local.id);
    this.shelf.bookmarks = this.shelf.bookmarks.filter((m): boolean => m.bookId !== local.id);
    this.state.bookBase = CloudSession.without(this.state.bookBase,id);
    this.state.conflicts = CloudSession.without(this.state.conflicts,id);
    return true;
  }

  private async resolve(a: CloudAction): Promise<void> {
    const id = a.ids[0];
    const b = this.book(id,a.stamp);
    const local = this.shelf.books.find((book: BookRecord): boolean => book.syncId === id);
    if (!local || !a.stamp || !['local','cloud'].includes(a.mode)) throw new Error('请重新核对冲突详情');
    this.reserveIds(local);
    if (this.state.conflicts[id]?.includes('content')) {
      if (!this.canTransfer(b.data)) return;
      // The choice is about the edition, not authority over annotations or progress.
      // Record only its new content base, then perform a normal per-field merge.
      const fields = ['content'];
      if (a.mode === 'cloud') {
        const installed = await this.books.install(this.shelf,id,b.data,fields);
        this.remember(installed,b,fields);
      } else {
        if ((CloudBooks.imageBook(local) || local.fileType === 'epub-comic') && !a.images) throw new Error('上传漫画需要单独确认');
        const data = CloudBooks.snapshot(this.shelf,local,fields);
        await this.books.publish(local,data,b.data.content);
        await this.send('book',id,data);
        this.remember(local,this.book(id),fields);
      }
      this.state.conflicts = CloudSession.without(this.state.conflicts,id);
      await this.one(id);
      this.message = this.state.conflicts[id]?.length ? '正文已处理，请再选择阅读位置' : '正文已处理，其他内容按单书设置合并';
    } else {
      const data = new CloudData();
      if (a.mode === 'local') data.progress = CloudBooks.snapshot(this.shelf,local,['progress']).progress;
      else {
        data.progress = a.version ? b.heads.find((h: CloudEvent): boolean => h.id === a.version)?.data.progress : b.data.progress;
        if (!data.progress) throw new Error('找不到所选进度，请刷新');
        const chosen = JSON.parse(JSON.stringify(b.data)) as CloudData;
        chosen.progress = data.progress;
        await this.books.install(this.shelf,id,chosen,['progress']);
      }
      await this.send('book',id,data);
      this.remember(local,this.book(id),['progress']);
      this.state.conflicts = CloudSession.without(this.state.conflicts,id);
    }
  }
  private async sync(): Promise<void> {
    await this.drain();
    for (const remote of Array.from(this.dav.ledger.books.values())) {
      if (remote.trash?.data.all === true && this.state.bookBase[remote.id] && !this.state.handled.includes(remote.trash.id)) {
        if (!(await this.safeRemove(remote,true))) this.kept.push(remote.id);
        this.state.handled.push(remote.trash.id);
      }
    }
    const handled = new Set<string>();
    for (const id of Array.from(this.device().selected)) {
      if (this.state.queued.some((job: CloudJob): boolean => job.book === id)) continue;
      await this.one(id);
      handled.add(id);
    }
    const options = this.device().options;
    if (options.newBooks && this.state.extras.allow.newBooks) {
      const known = new Set<string>(this.state.known);
      for (const local of this.shelf.books) {
        if (known.has(local.id) || handled.has(local.syncId) || !CloudBooks.eligible(local) ||
          this.state.queued.some((task: CloudJob): boolean => task.local === local.id) ||
          this.state.excluded.includes(local.syncId) || this.dav.ledger.books.has(local.syncId) ||
          CloudBooks.imageBook(local) || local.fileType === 'epub-comic') continue;
        if (!this.device().fields(local.syncId,CloudBooks.header(local)).includes('content')) continue;
        CloudBooks.identify(this.shelf,local);
        const job = new CloudJob();
        job.local = local.id;
        job.book = local.syncId;
        job.title = local.title;
        job.mode = 'sync';
        job.automatic = true;
        job.requestedAtSeq = this.dav.ledger.seq;
        if (!(await this.transfer(job)) && !this.state.queued.some((j: CloudJob): boolean => j.book === job.book)) this.state.queued.push(job);
      }
    }
    const priorBooks = new Set<string>(this.state.known);
    this.state.known = this.shelf.books.filter((b: BookRecord): boolean => b.downloadComplete || priorBooks.has(b.id))
      .map((b: BookRecord): string => b.id);
    await CloudExtras.sync(this.context,this.shelf,this.account,this.dav,this.device(),this.state.extras,
      async (kind: string,data: CloudData): Promise<void> => {
        if (kind === 'statistics') this.commit();
        await this.send(kind,this.me,data);
      });
    if (Object.keys(this.state.conflicts).length) this.message = '已同步无冲突项目。请在冲突页选择要保留的版本';
    else if (!this.waiting && !this.message) this.message = '已按本机书单完成同步，共 ' + this.device().selected.size + ' 本';
  }

  private async configure(a: CloudAction): Promise<void> {
    const target = a.target || this.me;
    if (!this.dav.ledger.devices.get(target)) throw new Error('找不到这台设备');
    const patch = new CloudData();
    const options: Record<string,boolean> = {};
    if (a.op === 'device') {
      patch.name = a.data.name?.trim().slice(0,40);
      patch.paused = a.data.paused;
      patch.removed = a.data.removed;
      if (target === this.me) {
        for (const key of ['name','avatar','statistics','newBooks']) {
          if (typeof a.allow[key] === 'boolean') this.state.extras.allow[key] = a.allow[key];
        }
        const allow = this.state.extras.allow;
        options['profile'] = !!allow.name || !!allow.avatar;
        options['statistics'] = !!allow.statistics;
        options['newBooks'] = !!allow.newBooks;
        if (options['newBooks'] && !this.device().options.newBooks) this.state.known = this.shelf.books.map((b: BookRecord): string => b.id);
        if (!options['newBooks']) this.state.queued = this.state.queued.filter((job: CloudJob): boolean => !job.automatic);
        if (patch.removed) this.state.queued = [];
      }
    } else {
      patch.id = a.ids[0];
      this.book(patch.id);
    }
    for (const key of CloudLedger.OPTIONS) {
      if (CloudLedger.PRIVATE.includes(key) || (a.op === 'options' && ['auto','wifi'].includes(key))) continue;
      const value = a.data.options?.[key];
      if (typeof value === 'boolean') options[key] = value;
    }
    patch.options = options;
    await this.send(a.op,target,patch);
    this.message = a.op === 'options' ? '单书同步内容已更新' : '设备设置已保存';
  }

  private async execute(a: CloudAction): Promise<void> {
    const ids = Array.from(new Set<string>(a.ids));
    if (a.op === 'device' || a.op === 'options') await this.configure(a);
    else if (a.op === 'sync' || a.op === 'automatic') await this.sync();
    else if (a.op === 'upload' || a.op === 'download') {
      await this.drain(ids);
      if (!this.waiting && !this.message) this.message = a.op === 'download' ? '已保留本机副本，未改变持续同步选择' :
        a.mode === 'sync' ? '已加入持续同步' : '已上传一次。本机不再持续同步这些书';
    } else if (a.op === 'select') {
      const target = a.target || this.me;
      await this.assign(target,ids,a.mode === 'sync');
      if (target === this.me && a.mode === 'sync') {
        for (const id of ids) {
          this.forgetDeletion(id);
          await this.one(id);
        }
      }
      if (!this.waiting) this.message = target !== this.me ? '设备书单已更新，下次同步生效' :
        a.mode === 'sync' ? '已加入本机书单' : '已停止同步，保留两端副本';
    } else if (a.op === 'migrate') {
      await this.legacy.preview(this.dav);
      if (!a.stamp || a.stamp !== this.legacy.stamp()) throw new Error('旧清单已更改，请重新预览');
      for (const id of ids) {
        const data = this.legacy.books.get(id);
        if (!data || this.dav.ledger.books.has(id)) throw new Error('此书已导入或已删除，请刷新后重试');
        if (!this.canTransfer(data)) return;
        const temp = await this.books.install(new LibrarySnapshot(),id,data,['content'],true);
        try {
          if (!temp.syncContentHash && !data.content?.publicComic) await this.books.publish(temp,data);
          await this.send('import',id,data);
        } finally {
          if (temp.chapterFilePath) LibraryStore.deleteBookFiles(this.context,temp.id);
        }
      }
      this.message = '已迁移所选书籍，旧清单未改动。可再为各设备分配书籍';
    } else if (a.op === 'removeLocal') {
      for (const id of ids) {
        if (!await this.safeRemove(this.book(id),false)) throw new Error('本机有未同步改动或云端不可恢复，已保留副本');
        await this.assign(this.me,[id],false);
      }
    } else if (a.op === 'trash') {
      if (!ids.length || !['cloud','all'].includes(a.mode)) throw new Error('请确认移除范围');
      // Validate every selection before publishing the first change. Never use
      // one book's confirmation token for a different item in a batch.
      for (const id of ids) {
        const expected = a.stamps.get(id) || (ids.length === 1 ? a.stamp : '');
        if (!expected && ids.length > 1) throw new Error('缺少确认记录，请重新选择书籍');
        this.book(id,expected);
      }
      for (const id of ids) {
        const b = this.book(id,a.stamps.get(id) || a.stamp);
        const data = new CloudData();
        data.all = a.mode === 'all';
        if (data.all && !(await this.safeRemove(b,false))) throw new Error('本机有未同步内容，无法请求从全部设备移除');
        await this.send('trash',id,data);
        this.state.queued = this.state.queued.filter((q: CloudJob): boolean => q.book !== id);
        this.state.conflicts = CloudSession.without(this.state.conflicts,id);
        if (!data.all) this.state.bookBase = CloudSession.without(this.state.bookBase,id);
      }
      this.message = '已移到云端回收站，30 天内可以恢复';
    } else if (a.op === 'restore') {
      if (!ids.length) throw new Error('请选择要恢复的书');
      for (const id of ids) {
        const b = this.dav.ledger.books.get(id);
        const expected = a.stamps.get(id) || (ids.length === 1 ? a.version : '');
        if (!b?.trash || b.trash.id !== expected || !b.restorable()) throw new Error('回收期限已过或记录已更改');
      }
      for (const id of ids) {
        const data = new CloudData();
        data.trashId = a.stamps.get(id) || a.version;
        await this.send('restore',id,data);
      }
      this.message = '已恢复 ' + ids.length + ' 本到云端，请重新为设备选书';
    } else if (a.op === 'resolve') await this.resolve(a);
    else if (a.op === 'revert') {
      const b = this.book(ids[0],a.stamp);
      const data = this.dav.ledger.revision(b.id,a.version);
      if (!this.canTransfer(data)) return;
      const temp = await this.books.install(new LibrarySnapshot(),b.id,data,['content']);
      if (temp.chapterFilePath) LibraryStore.deleteBookFiles(this.context,temp.id);
      await this.send('revert',b.id,data);
      this.message = '已追加云端恢复版本。可在历史里选择恢复前的版本撤销';
    } else throw new Error('无法识别同步操作');
  }
}
