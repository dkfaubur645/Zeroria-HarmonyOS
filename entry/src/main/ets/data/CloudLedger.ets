import { DataCodec } from './DataCodec';
import { util } from '@kit.ArkTS';
import { TextAnchor } from './TextAnchors';

export class CloudProgress {
  currentChapterIndex: number = 0;
  currentPageIndex: number = 0;
  currentPageStartOffset: number = 0;
  scrollY: number = 0;
  chapterTitle: string = '';
  textAnchor?: TextAnchor;
  remoteChapterId?: string;
  readAt?: number;
}

export class CloudIssue {
  id: string = '';
  title: string = '';
  volume: string = '';
  number: string = '';
  language: string = '';
  group: string = '';
  pages: number = 0;
  unavailable: boolean = false;
  published: number = 0;
}

export class CloudCatalog {
  readAt?: number;
  source: string = '';
  id: string = '';
  chapters: CloudIssue[] = [];
}

export class CloudAnnotation {
  syncId: string = '';
  bookSyncId: string = '';
  chapterIndex: number = 0;
  pageIndex: number = 0;
  pageStartOffset: number = 0;
  chapterTitle: string = '';
  summary?: string;
  selectedText?: string;
  noteText?: string;
  replyTo?: string;
  color?: number;
  createdAt: number = 0;
  updatedAt: number = 0;
}

export class CloudStat {
  syncId: string = '';
  date: string = '';
  readingMillis: number = 0;
  createdAt: number = 0;
}

export type CloudGroup = Record<string, string | number | boolean>;
export class CloudBase {
  notes?: Record<string, string>;
  bookmarks?: Record<string, string>;
}

export class CloudContent {
  archivePages?: number;
  publicComic?: CloudCatalog;
  syncId: string = '';
  title: string = '';
  author: string = '';
  description: string = '';
  fileType: string = '';
  totalChapters: number = 0;
  chapterSplitMode: number = 0;
  createdAt: number = 0;
  contentHash: string = '';
}

export class CloudData {
  name?: string;
  paused?: boolean;
  removed?: boolean;
  options?: Record<string, boolean>;
  ids?: string[];
  id?: string;
  on?: boolean;
  title?: string;
  author?: string;
  fileType?: string;
  comic?: boolean;
  archive?: boolean;
  size?: number;
  content?: CloudContent;
  progress?: CloudProgress;
  category?: string;
  pin?: number;
  finished?: number;
  all?: boolean;
  trashId?: string;
  notes?: CloudAnnotation[];
  bookmarks?: CloudAnnotation[];
  deletedNotes?: string[];
  deletedBookmarks?: string[];
  profile?: CloudGroup;
  font?: CloudGroup;
  theme?: CloudGroup;
  layout?: CloudGroup;
  events?: CloudStat[];
}

export class CloudEvent {
  schema: number = 2;
  id: string = '';
  device: string = '';
  target: string = '';
  kind: string = '';
  seq: number = 0;
  time: number = 0;
  data: CloudData = new CloudData();
  parents?: string[];
  annotationBase?: CloudBase;
}

export class CloudDevice {
  id: string = '';
  name: string = '';
  time: number = 0;
  paused: boolean = false;
  removed: boolean = false;
  selected: Set<string> = new Set<string>();
  options: Record<string, boolean> = CloudLedger.defaults();
  overrides: Map<string, Record<string, boolean>> = new Map<string, Record<string, boolean>>();

  fields(id: string, data: CloudData): string[] {
    const individual = this.overrides.get(id);
    return CloudLedger.FIELDS.filter((field: string): boolean => {
      const key = field !== 'content' ? field : data.archive ? 'archives' : data.comic ? 'comics' : 'content';
      return individual?.[key] ?? this.options[key];
    });
  }
}

export class CloudBook {
  id: string = '';
  data: CloudData = new CloudData();
  heads: CloudEvent[] = [];
  trash?: CloudEvent;
  updatedAt: number = 0;

  restorable(now: number = Date.now()): boolean {
    return this.trash !== undefined && this.trash.time + 30 * 86400000 > now;
  }

  conflict(): boolean {
    const head = this.heads[0]?.data.progress;
    if (!head) return false;
    return this.heads.some((e: CloudEvent): boolean => {
      const other = e.data.progress;
      if (!other || other.currentChapterIndex !== head.currentChapterIndex ||
        (head.remoteChapterId && other.remoteChapterId && head.remoteChapterId !== other.remoteChapterId)) return true;
      if (head.currentPageStartOffset || other.currentPageStartOffset) return head.currentPageStartOffset !== other.currentPageStartOffset;
      return head.currentPageIndex !== other.currentPageIndex || head.scrollY !== other.scrollY;
    });
  }
}

export class CloudLedger {
  static readonly UUID: RegExp = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
  static readonly IDENTIFIER: RegExp = /^[a-zA-Z0-9_:-][a-zA-Z0-9_.:-]{0,159}$/;
  static readonly KINDS: string[] = ['device','select','options','book','import','revert','trash','restore','settings','statistics'];
  static readonly FIELDS: string[] = ['content','progress','category','pin','finished','bookmarks','notes'];
  static readonly EXTRA: string[] = ['profile','font','theme','layout'];
  static readonly PRIVATE: string[] = ['profile','statistics','newBooks'];
  static readonly OPTIONS: string[] = ['content','comics','archives','category','pin','progress','bookmarks','notes',
    'statistics','finished','profile','font','theme','layout','auto','wifi','newBooks'];
  static defaults(): Record<string, boolean> {
    const result: Record<string, boolean> = {};
    CloudLedger.OPTIONS.forEach((key: string): void => {
      result[key] = ['content','comics','category','progress','bookmarks','notes','finished','auto','wifi'].includes(key);
    });
    return result;
  }

  globals: Record<string, CloudGroup> = {};
  stats: Map<string, CloudStat> = new Map<string, CloudStat>();
  seq: number = 0;
  devices: Map<string, CloudDevice> = new Map<string, CloudDevice>();
  books: Map<string, CloudBook> = new Map<string, CloudBook>();
  events: CloudEvent[] = [];

  static read(fileId: string, bytes: Uint8Array): CloudEvent {
    const e = JSON.parse(DataCodec.json(bytes, 8388608, 64)) as CloudEvent;
    if (!e || e.schema !== 2 || !CloudLedger.KINDS.includes(e.kind)) throw new Error('不支持的同步事件，请升级应用');
    if (e.id !== fileId || !CloudLedger.UUID.test(e.id) ||
      typeof e.target !== 'string' || typeof e.device !== 'string' || !CloudLedger.validId(e.target) ||
      !CloudLedger.validId(e.device) || !Number.isSafeInteger(e.seq) || e.seq <= 0 ||
      e.seq > 9007199254740990 || !Number.isSafeInteger(e.time) || e.time <= 0 ||
      typeof e.data !== 'object' || !e.data || Array.isArray(e.data)) throw new Error('云端事件格式错误');
    if (e.parents && (!Array.isArray(e.parents) ||
      e.parents.some((id: string): boolean => !CloudLedger.UUID.test(id)))) throw new Error('无效的进度父事件');
    if (['book','import','revert'].includes(e.kind)) CloudLedger.validatePatch(e.data,e.target);
    if (e.data.content && (e.data.content.syncId !== e.target || (e.data.id && e.data.id !== e.target))) {
      throw new Error('云端书籍标识不一致');
    }
    if (e.data.id !== undefined && (!CloudLedger.validId(e.data.id) ||
      (['book','import','revert'].includes(e.kind) && e.data.id !== e.target))) throw new Error('云端书籍编号不符');
    return e;
  }

  private static validatePatch(d: CloudData,id: string): void {
    if ((d.title !== undefined && typeof d.title !== 'string') || (d.author !== undefined && typeof d.author !== 'string') ||
      (d.fileType !== undefined && typeof d.fileType !== 'string') || (d.category !== undefined && typeof d.category !== 'string') ||
      (d.archive !== undefined && typeof d.archive !== 'boolean') || (d.comic !== undefined && typeof d.comic !== 'boolean')) {
      throw new Error('云端书籍信息损坏');
    }
    const nonnegative = (value?: number): boolean => value === undefined || (Number.isSafeInteger(value) && value >= 0);
    if (!nonnegative(d.pin) || !nonnegative(d.finished) || !nonnegative(d.size)) throw new Error('书籍状态格式无效');
    const p = d.progress;
    if (p !== undefined && (!p || typeof p !== 'object' || Array.isArray(p) ||
      !nonnegative(p.currentChapterIndex) || !nonnegative(p.currentPageIndex) || !nonnegative(p.currentPageStartOffset) ||
      !nonnegative(p.scrollY) || !nonnegative(p.readAt) || (p.chapterTitle !== undefined && typeof p.chapterTitle !== 'string') ||
      (p.remoteChapterId !== undefined && !CloudLedger.validId(p.remoteChapterId)))) throw new Error('阅读进度格式无效');
    const c = d.content;
    if (c !== undefined && (!c || typeof c !== 'object' || typeof c.title !== 'string' ||
      (c.author !== undefined && typeof c.author !== 'string') || typeof c.fileType !== 'string' ||
      (c.description !== undefined && typeof c.description !== 'string') || !nonnegative(c.createdAt) ||
      (c.chapterSplitMode !== undefined && !Number.isSafeInteger(c.chapterSplitMode)) || !Number.isSafeInteger(c.totalChapters) ||
      c.totalChapters <= 0 || c.totalChapters > 50000 || (c.contentHash !== undefined && typeof c.contentHash !== 'string'))) {
      throw new Error('书籍正文信息无效');
    }
    for (const list of [d.notes,d.bookmarks]) {
      if (list === undefined) continue;
      if (!Array.isArray(list)) throw new Error('云端标注列表无效');
      const seen = new Set<string>();
      for (const a of list) {
        if (!a || !CloudLedger.validId(a.syncId) || a.bookSyncId !== id || seen.has(a.syncId) ||
          !nonnegative(a.chapterIndex) || !nonnegative(a.pageIndex) || !nonnegative(a.pageStartOffset) ||
          !nonnegative(a.createdAt) || !nonnegative(a.updatedAt) || (a.color !== undefined && !Number.isSafeInteger(a.color)) ||
          (a.replyTo !== undefined && !CloudLedger.validId(a.replyTo)) ||
          (a.noteText !== undefined && typeof a.noteText !== 'string') ||
          (a.selectedText !== undefined && typeof a.selectedText !== 'string') ||
          (a.summary !== undefined && typeof a.summary !== 'string') ||
          (a.chapterTitle !== undefined && typeof a.chapterTitle !== 'string')) throw new Error('标注信息无效或重复');
        seen.add(a.syncId);
      }
    }
    for (const drops of [d.deletedNotes,d.deletedBookmarks]) {
      if (drops !== undefined && (!Array.isArray(drops) ||
        drops.some((key: string): boolean => !CloudLedger.validId(key)))) throw new Error('云端标注移除记录无效');
    }
  }

  static replay(events: CloudEvent[]): CloudLedger {
    const out = new CloudLedger();
    const seen = new Map<string, CloudEvent>();
    const ordered = events.slice().sort((a: CloudEvent, b: CloudEvent): number =>
      a.seq !== b.seq ? a.seq - b.seq : a.id < b.id ? -1 : a.id === b.id ? 0 : 1);
    ordered.forEach((e: CloudEvent): void => {
      const previous = seen.get(e.id);
      if (previous) {
        if (JSON.stringify(previous) !== JSON.stringify(e)) throw new Error('云端事件标识冲突');
        return;
      }
      seen.set(e.id, e);
      out.events.push(e);
      out.seq = e.seq;
      out.apply(e);
      const author = out.devices.get(e.device);
      if (author) author.time = e.time;
    });
    return out;
  }

  static validId(id: string): boolean {
    return typeof id === 'string' && CloudLedger.IDENTIFIER.test(id) &&
      !['__proto__','prototype','constructor','toString','hasOwnProperty','valueOf','toLocaleString',
        'isPrototypeOf','propertyIsEnumerable','__defineGetter__','__defineSetter__','__lookupGetter__','__lookupSetter__'].includes(id);
  }

  /** Android JSONObject.quote escapes each forward slash. Keep the final comma of each child. */
  static canonical(value?: Object | null): string {
    if (value === undefined || value === null) return 'null';
    if (typeof value === 'string') return JSON.stringify(value).replace(/\//g,'\\/');
    if (Array.isArray(value)) {
      let out = '[';
      (value as Object[]).forEach((v: Object): void => { out += CloudLedger.canonical(v) + ','; });
      return out + ']';
    }
    if (typeof value === 'object') {
      const obj = value as Record<string,Object>;
      let out = '{';
      Object.keys(obj).sort().forEach((k: string): void => {
        if (obj[k] !== undefined) out += CloudLedger.canonical(k) + ':' + CloudLedger.canonical(obj[k]) + ',';
      });
      return out + '}';
    }
    return String(value);
  }

  static digest(value?: Object | null): string {
    return DataCodec.digest(CloudLedger.canonical(value));
  }

  static byId(items?: CloudAnnotation[]): Map<string,CloudAnnotation> {
    const out = new Map<string,CloudAnnotation>();
    (items ?? []).forEach((item: CloudAnnotation): void => {
      if (!CloudLedger.validId(item.syncId) || item.syncId.length > 128) throw new Error('标注编号无效');
      out.set(item.syncId,item);
    });
    return out;
  }

  static distinct(a: CloudAnnotation, b: CloudAnnotation): boolean {
    return a.replyTo !== b.replyTo || (a.noteText ?? '') !== (b.noteText ?? '') || (a.selectedText ?? '') !== (b.selectedText ?? '') ||
      (a.color ?? 0x66ffe08a) !== (b.color ?? 0x66ffe08a) || (a.chapterIndex ?? 0) !== (b.chapterIndex ?? 0) ||
      (a.pageStartOffset ?? 0) !== (b.pageStartOffset ?? 0);
  }

  static copyNote(note: CloudAnnotation): CloudAnnotation {
    const copy = JSON.parse(JSON.stringify(note)) as CloudAnnotation;
    copy.syncId = 'note-copy-' + CloudLedger.digest(note);
    return copy;
  }

  static fingerprints(items?: CloudAnnotation[]): Record<string,string> {
    const result: Record<string,string> = {};
    CloudLedger.byId(items).forEach((item: CloudAnnotation,key: string): void => { result[key] = CloudLedger.digest(item); });
    return result;
  }

  private static expected(marked?: CloudAnnotation[], deleted?: string[], prior?: CloudAnnotation[]): Record<string,string> | undefined {
    const touched = new Set<string>(deleted ?? []);
    (marked ?? []).forEach((m: CloudAnnotation): void => { touched.add(m.syncId); });
    if (!touched.size) return undefined;
    const map = CloudLedger.byId(prior);
    const result: Record<string,string> = {};
    touched.forEach((id: string): void => {
      if (!CloudLedger.validId(id)) throw new Error('标注编号无效');
      result[id] = map.has(id) ? CloudLedger.digest(map.get(id)) : '';
    });
    return result;
  }

  event(device: string, kind: string, target: string, data: CloudData): CloudEvent {
    const e = new CloudEvent();
    e.device = device;
    e.kind = kind;
    e.target = target;
    e.data = JSON.parse(JSON.stringify(data)) as CloudData;
    e.id = util.generateRandomUUID().toLowerCase();
    e.time = Date.now();
    e.seq = this.seq + 1;
    const prior = this.books.get(target);
    if (data.progress && prior?.heads.length) e.parents = prior.heads.map((p: CloudEvent): string => p.id);
    const base = new CloudBase();
    base.notes = CloudLedger.expected(data.notes,data.deletedNotes,prior?.data.notes);
    base.bookmarks = CloudLedger.expected(data.bookmarks,data.deletedBookmarks,prior?.data.bookmarks);
    if (base.notes || base.bookmarks) e.annotationBase = base;
    return e;
  }

  revision(id: string, event: string): CloudData {
    const at = this.events.findIndex((e: CloudEvent): boolean => e.id === event && e.target === id &&
      ['book','import','revert'].includes(e.kind));
    if (at < 0) throw new Error('找不到这条云端历史');
    const data = CloudLedger.replay(this.events.slice(0,at + 1)).books.get(id)?.data;
    if (!data) throw new Error('没有可恢复版本');
    const patch = JSON.parse(JSON.stringify(data)) as CloudData;
    const now = this.books.get(id)?.data;
    const marks = CloudLedger.byId(data.bookmarks);
    const notes = CloudLedger.byId(data.notes);
    patch.deletedBookmarks = (now?.bookmarks ?? []).map((m: CloudAnnotation): string => m.syncId)
      .filter((key: string): boolean => !marks.has(key));
    patch.deletedNotes = (now?.notes ?? []).map((n: CloudAnnotation): string => n.syncId)
      .filter((key: string): boolean => !notes.has(key));
    return patch;
  }

  private mergeAnnotations(book: CloudBook, e: CloudEvent, notes: boolean): void {
    const changes = notes ? e.data.notes : e.data.bookmarks;
    const drops = notes ? e.data.deletedNotes : e.data.deletedBookmarks;
    if (changes === undefined && drops === undefined) return;
    const target = book.data;
    const entries = CloudLedger.byId(notes ? target.notes : target.bookmarks);
    const tombs = new Set<string>((notes ? target.deletedNotes : target.deletedBookmarks) ?? []);
    const expected = notes ? e.annotationBase?.notes : e.annotationBase?.bookmarks;
    (drops ?? []).forEach((id: string): void => {
      if (!CloudLedger.validId(id)) throw new Error('标注编号无效');
      if (expected && entries.has(id) && expected[id] !== CloudLedger.digest(entries.get(id))) return;
      entries.delete(id);
      tombs.add(id);
    });
    const incoming = CloudLedger.byId(changes);
    Array.from(incoming.keys()).sort().forEach((id: string): void => {
      const item = incoming.get(id)!;
      if (item.bookSyncId !== book.id) throw new Error('云端标注与书籍不匹配');
      const previous = entries.get(id);
      if (expected && previous && expected[id] !== CloudLedger.digest(previous)) {
        if (notes && CloudLedger.distinct(previous,item)) {
          const copy = CloudLedger.copyNote(item);
          if (!tombs.has(copy.syncId) && !entries.has(copy.syncId)) entries.set(copy.syncId,copy);
        }
        return;
      }
      entries.set(id,item);
      tombs.delete(id);
    });
    const sorted = Array.from(entries.keys()).sort().map((id: string): CloudAnnotation => entries.get(id)!);
    if (notes) {
      target.notes = sorted;
      target.deletedNotes = Array.from(tombs);
    } else {
      target.bookmarks = sorted;
      target.deletedBookmarks = Array.from(tombs);
    }
  }

  private configure(e: CloudEvent): void {
    const d = e.data;
    const device = this.devices.get(e.target) ?? new CloudDevice();
    device.id = e.target;
    if (e.kind === 'select') {
      if (!Array.isArray(d.ids) || typeof d.on !== 'boolean') throw new Error('云端书单格式错误');
      d.ids.forEach((id: string): void => {
        if (!CloudLedger.validId(id)) throw new Error('书单标识无效');
        if (d.on && this.books.has(id) && !this.books.get(id)?.trash) device.selected.add(id);
        else device.selected.delete(id);
      });
    } else {
      const options: Record<string,boolean> = {};
      CloudLedger.OPTIONS.forEach((key: string): void => {
        const v = d.options?.[key];
        if (v === undefined || ((e.kind === 'options' || e.device !== e.target) && CloudLedger.PRIVATE.includes(key))) return;
        if (typeof v !== 'boolean') throw new Error('云端设备选项无效');
        options[key] = v;
      });
      if (e.kind === 'device') {
        if ((d.name !== undefined && typeof d.name !== 'string') ||
          (d.paused !== undefined && typeof d.paused !== 'boolean') ||
          (d.removed !== undefined && typeof d.removed !== 'boolean')) throw new Error('设备信息损坏');
        device.name = d.name ?? device.name;
        device.paused = d.paused ?? device.paused;
        device.removed = d.removed ?? device.removed;
        Object.keys(options).forEach((key: string): void => { device.options[key] = options[key]; });
      } else {
        if (!d.id || !d.options) throw new Error('书籍选项无效');
        if (Object.keys(d.options).length === 0) device.overrides.delete(d.id);
        else if (Object.keys(options).length > 0) device.overrides.set(d.id,options);
      }
    }
    this.devices.set(e.target,device);
  }

  private apply(e: CloudEvent): void {
    const d = e.data;
    if (['device','select','options'].includes(e.kind)) {
      this.configure(e);
      return;
    }
    if (e.kind === 'settings') {
      const groups = JSON.parse(JSON.stringify(d)) as Record<string,CloudGroup>;
      CloudLedger.EXTRA.forEach((key: string): void => {
        if (groups[key] !== undefined) {
          if (!groups[key] || typeof groups[key] !== 'object' || Array.isArray(groups[key])) throw new Error('设置数据无效');
          this.globals[key] = groups[key];
        }
      });
      return;
    }
    if (e.kind === 'statistics') {
      if (!Array.isArray(d.events)) throw new Error('阅读记录格式错误');
      d.events.forEach((s: CloudStat): void => {
        if (!CloudLedger.validId(s.syncId) || !Number.isSafeInteger(s.readingMillis) || s.readingMillis <= 0 ||
          !/^\d{4}-\d{2}-\d{2}$/.test(s.date)) throw new Error('阅读时长记录无效');
        if (!this.stats.has(s.syncId)) this.stats.set(s.syncId,s);
      });
      return;
    }
    const previous = this.books.get(e.target);
    if (e.kind === 'trash') {
      if (previous) {
        previous.trash = e;
        this.devices.forEach((device: CloudDevice): void => { device.selected.delete(e.target); });
      }
      return;
    }
    if (e.kind === 'restore') {
      if (previous?.trash && previous.trash.id === d.trashId) previous.trash = undefined;
      return;
    }
    if (previous?.trash) return;
    const book = previous ?? new CloudBook();
    book.id = e.target;
    const record = book.data;
    record.id = book.id;
    record.title = d.title ?? record.title;
    record.author = d.author ?? record.author;
    record.fileType = d.fileType ?? record.fileType;
    record.content = d.content ?? record.content;
    record.size = d.size ?? record.size;
    record.archive = d.archive ?? record.archive;
    record.comic = d.comic ?? record.comic;
    record.category = d.category ?? record.category;
    record.finished = d.finished ?? record.finished;
    record.pin = d.pin ?? record.pin;
    if (typeof record.title !== 'string' || !record.content) throw new Error('云端缺少首个正文事件');
    if (d.progress) {
      record.progress = d.progress;
      book.heads = book.heads.filter((parent: CloudEvent): boolean => !e.parents?.includes(parent.id));
      book.heads.push(e);
    }
    this.mergeAnnotations(book,e,true);
    this.mergeAnnotations(book,e,false);
    book.updatedAt = e.time;
    this.books.set(e.target,book);
  }
}
