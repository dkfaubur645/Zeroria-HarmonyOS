import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import {
  BackupBookRecord,
  BackupDocument,
  BookRecord,
  BookmarkRecord,
  ChapterRecord,
  LibrarySnapshot,
  NoteRecord
} from '../model/Models';
import { LibraryStore } from './LibraryStore';
import { OnlineDownloadManager } from './OnlineDownloadManager';

export class BackupPreview {
  document: BackupDocument = new BackupDocument();
  conflicts: number = 0;
  missing: number = 0;
  revision: number = 0;

  summary(): string {
    return '共 ' + this.document.books.length + ' 本，冲突 ' + this.conflicts + ' 本，缺正文或图片 ' +
      this.missing + ' 本将跳过。备份含章节、书签和笔记，不含原文件、漫画图片和账号。';
  }
}

export class BackupService {
  static async exportBackup(context: common.UIAbilityContext, snapshot: LibrarySnapshot): Promise<void> {
    const document = new BackupDocument();
    document.exportedAt = Date.now();
    document.settings = snapshot.settings;
    document.dailyReading = snapshot.dailyReading;
    document.readingGoalMinutes = snapshot.readingGoalMinutes;
    document.bookshelfBackgroundOpacity = snapshot.bookshelfBackgroundOpacity;
    document.bookshelfGridMode = snapshot.bookshelfGridMode;
    document.bookshelfSortMode = snapshot.bookshelfSortMode;
    document.userName = snapshot.userName;
    const local = snapshot.books.filter((b: BookRecord): boolean => b.fileType !== 'remote-manga' && !b.subscription);
    const include = new Set<string>(local.map((b: BookRecord): string => b.id));
    document.bookmarks = snapshot.bookmarks.filter((m: BookmarkRecord): boolean => include.has(m.bookId));
    document.notes = snapshot.notes.filter((n: NoteRecord): boolean => include.has(n.bookId));
    local.forEach((book: BookRecord) => {
      const item = new BackupBookRecord();
      item.book = BackupService.copyBook(book);
      item.book.syncId = book.syncId;
      item.book.originalFilePath = '';
      item.book.chapterFilePath = '';
      item.book.downloadKey = '';
      item.chapters = LibraryStore.loadChapters(book).map((c: ChapterRecord): ChapterRecord =>
        new ChapterRecord(c.title, c.content.startsWith('image:') ? 'image:missing' : c.content));
      document.books.push(item);
    });

    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [`Zeroria-backup-${BackupService.dateName()}.json`];
    options.fileSuffixChoices = ['JSON 备份|.json'];
    const uris = await new picker.DocumentViewPicker(context).save(options);
    if (uris.length === 0) {
      throw new Error('未选择保存位置');
    }
    const file = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, JSON.stringify(document));
    } finally {
      fs.closeSync(file);
    }
  }

  static async preview(context: common.UIAbilityContext): Promise<BackupPreview> {
    if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先完成或暂停下载，再恢复备份');
    const options = new picker.DocumentSelectOptions();
    options.fileSuffixFilters = ['Zeroria 备份|.json'];
    options.maxSelectNumber = 1;
    const uris = await new picker.DocumentViewPicker(context).select(options);
    if (uris.length === 0) throw new Error('Cancel');
    return BackupService.inspect(BackupService.readUriText(uris[0]), LibraryStore.load(context));
  }

  static inspect(text: string, snapshot: LibrarySnapshot): BackupPreview {
    const document = JSON.parse(text) as BackupDocument;
    if (!document || !Array.isArray(document.books) || document.books.length > 10000) {
      throw new Error('未找到有效的书库清单');
    }
    if (document.schema || document.kind) throw new Error('这是 WebDAV 同步数据，请使用云端书架');
    if (document.version === 2 || (document.books.length > 0 && !document.books[0].book &&
      !document.books[0].chapters)) {
      throw new Error('Android 书架备份只含资料和阅读记录，缺少正文和图片。请使用 WebDAV 同步');
    }
    if (document.version !== 1) throw new Error('暂不支持此备份版本');
    const result = new BackupPreview();
    result.document = document;
    result.revision = snapshot.revision;
    const ids = new Set<string>();
    document.books.forEach((entry: BackupBookRecord): void => {
      const book = entry.book;
      if (!book || !book.id || ids.has(book.id) || typeof book.title !== 'string' || !book.title.trim() ||
        typeof book.author !== 'string' || !Array.isArray(entry.chapters) || entry.chapters.length > 50000) {
        throw new Error('备份中的书籍标识或目录异常');
      }
      ids.add(book.id);
      if (entry.chapters.some((c: ChapterRecord): boolean => !c || typeof c.content !== 'string' ||
        typeof c.title !== 'string' || !c.content.trim())) throw new Error('章节损坏，未恢复任何书籍');
      if (BackupService.missing(entry)) {
        result.missing++;
        return;
      }
      if (book.downloadComplete !== false && book.totalChapters > 0 && entry.chapters.length !== book.totalChapters) {
        throw new Error('章节数量不匹配，未恢复任何书籍');
      }
      if (BackupService.candidates(snapshot, book).length > 0) result.conflicts++;
    });
    if (document.notes !== undefined && (!Array.isArray(document.notes) ||
      document.notes.some((n: NoteRecord): boolean => !n || !ids.has(n.bookId) || typeof n.noteText !== 'string'))) {
      throw new Error('备份的笔记记录无效');
    }
    if (document.bookmarks !== undefined && (!Array.isArray(document.bookmarks) ||
      document.bookmarks.some((b: BookmarkRecord): boolean => !b || !ids.has(b.bookId)))) throw new Error('备份的书签记录无效');
    return result;
  }

  private static missing(entry: BackupBookRecord): boolean {
    return !entry.chapters.length || entry.chapters.some((c: ChapterRecord): boolean => c.content.startsWith('image:'));
  }

  private static candidates(snapshot: LibrarySnapshot, source: BookRecord): BookRecord[] {
    const exact = snapshot.books.filter((b: BookRecord): boolean =>
      (source.syncId?.length > 0 && b.syncId === source.syncId) || b.restoredFrom === source.id ||
      (b.id === source.id && b.createdAt === source.createdAt));
    if (exact.length) return exact;
    return snapshot.books.filter((b: BookRecord): boolean => b.title === source.title && b.author === source.author);
  }

  static restore(context: common.UIAbilityContext, plan: BackupPreview, mode: string, settings: boolean = false): number {
    if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先暂停下载');
    const base = LibraryStore.load(context);
    if (base.revision !== plan.revision) throw new Error('当前书库已变化，请重新预览');
    const snapshot = LibraryStore.clone(base);
    const document = plan.document;
    const idMap = new Map<string, string>();
    const replaced = new Set<string>();
    let restored = 0;
    document.books.forEach((item: BackupBookRecord): void => {
      if (BackupService.missing(item)) return;
      const matches = BackupService.candidates(base, item.book);
      if (matches.length > 0 && mode === 'skip') return;
      const chosen = mode === 'replace' && matches.length === 1 ? matches[0] : undefined;
      if (matches.length && mode === 'replace' && (!chosen || replaced.has(chosen.id) ||
        (!item.book.syncId || chosen.syncId !== item.book.syncId) &&
        chosen.restoredFrom !== item.book.id && chosen.id !== item.book.id)) {
        throw new Error('无法唯一确认同名书，请改用保留两本或跳过冲突');
      }
      const id = chosen?.id ?? LibraryStore.unique('restore');
      if (chosen) replaced.add(id);
      const book = BackupService.copyBook(item.book);
      book.id = id;
      book.restoredFrom = item.book.id;
      book.originalFilePath = chosen?.originalFilePath ?? '';
      book.coverPath = chosen?.coverPath;
      book.downloadKey = chosen?.downloadKey ?? '';
      book.syncId = chosen?.syncId || LibraryStore.unique('local');
      book.downloadRevision = (chosen?.downloadRevision ?? 0) + 1;
      book.chapterFilePath = LibraryStore.generation(context, id) + '/chapters.json';
      book.totalChapters = book.downloadComplete ? item.chapters.length : Math.max(item.chapters.length, book.totalChapters);
      book.availableChapters = item.chapters.length;
      book.currentChapterIndex = Math.max(0, Math.min(item.chapters.length - 1, book.currentChapterIndex ?? 0));
      book.updatedAt = Date.now();
      book.syncUpdatedAt = book.updatedAt;
      const chapters = item.chapters.map((c: ChapterRecord): ChapterRecord => new ChapterRecord(c.title, c.content));
      LibraryStore.saveChapters(book.chapterFilePath, chapters);
      if (LibraryStore.loadChapters(book).length !== item.chapters.length) throw new Error('写入章节失败');
      idMap.set(item.book.id, id);
      if (chosen) snapshot.books[snapshot.books.findIndex((b: BookRecord): boolean => b.id === id)] = book;
      else snapshot.books.push(book);
      restored++;
    });


    if (document.bookmarks !== undefined) {
      document.bookmarks.forEach((source: BookmarkRecord) => {
        const newBookId = idMap.get(source.bookId);
        if (newBookId !== undefined) {
          const bookmark = BackupService.copyBookmark(source);
          bookmark.bookId = newBookId;
          const duplicated = snapshot.bookmarks.some((existing: BookmarkRecord): boolean =>
            existing.bookId === newBookId && existing.chapterIndex === bookmark.chapterIndex &&
            existing.pageIndex === bookmark.pageIndex && Math.abs(existing.scrollOffset - bookmark.scrollOffset) < 1 &&
            existing.summary === bookmark.summary);
          if (!duplicated) {
            bookmark.id = `${Date.now()}_bookmark_${snapshot.bookmarks.length}`;
            bookmark.syncId = '';
            bookmark.updatedAt = Date.now();
            snapshot.bookmarks.push(bookmark);
          }
        }
      });
    }
    if (document.notes !== undefined) {
      document.notes.forEach((source: NoteRecord) => {
        const newBookId = idMap.get(source.bookId);
        if (newBookId !== undefined) {
          const note = BackupService.copyNote(source);
          note.bookId = newBookId;
          const duplicated = snapshot.notes.some((existing: NoteRecord): boolean => existing.bookId === newBookId &&
            existing.chapterIndex === note.chapterIndex && existing.paragraphIndex === note.paragraphIndex &&
            existing.selectedText === note.selectedText && existing.noteText === note.noteText);
          if (!duplicated) {
            note.id = `${Date.now()}_note_${snapshot.notes.length}`;
            note.syncId = '';
            note.updatedAt = Date.now();
            snapshot.notes.push(note);
          }
        }
      });
    }
    if (!restored && !settings) return 0;
    if (settings && document.settings !== undefined) {
      snapshot.settings = document.settings;
    }
    if (settings && document.dailyReading !== undefined) {
      snapshot.dailyReading = document.dailyReading;
    }
    if (settings && document.readingGoalMinutes > 0) {
      snapshot.readingGoalMinutes = document.readingGoalMinutes;
    }
    if (settings && document.bookshelfBackgroundOpacity >= 0.15 && document.bookshelfBackgroundOpacity <= 0.95) {
      snapshot.bookshelfBackgroundOpacity = document.bookshelfBackgroundOpacity;
    }
    if (settings && typeof document.bookshelfGridMode === 'boolean') {
      snapshot.bookshelfGridMode = document.bookshelfGridMode;
    }
    if (settings && document.bookshelfSortMode >= 0 && document.bookshelfSortMode <= 2) {
      snapshot.bookshelfSortMode = document.bookshelfSortMode;
    }
    if (settings && document.userName !== undefined && document.userName.trim().length > 0) {
      snapshot.userName = document.userName;
    }
    LibraryStore.normalizeSnapshot(snapshot);
    LibraryStore.commit(context, snapshot, 'restore');
    return restored;
  }

  private static readUriText(uri: string): string {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    try {
      const stat = fs.statSync(file.fd);
      if (stat.size < 2 || stat.size > 64 * 1024 * 1024) throw new Error('文件为空或超过 64 MiB，请改用 WebDAV');
      const buffer = new ArrayBuffer(stat.size);
      const length = fs.readSync(file.fd, buffer);
      if (length !== stat.size) throw new Error('备份读取不完整');
      return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer, 0, length));
    } finally {
      fs.closeSync(file);
    }
  }

  private static copyBook(source: BookRecord): BookRecord {
    const book = new BookRecord();
    book.id = source.id;
    book.title = source.title;
    book.author = source.author;
    book.fileType = source.fileType;
    book.category = source.category;
    book.description = source.description;
    book.originalFilePath = source.originalFilePath;
    book.chapterFilePath = source.chapterFilePath;
    book.totalChapters = source.totalChapters;
    book.downloadKey = source.downloadKey ?? '';
    book.downloadComplete = source.downloadComplete ?? true;
    book.availableChapters = source.availableChapters ?? source.totalChapters;
    book.downloadRevision = source.downloadRevision ?? 0;
    book.currentChapterIndex = source.currentChapterIndex;
    book.currentPageIndex = source.currentPageIndex;
    book.scrollOffset = source.scrollOffset;
    book.pinnedAt = source.pinnedAt;
    book.finishedAt = source.finishedAt;
    book.createdAt = source.createdAt;
    book.updatedAt = source.updatedAt;
    return book;
  }

  private static copyBookmark(source: BookmarkRecord): BookmarkRecord {
    const bookmark = new BookmarkRecord();
    bookmark.id = source.id;
    bookmark.bookId = source.bookId;
    bookmark.chapterIndex = source.chapterIndex;
    bookmark.pageIndex = source.pageIndex;
    bookmark.scrollOffset = source.scrollOffset;
    bookmark.chapterTitle = source.chapterTitle;
    bookmark.summary = source.summary;
    bookmark.createdAt = source.createdAt;
    return bookmark;
  }

  private static copyNote(source: NoteRecord): NoteRecord {
    const note = new NoteRecord();
    note.id = source.id;
    note.bookId = source.bookId;
    note.chapterIndex = source.chapterIndex;
    note.paragraphIndex = source.paragraphIndex;
    note.selectedText = source.selectedText;
    note.noteText = source.noteText;
    note.color = source.color;
    note.textStartOffset = source.textStartOffset;
    note.textEndOffset = source.textEndOffset;
    note.createdAt = source.createdAt;
    note.updatedAt = source.updatedAt;
    return note;
  }

  private static dateName(): string {
    const date = new Date();
    const month = `${date.getMonth() + 1}`.padStart(2, '0');
    const day = `${date.getDate()}`.padStart(2, '0');
    return `${date.getFullYear()}-${month}-${day}`;
  }
}
