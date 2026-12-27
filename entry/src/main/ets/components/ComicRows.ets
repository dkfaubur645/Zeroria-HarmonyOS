import { ChapterRecord } from '../model/Models';

/** Lazy page models prevent a long issue from fetching every image on open. */
export class ComicRows implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private rows: ChapterRecord[] = [];
  private stride: number = 1;
  private rtl: boolean = false;

  reset(rows: ChapterRecord[],pair: boolean = false,rtl: boolean = false): void {
    this.rows = rows;
    this.stride = pair ? 2 : 1;
    this.rtl = rtl;
    for (const listener of this.listeners.slice()) listener.onDataReloaded();
  }

  totalCount(): number { return Math.ceil(this.rows.length / this.stride); }

  getData(index: number): ChapterRecord {
    const slot = this.rtl ? this.totalCount()-index-1 : index;
    return this.rows[slot*this.stride] ?? new ChapterRecord();
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) this.listeners.push(listener);
  }
  unregisterDataChangeListener(listener: DataChangeListener): void {
    const ix = this.listeners.indexOf(listener);
    if (ix >= 0) this.listeners.splice(ix,1);
  }
}
