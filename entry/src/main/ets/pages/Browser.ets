import { UiFeedback } from '../data/UiFeedback';
import { InkDialog } from '../components/InkDialog';
import { InkIcon } from '../components/InkIcon';
import { InkTheme } from '../data/InkTheme';
import { preferences } from '@kit.ArkData';
import { url } from '@kit.ArkTS';
import { discoverySheet } from '../components/NovelDownloads';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { FanqieWeb } from '../data/FanqieWeb';

class BrowserParams {
  initialUrl: string = '';
  fanqieLogin: boolean = false;
  comicWeb?: boolean;
  showBookmarks?: boolean;
  privateMode?: boolean;
}

class ComicBookmark {
  key: string = '';
  title: string = '';
  link: string = '';

  // Never store credentials, fragments, account flows or unrecognized query parameters.
  static allowed(value: string): boolean {
    if (!value || value.length > 2048 || !/^https:\/\/(?:www\.pixiv\.net|comic\.pixiv\.net|pixiv\.net|bgm\.tv)(?:[/?]|$)/i.test(value) ||
      /[\\#\x00-\x20]/.test(value)) return false;
    try {
      const parsed = url.URL.parseURL(value);
      if (parsed.username || parsed.password ||
        /login|oauth|callback|settings|password|account|authorize|access_token|session|cookie/i.test(decodeURIComponent(parsed.pathname))) return false;
      const allowed = ['p','page','mode','content','date','order','word','s_mode','nick','q','type','lang','offset'];
      if (parsed.search) {
        for (const item of parsed.search.substring(1).split('&')) {
          if (!allowed.includes(item.split('=')[0]) ||
            /(?:token|auth|password|cookie|signature|session|secret)\s*[=:]/i.test(decodeURIComponent(item))) return false;
        }
      }
      return true;
    } catch (_) { return false; }
  }

  static safeTitle(title: string, link: string): string {
    const value = title.trim().slice(0, 180);
    return !value || /[\x00-\x1f]|https?:|@|token|password|cookie|signature|session|secret|authorization/i.test(value) ? link : value;
  }

}

@Entry
@Component
struct Browser {
  private controller:webview.WebviewController = new webview.WebviewController()
  onBackPress():boolean{
    try{if(this.controller.accessBackward()){this.controller.backward();return true}}catch(_){}
    return false
  }
  build() { Column() { BrowserPane({controller:this.controller}) } }
}

@Component
export struct BrowserPane {
  @Prop embedded:boolean=false
  @Prop initial:string=''
  @Prop fanqieLogin:boolean=false
  onExit:()=>void=()=>{this.getUIContext().getRouter().back()}
  @StorageLink('readerTint') private tint:number=0
  private accent(): ResourceColor { return InkTheme.accent(this.tint); }
  @State private webSrc: string = 'https://www.bing.com/search?q=%E5%B0%8F%E8%AF%B4';
  @State private currentUrl: string = '';
  @State private address: string = '';
  @State private pageTitle: string = '内置浏览器';
  @State private progress: number = 0;
  @State private canGoBack: boolean = false;
  @State private canGoForward: boolean = false;
  @State private loginMode: boolean = false;
  @State private comicMode: boolean = false;
  @State private bookmarksOpen: boolean = false;
  @State private bookmarks: ComicBookmark[] = [];
  @State private visits: ComicBookmark[] = [];
  @State private historyTab: boolean = false;
  private webHistory?: preferences.Preferences;
  @State private viewportHeight: number = 720;
  @State private privateMode: boolean = false;
  private pendingWrite: boolean = false;
  private bookmarkStore?: preferences.Preferences;
  controller: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as BrowserParams;
    this.loginMode = this.fanqieLogin || (params?.fanqieLogin === true);
    const initial = this.embedded ? this.initial : (params?.initialUrl ?? (this.loginMode ? FanqieWeb.HOME : ''));
    this.privateMode = params?.privateMode === true;
    this.comicMode = !this.loginMode && !this.embedded && (params?.comicWeb === true || params?.showBookmarks === true);
    const showMarks = this.comicMode && params?.showBookmarks === true && !this.privateMode;
    this.webSrc = showMarks && !initial ? 'about:blank' : this.normalizeAddress(initial);
    this.currentUrl = this.webSrc;
    this.address = this.webSrc === 'about:blank' ? '' : this.webSrc;
    if (this.comicMode && !this.privateMode) {
      this.loadBookmarks();
      this.readVisits();
      this.bookmarksOpen = showMarks;
    }
    if (this.loginMode) {
      this.pageTitle = '番茄官网登录';
    }
  }

  aboutToDisappear(): void {
    if (this.loginMode || this.currentUrl.indexOf('fanqienovel.com') >= 0) {
      FanqieWeb.flushCookies();
    }
  }

  private async completeFanqieLogin(): Promise<void> {
    await FanqieWeb.flushCookies();
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!FanqieWeb.hasSessionCookie()) {
      UiFeedback.toast(this.getUIContext(), '未检测到番茄登录状态，请先在网页右上角完成登录');
      return;
    }
    const ui = this.getUIContext();
    const saved = await FanqieWeb.setEnabled(context, true);
    UiFeedback.toast(ui, saved ? '已启用番茄网页登录，全局生效' : '已在本次使用中启用番茄网页登录，设置未能保存');
    this.onExit();
  }



  private toast(text: string): void {
    UiFeedback.toast(this.getUIContext(), text);
  }

  private readVisits(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.webHistory = preferences.getPreferencesSync(context,{name:'comic_visits'});
      const items = this.webHistory.getSync('recent',[]) as string[];
      this.visits = items.slice(0,60).map((s):ComicBookmark => JSON.parse(s) as ComicBookmark)
        .filter((m):boolean => !!m && typeof m.title === 'string' && typeof m.key === 'string' && ComicBookmark.allowed(m.link));
    } catch (_) { this.visits = []; }
  }

  private writeVisits(rows: ComicBookmark[]): void {
    if (!this.comicMode || this.loginMode || this.privateMode || !this.webHistory) return;
    try {
      this.webHistory.putSync('recent',rows.map((m):string => JSON.stringify(m)));
      this.visits = rows;
      this.webHistory.flush().catch(() => this.toast('网页记录未能保存'));
    } catch (_) { this.toast('网页记录未能保存'); }
  }

  private rememberPage(link: string): void {
    if (!this.webHistory || !this.comicMode || this.privateMode || this.loginMode || !ComicBookmark.allowed(link)) return;
    const item = new ComicBookmark();
    item.key = 'visit-' + Date.now();
    item.link = link;
    try { item.title = ComicBookmark.safeTitle(this.controller.getTitle(),link); }
    catch (_) { item.title = link; }
    this.writeVisits([item].concat(this.visits.filter((v):boolean => v.link !== link)).slice(0,60));
  }

  private clearVisits(): void {
    InkDialog.show(this.getUIContext(),{title:'清空漫画网页历史？',
      message:'清除本机保存的最近 60 个网页。网页书签、原生试读和收藏进度都会保留。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'清空',action:()=>this.writeVisits([])}});
  }

  private loadBookmarks(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.bookmarkStore = preferences.getPreferencesSync(context, { name: 'comic_links' });
      const values = this.bookmarkStore.getAllSync() as Record<string, string>;
      const list: ComicBookmark[] = [];
      for (const key of Object.keys(values)) {
        try {
          const mark = JSON.parse(values[key]) as ComicBookmark;
          if (mark?.key === key && typeof mark.title === 'string' && ComicBookmark.allowed(mark.link)) list.push(mark);
        } catch (_) { /* Keep other valid bookmarks available. */ }
      }
      this.bookmarks = list.sort((a: ComicBookmark, b: ComicBookmark): number => a.link.localeCompare(b.link));
    } catch (_) { this.toast('暂时无法读取书签'); }
  }

  private async writeBookmark(mark: ComicBookmark, remove: boolean): Promise<void> {
    if (this.privateMode || this.loginMode || !this.comicMode || this.pendingWrite || !ComicBookmark.allowed(mark.link)) return;
    const store = this.bookmarkStore;
    if (!store) { this.toast('暂时无法管理书签'); return; }
    this.pendingWrite = true;
    try {
      if (remove) store.deleteSync(mark.key);
      else store.putSync(mark.key, JSON.stringify(mark));
      await store.flush();
      this.loadBookmarks();
      this.toast(remove ? '已移除网页书签' : '已添加到漫画网页书签');
    } catch (_) { this.toast('未能保存更改，请重试'); }
    finally { this.pendingWrite = false; }
  }

  private removeBookmark(mark: ComicBookmark): void {
    InkDialog.show(this.getUIContext(),{
      title: '漫画网页书签', message: '移除这个网页书签？\n' + mark.title,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移除', fontColor: $r('app.color.ui_text_error'), action: () => { this.writeBookmark(mark, true); } }
    });
  }

  private toggleBookmark(): void {
    if (this.privateMode || this.loginMode || !this.comicMode || this.pendingWrite) return;
    let link = '';
    let title = '';
    try {
      link = this.controller.getUrl();
      title = this.controller.getTitle();
    } catch (_) { this.toast('页面正在加载，请稍后重试'); return; }
    if (!ComicBookmark.allowed(link)) { this.toast('请在作品、作者或榜单页面添加书签'); return; }
    const saved = this.bookmarks.find((item: ComicBookmark): boolean => item.link === link);
    if (saved) { this.removeBookmark(saved); return; }
    const mark = new ComicBookmark();
    mark.link = link;
    mark.key = 'mark-' + Date.now();
    mark.title = ComicBookmark.safeTitle(title, link);
    this.writeBookmark(mark, false);
  }

  private followBookmark(mark: ComicBookmark): void {
    if (!ComicBookmark.allowed(mark.link)) return;
    this.address = mark.link;
    this.webSrc = mark.link;
    this.currentUrl = mark.link;
    this.bookmarksOpen = false;
  }

  @Builder
  private bookmarksSheet() {
    Column() {
      Column() {
        Row().width(36).height(4).borderRadius(2).opacity(0.45)
          .backgroundColor($r('app.color.ui_text_muted')).margin({ top: 10, bottom: 4 })
        Row() {
          Text(this.historyTab ? '漫画网页历史' : '漫画网页书签').fontSize(22).fontFamily('serif').fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            InkIcon({ symbol: 8, side: 22, tint: $r('app.color.ui_text_primary') })
          }.width(48).height(48).padding(0).backgroundColor(Color.Transparent).borderRadius(14)
            .accessibilityText('关闭').onClick(() => { this.bookmarksOpen = false; })
        }.width('100%').margin({ top: 6, bottom: 10 })
        Row({space:6}) {
          Button('书签',{type:ButtonType.Normal}).layoutWeight(1).height(42).borderRadius(12)
            .backgroundColor(!this.historyTab ? InkTheme.soft(this.tint) : Color.Transparent).fontColor(this.accent())
            .onClick(() => { this.historyTab = false; })
          Button('浏览历史',{type:ButtonType.Normal}).layoutWeight(1).height(42).borderRadius(12)
            .backgroundColor(this.historyTab ? InkTheme.soft(this.tint) : Color.Transparent).fontColor(this.accent())
            .onClick(() => { this.historyTab = true; })
          if (this.historyTab && this.visits.length) {
            Button('清空').height(42).fontSize(14).backgroundColor(Color.Transparent)
              .fontColor($r('app.color.ui_text_error')).onClick(() => this.clearVisits())
          }
        }.width('100%').margin({bottom:10})
        Scroll() {
          Column() {
            if (!(this.historyTab ? this.visits : this.bookmarks).length) {
              Text(this.historyTab ? '还没有浏览过公开漫画网页' : '在漫画网页点「书签」保存当前页面').width('100%').padding(20).fontSize(15)
                .fontColor($r('app.color.ui_text_muted')).textAlign(TextAlign.Center)
            }
            ForEach(this.historyTab ? this.visits : this.bookmarks, (mark: ComicBookmark) => {
              Row() {
                Column({ space: 4 }) {
                  Text(mark.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
                    .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(mark.link.split('/')[2]).fontSize(13).fontColor($r('app.color.ui_text_muted'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start).onClick(() => this.followBookmark(mark))
                Button('移除', { type: ButtonType.Normal }).height(48).borderRadius(14).fontSize(14)
                  .backgroundColor(Color.Transparent).fontColor($r('app.color.ui_text_error'))
                  .onClick(() => {
                    if (this.historyTab) this.writeVisits(this.visits.filter((v): boolean => v.key !== mark.key));
                    else this.removeBookmark(mark);
                  })
              }.width('100%').padding({ left: 14, right: 6, top: 10, bottom: 10 })
              Divider().strokeWidth(0.55).color($r('app.color.ui_border'))
            }, (mark: ComicBookmark): string => mark.key)
          }.width('100%')
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.62 })
          .backgroundColor($r('app.color.ui_surface')).borderRadius(18).clip(true)
      }.width('100%').padding({ left: 16, right: 16, bottom: 22 }).constraintSize({ maxWidth: 560 })
        .borderRadius(26).clip(true).backgroundColor($r('app.color.ui_background'))
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  private normalizeAddress(value: string): string {
    const clean = (value ?? '').trim();
    if (clean.length === 0) {
      return 'https://www.bing.com/search?q=%E5%B0%8F%E8%AF%B4';
    }
    const lower = clean.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return clean;
    }
    if (clean.indexOf('.') >= 0 && clean.indexOf(' ') < 0) {
      return `https://${clean}`;
    }
    return `https://www.bing.com/search?q=${encodeURIComponent(clean)}`;
  }

  private loadAddress(): void {
    try {
      const target = this.normalizeAddress(this.address);
      this.controller.loadUrl(target);
      this.address = target;
    } catch (_) {
      this.toast('网页未能打开，请检查网址后重试');
    }
  }

  private safeCanGoBack(): boolean {
    try {
      return this.controller.accessBackward();
    } catch (error) {
      return false;
    }
  }

  private safeCanGoForward(): boolean {
    try {
      return this.controller.accessForward();
    } catch (error) {
      return false;
    }
  }

  private updateNavigation(): void {
    this.canGoBack = this.safeCanGoBack();
    this.canGoForward = this.safeCanGoForward();
  }

  private async openExternal(url: string): Promise<void> {
    const ui = this.getUIContext();
    try {
      const context = ui.getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', uri: url });
    } catch (_) {
      UiFeedback.toast(ui, '无法打开这个链接');
    }
  }

  private openOnlineReader(): void {
    if (!this.currentUrl.toLowerCase().startsWith('http://') &&
      !this.currentUrl.toLowerCase().startsWith('https://')) {
      UiFeedback.toast(this.getUIContext(), '当前页面不能进入在线阅读');
      return;
    }
    UiFeedback.push(this.getUIContext(), {
      url: 'pages/OnlineReader',
      params: { initialUrl: this.currentUrl }
    });
  }

  @Builder
  private navigation(symbol: number, label: string) {
    Button({ type: ButtonType.Normal }) {
      InkIcon({ symbol: symbol, side: 22, tint: $r('app.color.ui_text_primary') })
    }.width(48).height(48).padding(0).borderRadius(14).backgroundColor(Color.Transparent)
      .accessibilityText(label).enabled(symbol !== 20 || this.canGoForward)
      .opacity(symbol === 20 && !this.canGoForward ? 0.35 : 1)
      .onClick(() => {
        if (symbol === 10) {
          if (this.safeCanGoBack()) this.controller.backward();
          else this.onExit();
        } else if (symbol === 20) {
          if (this.safeCanGoForward()) this.controller.forward();
        } else this.controller.refresh();
      })
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        TextInput({ text: this.address, placeholder: '网址或小说名' })
          .height(48).layoutWeight(1).fontSize(15).padding({ left: 14, right: 14 })
          .fontColor($r('app.color.ui_text_primary'))
          .placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface'))
          .borderRadius(14).enterKeyType(EnterKeyType.Go).selectAll(true)
          .border({ width: 0.65, color: $r('app.color.ui_border'), radius: 14 }).enabled(!this.loginMode && !this.comicMode)
          .onChange((value: string): void => { this.address = value; })
          .onSubmit((): void => this.loadAddress())
        Button(this.loginMode ? '完成' : this.comicMode ? '关闭' : '前往', { type: ButtonType.Normal }).padding({ left: 16, right: 16 }).height(48)
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor(Color.White)
          .backgroundColor(InkTheme.fill(this.tint)).borderRadius(14).onClick(() => {
            if (this.loginMode) this.completeFanqieLogin();
            else if (this.comicMode) this.onExit();
            else this.loadAddress();
          })
      }.width('100%').padding({ left: 14, right: 12, top: 22, bottom: 6 })

      Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
        .width('100%').height(3).color(this.accent())
        .visibility(this.progress > 0 && this.progress < 100 ? Visibility.Visible : Visibility.Hidden)

      if (this.webSrc !== 'about:blank') {
        Web({ src: this.webSrc, controller: this.controller })
          .width('100%')
          .javaScriptAccess(true)
          .darkMode(WebDarkMode.Auto)
          .forceDarkAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .mixedMode(MixedMode.Compatible)
          .onControllerAttached((): void => {
            try {
              this.controller.setCustomUserAgent(this.loginMode ? FanqieWeb.DESKTOP_UA :
                'Mozilla/5.0 (Linux; HarmonyOS; Mobile) AppleWebKit/537.36 Chrome/114.0 Mobile Safari/537.36 NovelReader/OnlineBrowser');
            } catch (_) {
              // Ignore if WebView controller is not ready.
            }
          })
          .onPageBegin((event: OnPageBeginEvent): void => {
            this.currentUrl = event.url;
            this.address = event.url;
            this.progress = 1;
            this.updateNavigation();
          })
          .onPageEnd((event: OnPageEndEvent): void => {
            this.currentUrl = event.url;
            this.address = event.url;
            this.progress = 100;
            this.updateNavigation();
            this.rememberPage(event.url);
            if (this.loginMode || event.url.indexOf('fanqienovel.com') >= 0) {
              FanqieWeb.flushCookies();
            }
          })
          .onProgressChange((event: OnProgressChangeEvent): void => {
            this.progress = event.newProgress;
          })
          .onTitleReceive((event: OnTitleReceiveEvent): void => {
            this.pageTitle = event.title.length > 0 ? event.title : '内置浏览器';
          })
          .onOverrideUrlLoading((request: WebResourceRequest): boolean => {
            const url = request.getRequestUrl();
            const lower = url.toLowerCase();
            if (lower.startsWith('http://') || lower.startsWith('https://')) {
              return false;
            }
            this.openExternal(url);
            return true;
          })
          .layoutWeight(1).accessibilityText(this.pageTitle)
      } else { Blank().layoutWeight(1) }

      Row() {
        this.navigation(10, this.canGoBack ? '后退' : '返回')
        this.navigation(20, '前进')
        this.navigation(9, '刷新')
        Blank()
        if (!this.loginMode && !this.privateMode) {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 6 }) {
              InkIcon({ symbol: this.comicMode ? 11 : 0, side: 18, tint: this.accent() })
              Text(this.comicMode ? '书签' : '在线阅读').fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.accent())
            }.padding({ left: 10, right: 10 })
          }.backgroundColor(InkTheme.soft(this.tint)).borderRadius(14).padding(0).height(48)
            .onClick(() => {
              if (this.comicMode) this.toggleBookmark();
              else this.openOnlineReader();
            })
        }
      }.width('100%').padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor($r('app.color.ui_surface'))
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_page_background'))
      .onAreaChange((_: Area, area: Area) => { this.viewportHeight = Number(area.height) || 720; })
      .bindSheet($$this.bookmarksOpen, this.bookmarksSheet(), discoverySheet(SheetSize.FIT_CONTENT, () => {
        if (this.webSrc === 'about:blank') this.onExit();
      }))
  }
}
