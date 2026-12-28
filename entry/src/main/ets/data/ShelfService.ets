import { BookRecord, DailyReadingRecord, LibrarySnapshot, ShelfGroup, ShelfSection } from '../model/Models';
import { LibraryStore } from './LibraryStore';

export class ShelfService {
  static comic(book: BookRecord): boolean {
    return ['epub-comic', 'cbz', 'zip', 'images', 'remote-manga'].includes(book.fileType.toLowerCase()) || !!book.comicKind;
  }

  static countLabel(book: BookRecord): string {
    if (!ShelfService.comic(book)) return book.totalChapters + '章';
    return book.totalChapters + (book.subscription ? ' 话' : ' 页');
  }

  // The resume card tracks pages in the current issue, not the issue number.
  static comicPercent(book: BookRecord): number {
    const count = book.subscription ? book.subscription.issues[book.currentChapterIndex]?.pages ?? 0 : book.totalChapters;
    if (count <= 0) return 0;
    const page = book.subscription ? book.currentPageIndex : book.currentChapterIndex;
    return Math.min(100,Math.round(100 * (Math.max(0,page)+1) / count));
  }

  static comicPosition(book: BookRecord): string {
    if (book.finishedAt) return '已读完';
    if (!book.subscription) return '本地漫画 · 第 ' + (book.currentChapterIndex+1) + ' 页';
    const issue = book.subscription.issues[book.currentChapterIndex];
    const label = issue?.number || String(book.currentChapterIndex+1);
    return '第 ' + label + ' 话 · 第 ' + (book.currentPageIndex+1) + ' 页';
  }

  static comicProgress(book: BookRecord): string {
    if (book.finishedAt > 0) return '已读完 · ' + ShelfService.countLabel(book);
    const index = Math.min(Math.max(book.currentChapterIndex,0),Math.max(0,book.totalChapters-1));
    if (!book.subscription) {
      if (!book.totalChapters || (!book.lastReadAt && !index)) return '共 ' + ShelfService.countLabel(book);
      return '第 ' + (index+1) + ' / ' + book.totalChapters + ' 页';
    }
    if (!book.subscription.currentId && !book.lastReadAt && !index && !book.currentPageIndex) return '共 ' + ShelfService.countLabel(book);
    const pages = book.subscription.issues[index]?.pages ?? 0;
    const page = Math.max(0,book.currentPageIndex)+1;
    return (book.totalChapters > 1 ? '第 ' + (index+1) + ' 话 · ' : '') +
      (pages >= page ? page + ' / ' + pages + ' 页' : '第 ' + page + ' 页');
  }

  static section(s: LibrarySnapshot, comic: boolean): ShelfSection {
    return comic ? s.comics : s.novels;
  }

  static items(s: LibrarySnapshot, comic: boolean): BookRecord[] {
    return s.books.filter((book: BookRecord): boolean => ShelfService.comic(book) === comic);
  }

  static filter(s: LibrarySnapshot, comic: boolean): BookRecord[] {
    const prefs = ShelfService.section(s, comic);
    return ShelfService.items(s, comic).filter((book: BookRecord): boolean => {
      if (prefs.group === 'none' && book.groupId) return false;
      if (prefs.group && prefs.group !== 'none' && book.groupId !== prefs.group) return false;
      if (prefs.filter === '插画') return book.comicKind === 'illustration';
      if (prefs.filter === '漫画') return book.comicKind !== 'illustration';
      if (prefs.filter === '收藏') return book.favorite === true;
      if (prefs.filter === '浏览历史') return (book.lastReadAt ?? 0) > 0;
      return true;
    });
  }

  static group(s: LibrarySnapshot, comic: boolean, name: string, id: string = ''): string {
    const prefs = ShelfService.section(s, comic);
    const title = name.trim();
    if (!title || title.length > 24) throw new Error('组名应为 1 至 24 个字');
    if (prefs.groups.some((g: ShelfGroup): boolean => g.name === title && g.id !== id)) throw new Error('该组名已存在');
    const group = prefs.groups.find((g: ShelfGroup): boolean => g.id === id);
    if (group) { group.name = title; return group.id; }
    if (id) throw new Error('该分组已解散');
    const created = new ShelfGroup();
    created.id = LibraryStore.unique('group');
    created.name = title;
    prefs.groups.push(created);
    return created.id;
  }

  static move(s: LibrarySnapshot, comic: boolean, ids: string[], group: string): void {
    const prefs = ShelfService.section(s, comic);
    if (group && !prefs.groups.some((g: ShelfGroup): boolean => g.id === group)) throw new Error('请选择现有分组');
    const chosen = new Set<string>(ids);
    ShelfService.items(s, comic).forEach((b: BookRecord): void => { if (chosen.has(b.id)) b.groupId = group; });
  }

  static dissolve(s: LibrarySnapshot, comic: boolean, id: string): void {
    const prefs = ShelfService.section(s, comic);
    if (!id) return;
    prefs.groups = prefs.groups.filter((g: ShelfGroup): boolean => g.id !== id);
    if (prefs.group === id) prefs.group = '';
    ShelfService.items(s, comic).forEach((b: BookRecord): void => { if (b.groupId === id) b.groupId = ''; });
  }

  static date(time: number): string {
    const d = new Date(time);
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  }

  static elapsed(s: LibrarySnapshot, start: number, end: number): void {
    if (start <= 0 || end <= start || end - start > 21600000) return;
    while (start < end) {
      const day = ShelfService.date(start);
      const d = new Date(start);
      const next = Math.min(end, new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime());
      if (next <= start) break;
      const old = s.dailyReading.find((r: DailyReadingRecord): boolean => r.date === day && !r.syncId);
      if (old) old.readingMillis += next - start;
      else s.dailyReading.push(new DailyReadingRecord(day, next - start));
      start = next;
    }
  }

  static period(s: LibrarySnapshot, mode: string, now: number = Date.now()): number {
    const d = new Date(now);
    if (mode === '本周') d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
    if (mode === '本月') d.setDate(1);
    const start = ShelfService.date(d.getTime());
    const end = ShelfService.date(now);
    let total = 0;
    s.dailyReading.forEach((r: DailyReadingRecord): void => {
      if (r.date >= start && r.date <= end && r.readingMillis > 0) total += r.readingMillis;
    });
    return total;
  }
}
