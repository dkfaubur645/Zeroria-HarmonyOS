import { OnlineBookResult } from '../model/Models';
import { CatalogPreview, ChapterReference } from './OnlineBookService';

/** In-memory, single-use hand-off. Chapters and request metadata never enter router state. */
export class TrialSession implements IDataSource {
  private static pending?: TrialSession;
  private static sequence: number = 0;
  readonly key: number = ++TrialSession.sequence;
  book: OnlineBookResult;
  catalog: CatalogPreview;
  index: number;
  scroll: number;
  page: number;
  refresh: () => void = () => {};
  constructor(book: OnlineBookResult, catalog: CatalogPreview, index: number, scroll: number = 0, page: number = 0) {
    this.book = book;
    this.catalog = catalog;
    this.index = index;
    this.scroll = scroll;
    this.page = page;
  }
  offer(): number {
    TrialSession.pending = this;
    const key = this.key;
    setTimeout(() => { TrialSession.take(key); }, 30000);
    return key;
  }
  static take(key: number): TrialSession | undefined {
    const session = TrialSession.pending;
    if (!session || session.key !== key) return undefined;
    TrialSession.pending = undefined;
    return session;
  }
  totalCount(): number { return this.catalog.chapters.length; }
  getData(i: number): ChapterReference { return this.catalog.chapters[i]; }
  registerDataChangeListener(_listener: DataChangeListener): void {}
  unregisterDataChangeListener(_listener: DataChangeListener): void {}
}
