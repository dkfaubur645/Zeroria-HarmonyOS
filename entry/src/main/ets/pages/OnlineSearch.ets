import { NovelDownloads, discoverySheet } from '../components/NovelDownloads';
import { NovelReading, TrialPosition } from '../data/NovelReading';
import { Fanqie } from '../data/Fanqie';
import { FanqieWeb } from '../data/FanqieWeb';
import { PlatformAccountsSheet } from '../components/PlatformAccounts';
import { InkTheme } from '../data/InkTheme';
import { InkIcon } from '../components/InkIcon';
import { SourceCatalog } from '../data/SourceCatalog';
import { SourceHealth } from '../data/SourceHealth';
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { OnlineBookService, OnlineDownloadCancelToken, CatalogPreview, ChapterReference } from '../data/OnlineBookService';
import { OnlineSearchGrouper } from '../data/OnlineSearchGrouper';
import { OnlineBookGroup, OnlineBookResult, OnlineSourceInfo } from '../model/Models';

@Component
export struct OnlineSearch {
  onPlaza: () => void = () => {};
  onRules: () => void = () => {};
  @State private focused: boolean = false;
  @State private compact: boolean = false;
  @State private wideLabels: boolean = false;
  @State private sourceStates: Record<string, string> = {};
  @State private showAllChapters: boolean = false;
  @State private fetchingPreview: boolean = false;
  private searchScroll: Scroller = new Scroller();
  private catalogScroll: Scroller = new Scroller();
  private openRulesAfterDismiss: boolean = false;

  @Link @Watch('consume') request:string
  @State private history:string[]=[]
  @StorageLink('sourceCatalogRevision') @Watch('refreshCatalog') private sourceRevision: number = 0;
  private async refreshCatalog(): Promise<void> {
    if (!this.service) return;
    const ids = this.selectedSourceIds.slice();
    this.sources = await this.service.getSources();
    this.selectedSourceIds = this.sources.filter((s: OnlineSourceInfo): boolean => s.enabled && s.searchable &&
      ids.includes(s.id)).map((s: OnlineSourceInfo): string => s.id);
  }
  @State private sourceSheet:boolean=false
  @State private downloads:boolean=false
  @State private pick:boolean=false
  @State private searched:boolean=false
  private db?:preferences.Preferences
  private consume():void{
    if(!this.request || !this.sources.length)return
    this.stopSearch()
    this.query=this.request
    this.request=''
    this.submit()
  }
  private clear():void{
    this.stopSearch()
    this.searched=false
    this.groups=[]
    this.retryIds=[]
    this.query=''
    this.selectedGroupIndex=-1
  }
  @StorageLink('readerTint') private tint:number=0
  private accent(): ResourceColor { return InkTheme.accent(this.tint); }
  private fill(): ResourceColor { return InkTheme.fill(this.tint); }
  private soft(): ResourceColor { return InkTheme.soft(this.tint); }
  @State private mode: string = 'keyword';
  @State private format: string = 'txt';
  @State private query: string = '';
  @State private sources: Array<OnlineSourceInfo> = new Array<OnlineSourceInfo>();
  @State private selectedSourceIds: Array<string> = new Array<string>();
  @State private groups: Array<OnlineBookGroup> = new Array<OnlineBookGroup>();
  @State private busy: boolean = false;
  @State private statusText: string = '选择书源后搜索，多个书源的同名结果会自动合并';
  @State private selectedGroupIndex: number = -1;
  @State private viewportHeight: number = 720;
  @StorageLink('onlineDownloadStatus') private downloadStatus: string = 'idle';
  @StorageLink('onlineDownloadMessage') private downloadMessage: string = '';
  private service: OnlineBookService | undefined = undefined;
  private searchToken: OnlineDownloadCancelToken | undefined = undefined;
  private searchTicket: number = 0;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.localReading = new NovelReading(context);
    this.recent = this.localReading.recent();
    this.service = new OnlineBookService(context);
    this.db=preferences.getPreferencesSync(context,{name:'discovery'})
    this.history=this.db.getSync('history',[]) as string[]
    this.format = this.db.getSync('format','txt') === 'epub' ? 'epub' : 'txt';
    this.loadSources().then(()=>this.consume())
  }

  aboutToDisappear(): void {
    this.closeTrial();
    this.stopSearch();
    this.previewToken?.cancel()
  }

  private stopSearch(): void {
    if (!this.busy) return;
    this.searchTicket++;
    this.searchToken?.cancel();
    this.searchToken = undefined;
    this.busy = false;
    this.statusText = this.groups.length > 0 ? `已停止搜索，保留 ${this.groups.length} 本书的结果` : '已停止搜索，可重新搜索';
  }

  @StorageLink('fanqieRevision') @Watch('refreshFanqie') private fanqieRevision:number=0
  @StorageLink('fanqieWebEnabled') private fanqieWebEnabled:boolean=false
  private async refreshFanqie():Promise<void>{
    if (!this.service) return
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.fanqieWebEnabled = FanqieWeb.enabled(context);
    this.stopSearch()
    this.sources = await this.service.getSources()
    const fanqieInfo = this.sources.find((s: OnlineSourceInfo): boolean => s.id === 'fanqie');
    this.toggleSource('fanqie', fanqieInfo?.searchable ?? true)
    this.db?.putSync('selection',this.selectedSourceIds)
    this.db?.flush()
    if (this.pick && this.candidate.sourceId === 'fanqie' && this.candidate.url.length > 0) {
      this.preview(this.candidate)
    }
  }

  private async loadSources(): Promise<void> {
    try {
      this.sources = await this.service!.getSources();
      this.selectedSourceIds = this.sources.filter((source: OnlineSourceInfo): boolean => source.enabled && source.searchable)
        .map((source: OnlineSourceInfo): string => source.id);
      if(this.db?.hasSync('selection')){
        const ids=this.db.getSync('selection',[]) as string[]
        this.selectedSourceIds=this.selectedSourceIds.filter((id:string)=>ids.includes(id))
      } else {
        this.selectedSourceIds = this.sources.filter((s: OnlineSourceInfo): boolean => s.enabled && s.searchable &&
          s.defaultSelected).map((s: OnlineSourceInfo): string => s.id);
      }
    } catch (error) {
      this.statusText = `读取书源失败：${String(error)}`;
    }
  }

  private toggleSource(id: string, selected: boolean): void {
    const values = this.selectedSourceIds.slice();
    const index = values.indexOf(id);
    if (selected && index < 0) {
      values.push(id);
    } else if (!selected && index >= 0) {
      values.splice(index, 1);
    }
    this.selectedSourceIds = values;
  }

  private async submit(retry: boolean = false): Promise<void> {
    if (this.busy) return;
    const value = this.query.trim();
    if (value.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: this.mode === 'keyword' ? '请输入书名或作者' : '请输入书籍详情页网址' });
      return;
    }
    this.mode=(/^https?:\/\//i.test(value) || /^[0-9]{10,22}$/.test(value))?'url':'keyword'
    if (this.mode==='keyword' && !this.scopeFanqie && this.selectedSourceIds.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请至少选择一个书源' });
      return;
    }
    if (this.mode === 'url') {
      try {
        const result = await this.service!.resultForUrl(value, this.sources.filter((s:OnlineSourceInfo)=>s.enabled).map((s:OnlineSourceInfo)=>s.id));
        this.preview(result);
      } catch (error) {
        this.getUIContext().getPromptAction().showToast({message:String(error)});
      }
      return;
    }
    this.history=[value].concat(this.history.filter((v:string)=>v!==value)).slice(0,12)
    this.db?.putSync('history',this.history)
    this.db?.flush()
    this.searched=true
    try { this.searchScroll.scrollEdge(Edge.Top); } catch (_) { /* Pending tab mount. */ }
    this.busy = true;
    const ticket = ++this.searchTicket;
    const token = new OnlineDownloadCancelToken('搜索已取消');
    this.searchToken = token;
    const selected = retry ? this.retryIds.slice() : this.scopeFanqie ? ['fanqie'] : this.selectedSourceIds;
    const saved: OnlineBookResult[] = [];
    if (retry) this.groups.forEach((g: OnlineBookGroup): void => {
      g.versions.forEach((v: OnlineBookResult): void => { saved.push(v); });
    });
    else this.groups = [];
    this.retryIds = [];
    this.statusText = '准备搜索…';
    try {
      const results = await this.service!.searchSelected(value, selected,
        (message: string): void => {
          if (ticket === this.searchTicket) this.statusText = message;
        }, token, (results: Array<OnlineBookResult>): void => {
          if (ticket !== this.searchTicket) return;
          this.updateSearchResults(saved.concat(results), value);
        });
      if (ticket !== this.searchTicket) return;
      this.updateSearchResults(saved.concat(results), value);
    } catch (error) {
      if (ticket === this.searchTicket) this.statusText = String(error);
    } finally {
      if (ticket === this.searchTicket) {
        this.retryIds = this.service?.failedSourceIds.slice() ?? [];
        this.busy = false;
        this.searchToken = undefined;
      }
    }
  }

  private updateSearchResults(results: Array<OnlineBookResult>, keyword: string): void {
    const selected = this.groups[this.selectedGroupIndex];
    this.groups = OnlineSearchGrouper.group(results, keyword);
    this.selectedGroupIndex = selected === undefined ? -1 :
      this.groups.findIndex((group: OnlineBookGroup): boolean =>
        group.title === selected.title && group.author === selected.author);
  }

  @State private previewing:boolean=false
  @State private headings:string[]=[]
  @State private candidate:OnlineBookResult=new OnlineBookResult()
  @State private previewMessage:string=''
  @State private previewLocked:number=0
  @State private showAccounts:boolean=false
  private previewToken?:OnlineDownloadCancelToken
  private openFanqieLogin(): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/Browser',
      params: { initialUrl: FanqieWeb.HOME, fanqieLogin: true }
    });
  }
  @Builder
  private accountsSheet() {
    Column() {
      Column({ space: 8 }) {
        this.grip()
        Row() {
          Text(this.fanqieWebEnabled ? '账号管理' : '登录账号').fontSize(23).fontFamily('serif')
            .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            InkIcon({ symbol: 8, side: 22, tint: $r('app.color.ui_text_primary') })
          }.width(48).height(48).padding(0).accessibilityText('关闭').borderRadius(14)
            .backgroundColor(Color.Transparent).onClick(() => { this.showAccounts = false; })
        }.width('100%')
      PlatformAccountsSheet({
        tint: this.accent(),
        onOpenFanqieLogin: (): void => this.openFanqieLogin(),
        onDisabled: (): void => {
          if (this.pick && this.candidate.sourceId === 'fanqie') {
            this.preview(this.candidate);
          }
        },
        onClose: (): void => { this.showAccounts = false; }
      })
      }.sheetPanel().padding({ left: 18, right: 18, bottom: 18 })
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }
  private localReading?: NovelReading;
  private catalog: CatalogPreview = new CatalogPreview();
  private readingToken?: OnlineDownloadCancelToken;
  private trialScroller: Scroller = new Scroller();
  @State private recent: TrialPosition[] = [];
  @State private trialIndex: number = -1;
  @State private trialText: string = '';
  @State private trialMessage: string = '';
  @State private trialBusy: boolean = false;
  @State private partial: boolean = false;
  @State private retryIds: string[] = [];
  @State private scopeFanqie: boolean = false;
  @State private trialFont: number = 19;

  private closeTrial(): void {
    this.saveTrial();
    this.readingToken?.cancel();
    this.trialIndex = -1;
    this.trialText = '';
    this.trialBusy = false;
    this.trialMessage = '';
  }

  private saveTrial(): void {
    const ref = this.catalog.chapters[this.trialIndex];
    if (!ref || this.trialBusy || !this.trialText || !this.localReading) return;
    try {
      const offset = this.trialScroller.currentOffset().yOffset;
      this.recent = this.localReading.remember(this.candidate,ref.title,ref.url,offset);
    } catch (_) { /* The scroller is detached after a sheet closes. */ }
  }

  private async readTrial(index: number, scroll: number = 0): Promise<void> {
    if (!this.service || !this.localReading || !this.catalog.chapters[index]) return;
    this.saveTrial();
    this.readingToken?.cancel();
    const token = new OnlineDownloadCancelToken('已退出试读');
    this.readingToken = token;
    this.trialIndex = index;
    this.trialBusy = true;
    this.trialText = '';
    this.trialMessage = '正在读取正文…';
    try {
      const text = await this.service.trial(this.candidate,this.catalog,index,token);
      if (token.cancelled) return;
      this.trialText = text;
      this.trialMessage = '';
      const ref = this.catalog.chapters[index];
      try {
        this.recent = this.localReading.remember(this.candidate,ref.title,ref.url,scroll);
      } catch (_) { this.trialMessage = '阅读记录未能保存'; }
      setTimeout((): void => {
        if (!token.cancelled && this.trialIndex === index && this.pick) {
          this.trialScroller.scrollTo({ xOffset: 0, yOffset: scroll, animation: false });
        }
      },100);
    } catch (e) {
      if (!token.cancelled) this.trialMessage = String(e.message).replace(/^(?:Error:\s*)+/,'') || '读取失败，可回到目录重试';
    } finally { if (!token.cancelled) this.trialBusy = false; }
  }

  @Builder
  private tryReading() {
    Column({ space: 10 }) {
      Row({space: 10}) {
        Text('‹ 目录').fontColor(this.accent()).fontSize(16).padding(6).onClick(() => this.closeTrial())
        Text(this.candidate.bookName).layoutWeight(1).fontColor($r('app.color.ui_text_secondary')).fontSize(14).maxLines(1)
        Text('A−').padding(6).fontColor(this.accent()).onClick(() => { this.trialFont = Math.max(15,this.trialFont-2); })
        Text('A+').padding(6).fontColor(this.accent()).onClick(() => { this.trialFont = Math.min(31,this.trialFont+2); })
      }.width('100%').padding({ right: 24 })
      Text(this.headings[this.trialIndex] ?? '').fontWeight(FontWeight.Bold).fontSize(21).maxLines(2)
        .width('100%').fontColor($r('app.color.ui_text_primary'))
      if (this.trialMessage) {
        Text(this.trialMessage).fontColor($r('app.color.ui_text_secondary')).fontSize(14).maxLines(5)
      }
      if (this.trialBusy) {
        LoadingProgress().width(34).height(34)
        Blank()
      } else if (this.trialText.length > 0) {
        Scroll(this.trialScroller) {
          Text(this.trialText).fontSize(this.trialFont).lineHeight(this.trialFont*1.85)
            .fontColor($r('app.color.ui_text_primary')).width('100%').padding({top:8,bottom:36})
        }.onScrollStop((): void => this.saveTrial()).width('100%').layoutWeight(1)
          .align(Alignment.TopStart).scrollBar(BarState.Auto)
      } else {
        Button('重新读取').onClick(() => this.readTrial(this.trialIndex))
        Blank()
      }
      Row({ space: 10 }) {
        Button('上一章').height(38).layoutWeight(1).enabled(this.trialIndex>0 && !this.trialBusy)
          .backgroundColor($r('app.color.ui_surface_button')).fontColor(this.accent())
          .onClick(() => this.readTrial(this.trialIndex-1))
        Text((this.trialIndex + 1) + ' / ' + this.headings.length).fontSize(13).fontColor($r('app.color.ui_text_secondary'))
        Button('下一章').height(38).layoutWeight(1).enabled(this.trialIndex + 1 < this.headings.length && !this.trialBusy)
          .backgroundColor(this.fill()).onClick(() => this.readTrial(this.trialIndex+1))
      }.width('100%')
    }.padding({left:22,right:22,top:20,bottom:18}).width('100%').height('100%')
  }

  @Builder
  private historyRow(title: string, symbol: number, open: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        InkIcon({ symbol: symbol, side: 18, tint: this.accent() })
        Text(title).fontSize(16).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        InkIcon({ symbol: 20, side: 15, tint: $r('app.color.ui_text_muted') })
      }.width('100%').padding({ left: 14, right: 14, top: 12, bottom: 12 })
    }.width('100%').constraintSize({ minHeight: 52 }).backgroundColor(Color.Transparent)
      .padding(0).borderRadius(12).onClick(() => open())
  }

  private clearHistory(recent: boolean): void {
    if (recent) {
      this.getUIContext().showAlertDialog({
        title: '清空在线阅读记录？', message: '仅移除本机的试读记录，书架和下载不受影响。',
        primaryButton: { value: '取消', action: (): void => {} },
        secondaryButton: { value: '清空', action: (): void => {
          try { this.localReading?.clear(); this.recent = []; }
          catch (_) { this.getUIContext().getPromptAction().showToast({message:'未能清空，请稍后重试'}); }
        } }
      });
    } else {
      this.history = [];
      this.db?.deleteSync('history');
      this.db?.flush();
    }
  }

  @Builder
  private historyHeading(recent: boolean) {
    Row() {
      Text(recent ? '最近在线阅读' : '最近搜索').fontSize(20).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      Button('清空', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold)
        .fontColor(this.accent()).height(48).backgroundColor(Color.Transparent).borderRadius(14)
        .onClick(() => this.clearHistory(recent))
    }.width('100%').padding({ top: 18, bottom: 3 })
  }

  private async preview(result:OnlineBookResult, resume?: TrialPosition):Promise<void>{
    this.closeTrial()
    this.catalog = new CatalogPreview();
    this.partial = false;
    this.showAllChapters = false;
    this.fetchingPreview = true;
    this.previewToken?.cancel()
    const token=new OnlineDownloadCancelToken()
    this.previewToken=token
    this.candidate=result
    this.headings=[]
    this.previewLocked=0
    this.previewMessage='正在读取目录…'
    this.previewing=true
    this.pick=true
    try{
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.fanqieWebEnabled = FanqieWeb.enabled(context);
      const detail=await this.service!.previewDetail(result,token)
      if(!token.cancelled){
        this.fetchingPreview = false;
        this.catalog = detail;
        this.partial = detail.partial;
        this.candidate = JSON.parse(JSON.stringify(result)) as OnlineBookResult;
        const names=detail.chapters.map((c)=>c.title)
        this.headings=names
        this.previewLocked=detail.locked
        const lockedHint = detail.locked > 0 ? `（另有 ${detail.locked} 章锁定）` : ''
        this.previewMessage=names.length?'共 '+names.length+' 章'+lockedHint+' · '+names[names.length-1]:'此书源暂时没有目录'
        if (detail.partial) this.previewMessage = '仅最近 ' + names.length + ' 章可试读，未获取完整目录';
        if (resume) {
          const i = detail.chapters.findIndex((r: ChapterReference): boolean => r.url === resume.link && r.title === resume.chapter);
          if (i >= 0) this.readTrial(i,resume.scroll);
          else this.previewMessage = '原章节已变化，请重新选择，不会改写原记录';
        }
      }
    }catch(error){
      if(!token.cancelled){
        this.fetchingPreview = false;
        const message = error instanceof Error ? error.message : ''
        this.previewMessage = message.length > 0 ? message : '无法读取目录，请重试或切换书源'
      }
    }
  }
  @Builder
  private chapterRows() {
    ForEach(this.showAllChapters ? this.headings : this.headings.slice(0, 6), (name: string, i: number) => {
      ListItem() {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            Text(this.showAllChapters ? name : '试读  ·  ' + name)
              .fontSize(this.showAllChapters ? 15 : 14).fontColor($r('app.color.ui_text_primary'))
              .maxLines(this.showAllChapters ? 2 : 1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            if (!this.showAllChapters) { InkIcon({ symbol: 20, side: 16, tint: this.accent() }) }
          }.width('100%').padding({ top: 8, bottom: 8, left: 14, right: 14 })
        }.width('100%').padding(0).constraintSize({ minHeight: 48 }).borderRadius(12)
          .backgroundColor(Color.Transparent).onClick((): void => { this.readTrial(i); })
      }
    }, (h: string, i: number): string => i + ':' + h)
  }

  @Builder
  private catalogTitle() {
    Text(this.candidate.bookName || '目录预览').fontSize(22).fontWeight(FontWeight.Bold)
      .width('100%').fontColor($r('app.color.ui_text_primary')).maxLines(2)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
    Text([this.candidate.author, this.candidate.sourceName].filter((item: string) => item.length > 0).join('   ·   '))
      .fontSize(14).fontColor($r('app.color.ui_text_muted')).width('100%').margin({ top: 5, bottom: 12 })
    Text(this.previewMessage).fontSize(15).fontColor($r('app.color.ui_text_secondary')).width('100%')
      .maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ bottom: 8 })
    if (this.candidate.sourceId === 'fanqie' && Fanqie.load().endpoint.length === 0) {
      Row({ space: 10 }) {
        Text(this.fanqieWebEnabled ? '已启用番茄 SVIP 网页登录' :
          (this.previewLocked > 0 ? '另有 ' + this.previewLocked + ' 章需番茄权限' : '当前仅预览公开章节'))
          .fontSize(13).fontColor($r('app.color.ui_text_muted')).layoutWeight(1)
        Button(this.fanqieWebEnabled ? '账号管理  ›' : '登录番茄 SVIP  ›', { type: ButtonType.Normal })
          .height(48).fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.accent())
          .backgroundColor(Color.Transparent).borderRadius(14)
          .onClick((): void => { this.showAccounts = true; })
      }.width('100%')
        .bindSheet($$this.showAccounts, this.accountsSheet(), discoverySheet(SheetSize.FIT_CONTENT))
    }
  }

  @Builder
  private previewFooter() {
    if (this.headings.length > 6) {
      Button(this.partial ? '查看最近更新  ›' : '查看完整可读目录  ›', { type: ButtonType.Normal })
        .width('100%').fontColor(this.accent()).fontSize(15).fontWeight(FontWeight.Bold).height(48)
        .backgroundColor(Color.Transparent).onClick(() => { this.showAllChapters = true; })
    }
    if (this.headings.length && !this.partial) {
      Row() {
        this.FormatSegment('TXT', 'txt')
        this.FormatSegment('EPUB', 'epub')
      }.width('100%').padding(4).margin({ top: 12, bottom: 12 }).borderRadius(18)
        .backgroundColor($r('app.color.ui_surface'))
      Button(this.candidate.sourceId === 'fanqie' ? '后台下载 ' + this.headings.length + ' 章' : '后台下载全书',
        { type: ButtonType.Normal }).width('100%').height(48).fontColor(Color.White)
        .fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14).backgroundColor(this.fill())
        .onClick(() => { this.pick = false; this.beginDownload(this.candidate); })
    } else {
      Button(this.partial ? '重试完整目录' : '重试', { type: ButtonType.Normal })
        .width('100%').height(48).fontSize(15).borderRadius(14).fontColor(Color.White)
        .backgroundColor(this.fill()).onClick(() => this.preview(this.candidate))
    }
    Row() {
      if (this.selectedGroupIndex >= 0 && (this.groups[this.selectedGroupIndex]?.versions.length ?? 0) > 1) {
        Button('切换书源', { type: ButtonType.Normal }).height(48).layoutWeight(1).fontSize(15)
          .fontColor(this.accent()).backgroundColor(Color.Transparent).onClick(() => {
            this.previewToken?.cancel();
            this.previewing = false;
          })
      }
      Button('查看原网页', { type: ButtonType.Normal }).height(48).layoutWeight(1).fontSize(15)
        .fontColor(this.accent()).fontWeight(FontWeight.Bold).backgroundColor(Color.Transparent)
        .onClick(() => this.openBrowser(this.candidate.url))
      if (!this.headings.length) {
        Button('关闭', { type: ButtonType.Normal }).height(48).layoutWeight(1).fontSize(15)
          .fontColor(this.accent()).backgroundColor(Color.Transparent).onClick(() => { this.pick = false; })
      }
    }.width('100%')
  }

  @Builder
  private directory() {
    if (this.fetchingPreview) {
      Column() {
        Row({ space: 12 }) {
          LoadingProgress().width(28).height(28).color(this.accent())
          Text('正在读取作品和目录…').fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        }.width('100%').padding({ top: 10, bottom: 10 })
        Button('取消', { type: ButtonType.Normal }).height(48).width('100%').fontSize(15)
          .backgroundColor(Color.Transparent).fontColor(this.accent()).onClick(() => {
            this.previewToken?.cancel();
            this.pick = false;
          })
      }.padding({ left: 20, right: 20, top: 16, bottom: 14 }).width('100%')
    } else if (this.showAllChapters) {
      Column({ space: 10 }) {
        Text((this.partial ? '最近更新 · ' : '可读目录 · ') + this.headings.length + ' 章')
          .fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).width('100%')
        List() { this.chapterRows() }
          .borderRadius(18).backgroundColor($r('app.color.ui_surface')).layoutWeight(1)
          .width('100%').scrollBar(BarState.Auto)
        Button('返回', { type: ButtonType.Normal }).width('100%').height(48).fontSize(15)
          .fontWeight(FontWeight.Bold).fontColor(this.accent()).borderRadius(14)
          .backgroundColor(this.soft()).onClick(() => { this.showAllChapters = false; })
      }.width('100%').height(this.viewportHeight * 0.78).padding({ left: 16, right: 16, top: 10, bottom: 8 })
    } else {
      Scroll(this.catalogScroll) {
        Column() {
          this.catalogTitle()
          if (this.headings.length) {
            List() { this.chapterRows() }
              .width('100%').height(Math.min(6, this.headings.length) * 48)
              .borderRadius(18).backgroundColor($r('app.color.ui_surface')).scrollBar(BarState.Off)
          }
          this.previewFooter()
        }.padding({ left: 20, right: 20, top: 16, bottom: 14 }).width('100%')
      }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
        .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
          .animation({ duration: 190, curve: Curve.EaseOut }))
    }
  }
  private beginDownload(result: OnlineBookResult): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const started = OnlineDownloadManager.shared().start(context, result, this.format);
    if (!started) {
      this.getUIContext().getPromptAction().showToast({ message: '已有一本书正在下载，请稍候' });
      return;
    }
    this.selectedGroupIndex = -1;
    this.getUIContext().getPromptAction().showToast({ message: '已开始后台下载，可返回书架继续使用应用' });
  }

  private selectAllSearchable(): void {
    this.selectedSourceIds = this.sources.filter((source: OnlineSourceInfo): boolean =>
      source.enabled && (this.mode === 'url' || source.searchable)).map((source: OnlineSourceInfo): string => source.id);
  }

  private openBrowser(initialUrl: string = ''): void {
    this.sourceSheet = false;
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/Browser', params: { initialUrl: initialUrl || this.query.trim() }
    });
  }

  private chooseSources(): void {
    this.scopeFanqie = false;
    this.retryIds = [];
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      this.sourceStates = new SourceHealth(context).summaries(new SourceCatalog(context).list());
    } catch (_) { this.sourceStates = {}; }
    this.sourceSheet = true;
  }

  private sourceDescription(source: OnlineSourceInfo): string {
    const state = this.sourceStates[source.id];
    const mode = !source.enabled ? '暂不可用' : source.searchable ? '可搜索' : '仅网址下载';
    return mode + (source.needProxy ? ' · 需代理' : '') +
      (state && state !== '尚未检测' ? ' · ' + state : source.mayRequireVerification ? ' · 可能需验证' : '');
  }

  private sourcesClosed(): void {
    this.db?.putSync('selection',this.selectedSourceIds);
    this.db?.flush();
    if (this.openRulesAfterDismiss) {
      this.openRulesAfterDismiss = false;
      this.onRules();
    }
  }

  @Builder
  private FormatSegment(label: string, value: string) {
    Button(label, { type: ButtonType.Normal }).height(48).layoutWeight(1)
      .fontSize(15).fontWeight(FontWeight.Bold)
      .fontColor(this.format === value ? this.accent() : $r('app.color.ui_text_muted'))
      .backgroundColor(this.format === value ? this.soft() : Color.Transparent)
      .borderRadius(14).accessibilitySelected(this.format === value)
      .animation({ duration: 160, curve: Curve.EaseOut })
      .onClick((): void => {
        this.format = value;
        this.db?.putSync('format', value);
        this.db?.flush();
      })
  }

  @Builder
  private resultRow(title: string, detail: string, open: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          Text(detail).fontSize(14).fontColor($r('app.color.ui_text_muted'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        InkIcon({ symbol: 20, side: 18, tint: $r('app.color.ui_text_muted') })
      }.width('100%').padding({ top: 12, bottom: 12, left: 16, right: 14 })
    }.width('100%').constraintSize({ minHeight: 72 }).padding(0).borderRadius(18)
      .backgroundColor($r('app.color.ui_surface')).onClick(() => open())
      .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
        .animation({ duration: 190, curve: Curve.EaseOut }))
  }

  @Builder
  private grip() {
    Row().width(36).height(4).borderRadius(2).backgroundColor($r('app.color.ui_text_muted'))
      .opacity(0.45).margin({ bottom: 4, top: 10 })
  }

  @Styles
  private sheetPanel() {
    .width('100%').constraintSize({ maxWidth: 560 })
    .backgroundColor($r('app.color.ui_background')).borderRadius(26).clip(true)
  }

  @Builder
  private sourcesPanel() {
    Column() {
      Column() {
        this.grip()
        Row() {
          Text('选择书源').fontSize(21).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          Button('全选', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
            .backgroundColor(Color.Transparent).fontColor(this.accent()).onClick(() => this.selectAllSearchable())
          Button('清空', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
            .backgroundColor(Color.Transparent).fontColor(this.accent())
            .onClick(() => { this.selectedSourceIds = []; })
        }.width('100%').margin({ top: 8 })
        List({ space: 7 }) {
          ForEach(this.sources, (source: OnlineSourceInfo) => {
            ListItem() {
              Row({ space: 8 }) {
                Checkbox({ name: source.id, group: 'onlineSources' }).shape(CheckBoxShape.ROUNDED_SQUARE)
                  .select(this.selectedSourceIds.includes(source.id)).enabled(source.enabled && source.searchable)
                  .selectedColor(this.fill()).width(19).height(19).margin({ left: 8, right: 4 })
                  .accessibilityText(source.name)
                  .onChange((selected: boolean): void => this.toggleSource(source.id, selected))
                Column({ space: 3 }) {
                  Text(source.name).fontSize(15).fontWeight(FontWeight.Bold)
                    .fontColor(source.enabled ? $r('app.color.ui_text_primary') : $r('app.color.ui_text_muted'))
                  Text(this.sourceDescription(source)).fontSize(13).fontColor($r('app.color.ui_text_muted'))
                }.alignItems(HorizontalAlign.Start).layoutWeight(1).constraintSize({ minHeight: 48 })
                  .justifyContent(FlexAlign.Center).padding({ top: 6, bottom: 6 })
                  .onClick(() => {
                    if (source.enabled && source.searchable) this.toggleSource(source.id, !this.selectedSourceIds.includes(source.id));
                  })
                Button('官网', { type: ButtonType.Normal }).height(48).width(48).padding(2).fontSize(13).fontWeight(FontWeight.Bold)
                  .borderRadius(14).fontColor(this.accent()).backgroundColor(this.soft())
                  .enabled(source.enabled).onClick(() => this.openBrowser(source.baseUrl))
              }.padding({ top: 8, bottom: 8, left: 8, right: 8 }).width('100%')
                .backgroundColor($r('app.color.ui_surface')).borderRadius(18)
            }
          }, (source: OnlineSourceInfo): string => source.id + '-' + source.version)
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
        Row({ space: 8 }) {
          Button('小说书源更新', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold)
            .layoutWeight(1).constraintSize({ minHeight: 48 }).borderRadius(14)
            .backgroundColor(this.soft()).fontColor(this.accent()).onClick(() => {
              this.openRulesAfterDismiss = true;
              this.sourceSheet = false;
            })
          Button('完成', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
            .layoutWeight(1).borderRadius(14).fontColor(Color.White).backgroundColor(this.fill())
            .onClick(() => { this.sourceSheet = false; })
        }.width('100%').margin({ top: 7 })
      }.sheetPanel().height('100%').padding({ left: 16, right: 16, bottom: 26 })
    }.width('100%').height('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  @Builder
  private versions() {
    Column() {
      Column() {
        this.grip()
        if (this.trialIndex >= 0) {
          Column() { this.tryReading() }.width('100%').height(this.viewportHeight * 0.8)
        } else if (this.previewing) {
          this.directory()
        } else if (this.selectedGroupIndex >= 0 && this.selectedGroupIndex < this.groups.length) {
          Column({ space: 10 }) {
            Text(this.groups[this.selectedGroupIndex].title).fontSize(21).fontWeight(FontWeight.Bold)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor($r('app.color.ui_text_primary')).width('100%')
            Scroll() {
              Column({ space: 8 }) {
                ForEach(this.groups[this.selectedGroupIndex].versions, (r: OnlineBookResult) => {
                  this.resultRow(r.sourceName, (r.author || '未知作者') + ' · ' + (r.latestChapter || '暂无最新章节'),
                    () => { this.preview(r); })
                }, (r: OnlineBookResult): string => r.sourceId + r.url)
              }.width('100%')
            }.constraintSize({ maxHeight: this.viewportHeight * 0.58 }).width('100%')
            Button('关闭', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold).height(48)
              .width('100%').borderRadius(14).fontColor(this.accent()).backgroundColor(this.soft())
              .onClick(() => { this.pick = false; })
          }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 18 })
        }
      }.sheetPanel()
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  @Builder
  private tasks() {
    NovelDownloads({ onClose: () => { this.downloads = false; } })
  }

  @Builder
  private start() {
    Column() {
      if (this.history.length) {
        this.historyHeading(false)
        Column() {
          ForEach(this.history, (term: string) => {
            this.historyRow(term, 5, () => { this.query = term; this.submit(); })
          }, (term: string): string => term)
        }.width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(20).clip(true)
      }
      if (this.recent.length) {
        this.historyHeading(true)
        Column() {
          ForEach(this.recent, (p: TrialPosition) => {
            this.historyRow(p.item.bookName || p.chapter, 11, () => { this.preview(p.item, p); })
          }, (p: TrialPosition): string => p.item.sourceId + p.item.url + p.time)
        }.width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(20).clip(true)
      }
      Column() {
        Text('从书源开始').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Text('输入书名挑选书源、预览目录，或直接粘贴作品链接。请仅下载有权使用的内容。')
          .width('100%').fontSize(14).lineHeight(23).fontColor($r('app.color.ui_text_muted'))
          .margin({ top: 10, bottom: 14 })
        Button('查看可用书源', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold)
          .width('100%').height(48).fontColor(this.accent()).backgroundColor(this.soft()).borderRadius(14)
          .onClick(() => this.chooseSources())
      }.border({ width: 0.65, color: $r('app.color.ui_border'), radius: 20 })
        .width('100%').margin({ top: 20 }).padding({ top: 18, left: 16, right: 16, bottom: 12 })
        .backgroundColor($r('app.color.ui_surface')).alignItems(HorizontalAlign.Start).borderRadius(20)
      Button({ type: ButtonType.Normal }) {
        Stack({ alignContent: Alignment.Bottom }) {
          Image($r('app.media.river')).width('100%').height(112).objectFit(ImageFit.Cover)
          Row({ space: 8 }) {
            Text('去广场看看人气新书').fontSize(16).fontWeight(FontWeight.Bold).fontColor(Color.White).layoutWeight(1)
            InkIcon({ symbol: 20, side: 19, tint: Color.White })
          }.width('100%').padding({ left: 16, right: 16, top: 44, bottom: 16 })
            .linearGradient({ direction: GradientDirection.Bottom, colors: [['#00182026', 0], ['#E3182026', 1]] })
        }.width('100%')
      }.height(112).width('100%').backgroundColor(Color.Transparent).borderRadius(20).clip(true).padding(0)
        .margin({ top: 12 }).accessibilityText('去广场看看人气新书').onClick(() => this.onPlaza())
    }.width('100%')
  }

  @Builder
  private shortcut(label: string, symbol: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 6 }) {
        if (!this.wideLabels) { InkIcon({ symbol: symbol, side: 17, tint: this.accent() }) }
        Text(label).fontSize(14).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      }.padding({ left: 12, right: 12, top: 8, bottom: 8 })
    }.padding(0).borderRadius(15).height(48).backgroundColor($r('app.color.ui_surface'))
      .border({ width: 0.65, color: $r('app.color.ui_border'), radius: 15 })
      .accessibilityText(label).onClick(() => {
        if (symbol === 2) this.getUIContext().getRouter().pushUrl({ url: 'pages/ComicHub' });
        else this.openBrowser();
      })
  }

  @Builder
  private filters() {
    Flex({ direction: this.wideLabels ? FlexDirection.Column : FlexDirection.Row }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          Text('书源  ' + (this.scopeFanqie ? 1 : this.selectedSourceIds.length)).fontSize(14)
            .fontColor(this.accent()).fontWeight(FontWeight.Bold)
          InkIcon({ symbol: 14, side: 16, tint: this.accent() })
        }
      }.padding(0).height(48).width(this.wideLabels ? '100%' : '0%').flexGrow(1)
        .borderRadius(14).backgroundColor(this.soft()).onClick(() => this.chooseSources())
        .bindSheet($$this.sourceSheet, this.sourcesPanel(), discoverySheet('98%', () => this.sourcesClosed()))
      Button(this.scopeFanqie ? '番茄  ×' : '只搜番茄', { type: ButtonType.Normal })
        .height(48).fontSize(14).fontWeight(FontWeight.Bold).borderRadius(14).fontColor(this.accent())
        .width(this.wideLabels ? '100%' : '0%').flexGrow(1).padding(0)
        .accessibilitySelected(this.scopeFanqie).enabled(!this.busy)
        .backgroundColor(this.scopeFanqie ? this.soft() : $r('app.color.ui_surface'))
        .border({ width: this.scopeFanqie ? 0 : 0.65, color: $r('app.color.ui_border'), radius: 14 })
        .margin(this.wideLabels ? { top: 8, bottom: 8 } : { left: 8, right: 8 })
        .onClick(() => {
          this.scopeFanqie = !this.scopeFanqie;
          this.retryIds = [];
          if (this.scopeFanqie && this.query.trim()) this.submit();
        })
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          if (!this.compact && !this.wideLabels) { InkIcon({ symbol: 17, side: 16, tint: this.accent() }) }
          Text('下载管理').fontColor(this.accent()).fontSize(14).fontWeight(FontWeight.Bold)
        }
      }.height(48).width(this.wideLabels ? '100%' : '0%').flexGrow(1).padding(0)
        .border({ width: 0.65, color: $r('app.color.ui_border'), radius: 14 })
        .borderRadius(14).backgroundColor($r('app.color.ui_surface')).onClick(() => { this.downloads = true; })
        .bindSheet($$this.downloads, this.tasks(), discoverySheet(SheetSize.FIT_CONTENT))
    }.width('100%').height(this.wideLabels ? 160 : 48).margin({ top: 10, bottom: 2 })
  }

  @Builder
  private searchBody() {
    Row({ space: 8 }) {
      Text('发现').fontSize(28).fontFamily('serif').fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        .layoutWeight(1).maxLines(1)
      this.shortcut('漫画', 2)
      this.shortcut('浏览器', 1)
    }.width('100%').padding({ left: 2, bottom: 12 })
    Row() {
      TextInput({ text: this.query, placeholder: '书名、作者、网址或番茄 ID' }).fontSize(16).layoutWeight(1)
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(this.accent()).backgroundColor(Color.Transparent).padding({ left: 14, right: 14 })
        .height(48).enterKeyType(EnterKeyType.Search)
        .onFocus(() => { this.focused = true; }).onBlur(() => { this.focused = false; })
        .onChange((s: string) => { this.retryIds = []; if (!s) this.clear(); else this.query = s; })
        .onSubmit(() => { this.stopSearch(); this.submit(); })
      Button(this.busy ? '停止' : '搜索', { type: ButtonType.Normal }).height(48).constraintSize({ minWidth: this.compact ? 72 : 88 })
        .fontSize(15).fontWeight(FontWeight.Bold).fontColor(Color.White).backgroundColor(this.fill())
        .borderRadius(14).onClick(() => { if (this.busy) this.stopSearch(); else this.submit(); })
    }.padding({ top: 4, right: 4, bottom: 4 }).width('100%')
      .backgroundColor($r('app.color.ui_surface')).borderRadius(19)
      .border({ color: this.focused ? this.accent() : $r('app.color.ui_border'), width: this.focused ? 1 : 0.65, radius: 19 })
      .animation({ duration: 140, curve: Curve.EaseOut })
    this.filters()
    if (this.downloadStatus === 'running') {
      Text(this.downloadMessage).fontSize(14).fontColor(this.accent()).padding(12).borderRadius(14)
        .width('100%').margin({ top: 10 }).backgroundColor(this.soft()).onClick(() => { this.downloads = true; })
    }
    if (!this.searched) { this.start() }
    else {
      Text(this.busy ? '搜索结果 · ' + this.statusText : '搜索结果 · ' + this.groups.length + ' 本')
        .fontWeight(FontWeight.Bold).fontSize(17).fontColor($r('app.color.ui_text_primary'))
        .width('100%').padding({ left: 2, top: 8, bottom: 7 })
      if (this.retryIds.length && !this.busy) {
        Text('重试 ' + this.retryIds.length + ' 个来源').width('100%').fontSize(14)
          .fontColor($r('app.color.ui_text_error')).padding({ left: 4, top: 4, bottom: 12 }).onClick(() => this.submit(true))
      }
      if (!this.busy && !this.groups.length) {
        Text(this.statusText || '没有搜索结果').fontSize(15).fontColor($r('app.color.ui_text_muted'))
          .width('100%').padding({ top: 8, bottom: 8 })
      } else {
        Column({ space: 8 }) {
          ForEach(this.groups, (g: OnlineBookGroup) => {
            this.resultRow(g.title, g.versions.length + ' 个书源版本', () => {
              this.selectedGroupIndex = this.groups.findIndex((item: OnlineBookGroup): boolean =>
                item.title === g.title && item.author === g.author);
              this.pick = this.selectedGroupIndex >= 0;
            })
          }, (g: OnlineBookGroup): string => g.title + '/' + g.author + '/' + g.versions.length)
        }.width('100%')
      }
    }
  }

  build() {
    Scroll(this.searchScroll) {
      Column() { this.searchBody() }
        .width('100%').constraintSize({ maxWidth: 760 }).padding({ left: 18, right: 18, top: 28, bottom: 116 })
        .onAreaChange((_: Area, area: Area) => {
          const width = Number(area.width);
          const scale = this.getUIContext().px2vp(this.getUIContext().fp2px(16)) / 16;
          this.compact = width < 350 || scale > 1;
          this.wideLabels = width < 295 || scale > 1.25;
        })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .backgroundColor($r('app.color.ui_background'))
      .onAreaChange((_: Area, area: Area) => { this.viewportHeight = Number(area.height); })
      .bindSheet($$this.pick, this.versions(), discoverySheet(SheetSize.FIT_CONTENT, () => {
        this.closeTrial();
        this.previewToken?.cancel();
        this.previewing = false;
        this.showAllChapters = false;
        this.selectedGroupIndex = -1;
      }))
  }
}
