import { common } from '@kit.AbilityKit';
import { fileIo as fs, hash } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { BookRecord, BookmarkRecord, ChapterRecord, LibrarySnapshot, NoteRecord, TextPosition } from '../model/Models';
import { ComicIssue, ComicSource, ComicSubscription, ComicWork, comicKey } from '../comic/Comics';
import { ArchiveGuard } from '../parser/ArchiveGuard';
import { ComicArchive } from '../parser/ComicArchive';
import { CloudAnnotation, CloudCatalog, CloudContent, CloudData, CloudIssue, CloudLedger, CloudProgress } from './CloudLedger';
import { CloudDav } from './CloudDav';
import { DataCodec } from './DataCodec';
import { LibraryStore } from './LibraryStore';
import { StorageIO } from './StorageIO';
import { OnlineBookExporter } from './OnlineBookExporter';
import { TextAnchors } from './TextAnchors';
import { SyncBook, WebDavSyncService } from './WebDavSyncService';

export class CloudBooks {
  private context: common.UIAbilityContext;
  private transport: CloudDav;
  private archive: WebDavSyncService;
  constructor(context: common.UIAbilityContext, transport: CloudDav) {
    this.context = context;
    this.transport = transport;
    this.archive = new WebDavSyncService(context);
  }

  static imageBook(book: BookRecord): boolean { return ['images','cbz','zip'].includes(book.fileType); }

  static eligible(book: BookRecord): boolean {
    if (!book.downloadComplete || !book.totalChapters || book.syncId?.startsWith('private-')) return false;
    if (book.subscription) {
      const sub = book.subscription;
      return book.fileType === 'remote-manga' && ComicSource.publicReader(sub.work.source) && !sub.work.scope &&
        sub.issues.length > 0 && sub.issues.length <= 20000;
    }
    return CloudBooks.imageBook(book) || /^(?:epub-comic|(?:online-)?(?:epub|txt))$/.test(book.fileType);
  }

  static identify(snapshot: LibrarySnapshot, book: BookRecord): void {
    if (!CloudBooks.eligible(book)) throw new Error('私有书库、未完成或缺少章节的书籍不参与云端同步');
    if (!book.syncId) book.syncId = util.generateRandomUUID().toLowerCase();
    if (!CloudLedger.validId(book.syncId) || book.syncId.length > 128 ||
      snapshot.books.some((item: BookRecord): boolean => item.id !== book.id && item.syncId === book.syncId)) {
      throw new Error('本机书籍标识无效或重复，请先检查书架');
    }
    for (const mark of snapshot.bookmarks) {
      if (mark.bookId === book.id && !mark.syncId) mark.syncId = util.generateRandomUUID().toLowerCase();
    }
    for (const note of snapshot.notes) {
      if (note.bookId === book.id && !note.syncId) note.syncId = util.generateRandomUUID().toLowerCase();
    }
  }

  static validCatalog(c: CloudCatalog): boolean {
    if (!c || !ComicSource.publicReader(c.source) || !Array.isArray(c.chapters) ||
      !c.chapters.length || c.chapters.length > 20000) return false;
    const dex = c.source === 'mangadex';
    const valid = (id: string): boolean => typeof id === 'string' &&
      (dex ? CloudLedger.UUID.test(id.toLowerCase()) : /^[1-9][0-9]{0,14}$/.test(id));
    if (!valid(c.id)) return false;
    const seen = new Set<string>();
    let readable = false;
    for (const row of c.chapters) {
      if (!row || !valid(row.id) || seen.has(row.id) || (!dex && row.id !== c.id) ||
        (row.title !== undefined && typeof row.title !== 'string') || (row.language !== undefined && typeof row.language !== 'string') ||
        (row.volume !== undefined && typeof row.volume !== 'string') || (row.number !== undefined && typeof row.number !== 'string') ||
        (row.group !== undefined && typeof row.group !== 'string') || (row.pages !== undefined && (!Number.isSafeInteger(row.pages) || row.pages < 0)) ||
        (row.published !== undefined && !Number.isSafeInteger(row.published)) ||
        (row.unavailable !== undefined && typeof row.unavailable !== 'boolean')) return false;
      if (!row.unavailable) readable = true;
      seen.add(row.id);
    }
    return readable;
  }

  static validate(id: string, data: CloudData): CloudContent {
    const c = data.content;
    if (!CloudLedger.validId(id) || id.length > 128 || id.startsWith('private-') || !c || c.syncId !== id ||
      !Number.isSafeInteger(c.totalChapters) || c.totalChapters < 1 || c.totalChapters > 50000 ||
      typeof c.title !== 'string' || !c.title.trim() || typeof c.fileType !== 'string') throw new Error('书籍资料不完整');
    if (c.publicComic) {
      if (data.archive || !data.comic || c.fileType !== 'remote-manga' || c.contentHash ||
        !CloudBooks.validCatalog(c.publicComic) || c.publicComic.chapters.length !== c.totalChapters) {
        throw new Error('不支持此在线漫画目录，已保留本机版本');
      }
    } else {
      if (!/^[a-f0-9]{64}$/.test(c.contentHash)) throw new Error('正文摘要无效');
      if (data.archive) {
        if (!data.comic || c.fileType !== 'remote-manga' || c.totalChapters !== 1 || !Number.isSafeInteger(c.archivePages) ||
          !c.archivePages || c.archivePages < 1 || c.archivePages > 5000) throw new Error('云端图片漫画页数异常');
      } else if (!/^(?:epub-comic|(?:online-)?(?:epub|txt))$/.test(c.fileType)) throw new Error('云端文件类型尚不支持');
    }
    return c;
  }

  static header(book: BookRecord): CloudData {
    const result = new CloudData();
    result.id = book.syncId;
    result.title = book.title;
    result.author = book.author;
    result.archive = CloudBooks.imageBook(book);
    result.fileType = result.archive ? 'remote-manga' : book.fileType;
    result.comic = result.fileType === 'remote-manga' || result.fileType === 'epub-comic';
    return result;
  }

  private static catalog(sub: ComicSubscription): CloudCatalog {
    const c = new CloudCatalog();
    c.source = sub.work.source;
    c.id = sub.work.id;
    c.chapters = sub.issues.map((issue: ComicIssue): CloudIssue => {
      const row = new CloudIssue();
      row.id = issue.id;
      row.title = issue.title;
      row.volume = issue.volume;
      row.number = issue.number;
      row.language = issue.language;
      row.group = issue.group;
      row.pages = issue.pages;
      row.published = Date.parse(issue.date) || 0;
      return row;
    });
    if (!CloudBooks.validCatalog(c)) throw new Error('公开目录不完整，无法同步');
    return c;
  }

  static snapshot(s: LibrarySnapshot, book: BookRecord, fields: string[] = CloudLedger.FIELDS): CloudData {
    if (!CloudBooks.eligible(book)) throw new Error('该书仅保存在本机');
    const d = CloudBooks.header(book);
    if (fields.includes('category')) d.category = book.category || '未分类';
    if (fields.includes('pin')) d.pin = book.pinnedAt || 0;
    if (fields.includes('finished')) d.finished = book.finishedAt || 0;
    if (fields.includes('content')) {
      const content = new CloudContent();
      content.syncId = book.syncId;
      content.title = book.title;
      content.author = book.author;
      content.fileType = d.fileType!;
      content.totalChapters = d.archive ? 1 : book.totalChapters;
      content.description = book.description || '';
      content.createdAt = book.createdAt;
      content.chapterSplitMode = book.splitMode ?? 0;
      if (book.subscription) content.publicComic = CloudBooks.catalog(book.subscription);
      else content.contentHash = book.syncContentHash || '';
      if (d.archive) content.archivePages = book.cloudPages ?? book.totalChapters;
      d.content = content;
    }
    if (fields.includes('progress')) {
      const p = new CloudProgress();
      p.currentChapterIndex = d.archive ? 0 : book.currentChapterIndex;
      p.currentPageIndex = d.archive ? (LibraryStore.loadChapters(book)[book.currentChapterIndex]?.originalPage ??
        book.currentChapterIndex) : book.currentPageIndex;
      if (d.archive && !book.cloudPages) p.currentPageIndex = book.currentChapterIndex;
      if (book.subscription) {
        p.remoteChapterId = book.subscription.currentId || book.subscription.issues[book.currentChapterIndex]?.id;
        p.readAt = book.lastReadAt ?? 0;
      } else if (!d.comic) {
        p.currentPageStartOffset = book.position?.offset ?? 0;
        p.scrollY = Math.max(0,Math.floor(book.scrollOffset || 0));
        const ch = LibraryStore.loadChapters(book)[book.currentChapterIndex];
        if (ch) {
          p.chapterTitle = ch.title;
          p.textAnchor = TextAnchors.encode(book.syncId,p.currentChapterIndex,ch,p.currentPageStartOffset);
        }
      }
      d.progress = p;
    }
    if (fields.includes('bookmarks')) {
      d.bookmarks = s.bookmarks.filter((m: BookmarkRecord): boolean => m.bookId === book.id).map((m: BookmarkRecord): CloudAnnotation => {
        const r = new CloudAnnotation();
        r.bookSyncId = book.syncId;
        r.syncId = m.syncId;
        r.chapterTitle = m.chapterTitle;
        r.chapterIndex = m.chapterIndex;
        r.pageIndex = m.pageIndex;
        r.pageStartOffset = Math.floor(m.scrollOffset || 0);
        r.summary = m.summary;
        r.createdAt = m.createdAt;
        r.updatedAt = m.updatedAt || m.createdAt;
        return r;
      });
    }
    if (fields.includes('notes')) {
      const list = s.notes.filter((n: NoteRecord): boolean => n.bookId === book.id);
      const chapters: ChapterRecord[] = list.length > 0 ? LibraryStore.loadChapters(book) : [];
      d.notes = list.map((m: NoteRecord): CloudAnnotation => {
        const r = new CloudAnnotation();
        r.bookSyncId = book.syncId;
        r.syncId = m.syncId;
        r.chapterTitle = chapters[m.chapterIndex]?.title ?? '';
        r.chapterIndex = m.chapterIndex;
        r.pageIndex = m.paragraphIndex;
        r.pageStartOffset = Math.max(0,m.textStartOffset);
        r.noteText = m.noteText;
        r.replyTo = m.replyTo;
        r.selectedText = m.selectedText;
        r.color = parseInt('66' + m.color.slice(-6),16) || 0x66ffe08a;
        r.createdAt = m.createdAt;
        r.updatedAt = m.updatedAt || m.createdAt;
        return r;
      });
    }
    return d;
  }

  async publish(book: BookRecord, data: CloudData, known?: CloudContent,
    legacyUpload?: (hash: string, file: string) => Promise<void>): Promise<void> {
    const c = data.content;
    if (!c || c.publicComic) return;
    if (c.contentHash && c.contentHash === known?.contentHash) {
      const verified = this.context.cacheDir + '/' + LibraryStore.unique('verify') + '.zip';
      try { await this.transport.downloadArchive(c.contentHash,verified); }
      finally { LibraryStore.deleteRecursively(verified); }
      return;
    }
    let file = '';
    try {
      if (data.archive) {
        const pages = LibraryStore.loadChapters(book);
        if (!pages.length || pages.length !== book.totalChapters) throw new Error('漫画页不完整');
        const paths = pages.map((ch: ChapterRecord): string => {
          const path = ch.content.slice(6);
          if (!ch.content.startsWith('image:') || !path.startsWith(LibraryStore.rootDir(this.context) + '/books/') ||
            path.includes('..') || !fs.accessSync(path) || fs.lstatSync(path).isSymbolicLink()) throw new Error('未找到本机漫画图片');
          return path;
        });
        file = this.context.cacheDir + '/' + LibraryStore.unique('images') + '.zip';
        OnlineBookExporter.writeCloudPages(file,paths);
        c.archivePages = paths.length;
      } else {
        file = (await this.archive.createArchive(book)).path;
      }
      data.size = StorageIO.size(file);
      try {
        c.contentHash = (await hash.hash(file,'sha256')).toLowerCase();
      } catch (e) {
        throw StorageIO.failure('无法校验本机书籍，已停止上传',e as Error);
      }
      CloudBooks.validate(book.syncId,data);
      if (legacyUpload) await legacyUpload(c.contentHash,file);
      else await this.transport.uploadArchive(c.contentHash,file);
      book.syncContentHash = c.contentHash;
      if (data.archive) book.cloudPages = undefined;
    } finally {
      if (file) {
        try { StorageIO.remove(file); }
        catch (_) { console.warn('临时书籍压缩包清理失败'); }
      }
    }
  }

  private async images(book: BookRecord, c: CloudContent, archive: string): Promise<void> {
    const root = LibraryStore.generation(this.context,book.id);
    const stage = root + '/unpack';
    try {
      const count = c.archivePages ?? 0;
      const sizes = new Map<string,number>();
      const names = ArchiveGuard.check(archive,ComicArchive.MAX_TOTAL,5000,sizes,ComicArchive.MAX_PAGE);
      if (names.length !== count) throw new Error('漫画页数与云端清单不符');
      let expanded = 0;
      for (let n = 0; n < count; n++) {
        const size = sizes.get('p' + n);
        if (!size || size < 16) throw new Error('缺少漫画页');
        expanded += size;
      }
      ComicArchive.space(root,2 * expanded);
      LibraryStore.ensureDirectory(stage);
      await zlib.decompressFile(archive,stage);
      const pages: ChapterRecord[] = [];
      for (let n = 0; n < count; n++) {
        this.transport.check();
        const path = stage + '/p' + n;
        const st = fs.lstatSync(path);
        if (st.isSymbolicLink() || !st.isFile() || st.size !== sizes.get('p' + n)) throw new Error('漫画页损坏');
        const batch = await ComicArchive.prepare(path,root,n);
        batch.forEach((page: ChapterRecord): void => { pages.push(page); });
        if (pages.length > 6000) throw new Error('漫画长图过多');
      }
      book.originalFilePath = root + '/original.cbz';
      OnlineBookExporter.writeComicArchive(book.originalFilePath,pages.map((page: ChapterRecord): string => page.content.slice(6)));
      book.chapterFilePath = root + '/chapters.json';
      LibraryStore.saveChapters(book.chapterFilePath,pages);
      book.coverPath = pages[0].content.slice(6);
      book.fileType = 'cbz';
      book.totalChapters = pages.length;
      book.cloudPages = count;
      book.syncContentHash = c.contentHash;
      LibraryStore.deleteRecursively(stage);
    } catch (error) {
      LibraryStore.deleteRecursively(root);
      throw new Error((error as Error).message || '漫画文件读取失败，保留本机副本');
    }
  }

  private static online(book: BookRecord, c: CloudContent, catalog: CloudCatalog): void {
    const sub = new ComicSubscription();
    const work = new ComicWork(catalog.source,catalog.id);
    work.title = c.title;
    work.authors = c.author ? [c.author] : [];
    work.description = c.description ?? '';
    work.link = catalog.source === 'xkcd' ? 'https://xkcd.com/' + catalog.id + '/' :
      catalog.source === 'pixiv' ? 'https://www.pixiv.net/artworks/' + catalog.id :
      'https://mangadex.org/title/' + catalog.id;
    sub.work = work;
    sub.issues = catalog.chapters.filter((issue: CloudIssue): boolean => !issue.unavailable).map((src: CloudIssue): ComicIssue => {
      const issue = new ComicIssue(src.id,src.title || '章节',Math.max(0,src.pages || 0));
      issue.language = src.language ?? '';
      issue.number = src.number ?? '';
      issue.volume = src.volume ?? '';
      issue.group = src.group ?? '';
      if (src.published > 0 && src.published < 8640000000000000) issue.date = new Date(src.published).toISOString();
      return issue;
    });
    const old = book.subscription;
    if (old) {
      if (comicKey(old.work) !== comicKey(work)) throw new Error('云端漫画与本机来源不一致，已中止替换');
      if (old.currentId && !sub.issues.some((issue: ComicIssue): boolean => issue.id === old.currentId)) {
        throw new Error('云端目录不含在读译本，请先确认版本');
      }
      sub.currentId = old.currentId;
      sub.group = old.group;
      sub.language = old.language;
      sub.enabled = old.enabled;
      sub.work.cover = old.work.cover;
      sub.work.type = old.work.type;
      sub.work.series = old.work.series;
    } else {
      sub.enabled = work.source === 'mangadex';
      sub.language = sub.issues[0].language;
    }
    book.fileType = 'remote-manga';
    book.stableSource = comicKey(work);
    book.comicKind = work.type;
    book.subscription = sub;
    book.favorite = true;
    book.totalChapters = sub.issues.length;
    book.syncContentHash = '';
    book.currentChapterIndex = Math.max(0,sub.issues.findIndex((issue: ComicIssue): boolean => issue.id === sub.currentId));
  }

  private static progress(book: BookRecord, p: CloudProgress): void {
    const chapter = p.currentChapterIndex ?? 0;
    const page = p.currentPageIndex ?? 0;
    if (!Number.isSafeInteger(chapter) || chapter < 0 || !Number.isSafeInteger(page) || page < 0 ||
      !Number.isSafeInteger(p.currentPageStartOffset ?? 0) || !Number.isFinite(p.scrollY ?? 0)) throw new Error('阅读位置无效');
    book.currentPageIndex = page;
    book.currentChapterIndex = chapter;
    book.scrollOffset = Math.max(0,p.scrollY || 0);
    if (book.subscription) {
      const sub = book.subscription;
      const at = p.remoteChapterId ? sub.issues.findIndex((issue: ComicIssue): boolean => issue.id === p.remoteChapterId) : chapter;
      if (at < 0 || !sub.issues[at]) throw new Error('目录缺少在读话或译本，保留本机进度');
      sub.currentId = sub.issues[at].id;
      book.currentChapterIndex = at;
      book.lastReadAt = p.readAt ?? 0;
    } else if (CloudBooks.imageBook(book)) {
      const pages = LibraryStore.loadChapters(book);
      const at = book.cloudPages ? pages.findIndex((ch: ChapterRecord): boolean => ch.originalPage === page) : page;
      if (at < 0 || !pages[at]) throw new Error('找不到云端对应的漫画页');
      book.currentChapterIndex = at;
      book.currentPageIndex = 0;
    } else {
      const ch = LibraryStore.loadChapters(book)[chapter];
      if (!ch) throw new Error('云端进度对应章节暂不可用');
      book.position = new TextPosition();
      const offset = p.currentPageStartOffset ?? 0;
      if (offset > 0) {
        const verified = p.textAnchor ? TextAnchors.resolve(book.syncId,chapter,ch,offset,p.textAnchor) : offset;
        const prefix = TextAnchors.prefix(ch);
        const body = TextAnchors.body(ch);
        const chosen = verified >= prefix ? verified : offset;
        if (chosen >= prefix && chosen - prefix <= body.length && TextAnchors.boundary(body,chosen-prefix)) {
          book.position = TextAnchors.capture(ch,chosen-prefix);
          if (p.textAnchor && verified >= prefix) book.scrollOffset = 0;
        } else if (chosen < prefix) book.position.offset = chosen;
      }
    }
  }

  private static annotations(s: LibrarySnapshot, book: BookRecord, rows: CloudAnnotation[], notes: boolean): void {
    const ids = CloudLedger.byId(rows);
    if (ids.size !== rows.length) throw new Error('云端标注编号重复');
    ids.forEach((r: CloudAnnotation,id: string): void => {
      if (r.bookSyncId !== book.syncId || !Number.isSafeInteger(r.chapterIndex) || r.chapterIndex < 0 ||
        r.chapterIndex >= book.totalChapters || !Number.isSafeInteger(r.pageStartOffset ?? 0) ||
        s.bookmarks.some((item: BookmarkRecord): boolean => item.bookId !== book.id && item.syncId === id) ||
        s.notes.some((item: NoteRecord): boolean => item.bookId !== book.id && item.syncId === id)) {
        throw new Error('标注归属或位置异常，保留原记录');
      }
    });
    if (notes) {
      const old = s.notes.filter((n: NoteRecord): boolean => n.bookId === book.id);
      s.notes = s.notes.filter((n: NoteRecord): boolean => n.bookId !== book.id);
      for (const r of rows) {
        const item = old.find((n: NoteRecord): boolean => n.syncId === r.syncId) ?? new NoteRecord();
        if (!item.id) item.id = LibraryStore.unique('note');
        item.bookId = book.id;
        item.syncId = r.syncId;
        item.chapterIndex = r.chapterIndex;
        item.paragraphIndex = r.pageIndex ?? 0;
        item.textStartOffset = r.pageStartOffset ?? 0;
        item.selectedText = r.selectedText ?? '';
        item.textEndOffset = item.textStartOffset + item.selectedText.length;
        item.color = '#' + ((r.color ?? 0x66ffe08a) >>> 0).toString(16).padStart(8,'0').slice(-6);
        item.noteText = r.noteText ?? '';
        item.replyTo = r.replyTo;
        item.createdAt = r.createdAt;
        item.updatedAt = r.updatedAt;
        s.notes.push(item);
      }
    } else {
      const old = s.bookmarks.filter((m: BookmarkRecord): boolean => m.bookId === book.id);
      s.bookmarks = s.bookmarks.filter((m: BookmarkRecord): boolean => m.bookId !== book.id);
      for (const r of rows) {
        const item = old.find((m: BookmarkRecord): boolean => m.syncId === r.syncId) ?? new BookmarkRecord();
        if (!item.id) item.id = LibraryStore.unique('mark');
        item.bookId = book.id;
        item.syncId = r.syncId;
        item.chapterIndex = r.chapterIndex;
        item.pageIndex = r.pageIndex ?? 0;
        item.scrollOffset = r.pageStartOffset ?? 0;
        item.summary = r.summary ?? '';
        item.chapterTitle = r.chapterTitle ?? '';
        item.createdAt = r.createdAt;
        item.updatedAt = r.updatedAt;
        s.bookmarks.push(item);
      }
    }
  }

  async install(s: LibrarySnapshot, id: string, data: CloudData, fields: string[], legacy: boolean = false): Promise<BookRecord> {
    const c = CloudBooks.validate(id,data);
    const existing = s.books.find((b: BookRecord): boolean => b.syncId === id);
    if (!existing && !fields.includes('content')) throw new Error('先选择下载正文');
    if (existing && !CloudBooks.eligible(existing)) throw new Error('无法替换私人书库或未完成的书籍');
    if (existing && (CloudBooks.imageBook(existing) !== !!data.archive ||
      (existing.fileType === 'epub-comic') !== (c.fileType === 'epub-comic') || !!existing.subscription !== !!c.publicComic)) {
      throw new Error('云端书籍类型和本机不同，已保留原书');
    }
    const book = existing ?? new BookRecord();
    if (!existing) {
      book.id = LibraryStore.unique('cloud');
      book.syncId = id;
    }
    if (fields.includes('content')) {
      if (c.publicComic) {
        if (existing && !existing.subscription) throw new Error('书籍类型发生变化，请核对版本');
        CloudBooks.online(book,c,c.publicComic);
      } else if (!existing || existing.syncContentHash !== c.contentHash || !StorageIO.exists(existing.chapterFilePath)) {
        if (existing?.subscription) throw new Error('书籍类型发生变化，请核对版本');
        const file = this.context.cacheDir + '/' + LibraryStore.unique('cloud-book') + '.zip';
        try {
          await this.transport.downloadArchive(c.contentHash,file);
          if (data.archive) await this.images(book,c,file);
          else {
            const remote = new SyncBook();
            remote.syncId = id;
            remote.totalChapters = c.totalChapters;
            remote.fileType = c.fileType;
            remote.contentHash = c.contentHash;
            await this.archive.unpackFile(book,remote,file,legacy);
            book.fileType = c.fileType;
          }
        } finally { LibraryStore.deleteRecursively(file); }
      }
      if (existing && (s.notes.some((n: NoteRecord): boolean => n.bookId === book.id && n.chapterIndex >= book.totalChapters) ||
        s.bookmarks.some((m: BookmarkRecord): boolean => m.bookId === book.id && m.chapterIndex >= book.totalChapters))) {
        throw new Error('新版本缺少标注所在章节，已保留本机版本');
      }
      if (existing && book.currentChapterIndex >= book.totalChapters && !(fields.includes('progress') && data.progress)) {
        throw new Error('新版本缺少在读章节，已保留本机版本');
      }
      book.title = c.title;
      book.author = c.author || '未知作者';
      book.createdAt = c.createdAt || Date.now();
      book.description = c.description || '';
      book.splitMode = c.chapterSplitMode;
      book.availableChapters = book.totalChapters;
      book.downloadComplete = true;
    }
    if (fields.includes('category') && data.category !== undefined) book.category = data.category || '未分类';
    if (fields.includes('pin') && data.pin !== undefined) book.pinnedAt = data.pin;
    if (fields.includes('finished') && data.finished !== undefined) book.finishedAt = data.finished;
    if (fields.includes('progress') && data.progress) CloudBooks.progress(book,data.progress);
    if (fields.includes('notes') && data.notes) CloudBooks.annotations(s,book,data.notes,true);
    if (fields.includes('bookmarks') && data.bookmarks) CloudBooks.annotations(s,book,data.bookmarks,false);
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    if (!existing) s.books.push(book);
    return book;
  }
}
