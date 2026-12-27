import { CloudAnnotation, CloudBook, CloudData, CloudLedger, CloudProgress } from './CloudLedger';

export class FieldBase {
  here: string = '';
  there: string = '';
  items?: Record<string,string>;
  wire?: Record<string,string>;
}

export class BookBase {
  fields: Record<string,FieldBase> = {};
  localId: string = '';
  heads: string[] = [];
}

export class CloudMerge {
  patch: CloudData = new CloudData();
  pull: string[] = [];
  blocked: string[] = [];

  static annotation(key: string): boolean { return key === 'bookmarks' || key === 'notes'; }

  static record(data: CloudData): Record<string,Object> {
    return JSON.parse(JSON.stringify(data)) as Record<string,Object>;
  }

  static remember(base: BookBase, here: CloudData, book: CloudBook, fields: string[]): void {
    const a = CloudMerge.record(here);
    const b = CloudMerge.record(book.data);
    for (const key of fields) {
      if (a[key] === undefined && b[key] === undefined) continue;
      const item = new FieldBase();
      item.here = CloudLedger.digest(a[key]);
      item.there = CloudLedger.digest(b[key]);
      if (CloudMerge.annotation(key)) {
        item.items = CloudLedger.fingerprints(a[key] as CloudAnnotation[]);
        item.wire = CloudLedger.fingerprints(b[key] as CloudAnnotation[]);
      }
      if (key === 'progress') base.heads = book.heads.map((event): string => event.id);
      base.fields[key] = item;
    }
  }

  static samePosition(a: CloudProgress, b: CloudProgress): boolean {
    if (a.currentChapterIndex !== b.currentChapterIndex ||
      (a.remoteChapterId && b.remoteChapterId && a.remoteChapterId !== b.remoteChapterId)) return false;
    if (a.currentPageStartOffset || b.currentPageStartOffset) return a.currentPageStartOffset === b.currentPageStartOffset;
    return a.currentPageIndex === b.currentPageIndex && a.scrollY === b.scrollY;
  }

  static unchanged(base: BookBase, current: CloudData): boolean {
    const data = CloudMerge.record(current);
    const keys = Object.keys(base.fields);
    return keys.includes('content') && keys.every((k: string): boolean => base.fields[k].here === CloudLedger.digest(data[k]));
  }

  static pick(data: CloudData, fields: string[]): CloudData {
    const input = CloudMerge.record(data);
    const result: Record<string,Object> = {};
    const keys = fields.includes('content') ? fields.concat(['id','author','title','fileType','size','archive','comic']) : fields;
    keys.forEach((key: string): void => { if (input[key] !== undefined) result[key] = input[key]; });
    return JSON.parse(JSON.stringify(result)) as CloudData;
  }

  static modified(data: CloudData): boolean {
    const patch = CloudMerge.record(data);
    return Object.keys(patch).length > 0;
  }

  constructor(here: CloudData, book: CloudBook, base: BookBase, fields: string[], removed: Set<string>, prefer: string = '') {
    const there = book.data;
    const a = CloudMerge.record(here);
    const b = CloudMerge.record(there);
    const push: string[] = [];
    for (const key of fields) {
      if (CloudMerge.annotation(key)) continue;
      const old = base.fields[key];
      const progress = key === 'progress';
      if (progress && prefer) {
        if (prefer === 'cloud') this.pull.push(key);
        this.patch.progress = prefer === 'cloud' ? there.progress : here.progress;
        continue;
      }
      if (progress && book.conflict()) { this.blocked.push(key); continue; }
      const mine = CloudLedger.digest(a[key]);
      const theirs = CloudLedger.digest(b[key]);
      if (mine === theirs) continue;
      const changed = !old || mine !== old.here;
      const remote = !old || theirs !== old.there;
      if (b[key] === undefined) {
        if (a[key] !== undefined && changed) push.push(key);
      } else if (a[key] === undefined || (!old && !progress && key !== 'content')) {
        this.pull.push(key);
      } else if (changed && remote) {
        if (progress && !CloudMerge.samePosition(here.progress!,there.progress!)) this.blocked.push(key);
        else if (key === 'content' && (here.content?.contentHash !== there.content?.contentHash ||
          here.content?.publicComic?.source !== there.content?.publicComic?.source ||
          here.content?.publicComic?.id !== there.content?.publicComic?.id)) {
          this.blocked = fields.slice();
          this.pull = [];
          this.patch = new CloudData();
          return;
        } else this.pull.push(key);
      } else if (changed) push.push(key);
      else if (remote) this.pull.push(key);
    }
    const position = this.patch.progress;
    this.patch = CloudMerge.pick(here,push);
    if (position) this.patch.progress = position;
    for (const key of fields) if (CloudMerge.annotation(key)) {
      this.annotations(key,here,there,base.fields[key],removed);
    }
  }

  private annotations(key: string, local: CloudData, remote: CloudData, old: FieldBase | undefined, removed: Set<string>): void {
    const notes = key === 'notes';
    const localList = notes ? local.notes : local.bookmarks;
    const remoteList = notes ? remote.notes : remote.bookmarks;
    const a = CloudLedger.byId(localList);
    const b = CloudLedger.byId(remoteList);
    const gone = new Set<string>((notes ? remote.deletedNotes : remote.deletedBookmarks) ?? []);
    const added: CloudAnnotation[] = [];
    const drops: string[] = [];
    let pull = false;
    a.forEach((value: CloudAnnotation,id: string): void => {
      const other = b.get(id);
      const hash = CloudLedger.digest(value);
      const changed = old?.items?.[id] !== hash;
      if (!other) {
        if (!gone.has(id) || (changed && old?.items?.[id])) added.push(value);
        else pull = true;
        return;
      }
      const wireHash = CloudLedger.digest(other);
      if (wireHash === hash) return;
      const wireChanged = old?.wire?.[id] !== wireHash;
      if (changed && wireChanged && notes && CloudLedger.distinct(value,other)) {
        const sibling = CloudLedger.copyNote(value);
        if (!a.has(sibling.syncId) && !b.has(sibling.syncId) && !gone.has(sibling.syncId)) added.push(sibling);
        pull = true;
      } else if (changed && (old || value.updatedAt > other.updatedAt)) added.push(value);
      else if (wireChanged || changed) pull = true;
    });
    b.forEach((value: CloudAnnotation,id: string): void => {
      if (a.has(id)) return;
      if (removed.has((notes ? 'note:' : 'bookmark:') + id) && old?.items?.[id] &&
        old.wire?.[id] === CloudLedger.digest(value)) drops.push(id);
      else pull = true;
    });
    if (notes) {
      if (added.length) this.patch.notes = added;
      if (drops.length) this.patch.deletedNotes = drops;
    } else {
      if (added.length) this.patch.bookmarks = added;
      if (drops.length) this.patch.deletedBookmarks = drops;
    }
    if (pull) this.pull.push(key);
  }
}
