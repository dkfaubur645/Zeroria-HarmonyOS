import { DataCodec } from './DataCodec';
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

export class CloudContent {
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
}

export class CloudDevice {
  id: string = '';
  name: string = '';
  time: number = 0;
  paused: boolean = false;
  removed: boolean = false;
  selected: Set<string> = new Set<string>();
  options: Record<string, boolean> = {};
  overrides: Map<string, Record<string, boolean>> = new Map<string, Record<string, boolean>>();
}

export class CloudBook {
  id: string = '';
  data: CloudData = new CloudData();
  heads: CloudEvent[] = [];
  trash?: CloudEvent;
  updatedAt: number = 0;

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
  seq: number = 0;
  devices: Map<string, CloudDevice> = new Map<string, CloudDevice>();
  books: Map<string, CloudBook> = new Map<string, CloudBook>();
  events: CloudEvent[] = [];

  static read(fileId: string, bytes: Uint8Array): CloudEvent {
    const e = JSON.parse(DataCodec.json(bytes, 8388608)) as CloudEvent;
    if (e.schema !== 2 || !CloudLedger.KINDS.includes(e.kind)) throw new Error('不支持的同步事件，请升级应用');
    if (e.id !== fileId || !CloudLedger.UUID.test(e.id) ||
      typeof e.target !== 'string' || typeof e.device !== 'string' || !CloudLedger.IDENTIFIER.test(e.target) ||
      !CloudLedger.IDENTIFIER.test(e.device) || !Number.isSafeInteger(e.seq) || e.seq <= 0 ||
      e.seq > 9007199254740990 || !Number.isSafeInteger(e.time) || e.time <= 0 ||
      typeof e.data !== 'object' || !e.data || Array.isArray(e.data)) throw new Error('云端事件格式错误');
    if (e.parents && (!Array.isArray(e.parents) ||
      e.parents.some((id: string): boolean => !CloudLedger.UUID.test(id)))) throw new Error('无效的进度父事件');
    if (e.data.content && (e.data.content.syncId !== e.target || (e.data.id && e.data.id !== e.target))) {
      throw new Error('云端书籍标识不一致');
    }
    return e;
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
    });
    return out;
  }

  private apply(e: CloudEvent): void {
    const d = e.data;
    if (['device', 'select', 'options'].includes(e.kind)) {
      const device = this.devices.get(e.target) ?? new CloudDevice();
      device.id = e.target;
      if (e.kind === 'device') {
        device.name = d.name ?? device.name;
        device.paused = d.paused ?? device.paused;
        device.removed = d.removed ?? device.removed;
        device.time = e.time;
        const options = d.options ?? {};
        Object.keys(options).forEach((key: string): void => { device.options[key] = options[key]; });
      } else if (e.kind === 'select') {
        if (!Array.isArray(d.ids) || typeof d.on !== 'boolean') throw new Error('云端书单格式错误');
        d.ids.forEach((id: string): void => {
          if (!CloudLedger.IDENTIFIER.test(id)) throw new Error('书单标识无效');
          if (d.on) device.selected.add(id);
          else device.selected.delete(id);
        });
      } else if (d.id && d.options) device.overrides.set(d.id, d.options);
      this.devices.set(e.target, device);
      return;
    }
    if (e.kind === 'settings' || e.kind === 'statistics') return;
    const book = this.books.get(e.target) ?? new CloudBook();
    book.id = e.target;
    if (e.kind === 'trash') {
      book.trash = e;
      this.devices.forEach((device: CloudDevice): void => { device.selected.delete(book.id); });
    } else if (e.kind === 'restore') {
      if (book.trash && book.trash.id === d.trashId) book.trash = undefined;
    } else {
      const record = book.data;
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
      if (!record.title || !record.content) throw new Error('云端缺少首个正文事件');
      if (d.progress) {
        record.progress = d.progress;
        book.heads = book.heads.filter((parent: CloudEvent): boolean => !e.parents?.includes(parent.id));
        book.heads.push(e);
      }
    }
    book.updatedAt = e.time;
    this.books.set(e.target, book);
  }
}
