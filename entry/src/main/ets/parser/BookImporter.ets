import { StorageIO } from '../data/StorageIO';
import { ImportLine, ImportLog } from '../data/ImportLog';
import { ComicArchive } from './ComicArchive';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker, hash } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { LibraryStore } from '../data/LibraryStore';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { BookRecord, ImportResult, ParsedBook } from '../model/Models';
import { EpubParser } from './EpubParser';
import { TxtParser } from './TxtParser';

export type DuplicateChoice = (title: string, count: number) => Promise<string>;

export class BookImporter {
  static async selectAndImport(context: common.UIAbilityContext, decide?: DuplicateChoice, folder: boolean = false): Promise<ImportResult> {
    const options = new picker.DocumentSelectOptions();
    if (folder) options.selectMode = picker.DocumentSelectMode.FOLDER;
    else options.fileSuffixFilters = ['书籍与漫画|.txt,.epub,.cbz,.zip'];
    options.maxSelectNumber = folder ? 1 : 20;
    const viewPicker = new picker.DocumentViewPicker(context);
    const uris = await viewPicker.select(options);
    return BookImporter.importSelection(context,uris,decide,folder);
  }

  static async importSelection(context: common.UIAbilityContext, uris: string[], decide?: DuplicateChoice,
    folder: boolean = false): Promise<ImportResult> {
    const result = new ImportResult();
    const log: ImportLine[] = [];
    const snapshot = LibraryStore.load(context);

    for (let index = 0; index < uris.length; index++) {
      const uri = uris[index];
      const fileName = BookImporter.fileNameFromUri(uri);
      const extension = folder ? 'cbz' : BookImporter.extensionOf(fileName);
      if (!['txt','epub','cbz','zip'].includes(extension)) {
        log.push(new ImportLine(fileName,folder,'失败','','不支持的格式，请选择 TXT、EPUB、CBZ 或 ZIP'));
        result.errors.push(`${fileName}：仅支持 TXT、EPUB、CBZ 和 ZIP`);
        continue;
      }

      const bookId = LibraryStore.unique('import');
      const bookDir = LibraryStore.bookDirectory(context, bookId);
      const originalPath = `${bookDir}/original.${extension}`;
      try {
        if (folder) {
          const access = fs.openSync(uri,fs.OpenMode.READ_ONLY);
          try { ComicArchive.folder(access.path,originalPath); }
          finally { fs.closeSync(access); }
        } else BookImporter.copyPickedFile(uri, originalPath);
        let parsed: ParsedBook;
        if (extension === 'txt') {
          const content = BookImporter.decodeTextFile(originalPath);
          parsed = TxtParser.parse(content, fileName);
        } else if (extension === 'cbz' || extension === 'zip') {
          parsed = await ComicArchive.parse(originalPath,bookDir,fileName,folder ? 'images' : extension);
        } else {
          parsed = await EpubParser.parse(originalPath, `${bookDir}/epub_extract`, fileName, `${bookDir}/media`);
        }

        const fingerprint = ['cbz','zip','epub-comic','images'].includes(parsed.fileType) ?
          await hash.hash(originalPath,'sha256') : '';
        const matches = snapshot.books.filter((item: BookRecord): boolean =>
          (!!fingerprint && fingerprint === item.comicFingerprint) ||
          (item.title.trim().toLowerCase() === parsed.title.trim().toLowerCase() &&
          item.author.trim().toLowerCase() === parsed.author.trim().toLowerCase() &&
          item.fileType === parsed.fileType));
        const choice = matches.length && decide ? await decide(parsed.title, matches.length) : 'copy';
        if (choice === 'skip') {
          log.push(new ImportLine(fileName,folder,'跳过'));
          LibraryStore.deleteBookFiles(context, bookId);
          continue;
        }
        if (choice === 'replace' && matches.length === 1) {
          const existing = matches[0];
          if (OnlineDownloadManager.shared().isRunning()) {
            throw new Error('已有下载任务，请先完成或取消下载，再替换同名书籍');
          }
          BookImporter.updateExistingBook(context, existing, parsed, originalPath, extension, `${bookDir}/media`);
          existing.comicFingerprint = fingerprint;
          LibraryStore.deleteBookFiles(context, bookId);
          log.push(new ImportLine(fileName,folder,'已更新',existing.id));
          result.updatedCount++;
          continue;
        }

        const chapterFilePath = `${bookDir}/chapters.json`;
        LibraryStore.saveChapters(chapterFilePath, parsed.chapters);
        const now = Date.now();
        const book = new BookRecord();
        book.id = bookId;
        book.syncId = util.generateRandomUUID();
        if (fingerprint) book.comicFingerprint = fingerprint;
        book.availableChapters = parsed.chapters.length;
        book.title = parsed.title;
        book.author = parsed.author;
        book.description = parsed.description;
        book.fileType = parsed.fileType;
        if (parsed.coverPath.length > 0) {
          book.coverPath = parsed.coverPath;
        }
        book.originalFilePath = originalPath;
        book.chapterFilePath = chapterFilePath;
        book.totalChapters = parsed.chapters.length;
        book.createdAt = now;
        book.updatedAt = now;
        snapshot.books.push(book);
        result.books.push(book);
        log.push(new ImportLine(fileName,folder,'已导入',book.id));
      } catch (error) {
        log.push(new ImportLine(fileName,folder,'失败','',String(error) || '读取失败'));
        LibraryStore.deleteBookFiles(context, bookId);
        result.errors.push(`${fileName}：${String(error)}`);
      }
    }

    snapshot.books.sort((left: BookRecord, right: BookRecord) => right.updatedAt - left.updatedAt);
    try {
      if (result.updatedCount || result.books.length) LibraryStore.commit(context, snapshot, 'import');
    } catch (err) {
      for (const item of log) {
        if (!item.book) continue;
        item.status = '失败';
        item.book = '';
        item.error = '书架保存失败，请重新选择文件';
      }
      throw err as Error;
    } finally {
      try { ImportLog.append(context,log); }
      catch (_) { result.errors.push('未能保存导入记录，请检查存储空间'); }
    }
    return result;
  }

  private static updateExistingBook(context: common.UIAbilityContext, book: BookRecord, parsed: ParsedBook,
    importedPath: string, extension: string, sourceMediaDir: string = ''): void {
    const directory = LibraryStore.generation(context, book.id);
    const chapterPath = directory + '/chapters.json';
    const originalPath = `${directory}/original.${extension}`;
    let cover = book.coverPath;
    try {
      StorageIO.copy(importedPath, originalPath);
      const targetMediaDir = `${directory}/media`;
      if (sourceMediaDir.length > 0 && StorageIO.exists(sourceMediaDir)) {
        LibraryStore.ensureDirectory(targetMediaDir);
        const files = StorageIO.list(sourceMediaDir);
        for (let i = 0; i < files.length; i++) {
          StorageIO.copy(`${sourceMediaDir}/${files[i]}`, `${targetMediaDir}/${files[i]}`);
        }
        parsed.chapters.forEach((chapter): void => {
          if (chapter.content.startsWith(`image:${sourceMediaDir}/`)) {
            chapter.content = `image:${targetMediaDir}/${chapter.content.substring(`image:${sourceMediaDir}/`.length)}`;
          }
          if (chapter.images) {
            chapter.images = chapter.images.map((image: string): string =>
              image.startsWith(sourceMediaDir + '/') ? targetMediaDir + image.substring(sourceMediaDir.length) : image);
          }
        });
        if (parsed.coverPath.startsWith(`${sourceMediaDir}/`)) {
          cover = `${targetMediaDir}/${parsed.coverPath.substring(`${sourceMediaDir}/`.length)}`;
        }
      } else if (parsed.coverPath.length > 0) {
        cover = parsed.coverPath;
      }
      LibraryStore.saveChapters(chapterPath, parsed.chapters);
    } catch (e) {
      // This generation is not live yet. Never publish a partial replacement
      // or mutate the old cover if writing the chapter index failed.
      LibraryStore.deleteRecursively(directory);
      throw StorageIO.failure('替换失败，已保留原书', e as Error);
    }
    book.coverPath = cover;
    const now = Date.now();
    book.title = parsed.title;
    book.author = parsed.author;
    book.description = parsed.description;
    book.fileType = parsed.fileType;
    book.originalFilePath = originalPath;
    book.chapterFilePath = chapterPath;
    book.totalChapters = parsed.chapters.length;
    book.availableChapters = parsed.chapters.length;
    book.downloadComplete = true;
    book.downloadKey = '';
    book.origin = undefined;
    book.position = undefined;
    book.downloadRevision = (book.downloadRevision ?? 0) + 1;
    book.currentChapterIndex = Math.max(0, Math.min(book.currentChapterIndex, parsed.chapters.length - 1));
    book.currentPageIndex = 0;
    book.scrollOffset = 0;
    book.updatedAt = now;
    book.syncUpdatedAt = now;
    book.syncContentHash = '';
  }

  static copyPickedFile(uri: string, destination: string): void {
    // Picker returns an authorized URI rather than an application sandbox path.
    // Open the URI first and copy by file descriptors so cloud/file-provider URIs work too.
    StorageIO.using<void>(uri, fs.OpenMode.READ_ONLY, (source: fs.File): void => {
      const size = fs.statSync(source.fd).size;
      if (size > ComicArchive.MAX_TOTAL) throw new Error('原文件超过 512 MiB');
      ComicArchive.space(destination.substring(0,destination.lastIndexOf('/')),size);
      const mode = fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC;
      StorageIO.using<void>(destination, mode, (target: fs.File): void => {
        try {
          fs.copyFileSync(source.fd, target.fd);
          if (size > 0 && fs.statSync(target.fd).size !== size) throw new Error('原文件未完整复制');
        } catch (e) { throw StorageIO.failure('原文件复制失败，请检查存储空间', e as Error); }
      });
    });
  }

  static decodeTextFile(path: string): string {
    const size = StorageIO.size(path);
    if (size === 0 || size > 64 * 1024 * 1024) throw new Error('TXT 文件为空或大于 64 MiB');
    const buffer = new ArrayBuffer(size);
    const readLength = StorageIO.using<number>(path, fs.OpenMode.READ_ONLY, (file: fs.File): number => {
      try { return fs.readSync(file.fd, buffer); }
      catch (e) { throw StorageIO.failure('TXT 文件读取失败', e as Error); }
    });
    if (readLength !== size) throw new Error('TXT 文件读取不完整');
    const bytes = new Uint8Array(buffer, 0, readLength);
    const utf8 = util.TextDecoder.create('utf-8').decodeToString(bytes);
    const replacementCount = BookImporter.countReplacementCharacters(utf8);
    if (replacementCount * 200 <= Math.max(1, utf8.length)) {
      return utf8;
    }
    try {
      return util.TextDecoder.create('gb18030').decodeToString(bytes);
    } catch (error) {
      return utf8;
    }
  }

  private static countReplacementCharacters(text: string): number {
    let count = 0;
    for (let index = 0; index < text.length; index++) {
      if (text.charAt(index) === '\uFFFD') {
        count++;
      }
    }
    return count;
  }

  static fileNameFromUri(uri: string): string {
    const cleanUri = uri.indexOf('?') >= 0 ? uri.substring(0, uri.indexOf('?')) : uri;
    const slash = cleanUri.lastIndexOf('/');
    const encoded = slash >= 0 ? cleanUri.substring(slash + 1) : cleanUri;
    try {
      return decodeURIComponent(encoded);
    } catch (error) {
      return encoded;
    }
  }

  private static extensionOf(name: string): string {
    const dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }
}
