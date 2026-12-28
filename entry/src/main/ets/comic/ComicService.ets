import { common } from '@kit.AbilityKit';
import { ComicStorage } from '../data/ComicStorage';
import { ChapterRecord } from '../model/Models';
import { ComicWork, ComicList, ComicSource, ComicQuery, ComicIssue, ComicSheet,
  ComicTag, ComicProfile, comicKey, comicError } from './Comics';
import { ComicLibrary } from './ComicLibrary';
import { ComicTransport, ComicHTTP, ComicPort } from './ComicTransport';
import { ComicMetadata } from './ComicMetadata';
import { PersonalLibrary } from './PersonalLibrary';
import { MangaDex } from './MangaDex';
import { Pixiv } from './Pixiv';

export class ComicService {
  api: ComicTransport;
  library: ComicLibrary;
  cache: ComicStorage;
  dex: MangaDex;
  pix: Pixiv;
  metadata: ComicMetadata;
  private fixture?: ComicPort;
  private http: ComicHTTP = new ComicHTTP();
  private inflight: Map<string,Promise<string>> = new Map<string,Promise<string>>();
  private tasks: Array<() => void> = [];
  private pending: number = 0;
  private stopped: boolean = false;
  private generation: number = 0;

  readonly host: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext,fixture?: ComicPort) {
    this.host = context;
    this.fixture = fixture;
    this.api = new ComicTransport(fixture ?? this.http);
    this.library = new ComicLibrary(context);
    this.cache = new ComicStorage(context);
    this.dex = new MangaDex(this.api);
    this.pix = new Pixiv(this.api);
    this.metadata = new ComicMetadata(this.api);
  }

  forDownloads(): ComicService {
    return new ComicService(this.host,this.fixture);
  }

  searchSession(context: common.UIAbilityContext): ComicService {
    return new ComicService(context,this.fixture);
  }

  cancel(): void {
    this.stopped = true;
    this.http.cancel();
    this.tasks.splice(0).forEach((resume: () => void): void => resume());
  }

  clear(source: string): number {
    this.generation++;
    return this.cache.clear(source);
  }

  personal(site: string,scope: string = ''): PersonalLibrary {
    return PersonalLibrary.current(this.api,site,scope);
  }

  check(work: ComicWork): void {
    if (!this.library.enabled(work.source)) throw new Error('该来源已关闭，可在漫画源管理中重新开启');
    if (ComicSource.personal(work.source)) {
      if (!work.scope) throw new Error('需要重新连接原书库');
      this.personal(work.source,work.scope);
    }
    ComicTransport.id(work.id,work.source);
  }

  async test(site: string): Promise<string> {
    const start = Date.now();
    let reason = '';
    try {
      const q = new ComicQuery();
      if (site === 'mangadex') await this.dex.tags();
      else if (site === 'pixiv') { q.term = '猫'; await this.pix.search(q); }
      else if (site === 'bangumi') await this.metadata.bangumi('葬送的芙莉莲');
      else if (site === 'xkcd') await this.metadata.xkcd('1');
      else if (site === 'komga') await this.personal(site).search('',0);
      else if (site === 'kavita') await this.personal(site).browse();
      else throw new Error('来源未配置');
    } catch(e) { reason = comicError(e); }
    const time = Date.now() - start;
    if (this.stopped) return '已取消';
    this.library.update((profile: ComicProfile) => {
      const item = profile.sources.find((s: ComicSource): boolean => s.key === site);
      if (!item) return;
      item.latency = reason ? -1 : time;
      item.message = reason || '可连接 · ' + time + ' ms';
    });
    return reason || '连接成功 · ' + time + ' ms';
  }

  private async one(site: string,query: ComicQuery): Promise<ComicList> {
    if (!this.library.enabled(site)) throw new Error('请启用该来源');
    const list = new ComicList();
    if (site === 'mangadex') return this.dex.search(query);
    if (site === 'pixiv') return this.pix.search(query);
    if (site === 'komga') return this.personal(site).search(query.term,query.page);
    if (site === 'kavita') return this.personal(site).browse(query.target);
    if (site === 'xkcd' && query.page === 0) {
      if (query.term && !/^[1-9][0-9]{0,6}$/.test(query.term)) throw new Error('xkcd 仅支持期号，例如 353');
      list.items = [await this.metadata.xkcd(query.term)];
    }
    return list;
  }

  async search(site: string,query: ComicQuery): Promise<ComicList> {
    const p = this.library.profile();
    const sites = site === 'all' ? p.sources.filter((s: ComicSource): boolean => s.enabled && s.aggregate &&
      (s.key !== 'xkcd' || !query.term || /^[1-9][0-9]{0,6}$/.test(query.term)))
      .map((s: ComicSource): string => s.key) : [site];
    if (!sites.length) throw new Error('请在漫画源管理中启用参与搜索的来源');
    const replies = await Promise.all(sites.map(async (key: string): Promise<ComicList> => {
      try { return await this.one(key,query); }
      catch (e) {
        const error = new ComicList();
        error.failures.push(new ComicTag(key,comicError(e)));
        return error;
      }
    }));
    if (this.stopped) throw new Error('已取消');
    const out = new ComicList();
    for (const result of replies) {
      out.items = out.items.concat(result.items.filter((work: ComicWork): boolean =>
        !p.blocked.includes(comicKey(work)) && !(work.creator && p.blocked.includes('artist:' + work.creator))));
      out.more = result.more || out.more;
      out.title = result.title || out.title;
      out.suggestions = out.suggestions.concat(result.suggestions);
      out.failures = out.failures.concat(result.failures);
    }
    if (query.term && site === 'pixiv' && !query.page && out.items.length > 0) {
      this.library.update((state: ComicProfile) => {
        state.queries = [query.term].concat(state.queries.filter((t: string): boolean => t !== query.term)).slice(0,18);
      });
    }
    return out;
  }

  async detail(work: ComicWork): Promise<ComicWork> {
    this.check(work);
    if (work.source === 'mangadex') return this.dex.detail(work.id);
    if (work.source === 'pixiv') return this.pix.detail(work.id);
    if (work.source === 'xkcd') return this.metadata.xkcd(work.id);
    return this.personal(work.source,work.scope).detail(work);
  }

  async directory(work: ComicWork,language: string): Promise<ComicIssue[]> {
    this.check(work);
    if (work.source === 'mangadex') return this.dex.directory(work.id,language || 'zh');
    if (work.source === 'komga') return this.personal(work.source,work.scope).issues(work.id);
    if (work.source === 'xkcd' && !work.count) return [];
    const item = new ComicIssue(work.id,work.source === 'xkcd' ? '第 ' + work.id + ' 期' :
      (work.state || '开始阅读') + ' · ' + work.count + ' 页',work.count);
    return [item];
  }

  async sheets(work: ComicWork,issue: ComicIssue): Promise<ComicSheet[]> {
    this.check(work);
    if (work.source === 'mangadex') return this.dex.pages(issue.id);
    if (work.source === 'pixiv' && issue.id === work.id) return this.pix.pages(work.id);
    if (work.source === 'xkcd' && issue.id === work.id) {
      const fresh = await this.metadata.xkcd(work.id);
      if (!fresh.cover) throw new Error('此期请到原站阅读');
      return [new ComicSheet(fresh.cover)];
    }
    return this.personal(work.source,work.scope).pages(work,issue.id);
  }

  static chapters(work: ComicWork,issue: ComicIssue,sheets: ComicSheet[]): ChapterRecord[] {
    return sheets.map((s: ComicSheet,i: number): ChapterRecord => {
      const c = new ChapterRecord('第 ' + (i+1) + ' 页','');
      c.remoteKey = ComicService.key(work,issue,i);
      c.remotePage = i;
      c.remoteChapter = issue.id;
      c.mediaSource = work.source;
      c.imageWidth = s.width;
      c.imageHeight = s.height;
      return c;
    });
  }

  static key(work: ComicWork,issue: ComicIssue,index: number): string {
    return comicKey(work) + '|' + issue.id + '|' + index;
  }

  private async fetch(work: ComicWork,key: string,uri: string,saved: boolean): Promise<string> {
    const generation = this.generation;
    if (this.pending >= 4) await new Promise<void>((resolve: () => void): void => { this.tasks.push(resolve); });
    this.pending++;
    try {
      if (this.stopped || (!saved && generation !== this.generation)) throw new Error('已取消');
      const bytes = ComicSource.personal(work.source) ? await this.personal(work.source,work.scope).image(uri) :
        await this.api.image(work.source,uri);
      if (this.stopped || (!saved && generation !== this.generation)) throw new Error('已取消');
      this.check(work);
      return await this.cache.put(work.source,key,bytes,saved);
    } finally {
      this.pending--;
      const resume = this.tasks.shift();
      if (resume) resume();
    }
  }

  private async cachePage(work: ComicWork,key: string,uri: string,retry: boolean,saved: boolean = false): Promise<string> {
    const id = key + (saved ? ':saved' : ':temporary');
    if (this.stopped) throw new Error('已取消');
    const local = this.cache.find(work.source,key,saved);
    if (local && !retry) return local;
    const old = this.inflight.get(id);
    if (old) return old;
    const task = this.fetch(work,key,uri,saved);
    this.inflight.set(id,task);
    try { return await task; }
    finally { this.inflight.delete(id); }
  }

  async cover(work: ComicWork): Promise<string> {
    if (!work.cover) return '';
    this.check(work);
    const uri = work.cover;
    return this.cachePage(work,comicKey(work) + ':cover:' + uri,uri,false);
  }

  async resolve(work: ComicWork,issue: ComicIssue,sheets: ComicSheet[],row: ChapterRecord,quality: number,retry: boolean): Promise<string> {
    const i = row.remotePage ?? -1;
    if (row.remoteChapter !== issue.id || i < 0 || i >= sheets.length) throw new Error('页面已变化，请返回目录');
    const key = ComicService.key(work,issue,i);
    if (key !== row.remoteKey) throw new Error('章节不匹配');
    this.check(work);
    if (['pixiv','komga'].includes(work.source)) {
      const saved = this.cache.find(work.source,key,true);
      if (saved && !retry) return saved;
    }
    if (retry || !sheets[i].uri) {
      const fresh = await this.sheets(work,issue);
      if (fresh.length !== sheets.length) throw new Error('目录已改变，请重新打开该章');
      for (let n = 0; n < fresh.length; n++) sheets[n] = fresh[n];
    }
    const address = ComicSheet.address(sheets[i],quality);
    return this.cachePage(work,key + ':' + quality,address,retry);
  }

  async storePage(work: ComicWork,issue: ComicIssue,sheet: ComicSheet,i: number): Promise<string> {
    if (!['komga','pixiv'].includes(work.source)) throw new Error('此来源不支持离线下载');
    this.check(work);
    return this.cachePage(work,ComicService.key(work,issue,i),sheet.uri,false,true);
  }
}
