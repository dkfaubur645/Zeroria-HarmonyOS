import { InkDialog } from '../components/InkDialog';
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
import { RouteBar } from '../components/RouteBar';
import { InkIcon } from '../components/InkIcon';
import { InkTheme } from '../data/InkTheme';
import { Pixiv } from '../comic/Pixiv';
import { ComicOption, ComicSites } from '../components/ComicSites';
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
  artist: boolean = false;
  grid: boolean = false;
  artistFilter: string = '';
  order: string = '';
  tab: number = 0;
  pageLimit: number = 120;
  pendingFeed: boolean = false;
  resumeCenter: boolean = false;
}

@Component
struct ComicAction {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop title: string = '';
  @Prop primary: boolean = false;
  @Prop available: boolean = true;
  @Prop arrow: boolean = false;
  open: () => void = () => {};

  build() {
    Button({type:ButtonType.Normal}) {
      Row({space:5}) {
        Text(this.title).fontSize(15).fontWeight(FontWeight.Bold).maxLines(2)
          .textOverflow({overflow:TextOverflow.Ellipsis}).textAlign(TextAlign.Center)
          .fontColor(!this.available ? $r('app.color.ui_text_muted') : this.primary ? Color.White : InkTheme.accent(this.tint))
          .flexShrink(1)
        if (this.arrow) { InkIcon({symbol:14,tint:InkTheme.accent(this.tint),side:16}) }
      }.justifyContent(FlexAlign.Center)
    }.width('100%').constraintSize({minHeight:48}).padding({left:8,right:8,top:10,bottom:10})
      .borderRadius(14).backgroundColor(this.primary && this.available ? InkTheme.fill(this.tint) : InkTheme.soft(this.tint))
      .accessibilityText(this.title).enabled(this.available).onClick(() => this.open())
  }
}

@Component
struct ComicSkeleton {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop pixiv: boolean = false;
  @Prop columns: number = 2;
  @State pulse: number = 0.55;

  build() {
    Column({space:16}) {
      if (!this.pixiv) {
        Row().height(148).width('100%').borderRadius(20).backgroundColor(InkTheme.soft(this.tint))
      }
      Row({space:this.pixiv ? 12 : 9}) {
        ForEach([0,1,2].slice(0,this.pixiv ? this.columns : 3),(n: number) => {
          Row().height(this.pixiv ? n === 1 ? 152 : 180 : 146).layoutWeight(1)
            .borderRadius(this.pixiv ? 14 : 12).backgroundColor(this.pixiv ? InkTheme.soft(this.tint) : $r('app.color.ui_surface'))
        })
      }.width('100%')
    }.width('100%').accessibilityText('正在加载漫画').opacity(this.pulse).onAppear(() => {
      this.getUIContext().animateTo({duration:750,iterations:-1,playMode:PlayMode.Alternate,curve:Curve.EaseInOut},
        (): void => { this.pulse = 1; });
    })
  }
}

@Entry
@Component
struct ComicHub {
  @StorageLink('readerTint') private tint: number = 0;
  @StorageLink('appInForeground') @Watch('foregroundChanged') private active: boolean = true;
  @State private view: ComicView = new ComicView();
  @StorageLink('comicQueueChange') @Watch('queueUpdated') private queueStamp: number = 0;
  private queueUpdated(): void {
    if (this.alive && this.route === 'offline') this.refresh();
  }

  @State private profile: ComicProfile = new ComicProfile();
  @State private favorites: BookRecord[] = [];
  @State private selection: string = '';
  @State private query: string = '';
  @State private busy: boolean = false;
  @State private sheet: string = '';
  @State private field: string = '';
  @State private draft: ComicQuery = new ComicQuery();
  @State private focused: boolean = false;
  @State private surfaceHeight: number = 780;
  @State private refreshing: boolean = false;
  @State private pickedWork: ComicWork = new ComicWork();
  @State private pixHidden: string[] = [];
  private route: string = '';
  private turn: number = 0;
  private carousel: number = -1;
  private scrolling: boolean = false;
  private canAppend: boolean = false;
  private visiblePage: boolean = true;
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
  @State private updating: boolean = false;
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
    return InkTheme.accent(this.tint);
  }

  private fill(): ResourceColor { return InkTheme.fill(this.tint); }
  private soft(): ResourceColor { return InkTheme.soft(this.tint); }

  // Rotate only the first five recommendations, and only while the user is idle at the top.
  private nextFeature(): void {
    const v = this.view;
    if (!this.active || !this.visiblePage || this.reading || this.busy || this.sheet || this.focused ||
      this.scrolling || !this.featured() || v.query.sort !== 'rating' || v.items.length < 2) return;
    try { if (this.scroller.currentOffset().yOffset > 0) return; } catch (_) { return; }
    const rows = v.items.slice();
    const index = 1 + this.turn++ % (Math.min(5,rows.length)-1);
    const old = rows[index];
    rows[index] = rows[0];
    rows[0] = old;
    v.items = rows;
  }

  onPageShow(): void { this.visiblePage = true; }
  onPageHide(): void { this.visiblePage = false; }

  private toast(text: string): void {
    if (!this.alive) return;
    try { this.getUIContext().getPromptAction().showToast({message:text}); }
    catch (_) { /* the route has just closed */ }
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
    if (this.carousel < 0) this.carousel = setInterval((): void => this.nextFeature(),8000);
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
    this.route = params?.route || '';
    if (['sources','library'].includes(this.route)) {
      this.view.screen = 'sources';
      if (this.route === 'library') this.selection = 'library';
      return;
    }
    this.view.site = this.route === 'pixiv' && this.siteEnabled('pixiv') ? 'pixiv' :
      this.siteEnabled('mangadex') ? 'all' : this.providers()[0]?.key || '';
    if (this.view.site === 'pixiv') this.view.query.period = 'daily';
    if (['center','offline','history','follows','favorites'].includes(this.route)) {
      this.view.screen = 'center';
      this.siteTab = ['center','history','follows','offline','favorites'].indexOf(this.route);
    } else if (this.view.site === 'all' || this.view.site === 'pixiv' || this.view.site === 'xkcd') {
      this.search();
    }
  }

  aboutToDisappear(): void {
    clearInterval(this.carousel);
    this.carousel = -1;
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
    // A source settings detour can cancel the very first feed before it returns.
    this.view.pendingFeed = this.view.screen === 'browse' && this.busy && !this.view.items.length && !this.query.trim() &&
      !this.view.query.kind && ['all','mangadex','pixiv','xkcd'].includes(this.view.site);
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    this.selection = '';
    this.view.resumeCenter = this.sheet === 'center';
    this.dismissSheet();
    this.queryBlur();
    this.refreshing = false;
    this.scrolling = false;
    this.view.tab = this.siteTab;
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
    if (this.sheet) {
      if (this.sheet === 'filters' && this.field) this.field = '';
      else this.dismissSheet();
      return true;
    }
    if (this.selection) {
      if (this.selection === 'library' && this.route === 'library') return false;
      this.selection = this.selection === 'translate' ? 'language' : this.route === 'library' ? 'library' : '';
      this.refresh();
      return true;
    }
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    const previous = this.history.pop();
    if (!previous) return false;
    this.view = previous;
    this.siteTab = this.view.tab;
    this.refreshing = false;
    this.refresh();
    this.query = this.view.query.term;
    if (this.view.screen === 'detail') {
      if (!this.siteEnabled(this.view.site)) this.view.message = '来源已关闭。收藏、目录和进度仍在，重新启用后可阅读。';
      else if (this.view.message.startsWith('来源已关闭')) this.view.message = '';
    }
    if (this.view.screen === 'browse') {
      if (!this.siteEnabled(this.view.site) && this.view.site !== 'all') this.changeSite(this.providers()[0]?.key || '');
      this.view.items = this.view.items.filter((w: ComicWork): boolean => this.siteEnabled(w.source));
      if (this.view.pendingFeed) {
        this.view.pendingFeed = false;
        this.search();
      }
    }
    this.top(this.view.offset);
    if (this.view.resumeCenter) this.showSheet('center');
    return true;
  }
  onBackPress(): boolean { return this.back(); }
  private close(): void { if (!this.back()) this.getUIContext().getRouter().back(); }
  private panel(name: string,index: number = 0): void {
    if (name === 'center' && this.view.screen !== 'center' && this.sheet !== 'center') {
      this.siteTab = index;
      this.showSheet('center');
      this.refresh();
      return;
    }
    const frame = new ComicView();
    frame.screen = name;
    this.push(frame);
    this.siteTab = index;
    this.refresh();
  }
  private changeSite(key: string): void {
    this.cancelSearch();
    this.ticket++;
    this.busy = false;
    this.dismissSheet();
    this.refreshing = false;
    this.queryBlur();
    const frame = new ComicView();
    frame.site = key;
    if (key === 'pixiv') frame.query.period = 'daily';
    this.view = frame;
    this.query = '';
    if (key && (key !== 'all' || this.siteEnabled('mangadex'))) this.search();
  }

  private async search(more: boolean = false,retry: string = ''): Promise<void> {
    const id = ++this.ticket;
    const frame = this.view;
    const params = JSON.parse(JSON.stringify(frame.query)) as ComicQuery;
    if (!more && !retry) {
      params.page = 0;
      params.term = this.query.trim();
      frame.items = [];
      frame.query = params;
      this.turn = 0;
      this.canAppend = false;
      frame.suggestions = [];
      frame.more = false;
      frame.failures = [];
      this.top();
    } else if (more) params.page++;
    // An empty aggregate query displays the public MangaDex feed only.
    const feed = frame.site === 'all' && !params.term && this.siteEnabled('mangadex');
    if ((!frame.site || frame.site === 'all') && !params.term && !feed) {
      frame.message = '选择来源或输入关键词';
      this.busy = false;
      this.refreshing = false;
      this.cancelSearch();
      return;
    }
    this.dismissSheet();
    this.busy = true;
    frame.message = '';
    try {
      this.cancelSearch();
      this.searchSession = this.service.searchSession(this.context());
      const result = await this.searchSession.search(retry || (feed ? 'mangadex' : frame.site),params);
      if (!this.alive || id !== this.ticket) return;
      const seen = new Set<string>(frame.items.map(comicKey));
      frame.items = frame.items.concat(result.items.filter((w: ComicWork): boolean => !seen.has(comicKey(w))));
      frame.failures = (retry ? frame.failures.filter((s: ComicTag): boolean => s.id !== retry) : []).concat(result.failures);
      frame.query = params;
      frame.more = result.more || (retry.length > 0 && frame.more);
      frame.suggestions = result.suggestions;
      if (result.title) frame.title = result.title;
      if (params.kind === 'artist') frame.artist = true;
      if (frame.items.length === 0 && !frame.failures.length) frame.message = '没有找到匹配的公开作品，可以换个关键词或筛选条件';
      this.refresh();
    } catch(e) { if (id === this.ticket) frame.message = comicError(e); }
    finally { if (id === this.ticket) { this.busy = false; this.refreshing = false; } }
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
  private async read(issue: ComicIssue,confirmed: boolean = false,startPage: number = -1): Promise<void> {
    if (this.busy || !issue || !this.alive) return;
    const frame = this.view;
    const work = frame.work;
    const sub = this.selected()?.subscription;
    const switching = sub && !sub.issues.some((c: ComicIssue): boolean => c.id === issue.id);
    if (switching && !confirmed) {
      InkDialog.show(this.getUIContext(),{title:'使用新目录？',message:'打开“' + issue.title + '”后，首张图读取成功才会替换收藏目录和阅读位置。旧记录会保存到本机恢复点。',
        primaryButton:{value:'保留原目录',action:(): void => {}},
        secondaryButton:{value:'确认切换',action:(): void => { this.read(issue,true,startPage); }}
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
      this.page = startPage >= 0 ? Math.min(startPage,sheets.length-1) : this.saved.issue === issue.id ? Math.min(sheets.length-1,Math.max(0,this.saved.page)) : 0;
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
    return this.service.resolve(this.view.work,this.issue,this.sheets,row,ComicDisplay.quality(this.options,this.view.work.source),retry);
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
      InkDialog.show(this.getUIContext(),{title:'发送进度到 Komga？',message:'只发送当前分册的页码。出现超时时请先读取服务器进度再决定是否重试。',
        primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'发送',action:(): void => { this.komgaProgress(true); }}});
    } else if (kind === 'export') this.permission(true);
  }

  private permission(exporting: boolean,issues: ComicIssue[] = []): void {
    if (!['pixiv','komga'].includes(this.view.work.source)) return;
    InkDialog.show(this.getUIContext(),{title:exporting ? '保存这一页？' : '保存 ' + issues.length + ' 个分册？',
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
      InkDialog.show(this.getUIContext(),{title:'取消收藏？',message:'从本机书架移除，保留最近浏览和已保存的离线页。可在本机恢复点找回。',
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
    InkDialog.show(this.getUIContext(),{title:'将公开文字发给翻译服务？',message:(source === 'pixiv' ? '发送本作公开的标题、简介及标签。' :
      '只发送公开的作品简介。') + '接收方为你设置的 LibreTranslate 服务，不发送图片、账号或阅读记录。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'发送并翻译',action:(): void => {
        this.service.metadata.translate(frame.work,true).then((text: string): void => { if (this.alive) frame.translation = text; })
          .catch((e: Error): void => this.toast(comicError(e)));
      }}});
  }

  private async official(): Promise<void> {
    const work = this.view.work;
    const url = work.source === 'xkcd' ? 'https://xkcd.com/' + work.id + '/' : work.source === 'mangadex' ?
      'https://mangadex.org/title/' + work.id : 'https://www.pixiv.net/artworks/' + work.id;
    if (!ComicSource.publicReader(work.source) || !/^[a-zA-Z0-9-]+$/.test(work.id)) return;
    try { await this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{initialUrl:url,comicWeb:true}}); }
    catch (_) { this.toast('暂时无法打开网站，请稍后重试'); }
  }

  private async showBookmarks(): Promise<void> {
    this.dismissSheet();
    try {
      await this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{comicWeb:true,showBookmarks:true}});
    } catch (_) { this.toast('暂时无法打开网页书签，请稍后重试'); }
  }

  private async update(): Promise<void> {
    if (this.updating) return;
    this.updating = true;
    try {
      const status = await new ComicUpdates(this.service).run(this.context());
      if (!this.alive) return;
      this.latest = '检查 ' + status.checked + ' 项，新增 ' + status.added + ' 话，待确认 ' + status.needsReview + ' 项' +
        (status.failed.length ? '\n' + status.failed.length + ' 项失败，' + status.failed[0] : '');
      this.refresh();
    } catch(e) { this.toast(comicError(e)); }
    finally { if (this.alive) this.updating = false; }
  }

  private heading(): string {
    if (this.view.screen === 'sources') return ComicSites.label(this.selection);
    if (this.view.screen === 'detail') return '作品详情';
    if (this.view.screen === 'center') return this.centerName(this.siteTab);
    return this.view.query.kind && !this.view.artist ? this.view.title || '漫画' : '漫画';
  }

  private centerName(index: number): string {
    return ['追更中心','最近浏览','关注与动态','离线管理','我的收藏'][index] || '漫画';
  }

  private display(value: string): string { return ComicMetadata.script(value,this.profile.script); }
  private queryBlur(): void {
    if (this.focused) this.getUIContext().getFocusController().clearFocus();
    this.focused = false;
  }
  private dismissSheet(): void {
    this.field = '';
    this.sheet = '';
  }
  private showSheet(kind: string): void {
    this.queryBlur();
    this.field = '';
    this.sheet = kind;
  }
  private dex(): boolean {
    return this.view.site === 'mangadex' || this.view.site === 'all' && this.siteEnabled('mangadex');
  }
  private featured(): boolean {
    return this.view.screen === 'browse' && this.dex() && !this.view.query.term && !this.view.query.kind;
  }

  private apply(term: string): void {
    this.queryBlur();
    this.dismissSheet();
    const site = this.view.site;
    const word = term.trim();
    if (this.view.artist) {
      const target = Pixiv.id(word,true);
      if (!target) { this.toast('请输入画师 ID 或主页链接'); return; }
      this.explore('pixiv','artist',target,'画师作品');
      this.query = word;
      return;
    }
    if (!word && !['komga','xkcd','pixiv'].includes(site)) {
      this.query = '';
      if (this.dex()) this.feed('rating');
      else this.toast('请输入关键词');
      return;
    }
    if (this.view.query.kind || site === 'kavita') { this.exploreTerm(site,word); return; }
    this.query = word;
    const q = JSON.parse(JSON.stringify(this.view.query)) as ComicQuery;
    q.term = word;
    if (this.dex()) q.sort = '';
    this.view.query = q;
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

  private feed(kind: string): void {
    this.queryBlur();
    const q = JSON.parse(JSON.stringify(this.view.query)) as ComicQuery;
    if (kind === 'readable') q.readable = !q.readable;
    else {
      this.query = '';
      q.term = '';
      q.sort = kind === 'completed' ? 'rating' : kind;
      if (kind === 'completed') q.status = q.status === 'completed' ? '' : 'completed';
    }
    this.view.query = q;
    this.search();
  }

  private pixivTab(index: number): void {
    this.queryBlur();
    if (index === 3) { this.showSheet('pixiv'); return; }
    if (index === 2 && this.view.artist) return;
    const artist = this.view.artist;
    const frame = new ComicView();
    frame.site = 'pixiv';
    frame.query.art = index === 1;
    frame.query.period = this.view.query.period;
    frame.query.fullText = this.view.query.fullText;
    frame.artist = index === 2;
    if (frame.artist || artist) this.query = '';
    this.ticket++;
    this.cancelSearch();
    this.busy = false;
    this.refreshing = false;
    this.view = frame;
    if (!frame.artist) this.search();
  }

  private pixivChoice(index: number): void {
    this.queryBlur();
    if (this.view.artist) {
      this.view.artistFilter = ['','manga','illustration'][index];
      this.top();
      return;
    }
    const q = JSON.parse(JSON.stringify(this.view.query)) as ComicQuery;
    if (q.term) q.fullText = index === 1;
    else { q.period = ['daily','weekly','monthly','recommend','new'][index]; this.query = ''; }
    this.view.query = q;
    this.search();
  }

  private pixChoices(): string[] {
    if (this.view.artist) return this.view.query.target ? ['全部投稿','漫画作品','插画作品'] : [];
    return this.view.query.term ? ['标签','标题与简介'] : ['日榜','周榜','月榜','推荐','新作'];
  }
  private pixActive(): number {
    if (this.view.artist) return ['','manga','illustration'].indexOf(this.view.artistFilter);
    if (this.view.query.term) return this.view.query.fullText ? 1 : 0;
    return ['daily','weekly','monthly','recommend','new'].indexOf(this.view.query.period);
  }

  private async filters(): Promise<void> {
    this.draft = JSON.parse(JSON.stringify(this.view.query)) as ComicQuery;
    this.showSheet('filters');
    if (!this.tags.length) {
      try {
        const tags = await this.service.dex.tags();
        if (this.alive) this.tags = tags;
      } catch(e) { if (this.sheet === 'filters') this.toast(comicError(e)); }
    }
  }
  private filterValues(key: string): string[] {
    if (key === '题材') return [''].concat(this.tags.map((t: ComicTag): string => t.id));
    if (key === '状态') return ['','ongoing','completed','hiatus'];
    if (key === '地区') return ['','ja','ko','zh','other','en'];
    if (key === '译文') return ['zh-all','zh','zh-hk','en','ja','ko','any'];
    return ['','followedCount','latestUploadedChapter','rating'];
  }
  private filterNames(key: string): string[] {
    if (key === '题材') return ['全部题材'].concat(this.tags.map((t: ComicTag): string => t.title));
    if (key === '状态') return ['全部状态','连载中','已完结','暂停'];
    if (key === '地区') return ['全部地区','日本','韩国','中国','其他','英语'];
    if (key === '译文') return ['中文','简中','繁中','英文','日文','韩文','全部译文'];
    return ['默认排序','热度','更新时间','评分'];
  }
  private filterValue(key: string): string {
    const d = this.draft;
    if (key === '译文') return d.lang || (this.query.trim() ? 'any' : 'zh-all');
    return key === '题材' ? d.tag : key === '状态' ? d.status : key === '地区' ? d.original : d.sort;
  }
  private filterTitle(key: string): string {
    return this.filterNames(key)[Math.max(0,this.filterValues(key).indexOf(this.filterValue(key)))];
  }
  private selectFilter(i: number): void {
    const key = this.field;
    const v = this.filterValues(key)[i];
    if (key === '题材') this.draft.tag = v;
    else if (key === '状态') this.draft.status = v;
    else if (key === '地区') this.draft.original = v;
    else if (key === '译文') this.draft.lang = v;
    else this.draft.sort = v;
    this.field = '';
  }
  private applyFilters(): void {
    this.view.site = 'mangadex';
    this.view.query = JSON.parse(JSON.stringify(this.draft)) as ComicQuery;
    this.search();
  }

  private chooseLanguage(lang: string): void {
    this.dismissSheet();
    if (this.busy) return;
    if (!lang) { this.view.versions = true; return; }
    this.view.versions = false;
    if (this.view.language === lang) return;
    this.view.language = lang;
    this.view.issues = [];
    this.view.limit = 75;
    this.view.group = '';
    this.details(true);
  }

  private groups(): string[] {
    return [''].concat(Array.from(new Set<string>(this.view.issues.map((c: ComicIssue): string => c.group)
      .filter((val: string): boolean => !!val))));
  }

  private chooseGroup(name: string): void {
    this.dismissSheet();
    this.view.group = name;
    this.view.versions = false;
    const sub = this.selected()?.subscription;
    if (sub && sub.language === this.view.language && ComicIssue.additions(sub.issues,this.view.issues) >= 0) {
      try {
        this.service.library.refresh(comicKey(this.view.work),this.view.issues,this.view.language,this.view.group,true);
        this.refresh();
      } catch(e) { this.toast(comicError(e)); }
    }
  }

  private modify(fn: (p: ComicProfile) => void): void {
    try { this.profile = this.service.library.update(fn); }
    catch(e) { this.toast(comicError(e)); }
  }

  private menu(w: ComicWork): void {
    this.pickedWork = w;
    this.showSheet('item');
  }

  private hide(creator: boolean): void {
    this.dismissSheet();
    const work = this.pickedWork;
    const key = creator ? 'artist:' + work.creator : comicKey(work);
    if (creator && !work.creator) { this.toast('未提供画师编号'); return; }
    this.modify((p: ComicProfile): void => { if (!p.blocked.includes(key)) p.blocked.push(key); });
    this.view.items = this.view.items.filter((v: ComicWork): boolean => creator ? v.creator !== work.creator : comicKey(v) !== key);
    this.toast('已隐藏，可在漫画源管理中恢复');
  }

  private restoreBlocked(): void {
    this.modify((p: ComicProfile): void => { p.blocked = []; });
    this.pixHidden = [];
    this.dismissSheet();
    if (this.view.screen === 'browse') this.search();
    else if (!this.profile.blocked.length) this.toast('已恢复，刷新后可见');
  }

  @Builder
  private tool(symbol: number,title: string,action: () => void) {
    Button({type:ButtonType.Normal}) {
      InkIcon({symbol:symbol,side:22,tint:$r('app.color.ui_text_primary')})
    }.backgroundColor(Color.Transparent).width(48).height(48).padding(0).borderRadius(14)
      .accessibilityText(title).onClick(() => action())
  }

  @Builder
  private header() {
    Row() {
      this.tool(10,'返回',() => this.close())
      Text(this.heading()).fontWeight(FontWeight.Bold)
        .fontSize(this.view.screen === 'browse' ? 25 : this.view.screen === 'detail' ? 21 : 22)
        .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
        .constraintSize({maxWidth:this.view.screen === 'browse' ? '35%' : '68%'})
      if (this.view.screen === 'browse') {
        Row({space:4}) {
          Text(this.view.site === 'all' || !this.view.site ? '全部来源' : ComicSource.nameOf(this.view.site))
            .fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent()).maxLines(1)
            .textOverflow({overflow:TextOverflow.Ellipsis}).flexShrink(1)
          InkIcon({symbol:14,side:16,tint:this.accent()})
        }.layoutWeight(1).height(48).padding({left:12,right:8}).accessibilityGroup(true)
          .accessibilityText('搜索范围，' + (this.view.site === 'all' ? '全部来源' : ComicSource.nameOf(this.view.site)))
          .onClick(() => this.showSheet('sources'))
        this.tool(7,'漫画工具',() => this.showSheet('tools'))
        this.tool(13,'漫画源管理',() => this.panel('sources'))
      } else {
        Blank()
        if (this.view.screen === 'detail') {
          this.tool(9,'刷新',() => { if (!this.busy) this.details(true); })
          if (ComicSource.publicReader(this.view.site)) {
            Row({space:3}) {
              Text('原站').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
              InkIcon({symbol:15,side:16,tint:this.accent()})
            }.height(48).padding({left:8,right:10}).onClick(() => this.official())
          }
        } else if (this.view.screen === 'sources' && !this.selection) {
          Row({space:5}) {
            InkIcon({symbol:16,side:17,tint:this.accent()})
            Text('编辑').fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.accent())
          }.height(38).padding({left:12,right:12}).backgroundColor(this.soft()).borderRadius(12).onClick(() => { this.selection = 'order'; })
        }
      }
    }.width('100%').padding({left:4,right:this.view.screen === 'sources' ? 10 : 6,top:11,bottom:4})
  }

  private placeholder(): string {
    if (this.view.site === 'xkcd') return '输入期号，留空看最新';
    if (this.view.site !== 'pixiv') return '搜索漫画作品';
    return this.view.artist ? '画师 ID 或主页链接' : this.view.query.fullText ? '标题、简介或作品 ID' : '标签、作品 ID 或链接';
  }

  @Builder
  private searchBox() {
    Row({space:9}) {
      InkIcon({symbol:5,tint:$r('app.color.ui_text_muted'),side:19})
      TextInput({text:this.query,placeholder:this.placeholder()}).fontSize(16)
        .enterKeyType(EnterKeyType.Search).height(48).layoutWeight(1).padding(0).borderRadius(0)
        .maxLength(160).fontColor($r('app.color.ui_text_primary'))
        .placeholderColor($r('app.color.ui_text_muted')).caretColor(this.accent()).backgroundColor(Color.Transparent)
        .onFocus(() => { this.focused = true; })
        .onBlur(() => { this.focused = false; }).onChange((v: string) => { this.query = v; }).onSubmit(() => this.apply(this.query))
      if (this.query.length) {
        this.tool(8,'清空搜索',() => {
          this.query = '';
          if (this.view.query.term || this.view.query.kind) this.changeSite(this.view.site);
        })
      }
      ComicAction({title:'搜索',primary:true,open:(): void => this.apply(this.query)}).width(64)
    }.height(56).padding({left:14,right:5,top:4,bottom:4}).borderRadius(18)
      .backgroundColor($r('app.color.ui_surface')).margin({left:16,right:16,top:6,bottom:6})
      .border({width:this.focused ? 1.5 : 0.65,color:this.focused ? this.accent() : $r('app.color.ui_border')})
      .animation({duration:140,curve:Curve.EaseOut})
  }

  private dexButtons(): string[] {
    const labels = this.dex() ? ['推荐','人气榜','最近更新'] : [];
    if (this.view.site === 'all' && this.siteEnabled('pixiv')) labels.push('Pixiv');
    if (this.dex()) labels.push('分类','完结','仅可读');
    if (this.view.site === 'xkcd') labels.push('最新一期');
    return labels;
  }
  private isActive(name: string): boolean {
    const q = this.view.query;
    if (name === '仅可读') return q.readable;
    if (name === '分类') return !!(q.lang || q.status || q.tag || q.original);
    if (name === '完结') return q.status === 'completed';
    if (name === '最新一期') return !q.term;
    return !q.term && (name === '推荐' && q.sort === 'rating' || name === '人气榜' && q.sort === 'followedCount' ||
      name === '最近更新' && q.sort === 'latestUploadedChapter');
  }
  private shortcut(name: string): void {
    if (name === '分类') { this.filters(); return; }
    if (name === 'Pixiv') { this.changeSite('pixiv'); return; }
    const value: Record<string,string> = {'推荐':'rating','人气榜':'followedCount','最近更新':'latestUploadedChapter',
      '完结':'completed','仅可读':'readable','最新一期':''};
    this.feed(value[name]);
  }

  @Builder
  private dexBar() {
    Scroll() {
      Row() {
        ForEach(this.dexButtons(),(name: string) => {
          Text(name === '仅可读' && this.view.query.readable ? '可读 ✓' :
            name === '分类' && this.isActive(name) ? '分类 ✓' : name)
            .fontSize(15).fontColor(this.isActive(name) ? this.accent() : $r('app.color.ui_text_muted'))
            .fontWeight(this.isActive(name) ? FontWeight.Bold : FontWeight.Regular)
            .padding({left:11,right:11}).height(38).borderRadius(13).margin({top:5,bottom:5})
            .backgroundColor(this.isActive(name) ? this.soft() : Color.Transparent).accessibilitySelected(this.isActive(name))
            .onClick(() => this.shortcut(name))
        },(name: string): string => name)
      }.padding({left:8,right:8,bottom:6})
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  @Builder
  private pixivBar() {
    Column({space:3}) {
      Row() {
        ForEach(['漫画','插画','画师','更多'],(name: string,i: number) => {
          Text(name).fontSize(15).textAlign(TextAlign.Center).height(48).layoutWeight(1).borderRadius(13)
            .fontWeight(this.pixCategory() === i ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.pixCategory() === i ? this.accent() : $r('app.color.ui_text_muted'))
            .backgroundColor(this.pixCategory() === i ? $r('app.color.ui_surface') : Color.Transparent)
            .accessibilitySelected(this.pixCategory() === i).onClick(() => this.pixivTab(i))
        })
      }.width('100%').padding(3).borderRadius(16).backgroundColor(this.soft())
      if (!this.view.query.kind || this.view.artist) {
        Row() {
          ForEach(this.pixChoices(),(name: string,i: number) => {
            Text(name).fontSize(13).textAlign(TextAlign.Center).layoutWeight(1).height(38).borderRadius(12)
              .fontWeight(i === this.pixActive() ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(i === this.pixActive() ? this.accent() : $r('app.color.ui_text_muted'))
              .backgroundColor(i === this.pixActive() ? this.soft() : Color.Transparent)
              .accessibilitySelected(i === this.pixActive()).onClick(() => this.pixivChoice(i))
          })
        }.width('100%').height(this.pixChoices().length ? 48 : 0)
      }
      if (this.focused && this.profile.queries.length && !this.view.artist) { this.words(this.profile.queries) }
      if (this.view.artist && this.view.query.target) {
        Row({space:12}) {
          Text(this.view.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(Color.White).layoutWeight(1)
          ComicAction({title:this.followed(this.view.query.target) ? '已关注' : '关注',primary:true,
            open:(): void => this.follow(this.view.query.target,this.view.title)}).width(84)
        }.width('100%').padding(12).backgroundColor(InkTheme.panel(this.tint)).borderRadius(17)
      }
    }.width('100%').padding({left:16,right:16,top:2,bottom:6})
  }

  private pixCategory(): number { return this.view.artist ? 2 : this.view.query.art ? 1 : 0; }

  @Builder
  private words(words: string[]) {
    Scroll() {
      Row({space:8}) {
        ForEach(words,(word: string) => {
          Text(word).fontSize(13).padding({left:14,right:14}).height(48).fontColor(this.accent())
            .backgroundColor(this.soft()).borderRadius(14).onClick(() => this.apply(word))
        },(word: string): string => word)
      }
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  private split(): boolean { return this.surfaceWidth >= 660 && this.surfaceHeight <= 520; }
  private galleryWidth(): number {
    return this.surfaceWidth - (this.split() ? Math.min(388,this.surfaceWidth/2) : 0);
  }
  private columns(): number {
    if (this.view.site === 'pixiv') return this.profile.columns === 3 ? 3 : 2;
    return Math.max(2,Math.floor((this.galleryWidth()-12)/114));
  }
  private tileWidth(): number {
    const gap = this.view.site === 'pixiv' ? 12 : 10;
    return Math.floor((this.galleryWidth()-32-gap*(this.columns()-1))/this.columns());
  }
  private recent(): BookRecord[] {
    return this.favorites.filter((b: BookRecord): boolean => !!b.subscription?.currentId && !!b.lastReadAt)
      .sort((a: BookRecord,b: BookRecord): number => (b.lastReadAt ?? 0) - (a.lastReadAt ?? 0)).slice(0,8);
  }

  private languageOf(work: ComicWork): string {
    const title = work.original || work.title;
    if (/[ぁ-ヿ]/.test(title)) return '日文';
    if (/[가-힣]/.test(title)) return '韩文';
    if (/[一-鿿]/.test(title)) return '中文或纯汉字';
    if (/[A-Za-z]/.test(title)) return '拉丁字母';
    return '其他';
  }

  private pixItems(): ComicWork[] {
    const rows = this.view.items.filter((w: ComicWork): boolean =>
      (!this.view.artistFilter || w.type === this.view.artistFilter) && !this.pixHidden.includes(this.languageOf(w)));
    if (this.view.order === '最新投稿') rows.sort((a: ComicWork,b: ComicWork): number => Number(b.id)-Number(a.id));
    if (this.view.order === '浏览热度') rows.sort((a: ComicWork,b: ComicWork): number => b.views-a.views);
    return rows;
  }

  private subtitle(work: ComicWork): string {
    const lang = work.languages.includes('zh') ? '简中' : work.languages.includes('zh-hk') ? '繁中' : '';
    return [ComicSource.nameOf(work.source),lang,work.authors.join('、'),
      this.view.query.readable && work.source === 'mangadex' ? '目录可读' : ''].filter((s: string): boolean => !!s).join(' · ');
  }

  private titleFor(work: ComicWork): string {
    // Keep the native title as the subtitle when the site's primary title is different.
    const title = work.source === 'mangadex' && !work.chineseTitle && work.title === work.original ?
      (work.aliases && work.aliases[0]) || work.title : work.title;
    return this.display(title);
  }

  private artistFor(work: ComicWork): string {
    return work.source === 'mangadex' ? work.authors[work.authors.length-1] || '未知作者' : work.authors.join('、');
  }

  private panelAlpha(alpha: string): string {
    return '#' + alpha + (InkTheme.panel(this.tint) as string).slice(1);
  }

  @Builder
  private feature(work: ComicWork) {
    Stack() {
      ComicCover({work:work,service:this.service,backdrop:true,radius:20}).width('100%').height('100%').opacity(0.55)
      Row({space:14}) {
        Column() {
          Text(this.view.query.sort === 'followedCount' ? 'MangaDex  /  人气榜首' :
            this.view.query.sort === 'latestUploadedChapter' ? 'MangaDex  /  最近更新' : 'MangaDex  /  精选推荐')
            .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#CAD2E5').maxLines(1)
          Text(this.titleFor(work)).fontSize(21).fontWeight(FontWeight.Bold).fontColor(Color.White)
            .margin({top:9,bottom:3}).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
          Text(this.artistFor(work)).fontSize(13).fontColor('#E5E4ED').maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
          Row({space:5}) {
            Text('查看详情').fontSize(13).fontWeight(FontWeight.Bold).fontColor(Color.White)
            InkIcon({symbol:20,side:15,tint:Color.White})
          }.padding({left:10,right:7,top:6,bottom:6}).backgroundColor('#2CFFFFFF').borderRadius(12).margin({top:13})
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        ComicCover({work:work,service:this.service}).width(90).height(126).shadow({radius:6,color:'#50000000',offsetY:4})
          .rotate({angle:4})
      }.width('100%').height('100%').padding({left:17,right:20,top:12,bottom:12})
        .linearGradient({angle:90,colors:[[InkTheme.panel(this.tint),0],[this.panelAlpha('DC'),0.5],[this.panelAlpha('46'),1]]})
    }.width('100%').height(158).borderRadius(20).clip(true).backgroundColor(InkTheme.panel(this.tint))
      .onClick(() => this.open(work)).gesture(LongPressGesture().onAction(() => this.menu(work)))
      .transition(TransitionEffect.asymmetric(TransitionEffect.OPACITY.animation({duration:170}),TransitionEffect.IDENTITY))
  }

  @Builder
  private resume() {
    Text('继续阅读').fontWeight(FontWeight.Bold).fontSize(16).fontColor($r('app.color.ui_text_primary'))
      .width('100%').padding({top:16,bottom:8})
    Scroll() {
      Row({space:8}) {
        ForEach(this.recent(),(book: BookRecord) => {
          Column({space:4}) {
            Text(book.title).fontSize(14).fontWeight(FontWeight.Bold).maxLines(1).width('100%')
              .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
            Row() {
              Text('第 '+(book.currentPageIndex+1)+' 页').fontSize(12).layoutWeight(1).fontColor($r('app.color.ui_text_muted'))
              InkIcon({symbol:21,side:14,tint:this.accent()})
            }.width('100%')
          }.width(142).padding({left:14,right:14,top:12,bottom:12})
            .borderRadius(14).backgroundColor($r('app.color.ui_surface')).border({width:0.65,color:$r('app.color.ui_border')})
            .onClick(() => {
              if (book.subscription) {
                const work = book.subscription.work;
                this.open(work,false,true).then((): void => {
                  if (this.view.screen === 'detail' && comicKey(this.view.work) === comicKey(work) &&
                    this.alive && !this.view.message && this.view.issues.length) this.begin();
                });
              }
            })
        },(b: BookRecord): string => b.id + ':' + b.currentPageIndex + ':' + b.title)
      }
    }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }

  @Builder
  private tile(work: ComicWork,position: number) {
    Column() {
      Stack({alignContent:Alignment.TopStart}) {
        ComicCover({work:work,service:this.service}).width('100%').height('100%')
        if (this.view.query.sort === 'followedCount') {
          Text(String(position+1)).fontSize(11).fontColor(Color.White).fontWeight(FontWeight.Bold).margin(5)
            .padding({left:5,right:5,top:2,bottom:2}).borderRadius(6).backgroundColor(this.fill())
        }
      }.width('100%').height(Math.round(this.tileWidth()*1.39))
      Text(this.titleFor(work)).fontSize(14).lineHeight(19).fontWeight(FontWeight.Bold).maxLines(2).width('100%')
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary')).margin({top:7})
      Text(this.artistFor(work)).fontSize(12).lineHeight(16).maxLines(1).width('100%').margin({top:2})
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_muted'))
    }.width(this.tileWidth()).onClick(() => this.open(work))
      .gesture(LongPressGesture().onAction(() => this.menu(work)))
  }

  @Builder
  private pixTile(work: ComicWork) {
    Column() {
      Stack({alignContent:Alignment.TopStart}) {
        ComicCover({work:work,service:this.service,naturalWidth:this.tileWidth(),radius:14}).width('100%')
        if (work.rank > 0 && this.view.order !== '浏览热度') {
          Text('#' + work.rank).backgroundColor('#A61B1F29').fontColor(Color.White).fontSize(11)
            .padding({left:7,right:7,top:4,bottom:4}).borderRadius(8).margin(7)
        }
        if (work.count > 1 || this.view.order === '浏览热度' && work.views > 0) {
          Text(this.view.order === '浏览热度' && work.views > 0 ? work.views + ' 浏览' : work.count + ' 页')
            .backgroundColor('#A61B1F29').fontColor(Color.White).fontSize(11).padding({left:7,right:7,top:4,bottom:4})
            .borderRadius(8).position({right:7,bottom:7})
        }
      }.width('100%').onClick(() => this.open(work))
      Text(this.display(work.title)).fontWeight(FontWeight.Bold).fontSize(15).maxLines(2).width('100%')
        .padding({top:7,left:3,right:3,bottom:2}).onClick(() => this.open(work))
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
      Text(work.authors.join('、')).fontSize(12).maxLines(1).width('100%').height(48).padding({left:3,right:3})
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_muted'))
        .onClick(() => {
          if (work.creator) this.explore('pixiv','artist',work.creator,work.authors[0] || '画师');
          else this.open(work);
        })
    }.width(this.tileWidth()).gesture(LongPressGesture().onAction(() => this.menu(work)))
  }

  @Builder
  private result(work: ComicWork) {
    Row({space:14}) {
      ComicCover({work:work,service:this.service}).width(76).height(106)
      Column() {
        Text(this.titleFor(work)).fontWeight(FontWeight.Bold).fontSize(17).maxLines(2).width('100%')
          .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
        Text(this.subtitle(work)).fontSize(13).maxLines(2).width('100%').margin({top:5,bottom:6})
          .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor(this.accent())
        if (work.description) {
          Text(this.display(work.description)).fontSize(13).lineHeight(19).maxLines(2).width('100%')
            .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_muted'))
        }
      }.layoutWeight(1)
    }.width('100%').padding({left:11,right:12,top:11,bottom:11}).backgroundColor($r('app.color.ui_surface'))
      .border({width:0.65,color:$r('app.color.ui_border')}).borderRadius(18).margin({bottom:10})
      .onClick(() => this.open(work)).gesture(LongPressGesture().onAction(() => this.menu(work)))
  }

  @Builder
  private tiles() {
    if (this.featured() && this.view.items.length) {
      ForEach(this.view.items.slice(0,1),(work: ComicWork) => {
        this.feature(work)
      },(w: ComicWork): string => comicKey(w))
      if (this.recent().length && this.view.query.sort === 'rating') { this.resume() }
      Flex({wrap:FlexWrap.Wrap,justifyContent:FlexAlign.Start,alignItems:ItemAlign.Start,
        space:{main:LengthMetrics.vp(10),cross:LengthMetrics.vp(14)}}) {
        ForEach(this.view.items.slice(1),(item: ComicWork,i: number) => {
          this.tile(item,i+1)
        },(w: ComicWork,i: number): string => comicKey(w) + i)
      }.width('100%').margin({top:18})
    } else if (this.view.site === 'pixiv') {
      Row({space:12}) {
        ForEach([0,1,2].slice(0,this.columns()),(column: number) => {
          Column({space:10}) {
            ForEach(this.pixItems().filter((v: ComicWork,i: number): boolean => i%this.columns() === column),(item: ComicWork) => {
              this.pixTile(item)
            },(w: ComicWork): string => comicKey(w))
          }.width(this.tileWidth())
        },(column: number): string => 'column' + column + this.columns())
      }.width('100%').alignItems(VerticalAlign.Top)
      if (this.view.items.length && !this.pixItems().length) {
        Text('本页无符合条件的作品，可继续加载').width('100%').fontSize(14).fontColor($r('app.color.ui_text_muted'))
      }
    } else {
      ForEach(this.view.items,(item: ComicWork) => {
        this.result(item)
      },(w: ComicWork): string => comicKey(w))
    }
  }

  private retry(): void {
    if (this.view.screen === 'detail') {
      if (this.siteEnabled(this.view.site)) this.details(false);
      else this.panel('sources');
    } else if (!this.providers().length) this.panel('sources');
    else this.search();
  }

  @Builder
  private feedback() {
    if (this.busy && (this.view.screen === 'detail' || this.view.items.length || this.view.query.readable)) {
      Row({space:10}) {
        LoadingProgress().color(this.accent()).width(22).height(22)
        Text(this.view.screen === 'detail' ? '正在读取作品和目录…' :
          this.view.query.readable ? '正在检查可读目录…' : '加载更多…')
          .layoutWeight(1).fontSize(14).fontColor($r('app.color.ui_text_muted'))
        Text('停止').fontSize(14).height(44).fontColor(this.accent()).onClick(() => {
          this.cancelSearch();
          this.ticket++;
          this.busy = false;
          this.refreshing = false;
          this.view.message = '已停止加载';
        })
      }.width('100%').padding({left:14,right:14,top:4,bottom:4}).borderRadius(15).backgroundColor($r('app.color.ui_surface'))
    } else if (this.view.message) {
      ComicOption({symbol:1,title:this.view.message,separator:false,open:(): void => this.retry()})
        .backgroundColor($r('app.color.ui_surface')).borderRadius(15)
    }
    ForEach(this.view.failures,(v: ComicTag) => {
      Row({space:10}) {
        InkIcon({symbol:1,side:18,tint:this.accent()})
        Text(ComicSource.nameOf(v.id) + ' · ' + v.title + '，点此重试失败来源').layoutWeight(1).fontSize(13).lineHeight(20)
          .fontColor($r('app.color.ui_text_muted'))
      }.width('100%').padding({left:14,right:14,top:10,bottom:10}).constraintSize({minHeight:48})
        .backgroundColor($r('app.color.ui_surface')).border({width:0.65,color:$r('app.color.ui_border')}).borderRadius(15)
        .margin({bottom:6}).onClick(() => { if (!this.busy) this.search(false,v.id); })
    },(v: ComicTag): string => v.id + v.title)
  }

  @Builder
  private browseControls() {
    Column() {
      this.header()
      if (this.updating || this.latest) {
        ComicOption({symbol:9,title:this.updating ? '正在检查收藏更新…' : this.latest,next:false,separator:false,
          open:(): void => { this.latest = ''; }})
          .backgroundColor($r('app.color.ui_surface')).borderRadius(16).margin({left:16,right:16,bottom:4})
      }
      if ((!this.view.query.kind || this.view.artist) && this.view.site !== 'kavita') {
        this.searchBox()
        if (this.dexButtons().length) { this.dexBar() }
        if (this.view.site === 'pixiv') { this.pixivBar() }
      }
    }.width('100%')
  }

  @Builder
  private gallery() {
    Refresh({refreshing:$$this.refreshing}) {
      Scroll(this.scroller) {
        Column() {
          if (this.view.site === 'pixiv' && this.view.suggestions.length) { this.words(this.view.suggestions) }
          if (!this.providers().length) {
            ComicOption({symbol:13,title:'还没有启用漫画源，点此选择来源',separator:false,open:(): void => this.panel('sources')})
          }
          this.feedback()
          if (this.busy && !this.view.items.length) {
            ComicSkeleton({pixiv:this.view.site === 'pixiv',columns:this.columns()})
          } else if (this.view.site === 'kavita') {
            Column() {
              ForEach(this.view.items,(w: ComicWork) => {
                ComicOption({symbol:w.directory ? 18 : 34,title:w.title,note:w.state,open:(): void => { this.open(w); }})
              },(w: ComicWork): string => comicKey(w))
            }.width('100%').borderRadius(19).backgroundColor($r('app.color.ui_surface')).clip(true)
          } else {
            Column() {
              this.tiles()
            }.width('100%').transition(TransitionEffect.asymmetric(
              TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({y:8})).animation({duration:190,curve:Curve.EaseOut}),
              TransitionEffect.IDENTITY))
          }
          if (this.view.more && !this.busy) {
            ComicAction({title:'加载更多',open:(): void => { this.search(true); }}).width('100%').margin({top:10})
          }
        }.width('100%').padding({left:16,right:16,top:6,bottom:104})
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .onScrollStart(() => { this.scrolling = true; this.canAppend = true; })
        .onScrollStop(() => { this.scrolling = false; })
        .onReachEnd(() => {
          if (this.canAppend && this.view.more && !this.sheet && !this.busy && !this.view.failures.length) {
            this.canAppend = false;
            this.search(true);
          }
        })
    }.onRefreshing(() => {
      if (this.busy || !this.view.site || this.view.artist && !this.view.query.target) this.refreshing = false;
      else this.search();
    }).width('100%').layoutWeight(1)
  }

  @Builder
  private discover() {
    if (this.split()) {
      Row() {
        Scroll() {
          this.browseControls()
        }.height('100%').width(Math.min(388,this.surfaceWidth/2)).align(Alignment.Top).scrollBar(BarState.Off)
        this.gallery()
      }.width('100%').height('100%')
    } else {
      Column() {
        Scroll() {
          this.browseControls()
        }.constraintSize({maxHeight:'65%'}).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
        this.gallery()
      }.width('100%').height('100%')
    }
  }

  private subline(key: string): string {
    if (key === 'pixiv') return '漫画、插画与画师';
    if (key === 'kavita') return '浏览个人 OPDS 书库';
    return '在线检索';
  }
  private sheetTitle(): string {
    const titles: Record<string,string> = {'sources':'搜索范围','tools':'漫画工具','filters':'MangaDex 分类',
      'language':'译本语言','group':'汉化组','item':'作品操作','pixiv':'Pixiv 浏览设置','sort':'排序已加载的作品',
      'script':'按标题文字屏蔽','queries':'搜索历史与热门标签'};
    return this.view.screen === 'center' || this.sheet === 'center' ? this.centerName(this.siteTab) : this.field || titles[this.sheet] || '漫画';
  }

  @Styles
  private panelStyle() {
    .width('100%').borderRadius(19).backgroundColor($r('app.color.ui_surface'))
      .border({width:0.65,color:$r('app.color.ui_border')}).clip(true)
  }

  @Builder
  private sourceOptions() {
    Column() {
      if (this.route === 'shelf') {
        ComicOption({symbol:5,title:'搜索漫画书架',open:(): void => {
          this.dismissSheet();
          AppStorage.setOrCreate<boolean>('comicShelfSearch',true);
          this.getUIContext().getRouter().back();
        }})
      }
      ComicOption({symbol:1,title:'全部来源',note:'聚合已启用的搜索来源',checked:this.view.site === 'all',
        open:(): void => this.changeSite('all')})
      ForEach(this.providers(),(s: ComicSource) => {
        ComicOption({symbol:1,title:s.name,note:this.subline(s.key),checked:this.view.site === s.key,
          open:(): void => this.changeSite(s.key)})
      },(s: ComicSource): string => s.key)
      ComicOption({symbol:13,title:'漫画源管理',separator:false,open:(): void => this.panel('sources')})
    }.panelStyle()
  }

  @Builder
  private filterOptions() {
    if (this.field) {
      Column() {
        ForEach(this.filterNames(this.field),(name: string,i: number) => {
          ComicOption({symbol:1,title:name,checked:this.filterTitle(this.field) === name,next:false,
            open:(): void => this.selectFilter(i)})
        },(name: string,i: number): string => name + i)
      }.panelStyle()
    } else {
      Column() {
        ForEach(['题材','状态','地区','译文','排序'],(key: string) => {
          ComicOption({title:key,value:this.filterTitle(key),separator:key !== '排序',open:(): void => { this.field = key; }})
        })
      }.panelStyle()
      Row({space:8}) {
        ComicAction({title:'重置',open:(): void => { this.draft = new ComicQuery(); this.draft.sort = ''; }}).layoutWeight(1)
        ComicAction({title:'查看漫画',primary:true,open:(): void => this.applyFilters()}).layoutWeight(1)
      }.width('100%').margin({top:14})
    }
  }

  @Builder
  private pixivMenu() {
    Column() {
      ComicOption({symbol:11,title:'最近浏览',open:(): void => this.panel('center',1)})
      ComicOption({symbol:1,title:'关注与动态',open:(): void => this.panel('center',2)})
      ComicOption({symbol:2,title:this.columns() === 2 ? '切换三列' : '切换双列',open:(): void => {
        this.modify((p: ComicProfile) => { p.columns = p.columns === 2 ? 3 : 2; });
        this.dismissSheet();
      }})
      ComicOption({symbol:16,title:'排序 · ' + (this.view.order || '站点顺序'),open:(): void => this.showSheet('sort')})
      ComicOption({symbol:13,title:'按标题文字屏蔽',open:(): void => this.showSheet('script')})
      ComicOption({symbol:5,title:'搜索历史与热门标签',open:(): void => this.showSheet('queries')})
      ComicOption({symbol:8,title:'清空搜索历史',open:(): void => {
        this.modify((p: ComicProfile) => { p.queries = []; });
        this.dismissSheet();
      }})
      if (this.profile.blocked.length || this.pixHidden.length) {
        ComicOption({symbol:23,title:'解除全部屏蔽',open:(): void => this.restoreBlocked()})
      }
      ComicOption({symbol:15,title:'Pixiv 原站',separator:false,open:(): void => {
        this.dismissSheet();
        this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{initialUrl:'https://www.pixiv.net/',comicWeb:true}});
      }})
    }.panelStyle()
  }

  private sortNames(): string[] {
    return this.view.items.some((w: ComicWork): boolean => w.views > 0) ?
      ['站点顺序','最新投稿','浏览热度'] : ['站点顺序','最新投稿'];
  }

  @Builder
  private moreOptions() {
    Column() {
      if (this.sheet === 'item') {
        ComicOption({symbol:1,title:'查看详情',open:(): void => { this.open(this.pickedWork); }})
        ComicOption({symbol:8,title:'屏蔽作品',open:(): void => this.hide(false)})
        if (this.pickedWork.creator) { ComicOption({symbol:4,title:'屏蔽画师',open:(): void => this.hide(true)}) }
      } else if (this.sheet === 'group') {
        ForEach(this.groups(),(group: string) => {
          ComicOption({symbol:1,title:group || '按语言优先',checked:this.view.group === group,next:false,
            open:(): void => this.chooseGroup(group)})
        })
      } else if (this.sheet === 'language') {
        ForEach(this.langOptions(),(lang: string) => {
          ComicOption({symbol:1,title:this.langLabel(lang),checked:this.view.versions ? !lang : this.view.language === lang,
            next:false,open:(): void => this.chooseLanguage(lang)})
        })
      } else if (this.sheet === 'sort') {
        ForEach(this.sortNames(),(name: string) => {
          ComicOption({symbol:16,title:name,next:false,checked:(this.view.order || '站点顺序') === name,
            open:(): void => { this.view.order = name; this.dismissSheet(); this.top(); }})
        })
      } else if (this.sheet === 'script') {
        ForEach(['日文','韩文','中文或纯汉字','拉丁字母','其他'],(name: string) => {
          ComicOption({symbol:13,title:name,next:false,checked:this.pixHidden.includes(name),open:(): void => {
            this.pixHidden = this.pixHidden.includes(name) ? this.pixHidden.filter((s: string): boolean => s !== name) :
              this.pixHidden.concat([name]);
          }})
        })
        Text('按本次浏览中的标题判断，识别可能有误。').fontSize(13).fontColor($r('app.color.ui_text_muted')).padding(15)
      } else if (this.sheet === 'queries') {
        if (!this.profile.queries.length && !this.view.suggestions.length) {
          Text('暂无搜索历史或相关标签').fontSize(14).fontColor($r('app.color.ui_text_muted')).padding(18)
        }
        ForEach(Array.from(new Set<string>(this.profile.queries.concat(this.view.suggestions))),(word: string) => {
          ComicOption({symbol:5,title:word,open:(): void => { this.apply(word); }})
        })
      } else {
        ComicOption({symbol:11,title:'网页书签',open:(): void => { this.showBookmarks(); }})
        ComicOption({symbol:9,title:'查更新',separator:false,open:(): void => {
          this.dismissSheet();
          this.update();
        }})
      }
    }.panelStyle()
  }

  @Builder
  private comicPopup() {
    Stack({alignContent:Alignment.Bottom}) {
      Row().width('100%').height('100%').backgroundColor('#52000000')
        .onClick(() => this.close()).transition(TransitionEffect.OPACITY.animation({duration:150}))
      Column() {
        Row().width(36).height(4).borderRadius(2).backgroundColor('#7364646D').margin({top:10,bottom:4})
        Row() {
          Text(this.sheetTitle()).fontSize(22).fontWeight(FontWeight.Bold).maxLines(2)
            .textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
          this.tool(8,'关闭',() => this.close())
        }.width('100%').padding({left:4,top:6,bottom:10})
        Scroll() {
          Column() {
            if (this.view.screen === 'center' || this.sheet === 'center') { this.centerContent() }
            else if (this.sheet === 'sources') { this.sourceOptions() }
            else if (this.sheet === 'filters') { this.filterOptions() }
            else if (this.sheet === 'pixiv') { this.pixivMenu() }
            else { this.moreOptions() }
          }.width('100%')
        }.constraintSize({maxHeight:Math.max(90,this.surfaceHeight*0.9-100)}).width('100%').scrollBar(BarState.Auto)
      }.width(Math.min(560,this.surfaceWidth-20)).padding({left:16,right:16,bottom:22})
        .margin({bottom:10}).backgroundColor($r('app.color.ui_background')).borderRadius(26).clip(true)
        .onClick(() => {})
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.OPACITY.combine(TransitionEffect.translate({y:'10%'})).animation({duration:210,curve:Curve.EaseOut}),
          TransitionEffect.OPACITY.combine(TransitionEffect.translate({y:'7%'})).animation({duration:140,curve:Curve.EaseIn})))
    }.width('100%').height('100%')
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

  private detailTitle(): string {
    const work = this.view.work;
    return this.view.original ? work.original || work.title : this.titleFor(work);
  }

  @Builder
  private banner() {
    Stack() {
      ComicCover({work:this.view.work,service:this.service,backdrop:true,radius:20}).width('100%').height('100%').opacity(0.32)
      Row({space:14}) {
        ComicCover({work:this.view.work,service:this.service,radius:10}).width(this.surfaceWidth < 350 ? 78 : 94)
          .height(this.surfaceWidth < 350 ? 109 : 132)
        Column() {
          Text(ComicSource.nameOf(this.view.site)).fontSize(12).fontColor('#CAD2E5').fontWeight(FontWeight.Bold).margin({bottom:5})
          Text(this.detailTitle()).fontSize(21).lineHeight(27).fontWeight(FontWeight.Bold).maxLines(3)
            .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor(Color.White)
          if (this.view.work.original && this.view.work.original !== this.detailTitle()) {
            Text(this.view.work.original).fontSize(12).fontColor('#E4E2EF').maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
          }
          Text(this.view.work.authors.join('、')).fontSize(13).fontColor('#E4E2EF').margin({top:8,bottom:4})
            .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
          Text((this.view.work.year + '  ' + (this.view.work.state === '休刊中' ? '暂停' : this.view.work.state)).trim()).fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor('#F8E4C0').maxLines(1)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').padding({left:14,right:12,top:12,bottom:12})
        .linearGradient({angle:90,colors:[['#3310182C',0],[InkTheme.panel(this.tint),1]]})
    }.width('100%').height(this.surfaceWidth < 350 ? 160 : 168).borderRadius(20).clip(true)
      .backgroundColor(InkTheme.panel(this.tint)).margin({top:4,bottom:12})
  }

  @Builder
  private info() {
    if (this.view.issues.length && this.siteEnabled(this.view.site)) {
      Row({space:8}) {
        ComicAction({title:this.saved.issue ? '继续 · 第 ' + (this.saved.page+1) + ' 页' : '开始阅读',primary:true,
          available:!this.busy,open:(): void => this.begin()}).layoutWeight(1)
        ComicAction({title:this.selected() ? '已在书架 ✓' : '收藏到书架',available:!this.busy,
          open:(): void => this.toggleSaved()}).layoutWeight(1)
      }.width('100%').margin({bottom:8})
    }
    if (this.view.work.creator) {
      Row({space:6}) {
        Text(this.view.work.authors.join('、')).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
        Text('画师作品').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
        InkIcon({symbol:20,side:16,tint:this.accent()})
      }.width('100%').padding({left:10,right:8,bottom:4}).constraintSize({minHeight:52})
        .onClick(() => this.explore('pixiv','artist',this.view.work.creator,this.view.work.authors[0] || '画师'))
    }
    if (this.tagsForWork().length) {
      Scroll() {
        Row({space:8}) {
          ForEach(this.tagsForWork(),(tag: ComicTag) => {
            Text(this.view.site === 'pixiv' ? '#' + this.display(tag.title) : this.display(tag.title) + ' ↗')
              .fontSize(15).fontWeight(FontWeight.Bold).padding({left:14,right:14}).height(48).fontColor(this.accent())
              .backgroundColor(this.soft()).borderRadius(14)
              .onClick(() => this.exploreTerm(this.view.site,this.view.site === 'pixiv' ? tag.id : '',
                this.view.site === 'mangadex' ? tag.id : ''))
          },(tag: ComicTag): string => tag.id + tag.title)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start).scrollBar(BarState.Off)
    }
    if (this.view.work.score) {
      Text('Bangumi  ★ ' + this.view.work.score).fontSize(14).fontColor($r('app.color.ui_text_muted')).padding(8)
    }
    if (this.view.work.description || this.view.work.caption) {
      Text(this.view.original ? this.view.work.caption || this.view.work.description : this.display(this.view.work.description))
        .width('100%').fontSize(15).lineHeight(22).maxLines(this.view.full ? 1000 : 3).padding({left:2,right:2,top:10,bottom:6})
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
        .onClick(() => { this.view.full = !this.view.full; })
      if (this.view.work.description.length > 50 || this.view.work.caption.length > 50) {
        Row({space:4}) {
          Text(this.view.full ? '收起简介' : '展开简介').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
          InkIcon({symbol:this.view.full ? 8 : 14,side:15,tint:this.accent()})
        }.height(48).onClick(() => { this.view.full = !this.view.full; })
      }
    }
    if (this.view.translation) {
      Text('机器翻译 · ' + this.view.translation).fontSize(14).lineHeight(21).fontColor($r('app.color.ui_text_muted')).padding(8)
    }
    if (this.selected() && (this.view.site === 'mangadex' || this.view.site === 'komga' || !!this.view.work.series)) {
      Row({space:8}) {
        ComicAction({title:this.selected()?.subscription?.enabled ? '追更中 ✓' : '启用追更',open:(): void => this.tracking()}).layoutWeight(1)
        if (this.view.site === 'komga') {
          ComicAction({title:'离线保存未读',open:(): void => this.permission(false,this.view.issues.slice((this.selected()?.currentChapterIndex || 0) +
            (this.saved.issue && this.saved.page + 1 === this.saved.total ? 1 : 0)))}).layoutWeight(1)
        }
      }.width('100%').margin({top:4,bottom:8})
    }
  }

  private tagsForWork(): ComicTag[] {
    if (this.view.site !== 'mangadex') return this.view.work.tags;
    const main = this.view.work.tags.filter((t: ComicTag): boolean =>
      ['恋爱','校园','冒险','奇幻','悬疑','日常','动作','喜剧'].includes(t.title));
    return main.length ? main : this.view.work.tags;
  }

  @Builder
  private translationOptions() {
    Row({space:8}) {
      ComicAction({title:this.view.original ? '中文优先' : '看原文',open:(): void => this.showOriginal()}).layoutWeight(1)
      ComicAction({title:'翻译资料',open:(): void => this.requestTranslation()}).layoutWeight(1)
      if (this.view.site === 'pixiv') {
        ComicAction({title:'相似作品',open:(): void => this.explore('pixiv','related',this.view.work.id,'相似作品')}).layoutWeight(1)
      }
    }.width('100%').margin({bottom:8})
  }

  private async sibling(id: string): Promise<void> {
    const token = ++this.ticket;
    this.busy = true;
    try {
      const work = await this.service.pix.detail(id);
      if (this.alive && this.ticket === token) this.open(work);
    } catch(e) { if (this.ticket === token) this.toast(comicError(e)); }
    finally { if (this.ticket === token) this.busy = false; }
  }

  private indices(total: number): number[] {
    const pages: number[] = [];
    for (let i = 0; i < Math.min(total,this.view.pageLimit); i++) pages.push(i);
    return pages;
  }

  private cellWidth(pixiv: boolean): number {
    const available = this.surfaceWidth-32;
    const count = Math.max(1,Math.min(pixiv ? 6 : 5,Math.floor(available/(pixiv ? 80 : 102))));
    return Math.floor(available/count)-6;
  }

  @Builder
  private pixivPages() {
    if (this.view.work.seriesTitle) {
      Text(this.view.work.seriesTitle).fontSize(15).fontColor($r('app.color.ui_text_muted')).padding(8)
    }
    if (this.view.work.previous || this.view.work.next || this.view.work.series) {
      Row({space:8}) {
        if (this.view.work.previous) {
          ComicAction({title:'上一篇',open:(): void => { this.sibling(this.view.work.previous); }}).layoutWeight(1)
        }
        if (this.view.work.series) {
          ComicAction({title:'系列目录',open:(): void => this.explore('pixiv','series',this.view.work.series,this.view.work.seriesTitle)})
            .layoutWeight(1)
        }
        if (this.view.work.next) {
          ComicAction({title:'下一篇',open:(): void => { this.sibling(this.view.work.next); }}).layoutWeight(1)
        }
      }.width('100%').margin({bottom:8})
    }
    this.translationOptions()
    if (this.view.work.creator || this.selected()) {
      Row({space:8}) {
        if (this.view.work.creator) {
          ComicAction({title:this.followed(this.view.work.creator) ? '取消关注' : '关注画师',
            open:(): void => this.follow(this.view.work.creator,this.view.work.authors[0] || '画师')}).layoutWeight(1)
        }
        if (this.selected()) {
          ComicAction({title:'管理离线阅读',open:(): void => this.panel('center',3)}).layoutWeight(1)
        }
      }.width('100%').margin({bottom:8})
    }
    if (this.view.issues.length && this.view.work.count > 1) {
      Text('选择起始页 · 共 ' + this.view.work.count + ' 页').fontSize(18).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).padding({left:4,right:4,top:8,bottom:6})
      Flex({wrap:FlexWrap.Wrap,space:{main:LengthMetrics.vp(6),cross:LengthMetrics.vp(6)}}) {
        ForEach(this.indices(this.view.work.count),(n: number) => {
          Text('第 ' + (n+1) + ' 页').fontSize(14).textAlign(TextAlign.Center)
            .fontColor(this.saved.issue && this.saved.page === n ? this.accent() : $r('app.color.ui_text_primary'))
            .backgroundColor(this.saved.issue && this.saved.page === n ? this.soft() : $r('app.color.ui_surface'))
            .width(this.cellWidth(true)).constraintSize({minHeight:48}).borderRadius(14)
            .border({width:0.65,color:$r('app.color.ui_border')}).onClick(() => { this.read(this.view.issues[0],false,n); })
        })
      }.width('100%').padding(3)
      if (this.view.work.count > this.view.pageLimit) {
        ComicAction({title:'显示更多页面',open:(): void => { this.view.pageLimit += 120; }}).width('100%').margin({top:8})
      }
    }
    if (this.selected() && this.view.issues.length) {
      ComicAction({title:'离线保存',open:(): void => this.permission(false,this.view.issues)}).width('100%').margin({top:8})
    }
  }

  private langOptions(): string[] {
    return Array.from(new Set<string>(['zh','zh-hk','','en','ja'].concat(this.view.work.languages)));
  }

  private langLabel(lang: string): string {
    const label: Record<string,string> = {'zh':'简体优先','zh-hk':'繁体优先','':'全部版本','en':'英文','ja':'日文','ko':'韩文','es':'西语','fr':'法语'};
    return label[lang] || lang;
  }

  private issueNote(issue: ComicIssue): string {
    const active = this.saved.issue === issue.id;
    const unread = !this.saved.issue || this.selected()?.subscription?.unread.includes(ComicIssue.identity(issue));
    const label = active ? '续读' : unread ? '未读' : '';
    return this.view.grid ? label || issue.language : [label,issue.language,issue.group].filter((v: string): boolean => !!v).join('   ');
  }

  @Builder
  private issueCell(c: ComicIssue) {
    Row({space:10}) {
      Column({space:3}) {
        Text(this.view.grid && c.number ? '第 ' + c.number + ' 话' :
          (c.volume && this.view.site === 'mangadex' ? '卷 ' + c.volume + ' · ' : '') + this.display(c.title))
          .fontSize(15).lineHeight(21).maxLines(this.view.grid ? 2 : 3).textOverflow({overflow:TextOverflow.Ellipsis})
          .textAlign(this.view.grid ? TextAlign.Center : TextAlign.Start).width('100%')
          .fontColor(this.saved.issue === c.id ? this.accent() : $r('app.color.ui_text_primary'))
        Text(this.issueNote(c)).fontSize(13).lineHeight(18).width('100%').maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
          .textAlign(this.view.grid ? TextAlign.Center : TextAlign.Start)
          .fontColor(this.saved.issue === c.id ? this.accent() : $r('app.color.ui_text_muted'))
      }.layoutWeight(1)
      if (this.selected() && this.view.site === 'komga') {
        this.tool(17,'离线保存',() => this.permission(false,[c]))
      } else if (!this.view.grid) {
        InkIcon({symbol:20,side:16,tint:$r('app.color.ui_text_muted')})
      }
    }.width(this.view.grid ? this.cellWidth(false) : '100%').padding({top:11,bottom:11,left:this.view.grid ? 4 : 14,right:this.view.grid ? 4 : 14})
      .constraintSize({minHeight:48}).borderRadius(14)
      .backgroundColor(this.saved.issue === c.id ? this.soft() : $r('app.color.ui_surface'))
      .border({width:0.65,color:$r('app.color.ui_border')}).onClick(() => { this.read(c); })
  }

  @Builder
  private directory() {
    Row() {
      Text('章节目录 · ' + this.ordered().length + ' 话').fontSize(17).fontWeight(FontWeight.Bold)
        .layoutWeight(1).fontColor($r('app.color.ui_text_primary')).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
      Row({space:4}) {
        InkIcon({symbol:16,side:16,tint:this.accent()})
        Text(this.view.reverse ? '倒序' : '正序').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent())
      }.height(48).padding({left:8,right:8}).onClick(() => { this.view.reverse = !this.view.reverse; })
      if (this.view.grid) { this.tool(22,'列表',() => { this.view.grid = false; }) }
      else { this.tool(2,'网格',() => { this.view.grid = true; }) }
    }.width('100%').padding({left:2,top:4,bottom:4})
    if (this.view.site === 'mangadex') {
      Row({space:8}) {
        ComicAction({title:this.langLabel(this.view.versions ? '' : this.view.language),arrow:true,open:(): void => this.showSheet('language')})
          .layoutWeight(1)
        ComicAction({title:this.view.group || '汉化组',arrow:true,open:(): void => this.showSheet('group')}).layoutWeight(1)
      }.width('100%').margin({bottom:8})
    }
    Flex({wrap:FlexWrap.Wrap,space:{main:LengthMetrics.vp(6),cross:LengthMetrics.vp(6)}}) {
      ForEach(this.ordered().slice(0,this.view.limit),(c: ComicIssue) => {
        this.issueCell(c)
      },(c: ComicIssue): string => c.id + this.saved.issue + !!this.selected() + c.title + this.view.grid)
    }.width('100%').margin({top:3,bottom:8})
    if (this.view.limit < this.ordered().length) {
      ComicAction({title:'显示更多章节',open:(): void => { this.view.limit += 75; }}).width('100%').margin({bottom:8})
    }
    if (this.view.site === 'mangadex') { this.translationOptions() }
  }

  @Builder
  private detail() {
    Scroll(this.scroller) {
      Column() {
        this.banner()
        this.feedback()
        if (!this.busy || this.view.issues.length) {
          this.info()
          if (this.view.site === 'pixiv') { this.pixivPages() }
          else { this.directory() }
        }
      }.width('100%').padding({left:16,right:16,bottom:106}).alignItems(HorizontalAlign.Start)
    }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  private clearHistory(): void {
    InkDialog.show(this.getUIContext(),{title:'清空最近浏览？',message:'收藏中的阅读进度会保留，未收藏作品的试读位置将移除。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'清空',action:(): void => {
        this.modify((p: ComicProfile): void => { p.history = []; });
      }}});
  }

  @State private chosenJobs: string[] = [];
  @State private manageJobs: boolean = false;

  private taskId(j: ComicJob): string { return JSON.stringify([j.key,j.issue.id,String(j.at)]); }

  private chooseTask(j: ComicJob): void {
    const id = this.taskId(j);
    this.chosenJobs = this.chosenJobs.includes(id) ? this.chosenJobs.filter((key):boolean => key !== id) :
      this.chosenJobs.concat(id);
  }

  private applyJobs(operation: string): void {
    const jobs = this.profile.jobs.filter((j): boolean => this.chosenJobs.includes(this.taskId(j)));
    if (!jobs.length) return;
    const run = ():void => {
      try {
        this.downloads.batch(jobs,operation);
        this.chosenJobs = [];
        this.manageJobs = false;
        if (operation === 'resume') this.runQueue();
      } catch (error) { this.toast(comicError(error)); }
    };
    if (operation !== 'remove') { run(); return; }
    InkDialog.show(this.getUIContext(),{title:'移除 ' + jobs.length + ' 份离线副本？',
      message:'停止所选下载并删除本机离线图片。保留收藏、阅读位置、其他分册及原书库文件。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'移除',action:run}});
  }

  @Builder
  private manageOffline() {
    Row() {
      Text(this.manageJobs ? '已选 ' + this.chosenJobs.length + ' 份' : '下载任务 · ' + this.profile.jobs.length)
        .fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1).fontColor($r('app.color.ui_text_primary'))
      if (this.manageJobs) {
        Button('全选').height(42).fontSize(14).fontColor(this.accent()).backgroundColor(Color.Transparent)
          .onClick(() => { this.chosenJobs = this.profile.jobs.map((j):string => this.taskId(j)); })
      }
      Button(this.manageJobs ? '取消' : '多选').height(42).fontSize(14).fontColor(this.accent()).backgroundColor(Color.Transparent)
        .onClick(() => { this.chosenJobs = []; this.manageJobs = !this.manageJobs; })
    }.width('100%').margin({top:12})
    if (this.manageJobs) {
      Row({space:8}) {
        ComicAction({title:'暂停',open:():void => this.applyJobs('pause')}).layoutWeight(1)
        ComicAction({title:'继续',open:():void => this.applyJobs('resume')}).layoutWeight(1)
        ComicAction({title:'移除',open:():void => this.applyJobs('remove')}).layoutWeight(1)
      }.width('100%').enabled(!!this.chosenJobs.length).opacity(this.chosenJobs.length ? 1 : 0.45)
        .transition(TransitionEffect.OPACITY.animation({duration:190}))
    }
  }


  private removeJob(job: ComicJob): void {
    InkDialog.show(this.getUIContext(),{title:'移除这份离线副本？',message:'仅移除此分册的离线页，不影响原书库和本机收藏。',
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

  private updates(): BookRecord[] {
    return this.favorites.filter((b: BookRecord): boolean => !!b.subscription?.unread?.length || !!b.subscription?.refresh)
      .sort((a: BookRecord,b: BookRecord): number => (b.subscription?.checkedAt || 0)-(a.subscription?.checkedAt || 0));
  }

  private offlineBooks(): BookRecord[] {
    return this.favorites.filter((b: BookRecord): boolean => !!b.subscription && ['komga','pixiv'].includes(b.subscription.work.source));
  }

  private openFavorite(book: BookRecord): void {
    if (book.subscription) this.open(book.subscription.work,false,true);
  }

  @Builder
  private caption(value: string) {
    Text(value).fontSize(14).lineHeight(21).width('100%').fontColor($r('app.color.ui_text_muted')).padding({left:6,top:14,bottom:6,right:6})
  }

  @Builder
  private updatesList() {
    Column() {
      ComicOption({symbol:9,title:this.updating ? '正在检查…' : '检查全部收藏',separator:this.profile.artists.length > 0,
        open:(): void => { this.update(); }})
      if (this.profile.artists.length) {
        ComicOption({symbol:1,title:'关注的画师',separator:false,open:(): void => this.panel('center',2)})
      }
    }.panelStyle()
    Text(this.latest || (this.updates().length ? '按最近更新排序' : '暂无更新，检查收藏后会在这里显示新章节'))
      .fontSize(14).lineHeight(21).fontColor($r('app.color.ui_text_muted')).width('100%').padding({left:6,top:14,bottom:8,right:6})
    if (this.updates().length) {
      Column() {
        ForEach(this.updates(),(book: BookRecord) => {
          ComicOption({title:book.title,note:book.subscription?.refresh || '新增 ' + book.subscription?.unread.length + ' 话',
            symbol:11,open:(): void => this.openFavorite(book)})
        },(b: BookRecord): string => b.id + b.subscription?.checkedAt)
      }.panelStyle()
    }
  }

  private handleJob(job: ComicJob): void {
    if (job.state === '已保存') {
      const item = this.favorites.find((b: BookRecord): boolean => b.stableSource === job.key);
      if (!item?.subscription) { this.toast('请先重新收藏本作品'); return; }
      const work = item.subscription.work;
      this.open(work,false,true).then((): void => {
        if (this.alive && this.view.screen === 'detail' && comicKey(this.view.work) === job.key && !this.view.message) {
          this.read(job.issue);
        }
      });
      return;
    }
    try {
      const pause = job.state === '保存中';
      this.downloads.pause(job,pause);
      if (!pause) this.runQueue();
    } catch(e) { this.toast(comicError(e)); }
  }

  @Builder
  private offlineList() {
    Row({space:12}) {
      Text('仅使用 Wi-Fi 下载').layoutWeight(1).fontSize(16).fontColor($r('app.color.ui_text_primary'))
      Toggle({type:ToggleType.Switch,isOn:this.profile.wifi}).selectedColor(this.fill()).accessibilityText('仅使用 Wi-Fi 下载')
        .onChange((flag: boolean): void => {
          if (this.profile.wifi === flag) return;
          this.modify((p: ComicProfile): void => { p.wifi = flag; });
          this.runQueue();
        })
    }.padding({left:13,right:14,top:10,bottom:10}).constraintSize({minHeight:56}).panelStyle()
    Text('可管理的漫画和插画').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent()).width('100%')
      .padding({left:4,right:4,top:19,bottom:9})
    Column() {
      if (!this.offlineBooks().length) {
        ComicOption({symbol:19,title:'还没有可下载的漫画',note:'收藏获准下载的 Komga 或 Pixiv 作品',separator:false,
          open:(): void => { this.panel('sources'); this.selection = 'library'; }})
      }
      ForEach(this.offlineBooks(),(book: BookRecord) => {
        ComicOption({symbol:17,title:book.title,note:'第 ' + (book.currentPageIndex+1) + ' 页',open:(): void => this.openFavorite(book)})
      },(b: BookRecord): string => b.id + ':' + b.currentPageIndex)
    }.panelStyle()
    this.caption('清除临时图片缓存会保留已下载的章节。')
    if (this.profile.jobs.length) { this.manageOffline() }
    ForEach(this.profile.jobs,(job: ComicJob) => {
      Column({space:10}) {
        Text(this.offlineTitle(job)).fontWeight(FontWeight.Medium).fontSize(16).width('100%').fontColor($r('app.color.ui_text_primary'))
        Progress({value:job.completed,total:Math.max(1,job.pages)}).width('100%').color(this.accent())
        Text(job.state + ' · ' + job.completed + '/' + job.pages + (job.message ? ' · ' + job.message : ''))
          .fontSize(13).width('100%').fontColor($r('app.color.ui_text_muted'))
        if (this.manageJobs) {
          Button(this.chosenJobs.includes(this.taskId(job)) ? '已选中' : '选择分册',{type:ButtonType.Normal})
            .height(42).width('100%').borderRadius(12).fontSize(15)
            .backgroundColor(this.chosenJobs.includes(this.taskId(job)) ? this.fill() : InkTheme.soft(this.tint))
            .fontColor(this.chosenJobs.includes(this.taskId(job)) ? Color.White : this.accent())
            .onClick(() => this.chooseTask(job))
        } else {
        Row({space:8}) {
          ComicAction({title:job.state === '保存中' ? '暂停' : job.state === '已保存' ? '打开' : '继续',
            open:(): void => this.handleJob(job)}).layoutWeight(1)
          ComicAction({title:'移除',open:(): void => this.removeJob(job)}).layoutWeight(1)
        }.width('100%')
        }
      }.padding(16).margin({top:8}).panelStyle()
    },(j: ComicJob): string => j.key + j.issue.id + j.state + j.completed + j.message)
  }

  @Builder
  private centerContent() {
    if (this.siteTab === 0) {
      this.updatesList()
    } else if (this.siteTab === 1) {
      if (!this.profile.history.length) { this.caption('还没有在线阅读记录。') }
      else {
        Column() {
          ForEach(this.profile.history,(visit: ComicVisit) => {
            ComicOption({symbol:11,title:visit.work.title,note:visit.label + ' · 第 ' + (visit.page+1) + ' 页',
              open:(): void => { this.open(visit.work); }})
          },(v: ComicVisit): string => comicKey(v.work) + v.at)
        }.panelStyle()
        ComicAction({title:'清空最近浏览',open:(): void => this.clearHistory()}).width('100%').margin({top:12})
      }
    } else if (this.siteTab === 2) {
      if (!this.profile.artists.length) { this.caption('在 Pixiv 作品详情里关注画师，即可在这里查看近期投稿。') }
      else {
        Column() {
          ForEach(this.profile.artists,(a: ComicTag) => {
            ComicOption({symbol:4,title:a.title,note:this.profile.artistUnread.includes(a.id) ? '有新作' : '查看作品',
              open:(): void => this.showArtist(a)})
          },(a: ComicTag): string => a.id + this.profile.artistUnread.includes(a.id))
        }.panelStyle()
      }
    } else if (this.siteTab === 3) {
      this.offlineList()
    } else {
      if (this.favorites.length) {
        Column() {
          ForEach(this.favorites,(book: BookRecord) => {
            ComicOption({title:book.title,note:'第 ' + (book.currentPageIndex+1) + ' 页',
              symbol:11,open:(): void => this.openFavorite(book)})
          },(b: BookRecord): string => b.id + ':' + b.currentPageIndex)
        }.panelStyle()
      } else { this.caption('收藏在线漫画后就会出现在这里。') }
    }
  }

  build() {
    Stack({alignContent:this.reading ? Alignment.Center : Alignment.Bottom}) {
      if (this.reading) {
        OnlineComicReader({chapters:this.pages,page:$page,options:$options,readerLayer:$readerLayer,guiding:!!this.comicGuide,
          title:this.detailTitle(),issueTitle:this.issue.title,issueGroup:this.issue.group,
          issueNumber:this.favIndex+1,issueCount:this.readOrder().length,source:this.view.work.source,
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
          if (this.view.screen === 'browse') {
            this.discover()
          } else if (this.view.screen === 'center') {
            Row().width('100%').layoutWeight(1)
          } else {
            this.header()
            Stack() {
              if (this.view.screen === 'detail') {
                this.detail()
              } else {
                ComicSites({service:this.service,profile:$profile,selection:$selection,accent:this.accent(),
                  hiddenScripts:this.pixHidden.length > 0,restoreItems:(): void => this.restoreBlocked()})
              }
            }.width('100%').layoutWeight(1)
          }
        }.safeAreaPadding({top:8,bottom:8}).width('100%').height('100%')
        if ((this.view.screen === 'browse' || this.view.screen === 'detail') && !this.focused) {
          Row().height(88).width('100%').hitTestBehavior(HitTestMode.None)
            .linearGradient({direction:GradientDirection.Bottom,colors:[[Color.Transparent,0],[$r('app.color.ui_background'),0.95]]})
          RouteBar({current:1})
        }
        if (this.sheet || this.view.screen === 'center') { this.comicPopup() }
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_background'))
      .onAreaChange((_,area: Area): void => { this.surfaceWidth = Number(area.width) || 360; this.surfaceHeight = Number(area.height) || 780; })
  }
}
