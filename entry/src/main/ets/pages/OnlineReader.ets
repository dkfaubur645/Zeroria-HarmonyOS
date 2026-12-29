import { UiFeedback } from '../data/UiFeedback';
import { KeyCode } from '@kit.InputKit';
import { curves } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { ReaderTopBar, ReaderTray, ReaderStatus, ReaderSettingsSheet, ReaderPageText } from '../components/ReaderChrome';
import { ReaderTypography } from '../data/ReaderTypography';
import { InkTheme } from '../data/InkTheme';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { LibraryStore } from '../data/LibraryStore';
import { AppTheme } from '../data/AppTheme';
import { NovelReading } from '../data/NovelReading';
import { TrialSession } from '../data/TrialSession';
import { OnlineBookService, ChapterReference, OnlineDownloadCancelToken } from '../data/OnlineBookService';
import { OnlinePageContent, OnlinePageExtractor } from '../data/OnlinePageExtractor';
import { OnlineExtractionRule } from '../model/Models';

class OnlineReaderParams {
  trialId?: number;
  initialUrl: string = '';
}

@Entry
@Component
struct OnlineReader {
  @StorageLink('readerFollowSystem') private readerFollowSystem: boolean = false;
  @StorageLink('systemDarkMode') private systemDarkMode: boolean = false;
  @StorageLink('readerTint') private tint:number=0
  @StorageLink('readerTopInsetPx') private topInset: number = 0;
  @State private fontFace: number = 0;
  @State private gap: number = 0;
  @State private indent: number = 2;
  @State private catalog: boolean = false;
  @State private scrolled: number = 0;
  @State private bodyHeight: number = 0;
  private accent(): ResourceColor { return InkTheme.accent(this.tint); }
  private fontName(): string { return this.fontFace === 1 ? 'serif' : this.fontFace === 2 ? 'monospace' : 'HarmonyOS Sans'; }
  @State private webSrc: string = 'about:blank';
  @State private currentUrl: string = '';
  @State private bookTitle: string = '在线阅读';
  @State private chapterTitle: string = '';
  @State private content: string = '';
  @State private previousUrl: string = '';
  @State private nextUrl: string = '';
  @State private previousSitePageUrl: string = '';
  @State private nextSitePageUrl: string = '';
  @State private sourceName: string = '通用网页';
  @State private statusText: string = '正在打开网页…';
  @State private loading: boolean = true;
  @State private settingsVisible: boolean = false;
  @State private textSize: number = 19;
  @State private lineHeight: number = 1.55;
  @State private themeMode: number = 0;
  @State private pageMargin: number = 22;
  @State private readMode: number = 0;
  @StorageLink('readerCurl') private curl: boolean = false;
  @State private fromPage: number = -1;
  @State private turnProgress: number = 1;
  private changed: boolean = false;
  private turnTicket: number = 0;
  @State private pages: Array<string> = new Array<string>();
  @State private pageIndex: number = 0;
  @State private pendingDirection: number = 0;
  @State private controlsVisible: boolean = false;
  @State private controlsProgress: number = 0;
  @State private viewportWidth: number = 360;
  @State private viewportHeight: number = 720;
  private controller: webview.WebviewController = new webview.WebviewController();
  private service: OnlineBookService | undefined = undefined;
  private extractionTicket: number = 0;
  private touchTracking: boolean = false;
  private touchMoved: boolean = false;
  private touchStartX: number = 0;
  private touchStartY: number = 0;
  private touchCurrentX: number = 0;
  private touchCurrentY: number = 0;
  private touchStartedAt: number = 0;
  private pendingLoadKind: string = 'initial';
  private continuationStartPage: number = 0;
  private visitedSitePages: Set<string> = new Set<string>();

  @StorageLink('readerVolume') private volume: boolean = false;
  private trial?: TrialSession;
  private request?: OnlineDownloadCancelToken;
  private scrollView: Scroller = new Scroller();
  @State private trialActive: boolean = false;
  @State private currentIndex: number = 0;
  private restoring: boolean = false;

  private rememberTrial(): void {
    const session = this.trial;
    if (!session || !this.content || this.loading || this.restoring) return;
    const chapter = session.getData(this.currentIndex);
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      new NovelReading(ctx).remember(session.book,chapter.title,chapter.url,this.scrolled,this.pageIndex);
      session.refresh();
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '本机未能保存试读进度');
    }
  }

  private async openTrial(index: number, scroll: number = 0, page: number = 0): Promise<void> {
    const session = this.trial;
    if (!session || !this.service || !session.getData(index)) return;
    this.rememberTrial();
    this.request?.cancel();
    const request = new OnlineDownloadCancelToken('已退出试读');
    this.request = request;
    this.catalog = false;
    this.currentIndex = index;
    this.chapterTitle = session.getData(index).title;
    this.bookTitle = session.book.bookName;
    this.sourceName = session.book.sourceName;
    this.previousUrl = index > 0 ? 'previous' : '';
    this.nextUrl = index + 1 < session.totalCount() ? 'next' : '';
    this.setControlsVisible(false);
    this.loading = true;
    this.content = '';
    this.statusText = '正在读取正文…';
    this.userScrolled = false;
    this.restoring = false;
    this.scrolled = 0;
    this.pageIndex = 0;
    try {
      const text = await this.service.trial(session.book,session.catalog,index,request);
      if (request.cancelled) return;
      if (!text.trim()) throw new Error('本章暂无可读正文');
      this.content = text;
      this.loading = false;
      if (this.readMode === 0) {
        this.rebuildPages();
        this.pageIndex = page < 0 ? this.pages.length - 1 : Math.min(page,this.pages.length - 1);
        this.rememberTrial();
      } else {
        this.restoring = true;
        setTimeout((): void => {
          if (request.cancelled) return;
          if (scroll && this.readMode === 1) this.scrollView.scrollTo({ xOffset: 0, yOffset: scroll, animation: false });
          this.scrolled = scroll;
          this.restoring = false;
          this.rememberTrial();
        },100);
      }
    } catch (error) {
      if (request.cancelled) return;
      this.statusText = String(error.message).replace(/^(?:Error:\s*)+/,'') || '读取失败，请重试';
      this.loading = false;
    }
  }

  onPageHide(): void { this.rememberTrial(); }


  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.service = new OnlineBookService(context);
    const snapshot = LibraryStore.load(context);
    this.textSize = snapshot.settings.textSize;
    this.fontFace = snapshot.settings.fontMode;
    this.gap = snapshot.settings.paragraphGap;
    this.indent = snapshot.settings.firstLineIndent;
    this.lineHeight = snapshot.settings.lineHeight;
    this.themeMode = snapshot.settings.themeMode;
    this.pageMargin = snapshot.settings.pageMargin;
    this.readMode = snapshot.settings.readMode === 0 ? 0 : 1;
    const params = this.getUIContext().getRouter().getParams() as OnlineReaderParams;
    if (params?.trialId) {
      this.trialActive = true;
      this.trial = TrialSession.take(params.trialId);
      if (this.trial) this.openTrial(this.trial.index,this.trial.scroll,this.trial.page);
      else {
        this.loading = false;
        this.statusText = '试读已过期，请从最近在线阅读重新进入';
      }
      return;
    }
    this.webSrc = params?.initialUrl || 'about:blank';
    this.currentUrl = this.webSrc;
  }

  aboutToDisappear(): void {
    this.rememberTrial();
    this.request?.cancel();
    this.extractionTicket++;
    this.turnTicket++;
    this.saveSettings();
  }

  onBackPress(): boolean {
    if (this.catalog) { this.catalog = false; return true; }
    if (this.settingsVisible) {
      this.settingsVisible = false;
      this.saveSettings();
      return true;
    }
    return false;
  }

  private toggleControls(): void {
    this.setControlsVisible(!this.controlsVisible);
  }

  private setControlsVisible(visible: boolean): void {
    if (this.settingsVisible && visible) {
      return;
    }
    if (this.controlsVisible === visible && this.controlsProgress === (visible ? 1 : 0)) {
      return;
    }
    this.controlsVisible = visible;
    this.getUIContext().animateTo({ duration: visible ? 190 : 140, curve: Curve.EaseOut }, (): void => {
      this.controlsProgress = visible ? 1 : 0;
    });
  }

  private openSettings(): void {
    this.settingsVisible = true;
  }

  private closeSettings(): void {
    this.saveSettings();
    this.settingsVisible = false;
  }

  private touchX(event: TouchEvent): number {
    if (event.touches.length > 0) return event.touches[0].x;
    if (event.changedTouches.length > 0) return event.changedTouches[0].x;
    return this.touchCurrentX;
  }

  private touchY(event: TouchEvent): number {
    if (event.touches.length > 0) return event.touches[0].y;
    if (event.changedTouches.length > 0) return event.changedTouches[0].y;
    return this.touchCurrentY;
  }

  private handleReaderTouch(event: TouchEvent): void {
    const x = this.touchX(event);
    const y = this.touchY(event);
    if (event.type === TouchType.Down) {
      this.touchTracking = true;
      this.touchMoved = false;
      this.touchStartX = x;
      this.touchStartY = y;
      this.touchCurrentX = x;
      this.touchCurrentY = y;
      this.touchStartedAt = Date.now();
      return;
    }
    if (!this.touchTracking) return;
    this.touchCurrentX = x;
    this.touchCurrentY = y;
    if (event.type === TouchType.Move) {
      const dx = x - this.touchStartX;
      const dy = y - this.touchStartY;
      if (Math.abs(dx) > 16 || Math.abs(dy) > 16) {
        this.touchMoved = true;
      }
      return;
    }
    if (event.type === TouchType.Up) {
      const dx = x - this.touchStartX;
      const dy = y - this.touchStartY;
      const heldFor = Date.now() - this.touchStartedAt;
      const moved = this.touchMoved;
      this.touchTracking = false;
      this.touchMoved = false;
      if (this.readMode === 0 && moved && Math.abs(dx) > 44 && Math.abs(dx) > Math.abs(dy)) {
        if (dx < 0) this.nextPage(); else this.previousPage();
        return;
      }
      if (!moved && heldFor < 450) {
        const width = Math.max(1, this.viewportWidth);
        if (this.readMode === 0 && x < width / 3) {
          this.previousPage();
        } else if (this.readMode === 0 && x > width * 2 / 3) {
          this.nextPage();
        } else if (x >= width / 3 && x <= width * 2 / 3) {
          this.toggleControls();
        }
      }
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.touchTracking = false;
      this.touchMoved = false;
    }
  }

  private saveSettings(): void {
    if (!this.changed) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const snapshot = LibraryStore.load(context);
    snapshot.settings.textSize = this.textSize;
    snapshot.settings.fontMode = this.fontFace;
    snapshot.settings.paragraphGap = this.gap;
    snapshot.settings.firstLineIndent = this.indent;
    snapshot.settings.lineHeight = this.lineHeight;
    snapshot.settings.themeMode = this.themeMode;
    snapshot.settings.pageMargin = this.pageMargin;
    snapshot.settings.readMode = this.readMode;
    snapshot.settingsUpdatedAt = Date.now();
    LibraryStore.save(context, snapshot);
    this.changed = false;
  }

  private readerBackground(): string {
    return AppTheme.readerBackground(this.readerFollowSystem ? 0 : this.themeMode, this.readerFollowSystem && this.systemDarkMode);
  }

  private readerTextColor(): string {
    return AppTheme.readerTextColor(this.readerFollowSystem ? 0 : this.themeMode, this.readerFollowSystem && this.systemDarkMode);
  }

  private secondaryTextColor(): string {
    return AppTheme.readerSecondaryTextColor(this.readerFollowSystem ? 0 : this.themeMode, this.readerFollowSystem && this.systemDarkMode);
  }

  private topPadding(): number {
    return Math.max(32, this.getUIContext().px2vp(this.topInset) + 8);
  }

  private readerSafeTop(): number {
    return Math.max(52, this.topPadding() + 12, Math.round(this.textSize * this.lineHeight + this.pageMargin));
  }

  private horizontalPadding(): number {
    const centeredPadding = Math.max(0, (this.viewportWidth - 760) / 2);
    return Math.max(this.pageMargin, centeredPadding);
  }

  private changeStyle(key: string, value: number): void {
    if (key === 'curl') {
      this.curl = value === 1;
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      try {
        const db = preferences.getPreferencesSync(context, { name: 'plaza' });
        UiFeedback.save(this.getUIContext(), db, 'curl', this.curl);
      } catch (_) {
        UiFeedback.toast(this.getUIContext(), '本次翻页设置未能保存');
      }
      return;
    }
    this.changed = true;
    if (key === 'mode') { this.setReadMode(value); return; }
    if (key === 'theme') { this.themeMode = value; return; }
    if (key === 'size') this.textSize = value;
    if (key === 'line') this.lineHeight = value;
    if (key === 'font') this.fontFace = value;
    if (key === 'spacing') this.gap = value;
    if (key === 'margin') this.pageMargin = value;
    if (key === 'indent') this.indent = value;
    if (this.readMode === 0) this.rebuildPages();
  }

  private progress(): number {
    if (this.readMode === 0) return (this.pageIndex + 1) * 100 / Math.max(1,this.pages.length);
    return Math.max(0,Math.min(100,(this.scrolled + this.viewportHeight) * 100 / Math.max(this.viewportHeight,this.bodyHeight)));
  }

  private scheduleExtraction(url: string): void {
    const ticket = ++this.extractionTicket;
    setTimeout((): void => {
      if (ticket === this.extractionTicket) {
        this.extractPage(url, ticket);
      }
    }, 450);
  }

  private async extractPage(url: string, ticket: number): Promise<void> {
    try {
      const rule: OnlineExtractionRule = await this.service!.getExtractionRule(url);
      if (ticket !== this.extractionTicket) {
        return;
      }
      this.sourceName = rule.sourceName;
      this.statusText = rule.sourceId.length > 0 ? `正在使用 ${rule.sourceName} 规则提取正文…` : '正在识别网页正文…';
      const raw = await this.controller.runJavaScript(OnlinePageExtractor.buildScript(rule));
      if (ticket !== this.extractionTicket) {
        return;
      }
      const page: OnlinePageContent = OnlinePageExtractor.parse(raw);
      if (page.error.length > 0) {
        throw new Error(page.error);
      }
      if (page.content.trim().length < 40) {
        throw new Error('没有识别到足够的正文，请在浏览器中打开具体章节页面后重试');
      }
      this.currentUrl = page.url.length > 0 ? page.url : url;
      this.visitedSitePages.add(this.currentUrl);
      if (this.pendingLoadKind === 'append') {
        const addition = page.content.trim();
        if (addition.length > 0 && this.content.indexOf(addition) < 0) {
          this.content = `${this.content.trim()}\n\n${addition}`;
        }
        if (page.nextChapterUrl.length > 0) this.nextUrl = page.nextChapterUrl;
        if (page.previousChapterUrl.length > 0 && this.previousUrl.length === 0) {
          this.previousUrl = page.previousChapterUrl;
        }
        this.previousSitePageUrl = '';
        this.nextSitePageUrl = this.visitedSitePages.has(page.nextPageUrl) ? '' : page.nextPageUrl;
        this.rebuildPages();
        this.pageIndex = Math.min(Math.max(0, this.continuationStartPage), this.pages.length - 1);
      } else {
        this.bookTitle = page.bookTitle.length > 0 ? page.bookTitle : '在线阅读';
        this.chapterTitle = page.title.length > 0 ? page.title : this.bookTitle;
        this.content = page.content;
        this.previousSitePageUrl = this.visitedSitePages.has(page.previousPageUrl) ? '' : page.previousPageUrl;
        this.nextSitePageUrl = this.visitedSitePages.has(page.nextPageUrl) ? '' : page.nextPageUrl;
        this.previousUrl = page.previousChapterUrl.length > 0 ? page.previousChapterUrl :
          (page.previousPageUrl.length === 0 ? page.previousUrl : '');
        this.nextUrl = page.nextChapterUrl.length > 0 ? page.nextChapterUrl :
          (page.nextPageUrl.length === 0 ? page.nextUrl : '');
        this.rebuildPages();
        if (this.pendingDirection < 0 && this.pages.length > 0) {
          this.pageIndex = this.pages.length - 1;
        } else {
          this.pageIndex = 0;
        }
      }
      this.pendingDirection = 0;
      this.pendingLoadKind = '';
      this.loading = false;
      this.controlsVisible = false;
      this.controlsProgress = 0;
      this.statusText = `${this.sourceName} · 网页模式不保存书签和阅读进度`;
    } catch (error) {
      if (ticket !== this.extractionTicket) {
        return;
      }
      this.loading = false;
      this.statusText = `提取失败：${String(error)}`;
    }
  }

  private rebuildPages(): void {
    this.turnTicket++;
    this.fromPage = -1;
    this.turnProgress = 1;
    const usableWidth = Math.max(180, this.viewportWidth - this.horizontalPadding() * 2);
    const output = new Array<string>();
    const paragraphs = this.content.split(/\n+/).map((value: string): string => value.trim())
      .filter((value: string): boolean => value.length > 0);
    const fullText = paragraphs.map((paragraph: string): string => ReaderTypography.prefix(this.indent) + paragraph).join('\n\n');
    let offset = 0;
    while (offset < fullText.length && output.length < 10000) {
      const remaining = fullText.substring(offset);
      const firstPage = output.length === 0;
      let low = 1;
      let high = remaining.length;
      let best = 1;
      while (low <= high) {
        const middle = Math.floor((low + high) / 2);
        if (this.pageTextFits(remaining.substring(0, middle), usableWidth, firstPage)) {
          best = middle;
          low = middle + 1;
        } else {
          high = middle - 1;
        }
      }
      let end = Math.max(1, best);
      if (end < remaining.length) {
        const minimumBreak = Math.floor(end * 0.72);
        const paragraphBreak = remaining.lastIndexOf('\n\n', end);
        if (paragraphBreak >= minimumBreak) {
          end = paragraphBreak;
        } else {
          for (let index = end; index >= minimumBreak; index--) {
            if ('。！？；，.!?;'.indexOf(remaining.charAt(index - 1)) >= 0) {
              end = index;
              break;
            }
          }
        }
      }
      if (end < remaining.length && remaining.charCodeAt(end) >= 0xDC00 && remaining.charCodeAt(end) <= 0xDFFF) {
        end += end === 1 ? 1 : -1;
      }
      const page = remaining.substring(0, end).trimEnd();
      if (page.length > 0) output.push(page);
      offset += end;
      while (offset < fullText.length && fullText.charAt(offset) === '\n') offset++;
    }
    this.pages = output.length > 0 ? output : [this.content];
    this.pageIndex = Math.min(this.pageIndex, this.pages.length - 1);
  }

  private pageTextFits(text: string, usableWidth: number, firstPage: boolean): boolean {
    const pageIndicatorHeight = 28;
    let availableHeight = this.viewportHeight - this.readerSafeTop() - 46 - pageIndicatorHeight - 12;
    if (firstPage) {
      try {
        const titleSize = this.getUIContext().getMeasureUtils().measureTextSize({
          textContent: this.chapterTitle,
          constraintWidth: `${usableWidth}vp`,
          fontSize: `${this.textSize + 3}fp`,
          fontWeight: FontWeight.Bold
        });
        availableHeight -= this.getUIContext().px2vp(Number(titleSize.height)) + 44;
      } catch (error) {
        availableHeight -= (this.textSize + 3) * 1.4 + 44;
      }
    }
    availableHeight = Math.max(ReaderTypography.lineBox(this.textSize,this.lineHeight) * 3, availableHeight);
    try {
      const measured = this.getUIContext().getMeasureUtils().measureTextSize({
        textContent: text.replace(/\n\n/g,'\n'), fontFamily: this.fontName(),
        constraintWidth: `${usableWidth}vp`,
        fontSize: `${this.textSize}fp`,
        lineHeight: `${ReaderTypography.lineBox(this.textSize,this.lineHeight)}vp`
      });
      return Number(measured.height) <= this.getUIContext().vp2px(availableHeight - ReaderTypography.spacing(text,this.gap));
    } catch (error) {
      const charactersPerLine = Math.max(6, Math.floor(usableWidth / (this.textSize * 1.15)));
      const lines = Math.max(3, Math.floor(availableHeight / (ReaderTypography.lineBox(this.textSize,this.lineHeight))) - 2);
      return text.length <= charactersPerLine * lines;
    }
  }

  private loadChapter(url: string, direction: number): void {
    if (url.length === 0 || this.loading) {
      return;
    }
    if (this.trial) {
      this.openTrial(this.currentIndex + direction,0,direction < 0 ? -1 : 0);
      return;
    }
    this.navigate(url, direction, 'chapter', direction < 0 ? '正在加载上一章…' : '正在加载下一章…');
  }

  private loadSitePage(url: string, append: boolean): void {
    if (url.length === 0 || this.loading || this.visitedSitePages.has(url)) return;
    this.navigate(url, append ? 1 : -1, append ? 'append' : 'page',
      append ? '正在加载本章下一页…' : '正在加载本章上一页…');
  }

  private navigate(url: string, direction: number, kind: string, status: string): void {
    try {
      this.controller.loadUrl(url);
    } catch (_) {
      // A detached WebView should leave the current chapter and navigation intact.
      this.loading = false;
      this.statusText = '网页暂时无法打开，请稍后重试';
      UiFeedback.toast(this.getUIContext(), this.statusText);
      return;
    }
    if (kind !== 'append') this.visitedSitePages.clear();
    this.pendingDirection = direction;
    this.pendingLoadKind = kind;
    this.continuationStartPage = this.pages.length;
    this.loading = true;
    this.statusText = status;
  }

  private turnPage(target: number): void {
    if (target < 0 || target >= this.pages.length || this.fromPage >= 0) return;
    this.fromPage = this.pageIndex;
    this.pageIndex = target;
    this.rememberTrial();
    this.turnProgress = 0;
    const ticket = ++this.turnTicket;
    this.getUIContext().animateTo({
      duration:this.curl ? 260 : 280,
      curve:this.curl ? curves.cubicBezierCurve(0.25,0,0.12,1) : curves.cubicBezierCurve(0.22,0,0,1),
      onFinish:() => { if (this.turnTicket === ticket) this.fromPage = -1; }
    }, () => { this.turnProgress = 1; });
  }

  private previousPage(): void {
    if (this.fromPage >= 0) return;
    this.setControlsVisible(false);
    if (this.readMode === 0 && this.pageIndex > 0) {
      this.turnPage(this.pageIndex-1);
      return;
    }
    if (this.previousSitePageUrl.length > 0) {
      this.loadSitePage(this.previousSitePageUrl, false);
      return;
    }
    this.loadChapter(this.previousUrl, -1);
  }

  private userScrolled:boolean=false
  private nextPage(): void {
    if (this.fromPage >= 0) return;
    this.setControlsVisible(false);
    if (this.readMode === 0 && this.pageIndex + 1 < this.pages.length) {
      this.turnPage(this.pageIndex+1);
      return;
    }
    if (this.nextSitePageUrl.length > 0) {
      this.loadSitePage(this.nextSitePageUrl, true);
      return;
    }
    this.loadChapter(this.nextUrl, 1);
  }

  private setReadMode(mode: number): void {
    this.readMode = mode === 0 ? 0 : 1;
    if (this.readMode === 0) {
      this.rebuildPages();
    }
  }

  private slideOffset(prior: boolean): number {
    if (this.curl || this.fromPage < 0) return 0;
    const width = this.pageIndex > this.fromPage ? this.viewportWidth : -this.viewportWidth;
    return width * (prior ? -this.turnProgress : 1-this.turnProgress);
  }

  @Builder
  private pageFrame(prior: boolean) {
    Column() {
      if ((prior ? this.fromPage : this.pageIndex) === 0) {
        Text(this.chapterTitle).fontSize(this.textSize + 3).fontWeight(FontWeight.Bold)
          .fontColor(this.readerTextColor()).textAlign(TextAlign.Center).width('100%').margin({bottom:44})
      }
      ReaderPageText({
        glyphs:this.pages[prior ? this.fromPage : this.pageIndex] ?? this.content,ink:this.readerTextColor(),
        face:this.fontName(),fontPoints:this.textSize,line:ReaderTypography.lineBox(this.textSize,this.lineHeight),gap:this.gap
      })
    }.width('100%').height('100%').justifyContent(FlexAlign.Start)
      .padding({left:this.horizontalPadding(),right:this.horizontalPadding(),top:this.readerSafeTop(),bottom:46})
      .backgroundColor(this.readerBackground())
      .translate({x:this.slideOffset(prior)})
      .opacity(prior ? 1 - this.turnProgress*(this.curl ? 0.82 : 0.65) :
        this.curl ? this.turnProgress : 0.58+this.turnProgress*0.42)
      .scale({x:!this.curl ? 1 : prior ? 1-0.08*this.turnProgress : 0.96+0.04*this.turnProgress, y:1})
      .rotate({x:0,y:1,z:0,centerX:this.pageIndex > this.fromPage ? '0%' : '100%',centerY:'50%',perspective:1200,
        angle:!this.curl || this.fromPage < 0 ? 0 : (this.pageIndex > this.fromPage ? -1 : 1) *
          (prior ? 10*this.turnProgress : -8*(1-this.turnProgress))})
      .accessibilityLevel(prior ? 'no-hide-descendants' : 'auto')
      .hitTestBehavior(prior ? HitTestMode.None : HitTestMode.Default)
  }

  @Builder
  private ReaderBody() {
    if (this.loading && this.content.length === 0) {
      Column({ space: 18 }) {
        LoadingProgress()
          .width(42)
          .height(42)
          .color(this.accent())
        Text(this.statusText)
          .fontSize(14)
          .fontColor(this.secondaryTextColor())
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else if (this.content.length === 0) {
      Column({ space: 16 }) {
        Text('未能进入阅读模式')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.readerTextColor())
        Text(this.statusText)
          .fontSize(14)
          .fontColor(this.secondaryTextColor())
          .textAlign(TextAlign.Center)
          .padding({ left: 28, right: 28 })
        if (this.trial) {
          Button('重新读取').backgroundColor(this.accent()).onClick(() => this.openTrial(this.currentIndex))
          Button('查看目录').onClick(() => { this.catalog = true; })
        }
        Button(this.trialActive ? '返回搜索' : '返回浏览器')
          .fontColor($r('app.color.ui_text_on_accent'))
          .backgroundColor(this.accent())
          .onClick((): void => this.getUIContext().getRouter().back())
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else if (this.readMode === 1) {
      Scroll(this.scrollView) {
        Column() {
          Text(this.chapterTitle)
            .fontSize(this.textSize + 3)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.readerTextColor())
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: this.readerSafeTop(), bottom: 44 })
          ForEach(this.content.split(/\n+/).filter((value: string): boolean => value.trim().length > 0),
            (paragraph: string, index: number) => {
              Text(ReaderTypography.prefix(this.indent) + paragraph.trim()).fontFamily(this.fontName())
                .fontSize(this.textSize)
                .fontColor(this.readerTextColor())
                .lineHeight(ReaderTypography.lineBox(this.textSize,this.lineHeight))
                .width('100%')
                .margin({ bottom: this.gap })
                .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE)
                .copyOption(CopyOptions.LocalDevice)
            }, (paragraph: string, index: number): string => `${index}_${paragraph.length}`)
          Row() {
            Button(this.previousSitePageUrl.length > 0 ? '上一页' :
              (this.previousUrl.length > 0 ? '上一章' : '没有上一章'))
              .enabled((this.previousSitePageUrl.length > 0 || this.previousUrl.length > 0) && !this.loading)
              .fontColor(this.readerTextColor())
              .backgroundColor(Color.Transparent)
              .onClick((): void => this.previousPage())
            Blank()
            Button(this.nextSitePageUrl.length > 0 ? '下一页' :
              (this.nextUrl.length > 0 ? '下一章' : '已读到当前末尾'))
              .enabled((this.nextSitePageUrl.length > 0 || this.nextUrl.length > 0) && !this.loading)
              .fontColor(this.readerTextColor())
              .backgroundColor(Color.Transparent)
              .onClick((): void => this.nextPage())
          }
          .width('100%')
          .margin({ top: 22, bottom: 38 })
        }
        .width('100%')
        .padding({ left: this.horizontalPadding(), right: this.horizontalPadding() })
        .onAreaChange((_,area): void => { this.bodyHeight = Number(area.height); })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .onDidScroll((x:number,y:number): void => {
        if (y > 0 && !this.restoring) this.userScrolled = true;
        this.scrolled = Math.max(0,this.scrollView.currentOffset().yOffset);
        if (!this.settingsVisible && !this.catalog) this.setControlsVisible(false);
      })
      .onScrollStop(() => this.rememberTrial())
      .onReachEnd(()=>{ if(!this.restoring && this.userScrolled && !this.loading){this.userScrolled=false;this.nextPage()} })
      .onTouch((event: TouchEvent): void => this.handleReaderTouch(event))
    } else {
      Stack({alignContent: Alignment.TopStart}) {
        this.pageFrame(false)
        if (this.fromPage >= 0) { this.pageFrame(true) }
      }.width('100%').height('100%').clip(true)
      .onTouch((event: TouchEvent): void => this.handleReaderTouch(event))
    }
  }

  @Builder
  private SettingsPanel() {
    if (this.settingsVisible) {
      Column().width('100%').height('100%').onClick(() => this.closeSettings())
      ReaderSettingsSheet({
        mode:this.readMode, fontPoints:this.textSize, line:this.lineHeight, font:this.fontFace,
        theme:this.themeMode, curl:this.curl, spacing:this.gap, indent:this.indent, marginValue:this.pageMargin, online:true,
        change:(key:string,value:number): void => this.changeStyle(key,value),
        done:(): void => this.closeSettings()
      }).width('100%').height(Math.min(520,this.viewportHeight * 0.72)).position({left:0,bottom:0})
        .transition(TransitionEffect.translate({y:32}).combine(TransitionEffect.OPACITY)
          .animation({duration:190,curve:Curve.EaseOut}))
    }
  }

  @Builder
  private ReaderTopControls() {
    ReaderTopBar({title:this.chapterTitle || this.bookTitle,top:this.topPadding(),
      backLabel:'返回浏览器',back:():void => this.getUIContext().getRouter().back()})
      .width('100%').position({x:0,y:0}).opacity(this.controlsProgress)
      .translate({y:(this.controlsProgress-1)*20})
      .accessibilityLevel(this.controlsVisible ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.controlsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  @Builder
  private ReaderBottomControls() {
    ReaderTray({
      online:true, trial:this.trialActive, compact:this.viewportHeight < 460,
      progress:this.progress(), pageLabel:this.readMode === 0 ? (this.pageIndex+1)+'/'+this.pages.length : '',
      previous:(this.readMode === 0 && this.pageIndex > 0) || this.previousSitePageUrl ? '上一页' : '上一章',
      next:(this.readMode === 0 && this.pageIndex+1 < this.pages.length) || this.nextSitePageUrl ? '下一页' : '下一章',
      canPrevious:!this.loading && ((this.readMode === 0 && this.pageIndex > 0) || !!this.previousSitePageUrl || !!this.previousUrl),
      canNext:!this.loading && ((this.readMode === 0 && this.pageIndex+1 < this.pages.length) || !!this.nextSitePageUrl || !!this.nextUrl),
      turn:(direction:number):void => { if (direction > 0) this.nextPage(); else this.previousPage(); },
      action:(index:number):void => {
        if (index === 1) this.getUIContext().getRouter().back();
        if (index === 3) this.openSettings();
        if (index === 0) { this.setControlsVisible(false); this.catalog = true; }
      }
    }).width('100%').padding({left:10,right:10}).position({left:0,bottom:this.viewportHeight < 460 ? 16 : 32})
      .opacity(this.settingsVisible ? 0 : this.controlsProgress)
      .translate({y:(1-this.controlsProgress)*24})
      .accessibilityLevel(this.controlsVisible && !this.settingsVisible ? 'auto' : 'no-hide-descendants')
      .hitTestBehavior(this.controlsVisible && !this.settingsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  @Builder
  private chapterList() {
    Row() {
      Column({space:12}) {
        Text(this.bookTitle).fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
        Text('目录').fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.accent()).height(56).width('100%')
          .textAlign(TextAlign.Center).backgroundColor($r('app.color.ui_surface')).borderRadius(18)
        if (this.trialActive && this.trial) {
          List({ initialIndex: Math.max(0,this.currentIndex - 3), space: 4 }) {
            LazyForEach(this.trial, (item: ChapterReference, i: number) => {
              ListItem() {
                Text(item.title).fontSize(16).padding(12).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
                  .width('100%').constraintSize({minHeight:48}).borderRadius(14)
                  .fontColor(i === this.currentIndex ? this.accent() : $r('app.color.ui_text_primary'))
                  .backgroundColor(i === this.currentIndex ? InkTheme.soft(this.tint) : Color.Transparent)
                  .onClick(() => {
                    this.catalog = false;
                    if (i !== this.currentIndex || !this.content) this.openTrial(i);
                  })
              }
            }, (_item: ChapterReference,i: number): string => String(i))
          }.layoutWeight(1).width('100%')
        } else {
        Scroll() {
          Column({space:4}) {
            if (this.previousSitePageUrl || this.previousUrl) {
              Text(this.previousSitePageUrl ? '上一页' : '上一章').height(48).width('100%').padding({left:12})
                .fontColor($r('app.color.ui_text_primary')).onClick(() => {
                  this.catalog = false;
                  if (this.previousSitePageUrl) this.loadSitePage(this.previousSitePageUrl,false);
                  else this.loadChapter(this.previousUrl,-1);
                })
            }
            Text(this.chapterTitle || this.sourceName).padding(12).width('100%').fontWeight(FontWeight.Bold)
              .fontColor(this.accent()).backgroundColor(InkTheme.soft(this.tint)).borderRadius(14)
              .onClick(() => { this.catalog = false; })
            if (this.nextSitePageUrl || this.nextUrl) {
              Text(this.nextSitePageUrl ? '下一页' : '下一章').height(48).width('100%').padding({left:12})
                .fontColor($r('app.color.ui_text_primary')).onClick(() => {
                  this.catalog = false;
                  if (this.nextSitePageUrl) this.loadSitePage(this.nextSitePageUrl,true);
                  else this.loadChapter(this.nextUrl,1);
                })
            }
          }.width('100%')
        }.layoutWeight(1).width('100%').align(Alignment.Top)
        }
      }.height('100%').width(Math.min(330,this.viewportWidth * 0.88))
        .padding({left:22,right:22,top:this.topPadding(),bottom:18}).backgroundColor($r('app.color.ui_page_background'))
      Blank().height('100%').layoutWeight(1).backgroundColor('#66000000').onClick(() => { this.catalog = false; })
    }.width('100%').height('100%')
      .transition(TransitionEffect.move(TransitionEdge.START).animation({duration:260,curve:Curve.EaseOut}))
  }

  private turnKey(event: KeyEvent): boolean {
    if (!this.volume || this.loading || this.catalog || this.settingsVisible ||
      (event.keyCode !== KeyCode.KEYCODE_VOLUME_DOWN && event.keyCode !== KeyCode.KEYCODE_VOLUME_UP)) return false;
    if (event.type !== KeyType.Down) return true;
    const next = event.keyCode === KeyCode.KEYCODE_VOLUME_DOWN;
    if (this.readMode === 1 && (next ? !this.scrollView.isAtEnd() : this.scrolled > 1)) {
      this.scrollView.scrollPage({next:next,animation:true});
    } else if (next) this.nextPage();
    else this.previousPage();
    return true;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.ReaderBody()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.readerBackground())
      .onAreaChange((oldArea: Area, area: Area): void => {
        const width = Number(area.width);
        const height = Number(area.height);
        if (width > 0 && height > 0 && (Math.abs(width - this.viewportWidth) > 1 ||
          Math.abs(height - this.viewportHeight) > 1)) {
          this.viewportWidth = width;
          this.viewportHeight = height;
          if (this.readMode === 0) this.rebuildPages();
        }
      })

      if (!this.trialActive) {
      Web({ src: this.webSrc, controller: this.controller })
        .width(1)
        .height(1)
        .opacity(0.01)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .mixedMode(MixedMode.Compatible)
        .onControllerAttached((): void => {
          try {
            this.controller.setCustomUserAgent('Mozilla/5.0 (Linux; HarmonyOS; Mobile) AppleWebKit/537.36 Chrome/114.0 Mobile Safari/537.36 NovelReader/OnlineReader');
          } catch (_) { /* Use the system agent if the web component is being detached. */ }
        })
        .onPageBegin((event: OnPageBeginEvent): void => {
          this.currentUrl = event.url;
          this.loading = true;
        })
        .onPageEnd((event: OnPageEndEvent): void => {
          this.currentUrl = event.url;
          this.scheduleExtraction(event.url);
        })

      }
      if (this.content.length > 0) {
        ReaderStatus({positionText:this.chapterTitle + '   ·   ' + (this.readMode === 0 ?
          (this.pageIndex + 1) + ' / ' + this.pages.length : Math.round(this.progress()) + '%'),ink:this.readerTextColor()})
      }
      this.ReaderTopControls()
      this.ReaderBottomControls()

      this.SettingsPanel()
      if (this.catalog) { this.chapterList() }
    }
    .width('100%')
    .height('100%')
    .focusable(true).defaultFocus(true).onKeyEvent((event: KeyEvent): boolean => this.turnKey(event))
    .backgroundColor(this.readerBackground())

  }
}
