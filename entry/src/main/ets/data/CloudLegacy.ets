import { CloudBooks } from './CloudBooks';
import { CloudDav } from './CloudDav';
import { CloudAnnotation, CloudCatalog, CloudContent, CloudData, CloudIssue, CloudLedger, CloudProgress } from './CloudLedger';
import { DataCodec } from './DataCodec';

export class OldBook extends CloudContent {
  updatedAt: number = 0;
  category?: string;
  pinnedAt?: number;
  finishedAt?: number;
  currentChapterIndex?: number;
  currentPageIndex?: number;
  currentPageStartOffset?: number;
  scrollY?: number;
  readAt?: number;
}

class Deleted {
  type: string = '';
  syncId: string = '';
  deletedAt: number = 0;
}

class OldInventory {
  schema: number = 0;
  books?: OldBook[];
  localArchives?: OldBook[];
  tombstones?: Deleted[];
  bookmarks?: CloudAnnotation[];
  notes?: CloudAnnotation[];
}

export class CloudLegacy {
  books: Map<string,CloudData> = new Map<string,CloudData>();
  skipped: number = 0;
  private deleted: Map<string,number> = new Map<string,number>();
  private latest: Map<string,number> = new Map<string,number>();
  private digests: string[] = [];

  async preview(dav: CloudDav): Promise<void> {
    const files: OldInventory[] = [];
    for (const comic of [false,true]) {
      const bytes = await dav.legacy(comic);
      this.digests.push(bytes ? DataCodec.hash(bytes) : '');
      if (!bytes) continue;
      const manifest = JSON.parse(DataCodec.json(bytes,16777216)) as OldInventory;
      if (manifest.schema !== 1) throw new Error('旧清单版本不兼容');
      for (const t of manifest.tombstones ?? []) {
        const key = t.type + ':' + t.syncId;
        this.deleted.set(key,Math.max(this.deleted.get(key) ?? 0,t.deletedAt));
      }
      files.push(manifest);
    }
    for (const f of files) {
      for (const row of (f.books ?? []).concat(f.localArchives ?? [])) {
        if (!row || !row.syncId || dav.ledger.books.has(row.syncId) ||
          this.gone('book',row.syncId,row.updatedAt) || (this.latest.get(row.syncId) ?? -1) > (row.updatedAt ?? 0)) {
          this.skipped++;
          continue;
        }
        try {
          const data = this.extract(row,f);
          CloudBooks.validate(row.syncId,data);
          this.books.set(row.syncId,data);
          this.latest.set(row.syncId,row.updatedAt ?? 0);
        } catch (_) { this.skipped++; }
      }
    }
  }

  stamp(): string { return this.digests.join('/'); }

  private gone(type: string, id: string, when: number): boolean {
    const time = this.deleted.get(type + ':' + id);
    return time !== undefined && time >= (when || 0);
  }

  // The original manifests stay byte-for-byte unchanged. When publishing an import,
  // copy only interoperable fields, never provider URLs, tokens or local paths.
  private static chapter(src: CloudIssue): CloudIssue {
    const row = new CloudIssue();
    row.id = src.id;
    row.title = src.title ?? '';
    row.group = src.group ?? '';
    row.language = src.language ?? '';
    row.volume = src.volume ?? '';
    row.number = src.number ?? '';
    row.pages = src.pages ?? 0;
    row.unavailable = src.unavailable ?? false;
    row.published = src.published ?? 0;
    return row;
  }

  private static annotation(src: CloudAnnotation, note: boolean): CloudAnnotation {
    const row = new CloudAnnotation();
    row.syncId = src.syncId;
    row.bookSyncId = src.bookSyncId;
    row.chapterIndex = src.chapterIndex ?? 0;
    row.chapterTitle = src.chapterTitle ?? '';
    row.pageIndex = src.pageIndex ?? 0;
    row.pageStartOffset = src.pageStartOffset ?? 0;
    row.createdAt = src.createdAt ?? 0;
    row.updatedAt = src.updatedAt ?? row.createdAt;
    if (note) {
      row.selectedText = src.selectedText ?? '';
      row.noteText = src.noteText ?? '';
      if (src.replyTo && CloudLedger.validId(src.replyTo)) row.replyTo = src.replyTo;
      row.color = src.color;
    } else row.summary = src.summary ?? '';
    return row;
  }

  comic(row: OldBook): CloudData { return this.extract(row,new OldInventory()); }

  private extract(row: OldBook, f: OldInventory): CloudData {
    const d = new CloudData();
    const c = new CloudContent();
    const p = new CloudProgress();
    c.title = row.title;
    c.author = row.author ?? '';
    c.fileType = row.fileType ?? 'txt';
    c.syncId = row.syncId;
    c.description = row.description ?? '';
    c.totalChapters = row.totalChapters;
    c.createdAt = row.createdAt ?? 0;
    c.chapterSplitMode = row.chapterSplitMode ?? 0;
    c.archivePages = row.archivePages;
    c.contentHash = row.contentHash ?? '';
    p.currentChapterIndex = row.currentChapterIndex ?? 0;
    p.currentPageIndex = row.currentPageIndex ?? 0;
    p.scrollY = row.scrollY ?? 0;
    p.currentPageStartOffset = row.currentPageStartOffset ?? 0;
    p.readAt = row.readAt;
    if (row.publicComic) {
      const catalog = new CloudCatalog();
      catalog.id = row.publicComic.id;
      catalog.source = row.publicComic.source;
      catalog.chapters = row.publicComic.chapters.map(CloudLegacy.chapter);
      c.publicComic = catalog;
      c.totalChapters = catalog.chapters.length;
      p.readAt = row.publicComic.readAt ?? p.readAt;
      p.remoteChapterId = catalog.chapters[p.currentChapterIndex]?.id;
    }
    d.content = c;
    d.progress = p;
    d.id = c.syncId;
    d.title = c.title;
    d.author = c.author;
    d.fileType = c.fileType;
    d.comic = c.fileType === 'epub-comic' || c.fileType === 'remote-manga';
    d.archive = (c.archivePages ?? 0) > 0;
    d.category = row.category || '未分类';
    d.finished = row.finishedAt ?? 0;
    d.pin = row.pinnedAt ?? 0;
    d.bookmarks = (f.bookmarks ?? []).filter((m: CloudAnnotation): boolean =>
      m.bookSyncId === c.syncId && CloudLedger.validId(m.syncId) && !this.gone('bookmark',m.syncId,m.updatedAt))
      .map((a: CloudAnnotation): CloudAnnotation => CloudLegacy.annotation(a,false));
    d.notes = (f.notes ?? []).filter((n: CloudAnnotation): boolean =>
      n.bookSyncId === c.syncId && CloudLedger.validId(n.syncId) && !this.gone('note',n.syncId,n.updatedAt))
      .map((a: CloudAnnotation): CloudAnnotation => CloudLegacy.annotation(a,true));
    return d;
  }
}
