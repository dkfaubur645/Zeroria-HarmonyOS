import { StorageIO } from './StorageIO';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BookRecord, ChapterRecord, DailyReadingRecord, LibrarySnapshot, NoteRecord, ReaderSettings, ShelfSection } from '../model/Models';
import { OnlineDownloadState } from './OnlineDownloadState';

const LIBRARY_FILE = 'library.json';

export class LibraryStore {
  static load(context: common.UIAbilityContext): LibrarySnapshot {
    const root = LibraryStore.rootDir(context);
    LibraryStore.ensureDirectory(root);
    const path = `${root}/${LIBRARY_FILE}`;
    let snapshot = LibraryStore.readSnapshot(path);
    if (snapshot === undefined) {
      // A previous known-good copy protects the bookshelf from interrupted writes or malformed JSON.
      snapshot = LibraryStore.readSnapshot(`${path}.bak`);
    }
    if (!snapshot && (StorageIO.exists(path) || StorageIO.exists(path + '.bak'))) {
      throw new Error('书库文件异常，已停止写入。请从恢复点恢复');
    }
    return snapshot ?? new LibrarySnapshot();
  }

  static save(context: common.UIAbilityContext, snapshot: LibrarySnapshot): void {
    const root = LibraryStore.rootDir(context);
    LibraryStore.ensureDirectory(root);
    const current = LibraryStore.readSnapshot(root + '/' + LIBRARY_FILE) ??
      LibraryStore.readSnapshot(root + '/' + LIBRARY_FILE + '.bak');
    current?.books.forEach((stored: BookRecord): void => {
      const book = snapshot.books.find((item: BookRecord): boolean => item.id === stored.id);
      if (book !== undefined && (stored.downloadRevision ?? 0) > (book.downloadRevision ?? 0)) {
        OnlineDownloadState.applyMetadata(book, stored);
      }
    });
    // A screen opened before the first chapter arrived must not erase the new book on save.
    current?.books.filter((stored: BookRecord): boolean => stored.downloadKey?.length > 0 &&
      !snapshot.books.some((item: BookRecord): boolean => item.id === stored.id) &&
      !snapshot.syncTombstones.some((item): boolean => item.type === 'book' && item.syncId === stored.syncId))
      .forEach((stored: BookRecord): void => { snapshot.books.push(stored); });
    if (current && current.revision > (snapshot.revision ?? 0) &&
      (current.operationId ?? '') !== (snapshot.operationId ?? '')) throw new Error('书库已更新，请重新打开');
    if (!current && (StorageIO.exists(root + '/' + LIBRARY_FILE) || StorageIO.exists(root + '/' + LIBRARY_FILE + '.bak'))) {
      throw new Error('已停止写入损坏的书库');
    }
    const previousRevision = snapshot.revision;
    snapshot.revision = Math.max(previousRevision ?? 0, current?.revision ?? 0) + 1;
    try {
      LibraryStore.writeAtomic(root + '/' + LIBRARY_FILE, JSON.stringify(snapshot), true);
    } catch (e) {
      snapshot.revision = previousRevision;
      throw e as Error;
    }
  }

  static normalizeSnapshot(snapshot: LibrarySnapshot): LibrarySnapshot {
    const defaults = new ReaderSettings();
    if (!Number.isSafeInteger(snapshot.revision) || snapshot.revision < 0) snapshot.revision = 0;
    if (!snapshot.operationId) snapshot.operationId = '';
    snapshot.cloudEpoch = snapshot.cloudEpoch ?? '';
    snapshot.cloudOwners = snapshot.cloudOwners ?? {};
    if (snapshot.books === undefined) {
      snapshot.books = new Array<BookRecord>();
    }
    snapshot.books.forEach((book: BookRecord): void => {
      if (book.id === undefined) book.id = '';
      if (book.title === undefined || book.title.trim().length === 0) book.title = '未命名书籍';
      if (book.author === undefined || book.author.trim().length === 0) book.author = '未知作者';
      if (book.fileType === undefined || book.fileType.length === 0) book.fileType = 'txt';
      if (book.category === undefined || book.category.trim().length === 0) book.category = '未分类';
      if (book.description === undefined) book.description = '';
      if (book.originalFilePath === undefined) book.originalFilePath = '';
      if (book.chapterFilePath === undefined) book.chapterFilePath = '';
      if (book.totalChapters === undefined || book.totalChapters < 0) book.totalChapters = 0;
      if (book.currentChapterIndex === undefined || book.currentChapterIndex < 0) book.currentChapterIndex = 0;
      if (book.totalChapters > 0 && book.currentChapterIndex >= book.totalChapters) {
        book.currentChapterIndex = book.totalChapters - 1;
      }
      if (book.currentPageIndex === undefined || book.currentPageIndex < 0) book.currentPageIndex = 0;
      if (book.scrollOffset === undefined || book.scrollOffset < 0) book.scrollOffset = 0;
      if (book.pinnedAt === undefined) book.pinnedAt = 0;
      if (book.finishedAt === undefined) book.finishedAt = 0;
      if (book.createdAt === undefined) book.createdAt = 0;
      if (book.updatedAt === undefined) book.updatedAt = book.createdAt;
      if (book.syncId === undefined) book.syncId = '';
      if (book.syncContentHash === undefined) book.syncContentHash = '';
      if (book.syncUpdatedAt === undefined) book.syncUpdatedAt = 0;
      if (book.downloadKey === undefined) book.downloadKey = '';
      if (book.downloadComplete === undefined) book.downloadComplete = true;
      if (book.availableChapters === undefined) book.availableChapters = book.totalChapters;
      if (book.downloadRevision === undefined) book.downloadRevision = 0;
    });
    if (snapshot.bookmarks === undefined) snapshot.bookmarks = [];
    snapshot.bookmarks.forEach((bookmark): void => {
      if (bookmark.id === undefined) bookmark.id = '';
      if (bookmark.bookId === undefined) bookmark.bookId = '';
      if (bookmark.chapterIndex === undefined || bookmark.chapterIndex < 0) bookmark.chapterIndex = 0;
      if (bookmark.chapterTitle === undefined) bookmark.chapterTitle = '';
      if (bookmark.summary === undefined) bookmark.summary = '';
      if (bookmark.createdAt === undefined) bookmark.createdAt = 0;
      if (bookmark.pageIndex === undefined || bookmark.pageIndex < 0) bookmark.pageIndex = 0;
      if (bookmark.scrollOffset === undefined || bookmark.scrollOffset < 0) bookmark.scrollOffset = 0;
      if (bookmark.updatedAt === undefined) bookmark.updatedAt = bookmark.createdAt;
      if (bookmark.syncId === undefined) bookmark.syncId = '';
    });
    if (snapshot.notes === undefined) snapshot.notes = [];
    snapshot.notes.forEach((note: NoteRecord): void => {
      if (note.id === undefined) note.id = '';
      if (note.bookId === undefined) note.bookId = '';
      if (note.chapterIndex === undefined || note.chapterIndex < 0) note.chapterIndex = 0;
      if (note.paragraphIndex === undefined || note.paragraphIndex < 0) note.paragraphIndex = 0;
      if (note.selectedText === undefined) note.selectedText = '';
      if (note.noteText === undefined) note.noteText = '';
      if (note.createdAt === undefined) note.createdAt = 0;
      if (note.textStartOffset === undefined) note.textStartOffset = -1;
      if (note.textEndOffset === undefined) note.textEndOffset = -1;
      if (note.color === undefined || note.color.length === 0) note.color = '#DDAA43';
      if (note.updatedAt === undefined) note.updatedAt = note.createdAt;
      if (note.syncId === undefined) note.syncId = '';
    });
    if (snapshot.settings === undefined) snapshot.settings = defaults;
    if (snapshot.settings.textSize === undefined || snapshot.settings.textSize < 14 ||
      snapshot.settings.textSize > 32) snapshot.settings.textSize = defaults.textSize;
    if (snapshot.settings.lineHeight === undefined || snapshot.settings.lineHeight < 1.2 ||
      snapshot.settings.lineHeight > 2.2) snapshot.settings.lineHeight = defaults.lineHeight;
    if (snapshot.settings.themeMode === undefined || snapshot.settings.themeMode < 0 ||
      snapshot.settings.themeMode > 5) snapshot.settings.themeMode = defaults.themeMode;
    if (snapshot.settings.firstLineIndent === undefined) snapshot.settings.firstLineIndent = defaults.firstLineIndent;
    if (snapshot.settings.pageMargin === undefined || snapshot.settings.pageMargin < 8 ||
      snapshot.settings.pageMargin > 48) snapshot.settings.pageMargin = defaults.pageMargin;
    if (snapshot.settings.readMode !== 0 && snapshot.settings.readMode !== 1) {
      snapshot.settings.readMode = defaults.readMode;
    }
    if (snapshot.dailyReading === undefined) snapshot.dailyReading = new Array<DailyReadingRecord>();
    snapshot.dailyReading.forEach((daily: DailyReadingRecord): void => {
      if (daily.date === undefined) daily.date = '';
      if (daily.readingMillis === undefined || daily.readingMillis < 0) daily.readingMillis = 0;
      if (daily.syncId === undefined) daily.syncId = '';
      if (daily.createdAt === undefined) daily.createdAt = 0;
    });
    if (snapshot.syncTombstones === undefined) snapshot.syncTombstones = [];
    if (snapshot.syncDeviceId === undefined) snapshot.syncDeviceId = '';
    if (snapshot.profileUpdatedAt === undefined) snapshot.profileUpdatedAt = 0;
    if (snapshot.settingsUpdatedAt === undefined) snapshot.settingsUpdatedAt = 0;
    if (snapshot.readingGoalMinutes === undefined || snapshot.readingGoalMinutes <= 0) {
      snapshot.readingGoalMinutes = 30;
    }
    if (snapshot.bookshelfBackgroundOpacity === undefined || snapshot.bookshelfBackgroundOpacity < 0.15 ||
      snapshot.bookshelfBackgroundOpacity > 0.95) snapshot.bookshelfBackgroundOpacity = 0.32;
    if (snapshot.bookshelfGridMode === undefined) snapshot.bookshelfGridMode = true;
    if (snapshot.bookshelfSortMode === undefined || snapshot.bookshelfSortMode < 0 ||
      snapshot.bookshelfSortMode > 2) snapshot.bookshelfSortMode = 0;
    if (snapshot.userName === undefined || snapshot.userName.trim().length === 0) snapshot.userName = '默认用户';
    if (snapshot.avatarPath === undefined) snapshot.avatarPath = '';
    if (snapshot.avatarHash === undefined) snapshot.avatarHash = '';
    if (snapshot.avatarUpdatedAt === undefined) snapshot.avatarUpdatedAt = 0;
    if (snapshot.activeShelf !== 'comic') snapshot.activeShelf = 'novel';
    if (!snapshot.novels) {
      snapshot.novels = new ShelfSection();
      snapshot.novels.grid = snapshot.bookshelfGridMode;
      snapshot.novels.sort = snapshot.bookshelfSortMode;
    }
    if (!snapshot.comics) snapshot.comics = new ShelfSection();
    if (!Number.isFinite(snapshot.settings.paragraphGap)) snapshot.settings.paragraphGap = 15;
    if (!Number.isFinite(snapshot.settings.fontMode)) snapshot.settings.fontMode = 0;
    return snapshot;
  }

  static loadChapters(book: BookRecord): Array<ChapterRecord> {
    try {
      const json = fs.readTextSync(book.chapterFilePath);
      const chapters = JSON.parse(json) as Array<ChapterRecord>;
      if (!Array.isArray(chapters)) {
        return new Array<ChapterRecord>();
      }
      return chapters.filter((chapter: ChapterRecord): boolean => chapter !== undefined).map((chapter: ChapterRecord): ChapterRecord =>
        {
          const item = new ChapterRecord(chapter.title ?? '', chapter.content ?? '');
          item.key = chapter.key;
          item.images = chapter.images;
          item.imageWidth = chapter.imageWidth;
          item.imageHeight = chapter.imageHeight;
          item.originalPage = chapter.originalPage;
          item.part = chapter.part;
          item.remotePage = chapter.remotePage;
          item.remoteChapter = chapter.remoteChapter;
          item.remoteKey = chapter.remoteKey;
          item.mediaSource = chapter.mediaSource;
          return item;
        });
    } catch (error) {
      return new Array<ChapterRecord>();
    }
  }

  static saveChapters(path: string, chapters: Array<ChapterRecord>): void {
    LibraryStore.writeAtomic(path, JSON.stringify(chapters));
  }

  static bookDirectory(context: common.UIAbilityContext, bookId: string): string {
    LibraryStore.assertId(bookId);
    const path = `${LibraryStore.rootDir(context)}/books/${bookId}`;
    LibraryStore.ensureDirectory(path);
    return path;
  }

  static deleteBookFiles(context: common.UIAbilityContext, bookId: string): void {
    LibraryStore.assertId(bookId);
    const path = `${LibraryStore.rootDir(context)}/books/${bookId}`;
    LibraryStore.deleteRecursively(path);
  }

  static ensureDirectory(path: string): void {
    try {
      if (!fs.accessSync(path)) fs.mkdirSync(path, true);
    } catch (e) {
      throw StorageIO.failure('无法创建目录，请检查访问权限和存储空间', e as Error);
    }
  }

  static deleteRecursively(path: string): void {
    try {
      const stat = fs.lstatSync(path);
      if (!stat.isSymbolicLink() && stat.isDirectory()) {
        const names = fs.listFileSync(path);
        names.forEach((name: string) => {
          LibraryStore.deleteRecursively(`${path}/${name}`);
        });
        fs.rmdirSync(path);
      } else {
        fs.unlinkSync(path);
      }
    } catch (error) {
      // Missing files do not make deleting a book fail.
    }
  }

  static rootDir(context: common.UIAbilityContext): string {
    return context.filesDir + '/novelreader';
  }

  static assertId(id: string): void {
    if (!id || id.length > 250 || id === '.' || id === '..' || /[\\/\u0000-\u001f]/.test(id)) {
      throw new Error('无效的书籍标识');
    }
  }

  static unique(prefix: string): string {
    return prefix + '-' + Date.now() + '-' + Math.floor(Math.random() * 0x100000000).toString(16) +
      Math.floor(Math.random() * 0x100000000).toString(16);
  }

  static clone(snapshot: LibrarySnapshot): LibrarySnapshot {
    return JSON.parse(JSON.stringify(snapshot)) as LibrarySnapshot;
  }

  // A generation owns its files. Stage a new payload under a fresh path and only
  // publish references after validation. Never truncate paths in a live generation.
  static generation(context: common.UIAbilityContext, bookId: string): string {
    const dir = LibraryStore.bookDirectory(context, bookId) + '/' + LibraryStore.unique('version');
    LibraryStore.ensureDirectory(dir);
    return dir;
  }

  static history(context: common.UIAbilityContext): string[] {
    const dir = LibraryStore.rootDir(context) + '/recovery';
    if (!StorageIO.exists(dir)) return [];
    return StorageIO.list(dir).filter((name: string): boolean =>
      /^[0-9]+-[a-z]+-[a-z0-9-]+\.json$/.test(name)).sort().reverse();
  }

  // The current JSON is the commit point. An interrupted staging operation
  // leaves either a usable old index or a complete new index with an undo copy.
  static checkpoint(context: common.UIAbilityContext, reason: string, expectedRevision: number): string {
    const old = LibraryStore.load(context);
    if (old.revision !== expectedRevision) throw new Error('书库已发生变化，请重新预览');
    const dir = LibraryStore.rootDir(context) + '/recovery';
    LibraryStore.ensureDirectory(dir);
    const token = Date.now() + '-' + LibraryStore.unique(reason);
    LibraryStore.writeAtomic(dir + '/' + token + '.json', JSON.stringify(old));
    return token;
  }

  static commit(context: common.UIAbilityContext, next: LibrarySnapshot, reason: string, prepared: string = ''): void {
    const token = prepared || LibraryStore.checkpoint(context, reason, next.revision);
    if (LibraryStore.load(context).revision !== next.revision) throw new Error('书库已发生变化，请重试');
    const previousEpoch = next.cloudEpoch;
    const previousOperation = next.operationId;
    if (reason === 'restore' || reason === 'undo') next.cloudEpoch = LibraryStore.unique('restore');
    next.operationId = token;
    next.revision++;
    try {
      LibraryStore.writeAtomic(LibraryStore.rootDir(context) + '/' + LIBRARY_FILE, JSON.stringify(next), true);
    } catch (e) {
      next.cloudEpoch = previousEpoch;
      next.operationId = previousOperation;
      next.revision--;
      throw e as Error;
    }
  }

  static recover(context: common.UIAbilityContext, name: string): LibrarySnapshot {
    if (!LibraryStore.history(context).includes(name)) throw new Error('该恢复点不存在');
    const old = LibraryStore.readSnapshot(LibraryStore.rootDir(context) + '/recovery/' + name);
    if (!old) throw new Error('恢复点损坏，当前书库未改动');
    const current = LibraryStore.load(context);
    const next = LibraryStore.normalizeSnapshot(old);
    next.syncDeviceId = current.syncDeviceId;
    next.revision = current.revision;
    LibraryStore.commit(context, next, 'undo');
    return next;
  }

  // For a cold start with two unreadable indexes only. The normal undo path must
  // checkpoint a readable library. Never turn a transient read error into an overwrite.
  static rescue(context: common.UIAbilityContext, name: string): LibrarySnapshot {
    if (!LibraryStore.history(context).includes(name)) throw new Error('该恢复点不存在');
    const root = LibraryStore.rootDir(context);
    const next = LibraryStore.readSnapshot(root + '/recovery/' + name);
    if (!next) throw new Error('该恢复点不可用，请选择其他时间');
    const live = root + '/' + LIBRARY_FILE;
    const files = [live,live + '.bak'].filter((path: string): boolean => StorageIO.exists(path));
    if (!files.length || files.some((path: string): boolean => !!LibraryStore.readSnapshot(path))) {
      throw new Error('书库状态已变化，请先重试读取');
    }
    const token = LibraryStore.unique('rescue');
    const directory = root + '/recovery/' + token;
    LibraryStore.ensureDirectory(directory);
    for (const path of files) {
      const target = directory + '/' + (path === live ? LIBRARY_FILE : LIBRARY_FILE + '.bak');
      try {
        fs.copyFileSync(path,target);
        if (fs.statSync(path).size !== fs.statSync(target).size || LibraryStore.readSnapshot(target)) {
          throw new Error('无法确认当前书库状态，请先重试读取');
        }
      } catch (e) {
        throw StorageIO.failure('保存原书库副本失败，已停止恢复', e as Error);
      }
    }
    next.cloudEpoch = LibraryStore.unique('restore');
    next.operationId = token;
    next.revision++;
    const restored = JSON.stringify(next);
    LibraryStore.writeAtomic(live,restored);
    // Both damaged originals are already archived above. A stale broken .bak
    // would block avatar reference checks and leave the next cold start exposed.
    try {
      LibraryStore.writeAtomic(live + '.bak',restored);
    } catch (_) {
      // The primary has committed. The next normal save will retry the backup.
      console.warn('书库已恢复，备用索引未能重建，将在下次保存时重试');
    }
    return next;
  }

  private static readSnapshot(path: string): LibrarySnapshot | undefined {
    if (!StorageIO.exists(path)) return undefined;
    // Invalid JSON can fall back to a backup. A transient I/O error cannot
    // establish corruption, so stop before replacing a potentially valid file.
    const text = StorageIO.readText(path);
    try {
      const data = JSON.parse(text) as LibrarySnapshot;
      if (!data || !Array.isArray(data.books) ||
        data.books.some((b: BookRecord): boolean => !b || typeof b.id !== 'string' || !b.id) ||
        (data.notes !== undefined && !Array.isArray(data.notes)) ||
        (data.bookmarks !== undefined && !Array.isArray(data.bookmarks))) return undefined;
      return LibraryStore.normalizeSnapshot(data);
    } catch (error) {
      return undefined;
    }
  }

  static writeAtomic(path: string, content: string, keepBackup: boolean = false): void {
    const temporary = path + '.tmp';
    try {
      LibraryStore.writeText(temporary, content);
      if (fs.readTextSync(temporary) !== content) throw new Error('写入不完整，请检查设备存储空间');
      if (keepBackup && fs.accessSync(path) && LibraryStore.readSnapshot(path) !== undefined) {
        const backup = path + '.bak';
        StorageIO.copy(path, backup + '.tmp');
        if (!LibraryStore.readSnapshot(backup + '.tmp')) throw new Error('保存恢复副本失败');
        fs.renameSync(backup + '.tmp', backup);
      }
      fs.renameSync(temporary, path);
    } catch (e) {
      // After a successful rename there are no staging files. A secondary
      // cleanup error must never make a committed write look unsuccessful.
      StorageIO.discardTemporary(temporary);
      if (keepBackup) StorageIO.discardTemporary(path + '.bak.tmp');
      throw StorageIO.failure('保存失败，请检查设备存储空间', e as Error);
    }
  }

  private static writeText(path: string, content: string): void {
    const mode = fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC;
    StorageIO.using<void>(path, mode, (file: fs.File): void => {
      try {
        fs.writeSync(file.fd, content);
        if (typeof fs.fsyncSync === 'function') fs.fsyncSync(file.fd);
      } catch (e) { throw StorageIO.failure('写入失败，请检查设备存储空间', e as Error); }
    });
  }
}
