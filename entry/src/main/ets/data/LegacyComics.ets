import { common } from '@kit.AbilityKit';
import { BookRecord, LibrarySnapshot } from '../model/Models';
import { CloudBooks } from './CloudBooks';
import { CloudDav } from './CloudDav';
import { CloudLedger } from './CloudLedger';
import { DataCodec } from './DataCodec';
import { CloudLegacy, OldBook } from './CloudLegacy';
import { SyncManifest, SyncTombstone, WebDavClient } from './WebDavSyncService';

class ComicInventory {
  schema: number = 1;
  books: OldBook[] = [];
  tombstones: SyncTombstone[] = [];
}

/** Share Android's v1 comics.json without opening, initializing or writing any v2 ledger. */
export class LegacyComics {
  static readonly PATH: string = 'NovelReaderSync/comics.json';
  private rows: Map<string,OldBook> = new Map<string,OldBook>();
  private removed: Map<string,SyncTombstone> = new Map<string,SyncTombstone>();
  private parsed: ComicInventory = new ComicInventory();
  private previous?: Uint8Array;

  static eligible(book: BookRecord): boolean {
    return (CloudBooks.imageBook(book) || !!book.subscription) && CloudBooks.eligible(book);
  }

  private add(row: OldBook): void {
    if (!row || !CloudLedger.validId(row.syncId) || row.fileType !== 'remote-manga' ||
      (row.publicComic && row.archivePages !== undefined)) throw new Error('漫画清单格式异常，已保留原件');
    const old = this.rows.get(row.syncId);
    if (old) {
      const usable = !!(row.publicComic || row.archivePages);
      const prior = !!(old.publicComic || old.archivePages);
      if (usable !== prior ? prior : (old.updatedAt || 0) > (row.updatedAt || 0)) return;
    }
    this.rows.set(row.syncId,row);
  }

  private remember(item: SyncTombstone): void {
    if (item.type !== 'book' || !CloudLedger.validId(item.syncId) ||
      !Number.isSafeInteger(item.deletedAt) || item.deletedAt <= 0) throw new Error('漫画删除记录无效');
    if ((this.removed.get(item.syncId)?.deletedAt ?? 0) < item.deletedAt) this.removed.set(item.syncId,item);
  }

  read(manifest: SyncManifest, bytes?: Uint8Array): void {
    this.previous = bytes;
    manifest.books = manifest.books.filter((book): boolean => {
      if (book.fileType !== 'remote-manga') return true;
      this.add(book as OldBook);
      return false;
    });
    for (const row of manifest.localArchives ?? []) this.add(row);
    manifest.localArchives = undefined;
    if (bytes) {
      this.parsed = JSON.parse(DataCodec.json(bytes,16777216)) as ComicInventory;
      if (this.parsed.schema !== 1 || !Array.isArray(this.parsed.books) ||
        !Array.isArray(this.parsed.tombstones)) throw new Error('漫画清单版本不兼容');
      for (const row of this.parsed.books) this.add(row);
      for (const item of this.parsed.tombstones) this.remember(item);
    }
    for (const item of manifest.tombstones) {
      if (item.type === 'book' && this.rows.has(item.syncId)) this.remember(item);
    }
    for (const book of manifest.books) {
      if (this.rows.has(book.syncId) || this.removed.has(book.syncId)) throw new Error('漫画与小说编号冲突，已保留原件');
    }
    manifest.tombstones = manifest.tombstones.concat(Array.from(this.removed.values()));
  }

  checkLocal(local: LibrarySnapshot): void {
    for (const book of local.books) {
      if ((this.removed.has(book.syncId) || this.rows.has(book.syncId)) &&
        !LegacyComics.eligible(book)) throw new Error('云端漫画与本机其他书籍编号冲突，已保留本机副本');
    }
  }

  describe(local: LibrarySnapshot): string {
    this.checkLocal(local);
    const images = local.books.filter((b): boolean => LegacyComics.eligible(b) && CloudBooks.imageBook(b)).length;
    const publicCount = local.books.filter((b): boolean => LegacyComics.eligible(b) && !!b.subscription).length;
    return '\n云端漫画 ' + this.rows.size + ' 本。本机将同步 ' + images + ' 本本地图片漫画的原图和 ' +
      publicCount + ' 本公开漫画的目录与进度。私人书库、登录信息及在线缓存不上传。迁移到新版后两套进度独立。';
  }

  async merge(context: common.UIAbilityContext, client: WebDavClient, s: LibrarySnapshot, main: SyncManifest): Promise<void> {
    const books = new CloudBooks(context,new CloudDav(client,context.cacheDir + '/legacy-objects'));
    const codec = new CloudLegacy();
    const fields = ['content','progress','category','finished','pin'];
    for (const t of s.syncTombstones) {
      if (!t.account && t.type === 'book' && (this.rows.has(t.syncId) || this.removed.has(t.syncId))) {
        const item = new SyncTombstone();
        item.syncId = t.syncId;
        item.type = 'book';
        item.deletedAt = t.deletedAt;
        this.remember(item);
      }
    }
    const existing = new Map<string,BookRecord>();
    for (const b of s.books) {
      if ((this.rows.has(b.syncId) || this.removed.has(b.syncId)) && !LegacyComics.eligible(b)) {
        throw new Error('本机与云端书籍类型不一致，请检查同步编号');
      }
      if (LegacyComics.eligible(b)) {
        CloudBooks.identify(s,b);
        if (main.books.some((n): boolean => n.syncId === b.syncId)) throw new Error('书籍同步编号冲突');
        existing.set(b.syncId,b);
      }
    }
    for (const row of this.rows.values()) {
      const local = existing.get(row.syncId);
      const stamp = row.updatedAt || 0;
      if ((!row.publicComic && !row.archivePages) || (this.removed.get(row.syncId)?.deletedAt ?? -1) >= stamp ||
        (local && local.syncUpdatedAt >= stamp)) continue;
      const data = codec.comic(row);
      const book = await books.install(s,row.syncId,data,fields,true);
      book.syncUpdatedAt = stamp || book.updatedAt;
      existing.delete(row.syncId);
    }
    for (const book of existing.values()) {
      const old = this.rows.get(book.syncId);
      if ((this.removed.get(book.syncId)?.deletedAt ?? -1) >= book.syncUpdatedAt) continue;
      if (old && (old.publicComic || old.archivePages) && book.syncUpdatedAt === old.updatedAt) continue;
      const data = CloudBooks.snapshot(s,book,fields);
      if (old?.archivePages && data.content?.publicComic || old?.publicComic && data.archive) {
        throw new Error('漫画内容类型冲突，保留两端版本');
      }
      await books.publish(book,data,old,(hash:string,file:string):Promise<void> => client.publishArchive(hash,file));
      const row = CloudBooks.validate(book.syncId,data) as OldBook;
      row.updatedAt = book.syncUpdatedAt;
      row.currentChapterIndex = data.progress?.currentChapterIndex ?? 0;
      row.currentPageIndex = data.progress?.currentPageIndex ?? 0;
      row.currentPageStartOffset = 0;
      row.scrollY = data.progress?.scrollY ?? 0;
      row.readAt = data.progress?.readAt ?? 0;
      if (row.publicComic) row.publicComic.readAt = row.readAt;
      row.category = data.category;
      row.finishedAt = data.finished;
      row.pinnedAt = data.pin;
      this.add(row);
    }
  }

  prepare(main: SyncManifest): Uint8Array | undefined {
    main.tombstones = main.tombstones.filter((item): boolean => {
      if (item.type !== 'book' || !(this.rows.has(item.syncId) || this.removed.has(item.syncId))) return true;
      this.remember(item);
      return false;
    });
    if (!this.rows.size && !this.removed.size) return undefined;
    this.parsed.books = Array.from(this.rows.values()).filter((b):boolean =>
      (this.removed.get(b.syncId)?.deletedAt ?? -1) < (b.updatedAt || 0));
    this.parsed.tombstones = Array.from(this.removed.values());
    const bytes = DataCodec.encode(JSON.stringify(this.parsed));
    if (bytes.length > 16777216) throw new Error('漫画清单超过 16 MiB，已停止发布');
    return bytes;
  }

  async publish(client: WebDavClient, etag: string, bytes?: Uint8Array): Promise<void> {
    if (!bytes || (this.previous && DataCodec.equal(bytes,this.previous))) return;
    if (this.previous) await client.putAtomic('NovelReaderSync/history/previous-comics.json',this.previous);
    await client.putAtomic(LegacyComics.PATH,bytes,etag || '*');
    const saved = await client.get(LegacyComics.PATH);
    if (!saved || !DataCodec.equal(bytes,saved)) throw new Error('漫画清单回读不一致，请重新预览');
  }
}
