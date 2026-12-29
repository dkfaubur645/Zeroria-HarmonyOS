import { StorageIO } from './StorageIO';
import { ReaderNotes } from './ReaderNotes';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker, hash } from '@kit.CoreFileKit';
import { BookRecord, LibrarySnapshot, ChapterRecord, NoteRecord, BookmarkRecord, ParsedBook } from '../model/Models';
import { LibraryStore } from './LibraryStore';
import { ShelfService } from './ShelfService';
import { OnlineBookExporter } from './OnlineBookExporter';
import { ComicArchive } from '../parser/ComicArchive';
import { BookImporter } from '../parser/BookImporter';
import { EpubParser } from '../parser/EpubParser';
import { ChapterSplitMode, TxtParser } from '../parser/TxtParser';
import { TextAnchors } from './TextAnchors';

export class SplitPreview {
  chapters: ChapterRecord[] = [];
  next: LibrarySnapshot = new LibrarySnapshot();
  bookId: string = '';
  uncertain: number = 0;
  mode: number = 0;
  keyword: string = '';
}

export class LocalFiles {
  static markdown(snapshot: LibrarySnapshot, book: BookRecord, chapters: ChapterRecord[]): string {
    const lines = ['# ' + book.title, '', book.author, ''];
    const notes = snapshot.notes.filter((n: NoteRecord): boolean => n.bookId === book.id);
    const marks = snapshot.bookmarks.filter((n: BookmarkRecord): boolean => n.bookId === book.id);
    if (!notes.length && !marks.length) throw new Error('这本书还没有书签或笔记');
    notes.forEach((n: NoteRecord): void => {
      lines.push('## ' + (chapters[n.chapterIndex]?.title ?? '第 ' + (n.chapterIndex + 1) + ' 章'), '');
      if (n.selectedText) lines.push('> ' + n.selectedText.replace(/\n/g, '\n> '), '');
      if (n.noteText) lines.push(ReaderNotes.display(n.noteText), '');
    });
    if (marks.length) lines.push('## 书签','');
    marks.forEach((n: BookmarkRecord): void => {
      lines.push('- ' + n.chapterTitle + ' · ' + (n.summary || '第 ' + (n.pageIndex + 1) + ' 页'));
    });
    return lines.join('\n');
  }

  static available(context: common.UIAbilityContext, path: string): boolean {
    if (!path || !path.startsWith(LibraryStore.rootDir(context) + '/books/') || path.includes('/../')) return false;
    try { return fs.accessSync(path) && !fs.statSync(path).isDirectory() && fs.statSync(path).size > 0; }
    catch (_) { return false; }
  }

  static async exportBook(context: common.UIAbilityContext, book: BookRecord, mode: string): Promise<string> {
    const chapters = LibraryStore.loadChapters(book);
    const dir = context.cacheDir + '/' + LibraryStore.unique('export');
    LibraryStore.ensureDirectory(dir);
    let file = '';
    let warning = '';
    let ext = mode;
    try {
      if (mode === 'original') {
        if (!LocalFiles.available(context,book.originalFilePath)) throw new Error('找不到原文件，请重新关联或导出本地章节');
        file = book.originalFilePath;
        ext = file.split('.').pop()?.toLowerCase() ?? '';
        if (!['epub','txt','cbz','zip'].includes(ext)) ext = book.fileType.startsWith('epub') ? 'epub' : 'txt';
      } else if (mode === 'md') {
        file = dir + '/notes.md';
        LibraryStore.writeAtomic(file, LocalFiles.markdown(LibraryStore.load(context),book,chapters));
      } else {
        if (ShelfService.comic(book)) throw new Error('图片作品请使用导出原文件');
        if (!chapters.length) throw new Error('没有可导出的正文');
        const cover = book.coverPath ?? '';
        if (mode === 'epub' && ((cover && !LocalFiles.available(context,cover)) ||
          chapters.some((c: ChapterRecord): boolean => (c.images ?? []).some((p: string): boolean =>
            !LocalFiles.available(context,p))))) warning = '，缺失的图片已跳过';
        if (!book.downloadComplete) warning += '，仅包含已下载章节';
        file = await OnlineBookExporter.write(dir,book.title,book.author,book.description,chapters,mode,
          cover,LibraryStore.rootDir(context) + '/books');
      }
      const opts = new picker.DocumentSaveOptions();
      opts.newFileNames = [book.title.replace(/[\\/:*?"<>|\u0000-\u001f]/g,'_').substring(0,80) + '.' + ext];
      const uris = await new picker.DocumentViewPicker(context).save(opts);
      if (!uris.length) return '';
      const source = fs.openSync(file, fs.OpenMode.READ_ONLY);
      try {
        const target = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          fs.copyFileSync(source.fd,target.fd);
          if (fs.statSync(source.fd).size !== fs.statSync(target.fd).size) throw new Error('导出未完成，请检查存储空间');
        } finally { fs.closeSync(target); }
      } finally { fs.closeSync(source); }
      return '已导出 ' + ext.toUpperCase() + warning;
    } catch (e) {
      throw StorageIO.failure('导出失败，请检查目标目录权限及剩余空间', e as Error);
    } finally { LibraryStore.deleteRecursively(dir); }
  }

  static async relink(context: common.UIAbilityContext, id: string): Promise<void> {
    const s = LibraryStore.load(context);
    const book = s.books.find((b: BookRecord): boolean => b.id === id);
    if (!book) throw new Error('书籍不存在');
    const ext = book.fileType.startsWith('epub') ? 'epub' : book.fileType === 'images' ? 'cbz' : book.fileType;
    if (!['txt','epub','cbz','zip'].includes(ext)) throw new Error('请从导入入口关联此格式');
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['原文件|.' + ext];
    const uris = await new picker.DocumentViewPicker(context).select(options);
    if (!uris.length) throw new Error('已取消关联');
    const dir = LibraryStore.generation(context,book.id);
    const path = dir + '/original.' + ext;
    try {
      BookImporter.copyPickedFile(uris[0],path);
      const old = LibraryStore.loadChapters(book);
      let parsed: ParsedBook;
      if (ext === 'txt') parsed = TxtParser.parse(BookImporter.decodeTextFile(path), book.title,
        (book.splitMode ?? 0) as ChapterSplitMode, book.splitKeyword ?? '');
      else if (ext === 'cbz' || ext === 'zip') parsed = await ComicArchive.parse(path,dir,book.title,book.fileType);
      else parsed = await EpubParser.parse(path, dir + '/extract', book.title, dir + '/media');
      if (!old.length || old.length !== parsed.chapters.length) throw new Error('章节数不一致，请另行导入并比较两本书');
      for (let i = 0; i < old.length; i++) {
        const previous = old[i];
        const next = parsed.chapters[i];
        if (previous.content.startsWith('image:') && next.content.startsWith('image:')) {
          if (!LocalFiles.available(context,previous.content.slice(6)) ||
            (await hash.hash(previous.content.slice(6),'sha256')) !== (await hash.hash(next.content.slice(6),'sha256'))) {
            throw new Error('原漫画页面无法核对，请另行导入');
          }
        } else if (TextAnchors.trim(previous.content) !== TextAnchors.trim(next.content)) {
          throw new Error('正文不一致，不会直接替换。请另行导入');
        }
      }
      book.originalFilePath = path;
      book.syncContentHash = '';
      book.syncUpdatedAt = Date.now();
      LibraryStore.commit(context,s,'relink');
    } catch (err) {
      LibraryStore.deleteRecursively(dir);
      throw new Error((err as Error).message || '原文件关联失败');
    }
  }

  static preview(context: common.UIAbilityContext, id: string, mode: number, keyword: string): SplitPreview {
    const p = new SplitPreview();
    p.mode = mode;
    p.keyword = keyword;
    p.next = LibraryStore.load(context);
    const book = p.next.books.find((b: BookRecord): boolean => b.id === id);
    if (!book || book.fileType.toLowerCase() !== 'txt' || !book.downloadComplete || book.downloadKey) {
      throw new Error('请先导出为独立 TXT，再重新分章');
    }
    p.bookId = id;
    const old = LibraryStore.loadChapters(book);
    if (!old.length) throw new Error('缺少原正文');
    const text = LocalFiles.available(context,book.originalFilePath) ? BookImporter.decodeTextFile(book.originalFilePath) :
      old.map((item: ChapterRecord): string => item.title + '\n' + item.content).join('\n\n');
    p.chapters = TxtParser.parse(text,book.title,mode as ChapterSplitMode,keyword).chapters;
    const map = (index: number, snippet: string): number => {
      if (!old[index]) return -1;
      const sample = snippet || TextAnchors.body(old[index]).slice(0,64);
      let found = -1;
      for (let n = 0; n < p.chapters.length; n++) {
        const raw = p.chapters[n].content;
        if (!sample || !raw.includes(sample)) continue;
        if (found >= 0 || (snippet && raw.indexOf(sample) !== raw.lastIndexOf(sample))) return -1;
        found = n;
      }
      return found;
    };
    const migrate = (index: number, snippet: string): number => {
      const next = map(index,snippet);
      if (next >= 0) return next;
      p.uncertain++;
      return Math.max(0,Math.min(index,p.chapters.length - 1));
    };
    const sample = book.position ? book.position.before + book.position.after : '';
    const current = migrate(book.currentChapterIndex, sample);
    const newBody = TextAnchors.body(p.chapters[current]);
    const match = sample ? newBody.indexOf(sample) : -1;
    book.position = match < 0 ? undefined : TextAnchors.capture(p.chapters[current],match + (book.position?.before.length ?? 0));
    book.currentChapterIndex = current;
    book.currentPageIndex = 0;
    book.scrollOffset = 0;
    p.next.notes.filter((n: NoteRecord): boolean => n.bookId === id).forEach((n: NoteRecord): void => {
      n.chapterIndex = migrate(n.chapterIndex,n.selectedText);
      const c = p.chapters[n.chapterIndex];
      const paras = c.content.split(/\n+/).map((line: string): string => line.trim()).filter((line: string): boolean => !!line);
      const display = c.title + '\n\n　　' + paras.join('\n\n　　');
      const at = n.selectedText ? display.indexOf(n.selectedText) : -1;
      n.textStartOffset = at >= 0 && display.lastIndexOf(n.selectedText) === at ? at : -1;
      n.textEndOffset = n.textStartOffset >= 0 ? at + n.selectedText.length : -1;
      n.paragraphIndex = Math.max(0, paras.findIndex((v: string): boolean => v.includes(n.selectedText)));
      n.updatedAt = Date.now();
    });
    p.next.bookmarks.filter((m: BookmarkRecord): boolean => m.bookId === id).forEach((m: BookmarkRecord): void => {
      m.chapterIndex = migrate(m.chapterIndex,'');
      m.chapterTitle = p.chapters[m.chapterIndex].title;
      m.scrollOffset = 0;
      m.pageIndex = 0;
      m.updatedAt = Date.now();
    });
    return p;
  }

  static split(context: common.UIAbilityContext, p: SplitPreview): void {
    const b = p.next.books.find((book: BookRecord): boolean => book.id === p.bookId);
    if (!b || !p.chapters.length || p.chapters.length > 50000) throw new Error('分章结果无效');
    b.chapterFilePath = LibraryStore.generation(context,b.id) + '/chapters.json';
    LibraryStore.saveChapters(b.chapterFilePath, p.chapters);
    b.totalChapters = p.chapters.length;
    b.availableChapters = p.chapters.length;
    b.splitMode = p.mode;
    b.splitKeyword = p.keyword;
    b.syncUpdatedAt = Date.now();
    b.syncContentHash = '';
    LibraryStore.commit(context, p.next, 'split');
  }
}
