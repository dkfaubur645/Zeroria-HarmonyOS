import { StorageIO } from '../data/StorageIO';
import { common } from '@kit.AbilityKit';
import { BookRecord, ComicOptions, LibrarySnapshot } from '../model/Models';
import { LibraryStore } from '../data/LibraryStore';
import { ComicDisplay } from '../data/ComicDisplay';
import { DataCodec } from '../data/DataCodec';
import { ShelfService } from '../data/ShelfService';
import { ComicWork, ComicVisit, ComicSubscription, ComicProfile, ComicSource, ComicIssue, ComicTag, comicKey } from './Comics';
import { PersonalLibrary } from './PersonalLibrary';
import { ComicTransport } from './ComicTransport';

export class ComicLibrary {
  private context: common.UIAbilityContext;
  private directory: string;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.directory = context.filesDir + '/comic-state';
  }

  profile(): ComicProfile {
    const file = this.directory + '/profile.json';
    let exists = false;
    for (const path of [file,file + '.bak']) {
      if (!StorageIO.exists(path)) continue;
      exists = true;
      const text = StorageIO.readText(path);
      try {
        const p = JSON.parse(text) as ComicProfile;
        if (!Array.isArray(p.sources) || !Array.isArray(p.jobs) || !Array.isArray(p.history)) continue;
        const sources = ComicSource.defaults();
        const ordered: ComicSource[] = [];
        for (const item of p.sources) {
          const source = sources.find((s: ComicSource): boolean => s.key === item.key);
          if (!source || ordered.includes(source)) continue;
          source.enabled = item.enabled === true;
          source.aggregate = ['komga','xkcd','mangadex'].includes(item.key) && item.aggregate === true;
          source.latency = item.latency;
          source.message = item.message;
          ordered.push(source);
        }
        p.sources = ordered.concat(sources.filter((s: ComicSource): boolean => !ordered.includes(s)));
        p.artists = p.artists || [];
        p.queries = p.queries || [];
        p.blocked = p.blocked || [];
        p.originals = p.originals || [];
        p.artistLatest = p.artistLatest || {};
        p.artistUnread = p.artistUnread || [];
        return p;
      } catch (_) { /* previous atomic copy */ }
    }
    if (exists) throw new Error('漫画设置损坏，已停止写入，书架和离线文件不受影响');
    return new ComicProfile();
  }

  update(change: (p: ComicProfile) => void): ComicProfile {
    const path = this.directory + '/profile.json';
    const profile = this.profile();
    // The bookshelf backup validator expects a books array. Save the validated
    // comic profile itself so a broken primary never replaces a usable backup.
    const previous = StorageIO.exists(path) ? JSON.stringify(profile) : '';
    change(profile);
    LibraryStore.ensureDirectory(this.directory);
    if (previous) LibraryStore.writeAtomic(path + '.bak', previous);
    LibraryStore.writeAtomic(path, JSON.stringify(profile));
    return profile;
  }

  enabled(site: string): boolean {
    return this.profile().sources.find((v: ComicSource): boolean => v.key === site)?.enabled === true;
  }

  source(site: string,enabled: boolean): void {
    this.update((p: ComicProfile): void => {
      const row = p.sources.find((s: ComicSource): boolean => s.key === site);
      if (row) row.enabled = enabled;
    });
  }

  move(from: number,to: number): void {
    this.update((p: ComicProfile): void => {
      if (from >= 0 && to >= 0 && from < p.sources.length && to < p.sources.length && from !== to) {
        const entry = p.sources.splice(from,1)[0];
        p.sources.splice(to,0,entry);
      }
    });
  }

  follow(id: string,name: string): void {
    ComicTransport.id(id,'pixiv');
    this.update((p: ComicProfile): void => {
      const add = !p.artists.some((a: ComicTag): boolean => a.id === id);
      p.artists = p.artists.filter((a: ComicTag): boolean => a.id !== id);
      if (add) p.artists.unshift(new ComicTag(id,name || '画师 ' + id));
      else {
        p.artistLatest[id] = '';
        p.artistUnread = p.artistUnread.filter((v: string): boolean => v !== id);
      }
    });
  }

  static local(work: ComicWork): ComicWork {
    const copy = JSON.parse(JSON.stringify(work)) as ComicWork;
    copy.location = '';
    if (ComicSource.personal(copy.source)) {
      copy.link = '';
      copy.cover = copy.source === 'komga' ? 'thumbnail:' + copy.id : '';
    }
    return copy;
  }

  static find(s: LibrarySnapshot,key: string): BookRecord | undefined {
    return s.books.find((b: BookRecord): boolean => !!b.subscription && comicKey(b.subscription.work) === key);
  }

  book(key: string): BookRecord | undefined { return ComicLibrary.find(LibraryStore.load(this.context),key); }
  all(): BookRecord[] { return LibraryStore.load(this.context).books.filter((b: BookRecord): boolean => !!b.subscription); }

  position(work: ComicWork): ComicVisit | undefined {
    const key = comicKey(work);
    const book = this.book(key);
    if (book && book.subscription && book.subscription.currentId) {
      const current = new ComicVisit();
      const issue = book.subscription.issues.find((i: ComicIssue): boolean => i.id === book.subscription?.currentId);
      current.issue = book.subscription.currentId;
      current.label = issue?.title || '';
      current.work = book.subscription.work;
      current.page = book.currentPageIndex;
      current.total = issue?.pages || 0;
      current.options = book.comicOptions;
      current.at = book.lastReadAt || 0;
      return current;
    }
    return this.profile().history.find((v: ComicVisit): boolean => comicKey(v.work) === key);
  }

  static snapshot(work: ComicWork,issues: ComicIssue[],language: string,group: string): ComicSubscription {
    if (work.directory || !work.title || !issues.length || issues.length > 10000) throw new Error('请先加载可读目录再收藏');
    ComicTransport.id(work.id,work.source);
    const seen = new Set<string>();
    for (const item of issues) {
      ComicTransport.id(item.id,work.source);
      if (seen.has(item.id)) throw new Error('目录包含重复章节，已停止替换');
      seen.add(item.id);
    }
    const sub = new ComicSubscription();
    sub.work = ComicLibrary.local(work);
    sub.issues = JSON.parse(JSON.stringify(issues)) as ComicIssue[];
    sub.language = language;
    sub.group = group;
    sub.enabled = ['mangadex','komga'].includes(work.source) || (work.source === 'pixiv' && !!work.series);
    return sub;
  }

  add(api: ComicTransport,work: ComicWork,issues: ComicIssue[],lang: string,group: string): BookRecord {
    const sub = ComicLibrary.snapshot(work,issues,lang,group);
    const key = comicKey(work);
    const s = LibraryStore.load(this.context);
    const existing = ComicLibrary.find(s,key);
    if (ComicSource.personal(work.source)) {
      const personal = PersonalLibrary.current(api,work.source,work.scope);
      if (work.source === 'kavita') personal.remember(work);
    }
    if (existing) return existing;
    const book = new BookRecord();
    const entry = this.position(work);
    book.id = LibraryStore.unique('comic');
    book.fileType = 'remote-manga';
    book.title = work.title;
    book.author = work.authors.join('、') || ComicSource.nameOf(work.source);
    book.description = work.description;
    book.comicKind = work.type;
    book.stableSource = key;
    book.subscription = sub;
    book.totalChapters = issues.length;
    book.availableChapters = book.totalChapters;
    book.createdAt = Date.now();
    book.updatedAt = book.createdAt;
    book.syncUpdatedAt = book.createdAt;
    book.favorite = true;
    book.syncId = (ComicSource.personal(work.source) ? 'private-' : 'comic-') + DataCodec.digest(key);
    if (entry?.issue) {
      const at = issues.findIndex((item: ComicIssue): boolean => item.id === entry.issue);
      if (at < 0) throw new Error('最新的试读章节不在该目录，请先确认译本');
      sub.currentId = entry.issue;
      if (entry.total > 0) sub.issues[at].pages = entry.total;
      book.currentPageIndex = entry.page;
      book.currentChapterIndex = at;
      book.comicOptions = entry.options;
      book.lastReadAt = entry.at;
    }
    s.books.push(book);
    s.syncTombstones = s.syncTombstones.filter((t): boolean => t.type !== 'book' || t.syncId !== book.syncId);
    LibraryStore.commit(this.context,s,'favorite');
    return book;
  }

  visit(work: ComicWork,issue: ComicIssue,index: number,count: number,options: ComicOptions): void {
    if (index < 0 || index >= count || !Number.isSafeInteger(index)) return;
    const key = comicKey(work);
    const entry = new ComicVisit();
    entry.work = ComicLibrary.local(work);
    entry.at = Date.now();
    entry.issue = issue.id;
    entry.label = issue.title;
    entry.total = count;
    entry.page = index;
    entry.options = ComicDisplay.options(options);
    const s = LibraryStore.load(this.context);
    const book = ComicLibrary.find(s,key);
    if (book && book.subscription) {
      const at = book.subscription.issues.findIndex((item: ComicIssue): boolean => item.id === issue.id);
      if (at < 0) throw new Error('请先确认新目录，已保留原阅读位置');
      book.subscription.currentId = issue.id;
      book.subscription.issues[at].pages = count;
      const tag = ComicIssue.identity(issue);
      book.subscription.unread = book.subscription.unread.filter((v: string): boolean => v !== tag);
      book.currentChapterIndex = at;
      book.currentPageIndex = index;
      book.comicOptions = entry.options;
      book.lastReadAt = entry.at;
      book.updatedAt = entry.at;
      book.syncUpdatedAt = entry.at;
      LibraryStore.save(this.context,s);
    }
    this.update((p: ComicProfile): void => {
      p.history = [entry].concat(p.history.filter((v: ComicVisit): boolean => comicKey(v.work) !== key)).slice(0,60);
    });
  }

  tracking(key: string,enabled: boolean): void {
    const s = LibraryStore.load(this.context);
    const book = ComicLibrary.find(s,key);
    if (!book?.subscription) return;
    book.subscription.enabled = enabled;
    LibraryStore.save(this.context,s);
  }

  refresh(key: string,issues: ComicIssue[],lang: string,group: string,confirmed: boolean = false,expected: string = '',choice: string = ''): number {
    const s = LibraryStore.load(this.context);
    const book = ComicLibrary.find(s,key);
    if (!book?.subscription) throw new Error('该收藏已移出书架');
    const prev = book.subscription;
    if (expected && ComicLibrary.revision(prev) !== expected) throw new Error('收藏已更改，请刷新');
    const fresh = ComicLibrary.snapshot(prev.work,issues,lang,group);
    const count = ComicIssue.additions(prev.issues,issues);
    const target = issues.findIndex((c: ComicIssue): boolean => c.id === prev.currentId);
    if (!confirmed && (count < 0 || (prev.currentId && target < 0))) {
      prev.refresh = '原译本有变化，请手动确认';
      LibraryStore.save(this.context,s);
      return -1;
    }
    const switchAt = confirmed && choice ? issues.findIndex((v: ComicIssue): boolean => v.id === choice) : -1;
    if (prev.currentId && target < 0 && switchAt < 0) {
      throw new Error('新目录没有当前阅读版本，请保留原目录或先选择对应话');
    }
    const seen = new Set<string>(prev.issues.map((c: ComicIssue): string => ComicIssue.identity(c)));
    const unread = new Set<string>(prev.unread);
    for (const issue of issues) if (!seen.has(ComicIssue.identity(issue))) unread.add(ComicIssue.identity(issue));
    fresh.unread = Array.from(unread);
    fresh.currentId = switchAt >= 0 ? choice : prev.currentId;
    fresh.checkedAt = Date.now();
    fresh.enabled = prev.enabled;
    book.subscription = fresh;
    book.totalChapters = issues.length;
    book.availableChapters = issues.length;
    book.currentChapterIndex = switchAt >= 0 ? switchAt : Math.max(0,target);
    if (switchAt >= 0) book.currentPageIndex = 0;
    if (confirmed || count > 0) {
      book.updatedAt = fresh.checkedAt;
      book.syncUpdatedAt = fresh.checkedAt;
      LibraryStore.commit(this.context,s,'issues');
    } else LibraryStore.save(this.context,s);
    return Math.max(0,count);
  }

  static revision(sub: ComicSubscription): string {
    return DataCodec.digest(sub.language + '|' + sub.group + '|' + sub.issues.map((c: ComicIssue): string => c.id).join(','));
  }

  recordTime(since: number): void {
    if (since <= 0) return;
    const s = LibraryStore.load(this.context);
    ShelfService.elapsed(s,since,Date.now());
    LibraryStore.save(this.context,s);
  }

  forget(work: ComicWork): void {
    const s = LibraryStore.load(this.context);
    const key = comicKey(work);
    const item = ComicLibrary.find(s,key);
    if (!item) return;
    s.books = s.books.filter((b: BookRecord): boolean => b.id !== item.id);
    LibraryStore.commit(this.context,s,'unfavorite');
  }
}
