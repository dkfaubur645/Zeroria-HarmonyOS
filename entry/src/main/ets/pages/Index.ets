import { InkDialog } from '../components/InkDialog';
import { AvatarFiles } from '../data/AvatarFiles';
import { AvatarCrop } from '../components/AvatarCrop';
import { ImportLog, ImportLine } from '../data/ImportLog';
import { ReaderNotes, NoteThread } from '../data/ReaderNotes';
import { KeyCode } from '@kit.InputKit';
// SPDX-License-Identifier: AGPL-3.0-only
// Source attribution and brand notices under section 7(c), (e) are in NOTICE.
import { InkTheme } from '../data/InkTheme';
import { ReaderTopBar, ReaderTray, ReaderStatus, ReaderSettingsSheet, ReaderPageText } from '../components/ReaderChrome';
import { ReaderTypography } from '../data/ReaderTypography';
import { FanqieSettings } from '../components/FanqieSettings';
import { PlatformAccountsSheet } from '../components/PlatformAccounts';
import { LocalFiles } from '../data/LocalFiles';
import { ChapterSplitMode, TxtParser } from '../parser/TxtParser';
import { TextAnchors } from '../data/TextAnchors';
import { HarmonyReleases, InstalledBuild } from '../data/HarmonyReleases';
import { DataCodec } from '../data/DataCodec';
import { InkIcon } from '../components/InkIcon';
import { InkTool, InkRow, JacketArt } from '../components/InkControls';
import { ReadingDuration } from '../data/ReadingDuration';
import { ReadingChart } from '../components/ReadingChart';
import { ShelfIntro } from '../components/ShelfIntro';
import { NovelDownloads, discoverySheet } from '../components/NovelDownloads';
import { NovelOptions } from '../components/NovelOptions';
import { ShelfSwitch } from '../components/ShelfSwitch';
import { SourceManager } from '../components/SourceManager';
import { ComicSource } from '../comic/Comics';
import { ShelfService } from '../data/ShelfService';
import { ComicSpace, ComicStorage } from '../data/ComicStorage';
import { ComicDisplay } from '../data/ComicDisplay';
import { ComicBars } from '../components/OnlineComicReader';
import { ComicPreferences, comicChoice, COMIC_MODES } from '../components/ComicPreferences';
import { ComicReader } from '../components/ComicReader';
import { OnboardingOverlay } from '../components/OnboardingOverlay';
import { BlockedShelf } from '../components/BlockedShelf';
import { VersionPanel } from '../components/VersionPanel';
import { OpenSourcePanel } from '../components/OpenSourcePanel';
import { FanqieWeb } from '../data/FanqieWeb';
import { FeatureGuide } from '../data/FeatureGuide';
import { OnboardingManager, OnboardingStepInfo } from '../data/OnboardingManager';
import { ScrollChapterLogic } from '../data/ScrollChapterLogic';
import { CacheSummary, OnlineChapterCache } from '../data/OnlineChapterCache';
import { fileIo as fs, hash, picker } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { OnlineSearch } from './OnlineSearch'
import { Plaza, Jacket, coverKey, CoverResolver } from '../components/Plaza'
import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier, curves } from '@kit.ArkUI';
import { HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { BusinessError, deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { ErrorText } from '../data/ErrorText';
import { AppTheme } from '../data/AppTheme';
import { ReaderControlMaterial } from '../components/ReaderControlMaterial';
import { LibraryStore } from '../data/LibraryStore';
import {
  BookRecord,
  BookmarkRecord,
  ChapterRecord,
  ComicOptions,
  DailyReadingRecord,
  ImportResult,
  LibrarySnapshot,
  ShelfGroup,
  ShelfSection,
  NoteRecord,
  OnlineBookResult,
  SyncTombstoneRecord,
  WebDavConfig,
  ReaderSettings
} from '../model/Models';
import { BookImporter } from '../parser/BookImporter';
import { BackupPreview, BackupService } from '../data/BackupService';
import { OnlineBookService } from '../data/OnlineBookService';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { OnlineDownloadState } from '../data/OnlineDownloadState';
import { CloudAction, CloudSession } from '../data/CloudSession';
import { CloudIdentity } from '../data/CloudIdentity';
import { LegacyReview, WebDavSyncService } from '../data/WebDavSyncService';

class ReaderTextSegment {
  text: string;
  marked: boolean;
  color: string;

  constructor(text: string, marked: boolean = false, color: string = '#DDAA43') {
    this.text = text;
    this.marked = marked;
    this.color = color;
  }
}

class ReaderTextRange {
  start: number;
  end: number;
  color: string;

  constructor(start: number, end: number, color: string = '#DDAA43') {
    this.start = start;
    this.end = end;
    this.color = color;
  }
}

@Entry
@Component
struct Index {
  @StorageLink('systemDarkMode') private systemDarkMode: boolean = false;
  @StorageLink('readerTopInsetPx') @Watch('onReaderTopInsetChanged') private readerTopInsetPx: number = 0;
  @State private page: string = 'shelf';
  @State private libraryBlocked: boolean = false;
  @State private snapshot: LibrarySnapshot = new LibrarySnapshot();
  @State private books: Array<BookRecord> = new Array<BookRecord>();
  @State private chapters: Array<ChapterRecord> = new Array<ChapterRecord>();
  @State private currentBookId: string = '';
  @State private chapterIndex: number = 0;
  @State private showCatalog: boolean = false;
  @State private showSettings: boolean = false;
  @State private comicOptions: ComicOptions = new ComicOptions();
  @State private noteEditorVisible: boolean = false;
  @State private noteParagraphIndex: number = -1;
  @State private editingNoteId: string = '';
  @State private replyId: string = '';
  @State private openThreads: string[] = [];
  @State private noteDraft: string = '';
  @State private importing: boolean = false;
  @State private plazaLevel: number = 0
  @StorageLink('readerCurl') private curl:boolean=false
  @State private colorIndex: number = 0
  @State private coverRevision: number = 0
  private appVersion: string = InstalledBuild.read().version;
  private names: string[] = ['跟随系统','墨灰','海蓝','靛紫','玫瑰','陶土']
  private tabs: string[] = ['shelf','discover','plaza','stats','home']
  private db?: preferences.Preferences
  @State private comics: boolean = false;
  @State private selecting: boolean = false;
  @State private selectedIds: string[] = [];
  @State private groupDraft: string = '';
  @State private editingGroup: string = '';
  @State private movingGroup: boolean = false;
  @State private readingPeriod: string = '本周';

  private section(): ShelfSection {
    return ShelfService.section(this.snapshot, this.comics);
  }

  private groupLabel(): string {
    const prefs = this.section();
    if (prefs.group === 'none') return '未分组';
    return prefs.groups.find((g: ShelfGroup): boolean => g.id === prefs.group)?.name ?? '分组';
  }

  private applySection(): void {
    const prefs = this.section();
    this.gridMode = prefs.grid;
    this.sortMode = prefs.sort;
    this.categoryFilter = prefs.category;
    this.books = this.sortedBooks(ShelfService.items(this.snapshot, this.comics));
  }

  private saveView(): boolean {
    if (this.libraryBlocked) return false;
    try {
      LibraryStore.save(this.context(), this.snapshot);
      return true;
    } catch (e) {
      const latest = this.safeLibrary();
      if (!latest) return false;
      if (this.page === 'reader' && latest.operationId !== this.snapshot.operationId) {
        this.readerSessionStartedAt = 0;
        this.page = 'shelf';
        this.currentBookId = '';
        this.chapters = [];
        this.showSettings = false;
        this.showCatalog = false;
      }
      this.snapshot = latest;
      this.comics = latest.activeShelf === 'comic';
      this.applySection();
      this.getUIContext().getPromptAction().showToast({ message: '本次更改未保存，已刷新书库。' + String(e.message).slice(0,70) });
      return false;
    }
  }

  private saveAndRefresh(): boolean {
    if (!this.saveView()) return false;
    const latest = this.safeLibrary();
    if (!latest) return false;
    this.snapshot = latest;
    return true;
  }

  private setShelf(comic: boolean): void {
    // The importer or a cloud transaction can finish while this view is still mounted.
    const latest = this.safeLibrary();
    if (!latest) return;
    this.snapshot = latest;
    this.comics = comic;
    this.comicConstraint = '';
    this.revealShelf();
    this.searchQuery = '';

    this.selectedIds = [];
    this.selecting = false;
    this.snapshot.activeShelf = comic ? 'comic' : 'novel';
    this.applySection();
    this.saveView();
  }

  private filterCategory(name: string): void {
    this.categoryFilter = name;
    this.section().category = name;
    this.saveView();
  }

  private selectBook(book: BookRecord): void {
    if (!this.selecting) {
      this.openBook(book);
      return;
    }
    this.selectedIds = this.selectedIds.includes(book.id) ?
      this.selectedIds.filter((id: string): boolean => id !== book.id) : this.selectedIds.concat([book.id]);
  }

  private shelfAction(action: string): void {
    if (action === 'select' || action === 'end') {
      this.selecting = action === 'select';
      this.selectedIds = [];
    } else if (action === 'all') {
      const all = this.visibleBooks().map((b: BookRecord): string => b.id);
      this.selectedIds = all.every((id: string): boolean => this.selectedIds.includes(id)) ? [] : all;
    } else if (action === 'groups' || action === 'move') {
      if (action === 'move' && !this.selectedIds.length) {
        this.getUIContext().getPromptAction().showToast({ message: '请先选择书籍' });
        return;
      }
      this.movingGroup = action === 'move';
      this.groupDraft = '';
      this.editingGroup = '';
      this.openUtility('groups');
    } else if (action === 'upload' && this.selectedIds.length) {
      const ids = this.selectedIds.slice();
      this.openUtility('webdav');
      if (this.selectedCloud && this.webDavUrl.trim()) this.cloudShelf('',ids);
      else this.webDavStatus = '请先连接并启用云端书架，再选择要上传的书。';
    } else if (action === 'batch' && this.selectedIds.length) {
      InkDialog.show(this.getUIContext(),{
        title: '管理所选的 ' + this.selectedIds.length + ' 本书',
        message: '移入恢复区仅影响本机书架，文件仍可找回。',
        buttons: [{ value: '批量置顶', action: (): void => this.batchChange('pin') },
          { value: '取消置顶', action: (): void => this.batchChange('unpin') },
          { value: '移入恢复区', action: (): void => this.batchChange('remove') }]
      });
    }
  }

  private batchChange(action: string): void {
    const now = Date.now();
    const ids = new Set<string>(this.selectedIds);
    try {
      const books = ShelfService.items(this.snapshot, this.comics).filter((b: BookRecord): boolean => ids.has(b.id));
      if (action === 'remove') {
        if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先暂停下载');
        books.forEach((b: BookRecord): void => this.recordSyncDeletion('book', b.syncId));
        this.snapshot.books = this.snapshot.books.filter((b: BookRecord): boolean => !ids.has(b.id));
        this.snapshot.notes = this.snapshot.notes.filter((n: NoteRecord): boolean => !ids.has(n.bookId));
        this.snapshot.bookmarks = this.snapshot.bookmarks.filter((n: BookmarkRecord): boolean => !ids.has(n.bookId));
        LibraryStore.commit(this.context(), this.snapshot, 'remove');
      } else {
        books.forEach((b: BookRecord): void => {
          b.pinnedAt = action === 'pin' ? now : 0;
          b.syncUpdatedAt = now;
        });
        this.saveView();
      }
    } catch (e) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(e as BusinessError) }); }
    this.shelfAction('end');
    this.reloadLibrary();
  }

  private saveGroup(): void {
    try {
      const id = ShelfService.group(this.snapshot, this.comics, this.groupDraft, this.editingGroup);
      if (!this.editingGroup && this.movingGroup) {
        this.chooseGroup(id);
        return;
      }
      this.groupDraft = '';
      this.editingGroup = '';
      this.saveView();
      this.reloadLibrary();
    } catch (e) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(e as BusinessError) }); }
  }

  private chooseGroup(id: string): void {
    if (this.movingGroup) {
      ShelfService.move(this.snapshot, this.comics, this.selectedIds, id === 'none' ? '' : id);
      this.shelfAction('end');
    } else this.section().group = id;
    this.saveView();
    this.reloadLibrary();
    this.closeUtility();
  }

  private editGroup(group: ShelfGroup): void {
    InkDialog.show(this.getUIContext(),{ title: group.name, message: '解散分组会保留全部书籍及原有分类。', buttons: [
      { value: '重命名', action: (): void => { this.groupDraft = group.name; this.editingGroup = group.id; } },
      { value: group.pinnedAt ? '取消置顶' : '置顶', action: (): void => {
        group.pinnedAt = group.pinnedAt ? 0 : Date.now();
        this.saveView();
        this.reloadLibrary();
      } },
      { value: '解散分组', action: (): void => {
        ShelfService.dissolve(this.snapshot, this.comics, group.id);
        this.saveView();
        this.reloadLibrary();
      } }
    ] });
  }

  @Builder
  private GroupManager() {
    Row({ space: 8 }) {
      TextInput({ placeholder: this.editingGroup ? '新组名' : '新建分组', text: this.groupDraft })
        .layoutWeight(1).maxLength(24).fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface_subtle')).onChange((s: string) => this.groupDraft = s)
      Button(this.editingGroup ? '保存' : this.movingGroup ? '新建并移动' : '新建').backgroundColor(this.accent())
        .onClick(() => this.saveGroup())
    }.width('100%').margin({ bottom: 14 })
    if (!this.movingGroup) {
      Text('全部分组').height(50).fontSize(16).width('100%').fontColor($r('app.color.ui_text_primary'))
        .onClick(() => this.chooseGroup(''))
    }
    Text(this.movingGroup ? '移出分组' : '未分组').height(50).width('100%').fontSize(16)
      .fontColor($r('app.color.ui_text_primary')).onClick(() => this.chooseGroup('none'))
    ForEach(this.section().groups.slice().sort((l: ShelfGroup,r: ShelfGroup) => r.pinnedAt-l.pinnedAt), (g: ShelfGroup) => {
      Row() {
        Text((g.pinnedAt ? '↑  ' : '') + g.name).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
          .height(52).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => this.chooseGroup(g.id))
        Text('管理').fontSize(14).fontColor(this.accent()).height(48).onClick(() => this.editGroup(g))
      }.width('100%')
    }, (g: ShelfGroup) => g.id + g.name + g.pinnedAt)
  }


  @State private splitKeyword: string = '';
  @State private splitMode: number = 0;
  @State private readerGap: number = 0;
  @State private readerFont: number = 0;

  private async exportFile(type: string): Promise<void> {
    const book = this.selectedBook();
    if (!book) return;
    try {
      const result = await LocalFiles.exportBook(this.context(), book, type);
      if (result) this.getUIContext().getPromptAction().showToast({ message: result });
    } catch (err) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(err as BusinessError) }); }
  }

  private async relinkFile(): Promise<void> {
    try {
      await LocalFiles.relink(this.context(), this.selectedBookId);
      this.reloadLibrary();
      this.getUIContext().getPromptAction().showToast({ message: '正文一致，已重新关联原文件' });
    } catch (err) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(err as BusinessError) }); }
  }

  private fileActions(): void {
    const book = this.selectedBook();
    if (!book) return;
    if (book.subscription) {
      this.closeUtility();
      this.openBook(book);
      return;
    }
    const comic = ShelfService.comic(book);
    const actions = [ '导出原文件' ];
    if (!comic) actions.push('导出 TXT','导出 EPUB','导出 Markdown 笔记');
    if (['epub','epub-comic','txt'].includes(book.fileType.toLowerCase())) actions.push('重新关联原文件');
    if (book.fileType.toLowerCase() === 'txt' && !book.downloadKey) actions.push('重新分章');
    this.getUIContext().showTextPickerDialog({
      range: actions, selected: 0,
      onAccept: (value: TextPickerResult): void => {
        const item = actions[value.index as number];
        if (item === '重新关联原文件') { this.relinkFile(); return; }
        if (item === '重新分章') {
          this.splitKeyword = book.splitKeyword ?? '';
          this.splitMode = book.splitMode ?? 0;
          this.openUtility('split');
          return;
        }
        this.exportFile(item === '导出 TXT' ? 'txt' : item === '导出 EPUB' ? 'epub' :
          item === '导出 Markdown 笔记' ? 'md' : 'original');
      }
    });
  }

  private splitBook(): void {
    try {
      const preview = LocalFiles.preview(this.context(), this.selectedBookId, this.splitMode, this.splitKeyword);
      const summary = '共 ' + preview.chapters.length + ' 章\n' +
        preview.chapters.slice(0, 4).map((c: ChapterRecord): string => c.title.slice(0, 32)).join('\n');
      InkDialog.show(this.getUIContext(),{
        title: '预览新目录',
        message: summary + (preview.uncertain ? '\n有 ' + preview.uncertain +
          ' 处位置无法唯一匹配。继续会保留原章节序号并创建恢复点。' : '\n将迁移阅读进度和批注，并保留原文件。'),
        primaryButton: { value: '取消', action: (): void => {} },
        secondaryButton: { value: preview.uncertain ? '保留序号并继续' : '应用新目录', action: (): void => {
          try {
            LocalFiles.split(this.context(), preview);
            this.reloadLibrary();
            this.closeUtility();
          } catch (e) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(e as BusinessError) }); }
        } }
      });
    } catch (e) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(e as BusinessError) }); }
  }

  @Builder
  private SplitPanel() {
    Text('选择分章方式，或输入一行开头的固定文字。关键词优先。')
      .fontSize(14).fontColor($r('app.color.ui_text_secondary')).margin({ top: 14, bottom: 12 })
    TextPicker({ range: [0,1,2,3,4,5,6,7].map((n: number): string => TxtParser.labelForMode(n as ChapterSplitMode)),
      selected: this.splitMode })
      .height(172).onChange((value: string | string[], index: number | number[]) => this.splitMode = index as number)
    TextInput({ text: this.splitKeyword, placeholder: '例如  幕间' }).maxLength(32).fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface_subtle'))
      .onChange((s: string) => this.splitKeyword = s).margin({ top: 12, bottom: 16 })
    Button('预览目录').backgroundColor(this.accent()).width('100%').onClick(() => this.splitBook())
  }


  private visibleParagraphs: Set<number> = new Set<number>();

  private fontName(): string {
    return this.readerFont === 1 ? 'serif' : this.readerFont === 2 ? 'monospace' : 'HarmonyOS Sans';
  }

  // Display text has indentation and extra line breaks. The sync protocol counts
  // the original body in UTF-16, so map each paragraph independently.
  private capturePosition(book: BookRecord): void {
    if (this.isComicBook() || !this.chapters[this.chapterIndex]) return;
    const c = this.currentChapter();
    const body = TextAnchors.body(c);
    const pageOffset = this.currentPageAbsoluteStart();
    if (this.readerReadMode === 1 && !this.visibleParagraphs.size && book.position &&
      book.position.chapterTitle === c.title && book.position.chapterKey === (c.key ?? '')) return;
    const visible = Array.from(this.visibleParagraphs.values()).sort((a: number,b: number): number => a-b);
    const n = this.readerReadMode === 0 ? this.paragraphForAbsoluteOffset(pageOffset) : (visible[0] ?? 0);
    const values = this.paragraphs();
    let at = 0;
    for (let i = 0; i <= Math.min(n,values.length - 1); i++) {
      const start = body.indexOf(values[i], at);
      if (start < 0) continue;
      if (i === n) {
        at = start + (this.readerReadMode === 0 ? Math.max(0,pageOffset - this.paragraphAbsoluteStart(n) - 2) : 0);
      } else at = start + values[i].length;
    }
    book.position = TextAnchors.capture(c, at);
  }

  private readPosition(book: BookRecord): number {
    if (!book.position || this.isComicBook()) return -1;
    const c = this.currentChapter();
    const pos = TextAnchors.locate(c, book.position);
    if (pos < 0) return -1;
    const body = TextAnchors.body(c);
    const values = this.paragraphs();
    let cursor = 0;
    for (let i = 0; i < values.length; i++) {
      const start = body.indexOf(values[i],cursor);
      if (start < 0) continue;
      cursor = start + values[i].length;
      if (cursor >= pos) return this.paragraphAbsoluteStart(i) + 2 + Math.max(0,pos-start);
    }
    return -1;
  }


  @State private shelfWidth: number = 372;
  @State private shelfHeight: number = 780;
  @State private shelfPhase: number = 1;
  @State private shelfPanel: string = '';
  @State private shelfInput: string = '';
  @State private hideResume: boolean = false;
  @State private comicColumns: number = 3;
  @StorageLink('readerVolume') private readerVolume: boolean = false;
  @StorageLink('readerFollowSystem') private readerFollowSystem: boolean = false;
  @State private revealPassword: boolean = false;
  @State private localDavHelp: boolean = false;
  @State private profileChecklist: boolean = true;
  @State private showDownloads: boolean = false;
  @State private searchVisited: boolean = false;
  @State private syncingVisited: boolean = false;
  @State private comicConstraint: string = '';
  @State private hideClassicHelp: boolean = false;
  private shelfRevealId: number = 0;
  private readonly classics: string[] = ['赤壁赋','记承天寺夜游','桃花源记'];
  private readonly authors: string[] = ['苏轼','苏轼','陶渊明'];

  private revealShelf(): void {
    const token = ++this.shelfRevealId;
    this.shelfPhase = 0;
    setTimeout(():void => {
      if (token !== this.shelfRevealId) return;
      this.getUIContext().animateTo({duration:190,curve:Curve.EaseOut}, () => this.shelfPhase = 1);
    },16);
  }

  private openClassic(i: number): void {
    try {
      const latest = this.safeLibrary();
      if (!latest) return;
      const old = latest.books.find((b: BookRecord): boolean =>
        b.title === this.classics[i] && !ShelfService.comic(b) && b.author === this.authors[i]);
      if (old) { this.openBook(old); return; }
      const bytes = this.context().resourceManager.getRawFileContentSync('classics.json');
      const list = JSON.parse(DataCodec.json(bytes, 65536)) as Record<string,string>[];
      const data = list[i];
      if (data.title !== this.classics[i] || !data.body) throw new Error('无法读取试读作品');
      const b = new BookRecord();
      b.id = LibraryStore.unique('classic');
      b.title = data.title;
      b.author = data.author;
      b.fileType = 'txt';
      b.totalChapters = 1;
      b.availableChapters = 1;
      b.createdAt = b.updatedAt = b.syncUpdatedAt = Date.now();
      const dir = LibraryStore.bookDirectory(this.context(),b.id);
      b.chapterFilePath = dir + '/chapters.json';
      b.originalFilePath = dir + '/original.txt';
      LibraryStore.writeAtomic(b.originalFilePath,b.title + '\n\n' + data.body);
      LibraryStore.saveChapters(b.chapterFilePath,[new ChapterRecord(b.title,data.body)]);
      latest.books.push(b);
      LibraryStore.save(this.context(),latest);
      if (this.reloadLibrary()) this.openBook(b);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(e as BusinessError) });
    }
  }

  private recentShelf(): BookRecord[] {
    const items = this.books.slice().sort((a:BookRecord,b:BookRecord) =>
      (b.lastReadAt || b.updatedAt) - (a.lastReadAt || a.updatedAt));
    if (this.comics) return items.slice(0,8);
    const first = items.find((b:BookRecord) => !b.finishedAt) || items[0];
    return first ? [first] : [];
  }

  private resetShelfFilter(): void {
    this.searchQuery = '';
    this.comicConstraint = '';
    this.section().filter = '全部类型';
    this.section().category = '全部';
    this.categoryFilter = '全部';
  }

  private selectFilter(name:string): void {
    if (name === '关注') { this.comicHub('','follows'); return; }
    this.resetShelfFilter();
    if (name === '漫画作品' || name === '插画' || name === '收藏' || name === '浏览历史') {
      this.section().filter = name === '漫画作品' ? '漫画' : name;
    } else if (name === '未读' || name === '追更' || name === '疑似重复') this.comicConstraint = name;
    else {
      this.categoryFilter = name === '在读' ? '正在阅读' : name;
      this.section().category = this.categoryFilter;
    }
    this.saveView();
    this.reloadLibrary();
  }

  private currentFilter(): string {
    if (this.comicConstraint) return this.comicConstraint;
    const f = this.section().filter;
    if (this.comics && f && f !== '全部类型') return f === '漫画' ? '漫画作品' : f;
    return this.categoryFilter === '正在阅读' ? '在读' : this.categoryFilter;
  }

  private filterLabels(): string[] {
    const a: string[] = this.comics ?
      ['全部','漫画作品','插画','关注','在读','未读','追更','已读完'] : ['全部','在读','已读完'];
    const active = this.currentFilter();
    return a.includes(active) ? a : a.concat([active]);
  }

  private showShelfPanel(panel: string): void {
    if (panel === 'search') this.shelfInput = this.searchQuery;
    this.shelfPanel = panel;
    if (!this.moreMenuVisible) this.toggleMoreMenu();
  }

  private submitShelfSearch(): void {
    this.resetShelfFilter();
    this.searchQuery = this.shelfInput.trim();
    this.saveView();
    this.reloadLibrary();
    this.toggleMoreMenu();
  }

  private shelfCommand(action: string): void {
    if (action === 'menu') { this.showShelfPanel(this.comics ? 'comic' : 'novel'); return; }
    if (action === 'add' && this.comics) { this.showShelfPanel('add'); return; }
    if (action === 'search' && !this.comics) { this.showShelfPanel('search'); return; }
    if (action === 'layout' || action === 'collections' || action === 'sort' || action === 'find') {
      this.showShelfPanel(action === 'find' ? 'search' : action); return;
    }
    if (action === 'grid') { this.toggleGridMode(); return; }
    this.moreMenuVisible = false;
    this.moreMenuProgress = 0;
    if (action === 'add') this.importBooks();
    else if (action === 'file' || action === 'folder') this.pickBooks(action === 'folder');
    else if (action === 'search') this.comicHub('','shelf');
    else if (action === 'online') this.openOnlineSearch();
    else if (action === 'browser') this.openBrowser();
    else if (action === 'groups' || action === 'select') this.shelfAction(action);
    else if (action === 'duplicate') this.selectFilter('疑似重复');
    else if (action === 'resume') {
      this.hideResume = !this.hideResume;
      this.db?.putSync('comicHideResume',this.hideResume);
      this.db?.flush();
    } else if (action.startsWith('comic:')) this.comicHub('',action.substring(6));
    else if (action.startsWith('columns:')) {
      const cols = Number(action.substring(8));
      this.gridMode = cols !== 1;
      this.section().grid = this.gridMode;
      if (this.gridMode) {
        this.comicColumns = cols;
        this.db?.putSync('comicColumns',cols);
        this.db?.flush();
      }
      this.saveView();
    } else if (action.startsWith('sort:')) {
      this.sortMode = Number(action.substring(5));
      this.section().sort = this.sortMode;
      if (!this.comics) this.snapshot.bookshelfSortMode = this.sortMode;
      this.saveView();
      this.applySection();
    } else this.openUtility(action);
  }


  private cover(book:BookRecord):string {
    if (book.subscription && book.stableSource) {
      const w = book.subscription.work;
      if (!w.cover) return '';
      try {
        const cached = new ComicStorage(this.context()).find(w.source,book.stableSource + ':cover:' + w.cover);
        return cached ? 'file://' + cached : '';
      } catch (_) { return ''; }
    }
    if(book.coverPath && book.coverPath.startsWith(this.context().filesDir+'/')) return 'file://'+book.coverPath
    return this.db?.getSync(coverKey(book.title,book.author),'') as string ?? ''
  }
  private accent():ResourceColor { return InkTheme.accent(this.colorIndex); }
  @State private mainTab: string = 'shelf';
  @State private navigationMaterialType: hdsMaterial.MaterialType = hdsMaterial.MaterialType.ADAPTIVE;
  @State private searchQuery: string = '';
  @State private moreMenuVisible: boolean = false;
  @State private moreMenuProgress: number = 0;
  @State private gridMode: boolean = true;
  @State private sortMode: number = 0;
  @State private readerProgress: number = 0;
  @State private catalogProgress: number = 0;
  @State private catalogScrimProgress: number = 0;
  @State private settingsProgress: number = 0;
  @State private noteProgress: number = 0;
  private noteAnimationToken: number = 0;
  @State private readerControlsVisible: boolean = false;
  @State private readerControlsProgress: number = 0;
  @State private readerIndent: number = 2;
  @State private scrollFraction: number = 0;
  private scrollBodyHeight: number = 0;
  private readerSettingsToken: number = 0;
  @State private readerTextSize: number = 19;
  @State private readerLineHeight: number = 1.55;
  @State private readerThemeMode: number = 0;
  @State private readerPageMargin: number = 22;
  @State private readerReadMode: number = 0;
  @StorageLink('appInForeground') @Watch('onAppForegroundChanged') private appInForeground: boolean = true;
  @StorageLink('onlineDownloadStatus') @Watch('onOnlineDownloadStatusChanged')
  private backgroundDownloadStatus: string = 'idle';
  @StorageLink('onlineLibraryRevision') @Watch('onDownloadedChaptersChanged')
  private onlineLibraryRevision: number = 0;
  @StorageLink('openLocalBookId') @Watch('onOpenLocalBookRequested') private requestedBookId: string = '';
  @StorageLink('fanqieWebEnabled') private fanqieWebEnabled: boolean = false;
  @State private comicSpace: ComicSpace[] = [];
  @State private cacheSummary: CacheSummary = new CacheSummary();
  @State private browserCacheBytes: number = 0;
  private comicGuideChecked: boolean = false;
  @State private onboardingVisible: boolean = false;
  @State private onboardingStep: OnboardingStepInfo = OnboardingManager.STEPS[0];
  @State private onboardingDeferredReader: boolean = false;
  @State private readerPages: Array<string> = new Array<string>();
  @State private readerCurrentPageText: string = '';
  @State private readerPageParagraphStarts: Array<number> = new Array<number>();
  @State private readerPageTextStarts: Array<number> = new Array<number>();
  @State private readerPageIndex: number = 0;
  @State private readerViewportWidth: number = 360;
  @State private readerViewportHeight: number = 720;
  @State private pageDragActive: boolean = false;
  @State private pageDragAnimating: boolean = false;
  @State private tapTurn: boolean = false;
  @State private pageDragDx: number = 0;
  @State private pageDragDirection: number = 0;
  @State private pageDragTargetIndex: number = -1;
  @State private pageDragTargetChapter: number = -1;
  @State private pageDragTargetText: string = '';
  @State private utilityPage: string = '';
  @State private utilityProgress: number = 0;
  private utilityAnimation: number = 0;
  private shelfMotion: number = 0;
  @State private panelScale: number = 0.04;
  @State private panelTravel: number = 10;
  @State private menuScale: number = 0.04;
  @State private menuTravel: number = 10;
  @State private categoryFilter: string = '全部';
  @State private selectedBookId: string = '';
  @State private bookTitleDraft: string = '';
  @State private bookCategoryDraft: string = '';
  @State private backgroundOpacity: number = 0.32;
  @State private drawerTab: string = 'catalog';
  @State private onlineKeyword: string = '';
  @State private onlineResults: Array<OnlineBookResult> = new Array<OnlineBookResult>();
  @State private onlineBusy: boolean = false;
  @State private onlineStatus: string = '';
  @State private onlineDownloadingUrl: string = '';
  @State private webDavUrl: string = '';
  @State private webDavUsername: string = '';
  @State private webDavPassword: string = '';
  @State private webDavBusy: boolean = false;
  @State private webDavStatus: string = '';
  @State private webDavProgress: number = 0;
  @State private profileNameDraft: string = '';
  @State private readerSelectionStart: number = -1;
  @State private readerSelectionEnd: number = -1;
  @State private readerSelectionParagraphIndex: number = -1;
  @State private readerSelectionMenuVisible: boolean = false;
  @State private readerSelectionColorVisible: boolean = false;
  private catalogAnimationToken: number = 0;
  private mainTabsController: HdsTabsController = new HdsTabsController();
  private navigationGlass: ReaderControlMaterial = new ReaderControlMaterial(true);
  private pageDragAnimationToken: number = 0;
  private pageTouchTracking: boolean = false;
  private pageTouchMoved: boolean = false;
  private pageTouchStartX: number = 0;
  private pageTouchStartY: number = 0;
  private pageTouchCurrentX: number = 0;
  private pageTouchStartedAt: number = 0;
  private readerSessionStartedAt: number = 0;
  private nextBoundary: number = 0;
  @State private pageList:boolean = false;
  private catalogScroller: Scroller = new Scroller();
  private advancing: boolean = false;
  private pendingScrollToBottom: boolean = false;
  private scrollRetreatCooldownUntil: number = 0;
  private lastScrollY: number = 0;
  private scrollPullTracking: boolean = false;
  private scrollPullStartY: number = 0;
  private scrollPullStartOffset: number = 0;
  private readerScroller: Scroller = new Scroller();
  private pagedTextControllers: Map<string, TextController> = new Map<string, TextController>();
  private paragraphTextControllers: Map<number, TextController> = new Map<number, TextController>();
  private activeSelectionController: TextController | undefined = undefined;
  private noteSelectionStart: number = -1;
  private noteSelectionEnd: number = -1;
  private noteSelectedText: string = '';

  private updateTimer:number = -1
  private cloudTimer: number = -1;
  private cloudVisible: boolean = true;
  private autoSession?: CloudSession;
  private lastCloudCheck: number = 0;
  @State private selectedCloud: boolean = false;

  @StorageLink('networkRestoredAt') @Watch('networkRestored') private networkAt: number = 0;

  private networkRestored(): void {
    // Re-evaluate account, user consent, Wi-Fi and device state after reconnection.
    if (!this.autoSession) this.scheduleCloud();
  }

  private scheduleCloud(): void {
    clearTimeout(this.cloudTimer);
    if (this.libraryBlocked || !this.cloudVisible || !this.appInForeground || this.page !== 'shelf' || this.mainTab !== 'shelf' || this.utilityPage ||
      this.webDavBusy || this.selecting || this.onboardingVisible) return;
    this.cloudTimer = setTimeout((): void => { this.autoCloud(); },5000);
  }

  private async autoCloud(): Promise<void> {
    if (this.libraryBlocked || !this.cloudVisible || !this.appInForeground || this.page !== 'shelf' || this.mainTab !== 'shelf' || this.utilityPage ||
      this.webDavBusy || this.selecting || this.onboardingVisible || CloudSession.running() ||
      Date.now() - this.lastCloudCheck < 5000) return;
    const started = Date.now();
    try {
      const active = CloudIdentity.active();
      if (!active || !CloudIdentity.chosen(active)) return;
      const config = new WebDavSyncService(this.context()).loadConfig();
      if (!config.enabled || CloudIdentity.account(config) !== active) return;
      const session = new CloudSession(this.context(),config);
      if (!session.offline().state.auto) return;
      this.lastCloudCheck = Date.now();
      this.autoSession = session;
      const v = await session.run(new CloudAction('automatic'));
      this.webDavStatus = v.message;
    } catch (_) {
      this.webDavStatus = '自动同步暂未完成，已保留本机内容。可在云端书架检查并重试';
    } finally {
      if (this.autoSession && this.cloudVisible && this.page === 'shelf' && !this.utilityPage && !this.selecting) {
        this.reloadLibrary();
      }
      this.autoSession = undefined;
      if (this.networkAt > started) this.scheduleCloud();
    }
  }

  private stopAutoCloud(): void {
    clearTimeout(this.cloudTimer);
    this.autoSession?.cancel();
  }

  onPageHide(): void {
    this.cloudVisible = false;
    this.stopAutoCloud();
  }

  private checking:boolean=false
  @State private offer:BookRecord=new BookRecord()
  @State private countNew:number=0
  @State private updatingOffer:boolean=false
  @State private always:boolean=false
  private async checkBooks():Promise<void>{
    if(this.libraryBlocked || this.onboardingVisible || this.utilityPage || this.checking || !this.appInForeground || this.page!=='shelf' || this.updatingOffer || OnlineDownloadManager.shared().isRunning())return
    this.checking=true
    try {
      const service=new OnlineBookService(this.context())
      for(const book of this.books){
        if(!book.origin || !book.downloadComplete || Date.now()-(this.db?.getSync('checked.'+book.id,0) as number)<3600000)continue
        if(!this.appInForeground || this.page!=='shelf') break
        try{
          const n=await service.checkUpdate(book)
          if(this.libraryBlocked || this.onboardingVisible || this.utilityPage || !this.appInForeground || this.page!=='shelf' || !this.books.some((b:BookRecord)=>b.id===book.id))break
          this.db?.putSync('checked.'+book.id,Date.now())
          this.db?.flush()
          if(n>0){
            this.offer=book
            this.countNew=n
            this.always=this.db?.getSync('auto.'+book.id,false) as boolean
            if(this.always)this.acceptOffer()
            else this.updatingOffer=true
            break
          }
        }catch(_){}
      }
    }finally{this.checking=false}
  }
  private acceptOffer():void{
    if(!this.offer.origin)return
    if(OnlineDownloadManager.shared().start(this.context(),this.offer.origin,this.offer.fileType)){
      this.db?.putSync('auto.'+this.offer.id,this.always)
      this.db?.flush()
      this.updatingOffer=false
      this.getUIContext().getPromptAction().showToast({message:'已开始追加新章节'})
    }else this.getUIContext().getPromptAction().showToast({message:'请等待当前下载完成'})
  }
  aboutToDisappear():void { this.releaseClient.cancel();clearInterval(this.updateTimer); this.cloudVisible = false; this.stopAutoCloud();}
  @Builder
  private updateSheet(){
    Column({space:18}){
      Text('《'+this.offer.title+'》更新了').fontSize(23).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Text((this.offer.origin?.sourceName??'')+' · 新增 '+this.countNew+' 章').fontColor($r('app.color.ui_text_secondary'))
      Row(){
        Text('以后自动更新本书').fontColor($r('app.color.ui_text_primary'))
        Blank()
        Toggle({type:ToggleType.Switch,isOn:this.always}).selectedColor(this.accent()).onChange((v:boolean)=>this.always=v)
      }.width('100%')
      Row(){
        Button('稍后再说').backgroundColor($r('app.color.ui_surface_button')).fontColor(this.accent()).onClick(()=>this.updatingOffer=false)
        Blank()
        Button('立即更新').backgroundColor(this.accent()).onClick(()=>this.acceptOffer())
      }.width('100%')
    }.padding(24).width('100%')
  }
  aboutToAppear(): void {
    this.updateTimer=setInterval(()=>{ this.checkBooks(); this.scheduleCloud(); },60000)
    this.db = preferences.getPreferencesSync(this.context(),{name:'plaza'})
    this.curl=this.db.getSync('curl',false) as boolean
    this.fanqieWebEnabled = FanqieWeb.enabled(this.context());
    this.colorIndex = this.db.getSync('theme',0) as number
    this.readerVolume = this.db.getSync('readerVolume',false) as boolean
    this.readerFollowSystem = this.db.getSync('readerFollowSystem',false) as boolean
    this.clearedAt = this.db.getSync('recentClearedAt',0) as number
    this.profileChecklist = this.db.getSync('showChecklist',true) as boolean
    this.hideClassicHelp = this.db.getSync('hideClassicHelp',false) as boolean
    this.hideResume = this.db.getSync('comicHideResume',false) as boolean
    this.comicColumns = this.db.getSync('comicColumns',3) as number
    this.searchVisited = OnboardingManager.hasVisitedOnline(this.context())
    this.syncingVisited = this.db.getSync('syncingVisited',false) as boolean
    AppStorage.setOrCreate<number>('readerTint',this.colorIndex)
    this.updateNavigationMaterial();
    this.startLibrary();
    if (!this.libraryBlocked && !this.onboardingVisible) this.checkWhenIdle();
  }

  private releaseClient: HarmonyReleases = new HarmonyReleases();

  private async checkWhenIdle(): Promise<void> {
    const db = this.db;
    if (!db || !db.getSync('releaseAuto',false) || Date.now() - Number(db.getSync('releaseCheckedAt',0)) < 86400000) return;
    db.putSync('releaseCheckedAt',Date.now());
    try {
      await db.flush();
      const result = await this.releaseClient.check(InstalledBuild.read());
      if (!result.newer || result.version === db.getSync('releaseSkip','') || !db.getSync('releaseAuto',false) ||
        this.onboardingVisible || !this.appInForeground || !this.cloudVisible || this.page !== 'shelf' ||
        this.utilityPage || this.moreMenuVisible || this.importing) return;
      InkDialog.show(this.getUIContext(),{title:'发现鸿蒙新版 ' + result.version,message:result.help,buttons:[
        {value:'稍后',action:()=>{}},
        {value:'忽略此版本',action:()=>{ db.putSync('releaseSkip',result.version); db.flush().catch(()=>{}); }},
        {value:'查看详情',action:()=>this.openUtility('versions')}
      ]});
    } catch (_) { /* Manual checks stay available offline. */ }
  }

  private startLibrary(): void {
    if (!this.reloadLibrary()) return;
    this.libraryBlocked = false;
    const pendingGuide = OnboardingManager.resume(this.context(),this.snapshot.books.length > 0) ??
      OnboardingManager.deferredReader(this.context()) ?? FeatureGuide.pending(this.context());
    this.onOpenLocalBookRequested();
    if (this.page === 'shelf' && pendingGuide?.isReader && pendingGuide.tab === 'reader') {
      this.openLesson(pendingGuide);
      return;
    }
    if (this.page === 'shelf' && pendingGuide) {
      this.onboardingStep = pendingGuide;
      this.onboardingVisible = true;
      setTimeout((): void => {
        if (this.onboardingVisible && this.page === 'shelf' && this.onboardingStep.id === pendingGuide.id) {
          this.syncOnboardingContext(pendingGuide);
        }
      },120);
    }
  }

  onPageShow(): void {
    this.cloudVisible = true;
    const route = AppStorage.get<number>('routedMainTab') ?? -1;
    if (route >= 0 && route < this.tabs.length) {
      AppStorage.setOrCreate<number>('routedMainTab',-1);
      this.utilityPage = '';
      this.switchMainTab(this.tabs[route]);
    }
    if (AppStorage.get<boolean>('comicShelfSearch')) {
      AppStorage.setOrCreate<boolean>('comicShelfSearch',false);
      this.switchMainTab('shelf');
      this.setShelf(true);
      this.showShelfPanel('search');
    }
    if (this.libraryBlocked) return;
    if (this.utilityPage === 'webdav') {
      try { this.loadWebDavConfig(); } catch (_) { this.webDavStatus = '请检查本机账号'; }
    }
    this.scheduleCloud();
    this.updateNavigationMaterial();
    this.onDownloadedChaptersChanged();
    this.onOpenLocalBookRequested();
    this.checkBooks()
  }

  private onOpenLocalBookRequested(): void {
    if (this.libraryBlocked) return;
    const id = AppStorage.get<string>('openLocalBookId') ?? '';
    if (id.length > 0) {
      AppStorage.setOrCreate<string>('openLocalBookId', '');
      if (this.page === 'reader' && id === this.currentBookId) return;
      if (this.page === 'reader') this.persistProgress();
      if (!this.reloadLibrary()) return;
      const book = this.snapshot.books.find((item: BookRecord): boolean => item.id === id);
      if (book !== undefined) this.openBook(book);
    }
  }

  private onDownloadedChaptersChanged(): void {
    if (this.libraryBlocked) return;
    const latest = this.safeLibrary();
    if (!latest) return;
    if (this.page === 'reader') {
      const stored = latest.books.find((book: BookRecord): boolean => book.id === this.currentBookId);
      const current = this.currentBook();
      if (stored !== undefined && current !== undefined) {
        OnlineDownloadState.applyMetadata(current, stored);
        if (stored.availableChapters > this.chapters.length) {
          const available = LibraryStore.loadChapters(stored);
          if (available.length > this.chapters.length) this.chapters = available;
        }
      }
      return;
    }
    this.reloadLibrary();
  }

  private pendingChapters(): boolean {
    const book = this.currentBook();
    return book !== undefined && OnlineDownloadState.incomplete(book) && this.chapters.length < book.totalChapters;
  }

  private finishReading(): void {
    const b = this.currentBook();
    if (!b || this.page !== 'reader' || this.isComicBook() || !ReaderNotes.complete(b) ||
      this.chapters.length < b.totalChapters || this.chapterIndex + 1 !== b.totalChapters) return;
    this.recordReadingElapsed();
    const notes = this.snapshot.notes.filter((n):boolean => n.bookId === b.id).length;
    const marks = this.snapshot.bookmarks.filter((m):boolean => m.bookId === b.id).length;
    InkDialog.show(this.getUIContext(),{
      title:'读完《' + b.title + '》',
      message:'共 ' + b.totalChapters + ' 章 · ' + marks + ' 个书签 · ' + notes + ' 条笔记\n' +
        (b.finishedAt ? '读完于 ' + this.localDateKey(b.finishedAt) : '确认后会在书架标记为已读完，保留当前阅读位置。'),
      primaryButton:{value:'继续阅读',action:()=>{}},
      secondaryButton:{value:b.finishedAt ? '返回书架' : '标记读完',action:()=>{
        if (this.currentBookId !== b.id || !ReaderNotes.complete(b)) return;
        if (!b.finishedAt) {
          b.finishedAt = Date.now();
          b.updatedAt = b.finishedAt;
          b.syncUpdatedAt = b.finishedAt;
          if (!this.saveAndRefresh()) return;
        }
        this.closeReader();
      }}
    });
  }

  private showPendingChapter(): void {
    if (!this.pendingChapters()) {
      this.finishReading();
      return;
    }
    this.getUIContext().getPromptAction().showToast({ message: OnlineDownloadManager.shared().isDownloading(this.currentBookId) ?
      '下一章还在下载，请稍候再翻页' : '后续章节尚未下载，请到在线搜书选择原书源和格式继续下载' });
    this.onDownloadedChaptersChanged();
  }

  private onOnlineDownloadStatusChanged(): void {
    if (this.backgroundDownloadStatus === 'completed') {
      this.onDownloadedChaptersChanged();
    }
  }

  private onAppForegroundChanged(): void {
    if (!this.appInForeground) this.stopAutoCloud();
    else this.scheduleCloud();
    if (this.page !== 'reader') {
      return;
    }
    if (this.appInForeground) {
      this.readerSessionStartedAt = this.onboardingVisible ? 0 : Date.now();
      return;
    }
    if (this.readerReadMode === 1 && !this.isComicBook()) this.updateScrollOffset();
    this.persistProgress();
    this.readerSessionStartedAt = 0;
  }

  onBackPress(): boolean {
    if (this.libraryBlocked) return false;
    if (this.onboardingVisible) {
      this.dismissGuide();
      return true;
    }
    if (this.readerSelectionStart >= 0) {
      this.closeReaderSelection();
      return true;
    }
    if (this.selecting && !this.utilityPage) {
      this.shelfAction('end');
      return true;
    }
    if (this.noteEditorVisible) {
      this.closeNoteEditor();
      return true;
    }
    if (this.showSettings) {
      this.closeSettings();
      return true;
    }
    if (this.showCatalog) {
      this.closeCatalog();
      return true;
    }
    if (this.utilityPage.length > 0) {
      this.closeUtility();
      return true;
    }
    if (this.moreMenuVisible) {
      this.toggleMoreMenu();
      return true;
    }
    if (this.pageDragActive || this.pageDragAnimating) {
      this.resetPageDrag();
      return true;
    }
    if (this.page === 'reader') {
      this.closeReader();
      return true;
    }
    if (this.searchQuery && this.mainTab === 'shelf') {

      this.searchQuery = '';
      return true;
    }
    if (this.mainTab === 'plaza' && this.plazaLevel>0) { this.plazaLevel--; return true }
    if (this.mainTab !== 'shelf') {
      this.switchMainTab('shelf');
      return true;
    }
    return false;
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private safeLibrary(): LibrarySnapshot | undefined {
    try { return LibraryStore.load(this.context()); }
    catch (_) {
      this.libraryBlocked = true;
      this.stopAutoCloud();
      this.onboardingVisible = false;
      this.updatingOffer = false;
      this.page = 'shelf';
      this.utilityPage = '';
      this.currentBookId = '';
      this.readerSessionStartedAt = 0;
      this.showSettings = false;
      this.showCatalog = false;
      this.selectedIds = [];
      this.selecting = false;
      return undefined;
    }
  }

  private reloadLibrary(): boolean {
    const latest = this.safeLibrary();
    if (!latest) return false;
    this.snapshot = latest;
    this.comics = this.snapshot.activeShelf === 'comic';
    this.applySection();
    this.syncReaderSettingsState();
    this.backgroundOpacity = this.snapshot.bookshelfBackgroundOpacity;

    this.profileNameDraft = this.snapshot.userName;
    return true;
  }

  private syncReaderSettingsState(): void {
    this.readerFont = this.snapshot.settings.fontMode ?? 0;
    this.readerGap = this.snapshot.settings.paragraphGap ?? 15;
    this.readerTextSize = this.snapshot.settings.textSize;
    this.readerLineHeight = this.snapshot.settings.lineHeight;
    this.readerThemeMode = this.snapshot.settings.themeMode;
    this.readerIndent = this.snapshot.settings.firstLineIndent;
    this.readerPageMargin = this.snapshot.settings.pageMargin;
    this.readerReadMode = this.snapshot.settings.readMode === 0 ? 0 : 1;
  }

  private sortedBooks(source: Array<BookRecord>): Array<BookRecord> {
    const copy = source.slice();
    copy.sort((left: BookRecord, right: BookRecord) => {
      if (left.pinnedAt !== right.pinnedAt) {
        return right.pinnedAt - left.pinnedAt;
      }
      if (this.sortMode === 1) {
        return left.title.localeCompare(right.title);
      }
      if (this.sortMode === 2) {
        return this.chapterProgress(right) - this.chapterProgress(left);
      }
      if (this.sortMode === 3) return right.updatedAt - left.updatedAt;
      if (this.sortMode === 4) return right.createdAt - left.createdAt;
      if (this.sortMode === 5) return left.author.localeCompare(right.author);
      if (this.sortMode === 6) return (left.subscription?.work.source ?? left.fileType)
        .localeCompare(right.subscription?.work.source ?? right.fileType);
      return (right.lastReadAt || right.updatedAt) - (left.lastReadAt || left.updatedAt);
    });
    return copy;
  }

  private bookRenderKey(book: BookRecord): string {
    return book.id + ':' + book.updatedAt + ':' + this.coverRevision + ':' + this.selecting + ':' + this.selectedIds.includes(book.id);
  }

  private visibleBooks(): Array<BookRecord> {
    const keyword = this.searchQuery.trim().toLowerCase();
    const items = ShelfService.filter(this.snapshot, this.comics);
    let filtered = keyword.length === 0 ? items : items.filter((book: BookRecord) =>
      book.title.toLowerCase().indexOf(keyword) >= 0 || book.author.toLowerCase().indexOf(keyword) >= 0 ||
        book.category.toLowerCase().indexOf(keyword) >= 0 || book.description.toLowerCase().indexOf(keyword) >= 0);
    if (this.categoryFilter === '正在阅读') {
      filtered = filtered.filter((book: BookRecord) => book.finishedAt === 0);
    } else if (this.categoryFilter === '已读完') {
      filtered = filtered.filter((book: BookRecord) => book.finishedAt > 0);
    } else if (this.categoryFilter !== '全部') {
      filtered = filtered.filter((book: BookRecord) => book.category === this.categoryFilter);
    }
    if (this.comics && this.comicConstraint === '未读') {
      filtered = filtered.filter((b:BookRecord) => !b.lastReadAt && !b.finishedAt);
    } else if (this.comics && this.comicConstraint === '追更') {
      filtered = filtered.filter((b:BookRecord) => !!b.subscription?.enabled && !!b.subscription?.unread?.length);
    } else if (this.comics && this.comicConstraint === '疑似重复') {
      const seen = new Set<string>();
      const repeated = new Set<string>();
      items.forEach((b:BookRecord) => {
        const key = b.title + '\n' + b.author;
        if (seen.has(key)) repeated.add(key);
        seen.add(key);
      });
      filtered = filtered.filter((b:BookRecord)=>repeated.has(b.title + '\n' + b.author));
    }
    return this.sortedBooks(filtered);
  }

  private openUtility(page: string): void {
    this.stopAutoCloud();
    this.moreMenuVisible = false;
    this.moreMenuProgress = 0;
    const ticket = ++this.utilityAnimation;
    if (page === 'webdav') {
      this.revealPassword=false;this.localDavHelp=false;
      this.syncingVisited = true;
      this.db?.putSync('syncingVisited',true);
      this.db?.flush();
      try { this.loadWebDavConfig(); } catch (error) { this.webDavStatus = ErrorText.from(error as BusinessError); }
    }
    if (page === 'imports') this.imports = ImportLog.list(this.context());
    this.utilityPage = page;
    this.utilityProgress = 0;
    this.panelScale = 0.04;
    this.panelTravel = 10;
    setTimeout(() => {
      if (ticket === this.utilityAnimation) {
        this.getUIContext().animateTo({ duration: 210, curve: Curve.EaseOut }, () => this.utilityProgress = 1);
      }
    },16);
  }

  private closeUtility(): void {
    if (this.utilityPage === 'cropAvatar') this.discardPortrait();
    if (this.utilityPage === 'background') {
      this.snapshot.bookshelfBackgroundOpacity = this.backgroundOpacity;
      this.saveView();
    }
    this.panelScale = 0.03;
    this.panelTravel = 7;
    this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseIn }, () => this.utilityProgress = 0);
    const token = ++this.utilityAnimation;
    setTimeout((): void => {
      if (token === this.utilityAnimation) this.utilityPage = '';
    }, 145);
  }

  private openBookActions(book: BookRecord): void {
    if (this.selecting) { this.selectBook(book); return; }
    this.selectedBookId = book.id;
    this.bookTitleDraft = book.title;
    this.bookCategoryDraft = book.category;
    this.openUtility('book');
  }

  private selectedBook(): BookRecord | undefined {
    return this.snapshot.books.find((book: BookRecord) => book.id === this.selectedBookId);
  }

  private selectedBookPinned(): boolean {
    const book = this.selectedBook();
    return book !== undefined && book.pinnedAt > 0;
  }

  private selectedBookFinished(): boolean {
    const book = this.selectedBook();
    return book !== undefined && book.finishedAt > 0;
  }

  private toggleSelectedBookPin(): void {
    const book = this.selectedBook();
    if (book !== undefined) {
      this.togglePin(book);
    }
    this.closeUtility();
  }

  private toggleSelectedBookFinished(): void {
    const book = this.selectedBook();
    if (book !== undefined) {
      this.toggleFinished(book);
    }
    this.closeUtility();
  }

  private async searchOnline(): Promise<void> {
    const keyword = this.onlineKeyword.trim();
    if (keyword.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入书名或作者' });
      return;
    }
    this.onlineBusy = true;
    this.onlineResults = new Array<OnlineBookResult>();
    this.onlineStatus = '正在连接在线书源';
    try {
      const service = new OnlineBookService(this.context());
      this.onlineResults = await service.search(keyword, (message: string): void => {
        this.onlineStatus = message;
      }, undefined, (results: Array<OnlineBookResult>): void => {
        this.onlineResults = results;
      });
    } catch (error) {
      this.onlineStatus = `搜索失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.onlineBusy = false;
    }
  }

  private async downloadOnline(result: OnlineBookResult): Promise<void> {
    if (this.onlineDownloadingUrl.length > 0) {
      return;
    }
    this.onlineDownloadingUrl = result.url;
    this.onlineStatus = `准备下载《${result.bookName}》`;
    try {
      const service = new OnlineBookService(this.context());
      const book = await service.downloadToLibrary(result, 'txt', (message: string): void => {
        this.onlineStatus = message;
      });
      this.reloadLibrary();
      this.onlineStatus = `《${book.title}》已下载到书架`;
      this.getUIContext().getPromptAction().showToast({ message: '下载完成，书架已更新' });
    } catch (error) {
      this.onlineStatus = `下载失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.onlineDownloadingUrl = '';
    }
  }

  @State private savedDav: boolean = false;

  private disconnectDav(): void {
    if (this.webDavBusy || CloudSession.running()) return;
    InkDialog.show(this.getUIContext(),{
      title:'断开本机 WebDAV？',message:'停止此设备自动同步并清除本机保存的账号和密码。书架、云端文件、其他设备和历史记录均会保留。',
      primaryButton:{value:'取消',action:()=>{}},
      secondaryButton:{value:'断开连接',fontColor:$r('app.color.ui_text_error'),action:()=>{
        if (this.webDavBusy || CloudSession.running()) return;
        this.stopAutoCloud();
        try {
          new WebDavSyncService(this.context()).disconnect();
          this.loadWebDavConfig();
          this.webDavStatus='本机已断开，云端内容未改动';
          this.revealPassword=false;
        } catch (_) { this.webDavStatus='断开失败，请检查设备解锁状态后重试'; }
      }}
    });
  }

  private loadWebDavConfig(): void {
    const config = new WebDavSyncService(this.context()).loadConfig();
    this.selectedCloud = this.cloudChosen(config);
    this.savedDav = !!config.url;
    this.webDavUrl = config.url;
    this.webDavUsername = config.username;
    this.webDavPassword = config.password;
    this.webDavStatus = config.lastStatus;
    this.webDavProgress = config.lastSyncAt > 0 && config.lastStatus === '同步完成' ? 100 : 0;
  }

  private cloudChosen(config: WebDavConfig): boolean {
    try { return CloudIdentity.chosen(CloudIdentity.account(config)); } catch (_) { return false; }
  }

  private draftCloudChosen(): boolean {
    const draft = new WebDavConfig();
    draft.url = this.webDavUrl;
    draft.username = this.webDavUsername;
    draft.password = this.webDavPassword;
    return this.cloudChosen(draft);
  }

  private async cloudShelf(localTitle:string = '',localIds:string[] = []): Promise<void> {
    try {
      const config = this.webDavConfig();
      CloudIdentity.base(config);
      const service = new WebDavSyncService(this.context());
      const old = service.loadConfig();
      if (old.url !== config.url || old.username !== config.username || old.password !== config.password) {
        this.webDavBusy = true;
        try {
          await service.test(config);
          service.saveConfig(config);
          this.savedDav = true;
        } finally { this.webDavBusy = false; }
      }
      this.selectedCloud = this.cloudChosen(config);
      await this.getUIContext().getRouter().pushUrl({url:'pages/CloudShelf',params:{localTitle:localTitle,localIds:localIds}});
    } catch (e) { this.webDavStatus = '打开失败，请检查地址、用户名和应用密码'; }
  }

  private webDavConfig(): WebDavConfig {
    const config = new WebDavConfig();
    config.url = this.webDavUrl.trim();
    config.username = this.webDavUsername.trim();
    config.password = this.webDavPassword;
    config.enabled = config.url.length > 0;
    const saved = new WebDavSyncService(this.context()).loadConfig();
    if (saved.url === config.url && saved.username === config.username) {
      config.lastSyncAt = saved.lastSyncAt;
      config.lastStatus = saved.lastStatus;
    }
    return config;
  }

  private saveWebDav(): void {
    try {
      const service = new WebDavSyncService(this.context());
      const config = this.webDavConfig();
      service.saveConfig(config);
          this.savedDav = true;
      this.selectedCloud = this.cloudChosen(config);
      this.webDavStatus = '配置已保存';
      this.getUIContext().getPromptAction().showToast({ message: 'WebDAV 配置已保存' });
    } catch (error) {
      this.webDavStatus = `保存失败：${ErrorText.from(error as BusinessError)}`;
    }
  }

  private async testWebDav(): Promise<void> {
    if (this.webDavBusy) {
      return;
    }
    this.webDavBusy = true;
    this.webDavStatus = '正在测试连接';
    try {
      const service = new WebDavSyncService(this.context());
      const config = this.webDavConfig();
      await service.test(config);
      config.lastStatus = '连接成功';
      this.webDavStatus = '连接成功，保存后使用该账号';
    } catch (error) {
      this.webDavStatus = `连接失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.webDavBusy = false;
    }
  }

  private decideLegacy(review: LegacyReview, index: number): void {
    if (index >= review.conflicts.length) {
      this.syncWebDav(review);
      return;
    }
    const pair = review.conflicts[index];
    const choose = (value: string): void => {
      pair.choice = value;
      this.decideLegacy(review,index + 1);
    };
    InkDialog.show(this.getUIContext(),{
      title: '同名书进度 · ' + (index + 1) + ' / ' + review.conflicts.length,
      message: '《' + pair.local.title + '》有两个版本。两本正文都会保留。选择一端可让两本使用相同进度。\n本机 ' +
        pair.local.author + ' · 第 ' + (pair.local.currentChapterIndex+1) + ' 章，共 ' + pair.local.totalChapters +
        ' 章\n云端 ' + pair.remote.author + ' · 第 ' + (pair.remote.currentChapterIndex+1) + ' 章，共 ' +
        pair.remote.totalChapters + ' 章。目录不同时建议分开保留。',
      buttons: [{value:'分开保留',action:():void => choose('separate')},
        {value:'用本机进度',action:():void => choose('local')},
        {value:'用云端进度',action:():void => choose('remote')}],
      cancel: ():void => { this.webDavStatus = '已取消'; }
    });
  }

  private async syncWebDav(review?: LegacyReview): Promise<void> {
    if (this.webDavBusy) {
      return;
    }
    this.webDavBusy = true;
    this.webDavProgress = 0;
    try {
      const service = new WebDavSyncService(this.context());
      const config = this.webDavConfig();
      if (!review) {
        const preview = await service.preview(config);
        this.webDavStatus = '等待确认';
        InkDialog.show(this.getUIContext(),{ title: '旧版全量同步', message: preview.summary,
          primaryButton: { value: '取消', action: (): void => { this.webDavStatus = '已取消'; } },
          secondaryButton: { value: '继续同步', action: (): void => { this.decideLegacy(preview,0); } }
        });
        return;
      }
      this.snapshot = await service.sync(config,review, (message: string, percent: number): void => {
        this.webDavStatus = message;
        this.webDavProgress = percent;
      });
      this.reloadLibrary();
      this.getUIContext().getPromptAction().showToast({ message: 'WebDAV 同步完成' });
    } catch (error) {
      this.webDavStatus = `同步失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.webDavBusy = false;
    }
  }

  private saveProfile(): void {
    const name = this.profileNameDraft.trim();
    if (name.length === 0 || name.length > 12) {
      this.getUIContext().getPromptAction().showToast({ message: '昵称长度应为 1 到 12 个字符' });
      return;
    }
    this.snapshot.userName = name;
    this.snapshot.profileUpdatedAt = Date.now();
    if (this.saveView()) this.closeUtility();
  }

  private confirmClearReadingStats(): void {
    InkDialog.show(this.getUIContext(),{
      title: '清除阅读统计',
      message: '将清除累计阅读时长和连续阅读记录，书籍进度不会改变。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清除',
        fontColor: $r('app.color.ui_text_error'),
        action: () => {
          this.snapshot.dailyReading.forEach((daily: DailyReadingRecord): void => {
            this.recordSyncDeletion('reading', daily.syncId);
          });
          this.snapshot.dailyReading = new Array<DailyReadingRecord>();
          if (!this.saveAndRefresh()) return;
        }
      }
    });
  }

  private switchMainTab(tab: string): void {
    if (tab === this.mainTab) {
      return;
    }
    this.mainTab = tab;
    this.mainTabsController.changeIndex(this.tabs.indexOf(tab));
  }

  private navigationBarStyle(icon: Resource, label: string): BottomTabBarStyle {
    const textColor: ResourceColor = $r('sys.color.font_primary');
    return BottomTabBarStyle.of({
      normal: new SymbolGlyphModifier(icon).fontColor([textColor]),
      selected: new SymbolGlyphModifier(icon).fontColor([this.accent()])
    }, label)
      .layoutMode(LayoutMode.VERTICAL)
      .labelStyle({ font: { size: 11 }, selectedColor: this.accent(), unselectedColor: textColor });
  }

  private updateNavigationMaterial(): void {
    try {
      const supported = hdsMaterial.getSystemMaterialTypes();
      this.navigationMaterialType = supported.includes(hdsMaterial.MaterialType.IMMERSIVE) ?
        hdsMaterial.MaterialType.IMMERSIVE : hdsMaterial.MaterialType.ADAPTIVE;
    } catch (error) {
      this.navigationMaterialType = hdsMaterial.MaterialType.ADAPTIVE;
      console.warn(`Cannot query navigation material capability: ${String(error)}`);
    }
  }

  private handleReaderNavigation(index: number): void {
    if (!this.readerControlsVisible || index < 0 || index > 3) {
      return;
    }
    if (index === 0) {
      this.drawerTab='catalog'
      this.openCatalog();
    } else if (index === 1) {
      this.toggleBookmark();
    } else if (index === 2) {
      this.getUIContext().getPromptAction().openToast({ message: '长按正文并拖动选择文字，可添加标记或笔记。' })
        .catch((error: BusinessError) => console.warn(`Cannot show reader selection hint: ${error.message}`));
    } else if (index === 3) {
      this.openSettings();
    }
  }

  private toggleMoreMenu(): void {
    const ticket = ++this.shelfMotion;
    if (this.moreMenuVisible) {
      this.menuScale = 0.03;
      this.menuTravel = 7;
      this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseIn }, () => this.moreMenuProgress = 0);
      setTimeout((): void => {
        if (ticket === this.shelfMotion) this.moreMenuVisible = false;
      }, 145);
    } else {
      this.moreMenuVisible = true;
      this.moreMenuProgress = 0;
      this.menuScale = 0.04;
      this.menuTravel = 10;
      setTimeout(() => {
        if (ticket === this.shelfMotion && this.moreMenuVisible) {
          this.getUIContext().animateTo({ duration: 210, curve: Curve.EaseOut }, () => this.moreMenuProgress = 1);
        }
      }, 16);
    }
  }

  private cycleSortMode(): void {
    this.sortMode = (this.sortMode + 1) % 3;
    this.section().sort = this.sortMode;
    if (!this.comics) this.snapshot.bookshelfSortMode = this.sortMode;
    this.saveView();
    this.applySection();
    this.getUIContext().getPromptAction().showToast({ message: this.sortMode === 0 ? '按最近阅读排序' :
      (this.sortMode === 1 ? '按书名排序' : '按阅读进度排序') });
    this.toggleMoreMenu();
  }

  @State private discoveryRequest:string = ''
  private openOnlineSearch(keyword:string=''): void {
    this.moreMenuVisible=false
    this.moreMenuProgress=0
    this.discoveryRequest=keyword
    this.switchMainTab('discover')
  }

  private openBrowser(): void {
    this.moreMenuVisible = false;
    this.moreMenuProgress = 0;
    this.getUIContext().getRouter().pushUrl({ url: 'pages/Browser' });
  }

  private openFanqieLogin(): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/Browser',
      params: { initialUrl: FanqieWeb.HOME, fanqieLogin: true }
    });
  }

  private refreshCacheSummary(): void {
    const cache = new OnlineChapterCache(this.context());
    this.cacheSummary = cache.stats();
    this.comicSpace = new ComicStorage(this.context()).space();
    this.browserCacheBytes = this.measureTemporaryCacheBytes();
  }

  private measureTemporaryCacheBytes(): number {
    let total = 0;
    const root = this.context().cacheDir;
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        if (names[i] === 'online_chapters' || names[i] === 'comic-pages') {
          continue;
        }
        total += this.directorySize(`${root}/${names[i]}`);
      }
    } catch (_) {
      // Cache directory unavailable.
    }
    return total;
  }

  private directorySize(target: string): number {
    try {
      const stat = fs.statSync(target);
      if (!stat.isDirectory()) {
        return stat.size;
      }
      let sum = 0;
      const children = fs.listFileSync(target);
      for (let i = 0; i < children.length; i++) {
        sum += this.directorySize(`${target}/${children[i]}`);
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }

  private clearOnlineChapterCache(): void {
    if (OnlineDownloadManager.shared().isRunning()) {
      this.getUIContext().getPromptAction().showToast({ message: '当前有下载任务进行中，请等待完成或取消后再清理' });
      return;
    }
    const cache = new OnlineChapterCache(this.context());
    const cleared = cache.clear();
    this.refreshCacheSummary();
    this.getUIContext().getPromptAction().showToast({
      message: cleared.entries > 0 ?
        `已清理 ${cleared.entries} 个在线章节缓存（${this.formatBytes(cleared.bytes)}）` :
        '在线章节缓存已是空的'
    });
  }

  private clearTemporaryCache(): void {
    const root = this.context().cacheDir;
    let freed = 0;
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        if (names[i] === 'online_chapters' || names[i] === 'comic-pages') {
          continue;
        }
        const path = `${root}/${names[i]}`;
        freed += this.directorySize(path);
        LibraryStore.deleteRecursively(path);
      }
    } catch (_) {
      // Ignore locked system files.
    }
    this.refreshCacheSummary();
    this.getUIContext().getPromptAction().showToast({
      message: freed > 0 ? `已清理临时缓存（${this.formatBytes(freed)}）` : '没有可清理的临时缓存'
    });
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  private isComicBook(): boolean {
    const book = this.currentBook();
    return book !== undefined && ShelfService.comic(book);
  }

  private comicThumbUri(chapter: ChapterRecord): string {
    if (!chapter.content.startsWith('image:')) {
      return '';
    }
    const raw = chapter.content.substring(6);
    return raw.startsWith('file://') ? raw : `file://${raw}`;
  }

  private onComicPageChanged(index: number): void {
    this.chapterIndex = index;
    this.readerPageIndex = 0;
    this.persistProgress();
  }

  private hasAvatar(): boolean {
    return this.snapshot.avatarPath.length > 0 && fs.accessSync(this.snapshot.avatarPath);
  }

  @State private avatarDraft: string = '';

  private discardPortrait(): void {
    if (this.avatarDraft.startsWith(this.context().cacheDir + '/portrait-draft-')) {
      try { if (fs.accessSync(this.avatarDraft)) fs.unlinkSync(this.avatarDraft); } catch (_) {}
    }
    this.avatarDraft = '';
  }

  private async acceptPortrait(file: string): Promise<void> {
    try {
      const digest = await hash.hash(file,'sha256');
      if (this.utilityPage !== 'cropAvatar') return;
      this.snapshot.avatarPath = file;
      this.snapshot.avatarHash = digest.toLowerCase();
      this.snapshot.avatarUpdatedAt = Date.now();
      if (!this.saveView()) return;
      this.closeUtility();
      this.getUIContext().getPromptAction().showToast({message:'头像已更新'});
    } catch (_) { this.getUIContext().getPromptAction().showToast({message:'保存头像失败'}); }
  }

  private oldPortraits(): void {
    try {
      const paths = AvatarFiles.unused(this.context());
      if (!paths.length) {
        this.getUIContext().getPromptAction().showToast({message:'没有可清理的旧头像'});
        return;
      }
      InkDialog.show(this.getUIContext(),{title:'清理 ' + paths.length + ' 张旧头像？',
        message:'只清理本机不再使用的头像副本。当前头像、恢复点中的头像和相册原图都会保留。',
        primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'清理',action:()=>{
          try {
            const count = AvatarFiles.clear(this.context(),paths);
            this.getUIContext().getPromptAction().showToast({message:'已清理 ' + count + ' 张旧头像'});
          } catch (_) { this.getUIContext().getPromptAction().showToast({message:'无法确认引用状态，请检查恢复点'}); }
        }}});
    } catch (_) { this.getUIContext().getPromptAction().showToast({message:'无法确认引用状态，请检查恢复点'}); }
  }

  private async pickAvatar(): Promise<void> {
    try {
      const options = new picker.DocumentSelectOptions();
      options.fileSuffixFilters = ['图片|.png,.jpg,.jpeg,.webp'];
      options.maxSelectNumber = 1;
      const viewPicker = new picker.DocumentViewPicker(this.context());
      const uris = await viewPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      const uri = uris[0];
      this.discardPortrait();
      const targetPath = this.context().cacheDir + '/' + LibraryStore.unique('portrait-draft');
      const source = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        if (fs.statSync(source.fd).size > 16777216) throw new Error('请选择 16 MB 以内的头像');
        const dest = fs.openSync(targetPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          fs.copyFileSync(source.fd, dest.fd);
        } finally {
          fs.closeSync(dest);
        }
      } finally {
        fs.closeSync(source);
      }
      const stat = fs.statSync(targetPath);
      if (stat.size <= 0 || stat.size > 16 * 1024 * 1024) {
        LibraryStore.deleteRecursively(targetPath);
        this.getUIContext().getPromptAction().showToast({ message: '头像图片无效或超过 16 MB' });
        return;
      }
      this.avatarDraft = targetPath;
      this.openUtility('cropAvatar');
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: `选择头像失败：${ErrorText.from(error as BusinessError)}` });
    }
  }

  private hasReadableTextBook(): boolean {
    return this.snapshot.books.some((book: BookRecord): boolean => !ShelfService.comic(book));
  }

  private lesson: boolean = false;

  private openLesson(step: OnboardingStepInfo): void {
    const bytes = this.context().resourceManager.getRawFileContentSync('classics.json');
    const data = (JSON.parse(DataCodec.json(bytes,65536)) as Record<string,string>[])[0];
    if (data?.title !== '赤壁赋' || !data.body) throw new Error('内置教程未找到');
    this.stopAutoCloud();
    this.lesson = true;
    this.utilityPage = '';
    this.currentBookId = '';
    this.chapters = [new ChapterRecord(data.title,data.body)];
    this.chapterIndex = 0;
    this.readerPageIndex = 0;
    this.nextBoundary = 0;
    this.pagedTextControllers.clear();
    this.paragraphTextControllers.clear();
    this.visibleParagraphs.clear();
    this.rebuildReaderPages(0);
    this.readerSessionStartedAt = 0;
    this.readerControlsVisible = true;
    this.readerControlsProgress = 1;
    this.readerProgress = 1;
    this.showCatalog = false;
    this.showSettings = false;
    this.page = 'reader';
    this.presentGuide(step);
  }

  private leaveLesson(): void {
    if (!this.lesson) return;
    this.lesson = false;
    this.page = 'shelf';
    this.chapters = [];
    this.currentBookId = '';
    this.readerSessionStartedAt = 0;
    this.readerControlsVisible = false;
    this.readerControlsProgress = 0;
    this.stopAutoCloud();
  }


  private syncOnboardingContext(step: OnboardingStepInfo): void {
    if (step.tab === 'shelf' || step.tab === 'discover' || step.tab === 'plaza' || step.tab === 'home') {
      if (this.page !== 'shelf') {
        this.page = 'shelf';
      }
      if (this.utilityPage.length > 0) {
        this.closeUtility();
      }
      this.switchMainTab(step.tab);
    } else if (step.tab === 'reader' && this.page === 'reader' && !this.readerControlsVisible) {
      this.toggleReaderControls();
    }
  }

  private dismissGuide(): void {
    this.leaveLesson();
    this.onboardingVisible = false;
    this.onboardingDeferredReader = false;
    if (this.page === 'reader' && this.appInForeground) this.readerSessionStartedAt = Date.now();
    else this.scheduleCloud();
  }

  private presentGuide(step?: OnboardingStepInfo): void {
    if (!step) { this.dismissGuide(); return; }
    if (this.lesson && step.tab !== 'reader') this.leaveLesson();
    this.stopAutoCloud();
    this.onboardingStep = step;
    this.onboardingDeferredReader = step.isReader;
    this.onboardingVisible = true;
    if (this.page === 'reader') this.readerSessionStartedAt = 0;
    this.syncOnboardingContext(step);
  }

  private comicIntro(): void {
    if (this.comicGuideChecked || this.onboardingVisible || this.page !== 'reader' || !this.isComicBook()) return;
    this.comicGuideChecked = true;
    const step = FeatureGuide.pending(this.context(),true);
    if (step) {
      this.readerControlsVisible = true;
      this.readerControlsProgress = 1;
      this.presentGuide(step);
    }
  }

  private advanceOnboarding(): void {
    const id = this.onboardingStep.id;
    if (FeatureGuide.owns(id)) {
      this.presentGuide(FeatureGuide.move(this.context(),id,1));
      return;
    }
    const transition = OnboardingManager.nextTransition(id,true,this.onboardingDeferredReader);
    const next = OnboardingManager.findStep(transition.nextStepId);
    // Persist the cursor for restart, but do not close the overlay between reader steps.
    OnboardingManager.save(this.context(),transition.nextStepId,!!next?.isReader);
    if (next?.isReader && this.page !== 'reader') {
      this.openLesson(next);
      return;
    }
    if (!next && id === 'SETTINGS') {
      this.leaveLesson();
      this.presentGuide(FeatureGuide.pending(this.context()));
      return;
    }
    this.presentGuide(next);
  }

  private retreatOnboarding(): void {
    const id = this.onboardingStep.id;
    if (FeatureGuide.owns(id)) {
      this.presentGuide(FeatureGuide.move(this.context(),id,-1));
      return;
    }
    const prev = OnboardingManager.prevStep(id);
    if (prev) {
      OnboardingManager.save(this.context(),prev.id,false);
      this.presentGuide(prev);
    }
  }

  private skipOnboarding(): void {
    if (FeatureGuide.owns(this.onboardingStep.id)) {
      FeatureGuide.skip(this.context(),this.onboardingStep.tab === 'comic');
    } else {
      OnboardingManager.skip(this.context());
      if (!this.onboardingStep.isReader) FeatureGuide.skip(this.context());
    }
    this.dismissGuide();
  }

  private replayOnboarding(topic: string): void {
    const context = this.context();
    if (topic === 'comic' || topic === 'reader') {
      if (topic === 'comic') FeatureGuide.replay(context,'comic');
      else {
        OnboardingManager.save(context,'MENU',true);
        const start = OnboardingManager.deferredReader(context);
        if (start) { this.openLesson(start); return; }
      }
      this.closeUtility();
      this.getUIContext().getPromptAction().showToast({message: topic === 'comic' ? '再次打开漫画时显示阅读引导' : '再次打开文字书时显示阅读引导'});
      return;
    }
    if (topic === 'intro') {
      FeatureGuide.replay(context,'all');
      this.presentGuide(OnboardingManager.replay(context));
    } else this.presentGuide(FeatureGuide.replay(context,topic));
  }

  private clearAvatar(): void {
    this.snapshot.avatarPath = '';
    this.snapshot.avatarHash = '';
    this.snapshot.avatarUpdatedAt = Date.now();
    if (!this.saveView()) return;
    this.getUIContext().getPromptAction().showToast({ message: '已恢复默认头像' });
  }

  private toggleGridMode(): void {
    this.gridMode = !this.gridMode;
    this.section().grid = this.gridMode;
    if (!this.comics) this.snapshot.bookshelfGridMode = this.gridMode;
    this.saveView();
    this.toggleMoreMenu();
  }

  private openCatalog(): void {
    this.catalogAnimationToken++;
    this.showCatalog = true;
    this.catalogProgress = 0;
    this.catalogScrimProgress = 0;
    this.readerControlsVisible = false;
    this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseOut }, () => {
      this.readerControlsProgress = 0;
      this.catalogProgress = 1;
      this.catalogScrimProgress = 1;
    });
  }

  private currentBookmarks(): Array<BookmarkRecord> {
    return this.snapshot.bookmarks.filter((item: BookmarkRecord) => item.bookId === this.currentBookId);
  }

  private currentNotes(): Array<NoteRecord> {
    return this.snapshot.notes.filter((item: NoteRecord) => item.bookId === this.currentBookId &&
      item.noteText.trim().length > 0);
  }

  private openBookmark(bookmark: BookmarkRecord): void {
    this.chapterIndex = Math.max(0, Math.min(bookmark.chapterIndex, this.chapters.length - 1));
    this.readerPageIndex = Math.max(0, bookmark.pageIndex);
    this.rebuildReaderPages(this.readerPageIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = bookmark.scrollOffset;
    }
    this.closeCatalog();
    if (this.readerReadMode === 1) {
      setTimeout((): void => {
        if (this.currentBookId === bookmark.bookId && this.chapterIndex === bookmark.chapterIndex) this.moveTextTo(bookmark.scrollOffset);
      }, 280);
    }
    this.persistProgress();
  }

  private openDrawerNote(note: NoteRecord): void {
    this.chapterIndex = Math.max(0, Math.min(note.chapterIndex, this.chapters.length - 1));
    const paragraphs = this.paragraphs();
    const paragraphIndex = Math.max(0, Math.min(note.paragraphIndex, paragraphs.length - 1));
    this.rebuildReaderPages(0);
    const absoluteOffset = note.textStartOffset >= 0 ? note.textStartOffset :
      this.paragraphAbsoluteStart(paragraphIndex);
    this.readerPageIndex = this.pageIndexForAbsoluteOffset(absoluteOffset);
    this.rebuildReaderPages(this.readerPageIndex);
    const scrollOffset = this.estimatedParagraphScrollOffset(paragraphIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = scrollOffset;
    }
    this.closeCatalog();
    setTimeout((): void => {
      if (this.page !== 'reader' || this.currentBookId !== note.bookId || this.chapterIndex !== note.chapterIndex) return;
      if (this.readerReadMode === 1) {
        this.moveTextTo(scrollOffset);
      }
      if (note.noteText) {
        const group = ReaderNotes.group(this.notesAt(paragraphIndex)).find((thread):boolean =>
          thread.parent.id === note.id || thread.replies.some((item):boolean => item.id === note.id));
        this.openThreads = group ? [group.parent.id] : [];
        this.openNoteEditor(paragraphIndex);
      } else this.openNoteEditor(paragraphIndex, note);
    }, 280);
    this.persistProgress();
  }

  private restoreDrawer(): void {
    this.getUIContext().animateTo({duration:190,curve:Curve.EaseOut},() => {
      this.catalogProgress = 1;
      this.catalogScrimProgress = 1;
    });
  }

  private closeCatalog(): void {
    const token = ++this.catalogAnimationToken;
    this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut, onFinish: () => {
      if (token === this.catalogAnimationToken) this.showCatalog = false;
    } }, () => {
      this.catalogScrimProgress = 0;
      this.catalogProgress = 0;
    });
  }

  private openSettings(): void {
    this.readerSettingsToken++;
    this.showSettings = true;
    this.settingsProgress = 0;
    this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut }, () => this.settingsProgress = 1);
  }

  private closeSettings(): void {
    if (this.isComicBook()) this.persistProgress();
    else this.saveSettings();
    const token = ++this.readerSettingsToken;
    this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseOut, onFinish: () => {
      if (token === this.readerSettingsToken) this.showSettings = false;
    } }, () => this.settingsProgress = 0);
  }

  private changeReaderSetting(key: string, value: number): void {
    if (key === 'mode') { this.setReaderReadMode(value); return; }
    if (key === 'theme') { this.readerThemeMode = value; return; }
    if (key === 'curl') {
      this.curl = value === 1;
      this.db?.putSync('curl',this.curl);
      this.db?.flush();
      return;
    }
    if (key === 'split') {
      const book = this.currentBook();
      if (!book || book.downloadKey || book.fileType.toLowerCase() !== 'txt') return;
      this.closeSettings();
      this.closeReader(book.id);
      return;
    }
    if (key === 'size') this.readerTextSize = value;
    if (key === 'line') this.readerLineHeight = value;
    if (key === 'font') this.readerFont = value;
    if (key === 'spacing') this.readerGap = value;
    if (key === 'margin') this.readerPageMargin = value;
    if (key === 'indent') this.readerIndent = value;
    if (this.readerReadMode === 0) this.rebuildReaderPages();
  }

  private setReaderReadMode(mode: number): void {
    const normalizedMode = mode === 0 ? 0 : 1;
    if (this.readerReadMode === normalizedMode) {
      return;
    }
    this.closeReaderSelection();
    this.resetPageDrag();
    const book = this.currentBook();
    if (book) this.capturePosition(book);
    const saved = book ? this.readPosition(book) : -1;
    this.readerReadMode = normalizedMode;
    if (normalizedMode === 0) {
      const targetPage = book === undefined ? 0 : book.currentPageIndex;
      this.rebuildReaderPages(targetPage);
      if (saved >= 0) this.rebuildReaderPages(this.pageIndexForAbsoluteOffset(saved));
      return;
    }
    const targetOffset = saved >= 0 ? this.estimatedParagraphScrollOffset(this.paragraphForAbsoluteOffset(saved)) :
      book === undefined ? 0 : book.scrollOffset;
    setTimeout((): void => {
      if (this.readerReadMode === 1) {
        if (book && this.currentBookId === book.id) this.moveTextTo(targetOffset);
      }
    }, 40);
  }

  private toggleReaderControls(): void {
    if (this.showCatalog || this.showSettings || this.noteEditorVisible) {
      return;
    }
    this.readerControlsVisible = !this.readerControlsVisible;
    this.getUIContext().animateTo({ duration: this.readerControlsVisible ? 190 : 140, curve: Curve.EaseOut }, () => {
      this.readerControlsProgress = this.readerControlsVisible ? 1 : 0;
    });
  }

  private duplicateChoice(title: string, count: number): Promise<string> {
    return new Promise<string>((resolve: (action: string) => void): void => {
      const copy = (): void => resolve('copy');
      const skip = (): void => resolve('skip');
      if (count > 1) {
        InkDialog.show(this.getUIContext(),{ title: '发现多本同名书', message: '《' + title + '》有多个同名版本，无法自动判定。',
          primaryButton: { value: '跳过', action: skip }, secondaryButton: { value: '另存一本', action: copy }, cancel: skip });
        return;
      }
      InkDialog.show(this.getUIContext(),{
        title: '发现同名书',
        message: '《' + title + '》与书架上的一本书同名同作者。替换前将自动保留恢复点。',
        cancel: skip,
        buttons: [{ value: '跳过', action: skip }, { value: '保留两本', action: copy },
          { value: '替换原书', action: (): void => resolve('replace') }]
      });
    });
  }

  @State private imports: ImportLine[] = [];
  @State private clearedAt: number = 0;

  private clearLocalLog(history: boolean): void {
    InkDialog.show(this.getUIContext(),{
      title:history ? '清空本机最近阅读？' : '清空导入记录？',
      message:history ? '仅隐藏足迹和最近阅读列表中的旧记录。书架进度、批注、累计时长和云端记录不变。' :
        '只清除本机导入历史。原件、已导入的书籍和阅读进度都会保留。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'清空',action:()=>{
        try {
          if (history) {
            this.clearedAt = Date.now();
            this.db?.putSync('recentClearedAt',this.clearedAt);
            this.db?.flush();
          } else {
            ImportLog.save(this.context(),[]);
            this.imports = [];
          }
        } catch (_) { this.getUIContext().getPromptAction().showToast({message:'记录未能清空'}); }
      }}
    });
  }

  private retryImport(row: ImportLine): void {
    InkDialog.show(this.getUIContext(),{title:'重新选择' + (row.folder ? '文件夹' : '文件'),
      message:'请重新选择「' + row.name + '」。未保存原文件的访问权限，同名时仍可选择保留两本。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'重新选择',action:()=>this.pickBooks(row.folder)}});
  }

  @Builder
  private importHistory() {
    Button('查看现有书籍的入架时间').width('100%').height(44).fontSize(14)
      .fontColor(this.accent()).backgroundColor(InkTheme.soft(this.colorIndex)).onClick(() => this.openUtility('added'))
    if (!this.imports.length) {
      Text('还没有导入记录').width('100%').textAlign(TextAlign.Center)
        .fontColor($r('app.color.ui_text_muted')).padding(32)
    } else {
      List({space:8}) {
        ForEach(this.imports,(row:ImportLine) => {
          ListItem() {
            Column({space:6}) {
              Text(row.name).width('100%').maxLines(2).fontSize(16).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary')).textOverflow({overflow:TextOverflow.Ellipsis})
              Text(this.localDateKey(row.at) + ' · ' + row.status + (row.error ? ' · ' + row.error : ''))
                .width('100%').fontSize(14).lineHeight(21)
                .fontColor(row.error ? $r('app.color.ui_text_error') : $r('app.color.ui_text_secondary'))
              if (row.error || row.status === '跳过') {
                Button('重新导入').height(42).fontSize(14).fontColor(this.accent()).backgroundColor(InkTheme.soft(this.colorIndex))
                  .onClick(() => this.retryImport(row))
              } else if (this.snapshot.books.some((b:BookRecord):boolean => b.id === row.book)) {
                Button('文件管理').height(42).fontSize(14).backgroundColor(InkTheme.soft(this.colorIndex)).fontColor(this.accent())
                  .onClick(() => { this.selectedBookId = row.book; this.fileActions(); })
              }
            }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
              .backgroundColor($r('app.color.ui_surface')).borderRadius(16)
          }
        },(row:ImportLine):string => row.id)
      }.width('100%').constraintSize({maxHeight:'62%'})
      Button('清空导入记录').fontColor($r('app.color.ui_text_error')).backgroundColor(Color.Transparent)
        .height(48).width('100%').onClick(() => this.clearLocalLog(false))
    }
  }


  private importBooks(): void {
    if (this.importing) return;
    if (!this.comics) {
      this.pickBooks(false);
      return;
    }
    InkDialog.show(this.getUIContext(),{
      title: '导入本地漫画', message: '可选择 CBZ、ZIP、EPUB 或按自然顺序读取图片文件夹。导入只创建应用副本。',
      buttons: [
        { value: '选择文件', action: (): void => { this.pickBooks(false); } },
        { value: '图片文件夹', action: (): void => { this.pickBooks(true); } },
        { value: '取消', action: (): void => {} }
      ]
    });
  }

  private async pickBooks(folder: boolean): Promise<void> {
    if (this.importing) {
      return;
    }
    this.importing = true;
    try {
      const result: ImportResult = await BookImporter.selectAndImport(this.context(),
        (title: string, count: number): Promise<string> => this.duplicateChoice(title, count),folder);
      this.reloadLibrary();
      if (result.books.length && ShelfService.comic(result.books[0]) !== this.comics) this.setShelf(ShelfService.comic(result.books[0]));
      if (result.books.length > 0) {
        this.getUIContext().getPromptAction().showToast({ message: `已导入 ${result.books.length} 本书` });
      }
      if (result.updatedCount > 0) {
        this.getUIContext().getPromptAction().showToast({ message: `已更新 ${result.updatedCount} 本重复书籍` });
      }
      if (result.errors.length > 0) {
        this.getUIContext().getPromptAction().showToast({ message: result.errors[0] });
      }
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        this.getUIContext().getPromptAction().showToast({ message: `导入失败：${message}` });
      }
    } finally {
      this.importing = false;
      if (this.utilityPage === 'imports') this.imports = ImportLog.list(this.context());
    }
  }

  private comicHub(key: string = '',route: string = ''): void {
    this.getUIContext().getRouter().pushUrl({url:'pages/ComicHub',params:{key:key,route:route}})
      .catch(() => { this.getUIContext().getPromptAction().showToast({ message:'漫画页面打开失败，请重试' }); });
  }

  private openBook(book: BookRecord): void {
    this.stopAutoCloud();
    if (book.fileType === 'remote-manga') {
      if (book.subscription && book.stableSource) this.comicHub(book.stableSource);
      else this.getUIContext().getPromptAction().showToast({message:'请在漫画源管理中重新连接原来源'});
      return;
    }
    const loaded = LibraryStore.loadChapters(book);
    if (loaded.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '没有可读取的章节' });
      return;
    }
    this.pagedTextControllers.clear();
    this.paragraphTextControllers.clear();
    this.nextBoundary = 0
    this.currentBookId = book.id;
    if (ShelfService.comic(book)) this.comicOptions = ComicDisplay.options(book.comicOptions,this.readerReadMode);
    this.visibleParagraphs.clear();
    this.chapters = loaded;
    this.chapterIndex = Math.max(0, Math.min(book.currentChapterIndex, loaded.length - 1));
    this.readerPageIndex = book.currentPageIndex === undefined ? 0 : book.currentPageIndex;
    this.rebuildReaderPages(this.readerPageIndex);
    const position = this.readPosition(book);
    if (position >= 0 && this.readerReadMode === 0) this.rebuildReaderPages(this.pageIndexForAbsoluteOffset(position));
    this.page = 'reader';
    this.scrollBodyHeight = 0;
    this.scrollFraction = 0;
    this.readerProgress = 0;
    this.showCatalog = false;
    this.showSettings = false;
    this.readerControlsVisible = this.isComicBook();
    this.readerControlsProgress = this.readerControlsVisible ? 1 : 0;
    this.closeReaderSelection();
    this.readerSessionStartedAt = Date.now();
    setTimeout(() => {
      this.getUIContext().animateTo({ duration: 320, curve: Curve.EaseOut }, () => this.readerProgress = 1);
    }, 20);
    const offset = position >= 0 && !book.scrollOffset ?
      this.estimatedParagraphScrollOffset(this.paragraphForAbsoluteOffset(position)) : book.scrollOffset;
    const openingChapter = this.chapterIndex;
    if (!ShelfService.comic(book) && this.readerReadMode === 1) {
      setTimeout(() => {
        if (this.currentBookId === book.id && this.chapterIndex === openingChapter) this.moveTextTo(offset);
      }, 80);
    }
    OnboardingManager.markReaderOpened(this.context());
    this.comicGuideChecked = false;
    if (!ShelfService.comic(book)) {
      const deferredStep = OnboardingManager.deferredReader(this.context());
      if (deferredStep !== undefined) {
        this.onboardingStep = deferredStep;
        this.onboardingDeferredReader = true;
        this.onboardingVisible = true;
        this.readerSessionStartedAt = 0;
        setTimeout((): void => {
          if (this.onboardingVisible && this.page === 'reader' && !this.readerControlsVisible) {
            this.toggleReaderControls();
          }
        }, 260);
      }
    }
  }

  private currentBook(): BookRecord | undefined {
    if (this.lesson) return undefined;
    return this.snapshot.books.find((book: BookRecord) => book.id === this.currentBookId);
  }

  private currentBookTitle(): string {
    const book = this.currentBook();
    return book === undefined ? '' : book.title;
  }

  private currentChapter(): ChapterRecord {
    if (this.chapterIndex >= 0 && this.chapterIndex < this.chapters.length) {
      return this.chapters[this.chapterIndex];
    }
    return new ChapterRecord('', '');
  }

  private paragraphs(): Array<string> {
    return this.paragraphsForChapter(this.chapterIndex);
  }

  private paragraphsForChapter(index: number): Array<string> {
    if (index < 0 || index >= this.chapters.length) {
      return ['本章暂无正文'];
    }
    const content = TextAnchors.body(this.chapters[index]).replace(/\r\n/g, '\n').replace(/\r/g, '\n');
    const raw = content.split(/\n+/g);
    const result = new Array<string>();
    raw.forEach((paragraph: string) => {
      const value = paragraph.trim();
      if (value.length > 0) {
        result.push(value);
      }
    });
    if (result.length === 0) {
      result.push('本章暂无正文');
    }
    return result;
  }

  private readerSafeTop(): number {
    // Reserve a full text line plus a fixed guard for centered/pill-shaped camera cutouts.
    // Menus overlay the book; reserve only the camera area, not the control height.
    return Math.max(52, this.readerControlsTop() + 12,
      Math.round(this.readerTextSize * this.readerLineHeight + this.readerPageMargin));
  }

  private onReaderTopInsetChanged(): void {
    if (this.page === 'reader' && this.chapters.length > 0) this.rebuildReaderPages();
  }

  private readerControlsTop(): number {
    return Math.max(32, this.getUIContext().px2vp(this.readerTopInsetPx) + 8);
  }

  private readerHorizontalPadding(): number {
    const centeredPadding = Math.max(0, (this.readerViewportWidth - 760) / 2);
    return Math.max(this.readerPageMargin, centeredPadding);
  }

  private readerSettingsPanelHeight(): number {
    return Math.min(520, this.readerViewportHeight * 0.72);
  }

  private readerSettingsPanelTop(): number {
    return Math.max(0, this.readerViewportHeight - this.readerSettingsPanelHeight());
  }

  private estimatedCharactersPerLine(): number {
    const usableWidth = Math.max(180, this.readerViewportWidth - this.readerHorizontalPadding() * 2);
    return Math.max(8, Math.floor(usableWidth / (this.readerTextSize * 1.08)));
  }

  private estimatedPageCapacity(): number {
    const charactersPerLine = this.estimatedCharactersPerLine();
    const usableHeight = Math.max(240, this.readerViewportHeight - this.readerSafeTop() - 66);
    // Keep two full lines unused: one for custom-font metrics and one to lift the last line clear of the bottom edge.
    const lines = Math.max(6, Math.floor(usableHeight / (ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight))) - 2);
    return Math.max(80, charactersPerLine * lines);
  }

  private createPages(chapterIndex: number, captureStarts: boolean): Array<string> {
    const result = new Array<string>();
    const starts = new Array<number>();
    const textStarts = new Array<number>();
    if (chapterIndex < 0 || chapterIndex >= this.chapters.length) {
      result.push('本章暂无正文');
      starts.push(0);
      textStarts.push(0);
      if (captureStarts) {
        this.readerPageParagraphStarts = starts;
        this.readerPageTextStarts = textStarts;
      }
      return result;
    }
    const title=this.chapters[chapterIndex].title
    const full=this.displayTextForChapter(chapterIndex)
    const width=Math.max(80,this.readerViewportWidth-2*this.readerHorizontalPadding())
    const height=Math.max(100,this.readerViewportHeight-this.readerSafeTop()-66)
    const ui=this.getUIContext()
    const measure=(value:string,heading:boolean):number=>{
      try{
        const size=ui.getMeasureUtils().measureTextSize({
          textContent:heading ? value : ReaderTypography.display(value, this.readerIndent, true),fontFamily:this.fontName(),constraintWidth:width+'vp',fontSize:(this.readerTextSize+(heading?3:0))+'fp',
          fontWeight:heading?FontWeight.Bold:FontWeight.Normal,
          lineHeight:(heading?(this.readerTextSize+3)*1.5:ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight))+'vp'
        })
        return ui.px2vp(Number(size.height)) + (heading ? 0 : ReaderTypography.spacing(value,this.readerGap))
      }catch(_){return Math.ceil(value.length/this.estimatedCharactersPerLine())*ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight)}
    }
    let cursor=title.length
    let paragraph=0
    const estimate=this.estimatedPageCapacity()
    do {
      const first=result.length===0
      while(cursor<full.length && full.charAt(cursor)==='\n')cursor++
      if(cursor>=full.length && !first)break
      const room=Math.max(ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight),height-(first?measure(title,true)+44:0))
      let low=cursor
      let high=Math.min(full.length,cursor+estimate*3)
      while(low<high){
        const test=Math.ceil((low+high)/2)
        if(measure(full.slice(cursor,test).trimEnd(),false)<=room)low=test
        else high=test-1
      }
      let end=Math.min(full.length,Math.max(cursor+1,low))
      if(end<full.length && full.charCodeAt(end)>=0xDC00 && full.charCodeAt(end)<=0xDFFF)end+=end-cursor===1?1:-1
      const body=full.slice(cursor,end).trimEnd()
      result.push(first?title+'\n\n'+body:body)
      starts.push(paragraph)
      textStarts.push(first?0:cursor)
      const consumed=full.slice(cursor,end)
      paragraph+=(consumed.match(/\n\n/g)??[]).length
      if(full.charAt(end)==='\n' && !consumed.endsWith('\n\n'))paragraph++
      cursor=end
    }while(cursor<full.length)
    if (captureStarts) {
      this.readerPageParagraphStarts = starts;
      this.readerPageTextStarts = textStarts;
    }
    return result;
  }

  private rebuildReaderPages(targetIndex: number = -1): void {
    const anchor = targetIndex < 0 && this.readerReadMode === 0 ? this.currentPageAbsoluteStart() : -1;
    const pages = this.createPages(this.chapterIndex, true);
    this.readerPages = pages;
    const requested = anchor >= 0 ? this.pageIndexForAbsoluteOffset(anchor) :
      targetIndex >= 0 ? targetIndex : this.readerPageIndex;
    this.readerPageIndex = Math.max(0, Math.min(requested, pages.length - 1));
    this.readerCurrentPageText = pages[this.readerPageIndex];
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentPageIndex = this.readerPageIndex;
    }
  }

  private currentPagedText(): string {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPages.length ?
      this.readerPages[this.readerPageIndex] : '';
  }

  private pagedNoteParagraphIndex(): number {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPageParagraphStarts.length ?
      this.readerPageParagraphStarts[this.readerPageIndex] : 0;
  }

  private paragraphTextController(index: number): TextController {
    const existing = this.paragraphTextControllers.get(index);
    if (existing !== undefined) {
      return existing;
    }
    const controller = new TextController();
    this.paragraphTextControllers.set(index, controller);
    return controller;
  }

  private currentPagedTextController(): TextController {
    const key = `${this.chapterIndex}_${this.readerPageIndex}`;
    const existing = this.pagedTextControllers.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const controller = new TextController();
    this.pagedTextControllers.set(key, controller);
    return controller;
  }

  private displayTextForChapter(index: number): string {
    if (index < 0 || index >= this.chapters.length) {
      return '本章暂无正文';
    }
    let displayText = this.chapters[index].title;
    this.paragraphsForChapter(index).forEach((paragraph: string): void => {
      displayText += `\n\n　　${paragraph}`;
    });
    return displayText;
  }

  private paragraphAbsoluteStart(paragraphIndex: number, requestedChapterIndex: number = -1): number {
    const chapterIndex = requestedChapterIndex < 0 ? this.chapterIndex : requestedChapterIndex;
    const paragraphs = this.paragraphsForChapter(chapterIndex);
    if (paragraphIndex < 0 || paragraphIndex >= paragraphs.length) {
      return 0;
    }
    const displayText = this.displayTextForChapter(chapterIndex);
    let cursor = chapterIndex >= 0 && chapterIndex < this.chapters.length ? this.chapters[chapterIndex].title.length : 0;
    for (let index = 0; index <= paragraphIndex; index++) {
      const displayedParagraph = `　　${paragraphs[index]}`;
      const found = displayText.indexOf(displayedParagraph, cursor);
      if (index === paragraphIndex) {
        return found >= 0 ? found : cursor;
      }
      if (found >= 0) {
        cursor = found + displayedParagraph.length;
      }
    }
    return cursor;
  }

  private paragraphForAbsoluteOffset(offset: number): number {
    const paragraphs = this.paragraphs();
    for (let index = 0; index < paragraphs.length; index++) {
      const start = this.paragraphAbsoluteStart(index);
      const end = start + 2 + paragraphs[index].length;
      if (offset >= start && offset <= end) {
        return index;
      }
    }
    return this.pagedNoteParagraphIndex();
  }

  private currentPageAbsoluteStart(): number {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPageTextStarts.length ?
      this.readerPageTextStarts[this.readerPageIndex] : 0;
  }

  private pageIndexForAbsoluteOffset(offset: number): number {
    for (let index = this.readerPageTextStarts.length - 1; index >= 0; index--) {
      if (offset >= this.readerPageTextStarts[index]) {
        return index;
      }
    }
    return 0;
  }

  private estimatedParagraphScrollOffset(paragraphIndex: number): number {
    const paragraphs = this.paragraphs();
    const safeIndex = Math.max(0, Math.min(paragraphIndex, paragraphs.length - 1));
    const charactersPerLine = this.estimatedCharactersPerLine();
    const lineHeight = ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight);
    let offset = this.readerSafeTop() + (this.readerTextSize + 3) * this.readerLineHeight + 44;
    for (let index = 0; index < safeIndex; index++) {
      offset += Math.max(1, Math.ceil((paragraphs[index].length + this.readerIndent) / charactersPerLine)) * lineHeight + this.readerGap;
    }
    return Math.max(0, offset);
  }

  private updateReaderSelection(text: string, absoluteStart: number, controller: TextController,
    selectionStart: number, selectionEnd: number): void {
    selectionStart = ReaderTypography.offset(text, selectionStart, this.readerIndent, true, this.readerGap <= 0);
    selectionEnd = ReaderTypography.offset(text, selectionEnd, this.readerIndent, true, this.readerGap <= 0);
    if (selectionStart < 0 || selectionEnd <= selectionStart || selectionStart >= text.length) {
      return;
    }
    const safeEnd = Math.min(text.length, selectionEnd);
    this.readerSelectionStart = absoluteStart + selectionStart;
    this.readerSelectionEnd = absoluteStart + safeEnd;
    this.readerSelectionParagraphIndex = this.paragraphForAbsoluteOffset(this.readerSelectionStart);
    this.activeSelectionController = controller;
  }

  private noteTextRange(note: NoteRecord): ReaderTextRange | undefined {
    if (note.textStartOffset >= 0 && note.textEndOffset > note.textStartOffset) {
      return new ReaderTextRange(note.textStartOffset, note.textEndOffset, note.color);
    }
    if (note.paragraphIndex < 0 || note.paragraphIndex >= this.paragraphsForChapter(note.chapterIndex).length ||
      note.selectedText.length === 0) {
      return undefined;
    }
    const paragraph = `　　${this.paragraphsForChapter(note.chapterIndex)[note.paragraphIndex]}`;
    const localStart = paragraph.indexOf(note.selectedText);
    if (localStart < 0) {
      return undefined;
    }
    const start = this.paragraphAbsoluteStart(note.paragraphIndex, note.chapterIndex) + localStart;
    return new ReaderTextRange(start, start + note.selectedText.length, note.color);
  }

  private markRanges(chapterIndex: number): Array<ReaderTextRange> {
    const ranges = new Array<ReaderTextRange>();
    this.snapshot.notes.forEach((note: NoteRecord): void => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== chapterIndex || note.noteText.trim().length > 0) {
        return;
      }
      const range = this.noteTextRange(note);
      if (range !== undefined) {
        ranges.push(range);
      }
    });
    return ranges;
  }

  private readerTextSegments(text: string, absoluteStart: number, chapterIndex: number): Array<ReaderTextSegment> {
    const result = new Array<ReaderTextSegment>();
    if (text.length === 0) {
      return result;
    }
    const formatted = ReaderTypography.display(text, this.readerIndent,this.readerGap <= 0);
    const absoluteEnd = absoluteStart + text.length;
    const ranges = this.markRanges(chapterIndex).filter((range: ReaderTextRange): boolean =>
      range.end > absoluteStart && range.start < absoluteEnd);
    if (ranges.length === 0) {
      result.push(new ReaderTextSegment(formatted));
      return result;
    }
    const boundaries = new Array<number>();
    boundaries.push(0);
    boundaries.push(text.length);
    ranges.forEach((range: ReaderTextRange): void => {
      boundaries.push(Math.max(0, range.start - absoluteStart));
      boundaries.push(Math.min(text.length, range.end - absoluteStart));
    });
    boundaries.sort((left: number, right: number): number => left - right);
    let previous = -1;
    const uniqueBoundaries = new Array<number>();
    boundaries.forEach((value: number): void => {
      if (value !== previous) {
        uniqueBoundaries.push(value);
        previous = value;
      }
    });
    let segmentIndex = 0;
    while (segmentIndex < uniqueBoundaries.length - 1) {
      const localStart = uniqueBoundaries[segmentIndex];
      const localEnd = uniqueBoundaries[segmentIndex + 1];
      if (localEnd <= localStart) {
        segmentIndex++;
        continue;
      }
      const absoluteMid = absoluteStart + localStart;
      const active = ranges.find((range: ReaderTextRange): boolean =>
        absoluteMid >= range.start && absoluteMid < range.end);
      const from = ReaderTypography.offset(text, localStart, this.readerIndent, false, this.readerGap <= 0);
      const to = ReaderTypography.offset(text, localEnd, this.readerIndent, false, this.readerGap <= 0);
      result.push(new ReaderTextSegment(formatted.substring(from, to), active !== undefined,
        active === undefined ? '#DDAA43' : active.color));
      segmentIndex++;
    }
    return result;
  }

  private readerSelectionHasMark(): boolean {
    if (this.readerSelectionStart < 0 || this.readerSelectionEnd <= this.readerSelectionStart) {
      return false;
    }
    return this.markRanges(this.chapterIndex).some((range: ReaderTextRange): boolean =>
      range.end > this.readerSelectionStart && range.start < this.readerSelectionEnd);
  }

  private selectedReaderText(): string {
    const displayText = this.displayTextForChapter(this.chapterIndex);
    const start = Math.max(0, Math.min(displayText.length, this.readerSelectionStart));
    const end = Math.max(start, Math.min(displayText.length, this.readerSelectionEnd));
    return displayText.substring(start, end);
  }

  private showReaderSelectionMenu(): void {
    this.readerSelectionMenuVisible = true;
    this.readerSelectionColorVisible = false;
    if (this.readerControlsVisible) {
      this.readerControlsVisible = false;
      this.getUIContext().animateTo({ duration: 150, curve: Curve.EaseIn }, (): void => {
        this.readerControlsProgress = 0;
      });
    }
  }

  private hideReaderSelectionMenu(): void {
    this.readerSelectionMenuVisible = false;
    this.readerSelectionColorVisible = false;
  }

  private closeReaderSelection(): void {
    if (this.activeSelectionController !== undefined) {
      this.activeSelectionController.closeSelectionMenu();
    }
    this.readerSelectionStart = -1;
    this.readerSelectionEnd = -1;
    this.readerSelectionParagraphIndex = -1;
    this.readerSelectionMenuVisible = false;
    this.readerSelectionColorVisible = false;
    this.activeSelectionController = undefined;
  }

  private saveReaderMark(color: string): void {
    const selectedText = this.selectedReaderText().trim();
    if (this.readerSelectionStart < 0 || this.readerSelectionEnd <= this.readerSelectionStart ||
      selectedText.length === 0) {
      return;
    }
    const note = new NoteRecord();
    note.id = `${Date.now()}_mark`;
    note.bookId = this.currentBookId;
    note.chapterIndex = this.chapterIndex;
    note.paragraphIndex = this.readerSelectionParagraphIndex;
    note.selectedText = selectedText;
    note.noteText = '';
    note.color = color;
    note.textStartOffset = this.readerSelectionStart;
    note.textEndOffset = this.readerSelectionEnd;
    note.createdAt = Date.now();
    note.updatedAt = note.createdAt;
    this.snapshot.notes.push(note);
    if (!this.saveAndRefresh()) return;
    this.closeReaderSelection();
    this.getUIContext().getPromptAction().showToast({ message: '已添加标记' });
  }

  private deleteReaderMarks(): void {
    const removed = this.snapshot.notes.filter((note: NoteRecord): boolean => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== this.chapterIndex ||
        note.noteText.trim().length > 0) return false;
      const range = this.noteTextRange(note);
      return range !== undefined && range.end > this.readerSelectionStart && range.start < this.readerSelectionEnd;
    });
    removed.forEach((note: NoteRecord): void => this.recordSyncDeletion('note', note.syncId));
    this.snapshot.notes = this.snapshot.notes.filter((note: NoteRecord): boolean => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== this.chapterIndex ||
        note.noteText.trim().length > 0) {
        return true;
      }
      const range = this.noteTextRange(note);
      return range === undefined || range.end <= this.readerSelectionStart || range.start >= this.readerSelectionEnd;
    });
    if (!this.saveAndRefresh()) return;
    this.closeReaderSelection();
    this.getUIContext().getPromptAction().showToast({ message: '已删除标记' });
  }

  private async copyReaderSelection(): Promise<void> {
    const text = this.selectedReaderText();
    if (text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({ message: '已复制选中文本' });
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: `复制失败：${ErrorText.from(error as BusinessError)}` });
    }
    this.closeReaderSelection();
  }

  private commentReaderSelection(): void {
    const paragraphIndex = this.readerSelectionParagraphIndex;
    const selectionStart = this.readerSelectionStart;
    const selectionEnd = this.readerSelectionEnd;
    const selectedText = this.selectedReaderText().trim();
    this.closeReaderSelection();
    const paragraphs = this.paragraphs();
    if (paragraphIndex >= 0 && paragraphIndex < paragraphs.length) {
      this.openNoteEditor(paragraphIndex, undefined, selectionStart, selectionEnd,
        selectedText.length > 0 ? selectedText : paragraphs[paragraphIndex]);
    }
  }

  private preparePageTarget(direction: number): boolean {
    let targetChapter = this.chapterIndex;
    let targetIndex = this.readerPageIndex + (direction < 0 ? 1 : -1);
    let targetPages = this.readerPages;
    if (targetIndex >= targetPages.length && direction < 0) {
      targetChapter++;
      if (targetChapter >= this.chapters.length) {
        this.showPendingChapter();
        return false;
      }
      targetPages = this.createPages(targetChapter, false);
      targetIndex = 0;
    } else if (targetIndex < 0 && direction > 0) {
      targetChapter--;
      if (targetChapter < 0) {
        return false;
      }
      targetPages = this.createPages(targetChapter, false);
      targetIndex = targetPages.length - 1;
    }
    if (targetIndex < 0 || targetIndex >= targetPages.length) {
      return false;
    }
    this.pageDragActive = true;
    this.pageDragDirection = direction;
    this.pageDragTargetChapter = targetChapter;
    this.pageDragTargetIndex = targetIndex;
    this.pageDragTargetText = targetPages[targetIndex];
    if (this.readerControlsVisible) {
      this.readerControlsVisible = false;
      this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseOut }, () => this.readerControlsProgress = 0);
    }
    return true;
  }

  private turnPageByTap(direction: number): void {
    if (this.pageDragActive || this.pageDragAnimating || !this.preparePageTarget(direction)) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    this.pageDragDx = 0;
    this.pageDragAnimating = true;
    const animationToken = ++this.pageDragAnimationToken;
    this.tapTurn = true;
    this.getUIContext().animateTo({
      duration: this.curl ? 260 : 280,
      curve: this.curl ? curves.cubicBezierCurve(0.25,0,0.12,1) : curves.cubicBezierCurve(0.22,0,0,1),
      onFinish: () => { if (animationToken === this.pageDragAnimationToken) this.commitPageDrag(); }
    }, () => { this.pageDragDx = direction < 0 ? -width : width; });
  }

  private handlePagedTap(localX: number): void {
    if (this.pageDragActive || this.pageDragAnimating) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    if (localX < width / 3) {
      this.turnPageByTap(1);
    } else if (localX > width * 2 / 3) {
      this.turnPageByTap(-1);
    } else {
      this.toggleReaderControls();
    }
  }

  private updatePageDrag(dx: number): void {
    if (this.pageDragAnimating || this.readerReadMode !== 0) {
      return;
    }
    if (!this.pageDragActive) {
      if (Math.abs(dx) < 10) {
        return;
      }
      if (!this.preparePageTarget(dx < 0 ? -1 : 1)) {
        return;
      }
    }
    const width = Math.max(1, this.readerViewportWidth);
    this.pageDragDx = this.pageDragDirection < 0 ? Math.max(-width, Math.min(0, dx)) :
      Math.min(width, Math.max(0, dx));
  }

  private pageTouchX(event: TouchEvent): number {
    if (event.touches.length > 0) {
      return event.touches[0].x;
    }
    if (event.changedTouches.length > 0) {
      return event.changedTouches[0].x;
    }
    return this.pageTouchCurrentX;
  }

  private pageTouchY(event: TouchEvent): number {
    if (event.touches.length > 0) {
      return event.touches[0].y;
    }
    if (event.changedTouches.length > 0) {
      return event.changedTouches[0].y;
    }
    return this.pageTouchStartY;
  }

  private handlePagedTouch(event: TouchEvent): void {
    const x = this.pageTouchX(event);
    const y = this.pageTouchY(event);
    if (event.type === TouchType.Down) {
      if (this.pageDragAnimating || this.readerSelectionMenuVisible || this.readerSelectionStart >= 0) {
        return;
      }
      this.pageTouchTracking = true;
      this.pageTouchMoved = false;
      this.pageTouchStartX = x;
      this.pageTouchStartY = y;
      this.pageTouchCurrentX = x;
      this.pageTouchStartedAt = Date.now();
      return;
    }
    if (!this.pageTouchTracking) {
      return;
    }
    this.pageTouchCurrentX = x;
    if (event.type === TouchType.Move) {
      if (this.readerSelectionMenuVisible || this.readerSelectionStart >= 0) {
        this.pageTouchTracking = false;
        this.finishPageDrag(false);
        return;
      }
      const dx = x - this.pageTouchStartX;
      const dy = y - this.pageTouchStartY;
      if (!this.pageTouchMoved) {
        if (Math.abs(dx) < 10) {
          return;
        }
        if (Math.abs(dx) < Math.abs(dy)*1.15) {
          this.pageTouchTracking = false;
          return;
        }
        this.pageTouchMoved = true;
      }
      this.updatePageDrag(dx);
      return;
    }
    if (event.type === TouchType.Up) {
      const heldFor = Date.now() - this.pageTouchStartedAt;
      const moved = this.pageTouchMoved;
      this.pageTouchTracking = false;
      this.pageTouchMoved = false;
      if (this.pageDragActive) {
        this.finishPageDrag(true);
        return;
      }
      if (!moved && heldFor < 450) {
        this.handlePagedTap(x);
      }
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.pageTouchTracking = false;
      this.pageTouchMoved = false;
      this.finishPageDrag(false);
    }
  }

  private finishPageDrag(canComplete: boolean): void {
    if (!this.pageDragActive || this.pageDragAnimating) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    const complete = canComplete && Math.abs(this.pageDragDx) >= width / 10;
    this.pageDragAnimating = true;
    const animationToken = ++this.pageDragAnimationToken;
    this.getUIContext().animateTo({
      duration: complete ? 180 : 160, curve: curves.cubicBezierCurve(0.22,0,0,1),
      onFinish: () => {
        if (animationToken !== this.pageDragAnimationToken) return;
        if (complete) this.commitPageDrag();
        else this.resetPageDrag();
      }
    }, () => { this.pageDragDx = complete ? (this.pageDragDirection < 0 ? -width : width) : 0; });
  }

  private commitPageDrag(): void {
    const targetChapter = this.pageDragTargetChapter;
    const targetIndex = this.pageDragTargetIndex;
    this.chapterIndex = targetChapter;
    this.readerPageIndex = targetIndex;
    this.rebuildReaderPages(targetIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = 0;
      book.updatedAt = Date.now();
    }
    this.persistProgress();
    this.resetPageDrag();
  }

  private resetPageDrag(): void {
    this.pageDragAnimationToken++;
    this.pageDragActive = false;
    this.pageDragAnimating = false;
    this.tapTurn = false;
    this.pageDragDx = 0;
    this.pageDragDirection = 0;
    this.pageDragTargetIndex = -1;
    this.pageDragTargetChapter = -1;
    this.pageDragTargetText = '';
  }

  private pageDragTargetX(): number {
    const width = Math.max(1, this.readerViewportWidth);
    return this.pageDragDirection < 0 ? width + this.pageDragDx : -width + this.pageDragDx;
  }

  private pageDragProgress(): number {
    return Math.min(1, Math.abs(this.pageDragDx) / Math.max(1, this.readerViewportWidth));
  }

  private pageLayerText(target: boolean): string {
    return target ? this.pageDragTargetText : this.readerCurrentPageText;
  }

  private pageLayerChapter(target: boolean): number {
    return target ? this.pageDragTargetChapter : this.chapterIndex;
  }

  private pageLayerIndex(target: boolean): number {
    return target ? this.pageDragTargetIndex : this.readerPageIndex;
  }

  private pageLayerTranslation(target: boolean): number {
    if(this.curl && this.pageDragActive) return 0
    return target ? this.pageDragTargetX() : this.pageDragDx;
  }

  private pageLayerOpacity(target: boolean): number {
    const progress = this.pageDragProgress();
    if (this.curl) return target ? progress : 1 - 0.82*progress;
    if (this.tapTurn) return target ? 0.58 + progress * 0.42 : 1 - progress * 0.65;
    if (!target && this.pageDragAnimating && progress === 1) return 0.35;
    return target ? 0.72 + progress * 0.28 : 1 - progress * 0.22;
  }

  private persistProgress(): void {
    if (this.lesson) return;
    const book = this.currentBook();
    if (book === undefined) {
      return;
    }
    book.currentChapterIndex = this.chapterIndex;
    book.currentPageIndex = this.readerPageIndex;
    if (ShelfService.comic(book)) book.comicOptions = ComicDisplay.options(this.comicOptions);
    this.capturePosition(book);
    book.lastReadAt = Date.now();
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    this.recordReadingElapsed();
    this.saveView();
  }

  private recordReadingElapsed(): void {
    if (this.lesson || this.readerSessionStartedAt <= 0) {
      return;
    }
    const now = Date.now();
    ShelfService.elapsed(this.snapshot, this.readerSessionStartedAt, now);
    this.readerSessionStartedAt = now;
  }

  private localDateKey(time: number): string {
    const date = new Date(time);
    const month = `${date.getMonth() + 1}`.padStart(2, '0');
    const day = `${date.getDate()}`.padStart(2, '0');
    return `${date.getFullYear()}-${month}-${day}`;
  }

  private todayReadingMillis(): number {
    const key = this.localDateKey(Date.now());
    let total = 0;
    this.snapshot.dailyReading.forEach((item: DailyReadingRecord): void => {
      if (item.date === key) total += item.readingMillis;
    });
    return total;
  }

  private totalReadingMillis(): number {
    let total = 0;
    this.snapshot.dailyReading.forEach((item: DailyReadingRecord) => total += item.readingMillis);
    return total;
  }

  private readingStreak(): number {
    let streak = 0;
    const cursor = new Date();
    for (let offset = 0; offset < 365; offset++) {
      const key = this.localDateKey(cursor.getTime());
      const active = this.snapshot.dailyReading.some((item: DailyReadingRecord) => item.date === key &&
        item.readingMillis > 0);
      if (!active) {
        if (offset === 0) {
          cursor.setDate(cursor.getDate() - 1);
          continue;
        }
        break;
      }
      streak++;
      cursor.setDate(cursor.getDate() - 1);
    }
    return streak;
  }

  private formatMinutes(millis: number): string {
    return ReadingDuration.summary(millis);
  }

  private recentReadingDays(): Array<DailyReadingRecord> {
    const result = new Array<DailyReadingRecord>();
    const cursor = new Date();
    cursor.setDate(cursor.getDate() - 6);
    for (let index = 0; index < 7; index++) {
      const key = this.localDateKey(cursor.getTime());
      let readingMillis = 0;
      this.snapshot.dailyReading.forEach((item: DailyReadingRecord): void => {
        if (item.date === key) readingMillis += item.readingMillis;
      });
      result.push(new DailyReadingRecord(key.substring(5), readingMillis));
      cursor.setDate(cursor.getDate() + 1);
    }
    return result;
  }

  private customCategories(): Array<string> {
    const categories = new Array<string>();
    ShelfService.items(this.snapshot, this.comics).forEach((book: BookRecord) => {
      const category = book.category.trim().length === 0 ? '未分类' : book.category.trim();
      if (categories.indexOf(category) < 0) {
        categories.push(category);
      }
    });
    categories.sort();
    return categories;
  }

  private saveSelectedBookDetails(): void {
    const book = this.selectedBook();
    const title = this.bookTitleDraft.trim();
    const category = this.bookCategoryDraft.trim().length === 0 ? '未分类' : this.bookCategoryDraft.trim();
    if (book === undefined || title.length === 0) {
      return;
    }
    if (title.length > 80 || category.length > 20) {
      this.getUIContext().getPromptAction().showToast({ message: '书名最多 80 字，分类最多 20 字' });
      return;
    }
    if (category === '全部' || category === '正在阅读' || category === '已读完') {
      this.getUIContext().getPromptAction().showToast({ message: '该分类名为系统筛选项，请更换名称' });
      return;
    }
    book.title = title;
    book.category = category;
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    this.saveView();
    this.reloadLibrary();
    this.closeUtility();
  }

  private toggleFinished(book: BookRecord): void {
    if (!book.finishedAt && !ReaderNotes.complete(book)) {
      this.getUIContext().getPromptAction().showToast({message:'请在下载完成后标记读完'});
      return;
    }
    book.finishedAt = book.finishedAt > 0 ? 0 : Date.now();
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    this.saveView();
    this.reloadLibrary();
  }

  private async exportBackup(): Promise<void> {
    try {
      const summary = await BackupService.exportBackup(this.context(),LibraryStore.load(this.context()));
      this.getUIContext().getPromptAction().showToast({ message: summary });
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        this.getUIContext().getPromptAction().showToast({ message: `备份失败：${message}` });
      }
    }
  }

  private async restoreBackup(): Promise<void> {
    try {
      const plan = await BackupService.preview(this.context());
      if (plan.android) {
        InkDialog.show(this.getUIContext(),{title:'备份预览 · 仅含书架信息',message:plan.summary(),
          primaryButton:{value:'关闭',action:()=>{}},
          secondaryButton:{value:'打开 WebDAV',action:()=>this.openUtility('webdav')}});
        return;
      }
      InkDialog.show(this.getUIContext(),{
        title: '恢复前确认',
        message: plan.summary() + ' 恢复前会保留当前书库。仅能替换标识一致的书籍。',
        buttons: [
          { value: '跳过冲突', action: (): void => this.confirmRestore(plan, 'skip') },
          { value: '保留两本', action: (): void => this.confirmRestore(plan, 'copy') },
          { value: '指定替换', action: (): void => this.confirmRestore(plan, 'replace') }
        ]
      });
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        this.getUIContext().getPromptAction().showToast({ message: `恢复失败：${message}` });
      }
    }
  }

  private confirmRestore(plan: BackupPreview, mode: string): void {
    const apply = (settings: boolean): void => {
      try {
        const count = BackupService.restore(this.context(), plan, mode, settings);
        this.reloadLibrary();
        this.getUIContext().getPromptAction().showToast({ message: '已恢复 ' + count + ' 本书' });
      } catch (error) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(error as BusinessError) }); }
    };
    InkDialog.show(this.getUIContext(),{
      title: mode === 'replace' ? '确认替换匹配的书籍' : '选择恢复范围',
      message: '是否同时恢复备份中的排版、昵称和阅读时长？选择同时恢复会覆盖本机对应设置与统计。',
      buttons: [{ value: '取消', action: (): void => {} },
        { value: '仅书籍及批注', action: (): void => apply(false) },
        { value: '同时恢复', action: (): void => apply(true) }]
    });
  }

  private recovery(): void {
    const names = LibraryStore.history(this.context());
    if (!names.length) {
      this.getUIContext().getPromptAction().showToast({ message: '尚无恢复点' });
      return;
    }
    this.getUIContext().showTextPickerDialog({
      range: names.map((n: string): string => new Date(Number(n.split('-')[0])).toLocaleString() + ' · ' +
        (n.includes('-sync-') ? '同步前' : n.includes('-remove-') ? '删除前' : n.includes('-undo-') ? '撤销前' : '变更前')),
      selected: 0,
      onAccept: (v: TextPickerResult): void => {
        const name = names[v.index as number];
        InkDialog.show(this.getUIContext(),{
          title: '恢复到此时的本机书库？',
          message: '会先保留当前状态。不会修改云端，请核对书库后再手动同步。',
          primaryButton: { value: '取消', action: (): void => {} },
          secondaryButton: { value: '恢复', action: (): void => {
            try {
              if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先暂停下载');
              LibraryStore.recover(this.context(), name);
              this.reloadLibrary();
            } catch (error) { this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(error as BusinessError) }); }
          } }
        });
      }
    });
  }

  // A scroller can detach before the background callback, or never attach
  // at all for manga and paged text. Absence of a layout is not position zero.
  private scrollY(): number | undefined {
    if (this.page !== 'reader' || this.readerReadMode !== 1 || this.isComicBook()) return undefined;
    try {
      const y = this.readerScroller.currentOffset()?.yOffset;
      return typeof y === 'number' && Number.isFinite(y) ? y : undefined;
    } catch (_) { return undefined; }
  }

  private updateScrollOffset(): void {
    const book = this.currentBook();
    const y = this.scrollY();
    if (book && y !== undefined) book.scrollOffset = Math.max(0,y);
  }

  private moveTextTo(y: number): void {
    if (!Number.isFinite(y) || this.scrollY() === undefined) return;
    try { this.readerScroller.scrollTo({xOffset:0,yOffset:Math.max(0,y)}); }
    catch (_) { /* The reader was detached during a navigation transition. */ }
  }

  private closeReader(splitId: string = ''): void {
    if (this.readerReadMode === 1 && !this.isComicBook()) this.updateScrollOffset();
    this.persistProgress();
    this.readerSessionStartedAt = 0;
    this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseIn }, () => this.readerProgress = 0);
    setTimeout(() => {
      this.page = 'shelf';
      this.currentBookId = '';
      this.chapters = [];
      this.reloadLibrary();
      if (splitId) {
        this.selectedBookId = splitId;
        const item = this.selectedBook();
        if (item) {
          this.splitKeyword = item.splitKeyword ?? '';
          this.splitMode = item.splitMode ?? 0;
          this.openUtility('split');
          return;
        }
      }
      this.scheduleCloud();
    }, 185);
  }

  private advanceScroll(deltaY: number = 1): void {
    if (this.advancing || this.pendingScrollToBottom || Date.now() < this.scrollRetreatCooldownUntil ||
      this.page !== 'reader' || this.readerReadMode !== 1 || this.showCatalog || this.showSettings ||
      this.noteEditorVisible || this.readerSelectionStart >= 0) {
      return;
    }
    const offset = this.scrollY();
    if (offset === undefined) return;
    if (!ScrollChapterLogic.shouldAdvance(offset, this.nextBoundary, deltaY, this.chapterIndex, this.chapters.length)) {
      return;
    }
    const remaining = offset - this.nextBoundary;
    this.advancing = true;
    this.nextBoundary = 0;
    this.changeChapter(this.chapterIndex + 1);
    const id = this.currentBookId;
    const chapter = this.chapterIndex;
    setTimeout((): void => {
      if (this.page === 'reader' && this.readerReadMode === 1 && this.currentBookId === id && this.chapterIndex === chapter) {
        this.moveTextTo(remaining);
        this.lastScrollY = remaining;
        this.updateScrollOffset();
        this.persistProgress();
      }
      this.advancing = false;
    }, 25);
  }

  private retreatScroll(): void {
    if (this.advancing || this.pendingScrollToBottom || Date.now() < this.scrollRetreatCooldownUntil ||
      this.page !== 'reader' || this.readerReadMode !== 1 || this.showCatalog || this.showSettings ||
      this.noteEditorVisible || this.readerSelectionStart >= 0 || this.chapterIndex <= 0) {
      return;
    }
    this.advancing = true;
    this.pendingScrollToBottom = true;
    this.scrollPullTracking = false;
    this.scrollRetreatCooldownUntil = Date.now() + 450;
    this.nextBoundary = 0;
    this.changeChapter(this.chapterIndex - 1);
    const id = this.currentBookId;
    const targetChapter = this.chapterIndex;
    setTimeout((): void => {
      if (this.pendingScrollToBottom && this.page === 'reader' && this.readerReadMode === 1 &&
        this.currentBookId === id && this.chapterIndex === targetChapter) {
        this.finishRetreatScroll();
      } else if (this.pendingScrollToBottom) {
        this.pendingScrollToBottom = false;
        this.advancing = false;
      }
    }, 220);
  }

  private finishRetreatScroll(): void {
    if (!this.pendingScrollToBottom) {
      return;
    }
    this.pendingScrollToBottom = false;
    const targetY = ScrollChapterLogic.retreatTargetOffset(this.nextBoundary, this.readerViewportHeight);
    this.moveTextTo(targetY);
    this.lastScrollY = targetY;
    this.updateScrollOffset();
    this.persistProgress();
    setTimeout((): void => {
      this.advancing = false;
    }, 120);
  }

  private handleScrollTouch(event: TouchEvent): void {
    if (this.page !== 'reader' || this.readerReadMode !== 1 || this.chapterIndex <= 0 ||
      this.showCatalog || this.showSettings || this.noteEditorVisible || this.readerSelectionStart >= 0) {
      this.scrollPullTracking = false;
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const y = event.touches[0].y;
    if (event.type === TouchType.Down) {
      const currentY = this.scrollY();
      if (currentY === undefined) return;
      this.scrollPullStartOffset = currentY;
      this.scrollPullStartY = y;
      this.scrollPullTracking = currentY <= 2;
    } else if (event.type === TouchType.Move && this.scrollPullTracking) {
      const pullDistance = y - this.scrollPullStartY;
      if (ScrollChapterLogic.shouldRetreatByPull(this.scrollPullStartOffset, pullDistance, this.chapterIndex)) {
        this.scrollPullTracking = false;
        this.retreatScroll();
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.scrollPullTracking = false;
    }
  }

  private changeChapter(index: number): void {
    if(index===this.chapterIndex && this.showCatalog){this.closeCatalog();return}
    if (index >= this.chapters.length) this.showPendingChapter();
    if (index < 0 || index >= this.chapters.length || index === this.chapterIndex) {
      return;
    }
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = index;
      book.scrollOffset = 0;
      book.updatedAt = Date.now();
      book.syncUpdatedAt = book.updatedAt;
    }
    this.nextBoundary=0
    this.visibleParagraphs.clear();
    if (book) book.position = undefined;
    this.chapterIndex = index;
    this.closeReaderSelection();
    this.readerPageIndex = 0;
    this.rebuildReaderPages(0);
    if (this.showCatalog) {
      this.closeCatalog();
    }
    this.moveTextTo(0);
    this.persistProgress();
  }

  private removeBook(book: BookRecord): void {
    InkDialog.show(this.getUIContext(),{
      title: '移除书籍',
      message: `确定从书架移除《${book.title}》吗？进度和笔记将随书移入本机恢复区。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.ui_text_error'),
        action: () => {
          try {
          this.recordSyncDeletion('book', book.syncId);
          this.snapshot.books = this.snapshot.books.filter((item: BookRecord) => item.id !== book.id);
          this.snapshot.bookmarks = this.snapshot.bookmarks.filter((item: BookmarkRecord) => item.bookId !== book.id);
          this.snapshot.notes = this.snapshot.notes.filter((item: NoteRecord) => item.bookId !== book.id);
          LibraryStore.commit(this.context(), this.snapshot, 'remove');
          this.applySection();
          } catch (error) {
            this.reloadLibrary();
            this.getUIContext().getPromptAction().showToast({ message: ErrorText.from(error as BusinessError) });
          }
        }
      }
    });
  }

  private togglePin(book: BookRecord): void {
    book.pinnedAt = book.pinnedAt > 0 ? 0 : Date.now();
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    this.saveView();
    this.applySection();
  }

  private chapterProgress(book: BookRecord): number {
    if (book.totalChapters <= 0) {
      return 0;
    }
    if (book.finishedAt > 0) {
      return 100;
    }
    return Math.min(99, Math.round(Math.max(0,book.currentChapterIndex) * 100 / book.totalChapters));
  }

  private notesAt(paragraphIndex: number): Array<NoteRecord> {
    return this.snapshot.notes.filter((note: NoteRecord) => note.bookId === this.currentBookId &&
      note.chapterIndex === this.chapterIndex && note.paragraphIndex === paragraphIndex && note.noteText.trim().length > 0);
  }

  private openNoteEditor(paragraphIndex: number, existing: NoteRecord | undefined = undefined,
    selectionStart: number = -1, selectionEnd: number = -1, selectedText: string = ''): void {
    this.replyId = '';
    this.noteParagraphIndex = paragraphIndex;
    this.editingNoteId = existing === undefined ? '' : existing.id;
    this.noteDraft = existing === undefined ? '' : ReaderNotes.body(existing.noteText);
    this.noteSelectionStart = existing === undefined ? selectionStart : existing.textStartOffset;
    this.noteSelectionEnd = existing === undefined ? selectionEnd : existing.textEndOffset;
    this.noteSelectedText = existing === undefined ? selectedText : existing.selectedText;
    this.noteAnimationToken++;
    this.noteEditorVisible = true;
    this.noteProgress = 0;
    this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut }, () => this.noteProgress = 1);
  }

  private closeNoteEditor(): void {
    const token = ++this.noteAnimationToken;
    this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseOut, onFinish: () => {
      if (this.noteAnimationToken === token) this.noteEditorVisible = false;
    } }, () => this.noteProgress = 0);
  }

  private saveNote(): void {
    const content = this.noteDraft.trim();
    if (content.length === 0 || this.noteParagraphIndex < 0) {
      return;
    }
    const existing = this.snapshot.notes.find((note: NoteRecord) => note.id === this.editingNoteId);
    if (existing !== undefined) {
      existing.noteText = ReaderNotes.encode(ReaderNotes.parent(existing.noteText),content);
      existing.paragraphIndex = this.noteParagraphIndex;
      existing.updatedAt = Date.now();
    } else {
      const paragraphs = this.paragraphs();
      const note = new NoteRecord();
      note.id = LibraryStore.unique('note');
      note.bookId = this.currentBookId;
      note.chapterIndex = this.chapterIndex;
      note.paragraphIndex = this.noteParagraphIndex;
      note.selectedText = this.noteSelectedText.length > 0 ? this.noteSelectedText : paragraphs[this.noteParagraphIndex];
      const parent = this.notesAt(this.noteParagraphIndex).find((t):boolean => t.id === this.replyId);
      if (this.replyId && !parent) {
        this.getUIContext().getPromptAction().showToast({message:'原评论已变化，请重新打开'});
        return;
      }
      if (parent && !parent.syncId) parent.syncId = LibraryStore.unique('note');
      note.replyTo = parent?.syncId;
      note.noteText = ReaderNotes.encode(parent ? ReaderNotes.number(parent) : '',content);
      note.textStartOffset = this.noteSelectionStart;
      note.textEndOffset = this.noteSelectionEnd;
      note.createdAt = Date.now();
      note.updatedAt = note.createdAt;
      this.snapshot.notes.push(note);
    }
    if (!this.saveAndRefresh()) return;
    this.closeNoteEditor();
    this.noteDraft = '';
  }

  private deleteEditingNote(): void {
    if (this.editingNoteId.length === 0) {
      this.closeNoteEditor();
      return;
    }
    const removed = this.snapshot.notes.find((note: NoteRecord): boolean => note.id === this.editingNoteId);
    if (removed !== undefined) {
      this.recordSyncDeletion('note', removed.syncId);
    }
    this.snapshot.notes = this.snapshot.notes.filter((note: NoteRecord) => note.id !== this.editingNoteId);
    if (!this.saveAndRefresh()) return;
    this.closeNoteEditor();
  }

  private isCurrentBookmarked(): boolean {
    const book = this.currentBook();
    return this.snapshot.bookmarks.some((bookmark: BookmarkRecord): boolean => {
      if (bookmark.bookId !== this.currentBookId || bookmark.chapterIndex !== this.chapterIndex) return false;
      return this.readerReadMode === 0 ? bookmark.pageIndex === this.readerPageIndex :
        book !== undefined && Math.abs(bookmark.scrollOffset - book.scrollOffset) < 80;
    });
  }

  private toggleBookmark(): void {
    const book = this.currentBook();
    const existing = this.snapshot.bookmarks.find((bookmark: BookmarkRecord): boolean => {
      if (bookmark.bookId !== this.currentBookId || bookmark.chapterIndex !== this.chapterIndex) return false;
      return this.readerReadMode === 0 ? bookmark.pageIndex === this.readerPageIndex :
        book !== undefined && Math.abs(bookmark.scrollOffset - book.scrollOffset) < 80;
    });
    if (existing !== undefined) {
      this.recordSyncDeletion('bookmark', existing.syncId);
      this.snapshot.bookmarks = this.snapshot.bookmarks.filter((bookmark: BookmarkRecord) => bookmark.id !== existing.id);
    } else {
      const bookmark = new BookmarkRecord();
      bookmark.id = `${Date.now()}_${this.chapterIndex}`;
      bookmark.bookId = this.currentBookId;
      bookmark.chapterIndex = this.chapterIndex;
      bookmark.pageIndex = this.readerPageIndex;
      bookmark.chapterTitle = this.currentChapter().title;
      const summarySource = this.readerReadMode === 0 ? this.currentPagedText() : this.currentChapter().content;
      bookmark.summary = summarySource.substring(0, Math.min(80, summarySource.length)).trim();
      bookmark.createdAt = Date.now();
      bookmark.updatedAt = bookmark.createdAt;
      bookmark.scrollOffset = book === undefined ? 0 : book.scrollOffset;
      this.snapshot.bookmarks.push(bookmark);
    }
    if (!this.saveAndRefresh()) return;
  }

  private saveSettings(): void {
    this.snapshot.settings.textSize = this.readerTextSize;
    this.snapshot.settings.fontMode = this.readerFont;
    this.snapshot.settings.paragraphGap = this.readerGap;
    this.snapshot.settings.lineHeight = this.readerLineHeight;
    this.snapshot.settings.themeMode = this.readerThemeMode;
    this.snapshot.settings.firstLineIndent = this.readerIndent;
    this.snapshot.settings.pageMargin = this.readerPageMargin;
    this.snapshot.settings.readMode = this.readerReadMode;
    this.snapshot.settingsUpdatedAt = Date.now();
    if (!this.saveAndRefresh()) return;
  }

  private recordSyncDeletion(type: string, syncId: string): void {
    if (syncId === undefined || syncId.length === 0 || syncId.startsWith('private-')) {
      return;
    }
    const account = CloudIdentity.deletionAccount();
    const existing = this.snapshot.syncTombstones.find((item: SyncTombstoneRecord): boolean =>
      (item.account ?? '') === account && item.type === type && item.syncId === syncId);
    if (existing !== undefined) {
      existing.deletedAt = Date.now();
      return;
    }
    const tombstone = new SyncTombstoneRecord();
    tombstone.account = account;
    tombstone.type = type;
    tombstone.syncId = syncId;
    tombstone.deletedAt = Date.now();
    this.snapshot.syncTombstones.push(tombstone);
  }

  private settings(): ReaderSettings {
    return this.snapshot.settings;
  }

  private readerBackground(): string {
    return AppTheme.readerBackground(this.readerFollowSystem ? 0 : this.readerThemeMode, this.readerFollowSystem && this.systemDarkMode);
  }

  private readerTextColor(): string {
    return AppTheme.readerTextColor(this.readerFollowSystem ? 0 : this.readerThemeMode, this.readerFollowSystem && this.systemDarkMode);
  }

  @Builder
  private ShelfHeader() {
    if (this.selecting) {
      Row({space:12}) {
        Text('已选 ' + this.selectedIds.length).fontSize(17).fontWeight(FontWeight.Bold).layoutWeight(1)
          .fontColor($r('app.color.ui_text_primary')).onClick(()=>this.shelfAction('all'))
        ForEach(['全选','移动','上传','更多','完成'], (label:string,i:number)=>{
          Text(label).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent()).height(48)
            .onClick(()=>this.shelfAction(['all','move','upload','batch','end'][i]))
        })
      }.width('100%').height(64)
    } else {
      Row({space:6}) {
        Text('我的书架').fontSize(28).minFontSize(16).maxFontSize(28).maxLines(1).fontFamily('serif')
          .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          .onClick(()=>this.openUtility('history'))
        InkTool({symbol:6,label:this.comics ? '添加漫画' : '导入书籍',run:()=>this.shelfCommand('add')})
          .id('guide_shelf_import')
        InkTool({symbol:5,label:this.comics ? '搜索漫画' : '搜索书架',run:()=>this.shelfCommand('search')})
        InkTool({symbol:7,label:'更多操作',run:()=>this.shelfCommand('menu')})
      }.width('100%').constraintSize({minHeight:64}).margin({bottom:5})
    }
  }

  @Builder
  private filterBar() {
    Row({space:6}) {
      if (!this.books.length) {
        Text('随手读').fontFamily('serif').fontSize(22).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      } else {
        Scroll() {
          Row() {
            ForEach(this.filterLabels(),(label:string) => {
              Text(label).fontSize(14).fontWeight(this.currentFilter() === label ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(this.currentFilter() === label ? this.accent() : $r('app.color.ui_text_muted'))
                .padding({left:10,right:10,top:6,bottom:6}).constraintSize({minHeight:48}).borderRadius(15)
                .backgroundColor(this.currentFilter() === label ? InkTheme.soft(this.colorIndex) : Color.Transparent)
                .accessibilitySelected(this.currentFilter() === label).onClick(()=>this.selectFilter(label))
            },(label:string)=>label)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start).layoutWeight(1)
      }
      if (this.comics) {
        InkTool({symbol:16,label:'漫画排序',plain:true,run:()=>this.showShelfPanel('sort')})
      } else {
        Row({space:4}) {
          InkIcon({symbol:5,side:16,tint:this.accent()})
          Text('在线搜书').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
        }.constraintSize({minHeight:48}).onClick(()=>this.openOnlineSearch())
      }
    }.width('100%').margin({top:0,bottom:5})
  }

  @Builder
  private starterBooks() {
    Row({space:14}) {
      ForEach(this.classics,(title:string,i:number)=>{
        Column({space:2}) {
          Stack(){ JacketArt({title:title}) }.width('100%').height(Math.min(215,(this.shelfWidth-74)*0.47))
            .shadow({radius:5,offsetY:3,color:'#25000000'})
          Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).margin({top:6})
          Text(this.authors[i]).fontSize(12).fontColor($r('app.color.ui_text_muted'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start).onClick(()=>this.openClassic(i))
      })
    }.width('100%').alignItems(VerticalAlign.Top).margin({bottom:22})
    if (!this.hideClassicHelp) {
      Column({space:8}) {
        Row(){
          Text('初次见面').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          InkTool({symbol:8,label:'关闭',plain:true,run:()=>{
            this.hideClassicHelp=true;this.db?.putSync('hideClassicHelp',true);this.db?.flush()
          }})
        }.width('100%').padding({left:17,right:8})
        InkRow({symbol:6,label:'本机导入 · TXT / EPUB',compact:true,run:()=>this.importBooks()})
        InkRow({symbol:1,label:'发现 · 在线搜书',compact:true,last:true,run:()=>this.openOnlineSearch()})
      }.padding({top:10,bottom:6}).width('100%').backgroundColor($r('app.color.ui_surface')).clip(true)
        .borderRadius(20).border({width:0.65,color:$r('app.color.ui_border')})
    }
  }

  @Builder
  private shelfTop() {
    if (!this.selecting) {
      if (this.section().group || this.searchQuery) {
        Row({space:8}) {
          InkTool({symbol:10,label:'返回书架',plain:true,run:()=>{
            this.searchQuery='';this.section().group='';this.saveView();this.reloadLibrary()
          }})
          Text(this.searchQuery ? '搜索 · ' + this.searchQuery : this.groupLabel()).layoutWeight(1)
            .fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          InkTool({symbol:18,label:'分组',plain:true,run:()=>this.shelfAction('groups')})
        }.width('100%')
      } else {
        ShelfSwitch({comic:this.comics,novels:ShelfService.items(this.snapshot,false).length,
          comics:ShelfService.items(this.snapshot,true).length,switchTo:(comic:boolean)=>this.setShelf(comic)})
          .id('guide_shelves')
        if (!this.books.length || (this.currentFilter()==='全部' && this.shelfHeight >= 560 &&
          (!this.comics || !this.hideResume))) {
          ShelfIntro({comic:this.comics,recent:this.recentShelf(),widthVp:this.shelfWidth,
            show:(book:BookRecord)=>this.openBook(this.snapshot.books.find((b:BookRecord)=>b.id===book.id) ?? book),
            action:(key:string)=>this.shelfCommand(key),progress:(book:BookRecord)=>this.chapterProgress(book),
            cover:(book:BookRecord)=>this.cover(book)})
        }
      }
      if (this.books.length || !this.comics) { this.filterBar() }
      if (!this.comics && !this.books.length) { this.starterBooks() }
    }
  }

  @Builder
  private ShelfCover(book:BookRecord,compact:boolean) {
    Stack({alignContent:Alignment.TopEnd}) {
      if(this.cover(book)){
        Jacket({bid:this.cover(book),title:book.title})
      } else { JacketArt({title:book.title,compact:compact}) }
      if (ShelfService.comic(book) && !this.selecting && !compact) {
        if (book.pinnedAt <= 0) {
          Text(String(book.subscription ? Math.max(1,book.totalChapters) : 1))
            .fontSize(11).fontColor(Color.White).fontWeight(FontWeight.Bold)
            .padding({left:5,right:5}).height(19).borderRadius(8).margin(5)
            .backgroundColor(InkTheme.fill(this.colorIndex)).accessibilityText('章节数')
        }
        if (!book.subscription) {
          Stack() { InkIcon({symbol:17,side:13,tint:Color.White}) }
            .width(22).height(22).borderRadius(12).backgroundColor('#990F121C')
            .position({left:5,bottom:5}).accessibilityText('已在本机')
        }
      }
      if (book.pinnedAt > 0 && !this.selecting) {
        Stack() { InkIcon({symbol:32,side:15,tint:Color.White}) }
          .width(25).height(25).borderRadius(13).margin(5).backgroundColor(InkTheme.fill(this.colorIndex))
      }
      if (this.selecting) {
        Stack() {
          if (this.selectedIds.includes(book.id)) { InkIcon({symbol:23,side:16,tint:Color.White}) }
        }.width(24).height(24).borderRadius(12).margin(6).border({width:1.5,color:Color.White})
        .backgroundColor(this.selectedIds.includes(book.id) ? InkTheme.fill(this.colorIndex) : '#66000000')
      }
    }.height('100%').width('100%').borderRadius(8).clip(true)
  }

  private shelfCols():number { return this.comics ? this.comicColumns : 3; }

  private shelfLine(b:BookRecord):string {
    return ShelfService.comic(b) ? ShelfService.comicPosition(b) :
      b.finishedAt ? '已读完' : '已读 ' + this.chapterProgress(b) + '%';
  }

  @Builder
  private BookshelfContent() {
    Column() {
      this.ShelfHeader()
      Column() {
        if (!this.books.length && !this.selecting) {
          Scroll() {
            Column() { this.shelfTop() }.width('100%').padding({bottom:106})
          }.scrollBar(BarState.Off).align(Alignment.Top).layoutWeight(1).width('100%')
        } else {
          if (!this.selecting) {
            Scroll() {
              Column() { this.shelfTop() }.width('100%')
            }.constraintSize({maxHeight:Math.max(100,this.shelfHeight-208)}).width('100%').scrollBar(BarState.Off)
          }
          if (this.visibleBooks().length === 0) {
            Column({space:12}) {
              Text(this.searchQuery ? '没有匹配的书籍' : '当前筛选下没有书籍')
                .fontSize(16).fontColor($r('app.color.ui_text_muted'))
              Button('查看全部书籍').borderRadius(14).height(48).fontColor(this.accent())
                .backgroundColor(InkTheme.soft(this.colorIndex)).onClick(()=>{
                  this.section().group='';this.selectFilter('全部')
                })
            }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          } else if (this.gridMode) {
            Grid() {
              ForEach(this.visibleBooks(),(book: BookRecord)=>{
                GridItem() {
                  Column({space:4}) {
                    Stack() { this.ShelfCover(book,false) }
                      .width('100%').aspectRatio(0.704).margin({bottom:6})
                    Text(book.title).fontSize(14).fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.ui_text_primary')).maxLines(2)
                      .textOverflow({overflow:TextOverflow.Ellipsis})
                    Text(this.shelfLine(book)).fontSize(12).fontColor($r('app.color.ui_text_muted'))
                      .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
                  }.width('100%').alignItems(HorizontalAlign.Start)
                    .priorityGesture(GestureGroup(GestureMode.Exclusive,
                      LongPressGesture({duration:450}).onAction(()=>this.openBookActions(book)),
                      TapGesture().onAction(()=>this.selectBook(book))
                    ))
                }
              },(book:BookRecord)=>this.bookRenderKey(book))
              GridItem() { Column().height(100) }.columnStart(0).columnEnd(this.shelfCols()-1).height(100)
            }.columnsTemplate(this.shelfCols()===2 ? '1fr 1fr' : this.shelfCols()===4 ? '1fr 1fr 1fr 1fr' : '1fr 1fr 1fr')
              .columnsGap(14).rowsGap(20).padding({left:7,right:7,top:8,bottom:16}).layoutWeight(1)
          } else {
            List({space:10}) {
              ForEach(this.visibleBooks(),(book:BookRecord)=>{
                ListItem() {
                  Row({space:14}) {
                    Stack() { this.ShelfCover(book,true) }.width(56).height(80)
                    Column({space:6}) {
                      Text(book.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).maxLines(2)
                      Text(book.author || book.fileType.toUpperCase()).fontSize(13).fontColor($r('app.color.ui_text_muted')).maxLines(1)
                      Text(this.shelfLine(book)).fontSize(13).fontColor(this.accent()).maxLines(1)
                    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                    InkIcon({symbol:20,side:16,tint:$r('app.color.ui_text_muted')})
                  }.width('100%').padding(12).borderRadius(18).backgroundColor($r('app.color.ui_surface'))
                    .border({width:0.65,radius:18,color:$r('app.color.ui_border')})
                    .priorityGesture(GestureGroup(GestureMode.Exclusive,
                      LongPressGesture({duration:450}).onAction(()=>this.openBookActions(book)),
                      TapGesture().onAction(()=>this.selectBook(book))
                    ))
                }
              },(book:BookRecord)=>this.bookRenderKey(book))
            }.layoutWeight(1).contentEndOffset(100)
          }
        }
      }.width('100%').layoutWeight(1).opacity(0.35+this.shelfPhase*0.65).translate({y:(1-this.shelfPhase)*8})
    }.width('100%').height('100%').padding({left:16,right:16})
      .onAreaChange((oldArea:Area,area:Area)=>{ this.shelfWidth=Number(area.width);this.shelfHeight=Number(area.height) })
  }


  @Builder
  private shelfOption(symbol: number, title: string, key: string, last: boolean = false) {
    InkRow({symbol:symbol,label:title,last:last,run:()=>this.shelfCommand(key)})
  }

  private shelfPanelTitle(): string {
    if (this.shelfPanel==='search') return this.comics ? '搜索漫画书架' : '搜索小说书架';
    if (this.shelfPanel==='add') return '添加漫画';
    if (this.shelfPanel==='collections') return '收藏与浏览';
    if (this.shelfPanel==='layout') return '书架设置';
    if (this.shelfPanel==='sort') return this.comics ? '漫画排序' : '书架排序';
    return this.comics ? '漫画书架' : '小说书架';
  }

  @Builder
  private shelfMenuRows() {
    Column() {
      if (this.shelfPanel==='add') {
        this.shelfOption(5,'在线搜索漫画','search')
        this.shelfOption(0,'导入 CBZ / ZIP','file')
        this.shelfOption(18,'导入图片文件夹','folder')
        this.shelfOption(19,'连接个人书库','comic:library',true)
      } else if (this.shelfPanel==='layout') {
        ForEach(['列表','两列','三列','四列'],(label:string,i:number)=>{
          InkRow({symbol:i===0 ? 22 : 2,label:label,checked:this.gridMode ? this.comicColumns===i+1 : i===0,
            run:()=>this.shelfCommand('columns:'+(i+1))})
        })
        InkRow({symbol:21,label:this.hideResume ? '显示继续阅读' : '隐藏继续阅读',run:()=>this.shelfCommand('resume')})
        this.shelfOption(18,'书架分组','groups')
        this.shelfOption(23,'管理书架','select',true)
      } else if (this.shelfPanel==='collections') {
        this.shelfOption(11,'最近浏览 · Pixiv','comic:history')
        this.shelfOption(1,'关注与动态','comic:follows')
        this.shelfOption(5,'搜索收藏','find')
        this.shelfOption(18,'收藏夹与筛选','category')
        this.shelfOption(2,'查看疑似重复作品','duplicate')
        this.shelfOption(4,'WebDAV 同步','webdav',true)
      } else if (this.shelfPanel==='sort') {
        ForEach(this.comics ? ['最近阅读','最近更新','收藏时间','画师或作者','漫画来源'] : ['最近阅读','书名','阅读进度'],
          (label:string,i:number)=>{
            InkRow({symbol:16,label:label,checked:this.sortMode===(this.comics ? [0,3,4,5,6][i] : i),
              run:()=>this.shelfCommand('sort:'+(this.comics ? [0,3,4,5,6][i] : i))})
          })
      } else if (this.comics) {
        this.shelfOption(1,'收藏与浏览','collections')
        this.shelfOption(9,'追更中心','comic:center')
        this.shelfOption(17,'离线管理','comic:offline')
        this.shelfOption(19,'漫画源管理','comic:sources')
        this.shelfOption(5,'搜索漫画书架','find')
        this.shelfOption(13,'书架设置','layout',true)
      } else {
        this.shelfOption(16,'书架排序','sort')
        InkRow({symbol:this.gridMode ? 22 : 2,label:this.gridMode ? '列表模式' : '网格模式',run:()=>this.shelfCommand('grid')})
        this.shelfOption(18,'分类筛选','category')
        this.shelfOption(29,'书架背景','background')
        this.shelfOption(24,'导入记录','imports')
        this.shelfOption(5,'在线搜书','online')
        this.shelfOption(26,'网页浏览器','browser',true)
      }
    }.width('100%').borderRadius(20).clip(true).border({width:0.65,color:$r('app.color.ui_border')})
  }

  @Builder
  private shelfDialog() {
    Stack({alignContent:this.shelfPanel==='search' ? Alignment.Center : Alignment.Bottom}) {
      Column().width('100%').height('100%').backgroundColor(this.systemDarkMode ? '#7A000000' : '#52000000')
        .expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.TOP,SafeAreaEdge.BOTTOM])
        .opacity(this.moreMenuProgress).onClick(()=>this.toggleMoreMenu())
      Column({space:10}) {
        if (this.shelfPanel!=='search') {
          Row().width(36).height(4).borderRadius(2).backgroundColor($r('app.color.ui_text_muted')).opacity(0.45)
        }
        Row() {
          Text(this.shelfPanelTitle()).fontFamily('serif').fontSize(22).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          if (this.shelfPanel!=='search') {
            InkTool({symbol:8,plain:true,label:'关闭',run:()=>this.toggleMoreMenu()})
          }
        }.width('100%').padding({left:4})
        if (this.shelfPanel==='search') {
          TextInput({text:this.shelfInput,placeholder:'输入书名'}).height(46).borderRadius(14)
            .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent()).backgroundColor($r('app.color.ui_page_background'))
            .enterKeyType(EnterKeyType.Search).onChange((v:string)=>this.shelfInput=v).onSubmit(()=>this.submitShelfSearch())
          Row({space:8}) {
            Button('取消').fontColor(this.accent()).backgroundColor(InkTheme.soft(this.colorIndex))
              .height(48).borderRadius(14).layoutWeight(1).onClick(()=>this.toggleMoreMenu())
            Button('搜索').backgroundColor(InkTheme.fill(this.colorIndex)).fontColor(Color.White)
              .height(48).borderRadius(14).layoutWeight(1).onClick(()=>this.submitShelfSearch())
          }.margin({top:6})
        } else {
          Scroll() { this.shelfMenuRows() }.constraintSize({maxHeight:'72%'}).width('100%')
        }
      }.width(this.shelfPanel==='search' ? '90%' : '94%').constraintSize({maxWidth:600})
        .padding({left:16,right:16,top:this.shelfPanel==='search' ? 20 : 10,bottom:22})
        .backgroundColor(this.shelfPanel==='search' ? $r('app.color.ui_surface') : $r('app.color.ui_page_background'))
        .borderRadius(26).shadow({radius:10,color:'#22000000',offsetY:3}).margin({bottom:this.shelfPanel==='search' ? 0 : 8})
        .opacity(this.moreMenuProgress)
        .translate({y:this.shelfPanel==='search' ? 0 : (1-this.moreMenuProgress)*this.menuTravel+'%'})
        .scale({x:this.shelfPanel==='search' ? 1-(1-this.moreMenuProgress)*this.menuScale : 1,
          y:this.shelfPanel==='search' ? 1-(1-this.moreMenuProgress)*this.menuScale : 1})
    }.width('100%').height('100%')
  }


  @Builder
  private Discover(){
    OnlineSearch({request:$discoveryRequest, onPlaza:():void=>this.switchMainTab('plaza'), onRules:():void=>this.openUtility('sources')}).id('guide_discover_root')
  }
  private readPercent():number {
    return ReadingDuration.percent(this.todayReadingMillis(), this.snapshot.readingGoalMinutes);
  }

  private readHistory(): BookRecord[] {
    return this.snapshot.books.filter((b:BookRecord)=>(b.lastReadAt ?? 0) > this.clearedAt)
      .sort((a:BookRecord,b:BookRecord)=>(b.lastReadAt || 0)-(a.lastReadAt || 0)).slice(0,12);
  }

  @Builder
  private statNumber(value:string,label:string){
    Column({space:4}){
      Text(label).fontSize(13).fontColor('#DFFFFFFF')
      Text(value).fontSize(16).fontWeight(FontWeight.Bold).fontColor(Color.White)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  @Builder
  private Footprints(){
    Scroll(){
      Column(){
        Text('阅读足迹').fontSize(28).fontFamily('serif').fontWeight(FontWeight.Bold).width('100%')
          .fontColor($r('app.color.ui_text_primary')).constraintSize({minHeight:48}).margin({bottom:12})
        Column({space:16}){
          Row(){
            Column({space:4}){
              Text('今日阅读').fontSize(15).fontWeight(FontWeight.Bold).fontColor(Color.White)
              Row({space:5}){
                Text(ReadingDuration.minutes(this.todayReadingMillis())).fontFamily('serif').fontSize(36).fontWeight(FontWeight.Bold).fontColor(Color.White)
                Text('/ '+this.snapshot.readingGoalMinutes+' 分钟').fontSize(15).fontColor('#EDFFFFFF').margin({bottom:5})
              }.alignItems(VerticalAlign.Bottom)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Stack(){
              Progress({value:this.readPercent(),total:100,type:ProgressType.Ring}).width(66).height(66)
                .color(Color.White).backgroundColor('#38FFFFFF').style({strokeWidth:6})
              Text(this.readPercent()+'%').fontColor(Color.White).fontSize(14)
            }
          }.width('100%')
          Divider().color('#24FFFFFF')
          Row(){
            this.statNumber(this.formatMinutes(this.totalReadingMillis()),'累计阅读')
            this.statNumber(this.readingStreak()+' 天','连续阅读')
            this.statNumber(this.snapshot.books.filter((b:BookRecord)=>!b.finishedAt).length+' / '+
              this.snapshot.books.filter((b:BookRecord)=>b.finishedAt>0).length,'在读 / 读完')
          }.width('100%')
        }.width('100%').padding(18).borderRadius(22)
          .linearGradient({angle:112,colors:[[InkTheme.fill(this.colorIndex),0],[InkTheme.panel(this.colorIndex),1]]})
          .onClick(()=>this.openUtility('goal')).margin({bottom:16})
        ReadingChart({days:this.snapshot.dailyReading})
        Text('最近阅读').fontSize(20).fontWeight(FontWeight.Bold).width('100%')
          .fontColor($r('app.color.ui_text_primary')).margin({top:20,bottom:10})
        Column(){
          if (!this.readHistory().length) {
            Text('翻开第一本书后，阅读记录会显示在这里。').fontSize(14).fontColor($r('app.color.ui_text_muted'))
              .padding({top:18,bottom:18,left:16,right:16}).width('100%')
          } else {
            ForEach(this.readHistory(),(book:BookRecord)=>{
              Row({space:12}){
                Stack(){InkIcon({symbol:0,side:18,tint:this.accent()})}
                  .width(34).height(34).borderRadius(12).backgroundColor(InkTheme.soft(this.colorIndex))
                Column({space:5}){
                  Text(book.title).fontSize(16).fontWeight(FontWeight.Bold).maxLines(1).fontColor($r('app.color.ui_text_primary'))
                  Text(ShelfService.comic(book) ? ShelfService.comicProgress(book) : '第 '+(book.currentChapterIndex+1)+' 章')
                    .fontSize(13).fontColor($r('app.color.ui_text_muted'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                InkIcon({symbol:20,side:16,tint:$r('app.color.ui_text_muted')})
              }.padding(14).width('100%').onClick(()=>this.openBook(book))
            },(b:BookRecord)=>this.bookRenderKey(b))
          }
        }.backgroundColor($r('app.color.ui_surface')).width('100%').border({width:0.65,color:$r('app.color.ui_border'),radius:20})
      }.width('100%').padding({left:18,right:18,top:3,bottom:110})
    }.height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }


  @Builder
  private MainNavigationContents() {
    TabContent() {
      this.BookshelfContent()
    }
    .tabBar(this.navigationBarStyle($r('sys.symbol.bookshelf'), '书架'))

    TabContent() {
      this.Discover()
    }.tabBar(this.navigationBarStyle($r('sys.symbol.magnifyingglass'),'发现'))
    TabContent() {
      Plaza({level:$plazaLevel,accent:this.accent(),onSearch:(title:string)=>this.openOnlineSearch(title)}).id('guide_plaza_root')
    }.tabBar(this.navigationBarStyle($r('sys.symbol.square_grid_2x2'),'广场'))
    TabContent() {
      this.Footprints()
    }.tabBar(this.navigationBarStyle($r('sys.symbol.clock'),'足迹'))
    TabContent() {
      Column() {
        this.HomePage()
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16 })
      .safeAreaPadding({ top: 8 })
    }
    .tabBar(this.navigationBarStyle($r('sys.symbol.person'), '我的'))
  }

  @Builder
  private MainNavigation() {
    if (deviceInfo.sdkApiVersion >= 26) {
      Tabs({
        barPosition: BarPosition.End,
        index: this.tabs.indexOf(this.mainTab),
        controller: this.mainTabsController
      }) {
        this.MainNavigationContents()
      }
      .width('100%')
      .height('100%')
      .safeAreaPadding({ bottom: 8 })
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .barFloatingStyle({
        barWidth: { smallBarWidth: 344, mediumBarWidth: 360, largeBarWidth: 440 },
        barSideMargin: 20,
        barBottomMargin: 12,
        systemMaterial: this.navigationGlass.getMaterial()
      })
      .animationDuration(155)
      .onChange((index: number) => {
        this.mainTab = this.tabs[index];
        if (index===1) this.searchVisited=true;
        if (index === 0) {
          this.coverRevision++;
          this.scheduleCloud();
        } else this.stopAutoCloud();
      })
    } else {
      // Keep the previous official HDS integration exclusively for API 23–25 devices.
      HdsTabs({
        barPosition: BarPosition.End,
        index: this.tabs.indexOf(this.mainTab),
        controller: this.mainTabsController
      }) {
        this.MainNavigationContents()
      }
      .width('100%')
      .height('100%')
      .safeAreaPadding({ bottom: 8 })
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .barFloatingStyle({
        barWidth: { smallWidth: 344, mediumWidth: 360, largeWidth: 440 },
        barSideMargin: 20,
        barBottomMargin: 12,
        systemMaterialEffect: {
          materialType: this.navigationMaterialType,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        },
        thermoCtrl: true
      })
      .animationDuration(155)
      .onChange((index: number) => {
        this.mainTab = this.tabs[index];
        if (index===1) this.searchVisited=true;
        if (index === 0) {
          this.coverRevision++;
          this.scheduleCloud();
        } else this.stopAutoCloud();
      })
    }
  }

  @Builder
  private ShelfPage() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Image($r('app.media.bookshelf_bg'))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .opacity(this.systemDarkMode ? 0 : Math.max(0,this.backgroundOpacity - 0.32) * 0.3)

      CoverResolver({books:this.books,revision:$coverRevision})
      Column(){ this.MainNavigation() }.width('100%').height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.BOTTOM]).bindSheet($$this.updatingOffer,this.updateSheet(),{height:310})

      if (this.moreMenuVisible) { this.shelfDialog() }
      if (this.utilityPage === 'webdav') {
        this.davPanel()
      } else if (this.utilityPage === 'sources') {
        SourceManager({onClose:()=>this.closeUtility()}).width('100%').height('100%')
          .backgroundColor($r('app.color.ui_page_background')).opacity(this.utilityProgress)
          .translate({y:(1-this.utilityProgress)*8})
      } else if (this.utilityPage.length > 0) {
        this.UtilityPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.ui_background'))
  }

  @Builder
  private downloads() {
    NovelDownloads({onClose:()=>{this.showDownloads=false}})
  }

  @Builder
  private sectionTitle(title:string){
    Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent()).width('100%')
      .padding({left:4,top:18,bottom:10})
  }

  @Builder
  private checkLine(done:boolean,label:string){
    Text((done ? '✓ ' : '○ ')+label).fontSize(14).fontColor($r('app.color.ui_text_muted')).width('100%').margin({top:10})
  }

  @Builder
  private HomePage() {
    Scroll() {
      Column() {
        Text('我的').fontSize(28).fontFamily('serif').fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary')).width('100%').margin({top:4,bottom:16})
        Column() {
          Row({space:10}) {
            if (this.hasAvatar()) {
              Image('file://'+this.snapshot.avatarPath).width(58).height(58).borderRadius(29).objectFit(ImageFit.Cover)
                .clip(true).onClick(()=>this.openUtility('profile'))
            } else {
              Text(this.snapshot.userName.slice(0,1) || '默').fontSize(24).fontWeight(FontWeight.Bold)
                .fontColor(Color.White).textAlign(TextAlign.Center).width(58).height(58).borderRadius(29)
                .backgroundColor(InkTheme.fill(this.colorIndex)).onClick(()=>this.openUtility('profile'))
            }
            Text(this.snapshot.userName || '默认用户').fontSize(22).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary')).layoutWeight(1).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
              .onClick(()=>this.openUtility('profile'))
            Button(this.fanqieWebEnabled ? '账号管理' : '登录账号').id('guide_home_account').fontSize(15)
              .fontWeight(FontWeight.Bold).height(48).padding({left:14,right:14}).borderRadius(14)
              .backgroundColor(InkTheme.soft(this.colorIndex)).fontColor(this.accent()).onClick(()=>this.openUtility('accounts'))
          }.width('100%')
          Text('今日目标    '+ ReadingDuration.minutes(this.todayReadingMillis()) + ' / ' + this.snapshot.readingGoalMinutes +
            ' 分钟    ·    ' + this.readPercent() + '%').fontSize(14).fontColor($r('app.color.ui_text_muted'))
            .width('100%').margin({top:20,bottom:12}).onClick(()=>this.openUtility('goal'))
          Progress({value:this.readPercent(),total:100}).color(InkTheme.fill(this.colorIndex))
            .backgroundColor(InkTheme.soft(this.colorIndex)).style({strokeWidth:5}).width('100%')
          Row() {
            this.HomeStat(this.snapshot.books.length+'本','全部书籍')
            this.HomeStat(this.snapshot.books.filter((book:BookRecord)=>!book.finishedAt).length+'本','正在阅读')
            this.HomeStat(this.snapshot.books.filter((book:BookRecord)=>book.finishedAt>0).length+'本','已读完')
          }.width('100%').margin({top:24,bottom:6}).onClick(()=>this.switchMainTab('stats'))
        }.width('100%').padding(16).backgroundColor($r('app.color.ui_surface'))
          .border({radius:22,color:$r('app.color.ui_border'),width:0.65})
        if (this.profileChecklist) {
          Column(){
            Row(){
              Text('入门清单').fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
              Text('关闭').fontSize(14).fontColor(this.accent()).height(48).onClick(()=>{
                this.profileChecklist=false;this.db?.putSync('showChecklist',false);this.db?.flush()
              })
            }.width('100%')
            this.checkLine(this.snapshot.books.length>0,'添加第一本书')
            this.checkLine(this.searchVisited,'在发现中找书')
            this.checkLine(OnboardingManager.hasOpenedReader(this.context()),'打开文字书阅读')
            this.checkLine(this.syncingVisited,'我的 → WebDAV 同步（可选）')
          }.padding(18).margin({top:14}).width('100%').backgroundColor($r('app.color.ui_surface'))
            .border({radius:20,color:$r('app.color.ui_border'),width:0.65})
        }
        this.sectionTitle('常用功能')
        Column(){
          InkRow({symbol:13,label:'通用设置',compact:true,run:()=>this.openUtility('general')}).id('guide_novel_sources')
          InkRow({symbol:35,label:'WebDAV 同步',compact:true,run:()=>this.openUtility('webdav')}).id('guide_home_sync')
          InkRow({symbol:17,label:'下载管理',compact:true,run:()=>{this.showDownloads=true}})
            .bindSheet($$this.showDownloads,this.downloads(),discoverySheet(SheetSize.FIT_CONTENT))
          InkRow({symbol:28,label:'清除缓存',compact:true,last:true,run:()=>{
            this.refreshCacheSummary();this.openUtility('cache')
          }}).id('guide_home_cache')
        }.width('100%').border({width:0.65,color:$r('app.color.ui_border'),radius:20}).clip(true)
        this.sectionTitle('阅读')
        Column(){
          InkRow({symbol:3,label:'阅读统计',compact:true,run:()=>this.switchMainTab('stats')})
          InkRow({symbol:25,label:'每日阅读目标',compact:true,run:()=>this.openUtility('goal')})
          InkRow({symbol:24,label:'最近阅读',compact:true,last:true,run:()=>this.openUtility('history')})
        }.width('100%').border({width:0.65,color:$r('app.color.ui_border'),radius:20}).clip(true)
        this.sectionTitle('书籍与数据')
        Column() {
          InkRow({symbol:6,label:'本机导入',compact:true,run:()=>this.importBooks()})
          InkRow({symbol:5,label:'在线搜书',compact:true,run:()=>this.openOnlineSearch()}).id('guide_home_online')
          InkRow({symbol:26,label:'网页浏览器 · 在线阅读',compact:true,run:()=>this.openBrowser()})
          InkRow({symbol:24,label:'导入历史',compact:true,run:()=>this.openUtility('imports')})
          InkRow({symbol:27,label:'备份数据',compact:true,run:()=>this.exportBackup()})
          InkRow({symbol:9,label:'恢复数据',compact:true,run:()=>this.restoreBackup()})
          InkRow({symbol:24,label:'本机恢复点',compact:true,last:true,run:()=>this.recovery()})
        }.width('100%').border({width:0.65,color:$r('app.color.ui_border'),radius:20}).clip(true)
        this.sectionTitle('服务与说明')
        Column(){
          InkRow({symbol:19,label:'番茄小说（兼容服务）',compact:true,run:()=>this.openUtility('fanqie')})
          InkRow({symbol:30,label:'开源说明',compact:true,last:true,run:()=>this.openUtility('licenses')})
        }.width('100%').border({width:0.65,color:$r('app.color.ui_border'),radius:20}).clip(true)
      }.width('100%').padding({ top: 0, bottom: 106 })
    }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
  }

  @Builder
  private generalSettings(){
    Scroll(){
      Column(){
        InkRow({symbol:29,label:'界面颜色',detail:this.names[this.colorIndex],run:()=>this.openUtility('palette')})
        InkRow({symbol:34,label:'阅读主题跟随系统',detail:this.readerFollowSystem ? '已开启' : '已关闭',run:()=>{
          this.readerFollowSystem=!this.readerFollowSystem
          this.db?.putSync('readerFollowSystem',this.readerFollowSystem);this.db?.flush()
        }})
        InkRow({symbol:17,label:'下载正文',detail:'去广告与简繁转换',run:()=>this.openUtility('novelOptions')})
        InkRow({symbol:26,label:'小说书源更新',detail:'检查更新与管理书源规则',run:()=>this.openUtility('sources')})
        InkRow({symbol:1,label:'帮助与教程',run:()=>this.openUtility('guides')})
        InkRow({symbol:9,label:'检查软件更新',detail:'当前版本 ' + this.appVersion,last:true,run:()=>this.openUtility('versions')})
      }.width('100%').border({radius:20,color:$r('app.color.ui_border'),width:0.65}).clip(true)
    }.width('100%').constraintSize({maxHeight:'74%'}).scrollBar(BarState.Auto)
  }

  @Builder
  private colorChoices(){
    Text('浅色与深色随系统切换，阅读纸张单独设置。').fontSize(14).fontColor($r('app.color.ui_text_muted'))
      .width('100%').margin({bottom:15})
    ForEach([0,1],(row:number)=>{
      Row(){
        ForEach([0,1,2],(i:number)=>{
          Column({space:7}){
            Text(this.colorIndex===row*3+i ? '✓' : '').fontSize(22).fontWeight(FontWeight.Bold)
              .fontColor(Color.White).textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(InkTheme.fill(row*3+i))
            Text(this.names[row*3+i]).fontSize(14).fontColor($r('app.color.ui_text_primary'))
          }.layoutWeight(1).onClick(()=>{
            this.colorIndex=row*3+i
            AppStorage.setOrCreate<number>('readerTint',this.colorIndex)
            this.db?.putSync('theme',this.colorIndex);this.db?.flush()
            this.closeUtility()
          })
        })
      }.width('100%').margin({bottom:16})
    })
  }


  @Builder
  private davField(label:string,field:string,placeholder:string) {
    Text(label).fontSize(15).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_muted'))
      .width('100%').margin({top:field==='url'?0:12,bottom:6})
    Row({space:6}) {
      TextInput({text:field==='url'?this.webDavUrl:field==='user'?this.webDavUsername:this.webDavPassword,placeholder:placeholder})
        .height(48).layoutWeight(1).fontSize(16).fontColor($r('app.color.ui_text_primary'))
        .placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent())
        .backgroundColor($r('app.color.ui_page_background')).borderRadius(13)
        .padding({left:12,right:12}).showPasswordIcon(false)
        .type(field==='password' && !this.revealPassword ? InputType.Password : InputType.Normal)
        .enabled(!this.webDavBusy)
        .onChange((value:string)=>{
          if(field==='password') this.webDavPassword=value
          else if(field==='user') this.webDavUsername=value
          else this.webDavUrl=value
          this.selectedCloud=this.draftCloudChosen()
        })
      if(field==='password'){
        Text(this.revealPassword?'隐藏':'显示').fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(this.accent()).height(48).onClick(()=>this.revealPassword=!this.revealPassword)
      }
    }.width('100%')
  }

  @Builder
  private davPanel() {
    Column(){
      Row({space:12}){
        InkTool({symbol:10,label:'返回',run:()=>this.closeUtility()})
        Text('WebDAV 同步').fontFamily('serif').fontWeight(FontWeight.Bold).fontSize(24)
          .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      }.width('100%').margin({bottom:16})
      Scroll(){
        Column({space:16}){
          Text('选择要带走的书，在不同设备上接着读。').fontSize(14)
            .fontColor($r('app.color.ui_text_muted')).width('100%')
          Column(){
            this.davField('服务器地址','url','https://example.com/dav/')
            this.davField('WebDAV 用户名','user','用户名')
            this.davField('密码','password','密码')
            Row({space:8}){
              Button('测试连接').layoutWeight(1).height(48).borderRadius(14).fontSize(15).fontWeight(FontWeight.Bold)
                .backgroundColor(InkTheme.soft(this.colorIndex)).fontColor(this.accent()).enabled(!this.webDavBusy)
                .onClick(()=>this.testWebDav())
              Button('保存连接').layoutWeight(1).height(48).borderRadius(14).fontSize(15).fontWeight(FontWeight.Bold)
                .backgroundColor(InkTheme.fill(this.colorIndex)).fontColor(Color.White).enabled(!this.webDavBusy)
                .onClick(()=>this.saveWebDav())
            }.width('100%').margin({top:16,bottom:8})
            Button('使用局域网服务器').width('100%').height(48).borderRadius(14).fontSize(15).fontWeight(FontWeight.Bold)
              .backgroundColor(InkTheme.soft(this.colorIndex)).fontColor(this.accent())
              .onClick(()=>this.localDavHelp=!this.localDavHelp)
            if (this.localDavHelp) {
              Text('请连接与服务器相同的局域网，输入服务端提供的完整 WebDAV 地址和端口。建议使用 HTTPS 和独立应用密码。')
                .fontSize(14).fontColor($r('app.color.ui_text_muted')).margin({top:12})
            }
          }.width('100%').padding(16).backgroundColor($r('app.color.ui_surface'))
            .border({width:0.65,color:$r('app.color.ui_border'),radius:22})
          if (this.savedDav) {
            Button('断开本机连接').height(48).width('100%').borderRadius(14).fontSize(15)
              .fontColor($r('app.color.ui_text_error')).backgroundColor($r('app.color.ui_surface'))
              .enabled(!this.webDavBusy).onClick(()=>this.disconnectDav())
          }
          if (this.webDavStatus.length) {
            Text(this.webDavStatus+(this.webDavBusy ? ' · '+this.webDavProgress+'%' : '')).width('100%').fontSize(14)
              .fontColor(this.webDavStatus.includes('失败') ? $r('app.color.ui_text_error') : $r('app.color.ui_text_muted'))
          }
          if (this.webDavUrl.trim()) {
            Button(this.selectedCloud ? '打开云端书架' : '保存并预览云端书架')
              .width('100%').height(48).borderRadius(14).fontSize(15).fontWeight(FontWeight.Bold)
              .backgroundColor(InkTheme.fill(this.colorIndex)).fontColor(Color.White).enabled(!this.webDavBusy)
              .onClick(()=>this.cloudShelf())
            if (this.selectedCloud) {
              Text('此账号已启用按书同步，旧版清单保留，不再写入。').fontSize(13)
                .fontColor($r('app.color.ui_text_muted')).width('100%')
            } else {
              Button(this.webDavBusy ? '同步中…' : '旧版全量同步').width('100%').height(48).borderRadius(14)
                .fontSize(15).fontColor(this.accent()).backgroundColor(InkTheme.soft(this.colorIndex))
                .enabled(!this.webDavBusy).onClick(()=>this.syncWebDav())
            }
          }
        }.width('100%').padding({bottom:32})
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({left:18,right:18,top:24,bottom:10})
      .backgroundColor($r('app.color.ui_page_background')).opacity(this.utilityProgress)
      .translate({y:8*(1-this.utilityProgress)})
  }


  @Builder
  private HomeStat(value: string, label: string) {
    Column() {
      Text(value).fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.accent())
      Text(label).fontSize(13).fontColor($r('app.color.ui_text_muted')).margin({ top: 6 })
    }
    .layoutWeight(1)
  }

  @Builder
  private HomeAction(title: string, subtitle: string, action: () => void, viewId: string = '') {
    Row() {
      Column() {
        Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Text(subtitle).fontSize(13).fontColor($r('app.color.ui_text_secondary')).margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text('›').fontSize(28).fontColor($r('app.color.ui_text_muted'))
    }
    .width('100%')
    .constraintSize({ minHeight: 64 })
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .backgroundColor($r('app.color.ui_shelf_card'))
    .borderRadius(14)
    .margin({ top: 10 })
    .id(viewId || 'home_' + title)
    .onClick(action)
  }

  private bookFacts(): string {
    const b = this.selectedBook();
    if (!b) return '本书已不在书架中';
    const details:string[] = [
      '作者：' + (b.author || '未知'),
      '类型：' + (b.subscription ? '在线漫画' : b.fileType === 'epub-comic' ? 'EPUB 漫画' : b.fileType.toUpperCase()),
      '分类：' + (b.category || '未分类'),
      ShelfService.comic(b) ? ShelfService.comicProgress(b) :
        '章节：' + Math.min(b.currentChapterIndex + 1,b.totalChapters) + '/' + b.totalChapters,
      '状态：' + (b.finishedAt ? '读完' : b.lastReadAt ? '在读' : '未读')
    ];
    const origin = b.subscription ? ComicSource.nameOf(b.subscription.work.source) : b.origin?.sourceName;
    if (origin) details.splice(2,0,'原书源：' + origin);
    const reached = b.totalChapters > 0 ? Math.min(100,Math.round((b.currentChapterIndex+1)*100/b.totalChapters)) : 0;
    details.push('阅读进度：' + reached + '%');
    if (!ShelfService.comic(b)) {
      details.push('预计剩余阅读时间：' + ReaderNotes.remaining(b));
      details.push('书签：' + this.snapshot.bookmarks.filter((item:BookmarkRecord)=>item.bookId === b.id).length + ' 个');
      details.push('笔记：' + this.snapshot.notes.filter((item:NoteRecord)=>item.bookId === b.id).length + ' 条');
    }
    if (b.createdAt) details.push('加入书架：' + this.localDateKey(b.createdAt));
    if (b.finishedAt) details.push('读完日期：' + this.localDateKey(b.finishedAt));
    if (!b.originalFilePath && !b.subscription) details.push('原文件：未保留');
    if (b.lastReadAt) details.push('最近阅读：' + this.localDateKey(b.lastReadAt));
    if (b.originalFilePath) {
      let present = false;
      try { present = fs.accessSync(b.originalFilePath); } catch (_) {}
      details.push('原文件：' + (present ? '存在' : '缺失'));
    }
    return details.join('\n');
  }

  private cloudForBook(): void {
    const book = this.selectedBook();
    if (!book) return;
    this.openUtility('webdav');
    if (this.selectedCloud && this.webDavUrl.trim().length > 0) {
      this.cloudShelf(book.title,[book.id]);
    } else {
      this.webDavStatus = '请先连接 WebDAV，再到云端书架的「本机」选择要上传的书。';
    }
  }

  private centeredPanel(): boolean {
    return ['bookDetails','rename','recategorize','exportBook'].includes(this.utilityPage);
  }

  @Builder
  private bookManagement(){
    Scroll(){
      Column({space:12}){
        Column(){
          InkRow({symbol:30,label:'详情',run:()=>this.openUtility('bookDetails')})
          InkRow({symbol:35,label:'上传到云端',run:()=>this.cloudForBook()})
          if (this.selectedBook()?.subscription) {
            InkRow({symbol:34,label:'阅读漫画',run:()=>this.fileActions()})
          } else {
            InkRow({symbol:27,label:this.comics ? '导出原文件' : '导出 TXT/EPUB',
              run:()=>{ if(this.comics) this.exportFile('original'); else this.openUtility('exportBook'); }})
          }
          if (this.comics && !this.selectedBook()?.subscription) {
            InkRow({symbol:11,label:this.selectedBook()?.favorite ? '取消收藏' : '加入收藏',
              run:()=>{ this.toggleComicFavorite(this.selectedBookId); this.closeUtility(); }})
          }
          InkRow({symbol:32,label:this.selectedBookPinned() ? '取消置顶' : '置顶',run:()=>this.toggleSelectedBookPin()})
          InkRow({symbol:11,label:this.selectedBookFinished() ? '标为在读' : '标为已读',run:()=>this.toggleSelectedBookFinished()})
          InkRow({symbol:18,label:'修改分类',run:()=>this.openUtility('recategorize')})
          InkRow({symbol:31,label:'改名',run:()=>this.openUtility('rename')})
          InkRow({symbol:33,label:'多选',last:true,run:()=>{
            this.shelfAction('select');this.selectedIds=[this.selectedBookId];this.closeUtility()
          }})
        }.border({radius:20,color:$r('app.color.ui_border'),width:0.65}).width('100%').clip(true)
        Button('删除').height(48).width('100%').fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_error')).backgroundColor($r('app.color.ui_surface'))
          .border({width:0.65,radius:16,color:$r('app.color.ui_border')})
          .onClick(()=>{
            const book = this.selectedBook();
            this.closeUtility();
            if (book) setTimeout(()=>this.removeBook(book),180);
          })
      }.width('100%')
    }.width('100%').constraintSize({maxHeight:'74%'}).scrollBar(BarState.Auto)
  }

  @Builder
  private bookCommand(label:string, op:()=>void){
    Text(label).fontSize(16).fontColor($r('app.color.ui_text_primary')).width('100%')
      .constraintSize({minHeight:52}).padding({left:6,right:6}).onClick(()=>op())
  }

  @Builder
  private bookDialog(){
    Column({space:14}){
      Text(this.utilityPage==='exportBook' ? '导出《'+this.bookTitleDraft+'》' : this.utilityPage==='rename' ? '改名' :
        this.utilityPage==='recategorize' ? '修改分类' : this.bookTitleDraft).fontSize(22).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).width('100%').maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
      if (this.utilityPage==='bookDetails' || this.utilityPage==='exportBook') {
        Scroll(){
          Column(){
            if (this.utilityPage==='bookDetails') {
              Text(this.bookFacts()).width('100%').lineHeight(25).fontSize(15).fontColor($r('app.color.ui_text_muted'))
              this.bookCommand('继续阅读',()=>{
                const book=this.selectedBook()
                this.closeUtility()
                if (book) this.openBook(book)
              })
              this.bookCommand('修改分类',()=>this.openUtility('recategorize'))
              this.bookCommand(this.selectedBookFinished() ? '标为在读' : '标为已读',()=>this.toggleSelectedBookFinished())
              this.bookCommand('移动到分组',()=>{this.selectedIds=[this.selectedBookId];this.shelfAction('move')})
              if (!this.selectedBook()?.subscription) { this.bookCommand('文件管理',()=>this.fileActions()) }
            } else {
              Text('从本地章节生成新文件，无需联网。要保留原有排版和插图，请选原文件。')
                .fontSize(15).lineHeight(25).fontColor($r('app.color.ui_text_muted')).width('100%')
              this.bookCommand('导出原文件',()=>{this.exportFile('original')})
              this.bookCommand('生成 TXT · 纯文本',()=>{this.exportFile('txt')})
              this.bookCommand('生成 EPUB · 目录和已有封面',()=>{this.exportFile('epub')})
              this.bookCommand('取消',()=>this.closeUtility())
            }
          }.width('100%')
        }.width('100%').constraintSize({maxHeight:'65%'})
      } else {
        if (this.utilityPage==='rename') {
          TextInput({text:this.bookTitleDraft,placeholder:'书名'}).height(46).maxLength(80)
            .fontSize(16).fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent()).backgroundColor($r('app.color.ui_page_background')).borderRadius(14)
            .onChange((v:string)=>this.bookTitleDraft=v)
        } else {
          TextInput({text:this.bookCategoryDraft,placeholder:'分类'}).height(46).maxLength(20)
            .fontSize(16).fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent()).backgroundColor($r('app.color.ui_page_background')).borderRadius(14)
            .onChange((v:string)=>this.bookCategoryDraft=v)
        }
        Row({space:8}){
          Button('取消').layoutWeight(1).height(48).borderRadius(14).fontSize(15)
            .fontColor(this.accent()).backgroundColor(InkTheme.soft(this.colorIndex)).onClick(()=>this.closeUtility())
          Button('保存').layoutWeight(1).height(48).borderRadius(14).fontSize(15)
            .fontColor(Color.White).backgroundColor(InkTheme.fill(this.colorIndex)).onClick(()=>this.saveSelectedBookDetails())
        }.width('100%')
      }
    }.padding(22).width('90%').constraintSize({maxWidth:460}).borderRadius(24)
      .backgroundColor($r('app.color.ui_surface')).opacity(this.utilityProgress)
      .scale({x:1-this.panelScale*(1-this.utilityProgress),y:1-this.panelScale*(1-this.utilityProgress)})
  }


  @Builder
  private UtilityPanel() {
    Stack({ alignContent: this.centeredPanel() ? Alignment.Center : Alignment.Bottom }) {
      Column() {
      }
        .width('100%')
        .height('100%')
        .backgroundColor(this.systemDarkMode ? '#7A000000' : '#52000000')
        .expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.TOP,SafeAreaEdge.BOTTOM])
        .opacity(this.utilityProgress)
        .onClick(() => this.closeUtility())

      if (this.centeredPanel()) {
        this.bookDialog()
      } else {
      Column() {
        Row().width(36).height(4).borderRadius(2).backgroundColor($r('app.color.ui_text_muted')).opacity(0.45)
        Row() {
          Text(this.utilityPage === 'general' ? '通用设置' : this.utilityPage==='palette' ? '界面颜色' :
            this.utilityPage==='novelOptions' ? '下载正文' : this.utilityPage === 'split' ? '重新分章' : this.utilityPage === 'groups' ? (this.movingGroup ? '移动到分组' : '书架分组') :
            this.utilityPage === 'stats' ? '阅读统计' : this.utilityPage === 'history' ? '最近阅读' : this.utilityPage === 'imports' ? '导入历史' :
            this.utilityPage === 'goal' ? '每日阅读目标' : this.utilityPage === 'category' ? '分类筛选' :
              this.utilityPage === 'added' ? '入架记录' : this.utilityPage === 'background' ? '书架背景' :
                this.utilityPage === 'accounts' ? (this.fanqieWebEnabled ? '账号管理' : '登录账号') :
                  this.utilityPage === 'cropAvatar' ? '裁剪头像' : this.utilityPage === 'cache' ? '清除缓存' :
                    this.utilityPage === 'versions' ? '版本与更新' :
                    this.utilityPage === 'guides' ? '使用指南' : this.utilityPage === 'licenses' ? '开源说明' :
                      this.utilityPage === 'fanqie' ? '番茄小说（兼容服务）' : this.utilityPage === 'online' ? '在线搜书' : this.utilityPage === 'webdav' ? 'WebDAV 同步' :
                        this.utilityPage === 'profile' ? '个人与设置' : this.bookTitleDraft || '书籍管理')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary'))
            .layoutWeight(1)
          InkTool({symbol:8,plain:true,label:'关闭',run:()=>this.closeUtility()})
        }.width('100%').margin({top:8,bottom:8})
        if (this.utilityPage === 'general') {
          this.generalSettings()
        } else if (this.utilityPage === 'palette') {
          this.colorChoices()
        } else if (this.utilityPage === 'novelOptions') {
          Scroll(){ NovelOptions({onClose:()=>this.closeUtility()}) }.width('100%').constraintSize({maxHeight:'74%'})
        } else if (this.utilityPage === 'split') {
          this.SplitPanel()
        } else if (this.utilityPage === 'groups') {
          Scroll() {
            Column() { this.GroupManager() }.width('100%').padding({ top: 12 })
          }.width('100%').constraintSize({ maxHeight: '70%' })
        } else if (this.utilityPage === 'stats') {
          Scroll() {
            Column() {
              Row() {
                ForEach(['今日','本周','本月'], (name: string) => {
                  this.HomeStat(this.formatMinutes(ShelfService.period(this.snapshot, name)), name)
                })
              }.width('100%').margin({ top: 18 })
              Row() {
                this.HomeStat(this.formatMinutes(this.todayReadingMillis()), '今日阅读')
                this.HomeStat(this.formatMinutes(this.totalReadingMillis()), '累计阅读')
                this.HomeStat(`${this.readingStreak()}天`, '连续阅读')
              }
              .width('100%')
              .margin({ top: 22 })
              Text('最近 7 天')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
                .width('100%')
                .margin({ top: 26, bottom: 10 })
              Row() {
                ForEach(this.recentReadingDays(), (day: DailyReadingRecord) => {
                  Column() {
                    Text(`${Math.floor(day.readingMillis / 60000)}`)
                      .fontSize(11)
                      .fontColor($r('app.color.ui_text_secondary'))
                    Blank()
                      .width(18)
                      .height(Math.min(100, Math.max(4, Math.floor(day.readingMillis / 60000) * 3)))
                      .backgroundColor(this.accent())
                      .borderRadius({ topLeft: 6, topRight: 6 })
                      .margin({ top: 5 })
                    Text(day.date)
                      .fontSize(11)
                      .fontColor($r('app.color.ui_text_secondary'))
                      .margin({ top: 6 })
                  }
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.End)
                }, (day: DailyReadingRecord) => day.date)
              }
              .height(150)
              .width('100%')
              .alignItems(VerticalAlign.Bottom)
              .padding({ left: 4, right: 4 })
            }.width('100%')
          }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
        } else if (this.utilityPage === 'imports') {
          this.importHistory()
        } else if (this.utilityPage === 'history') {
          if (this.readHistory().length) {
            Button('清空本机最近阅读').fontSize(14).fontColor($r('app.color.ui_text_error'))
              .height(42).backgroundColor(Color.Transparent).onClick(()=>this.clearLocalLog(true))
          }
          if (this.readHistory().length === 0) {
            Text('还没有阅读记录')
              .fontSize(16)
              .fontColor($r('app.color.ui_text_muted'))
              .margin({ top: 36, bottom: 36 })
          } else {
            List({ space: 4 }) {
              ForEach(this.readHistory(), (book: BookRecord) => {
                ListItem() {
                  Row() {
                    Column() {
                      Text((this.selecting ? (this.selectedIds.includes(book.id) ? '☑  ' : '☐  ') : '') + book.title)
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor($r('app.color.ui_text_primary'))
                        .maxLines(1)
                      Text(ShelfService.comic(book) ? ShelfService.comicProgress(book) : `进度 ${book.currentChapterIndex + 1}/${book.totalChapters} · ${this.chapterProgress(book)}%`)
                        .fontSize(13)
                        .fontColor($r('app.color.ui_text_secondary'))
                        .margin({ top: 5 })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    Text('›').fontSize(26).fontColor($r('app.color.ui_text_muted'))
                  }
                  .height(66)
                  .width('100%')
                  .padding({ left: 4, right: 4 })
                  .onClick(() => {
                    this.closeUtility();
                    setTimeout((): void => {
                      this.openBook(book);
                    }, 180);
                  })
                }
              }, (book: BookRecord) => this.bookRenderKey(book))
            }
            .height(480)
            .width('100%')
            .margin({ top: 14 })
          }
        } else if (this.utilityPage === 'goal') {
          Scroll() {
            Column() {
              Text(`${this.snapshot.readingGoalMinutes} 分钟`)
                .fontSize(36)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.accent())
                .margin({ top: 38 })
              Text('每天留一点时间给阅读')
                .fontSize(14)
                .fontColor($r('app.color.ui_text_secondary'))
                .margin({ top: 6, bottom: 24 })
              Slider({ value: this.snapshot.readingGoalMinutes, min: 5, max: 180, step: 5 })
                .selectedColor(this.accent())
                .onChange((value: number) => {
                  const changed = JSON.parse(JSON.stringify(this.snapshot)) as LibrarySnapshot;
                  changed.readingGoalMinutes = Math.round(value);
                  this.snapshot = LibraryStore.normalizeSnapshot(changed);
                  this.saveView();
                })
              Row() {
                ForEach([15, 30, 60, 90], (minutes: number) => {
                  Text(`${minutes}分`)
                    .fontSize(14)
                    .fontColor(this.snapshot.readingGoalMinutes === minutes ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(40)
                    .borderRadius(20)
                    .backgroundColor(this.snapshot.readingGoalMinutes === minutes ? this.accent() : $r('app.color.ui_surface_button'))
                    .margin({ right: minutes < 90 ? 8 : 0 })
                    .onClick(() => {
                      this.snapshot.readingGoalMinutes = minutes;
                      if (!this.saveAndRefresh()) return;
                    })
                })
              }
              .width('100%')
              .margin({ top: 24, bottom: 28 })
            }.width('100%')
          }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
        } else if (this.utilityPage === 'category') {
          Row({space:10}) {
            Button('书架分组').layoutWeight(1).height(46).borderRadius(14).fontColor(this.accent())
              .backgroundColor(InkTheme.soft(this.colorIndex)).onClick(()=>this.shelfAction('groups'))
            Button('管理书架').layoutWeight(1).height(46).borderRadius(14).fontColor(this.accent())
              .backgroundColor(InkTheme.soft(this.colorIndex)).onClick(()=>{this.closeUtility();this.shelfAction('select')})
          }.width('100%')
          List({ space: 4 }) {
            ForEach(['全部', '正在阅读', '已读完'].concat(this.customCategories()), (category: string) => {
              ListItem() {
                Row() {
                  Text(category)
                    .fontSize(16)
                    .fontColor($r('app.color.ui_text_primary'))
                    .layoutWeight(1)
                  Text(this.categoryFilter === category ? '✓' : '')
                    .fontSize(18)
                    .fontColor(this.accent())
                }
                .height(54)
                .width('100%')
                .padding({ left: 6, right: 6 })
                .onClick(() => {
                  this.filterCategory(category);
                  this.closeUtility();
                })
              }
            }, (category: string) => category)
          }
          .height(420)
          .width('100%')
          .margin({ top: 12 })
        } else if (this.utilityPage === 'added') {
          if (this.snapshot.books.length === 0) {
            Text('书架还没有书')
              .fontSize(16)
              .fontColor($r('app.color.ui_text_muted'))
              .margin({ top: 36, bottom: 36 })
          } else {
            List({ space: 4 }) {
              ForEach(this.snapshot.books.slice().sort((left: BookRecord, right: BookRecord) =>
                right.createdAt - left.createdAt), (book: BookRecord) => {
                ListItem() {
                  Column() {
                    Text((this.selecting ? (this.selectedIds.includes(book.id) ? '☑  ' : '☐  ') : '') + book.title)
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.ui_text_primary'))
                      .width('100%')
                    Text(`${book.fileType.toUpperCase()} · ${ShelfService.countLabel(book)} · ${this.localDateKey(book.createdAt)}`)
                      .fontSize(13)
                      .fontColor($r('app.color.ui_text_muted'))
                      .width('100%')
                      .margin({ top: 5 })
                  }
                  .height(64)
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
              }, (book: BookRecord) => this.bookRenderKey(book))
            }
            .height(420)
            .width('100%')
            .margin({ top: 12 })
          }
        } else if (this.utilityPage === 'background') {
          Scroll() {
            Column() {
              Text(`背景透明度 ${Math.round(this.backgroundOpacity * 100)}%`)
                .fontSize(16)
                .fontColor($r('app.color.ui_text_primary'))
                .width('100%')
                .margin({ top: 26, bottom: 12 })
              Slider({ value: this.backgroundOpacity, min: 0.15, max: 0.95, step: 0.05 })
                .selectedColor(this.accent())
                .onChange((value: number) => this.backgroundOpacity = value)
              Row() {
                ForEach([0.3, 0.5, 0.7, 0.9], (alpha: number) => {
                  Text(`${Math.round(alpha * 100)}%`)
                    .fontSize(14)
                    .fontColor(Math.abs(this.backgroundOpacity - alpha) < 0.01 ? Color.White : $r('app.color.ui_text_primary'))
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(40)
                    .borderRadius(20)
                    .backgroundColor(Math.abs(this.backgroundOpacity - alpha) < 0.01 ? InkTheme.fill(this.colorIndex) : InkTheme.soft(this.colorIndex))
                    .margin({ right: alpha < 0.9 ? 8 : 0 })
                    .onClick(() => this.backgroundOpacity = alpha)
                })
              }
              .width('100%')
              .margin({ top: 22, bottom: 24 })
            }.width('100%')
          }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
        } else if (this.utilityPage === 'online') {
          Text('使用与安卓版本相同的在线书源规则，选择结果后会下载全部章节并直接加入书架。')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 20, bottom: 14 })
          TextInput({ text: this.onlineKeyword, placeholder: '书名或作者' })
            .height(50)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .onChange((value: string) => this.onlineKeyword = value)
          Button(this.onlineBusy ? '搜索中…' : '开始搜索')
            .width('100%')
            .height(48)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .margin({ top: 14, bottom: 10 })
            .enabled(!this.onlineBusy && this.onlineDownloadingUrl.length === 0)
            .onClick((): void => {
              this.searchOnline();
            })
          if (this.onlineStatus.length > 0) {
            Text(this.onlineStatus)
              .fontSize(13)
              .fontColor(this.onlineStatus.startsWith('下载失败') || this.onlineStatus.startsWith('搜索失败') ? '#B74434' : '#5E6862')
              .width('100%')
              .margin({ top: 4, bottom: 8 })
          }
          if (this.onlineResults.length > 0) {
            List({ space: 8 }) {
              ForEach(this.onlineResults, (result: OnlineBookResult) => {
                ListItem() {
                  Column() {
                    Row() {
                      Column() {
                        Text(result.bookName)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor($r('app.color.ui_text_primary'))
                          .maxLines(1)
                        Text(`${result.author.length > 0 ? result.author : '未知作者'} · ${result.sourceName}`)
                          .fontSize(12)
                          .fontColor($r('app.color.ui_text_secondary'))
                          .margin({ top: 4 })
                          .maxLines(1)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      Button(this.onlineDownloadingUrl === result.url ? '下载中' : '下载')
                        .height(36)
                        .fontSize(13)
                        .fontColor($r('app.color.ui_text_on_accent'))
                        .backgroundColor(this.accent())
                        .enabled(this.onlineDownloadingUrl.length === 0 && !this.onlineBusy)
                        .onClick((): void => {
                          this.downloadOnline(result);
                        })
                    }
                    .width('100%')
                    if (result.latestChapter.length > 0) {
                      Text(`最新：${result.latestChapter}`)
                        .fontSize(12)
                        .fontColor($r('app.color.ui_text_muted'))
                        .maxLines(1)
                        .width('100%')
                        .margin({ top: 6 })
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor($r('app.color.ui_surface_subtle'))
                  .borderRadius(12)
                }
              }, (result: OnlineBookResult) => `${result.sourceId}_${result.url}`)
            }
            .height(390)
            .width('100%')
            .margin({ top: 6 })
          }
        } else if (this.utilityPage === 'accounts') {
          PlatformAccountsSheet({
            tint: this.accent(),
            onOpenFanqieLogin: (): void => this.openFanqieLogin(),
            onDisabled: (): void => {
              this.fanqieWebEnabled = FanqieWeb.enabled(this.context());
            },
            onClose: (): void => this.closeUtility()
          })
        } else if (this.utilityPage === 'cropAvatar') {
          Scroll() {
            AvatarCrop({source:this.avatarDraft,tint:this.accent(),apply:(file:string)=>this.acceptPortrait(file)})
          }.width('100%').constraintSize({maxHeight:'76%'})
        } else if (this.utilityPage === 'cache') {
          Scroll() {
          Column({ space: 12 }) {
            Column() {
              InkRow({symbol:24,label:'清空最近阅读',compact:true,run:()=>this.clearLocalLog(true)})
              InkRow({symbol:6,label:'清空导入历史',compact:true,run:()=>this.clearLocalLog(false)})
              InkRow({symbol:4,label:'清理旧头像',compact:true,last:true,run:()=>this.oldPortraits()})
            }.width('100%').borderRadius(18).clip(true)
            Text('清理缓存不会删除书架上的书籍、阅读进度、书签、笔记或 WebDAV 配置。')
              .fontSize(14)
              .lineHeight(21)
              .fontColor($r('app.color.ui_text_secondary'))
              .width('100%')
            Column({ space: 6 }) {
              Text('在线章节缓存')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Text(`当前 ${this.cacheSummary.entries} 个章节缓存 · ${this.formatBytes(this.cacheSummary.bytes)}`)
                .fontSize(13)
                .fontColor($r('app.color.ui_text_secondary'))
              Button('清除在线章节缓存')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.ui_text_on_accent'))
                .backgroundColor(this.accent())
                .borderRadius(10)
                .margin({ top: 6 })
                .onClick((): void => this.clearOnlineChapterCache())
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(14)

            Column({ space: 10 }) {
              Text('漫画存储').fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
              ForEach(this.comicSpace,(row: ComicSpace) => {
                Row({space: 8}) {
                  Column({space: 4}) {
                    Text(row.source === 'local' ? '本地导入 · ' + row.pages + ' 页' : row.source)
                      .fontSize(14).fontColor($r('app.color.ui_text_primary'))
                    Text((row.source === 'local' ? '本地副本 ' : '缓存 ') + this.formatBytes(row.bytes) +
                      (row.offline ? ' · 已离线 ' + this.formatBytes(row.offline) : ''))
                      .fontColor($r('app.color.ui_text_secondary')).fontSize(12)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  if (row.source !== 'local' && row.bytes > 0) {
                    Button('清缓存').height(34).fontSize(13).onClick((): void => {
                      const amount = new ComicStorage(this.context()).clear(row.source);
                      this.refreshCacheSummary();
                      this.getUIContext().getPromptAction().showToast({ message:'已清理 ' + this.formatBytes(amount) + '，离线文件仍保留' });
                    })
                  }
                }.width('100%')
              },(v: ComicSpace): string => v.source + '_' + v.bytes + '_' + v.offline)
            }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
              .backgroundColor($r('app.color.ui_surface_subtle')).borderRadius(14)
            Column({ space: 6 }) {
              Text('其他临时缓存')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Text(`网页与临时文件 · ${this.formatBytes(this.browserCacheBytes)}（不退出番茄登录）`)
                .fontSize(13)
                .fontColor($r('app.color.ui_text_secondary'))
              Button('清除临时缓存')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.ui_text_primary'))
                .backgroundColor($r('app.color.ui_surface_button'))
                .borderRadius(10)
                .margin({ top: 6 })
                .onClick((): void => this.clearTemporaryCache())
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(14)
          }
          .width('100%')
          .padding({ top: 14, bottom: 16 })
          }.width('100%').constraintSize({ maxHeight:'72%' })
        } else if (this.utilityPage === 'versions') {
          VersionPanel({tint:this.accent()})
        } else if (this.utilityPage === 'guides') {
          Scroll() {
          Column() {
            this.HomeAction('完整新手教程','从导航开始，包括所有新增功能',() => this.replayOnboarding('intro'))
            this.HomeAction('书架与导出','分组、排序、原文件和离线格式转换',() => this.replayOnboarding('shelf'))
            this.HomeAction('在线小说','先试读、再下载，检查书源更新',() => this.replayOnboarding('novel'))
            this.HomeAction('漫画与插画','搜索、收藏与离线文件',() => this.replayOnboarding('manga'))
            this.HomeAction('WebDAV 云端书架','选书、分配设备和停止同步',() => this.replayOnboarding('cloud'))
            this.HomeAction('文字阅读','在下次打开文字书时重看',() => this.replayOnboarding('reader'))
            this.HomeAction('漫画阅读','在下次打开本机或在线漫画时重看',() => this.replayOnboarding('comic'))
          }.width('100%')
          }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
        } else if (this.utilityPage === 'licenses') {
          OpenSourcePanel({
            tint: this.accent(),
            onOpenUrl: (url: string): void => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/Browser', params: { initialUrl: url } });
            },
            onClose: (): void => this.closeUtility()
          })
        } else if (this.utilityPage === 'fanqie') {
          FanqieSettings({ tint:this.accent() })
        } else if (this.utilityPage === 'profile') {
          Scroll() {
            Column() {
              Row({ space: 14 }) {
                if (this.hasAvatar()) {
                  Image(`file://${this.snapshot.avatarPath}`)
                    .width(64)
                    .height(64)
                    .borderRadius(32)
                    .objectFit(ImageFit.Cover)
                    .clip(true)
                } else {
                  Text(this.snapshot.userName.length > 0 ? this.snapshot.userName.substring(0, 1) : '默')
                    .fontSize(24)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ui_text_on_accent'))
                    .textAlign(TextAlign.Center)
                    .width(64)
                    .height(64)
                    .borderRadius(32)
                    .backgroundColor(this.accent())
                }
                Column({ space: 8 }) {
                  Button('选择头像')
                    .height(36)
                    .fontSize(14)
                    .fontColor($r('app.color.ui_text_on_accent'))
                    .backgroundColor(this.accent())
                    .borderRadius(10)
                    .onClick((): void => {
                      this.pickAvatar();
                    })
                  if (this.hasAvatar()) {
                    Text('恢复默认头像')
                      .fontSize(13)
                      .fontColor($r('app.color.ui_text_secondary'))
                      .onClick((): void => this.clearAvatar())
                  }
                }
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .margin({ top: 18 })
              TextInput({ text: this.profileNameDraft, placeholder: '昵称' })
                .height(50)
                .fontSize(16)
                .fontColor($r('app.color.ui_text_primary'))
                .placeholderColor($r('app.color.ui_text_muted'))
                .caretColor(this.accent())
                .backgroundColor($r('app.color.ui_surface_subtle'))
                .borderRadius(12)
                .margin({ top: 20 })
                .onChange((value: string) => this.profileNameDraft = value)
              Button('保存昵称')
                .width('100%')
                .height(46)
                .fontColor($r('app.color.ui_text_on_accent'))
                .backgroundColor(this.accent())
                .margin({ top: 12 })
                .onClick(() => this.saveProfile())
              Button('使用指南与新手教程')
                .width('100%')
                .height(46)
                .fontColor($r('app.color.ui_text_primary'))
                .backgroundColor($r('app.color.ui_surface_button'))
                .margin({ top: 12 })
                .onClick(() => this.openUtility('guides'))
              Button('开源说明与许可')
                .width('100%')
                .height(46)
                .fontColor($r('app.color.ui_text_primary'))
                .backgroundColor($r('app.color.ui_surface_button'))
                .margin({ top: 12 })
                .onClick(() => this.openUtility('licenses'))
              Button('清除阅读统计')
                .width('100%')
                .height(46)
                .fontColor($r('app.color.ui_text_error'))
                .backgroundColor($r('app.color.ui_surface_error'))
                .margin({ top: 12 })
                .onClick(() => this.confirmClearReadingStats())
              Text('Zeroria HarmonyOS\n小说与漫画阅读、离线导出、云端书架和本机恢复。')
                .fontSize(14)
                .fontColor($r('app.color.ui_text_secondary'))
                .textAlign(TextAlign.Center)
                .width('100%')
                .margin({ top: 24, bottom: 12 })
            }.width('100%')
          }.width('100%').constraintSize({maxHeight:'70%'}).scrollBar(BarState.Auto)
        } else if (this.utilityPage === 'book') {
          this.bookManagement()
        }
      }
      .width('94%').constraintSize({maxWidth:660})
      .padding({ left:16,right:16,top:10,bottom:22 })
      .backgroundColor($r('app.color.ui_page_background'))
      .borderRadius(26).margin({bottom:12})
      .shadow({radius:12,color:'#24000000',offsetY:3})
      .opacity(this.utilityProgress)
      .translate({ y: this.panelTravel*(1-this.utilityProgress)+'%' })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private selectionAction(title: string, action: () => void) {
    Button(title,{type:ButtonType.Normal}).fontSize(15).fontWeight(FontWeight.Bold)
      .padding({left:10,right:10}).height(48).constraintSize({minWidth:title.length > 2 ? 88 : 58})
      .borderRadius(14).backgroundColor(Color.Transparent).fontColor(Color.White).onClick(action)
  }

  @Builder
  private ReaderSelectionMenu() {
    Column() {
      Row() {
        this.selectionAction(this.readerSelectionHasMark() ? '删除标记' : '标记', () => {
          if (this.readerSelectionHasMark()) this.deleteReaderMarks();
          else this.readerSelectionColorVisible = !this.readerSelectionColorVisible;
        })
        this.selectionAction('复制', () => { this.copyReaderSelection(); })
        this.selectionAction('评论', () => this.commentReaderSelection())
      }
      if (this.readerSelectionColorVisible) {
        Row() {
          ForEach(['#FF8A8A', '#FFE08A', '#7AB7FF', '#7ED68A', '#FF9BC8'], (color: string, index: number) => {
            Button({type:ButtonType.Normal}) {
              Row().width(26).height(7).borderRadius(4).backgroundColor(color)
            }.height(48).width(48).padding(0).backgroundColor(Color.Transparent).borderRadius(14)
              .accessibilityText(['红色','黄色','蓝色','绿色','粉色'][index] + '下划线')
              .onClick((): void => this.saveReaderMark(color))
          }, (color: string): string => color)
        }.transition(TransitionEffect.translate({y:8}).combine(TransitionEffect.OPACITY)
          .animation({duration:190,curve:Curve.EaseOut}))
      }
    }.backgroundColor(InkTheme.panel(this.colorIndex)).padding({left:6,right:6,top:4,bottom:4})
      .border({radius:22,width:0.6,color:'#35FFFFFF'}).shadow({radius:10,color:'#44000000',offsetY:4})
  }

  private noteDate(timestamp: number): string {
    if (!timestamp) return '';
    const date = new Date(timestamp);
    return String(date.getMonth()+1).padStart(2,'0') + '-' + String(date.getDate()).padStart(2,'0') + ' ' +
      String(date.getHours()).padStart(2,'0') + ':' + String(date.getMinutes()).padStart(2,'0');
  }

  @Builder
  private drawerCard(title: string, detail: string, summary: string, action: () => void) {
    Column() {
      Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
        .textOverflow({overflow:TextOverflow.Ellipsis}).maxLines(1).width('100%')
      Text(detail).fontSize(12).fontColor($r('app.color.ui_text_muted')).margin({top:4}).width('100%')
      Text(summary).fontSize(14).fontColor($r('app.color.ui_text_primary')).lineHeight(20)
        .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).margin({top:6}).width('100%')
    }.width('100%').padding(14).margin({bottom:10}).backgroundColor($r('app.color.ui_surface'))
      .border({width:0.6,color:$r('app.color.ui_border'),radius:16})
      .stateStyles({pressed:{.backgroundColor($r('app.color.ui_surface_subtle'))}})
      .accessibilityGroup(true).onClick(action)
  }

  @Builder
  private emptyDrawer(icon: number, label: string) {
    Column({space:12}) {
      InkIcon({symbol:icon,side:32,tint:$r('app.color.ui_text_muted')})
      Text(label).fontSize(16).fontColor($r('app.color.ui_text_muted'))
    }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      .transition(TransitionEffect.translate({y:8}).combine(TransitionEffect.OPACITY)
        .animation({duration:190,curve:Curve.EaseOut}))
  }

  private reply(note: NoteRecord): void {
    this.replyId = note.id;
    this.noteSelectedText = note.selectedText;
    this.noteSelectionStart = note.textStartOffset;
    this.noteSelectionEnd = note.textEndOffset;
    this.noteDraft = '';
  }

  @Builder
  private commentLine(note: NoteRecord, nested: boolean) {
    Column({space:6}) {
      Text(ReaderNotes.display(note.noteText)).fontSize(16).lineHeight(24)
        .fontColor($r('app.color.ui_text_primary')).width('100%')
        .onClick(() => this.openNoteEditor(this.noteParagraphIndex,note))
      Row() {
        Text(this.noteDate(note.createdAt)).fontSize(12).fontColor($r('app.color.ui_text_muted')).layoutWeight(1)
        Button('编辑').fontSize(13).height(38).backgroundColor(Color.Transparent).fontColor(this.accent())
          .onClick(() => this.openNoteEditor(this.noteParagraphIndex,note))
        if (!nested && !ReaderNotes.parent(note.noteText)) {
          Button('回复').fontSize(13).height(38).fontColor(this.accent()).backgroundColor(Color.Transparent)
            .onClick(() => this.reply(note))
        }
      }.width('100%')
    }.width('100%').padding({left:nested ? 24 : 0,top:6})
  }

  @Builder
  private threadCard(thread: NoteThread) {
    Column() {
      this.commentLine(thread.parent,false)
      if (thread.replies.length) {
        Button(this.openThreads.includes(thread.parent.id) ? '收起回复' : '展开 ' + thread.replies.length + ' 条回复')
          .height(40).fontSize(14).fontColor(this.accent()).backgroundColor(Color.Transparent)
          .onClick(() => {
            const id = thread.parent.id;
            this.getUIContext().animateTo({duration:200,curve:Curve.EaseOut},() => {
              this.openThreads = this.openThreads.includes(id) ? this.openThreads.filter((v):boolean => v !== id) :
                this.openThreads.concat(id);
            });
          })
        if (this.openThreads.includes(thread.parent.id)) {
          ForEach(thread.replies,(r:NoteRecord) => { this.commentLine(r,true) },(r:NoteRecord):string => r.id)
        }
      }
    }.width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(16)
      .padding({left:14,right:14,top:6,bottom:6}).margin({bottom:8})
  }


  @Builder
  private readerCommentEditor() {
    Column().width('100%').height('100%').backgroundColor('#66000000')
      .opacity(this.noteProgress).onClick(() => this.closeNoteEditor())
    Column() {
      Row() {
        Text(this.editingNoteId ? '编辑笔记' : this.replyId ? '回复评论' : '全部评论  ' + this.notesAt(this.noteParagraphIndex).length)
          .fontSize(21).fontWeight(FontWeight.Bold).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
        Button({type:ButtonType.Normal}) {
          InkIcon({symbol:8,side:20,tint:$r('app.color.ui_text_primary')})
        }.height(48).width(48).padding(0).borderRadius(14).accessibilityText('关闭评论')
          .backgroundColor(Color.Transparent).onClick(() => this.closeNoteEditor())
      }.width('100%')
      if (!this.editingNoteId) {
        if (!this.notesAt(this.noteParagraphIndex).length) {
          Text('还没有评论').fontColor($r('app.color.ui_text_muted')).fontSize(15)
            .layoutWeight(1).textAlign(TextAlign.Center).width('100%')
        } else {
          List() {
            ForEach(ReaderNotes.group(this.notesAt(this.noteParagraphIndex)),(thread: NoteThread) => {
              ListItem() { this.threadCard(thread) }
            },(thread: NoteThread):string => thread.parent.id + ':' + thread.parent.updatedAt + ':' + thread.replies.length)
          }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
        }
      } else {
        Text(this.noteSelectedText || this.paragraphs()[this.noteParagraphIndex] || '')
          .fontSize(14).fontColor($r('app.color.ui_text_secondary')).maxLines(3)
          .width('100%').textOverflow({overflow:TextOverflow.Ellipsis}).margin({top:8,bottom:12})
      }
      Row({space:8}) {
        TextArea({text:this.noteDraft,placeholder:this.editingNoteId ? '记录你的想法…' : '写下评论'})
          .maxLength(2000).fontSize(16).layoutWeight(1).constraintSize({minHeight:48,maxHeight:this.editingNoteId ? 120 : 88})
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface')).borderRadius(14)
          .onChange((value: string) => this.noteDraft = value)
        Button(this.editingNoteId ? '保存' : this.replyId ? '回复' : '发布',{type:ButtonType.Normal})
          .height(48).fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14)
          .fontColor(Color.White).backgroundColor(InkTheme.fill(this.colorIndex))
          .enabled(this.noteDraft.trim().length > 0).onClick(() => this.saveNote())
      }.width('100%').padding({top:8})
      if (this.editingNoteId) {
        Button('删除',{type:ButtonType.Normal}).width('100%').height(48).fontSize(15).borderRadius(14)
          .fontColor($r('app.color.ui_text_error')).backgroundColor($r('app.color.ui_surface_error'))
          .margin({top:12}).onClick(() => InkDialog.show(this.getUIContext(),{
            title:'删除这条笔记？',message:'只删除当前内容。已有回复会单独保留。',primaryButton:{value:'取消',action:()=>{}},
            secondaryButton:{value:'删除',action:()=>this.deleteEditingNote()}
          }))
      }
    }.width('100%').height(this.editingNoteId ? undefined : '62%')
      .padding({left:16,right:16,top:6,bottom:22}).backgroundColor($r('app.color.ui_page_background'))
      .borderRadius({topLeft:26,topRight:26}).position({left:0,bottom:0})
      .opacity(this.noteProgress).translate({y:(1-this.noteProgress)*32})
  }

  private currentPageBodyText(): string {
    const fullText = this.readerCurrentPageText;
    if (this.readerPageIndex !== 0) {
      return fullText;
    }
    const titleLength = Math.min(fullText.length, this.currentChapter().title.length);
    return fullText.substring(titleLength).replace(/^\n+/, '');
  }

  private currentPageBodyAbsoluteStart(): number {
    const fullText = this.readerCurrentPageText;
    const body = this.currentPageBodyText();
    const localStart = body.length === 0 ? Math.min(fullText.length, this.currentChapter().title.length) :
      Math.max(0, fullText.indexOf(body, Math.min(fullText.length, this.currentChapter().title.length)));
    return this.currentPageAbsoluteStart() + localStart;
  }

  private currentSelectablePageText(): string {
    return this.readerPageIndex === 0 ? this.currentPageBodyText() : this.readerCurrentPageText;
  }

  private currentSelectablePageAbsoluteStart(): number {
    return this.readerPageIndex === 0 ? this.currentPageBodyAbsoluteStart() : this.currentPageAbsoluteStart();
  }

  private pagedRuns(): ReaderTextSegment[] {
    const segments = this.readerTextSegments(this.currentSelectablePageText(),
      this.currentSelectablePageAbsoluteStart(),this.chapterIndex);
    if (this.readerGap <= 0) return segments;
    const runs: ReaderTextSegment[] = [];
    for (const segment of segments) {
      for (const run of ReaderTypography.runs(segment.text,this.readerGap)) {
        runs.push(new ReaderTextSegment(run,segment.marked,segment.color));
      }
    }
    return runs;
  }

  @Builder
  private PagedText() {
    Text(undefined, { controller: this.currentPagedTextController() }) {
      ForEach(this.pagedRuns(),(segment: ReaderTextSegment) => {
        if (segment.text === '\n') {
          Span(segment.text).lineHeight(this.readerGap).fontSize(1)
        } else if (segment.marked) {
          Span(segment.text).lineHeight(ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight))
            .decoration({type:TextDecorationType.Underline,color:segment.color})
        } else {
          Span(segment.text).lineHeight(ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight))
        }
      }, (segment: ReaderTextSegment,index: number): string =>
        index + '_' + segment.marked + '_' + segment.color + '_' + segment.text)
    }
    .fontSize(this.readerTextSize).fontFamily(this.fontName())
    .fontColor(this.readerTextColor())
    .width('100%')
    .id(`reader_page_${this.chapterIndex}_${this.readerPageIndex}_${this.currentSelectablePageAbsoluteStart()}`)
    .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE)
    .copyOption(CopyOptions.LocalDevice)
    .bindSelectionMenu(TextSpanType.TEXT, this.ReaderSelectionMenu, TextResponseType.LONG_PRESS, {
      onAppear: (): void => this.showReaderSelectionMenu(),
      onDisappear: (): void => this.hideReaderSelectionMenu()
    })
    .onTextSelectionChange((selectionStart: number, selectionEnd: number): void => {
      this.updateReaderSelection(this.currentSelectablePageText(), this.currentSelectablePageAbsoluteStart(),
        this.currentPagedTextController(), selectionStart, selectionEnd);
    })
  }

  @Builder
  private PagedLayer(target: boolean) {
    Column() {
      if (this.pageLayerIndex(target) === 0 && this.pageLayerChapter(target) >= 0 &&
        this.pageLayerChapter(target) < this.chapters.length) {
        Text(this.chapters[this.pageLayerChapter(target)].title)
          .fontSize(this.readerTextSize + 3)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.readerTextColor())
          .textAlign(TextAlign.Center)
          .width('100%')
          .margin({ bottom: 44 })
      }
      if (target) {
        ReaderPageText({
          glyphs:ReaderTypography.display(this.pageLayerIndex(true) === 0 ?
            this.pageLayerText(true).slice(this.chapters[this.pageLayerChapter(true)]?.title.length ?? 0).replace(/^\n+/, '') :
            this.pageLayerText(true),this.readerIndent),
          fontPoints:this.readerTextSize,face:this.fontName(),ink:this.readerTextColor(),gap:this.readerGap,
          line:ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight)
        })
      } else {
        this.PagedText()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: this.readerHorizontalPadding(), right: this.readerHorizontalPadding(),
      top: this.readerSafeTop(), bottom: 60 })
    .backgroundColor(this.readerBackground())
    .opacity(this.pageLayerOpacity(target))
    .translate({ x: this.pageLayerTranslation(target) })
    .scale({x:!this.curl ? 1 : target ? 0.96 + 0.04*this.pageDragProgress() : 1 - 0.08*this.pageDragProgress(),y:1})
    .rotate({x:0,y:1,z:0,centerX:this.pageDragDirection < 0 ? '0%' : '100%',centerY:'50%',perspective:1200,
      angle:!this.curl || !this.pageDragActive ? 0 : this.pageDragDirection *
        (target ? -8*(1-this.pageDragProgress()) : 10*this.pageDragProgress())})
    .accessibilityLevel(target ? 'no-hide-descendants' : 'auto')
    .hitTestBehavior(target ? HitTestMode.None : HitTestMode.Default)
  }

  @Builder
  private PagedReader() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.pageDragActive) {
        this.PagedLayer(true)
      }

      this.PagedLayer(false)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(1)
    .clip(true)
    .onAreaChange((oldArea: Area, area: Area): void => {
      const width = Number(area.width);
      const height = Number(area.height);
      if (width > 0 && height > 0 && (Math.abs(width - this.readerViewportWidth) > 1 ||
        Math.abs(height - this.readerViewportHeight) > 1)) {
        this.readerViewportWidth = width;
        this.readerViewportHeight = height;
        this.rebuildReaderPages();
      }
    })
    .onTouch((event: TouchEvent): void => {
      this.handlePagedTouch(event);
    })
  }

  @Builder
  private ReaderTopControls() {
    ReaderTopBar({
      title: this.isComicBook() ? this.currentBookTitle() : this.currentChapter().title,
      top: this.readerControlsTop(),
      systemStatus: this.isComicBook() && this.readerControlsVisible,
      back: (): void => { if (this.readerControlsVisible) this.closeReader(); }
    }).width('100%').position({x:0,y:0}).opacity(this.readerControlsProgress)
      .translate({y:(this.readerControlsProgress - 1) * 20})
      .accessibilityLevel(this.readerControlsVisible ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.readerControlsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  private async comicTool(kind: string): Promise<void> {
    if (!this.readerControlsVisible || this.showSettings || this.showCatalog) return;
    if (kind === 'contents') { this.handleReaderNavigation(0); return; }
    if (kind === 'settings') { this.openSettings(); return; }
    if (kind !== 'mode') return;
    const id = this.currentBookId;
    const selected = await comicChoice(this.getUIContext(),'阅读模式',COMIC_MODES,ComicDisplay.modeIndex(this.comicOptions));
    if (selected < 0 || id !== this.currentBookId || this.page !== 'reader') return;
    ComicDisplay.setMode(this.comicOptions,selected);
    this.persistProgress();
  }

  private comicSeek(index:number):void {
    if (!this.readerControlsVisible || this.showSettings || !this.chapters.length) return;
    this.onComicPageChanged(Math.min(this.chapters.length-1,Math.max(0,index)));
  }

  private toggleComicFavorite(id: string): void {
    const book = this.snapshot.books.find((v: BookRecord): boolean => v.id === id);
    if (!book) return;
    book.favorite = !book.favorite;
    if (!this.saveView()) return;
    this.getUIContext().getPromptAction().showToast({ message:book.favorite ? '已加入收藏' : '已取消收藏' });
    if (this.page !== 'reader') this.reloadLibrary();
  }

  private progressInBook(): number {
    const current = this.isComicBook() ? 1 : this.readerReadMode === 0 ?
      (this.readerPageIndex + 1) / Math.max(1,this.readerPages.length) : this.scrollFraction;
    const total = Math.max(this.chapters.length, this.currentBook()?.totalChapters ?? 0, 1);
    return Math.min(100, (this.chapterIndex + current) * 100 / total);
  }

  private positionText(): string {
    const detail = this.readerReadMode === 0 ? (this.readerPageIndex + 1) + ' / ' + Math.max(1, this.readerPages.length)
      : Math.round(this.progressInBook()) + '%';
    return this.currentChapter().title + '   ·   ' + detail;
  }

  @Builder
  private ReaderBottomControls() {
    ReaderTray({
      progress: this.progressInBook(),
      pageLabel: this.isComicBook() ? (this.chapterIndex + 1) + '/' + this.chapters.length :
        this.readerReadMode === 0 ? (this.readerPageIndex + 1) + '/' + Math.max(1,this.readerPages.length) : '',
      previous: this.isComicBook() ? '上一页' : '上一章', next: this.isComicBook() ? '下一页' : '下一章',
      canPrevious: this.chapterIndex > 0,
      canNext: this.chapterIndex + 1 < this.chapters.length || this.pendingChapters(),
      bookmarked: this.isCurrentBookmarked(), comic: this.isComicBook(), favorite: !!this.currentBook()?.favorite,
      compact: this.readerViewportHeight < 460,
      turn: (direction: number): void => {
        if (!this.readerControlsVisible || this.showSettings) return;
        this.changeChapter(this.chapterIndex + direction);
      },
      action: (index: number): void => {
        if (!this.readerControlsVisible || this.showSettings) return;
        if (index === 4) this.toggleComicFavorite(this.currentBookId);
        else this.handleReaderNavigation(index);
      }
    }).width('100%').padding({left:10,right:10}).position({left:0,bottom:this.readerViewportHeight < 460 ? 16 : 32})
      .opacity(this.showSettings ? 0 : this.readerControlsProgress)
      .translate({y:(1 - this.readerControlsProgress) * 24})
      .accessibilityLevel(this.readerControlsVisible && !this.showSettings ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.readerControlsVisible && !this.showSettings ? HitTestMode.Default : HitTestMode.None)
  }

  private turnReaderKey(event: KeyEvent): boolean {
    if (!this.readerVolume || this.isComicBook() || !this.appInForeground || this.showCatalog || this.showSettings ||
      this.noteEditorVisible || this.onboardingVisible || this.readerSelectionMenuVisible ||
      (event.keyCode !== KeyCode.KEYCODE_VOLUME_UP && event.keyCode !== KeyCode.KEYCODE_VOLUME_DOWN)) return false;
    if (event.type !== KeyType.Down) return true;
    const next = event.keyCode === KeyCode.KEYCODE_VOLUME_DOWN;
    if (this.readerReadMode === 0) this.turnPageByTap(next ? -1 : 1);
    else if (next ? this.readerScroller.isAtEnd() : (this.scrollY() ?? 0) <= 1) this.changeChapter(this.chapterIndex + (next ? 1 : -1));
    else this.readerScroller.scrollPage({next:next,animation:true});
    return true;
  }

  @Builder
  private ReaderPage() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.isComicBook()) {
          ComicReader({
            chapters: this.chapters,
            chapterIndex: $chapterIndex,
            readMode: this.comicOptions.mode, rtl: this.comicOptions.rtl, quality: this.comicOptions.quality,
            fitMode:this.comicOptions.fitMode, showPage:false,
            rotation:this.comicOptions.rotation,keepAwake:this.comicOptions.keepAwake,
            gap: this.comicOptions.gap, trim: this.comicOptions.trim, lightLevel: this.comicOptions.brightness,
            volume: this.comicOptions.volume, speed: this.comicOptions.speed,
            paused: this.readerControlsVisible || this.showCatalog || this.showSettings || this.onboardingVisible,
            onPageReady: (): void => this.comicIntro(),
            backgroundColorValue: this.comicOptions.paper === 1 ? '#F7F6F2' :
              this.comicOptions.paper === 2 ? this.readerBackground() : '#101014',
            textColorValue: this.comicOptions.paper === 1 ? '#24211D' :
              this.comicOptions.paper === 2 ? this.readerTextColor() : '#EAEAEA',
            safeTop: this.readerSafeTop(),
            onToggleControls: (): void => this.toggleReaderControls(),
            onPageChanged: (index: number): void => this.onComicPageChanged(index)
          })
        } else if (this.readerReadMode === 1) {
          Scroll(this.readerScroller) {
          Column() {
            if (this.chapterIndex > 0) {
              Row() {
                Text(`↑ 下拉或点此返回上一章 · ${this.chapters[this.chapterIndex - 1].title}`)
                  .fontSize(13)
                  .fontColor(AppTheme.readerSecondaryTextColor(this.readerFollowSystem ? 0 : this.readerThemeMode, this.readerFollowSystem && this.systemDarkMode))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: this.readerSafeTop(), bottom: 10 })
              .onClick((): void => this.retreatScroll())
            }
            Text(this.currentChapter().title)
              .fontSize(this.readerTextSize + 3)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.readerTextColor())
              .textAlign(TextAlign.Center)
              .width('100%')
              .margin({ top: this.chapterIndex > 0 ? 12 : this.readerSafeTop(), bottom: 44 })
              .onClick(() => this.toggleReaderControls())

            ForEach(this.paragraphs(), (paragraph: string, index: number) => {
              Text(undefined, { controller: this.paragraphTextController(index) }) {
                ForEach(this.readerTextSegments(`　　${paragraph}`, this.paragraphAbsoluteStart(index), this.chapterIndex),
                  (segment: ReaderTextSegment, segmentIndex: number) => {
                    if (segment.marked) {
                      Span(segment.text)
                        .decoration({ type: TextDecorationType.Underline, color: segment.color })
                    } else {
                      Span(segment.text)
                    }
                  }, (segment: ReaderTextSegment, segmentIndex: number): string =>
                    `${this.chapterIndex}_${index}_${segmentIndex}_${segment.text.length}`)
                if (this.notesAt(index).length > 0) {
                  Span(`  ◉ ${this.notesAt(index).length}`)
                    .fontColor('#C58A2D')
                    .fontWeight(FontWeight.Bold)
                }
              }
              .fontSize(this.readerTextSize).fontFamily(this.fontName())
              .fontColor(this.readerTextColor())
              .lineHeight(ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight))
              .width('100%')
              .margin({ bottom: this.readerGap })
              .onVisibleAreaChange([0,0.5], (visible: boolean, ratio: number): void => {
                if (visible && ratio > 0) this.visibleParagraphs.add(index);
                else this.visibleParagraphs.delete(index);
              })
              .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE)
              .copyOption(CopyOptions.LocalDevice)
              .bindSelectionMenu(TextSpanType.TEXT, this.ReaderSelectionMenu, TextResponseType.LONG_PRESS, {
                onAppear: (): void => this.showReaderSelectionMenu(),
                onDisappear: (): void => this.hideReaderSelectionMenu()
              })
              .onTextSelectionChange((selectionStart: number, selectionEnd: number): void => {
                this.updateReaderSelection(`　　${paragraph}`, this.paragraphAbsoluteStart(index),
                  this.paragraphTextController(index), selectionStart, selectionEnd);
              })
              .onClick((): void => {
                if (this.readerSelectionStart >= 0) {
                  this.closeReaderSelection();
                  return;
                }
                const notes = this.notesAt(index);
                if (notes.length > 0) {
                  this.openNoteEditor(index);
                } else {
                  this.toggleReaderControls();
                }
              })
            }, (paragraph: string, index: number) => `${this.chapterIndex}_${index}_${paragraph.length}`)

            if(this.chapterIndex+1<this.chapters.length){
              Column(){
                Text(this.chapters[this.chapterIndex+1].title).fontSize(this.readerTextSize+3).fontWeight(FontWeight.Bold)
                  .fontColor(this.readerTextColor()).textAlign(TextAlign.Center).width('100%')
                  .margin({top:this.readerSafeTop(),bottom:44})
                ForEach(this.paragraphsForChapter(this.chapterIndex+1).slice(0,25),(p:string)=>{
                  Text(ReaderTypography.prefix(this.readerIndent)+p).fontSize(this.readerTextSize).fontFamily(this.fontName()).fontColor(this.readerTextColor())
                    .lineHeight(ReaderTypography.lineBox(this.readerTextSize,this.readerLineHeight)).width('100%').margin({bottom:this.readerGap})
                },(p:string,i:number)=>String(this.chapterIndex+1)+'-'+i+'-'+p.length+'-'+this.readerIndent)
              }.width('100%').constraintSize({minHeight:this.readerViewportHeight+80}).justifyContent(FlexAlign.Start)
                .onAreaChange((_,area)=>{
                  this.nextBoundary = Number(area.position.y);
                  if (this.pendingScrollToBottom && this.nextBoundary > 0) {
                    this.finishRetreatScroll();
                  }
                })
                .onClick(()=>this.changeChapter(this.chapterIndex+1))
            } else {
            Row() {
              Button('上一章')
                .enabled(this.chapterIndex > 0)
                .fontColor(this.readerTextColor())
                .backgroundColor('#00000000')
                .onClick(() => this.changeChapter(this.chapterIndex - 1))
              Blank()
              Button(this.pendingChapters() ? '等待下载' : '完读总结')
                .fontColor(this.readerTextColor())
                .backgroundColor('#00000000')
                .onClick(() => this.changeChapter(this.chapterIndex + 1))
            }
            .width('100%')
            .margin({ top: 24, bottom: 60 })
            }
          }
          .width('100%')
          .padding({ left: this.readerHorizontalPadding(), right: this.readerHorizontalPadding() })
          .onAreaChange((_, area): void => {
            this.scrollBodyHeight = Number(area.height);
            const height = Math.max(this.readerViewportHeight, this.nextBoundary || this.scrollBodyHeight);
            this.scrollFraction = Math.min(1, ((this.scrollY() ?? 0) + this.readerViewportHeight) / height);
          })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onTouch((event: TouchEvent): void => this.handleScrollTouch(event))
        .onDidScroll((_xOffset: number, yOffset: number): void => {
          const currentY = this.scrollY();
          if (currentY === undefined) return;
          const height = Math.max(this.readerViewportHeight, this.nextBoundary || this.scrollBodyHeight);
          this.scrollFraction = Math.min(1, Math.max(0,currentY + this.readerViewportHeight) / height);
          const deltaY = yOffset !== 0 ? yOffset : (currentY - this.lastScrollY);
          this.lastScrollY = currentY;
          this.updateScrollOffset();
          if (ScrollChapterLogic.shouldRetreatByOverscroll(currentY, this.chapterIndex)) {
            this.retreatScroll();
          } else {
            this.advanceScroll(deltaY);
          }
        })
        .onScrollStop(() => {
          this.updateScrollOffset();
          this.persistProgress();
        })
        } else {
          this.PagedReader()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.readerBackground())
      .onAreaChange((oldArea: Area, area: Area): void => {
        const width = Number(area.width);
        const height = Number(area.height);
        if (width > 0 && height > 0 && (Math.abs(width - this.readerViewportWidth) > 1 ||
          Math.abs(height - this.readerViewportHeight) > 1)) {
          this.readerViewportWidth = width;
          this.readerViewportHeight = height;
          if (this.readerReadMode === 0) {
            this.rebuildReaderPages();
          }
        }
      })

      if (!this.isComicBook()) {
        ReaderStatus({positionText:this.positionText(), ink:this.readerTextColor()})
      } else if (this.comicOptions.clock && !this.readerControlsVisible) {
        ReaderStatus({positionText:this.comicOptions.hidePage ? '' : (this.chapterIndex + 1) + ' / ' + this.chapters.length,
          ink:this.comicOptions.paper === 1 ? '#24211D' : this.comicOptions.paper === 2 ? this.readerTextColor() : '#EAEAEA'})
      }
      if (this.isComicBook()) {
        ComicBars({title:this.currentBookTitle(),subtitle:'本地漫画  ·  本地',
          readerLayer:this.showSettings ? 'settings' : this.readerControlsVisible ? 'bar' : '',
          page:this.chapterIndex,count:this.chapters.length,options:$comicOptions,
          activate:(kind:string):void => { this.comicTool(kind); },
          action:():void => { if (this.readerControlsVisible) this.closeReader(); },
          go:(index:number):void => this.comicSeek(index),
          step:(delta:number):void => {
            const unit = this.comicOptions.mode === 2 ? 2 : 1;
            this.comicSeek((Math.floor(this.chapterIndex/unit)+delta)*unit);
          }})
      } else {
        this.ReaderTopControls()
        this.ReaderBottomControls()
      }

      if (this.showCatalog) {
        Row() {
          Column() {
            Row() {
              Text(this.currentBookTitle())
                .fontSize(22).fontWeight(FontWeight.Bold).maxLines(2)
                .textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
                .fontColor($r('app.color.ui_text_primary'))
              if (this.isComicBook()) {
                if (this.drawerTab === 'catalog') {
                  InkTool({symbol:this.pageList ? 2 : 22,plain:true,label:this.pageList ? '缩略图' : '列表',
                    run:()=>{this.pageList = !this.pageList}})
                }
                InkTool({symbol:this.isCurrentBookmarked() ? 23 : 11,plain:true,label:this.isCurrentBookmarked() ? '移除书签' : '添加书签',
                  run:()=>this.toggleBookmark()})
                InkTool({symbol:this.currentBook()?.favorite ? 23 : 36,plain:true,label:this.currentBook()?.favorite ? '取消收藏' : '收藏',
                  run:()=>this.toggleComicFavorite(this.currentBookId)})
              }
            }
            .width('100%').padding({top:this.readerControlsTop(),bottom:16})

            Row() {
              ForEach([['bookmark', '书签'], ['catalog', '目录'], ['note', '笔记']], (tab: Array<string>) => {
                Column() {
                  Text(tab[1])
                    .fontSize(15)
                    .fontWeight(this.drawerTab === tab[0] ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.drawerTab === tab[0] ? this.accent() : $r('app.color.ui_text_muted'))
                  Row()
                    .width(24)
                    .height(3)
                    .borderRadius(2)
                    .backgroundColor(this.drawerTab === tab[0] ? this.accent() : '#00000000')
                    .margin({ top: 12 })
                }
                .layoutWeight(1).height(51).padding({top:16}).justifyContent(FlexAlign.Center)
                .accessibilitySelected(this.drawerTab === tab[0]).onClick(() => this.drawerTab = tab[0])
              }, (tab: Array<string>) => tab[0])
            }
            .height(59).width('100%').padding(4)
            .backgroundColor($r('app.color.ui_surface')).border({radius:18,width:0.6,color:$r('app.color.ui_border')}).margin({bottom:12})

            if (this.drawerTab === 'catalog') {
              if (this.isComicBook() && !this.pageList) {
                Grid(this.catalogScroller) {
                  ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
                    GridItem() {
                      Column({ space: 4 }) {
                        if (this.comicThumbUri(chapter).length > 0) {
                          Image(this.comicThumbUri(chapter))
                            .width('100%')
                            .aspectRatio(0.72)
                            .objectFit(ImageFit.Cover)
                            .borderRadius(8)
                            .border({
                              width: index === this.chapterIndex ? 2 : 0.5,
                              color: index === this.chapterIndex ? this.accent() : $r('app.color.ui_border')
                            })
                        } else {
                          Column() {
                            Text(chapter.title)
                              .fontSize(12)
                              .fontColor($r('app.color.ui_text_secondary'))
                              .maxLines(3)
                              .textAlign(TextAlign.Center)
                          }
                          .width('100%')
                          .aspectRatio(0.72)
                          .justifyContent(FlexAlign.Center)
                          .padding(6)
                          .backgroundColor($r('app.color.ui_surface_subtle'))
                          .borderRadius(8)
                          .border({
                            width: index === this.chapterIndex ? 2 : 0.5,
                            color: index === this.chapterIndex ? this.accent() : $r('app.color.ui_border')
                          })
                        }
                        Text(`${index + 1}`)
                          .fontSize(12)
                          .fontWeight(index === this.chapterIndex ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(index === this.chapterIndex ? this.accent() : $r('app.color.ui_text_secondary'))
                      }
                      .width('100%')
                      .onClick(() => this.changeChapter(index))
                    }
                  }, (chapter: ChapterRecord, index: number) => `thumb_${index}_${chapter.title}`)
                }
                .columnsTemplate('1fr 1fr 1fr')
                .columnsGap(8)
                .rowsGap(10)
                .padding({ left: 14, right: 14, top: 12, bottom: 16 })
                .layoutWeight(1)
                .scrollBar(BarState.On)
                .onAppear(()=>{setTimeout(()=>{if(this.showCatalog && this.drawerTab==='catalog') this.catalogScroller.scrollToIndex(this.chapterIndex,false,ScrollAlign.CENTER)},60)})
              } else {
              List({scroller:this.catalogScroller}) {
                ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
                  ListItem() {
                    Text(this.isComicBook() ? '第 ' + (index+1) + ' 页' : (index + 1) + '   ' + chapter.title)
                    .fontSize(16).fontColor(index === this.chapterIndex ? this.accent() : $r('app.color.ui_text_primary'))
                    .fontWeight(index === this.chapterIndex ? FontWeight.Bold : FontWeight.Normal)
                    .width('100%').constraintSize({minHeight:48}).padding(12).margin({bottom:2})
                    .borderRadius(14).backgroundColor(index === this.chapterIndex ? InkTheme.soft(this.colorIndex) : Color.Transparent)
                    .accessibilitySelected(index === this.chapterIndex)
                    .onClick(() => this.changeChapter(index))
                  }
                }, (chapter: ChapterRecord, index: number) => `${index}_${chapter.title}`)
              }
              .layoutWeight(1)
              .scrollBar(BarState.On).scrollBarWidth(7).scrollBarColor(this.accent())
              .onAppear(()=>{setTimeout(()=>{if(this.showCatalog && this.drawerTab==='catalog') this.catalogScroller.scrollToIndex(this.chapterIndex,false,ScrollAlign.CENTER)},60)})
              }
            } else if (this.drawerTab === 'bookmark') {
              if (this.currentBookmarks().length === 0) {
                this.emptyDrawer(11,'还没有书签')
              } else {
                List() {
                  ForEach(this.currentBookmarks(), (bookmark: BookmarkRecord) => {
                    ListItem() {
                      this.drawerCard(bookmark.chapterTitle,'第 ' + (bookmark.pageIndex + 1) + ' 页',bookmark.summary,
                        () => this.openBookmark(bookmark))
                    }
                  }, (bookmark: BookmarkRecord) => bookmark.id)
                }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
                  .transition(TransitionEffect.translate({y:8}).combine(TransitionEffect.OPACITY)
                    .animation({duration:190,curve:Curve.EaseOut}))
              }
            } else {
              if (this.currentNotes().length === 0) {
                this.emptyDrawer(22,'还没有笔记')
              } else {
                List() {
                  ForEach(this.currentNotes(), (note: NoteRecord) => {
                    ListItem() {
                      this.drawerCard(this.chapters[note.chapterIndex]?.title || '阅读笔记',
                        this.noteDate(note.createdAt),ReaderNotes.display(note.noteText) || note.selectedText,() => this.openDrawerNote(note))
                    }
                  }, (note: NoteRecord) => note.id)
                }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
                  .transition(TransitionEffect.translate({y:8}).combine(TransitionEffect.OPACITY)
                    .animation({duration:190,curve:Curve.EaseOut}))
              }
            }
          }
          .width(Math.min(330, this.readerViewportWidth * 0.88)).height('100%')
          .padding({left:22,right:22,bottom:18})
          .backgroundColor($r('app.color.ui_page_background'))
          .translate({ x: (this.catalogProgress - 1) * Math.min(330,this.readerViewportWidth * 0.88) })
          .parallelGesture(PanGesture({direction:PanDirection.Left,distance:14})
            .onActionUpdate((event: GestureEvent) => {
              this.catalogProgress = Math.max(0,Math.min(1,1 + event.offsetX/Math.min(330,this.readerViewportWidth*0.88)));
              this.catalogScrimProgress = this.catalogProgress;
            })
            .onActionEnd((event: GestureEvent) => {
              if (this.catalogProgress < 0.65 || event.velocityX < -500) this.closeCatalog();
              else this.restoreDrawer();
            })
            .onActionCancel(() => this.restoreDrawer()))
          Blank()
            .layoutWeight(1)
            .height('100%')
            .backgroundColor('#66000000')
            .opacity(this.catalogScrimProgress)
            .onClick(() => this.closeCatalog())
        }
        .width('100%')
        .height('100%')
      }

      if (this.showSettings) {
        Column().width('100%').height('100%').onClick(() => this.closeSettings())
        if (this.isComicBook()) {
          Column() {
            ComicPreferences({ options: $comicOptions, done: (): void => this.closeSettings() })
              .width('100%').height('100%').constraintSize({maxWidth:560})
          }.width('100%').padding({left:10,right:10}).height('90%')
            .position({left:0,bottom:32}).opacity(this.settingsProgress)
            .translate({y:(1 - this.settingsProgress) * 32})
        } else {
          ReaderSettingsSheet({
            mode:this.readerReadMode, fontPoints:this.readerTextSize, line:this.readerLineHeight,
            font:this.readerFont, theme:this.readerThemeMode, spacing:this.readerGap,
            indent:this.readerIndent, marginValue:this.readerPageMargin, curl:this.curl,
            canSplit:this.currentBook()?.fileType.toLowerCase() === 'txt' && !this.currentBook()?.downloadKey,
            change:(key: string, value: number): void => this.changeReaderSetting(key, value),
            done:(): void => this.closeSettings()
          }).width('100%').height(this.readerSettingsPanelHeight())
            .position({ x: 0, y: this.readerSettingsPanelTop() }).opacity(this.settingsProgress)
            .translate({y:(1 - this.settingsProgress) * 32})
        }
      }

      if (this.noteEditorVisible) { this.readerCommentEditor() }
    }
    .width('100%')
    .height('100%')
    .focusable(!this.isComicBook()).defaultFocus(!this.isComicBook())
    .onKeyEvent((event: KeyEvent):boolean => this.turnReaderKey(event))
    .opacity(this.readerProgress)
    .scale({ x: 0.985 + this.readerProgress * 0.015, y: 0.985 + this.readerProgress * 0.015 })
  }

  build() {
    Stack() {
      if (this.libraryBlocked) {
        BlockedShelf({onRetry: (): void => this.startLibrary()})
      } else if (this.page === 'reader') {
        this.ReaderPage();
      } else {
        this.ShelfPage();
      }
      if (this.onboardingVisible) {
        OnboardingOverlay({
          step: this.onboardingStep,
          tint: this.accent(),
          onNext: (): void => this.advanceOnboarding(),
          onPrev: (): void => this.retreatOnboarding(),
          onSkip: (): void => this.skipOnboarding()
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
