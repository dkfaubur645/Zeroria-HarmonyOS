import { OnboardingOverlay } from '../components/OnboardingOverlay';
import { OnboardingStepInfo } from '../data/OnboardingManager';
import { FeatureGuide } from '../data/FeatureGuide';
import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { BookRecord, ChapterRecord, ComicOptions } from '../model/Models';
import { ComicDisplay } from '../data/ComicDisplay';
import { ComicCover } from '../components/ComicCover';
import { ComicSites } from '../components/ComicSites';
import { OnlineComicReader } from '../components/OnlineComicReader';
import { ComicWork, ComicList, ComicJob, ComicProfile, ComicQuery, ComicIssue, ComicTag, ComicSource,
  ComicSheet, ComicVisit, comicKey, comicError } from '../comic/Comics';
import { ComicLibrary } from '../comic/ComicLibrary';
import { ComicMetadata } from '../comic/ComicMetadata';
import { ComicService } from '../comic/ComicService';
import { ComicQueue } from '../comic/ComicQueue';
import { ComicUpdates } from '../comic/ComicUpdates';

class ComicsParams {
  key: string = '';
  route: string = '';
}

class ComicView {
  screen: string = 'browse';
  site: string = 'mangadex';
  query: ComicQuery = new ComicQuery();
  items: ComicWork[] = [];
  failures: ComicTag[] = [];
  suggestions: string[] = [];
  more: boolean = false;
  work: ComicWork = new ComicWork();
  issues: ComicIssue[] = [];
  title: string = '';
  language: string = 'zh';
  group: string = '';
  versions: boolean = false;
  reverse: boolean = false;
  message: string = '';
  translation: string = '';
  original: boolean = false;
  full: boolean = false;
  expanded: boolean = false;
  limit: number = 75;
  offset: number = 0;
}

@Entry
@Component
struct ComicHub {
  @StorageLink('readerTint') private tint: number = 0;
  @StorageLink('appInForeground') @Watch('foregroundChanged') private active: boolean = true;
  @State private view: ComicView = new ComicView();
  @State private profile: ComicProfile = new ComicProfile();
  @State private favorites: BookRecord[] = [];
  @State private selection: string = '';
  @State private query: string = '';
  @State private busy: boolean = false;
  @State private filters: boolean = false;
  @State private tags: ComicTag[] = [];
  @State private siteTab: number = 0;
  @State private reading: boolean = false;
  @State private readerLayer: string = '';
  @State private comicGuide?: OnboardingStepInfo = undefined;
  private guideChecked: boolean = false;
  @State private pages: ChapterRecord[] = [];
  @State private issue: ComicIssue = new ComicIssue();
  @State private page: number = 0;
  @State private options: ComicOptions = new ComicOptions();
  @State private surfaceWidth: number = 360;
  @State private latest: string = '';
  @State private saved: ComicVisit = new ComicVisit();
  private service: ComicService = new ComicService(this.context());
  private downloads: ComicQueue = new ComicQueue(this.service);
  private scroller: Scroller = new Scroller();
  private history: ComicView[] = [];
  private ticket: number = 0;
  private searchSession?: ComicService;
  private cancelSearch(): void {
    this.searchSession?.cancel();
    this.searchSession = undefined;
  }
  private started: number = 0;
  private sheets: ComicSheet[] = [];
  private loaded: Set<number> = new Set<number>();
  private alive: boolean = true;
  private stamp: string = '';
  @State private favIndex: number = 0;


  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }
  private accent(): ResourceColor {
    const palette: ResourceColor[] = [$r('sys.color.brand'),'#64748B','#2972C6','#7952BA','#C04F75','#B85C37'];
    return palette[this.tint] || palette[0];
  }
  private toast(text: string): void {
    if (this.alive) this.getUIContext().getPromptAction().showToast({message:text});
  }
  private refresh(): void {
    if (!this.alive) return;
    try {
      this.profile = this.service.library.profile();
      this.favorites = this.service.library.all();
      if (this.view.work.id) this.saved = this.service.library.position(this.view.work) ?? new ComicVisit();
    } catch(e) { this.view.message = comicError(e); }
  }

  aboutToAppear(): void {
    this.alive = true;
    this.downloads.changed = (): void => { if (this.alive) this.refresh(); };
    this.refresh();
    const params = this.getUIContext().getRouter().getParams() as ComicsParams;
    if (params?.key) {
      const book = this.favorites.find((b: BookRecord): boolean => !!b.subscription && comicKey(b.subscription.work) === params.key);
      if (book?.subscription) {
        this.open(book.subscription.work,true,true);
        return;
      }
      this.view.message = '收藏信息已变化，请刷新书架';
      return;
    }
    if (params?.route && ['sources','center'].includes(params.route)) {
      this.view.screen = params.route;
      return;
    }
    this.view.site = this.siteEnabled('mangadex') ? 'mangadex' : this.providers()[0]?.key || '';
    if (this.view.site === 'mangadex') this.search();
  }

  aboutToDisappear(): void {
    this.ticket++;
    this.flushTime();
    this.alive = false;
    this.cancelSearch();
    this.service.cancel();
  }

  private foregroundChanged(): void {
    if (!this.active) this.flushTime();
    else {
      this.refresh();
      if (this.reading && !this.comicGuide && this.loaded.has(this.page)) this.started = Date.now();
    }
  }

  private flushTime(): void {
    const t = this.started;
    this.started = 0;
    if (t > 0) {
      try { this.service.library.recordTime(t); }
      catch (_) { this.toast('本次时长未能保存'); }
    }
  }

  private siteEnabled(key: string): boolean {
    return this.profile.sources.some((s: ComicSource): boolean => s.key === key && s.enabled);
  }
  private providers(): ComicSource[] {
    return this.profile.sources.filter((s: ComicSource): boolean => s.enabled && s.key !== 'bangumi');
  }
  private selected(): BookRecord | undefined {
    return this.favorites.find((b: BookRecord): boolean => !!b.subscription && comicKey(b.subscription.work) === comicKey(this.view.work));
  }
  private push(frame: ComicView): void {
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    this.selection = '';
    this.filters = false;
    try { this.view.offset = this.scroller.currentOffset().yOffset; } catch (_) { this.view.offset = 0; }
    this.history.push(this.view);
    if (this.history.length > 20) this.history.shift();
    this.view = frame;
    this.query = frame.query.term;
    this.top();
  }
  private top(offset: number = 0): void {
    const target = this.view;
    setTimeout((): void => {
      if (this.alive && this.view === target) {
        try { this.scroller.scrollTo({xOffset:0,yOffset:offset}); } catch (_) { /* scrolling is optional */ }
      }
    },70);
  }

  private leave(): void {
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    this.flushTime();
    this.readerLayer = '';
    this.comicGuide = undefined;
    this.guideChecked = false;
    this.reading = false;
    this.pages = [];
    this.sheets = [];
    this.refresh();
  }

  private back(): boolean {
    if (this.reading) {
      if (this.comicGuide) { this.finishGuide(); return true; }
      if (this.readerLayer === 'settings' || this.readerLayer === 'contents') this.readerLayer = 'bar';
      else this.leave();
      return true;
    }
    if (this.selection) { this.selection = ''; this.refresh(); return true; }
    if (this.filters) { this.filters = false; return true; }
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    const previous = this.history.pop();
    if (!previous) return false;
    this.view = previous;
    this.refresh();
    this.query = this.view.query.term;
    if (this.view.screen === 'detail') {
      if (!this.siteEnabled(this.view.site)) this.view.message = '来源已关闭。收藏、目录和进度仍在，重新启用后可阅读。';
      else if (this.view.message.startsWith('来源已关闭')) this.view.message = '';
    }
    if (this.view.screen === 'browse') {
      if (!this.siteEnabled(this.view.site) && this.view.site !== 'all') this.changeSite(this.providers()[0]?.key || '');
      this.view.items = this.view.items.filter((w: ComicWork): boolean => this.siteEnabled(w.source));
    }
    this.top(this.view.offset);
    return true;
  }
  onBackPress(): boolean { return this.back(); }
  private close(): void { if (!this.back()) this.getUIContext().getRouter().back(); }
  private panel(name: string,index: number = 0): void {
    const frame = new ComicView();
    frame.screen = name;
    this.siteTab = index;
    this.push(frame);
    this.refresh();
  }
  private changeSite(key: string): void {
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    this.filters = false;
    const frame = new ComicView();
    frame.site = key;
    frame.query.term = this.query.trim();
    this.view = frame;
    if (key === 'kavita' || key === 'xkcd' || key === 'pixiv') this.query = '';
    if (key && (key !== 'all' || !!this.query)) this.search();
  }
  private async search(more: boolean = false,retry: string = ''): Promise<void> {
    const id = ++this.ticket;
    const frame = this.view;
    const params = JSON.parse(JSON.stringify(frame.query)) as ComicQuery;
    if (!more && !retry) {
      params.page = 0;
      params.term = this.query.trim();
      frame.items = [];
      frame.suggestions = [];
      frame.more = false;
      frame.failures = [];
      this.top();
    } else if (more) params.page++;
    if ((!frame.site || frame.site === 'all') && !params.term) {
      frame.message = '输入关键词搜索已启用的来源';
      return;
    }
    this.filters = false;
    this.busy = true;
    frame.message = '';
    try {
      this.cancelSearch();
      this.searchSession = this.service.searchSession(this.context());
      const result = await this.searchSession.search(retry || frame.site,params);
      if (!this.alive || id !== this.ticket) return;
      const seen = new Set<string>(frame.items.map(comicKey));
      frame.items = frame.items.concat(result.items.filter((w: ComicWork): boolean => !seen.has(comicKey(w))));
      frame.failures = (retry ? frame.failures.filter((s: ComicTag): boolean => s.id !== retry) : []).concat(result.failures);
      frame.query = params;
      frame.more = result.more || (retry.length > 0 && frame.more);
      frame.suggestions = result.suggestions;
      if (result.title) frame.title = result.title;
      if (frame.items.length === 0 && !frame.failures.length) frame.message = '没有找到匹配的公开作品，可以换个关键词或筛选条件';
      this.refresh();
    } catch(e) { if (id === this.ticket) frame.message = comicError(e); }
    finally { if (id === this.ticket) this.busy = false; }
  }

  private explore(site: string,kind: string,target: string,heading: string): void {
    const frame = new ComicView();
    frame.site = site;
    frame.query.kind = kind;
    frame.query.target = target;
    frame.title = heading;
    this.push(frame);
    this.search();
  }

  private async open(work: ComicWork,root: boolean = false,fromShelf: boolean = false): Promise<void> {
    if (work.directory) { this.explore('kavita','directory',work.location,work.title); return; }
    const frame = new ComicView();
    frame.screen = 'detail';
    frame.site = work.source;
    frame.work = work;
    if (!root) this.push(frame);
    else this.view = frame;
    this.refresh();
    this.view.original = this.profile.originals.includes(comicKey(work));
    const sub = this.selected()?.subscription;
    const current = this.view;
    if (sub) {
      current.language = sub.language;
      current.group = sub.group;
      current.issues = sub.issues;
      if (work.source === 'kavita' && work.location) {
        try { this.service.personal(work.source,work.scope).remember(work); } catch(e) { current.message = comicError(e); }
      }
    } else if (work.source === 'mangadex') current.language = this.initialLanguage(work);
    if (!this.siteEnabled(work.source)) { current.message = '来源已关闭。收藏、目录和进度仍在，重新启用后可阅读。'; return; }
    if (fromShelf && sub) {
      try { this.service.check(work); }
      catch(e) { current.message = comicError(e); return; }
      if (sub.refresh) current.message = sub.refresh;
      return;
    }
    await this.details(false);
  }

  private initialLanguage(work: ComicWork): string {
    return work.languages.some((v: string): boolean => v.startsWith('zh')) ? 'zh' :
      work.languages.includes('en') ? 'en' : work.languages.includes('ja') ? 'ja' : work.languages[0] || 'zh';
  }

  private async details(replace: boolean): Promise<void> {
    const frame = this.view;
    const id = ++this.ticket;
    this.busy = true;
    frame.message = '';
    try {
      const work = await this.service.detail(frame.work);
      if (this.ticket !== id) return;
      frame.work = work;
      const rows = await this.service.directory(work,frame.language);
      if (this.ticket !== id) return;
      const sub = this.selected()?.subscription;
      if (sub && rows.length && frame.language === sub.language && ComicIssue.additions(sub.issues,rows) < 0 && !replace) {
        frame.message = '有旧版本不在本次结果中，已保留收藏目录';
        frame.issues = sub.issues;
      } else if (rows.length) frame.issues = rows;
      else {
        frame.message = work.source === 'xkcd' ? '该期为互动内容，请打开原站' : '此语言暂时没有可直接阅读的章节，请切换语言或前往原站';
        if (!sub || frame.language !== sub.language) frame.issues = [];
      }
      this.busy = false;
      if (work.source === 'mangadex' && this.siteEnabled('bangumi') && !this.profile.originals.includes(comicKey(work))) {
        try {
          const enriched = await this.service.metadata.enrich(work);
          if (this.ticket === id && !frame.original) frame.work = enriched;
        } catch (_) { /* optional metadata must not block the reader */ }
      }
    } catch(e) { if (id === this.ticket) frame.message = comicError(e); }
    finally { if (this.ticket === id) this.busy = false; }
  }

  private ordered(): ComicIssue[] {
    const v = this.view;
    const rows = v.site === 'mangadex' ? ComicIssue.versions(v.issues,v.language,v.group,v.versions) : v.issues.slice();
    if (v.reverse) rows.reverse();
    return rows;
  }

  private readOrder(): ComicIssue[] {
    const rows = this.view.site === 'mangadex' ? ComicIssue.versions(this.view.issues,this.view.language,
      this.view.group,false) : this.view.issues.slice();
    if (this.issue.id) {
      const i = rows.findIndex((c: ComicIssue): boolean => ComicIssue.identity(c) === ComicIssue.identity(this.issue));
      if (i >= 0) rows[i] = this.issue;
    }
    return rows;
  }

  private begin(): void {
    const target = this.view.issues.find((i: ComicIssue): boolean => i.id === this.saved.issue);
    const rows = this.ordered();
    const first = this.view.reverse ? rows[rows.length - 1] : rows[0];
    if (this.saved.issue && !target) { this.toast('原章节不在此目录中，请手动选择'); return; }
    if (target || first) this.read(target || first);
    else this.toast('请先选择有可读章节的语言');
  }

  private replacement: string = '';
  private async read(issue: ComicIssue,confirmed: boolean = false): Promise<void> {
    if (this.busy || !issue || !this.alive) return;
    const frame = this.view;
    const work = frame.work;
    const sub = this.selected()?.subscription;
    const switching = sub && !sub.issues.some((c: ComicIssue): boolean => c.id === issue.id);
    if (switching && !confirmed) {
      this.getUIContext().showAlertDialog({title:'使用新目录？',message:'打开“' + issue.title + '”后，首张图读取成功才会替换收藏目录和阅读位置。旧记录会保存到本机恢复点。',
        primaryButton:{value:'保留原目录',action:(): void => {}},
        secondaryButton:{value:'确认切换',action:(): void => { this.read(issue,true); }}
      });
      return;
    }
    const id = ++this.ticket;
    this.busy = true;
    frame.message = '';
    try {
      const saved = this.downloads.offline(work,issue);
      const sheets = saved.length ? saved : await this.service.sheets(work,issue);
      if (!this.alive || id !== this.ticket) return;
      if (!sheets.length) throw new Error('该章节没有可读页面');
      if (this.reading) this.leave();
      this.replacement = sub && switching ? ComicLibrary.revision(sub) : '';
      this.sheets = sheets;
      this.loaded.clear();
      this.stamp = '';
      this.pages = ComicService.chapters(work,issue,sheets);
      this.issue = issue;
      this.favIndex = this.readOrder().findIndex((i: ComicIssue): boolean => i.id === issue.id);
      this.page = this.saved.issue === issue.id ? Math.min(sheets.length-1,Math.max(0,this.saved.page)) : 0;
      const tall = sheets.filter((s: ComicSheet): boolean => s.width > 0 && s.height / s.width > 2.6).length;
      this.options = ComicDisplay.options(this.saved.options || this.selected()?.comicOptions,tall * 2 >= sheets.length ? 1 : 0);
      this.readerLayer = '';
      this.reading = true;
    } catch(e) {
      if (id === this.ticket) {
        frame.message = comicError(e);
        if (this.reading) this.toast(frame.message);
      }
    } finally { if (id === this.ticket) this.busy = false; }
  }

  private resolve(row: ChapterRecord,retry: boolean): Promise<string> {
    return this.service.resolve(this.view.work,this.issue,this.sheets,row,this.options.quality,retry);
  }

  private decoded(row: ChapterRecord): void {
    if (!this.reading || row.remoteChapter !== this.issue.id || row.remotePage === undefined ||
      this.pages[row.remotePage]?.remoteKey !== row.remoteKey) return;
    this.loaded.add(row.remotePage);
    if (this.page === row.remotePage) {
      if (!this.guideChecked) {
        this.guideChecked = true;
        this.comicGuide = FeatureGuide.pending(this.context(),true);
      }
      this.remember(this.page);
    }
  }

  private finishGuide(): void {
    this.comicGuide = undefined;
    if (this.active && this.reading && this.loaded.has(this.page)) this.started = Date.now();
  }

  private moveGuide(delta: number): void {
    if (!this.comicGuide) return;
    const step = FeatureGuide.move(this.context(),this.comicGuide.id,delta);
    if (step) this.comicGuide = step;
    else this.finishGuide();
  }

  private remember(index: number): void {
    if (!this.alive || !this.reading || !this.loaded.has(index)) return;
    const stamp = this.issue.id + ':' + index + JSON.stringify(this.options);
    if (this.stamp === stamp) return;
    try {
      const lib = this.service.library;
      const v = this.view;
      if (this.replacement) {
        lib.refresh(comicKey(v.work),v.issues,v.language,v.group,true,this.replacement,this.issue.id);
        this.replacement = '';
      }
      lib.visit(v.work,this.issue,index,this.sheets.length,this.options);
      this.stamp = stamp;
      if (this.active && !this.started && !this.comicGuide) this.started = Date.now();
    } catch(e) { this.toast(comicError(e)); }
  }

  private async next(step: number): Promise<void> {
    if (this.busy) return;
    const rows = this.readOrder();
    const next = this.favIndex + step;
    if (next >= 0 && next < rows.length) {
      await this.read(rows[next]);
      return;
    }
    const w = this.view.work;
    if (w.source !== 'pixiv') return;
    const target = step > 0 ? w.next : w.previous;
    if (!target) return;
    try {
      const work = await this.service.pix.detail(target);
      if (this.alive && this.reading && this.view.work.id === w.id) {
        this.leave();
        await this.open(work);
        if (this.view.work.id === work.id && this.view.issues.length) this.begin();
      }
    } catch(e) { this.toast(comicError(e)); }
  }

  private async saveImage(): Promise<void> {
    if (this.view.work.source !== 'pixiv' || !this.reading) return;
    const row = this.pages[this.page];
    try {
      const path = await this.resolve(row,false);
      const opt = new picker.DocumentSaveOptions();
      opt.newFileNames = ['Pixiv-' + this.view.work.id + '-' + (this.page+1) + '.png'];
      opt.fileSuffixChoices = ['PNG|.png'];
      const chosen = await new picker.DocumentViewPicker(this.context()).save(opt);
      if (!chosen.length) return;
      const original = fs.openSync(path,fs.OpenMode.READ_ONLY);
      try {
        const source = image.createImageSource(original.fd);
        const packer = image.createImagePacker();
        try {
          const output = fs.openSync(chosen[0],fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
          try {
            await packer.packToFile(source,output.fd,{format:'image/png',quality:100});
            fs.fsyncSync(output.fd);
          } finally { fs.closeSync(output); }
        } finally { await packer.release(); await source.release(); }
      } finally { fs.closeSync(original); }
      this.toast('已导出当前页');
    } catch(e) { this.toast('未保存图片，请检查文件权限和可用空间'); }
  }

  private async komgaProgress(send: boolean): Promise<void> {
    const w = this.view.work;
    const issue = this.issue.id;
    const index = this.page;
    try {
      const connection = this.service.personal(w.source,w.scope);
      if (send) {
        if (!this.loaded.has(index)) throw new Error('请等当前页加载完成');
        await connection.sendPage(issue,index);
        this.toast('已发送第 ' + (index+1) + ' 页');
      } else {
        const page = await connection.readPage(issue);
        if (this.reading && this.issue.id === issue && page >= 0 && page < this.pages.length) {
          this.page = page;
          this.remember(page);
          this.toast('已恢复到第 ' + (page+1) + ' 页');
        }
      }
    } catch(e) { this.toast(comicError(e)); }
  }

  private readerAction(kind: string): void {
    if (kind === 'back') { this.leave(); return; }
    if (kind === 'pull') { this.komgaProgress(false); return; }
    if (kind === 'send') {
      this.getUIContext().showAlertDialog({title:'发送进度到 Komga？',message:'只发送当前分册的页码。出现超时时请先读取服务器进度再决定是否重试。',
        primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'发送',action:(): void => { this.komgaProgress(true); }}});
    } else if (kind === 'export') this.permission(true);
  }

  private permission(exporting: boolean,issues: ComicIssue[] = []): void {
    if (!['pixiv','komga'].includes(this.view.work.source)) return;
    this.getUIContext().showAlertDialog({title:exporting ? '保存这一页？' : '保存 ' + issues.length + ' 个分册？',
      message:'仅在拥有作品或获得授权且站点允许时保存。离线页仅存本机，清理缓存不会删除。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'已获授权，保存',action:(): void => {
        if (exporting) { this.saveImage(); return; }
        try {
          this.downloads.enqueue(this.view.work,issues,true);
          this.panel('center',3);
          this.runQueue();
        } catch (e) { this.toast(comicError(e)); }
      }}});
  }

  private runQueue(): void {
    this.downloads.run().catch((e: Error): void => this.toast(comicError(e)));
  }

  private toggleSaved(): void {
    const w = this.view.work;
    if (this.selected()) {
      this.getUIContext().showAlertDialog({title:'取消收藏？',message:'从本机书架移除，保留最近浏览和已保存的离线页。可在本机恢复点找回。',
        primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'移出书架',action:(): void => {
          try { this.service.library.forget(w); this.refresh(); }
          catch(e) { this.toast(comicError(e)); }
        }}});
    } else {
      try {
        this.service.library.add(this.service.api,w,this.view.issues,this.view.language,this.view.group);
        this.refresh();
        this.toast('已加入漫画书架');
      } catch(e) { this.toast(comicError(e)); }
    }
  }

  private requestTranslation(): void {
    const frame = this.view;
    const source = frame.work.source;
    this.getUIContext().showAlertDialog({title:'将公开文字发给翻译服务？',message:(source === 'pixiv' ? '发送本作公开的标题、简介及标签。' :
      '只发送公开的作品简介。') + '接收方为你设置的 LibreTranslate 服务，不发送图片、账号或阅读记录。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'发送并翻译',action:(): void => {
        this.service.metadata.translate(frame.work,true).then((text: string): void => { if (this.alive) frame.translation = text; })
          .catch((e: Error): void => this.toast(comicError(e)));
      }}});
  }

  private official(): void {
    const work = this.view.work;
    const url = work.source === 'xkcd' ? 'https://xkcd.com/' + work.id + '/' : work.source === 'mangadex' ?
      'https://mangadex.org/title/' + work.id : 'https://www.pixiv.net/artworks/' + work.id;
    if (!ComicSource.publicReader(work.source) || !/^[a-zA-Z0-9-]+$/.test(work.id)) return;
    this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{initialUrl:url}});
  }

  private async update(): Promise<void> {
    const id = ++this.ticket;
    this.busy = true;
    try {
      const status = await new ComicUpdates(this.service).run(this.context());
      if (!this.alive || id !== this.ticket) return;
      this.latest = '检查 ' + status.checked + ' 项，新增 ' + status.added + ' 话，待确认 ' + status.needsReview + ' 项' +
        (status.failed.length ? '\n' + status.failed.length + ' 项失败，' + status.failed[0] : '');
      this.refresh();
    } catch(e) { this.toast(comicError(e)); }
    finally { if (this.ticket === id) this.busy = false; }
  }

  private heading(): string {
    if (this.view.screen === 'sources') return this.selection === 'translate' ? '翻译服务' :
      this.selection ? ComicSource.nameOf(this.selection) : '漫画源管理';
    if (this.view.screen === 'detail') return ComicSource.nameOf(this.view.work.source);
    if (this.view.screen === 'center') return '收藏与浏览';
    return this.view.title || '发现漫画';
  }

  private display(value: string): string { return ComicMetadata.script(value,this.profile.script); }

  private setQuery(key: string,v: string): void {
    const q = JSON.parse(JSON.stringify(this.view.query)) as ComicQuery;
    if (key === 'sort') q.sort = v;
    if (key === 'lang') q.lang = v;
    if (key === 'tag') q.tag = v;
    if (key === 'state') q.status = v;
    if (key === 'original') q.original = v;
    if (key === 'art') q.art = v === 'illust';
    if (key === 'period') q.period = v;
    if (key === 'text') q.fullText = v === 'title';
    if (key === 'only') q.readable = !q.readable;
    this.view.query = q;
  }

  private tabs(key: string): string {
    const q = this.view.query;
    if (key === 'sort') return q.sort;
    if (key === 'lang') return q.lang;
    if (key === 'tag') return q.tag;
    if (key === 'original') return q.original;
    if (key === 'state') return q.status;
    if (key === 'period') return q.period;
    if (key === 'art') return q.art ? 'illust' : 'manga';
    if (key === 'text') return q.fullText ? 'title' : 'tag';
    if (key === 'language') return this.view.language;
    if (key === 'center') return String(this.siteTab);
    return '';
  }

  private choose(key: string,value: string): void {
    if (key === 'language') {
      if (this.busy || this.view.language === value) return;
      this.view.language = value;
      this.view.issues = [];
      this.view.limit = 75;
      this.view.group = '';
      this.details(true);
    } else if (key === 'center') {
      this.siteTab = Number(value);
      this.top();
      this.refresh();
    } else {
      this.setQuery(key,value);
      if (['art','period','sort'].includes(key) && !this.filters) {
        if (key === 'period') this.query = '';
        this.search();
      }
    }
  }

  private async toggleFilters(): Promise<void> {
    this.filters = !this.filters;
    if (this.filters && this.view.site === 'mangadex' && !this.tags.length) {
      try { this.tags = await this.service.dex.tags(); } catch(e) { this.toast(comicError(e)); }
    }
  }

  private apply(term: string): void {
    if (this.view.query.kind || this.view.site === 'kavita') {
      this.exploreTerm(this.view.site,term);
      return;
    }
    this.query = term;
    if (this.view.site === 'mangadex') this.setQuery('sort','');
    this.search();
  }

  private exploreTerm(site: string,term: string,tag: string = ''): void {
    const v = new ComicView();
    v.site = site;
    v.query.term = term;
    v.query.tag = tag;
    v.query.sort = '';
    if (site === 'pixiv') v.query.art = this.view.work.type === 'illustration';
    this.push(v);
    this.search();
  }

  private chooseGroup(): void {
    const groups = Array.from(new Set<string>(this.view.issues.map((c: ComicIssue): string => c.group)
      .filter((val: string): boolean => !!val)));
    if (!groups.length) { this.toast('暂无发布组信息'); return; }
    const choices = ['按语言优先'].concat(groups);
    this.getUIContext().showTextPickerDialog({range:choices,selected:Math.max(0,choices.indexOf(this.view.group)),onAccept:(r: TextPickerResult) => {
      this.view.group = Number(r.index) ? choices[Number(r.index)] : '';
      this.view.versions = false;
      const sub = this.selected()?.subscription;
      if (sub && sub.language === this.view.language && ComicIssue.additions(sub.issues,this.view.issues) >= 0) {
        try {
          this.service.library.refresh(comicKey(this.view.work),this.view.issues,this.view.language,this.view.group,true);
          this.refresh();
        } catch(e) { this.toast(comicError(e)); }
      }
    }});
  }

  private modify(fn: (p: ComicProfile) => void): void {
    try { this.profile = this.service.library.update(fn); }
    catch(e) { this.toast(comicError(e)); }
  }

  private menu(w: ComicWork): void {
    const items = w.source === 'pixiv' ? ['查看详情','隐藏这个作品','屏蔽这位画师'] : ['查看详情','隐藏这个作品'];
    this.getUIContext().showTextPickerDialog({range:items,selected:0,onAccept:(r: TextPickerResult) => {
      const i = Number(r.index);
      if (!i) { this.open(w); return; }
      const key = i === 1 ? comicKey(w) : 'artist:' + w.creator;
      if (i === 2 && !w.creator) { this.toast('未提供画师编号'); return; }
      this.modify((p: ComicProfile): void => { if (!p.blocked.includes(key)) p.blocked.push(key); });
      this.view.items = this.view.items.filter((v: ComicWork): boolean => i === 1 ? comicKey(v) !== key : v.creator !== w.creator);
      this.toast('已隐藏，可在收藏与浏览中恢复');
    }});
  }

  @Builder
  private textButton(title: string,action: () => void) {
    Text(title).height(40).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.accent())
      .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).onClick(() => action())
  }

  @Builder
  private chip(label: string,active: boolean,action: () => void) {
    Text(label).fontSize(14).fontWeight(active ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(active ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_body'))
      .backgroundColor(active ? this.accent() : $r('app.color.ui_surface_button'))
      .padding({left:14,right:14}).height(36).borderRadius(18).maxLines(1)
      .onClick(() => action())
  }

  @Builder
  private secondary(value: string) {
    Text(value).fontSize(13).lineHeight(21).fontColor($r('app.color.ui_text_secondary')).width('100%')
  }

  @Builder
  private strip(names: string[],values: string[],key: string) {
    Scroll() {
      Row({space:8}) {
        ForEach(names,(name: string,i: number) => {
          this.chip(name,this.tabs(key) === values[i],() => this.choose(key,values[i]))
        },(s: string): string => key + s + this.tabs(key))
      }
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  @Builder
  private header() {
    Row({space:14}) {
      Text('‹').width(34).height(46).fontSize(32).fontColor($r('app.color.ui_text_primary'))
        .accessibilityText('返回').onClick(() => this.close())
      Text(this.heading()).layoutWeight(1).fontSize(21).fontWeight(FontWeight.Bold)
        .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
      if (this.view.screen === 'browse') { this.textButton('收藏与浏览',() => this.panel('center')) }
      if (this.view.screen !== 'sources') {
        this.textButton('来源',() => this.panel('sources'))
      }
    }.width('100%').padding({left:20,right:20,top:8,bottom:6})
  }

  @Builder
  private sourceBar() {
    Scroll() {
      Row({space:8}) {
        this.chip('全部',this.view.site === 'all',() => this.changeSite('all'))
        ForEach(this.providers(),(v: ComicSource) => {
          this.chip(v.name,this.view.site === v.key,() => this.changeSite(v.key))
        },(s: ComicSource): string => s.key + this.view.site)
      }
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  @Builder
  private searchBox() {
    Row({space:8}) {
      TextInput({text:this.query,placeholder:this.view.site === 'pixiv' ? '标签、标题、作品或画师链接' :
        this.view.site === 'xkcd' ? '输入期号，留空看最新一期' : '搜索漫画作品'})
        .enterKeyType(EnterKeyType.Search).height(46).layoutWeight(1).borderRadius(17)
        .backgroundColor($r('app.color.ui_surface')).maxLength(160)
        .onChange((v: string) => { this.query = v; }).onSubmit(() => this.apply(this.query))
      Button('搜索').height(44).fontSize(15).backgroundColor(this.accent()).onClick(() => this.apply(this.query))
      if (['mangadex','pixiv'].includes(this.view.site)) {
        this.textButton(this.filters ? '收起' : '筛选',() => { this.toggleFilters(); })
      }
    }.width('100%')
  }

  @Builder
  private filterPanel() {
    Column({space:12}) {
      if (this.view.site === 'mangadex') {
        this.secondary('译本语言')
        this.strip(['全部','简中','繁中','英文','日文','韩文'],['','zh','zh-hk','en','ja','ko'],'lang')
        this.secondary('原作语言')
        this.strip(['不限','日语','韩语','中文','英语'],['','ja','ko','zh','en'],'original')
        this.strip(['全部状态','连载中','已完结','休刊中'],['','ongoing','completed','hiatus'],'state')
        if (this.tags.length) {
          Scroll() {
            Row({space:8}) {
              this.chip('全部题材',!this.view.query.tag,() => this.setQuery('tag',''))
              ForEach(this.tags,(t: ComicTag) => {
                this.chip(t.title,this.view.query.tag === t.id,() => this.setQuery('tag',t.id))
              },(t: ComicTag): string => t.id + this.view.query.tag)
            }
          }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        }
        Row() {
          Text('仅显示有可读目录的作品').fontSize(14).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          Toggle({type:ToggleType.Switch,isOn:this.view.query.readable}).selectedColor(this.accent())
            .onChange((flag: boolean): void => { if (this.view.query.readable !== flag) this.setQuery('only',''); })
        }.width('100%')
        this.secondary('会逐本检查目录，默认检查中文。图片节点可能暂不可用。')
      } else {
        this.strip(['按标签','标题和简介'],['tag','title'],'text')
        Row({space:10}) {
          this.textButton('两列',() => this.modify((p: ComicProfile) => { p.columns = 2; }))
          this.textButton('三列',() => this.modify((p: ComicProfile) => { p.columns = 3; }))
          Blank()
          this.textButton('清除搜索历史',() => this.modify((p: ComicProfile) => { p.queries = []; }))
        }.width('100%')
        if (this.profile.queries.length) { this.words(this.profile.queries) }
      }
      Row({space:12}) {
        this.textButton('重置',() => { this.view.query = new ComicQuery(); this.query = ''; })
        Blank()
        Button('应用筛选').height(40).fontSize(15).backgroundColor(this.accent()).onClick(() => this.search())
      }.width('100%')
    }.width('100%').padding(14).borderRadius(20).backgroundColor($r('app.color.ui_surface'))
  }

  @Builder
  private words(words: string[]) {
    Scroll() {
      Row({space:14}) {
        ForEach(words,(word: string) => {
          this.textButton('# ' + word,() => this.apply(word))
        },(word: string): string => word)
      }
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  private columns(): number {
    if (this.surfaceWidth >= 820) return 5;
    if (this.surfaceWidth >= 630) return 4;
    return this.view.site === 'pixiv' && this.profile.columns === 3 && this.surfaceWidth >= 350 ? 3 : 2;
  }
  private tileWidth(): number { return Math.max(95,(this.surfaceWidth-40-14*(this.columns()-1))/this.columns()); }
  private visible(): ComicWork[] {
    if (this.view.screen !== 'center') return this.view.items;
    if (this.siteTab === 1) return this.profile.history.map((v: ComicVisit): ComicWork => v.work);
    return this.favorites.map((b: BookRecord): ComicWork => b.subscription!.work);
  }
  private subtitle(work: ComicWork): string {
    if (this.view.screen === 'center' && this.siteTab === 1) {
      const visit = this.profile.history.find((v: ComicVisit): boolean => comicKey(v.work) === comicKey(work));
      if (visit) return visit.label + ' · 第 ' + (visit.page+1) + ' 页';
    }
    const record = this.favorites.find((b: BookRecord): boolean => b.stableSource === comicKey(work));
    const unread = record?.subscription?.unread.length || 0;
    if (unread > 0) return unread + ' 话未读';
    return [work.state,work.authors.join('、')].filter((t: string): boolean => !!t).join(' · ') ||
      ComicSource.nameOf(work.source);
  }

  @Builder
  private card(work: ComicWork) {
    Column({space:6}) {
      Stack({alignContent:Alignment.TopStart}) {
        ComicCover({work:work,service:this.service}).width('100%').height('100%')
        if (this.view.site === 'all' || this.view.screen === 'center' || work.count > 1) {
          Text(work.count > 1 ? work.count + ' 页' : ComicSource.nameOf(work.source))
            .backgroundColor('#A61B1F29').fontColor(Color.White).fontSize(11)
            .padding({left:8,right:8,top:4,bottom:4}).borderRadius(8).margin(8)
        }
      }.width('100%').height(this.tileWidth() * (work.type === 'illustration' ? 1.12 : 1.34))
      Text(this.display(work.title)).fontWeight(FontWeight.Medium).fontSize(15).lineHeight(21).maxLines(2)
        .textOverflow({overflow:TextOverflow.Ellipsis}).width('100%').fontColor($r('app.color.ui_text_primary'))
      Text(this.subtitle(work)).fontSize(12).maxLines(1).width('100%')
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_secondary'))
    }.width(this.tileWidth()).margin({bottom:10}).onClick(() => { this.open(work,false,this.view.screen === 'center' && this.siteTab === 0); })
      .gesture(LongPressGesture().onAction(() => this.menu(work)))
  }

  @Builder
  private tiles() {
    Flex({wrap:FlexWrap.Wrap,justifyContent:FlexAlign.Start,alignItems:ItemAlign.Start,space:{main:LengthMetrics.vp(13),cross:LengthMetrics.vp(9)}}) {
      ForEach(this.visible(),(item: ComicWork) => {
        this.card(item)
      },(v: ComicWork): string => comicKey(v) + v.title + this.view.screen + this.siteTab + this.profile.script + this.subtitle(v))
    }.width('100%')
  }

  @Builder
  private feedback() {
    if (this.busy) {
      Row({space:10}) {
        LoadingProgress().width(24).height(24).color(this.accent())
        Text(this.view.query.readable ? '正在检查可读目录…' : '正在加载…').fontSize(14).fontColor($r('app.color.ui_text_secondary'))
        Blank()
        this.textButton('停止',() => { this.cancelSearch(); this.ticket++; this.busy = false; this.view.message = '已停止加载'; })
      }.width('100%').padding(12)
    } else if (this.view.message) {
      Row({space:12}) {
        Text(this.view.message).fontSize(14).lineHeight(22).fontColor($r('app.color.ui_text_secondary')).layoutWeight(1)
        this.textButton(this.view.screen === 'detail' && !this.siteEnabled(this.view.site) ? '设置' : '重试',() => {
          if (this.view.screen === 'detail') {
            if (this.siteEnabled(this.view.site)) this.details(false);
            else this.panel('sources');
          } else this.search();
        })
      }.width('100%').padding(14).borderRadius(16).backgroundColor($r('app.color.ui_surface'))
    }
  }

  @Builder
  private discover() {
    Scroll(this.scroller) {
      Column({space:14}) {
        if (!this.view.query.kind) {
          this.sourceBar()
          if (this.view.site !== 'kavita') { this.searchBox() }
          if (this.view.site === 'mangadex') {
            this.strip(['推荐','关注榜','最近更新'],['rating','followedCount','latestUploadedChapter'],'sort')
          }
          if (this.view.site === 'pixiv') {
            this.strip(['漫画','插画'],['manga','illust'],'art')
            this.strip(['推荐','日榜','周榜','月榜','新作'],['recommend','daily','weekly','monthly','new'],'period')
          }
          if (this.filters) { this.filterPanel() }
        }
        if (this.view.site === 'pixiv' && this.view.suggestions.length) { this.words(this.view.suggestions) }
        if (this.view.site === 'pixiv' && this.view.query.kind === 'artist') {
          this.textButton(this.followed(this.view.query.target) ? '已关注 · 取消关注' : '关注画师',
            () => this.follow(this.view.query.target,this.view.title))
        }
        if (!this.providers().length) {
          this.secondary('还没有启用漫画来源，请从右上角选择来源。')
        }
        ForEach(this.view.failures,(v: ComicTag) => {
          Row({space:12}) {
            Text(ComicSource.nameOf(v.id) + ' · ' + v.title).layoutWeight(1).fontSize(14).lineHeight(22)
              .fontColor($r('app.color.ui_text_secondary'))
            this.textButton('重试',() => { this.search(false,v.id); })
          }.width('100%').padding(14).backgroundColor($r('app.color.ui_surface')).borderRadius(16)
        },(v: ComicTag): string => v.id + v.title)
        if (this.view.site === 'kavita') {
          ForEach(this.view.items,(w: ComicWork) => {
            Row({space:12}) {
              Text(w.title).fontSize(16).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
              Text(w.state + '  ›').fontSize(14).fontColor(this.accent())
            }.padding(18).width('100%').borderRadius(16).backgroundColor($r('app.color.ui_surface')).onClick(() => this.open(w))
          },(w: ComicWork): string => comicKey(w))
        } else {
          this.tiles()
        }
        this.feedback()
        if (this.view.more && !this.busy) {
          this.textButton('加载更多',() => { this.search(true); })
        }
      }.width('100%').padding({left:20,right:20,top:8,bottom:58})
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  private followed(id: string): boolean {
    return this.profile.artists.some((a: ComicTag): boolean => a.id === id);
  }

  private follow(id: string,name: string): void {
    try { this.service.library.follow(id,name); this.refresh(); }
    catch(e) { this.toast(comicError(e)); }
  }

  private tracking(): void {
    const sub = this.selected()?.subscription;
    if (!sub) return;
    try { this.service.library.tracking(comicKey(sub.work),!sub.enabled); this.refresh(); }
    catch(e) { this.toast(comicError(e)); }
  }

  private showOriginal(): void {
    this.view.original = !this.view.original;
    if (this.view.site === 'mangadex') {
      const key = comicKey(this.view.work);
      this.modify((p: ComicProfile): void => {
        p.originals = p.originals.filter((v: string): boolean => v !== key);
        if (this.view.original) p.originals.push(key);
      });
    }
  }

  @Builder
  private info(work: ComicWork) {
    Row({space:18}) {
      ComicCover({work:work,service:this.service}).width(this.surfaceWidth > 520 ? 145 : 108).height(this.surfaceWidth > 520 ? 195 : 154)
      Column({space:8}) {
        Text(this.view.original ? work.original || work.title : this.display(work.title))
          .fontSize(22).lineHeight(30).fontWeight(FontWeight.Bold).maxLines(4).textOverflow({overflow:TextOverflow.Ellipsis})
          .fontColor($r('app.color.ui_text_primary')).width('100%')
        if (work.creator) {
          Text(work.authors.join('、') + '  ›').fontSize(15).fontColor(this.accent()).maxLines(2)
            .onClick(() => this.explore('pixiv','artist',work.creator,work.authors[0] || '画师'))
        } else if (work.authors.length) {
          Text(work.authors.join('、')).fontSize(14).fontColor($r('app.color.ui_text_secondary')).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
        }
        this.secondary([work.state,work.year,work.score ? 'Bangumi ' + work.score : ''].filter((t: string): boolean => !!t).join(' · '))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').alignItems(VerticalAlign.Top)
    Row({space:10}) {
      Button(this.saved.issue ? '继续阅读 · 第 ' + (this.saved.page+1) + ' 页' : '开始阅读')
        .fontSize(15).height(46).layoutWeight(1.5).backgroundColor(this.accent())
        .enabled(!this.busy && this.view.issues.length > 0 && this.siteEnabled(work.source)).onClick(() => this.begin())
      Button(this.selected() ? '已收藏' : '收藏').fontSize(15).height(46).layoutWeight(1)
        .backgroundColor($r('app.color.ui_surface_button')).fontColor($r('app.color.ui_text_primary'))
        .enabled(!!this.selected() || (!this.busy && this.view.issues.length > 0)).onClick(() => this.toggleSaved())
    }.width('100%')
    if (this.saved.label) { this.secondary('上次读到 ' + this.saved.label + ' · ' + (this.saved.page+1) + '/' + this.saved.total) }
    if (work.description || work.caption) {
      Text(this.view.original ? work.caption || work.description : this.display(work.description)).width('100%')
        .fontSize(15).lineHeight(24).maxLines(this.view.full ? 250 : 4).textOverflow({overflow:TextOverflow.Ellipsis})
        .fontColor($r('app.color.ui_text_body')).onClick(() => { this.view.full = !this.view.full; })
    }
    if (this.view.translation) { this.secondary('机器翻译 · ' + this.view.translation) }
    if (work.tags.length) {
      Scroll() {
        Row({space:8}) {
          ForEach(work.tags,(tag: ComicTag) => {
            this.chip(tag.title,false,() => this.exploreTerm(work.source,work.source === 'pixiv' ? tag.id : '',
              work.source === 'mangadex' ? tag.id : ''))
          },(t: ComicTag): string => t.id)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start).scrollBar(BarState.Off)
    }
    Flex({wrap:FlexWrap.Wrap,space:{main:LengthMetrics.vp(16)}}) {
      this.textButton('刷新目录',() => { this.details(true); })
      if (ComicSource.publicReader(work.source)) { this.textButton('打开原站',() => this.official()) }
      if (work.source === 'pixiv' || work.source === 'mangadex') {
        this.textButton(this.view.original ? '中文优先' : '看原文',() => this.showOriginal())
        this.textButton('翻译资料',() => this.requestTranslation())
      }
      if (work.source === 'pixiv') {
        if (work.creator) {
          this.textButton(this.followed(work.creator) ? '取消关注' : '关注画师',() => this.follow(work.creator,work.authors[0]))
        }
        if (work.series) { this.textButton('系列目录',() => this.explore('pixiv','series',work.series,work.seriesTitle)) }
        this.textButton('相似作品',() => this.explore('pixiv','related',work.id,'相似作品'))
      }
      if (this.selected() && (work.source === 'mangadex' || work.source === 'komga' || !!work.series)) {
        this.textButton(this.selected()?.subscription?.enabled ? '暂停追更' : '开启追更',() => this.tracking())
      }
      if (this.selected() && work.source === 'komga') {
        this.textButton('离线保存未读',() => this.permission(false,this.view.issues.slice((this.selected()?.currentChapterIndex || 0) +
          (this.saved.issue && this.saved.page + 1 === this.saved.total ? 1 : 0))))
      }
    }.width('100%')
  }

  private langOptions(): string[] {
    const langs = ['zh','zh-hk','en','ja'].concat(this.view.work.languages);
    return Array.from(new Set<string>(langs));
  }

  private langLabel(lang: string): string {
    const label: Record<string,string> = {'zh':'简中优先','zh-hk':'繁中优先','en':'英文','ja':'日文','ko':'韩文','es':'西语','fr':'法语'};
    return label[lang] || lang;
  }

  @Builder
  private detail() {
    Scroll(this.scroller) {
      Column({space:14}) {
        this.info(this.view.work)
        this.feedback()
        Row({space:12}) {
          Text('目录').fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          Text(String(this.ordered().length)).fontColor($r('app.color.ui_text_muted')).fontSize(13)
          Blank()
          if (this.view.site === 'mangadex') {
            this.textButton(this.view.versions ? '合并译本' : '全部版本',() => { this.view.versions = !this.view.versions; })
          }
          this.textButton(this.view.reverse ? '正序' : '倒序',() => { this.view.reverse = !this.view.reverse; })
        }.width('100%')
        if (this.view.site === 'mangadex') {
          this.strip(this.langOptions().map((v: string): string => this.langLabel(v)),this.langOptions(),'language')
          this.textButton('优先发布组 · ' + (this.view.group || '按语言优先') + '  ›',() => this.chooseGroup())
        }
        ForEach(this.ordered().slice(0,this.view.limit),(c: ComicIssue) => {
          Row({space:10}) {
            Column({space:5}) {
              Text(c.title).fontSize(16).lineHeight(23).fontWeight(FontWeight.Medium).maxLines(3)
                .textOverflow({overflow:TextOverflow.Ellipsis})
                .fontColor(this.saved.issue === c.id ? this.accent() : $r('app.color.ui_text_primary')).width('100%')
              if (c.language || c.group || c.date) {
                this.secondary([this.langLabel(c.language).replace('优先',''),c.group,c.date].filter((s: string): boolean => !!s).join(' · '))
              }
            }.layoutWeight(1).onClick(() => { this.read(c); })
            if (this.selected() && ['pixiv','komga'].includes(this.view.site)) {
              this.textButton('离线',() => this.permission(false,[c]))
            } else {
              Text('›').fontSize(19).fontColor($r('app.color.ui_text_muted')).onClick(() => { this.read(c); })
            }
          }.width('100%').padding(15).borderRadius(16).backgroundColor($r('app.color.ui_surface'))
        },(c: ComicIssue): string => c.id + this.saved.issue + !!this.selected() + c.title)
        if (this.view.limit < this.ordered().length) {
          this.textButton('显示更多章节',() => { this.view.limit += 75; })
        }
      }.width('100%').padding({left:20,right:20,top:12,bottom:58}).alignItems(HorizontalAlign.Start)
    }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  private clearHistory(): void {
    this.getUIContext().showAlertDialog({title:'清空最近浏览？',message:'收藏中的阅读进度会保留，未收藏作品的试读位置将移除。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'清空',action:(): void => {
        this.modify((p: ComicProfile): void => { p.history = []; });
      }}});
  }

  private removeJob(job: ComicJob): void {
    this.getUIContext().showAlertDialog({title:'移除这份离线副本？',message:'仅移除此分册的离线页，不影响原书库和本机收藏。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'移除',action:(): void => {
        try { this.downloads.remove(job); } catch(e) { this.toast(comicError(e)); }
      }}});
  }

  private offlineTitle(job: ComicJob): string {
    const book = this.favorites.find((b: BookRecord): boolean => b.stableSource === job.key);
    return (book?.title || '已移出的收藏') + ' · ' + job.issue.title;
  }

  private showArtist(a: ComicTag): void {
    this.modify((p: ComicProfile): void => {
      p.artistUnread = p.artistUnread.filter((id: string): boolean => id !== a.id);
    });
    this.explore('pixiv','artist',a.id,a.title);
  }

  @Builder
  private center() {
    Column({space:10}) {
      Column() {
        this.strip(['收藏','最近浏览','关注','离线队列'],['0','1','2','3'],'center')
      }.padding({left:20,right:20})
      Scroll(this.scroller) {
        Column({space:14}) {
          if (this.siteTab === 0) {
            Row({space:12}) {
              Text('追更中心').layoutWeight(1).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
              Button(this.busy ? '正在检查…' : '检查更新').fontSize(14).height(40).enabled(!this.busy)
                .backgroundColor(this.accent()).onClick(() => this.update())
            }.width('100%')
            this.secondary(this.latest || '检查作品新章节和已关注画师的动态。译本变化时保留原目录。')
            if (this.profile.blocked.length) {
              this.textButton('恢复已隐藏的 ' + this.profile.blocked.length + ' 项',() => this.modify((p: ComicProfile) => { p.blocked = []; }))
            }
          } else if (this.siteTab === 1) {
            this.textButton('清空最近浏览',() => this.clearHistory())
          }
          if (this.siteTab <= 1) {
            if (this.visible().length) { this.tiles() }
            else { this.secondary(this.siteTab === 0 ? '收藏在线漫画后就会出现在这里。' : '还没有在线阅读记录。') }
          } else if (this.siteTab === 2) {
            if (!this.profile.artists.length) { this.secondary('在 Pixiv 作品详情里关注画师，即可在这里查看近期投稿。') }
            ForEach(this.profile.artists,(a: ComicTag) => {
              Row() {
                Text(a.title).fontSize(16).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
                this.textButton(this.profile.artistUnread.includes(a.id) ? '有新作  ›' : '查看作品  ›',() => this.showArtist(a))
              }.padding(14).width('100%').borderRadius(16).backgroundColor($r('app.color.ui_surface')).onClick(() => this.showArtist(a))
            },(a: ComicTag): string => a.id + this.profile.artistUnread.includes(a.id))
          } else {
            this.secondary(this.profile.wifi ? '仅 Wi-Fi，返回前台继续。离线文件与临时缓存分开保存。' :
              '允许移动网络，返回前台继续。离线文件与临时缓存分开保存。')
            if (!this.profile.jobs.length) { this.secondary('收藏后可在分册旁选择离线保存。') }
            ForEach(this.profile.jobs,(job: ComicJob) => {
              Column({space:10}) {
                Text(this.offlineTitle(job)).fontWeight(FontWeight.Medium).fontSize(16).width('100%').fontColor($r('app.color.ui_text_primary'))
                Progress({value:job.completed,total:Math.max(1,job.pages)}).width('100%').color(this.accent())
                this.secondary(job.state + ' · ' + job.completed + '/' + job.pages + (job.message ? ' · ' + job.message : ''))
                Row({space:16}) {
                  if (job.state !== '已保存') {
                    this.textButton(job.state === '保存中' ? '暂停' : '继续',() => {
                      try {
                        this.downloads.pause(job,job.state === '保存中');
                        if (job.state !== '保存中') this.runQueue();
                      } catch(e) { this.toast(comicError(e)); }
                    })
                  } else {
                    this.textButton('打开',() => {
                      const item = this.favorites.find((b: BookRecord): boolean => b.stableSource === job.key);
                      if (item?.subscription) {
                        this.open(item.subscription.work,false,true).then(() => { this.read(job.issue); });
                      } else this.toast('请先重新收藏本作品');
                    })
                  }
                  Blank()
                  this.textButton('移除',() => this.removeJob(job))
                }.width('100%')
              }.padding(16).borderRadius(16).backgroundColor($r('app.color.ui_surface'))
            },(j: ComicJob): string => j.key + j.issue.id + j.state + j.completed + j.message)
          }
        }.width('100%').padding({left:20,right:20,top:12,bottom:58})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }

  build() {
    Stack() {
      if (this.reading) {
        OnlineComicReader({chapters:this.pages,page:$page,options:$options,readerLayer:$readerLayer,guiding:!!this.comicGuide,
          title:this.view.work.title + ' · ' + this.issue.title,source:this.view.work.source,
          canNext:this.favIndex + 1 < this.readOrder().length || !!this.view.work.next,
          canPrev:this.favIndex > 0 || !!this.view.work.previous,
          ready:(c: ChapterRecord): void => this.decoded(c),change:(n: number): void => this.remember(n),
          move:(step: number): void => { this.next(step); },action:(key: string): void => this.readerAction(key),
          resolver:(c: ChapterRecord,retry: boolean): Promise<string> => this.resolve(c,retry)
        })
        if (this.busy) { LoadingProgress().width(38).height(38).color(Color.White) }
        if (this.comicGuide) {
          OnboardingOverlay({step:this.comicGuide,tint:this.accent(),
            onNext:(): void => this.moveGuide(1),onPrev:(): void => this.moveGuide(-1),
            onSkip:(): void => { FeatureGuide.skip(this.context(),true); this.finishGuide(); }})
        }
      } else {
        Column() {
          this.header()
          Stack() {
            if (this.view.screen === 'browse') { this.discover() }
            else if (this.view.screen === 'detail') { this.detail() }
            else if (this.view.screen === 'center') { this.center() }
            else {
              ComicSites({service:this.service,profile:$profile,selection:$selection,accent:this.accent()})
            }
          }.width('100%').layoutWeight(1)
        }.safeAreaPadding({top:8,bottom:8}).width('100%').height('100%')
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_background'))
      .onAreaChange((_,area: Area): void => { this.surfaceWidth = Number(area.width) || 360; })
  }
}
