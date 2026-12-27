import { CloudData, CloudDevice, CloudEvent, CloudLedger, CloudProgress } from './CloudLedger';
import { CloudView } from './CloudSession';
import { CloudBooks } from './CloudBooks';
import { BookRecord } from '../model/Models';

export class CloudRow {
  key: string = '';
  id: string = '';
  title: string = '';
  author: string = '';
  format: string = '';
  detail: string = '';
  selected: boolean = false;
  conflict: boolean = false;
  images: boolean = false;
  local: boolean = false;
  changed: number = 0;
}

export class CloudOption {
  key: string;
  label: string;
  hint: string;
  constructor(key: string, label: string, hint: string = '') {
    this.key = key;
    this.label = label;
    this.hint = hint;
  }
}

export class CloudDisplay {
  static readonly CONTENT: CloudOption[] = [
    new CloudOption('content','小说正文与目录'),new CloudOption('comics','在线漫画目录和漫画 EPUB'),
    new CloudOption('archives','本地图片漫画','上传图片仍需单独确认'),
    new CloudOption('progress','阅读位置'),new CloudOption('bookmarks','书签'),new CloudOption('notes','摘录与笔记'),
    new CloudOption('category','分类'),new CloudOption('pin','置顶'),new CloudOption('finished','读完状态')
  ];
  static readonly PREFERENCES: CloudOption[] = [
    new CloudOption('font','字体与字号'),new CloudOption('theme','阅读主题'),new CloudOption('layout','阅读排版')
  ];
  static readonly PRIVATE: CloudOption[] = [
    new CloudOption('name','昵称'),new CloudOption('avatar','头像'),
    new CloudOption('statistics','阅读时长','包含所有书籍的阅读时长，按日期合计'),
    new CloudOption('newBooks','自动上传新书','仅在开启后生效。私人书库和本地漫画不会自动上传')
  ];

  static options(data: CloudData): CloudOption[] {
    const wanted = data.archive ? 'archives' : data.comic ? 'comics' : 'content';
    return CloudDisplay.CONTENT.filter((o: CloudOption): boolean => !['content','comics','archives'].includes(o.key) || o.key === wanted);
  }

  static type(data: CloudData): string {
    if (data.archive) return '图片漫画';
    if (data.content?.publicComic) return data.content.publicComic.source;
    if (data.fileType === 'remote-manga') return '在线漫画';
    if (data.fileType === 'epub-comic') return '漫画 EPUB';
    return data.fileType?.toUpperCase() ?? '书籍';
  }

  static position(p?: CloudProgress, archive: boolean = false): string {
    if (!p) return '暂无进度';
    if (archive) return '第 ' + (p.currentPageIndex + 1) + ' 页';
    const label = p.chapterTitle || '第 ' + ((p.currentChapterIndex ?? 0) + 1) + (p.remoteChapterId ? ' 话' : ' 章');
    return label + (p.currentPageStartOffset ? ' · 位置 ' + p.currentPageStartOffset : ' · 第 ' + ((p.currentPageIndex ?? 0) + 1) + ' 页');
  }

  static date(time: number): string {
    if (!time || !Number.isFinite(time)) return '尚未同步';
    const d = new Date(time);
    const pad = (n: number): string => String(n).padStart(2,'0');
    return (d.getMonth()+1) + ' 月 ' + d.getDate() + ' 日 ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  static history(log: CloudLedger, id: string): CloudEvent[] {
    return log.events.filter((e: CloudEvent): boolean => ['book','import','revert'].includes(e.kind) &&
      (!id || id === e.target)).slice(-200).reverse();
  }

  static groups(e: CloudEvent): string {
    const t: string[] = [];
    if (e.kind === 'revert') t.push('恢复版本');
    if (e.kind === 'import') t.push('迁移');
    if (e.data.content) t.push('正文');
    if (e.data.progress) t.push('进度');
    if (e.data.notes || e.data.deletedNotes) t.push('笔记');
    if (e.data.bookmarks || e.data.deletedBookmarks) t.push('书签');
    if (e.data.category !== undefined || e.data.pin !== undefined || e.data.finished !== undefined) t.push('分类和状态');
    return t.join(' · ');
  }

  static row(key: string,data: CloudData): CloudRow {
    const r = new CloudRow();
    r.key = key;
    r.id = data.id ?? '';
    r.title = data.title || '未命名书籍';
    r.author = data.author || '未知作者';
    r.format = CloudDisplay.type(data);
    r.images = data.archive === true || data.fileType === 'epub-comic';
    return r;
  }

  static rows(view: CloudView,scope: string,word: string,device?: CloudDevice): CloudRow[] {
    const rows: CloudRow[] = [];
    const selected = device?.selected ?? view.device()?.selected;
    if (scope === 'local') {
      for (const book of view.local) {
        const r = CloudDisplay.row(book.id,CloudBooks.header(book));
        const remote = view.ledger.books.get(book.syncId);
        r.changed = book.updatedAt;
        r.local = true;
        r.selected = !!selected?.has(book.syncId);
        r.detail = remote?.trash ? '在云端回收站' : r.selected ? '持续同步' : remote ? '云端已有副本' : '仅在本机';
        r.conflict = !!remote && view.conflicts(book.syncId).length > 0;
        rows.push(r);
      }
    } else if (scope === 'legacy') {
      view.legacy.books.forEach((data: CloudData,id: string): void => {
        const row = CloudDisplay.row(id,data);
        row.detail = '旧版 · ' + CloudDisplay.position(data.progress,!!data.archive);
        rows.push(row);
      });
    } else {
      const existing = new Set<string>(view.local.map((b: BookRecord): string => b.syncId));
      view.ledger.books.forEach((b): void => {
        if (scope === 'trash' ? !b.restorable() : !!b.trash) return;
        const row = CloudDisplay.row(b.id,b.data);
        row.local = existing.has(b.id);
        row.changed = b.trash?.time ?? b.updatedAt;
        row.conflict = view.conflicts(b.id).length > 0;
        if (scope === 'conflict' && !row.conflict) return;
        row.selected = !!selected?.has(b.id);
        row.detail = b.trash ? '可恢复至 ' + CloudDisplay.date(b.trash.time + 30 * 86400000) :
          (row.selected ? '已选同步' : row.local ? '本机有副本' : '仅在云端') + ' · ' + CloudDisplay.position(b.data.progress,!!b.data.archive);
        rows.push(row);
      });
    }
    const query = word.trim().toLowerCase();
    return rows.filter((r: CloudRow): boolean => !query || (r.title + ' ' + r.author + ' ' + r.format).toLowerCase().includes(query))
      .sort((a: CloudRow,b: CloudRow): number => Number(b.conflict) - Number(a.conflict) || b.changed - a.changed || a.title.localeCompare(b.title));
  }
}
