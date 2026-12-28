import { ComicSchedule } from './ComicSchedule';
import { TransferLease } from '../data/TransferLease';
import { ComicService } from './ComicService';
import { ComicJob, ComicIssue, ComicProfile, ComicWork, ComicSheet, comicError, comicKey } from './Comics';

export class ComicQueue {
  private static active: boolean = false;
  private service: ComicService;
  changed: () => void = () => {};
  constructor(service: ComicService) { this.service = service.forDownloads(); }

  private background: boolean = false;
  private static rerun?: ComicQueue;

  private canContinue(): boolean {
    return this.background || AppStorage.get<boolean>('appInForeground') !== false;
  }

  private static same(a: ComicJob,b: ComicJob): boolean {
    return a.key === b.key && a.issue.id === b.issue.id && a.at === b.at;
  }

  private get(job: ComicJob): ComicJob | undefined {
    return this.service.library.profile().jobs.find((v: ComicJob): boolean => ComicQueue.same(v,job));
  }

  private status(job: ComicJob,state: string,message: string = ''): void {
    const library = this.service.library;
    library.update((p: ComicProfile): void => {
      const row = p.jobs.find((v: ComicJob): boolean => ComicQueue.same(v,job));
      if (!row) return;
      row.completed = job.completed;
      row.pages = job.pages;
      row.state = row.paused && state !== '已保存' ? '已暂停' : state;
      row.message = message;
    });
    this.changed();
    AppStorage.setOrCreate<number>('comicQueueChange', Date.now());
  }

  enqueue(work: ComicWork,issues: ComicIssue[],permission: boolean): void {
    if (!permission || !['komga','pixiv'].includes(work.source)) throw new Error('仅能保存已获授权的作品');
    const sub = this.service.library.book(comicKey(work))?.subscription;
    if (!sub || !issues.length) throw new Error('请先收藏作品并选择分册');
    this.service.check(work);
    this.service.library.update((p: ComicProfile): void => {
      for (const issue of issues) {
        const valid = sub.issues.find((c: ComicIssue): boolean => c.id === issue.id);
        if (!valid) throw new Error('已选章节不在收藏目录中，请刷新');
        if (p.jobs.some((j: ComicJob): boolean => j.key === comicKey(work) && j.issue.id === issue.id)) continue;
        const job = new ComicJob();
        job.key = comicKey(work);
        job.issue = valid;
        job.at = Date.now();
        p.jobs.push(job);
      }
    });
    this.changed();
  }

  batch(jobs: ComicJob[], operation: string): void {
    if (!['pause','resume','remove'].includes(operation) || !jobs.length) return;
    const selected: ComicJob[] = [];
    this.service.library.update((profile: ComicProfile): void => {
      for (const j of jobs) {
        const row = profile.jobs.find((item):boolean => ComicQueue.same(item,j));
        if (!row || !['komga','pixiv'].includes(row.key.split(':')[0])) {
          throw new Error('所选任务已变化，请重新选择');
        }
        selected.push(row);
      }
      for (const row of selected) {
        if (row.state === '已保存') continue;
        row.paused = operation !== 'resume';
        row.state = row.paused ? '已暂停' : '等待';
        row.message = '';
      }
    });
    try {
      if (operation === 'remove') {
        for (const row of selected) this.remove(row);
      }
    } finally { this.changed(); }
  }

  pause(job: ComicJob,value: boolean): void {
    this.service.library.update((p: ComicProfile): void => {
      const row = p.jobs.find((v: ComicJob): boolean => ComicQueue.same(v,job));
      if (!row || row.state === '已保存') return;
      row.paused = value;
      row.state = value ? '已暂停' : '等待';
      row.message = '';
    });
    this.changed();
  }

  remove(job: ComicJob): void {
    const current = this.get(job);
    if (!current) return;
    if (current.state === '保存中' && ComicQueue.active) throw new Error('请先暂停保存');
    const source = current.key.split(':')[0];
    if (!['komga','pixiv'].includes(source)) throw new Error('离线记录不匹配');
    for (let i = 0; i < current.pages; i++) {
      this.service.cache.removeSaved(source,current.key + '|' + current.issue.id + '|' + i);
    }
    this.service.library.update((p: ComicProfile): void => {
      p.jobs = p.jobs.filter((v: ComicJob): boolean => !ComicQueue.same(v,current));
    });
    this.changed();
  }

  offline(work: ComicWork,issue: ComicIssue): ComicSheet[] {
    const job = this.service.library.profile().jobs.find((j: ComicJob): boolean =>
      j.key === comicKey(work) && j.issue.id === issue.id && j.state === '已保存');
    if (!job || job.pages < 1 || job.pages > 50000) return [];
    this.service.check(work);
    const sheets: ComicSheet[] = [];
    for (let i = 0; i < job.pages; i++) sheets.push(new ComicSheet(''));
    return sheets;
  }

  async run(): Promise<void> {
    if (ComicQueue.active) { ComicQueue.rerun = this; return; }
    ComicQueue.active = true;
    try {
      const jobs = this.service.library.profile().jobs.filter((job: ComicJob): boolean =>
        !job.paused && ['等待','保存中','等待无线网络','等待网络','等待前台'].includes(job.state));
      if (!jobs.length || !this.canContinue()) return;
      if (!this.service.library.profile().wifi || ComicSchedule.wifi()) {
        this.background = await TransferLease.acquire(this.service.host);
      }
      for (const job of jobs) {
        const current = this.get(job);
        if (!current || current.paused || current.state === '已保存') continue;
        if (!this.canContinue()) { this.status(current,'等待前台','系统未允许持续传输'); return; }
        try { await this.download(current); }
        catch(e) {
          const message = comicError(e);
          this.status(current, /网络|超时|连接/.test(message) ? '等待网络' : '需重试',message);
        }
      }
    } finally {
      if (this.background) await TransferLease.release();
      this.background = false;
      ComicQueue.active = false;
      const pending = ComicQueue.rerun;
      ComicQueue.rerun = undefined;
      if (pending) pending.run().catch(() => {});
      this.changed();
    }
  }

  private async download(job: ComicJob): Promise<void> {
    const library = this.service.library;
    const sub = library.book(job.key)?.subscription;
    if (!sub || !sub.issues.some((i: ComicIssue): boolean => i.id === job.issue.id)) throw new Error('收藏目录已改变');
    const w = sub.work;
    this.service.check(w);
    if (library.profile().wifi && !ComicSchedule.wifi()) { this.status(job,'等待无线网络'); return; }
    if (w.source === 'komga') await this.service.personal(w.source,w.scope).authorize(job.issue.id);
    else if (w.source !== 'pixiv') throw new Error('该来源未授权离线保存');
    const sheets = await this.service.sheets(w,job.issue);
    if (job.pages && job.pages !== sheets.length) throw new Error('页数已变化，请确认后重新创建离线任务');
    job.pages = sheets.length;
    job.completed = Math.min(job.completed,job.pages);
    this.status(job,'保存中');
    for (let i = 0; i < sheets.length; i++) {
      const entry = this.get(job);
      if (!entry || entry.paused) return;
      if (!this.canContinue()) { this.status(job,'等待前台','系统未允许持续传输'); return; }
      if (library.profile().wifi && !ComicSchedule.wifi()) { this.status(job,'等待无线网络'); return; }
      const key = ComicService.key(w,job.issue,i);
      if (!this.service.cache.find(w.source,key,true)) {
        if (job.completed > i) { job.completed = i; this.status(job,'保存中'); }
        await this.service.storePage(w,job.issue,sheets[i],i);
      }
      const active = this.get(job);
      if (!active) { this.service.cache.removeSaved(w.source,key); return; }
      if (job.completed <= i) {
        job.completed = i + 1;
        this.status(job,'保存中');
      }
      if (active.paused) return;
    }
    if (job.pages < 1 || job.completed !== job.pages) throw new Error('缺少页面，请重试');
    this.status(job,'已保存');
  }
}
