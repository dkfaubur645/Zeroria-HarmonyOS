import { UiFeedback } from '../data/UiFeedback';
import { InkTheme } from '../data/InkTheme'
import { InkIcon } from './InkIcon'
import { discoverySheet } from './NovelDownloads'
import { webview } from '@kit.ArkWeb'
import { BookRecord } from '../model/Models'
import { util } from '@kit.ArkTS'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { UIContext } from '@kit.ArkUI'
import { RankBook, FQ_SITE, FqPage, FqCategory, fetchChart, rankPath } from '../data/FanqieCharts'

function openPlaza(ui: UIContext): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(ui.getHostContext() as common.UIAbilityContext, { name: 'plaza' });
  } catch (_) {
    console.warn('Cannot open plaza preferences');
    return undefined;
  }
}

class Board {
  name: string = ''
  slug: string = ''
  group: string = ''
}
class Catalog {
  male: Board[] = []
  female: Board[] = []
}
class Option {
  name: string = ''
  value: string = ''
}
class Ranking {
  books: RankBook[] = []
  categories: Option[] = []
  periods: Option[] = []
  nextPath: string = ''
  time: number = 0
}

export function coverKey(title: string, author: string): string {
  return 'cover.' + title.trim().slice(0,48) + ':' + author.trim().slice(0,30)
}

@Component
export struct Jacket {
  @Prop remote: string = ''
  @Prop bid: string = ''
  @Prop title: string = ''
  @State private retry: number = 0
  build() {
    Stack() {
      Text(this.title.slice(0,1)).fontWeight(FontWeight.Bold).fontSize(21).fontColor($r('app.color.ui_text_accent'))
      if (this.remote && this.retry < 3) {
        Image(this.remote).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(()=>{ if (this.retry < 3) setTimeout(()=>this.retry++,600*(1+this.retry)) })
          .id('fq-'+this.bid+'-'+this.retry)
      }else if (this.bid.startsWith('file://')){
        Image(this.bid).width('100%').height('100%').objectFit(ImageFit.Cover)
      }else if (/^\d{1,16}$/.test(this.bid) && this.retry < 3) {
        Image('https://bookcover.yuewen.com/qdbimg/349573/' + this.bid + '/' + (this.retry === 1 ? '300' : '180'))
          .width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => { if (this.retry < 3) setTimeout(() => this.retry++, 600 * (this.retry + 1)) })
      }
    }.backgroundColor($r('app.color.ui_surface_button')).borderRadius(6).clip(true).width('100%').height('100%')
  }
}

@Component
struct RankedTitle {
  @Prop book: RankBook = new RankBook();
  @StorageLink('readerTint') private tint: number = 0;
  picked: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Row() {
        Text(String(this.book.rank).padStart(2, '0')).fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(this.book.rank <= 3 ? InkTheme.accent(this.tint) : $r('app.color.ui_text_muted'))
          .backgroundColor(this.book.rank <= 3 ? InkTheme.soft(this.tint) : Color.Transparent).borderRadius(11)
          .constraintSize({ minWidth: 34, minHeight: 34 }).textAlign(TextAlign.Center)
          .padding({ left: 3, right: 3, top: 4, bottom: 4 }).margin({ right: 8 })
        Column() {
          Jacket({ bid: this.book.id, title: this.book.title, remote: this.book.cover || '' })
        }.width(52).height(73)
        Column() {
          Text(this.book.title).fontWeight(FontWeight.Bold).fontSize(16).maxLines(2)
            .fontColor($r('app.color.ui_text_primary')).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text([this.book.author, this.book.category].filter((v: string) => !!v).join(' · '))
            .fontSize(13).fontColor($r('app.color.ui_text_muted')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 4, bottom: 3 })
          if (this.book.votes || this.book.words) {
            Text(this.book.votes || this.book.words).fontSize(13).fontWeight(FontWeight.Bold)
              .fontColor(InkTheme.accent(this.tint))
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 12 })
      }.width('100%').padding({ top: 12, bottom: 12, left: 8, right: 12 })
    }.width('100%').backgroundColor($r('app.color.ui_surface')).padding(0)
      .border({ color: $r('app.color.ui_border'), width: 0.65, radius: 18 }).borderRadius(18)
      .margin({ bottom: 9 }).onClick(() => this.picked())
  }
}

@Component
struct FeaturedTitles {
  @Prop books: RankBook[] = [];
  @Prop rotation: number = 0;
  selectBook: (book: RankBook) => void = () => {};

  private shown(): RankBook[] {
    const result: RankBook[] = [];
    for (let i = 0; i < Math.min(3, this.books.length); i++) {
      result.push(this.books[(this.rotation + i) % this.books.length]);
    }
    return result;
  }

  build() {
    Row({ space: 12 }) {
      ForEach(this.shown(), (book: RankBook) => {
        Column() {
          Column() { Jacket({ bid: book.id, title: book.title, remote: book.cover || '' }) }
            .width('100%').aspectRatio(0.725).constraintSize({ maxHeight: 226 })
          Text(book.title).fontSize(14).fontWeight(FontWeight.Bold).maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.ui_text_primary'))
            .width('100%').constraintSize({ minHeight: 40 }).margin({ top: 9, bottom: 3 })
          Text(book.author).fontSize(12).fontColor($r('app.color.ui_text_muted')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }.layoutWeight(1).onClick(() => this.selectBook(book))
          .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
            .animation({ duration: 190, curve: Curve.EaseOut }))
      }, (book: RankBook): string => book.id + '/' + book.cover)
    }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 8, bottom: 18 })
  }
}

@Component
export struct Plaza {
  @StorageLink('readerTint') private tint: number = 0
  @State private rotation: number = 0
  @State private allPicks: boolean = false
  @State private filtering: boolean = false
  @State private byCategory: boolean = false
  @State private pickerOptions: Option[] = []
  @State private viewportHeight: number = 720
  @State private compact: boolean = false

  onSearch: (title:string)=>void = ()=>{}
  @Link @Watch('levelChanged') level: number
  @Prop accent: ResourceColor = $r('sys.color.brand')
  @State private female: boolean = false
  @State private fanqie: boolean = false
  @State private catalog: Catalog = new Catalog()
  @State private board: Board = new Board()
  @State private page: Ranking = new Ranking()
  @State private picks: RankBook[] = []
  @State private featured: RankBook = new RankBook()
  @State private showing: boolean = false
  @State private message: string = ''
  @State private busy: boolean = false
  @State private picksFailed: boolean = false
  @State private category: string = ''
  @State private period: string = ''
  @State private render: boolean = false
  private controller: webview.WebviewController = new webview.WebviewController()
  private scroller: Scroller = new Scroller()
  private db?: preferences.Preferences
  private serial: number = 0
  private attached: boolean = false
  private script: string = ''
  private mobile: string = ''
  private started: boolean = false
  private beginFirstLoad(): void {
    if (this.started || !this.attached) return
    this.started = true
    if (this.level===0) this.load()
  }

  private levelChanged():void {
    this.serial++
    this.busy=false
    if (this.attached) this.scroller.scrollEdge(Edge.Top)
    if (this.level===2) {
      this.page = this.board.slug==='yuepiao' ? this.homeMonthly : new Ranking()
      this.message = ''
      this.busy = true
      this.renderBoard = true
      if (this.boardReady) this.load()
    } else if (this.level===0 && this.started) {
      this.load()
    }
  }
  private read(file: string): string {
    try {
      const raw = this.getUIContext().getHostContext()!.resourceManager.getRawFileContentSync(file);
      return util.TextDecoder.create('utf-8').decodeToString(raw);
    } catch (_) {
      throw new Error('起点榜单资源读取失败');
    }
  }
  aboutToAppear(): void {
    this.db = openPlaza(this.getUIContext());
    try {
      this.catalog = JSON.parse(this.read('QidianBoards.json')) as Catalog;
      this.script = this.read('QidianBoardScript.js');
      this.mobile = this.read('QidianCharts.js');
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '起点榜单资源读取失败，可打开原榜或切换至番茄');
    }
    try {
      if (this.db) {
        this.female = this.db.getSync('female', false) as boolean;
        this.fanqie = this.db.getSync('fanqie', false) as boolean;
      }
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '未能读取榜单偏好，使用默认设置');
    }
  }
  aboutToDisappear(): void { this.serial++; this.attached=false; this.started = false; this.renderBoard=false; this.boardReady=false }
  private host(): string { return this.female ? 'qdmm.com' : 'qidian.com' }
  private path(): string {
    let p = '/rank/' + this.board.slug + '/'
    if (this.category) p += (this.female ? 'chanId' : 'chn') + this.category + '/'
    if (this.period) p += this.board.slug === 'yuepiao' ?
      'year' + this.period.slice(0,4) + '-month' + this.period.slice(4) + '/' :
      (this.female ? 'dateType' : 'datetype') + this.period + '/'
    return p
  }
  private original(): string {
    return this.level === 0 ? 'https://m.' + this.host() + '/rank/yuepiao/' :
      'https://www.' + this.host() + (this.level === 1 ? '/rank/' : this.path())
  }
  private open(url: string): void {
    UiFeedback.push(this.getUIContext(), {url:'pages/Browser',params:{initialUrl:url}})
  }
  private channel(f: boolean): void {
    if (f === this.female) return
    this.female = f
    UiFeedback.save(this.getUIContext(), this.db, 'female', f)
    this.homeMonthly = new Ranking()
    this.picks = []
    this.rotation = 0
    this.picksFailed = false
    this.page = new Ranking()
    if (this.level === 0) this.load()
  }
  private switchSite(fq: boolean): void {
    if (this.fanqie === fq) return
    this.serial++
    this.busy = false
    this.fanqie = fq
    UiFeedback.save(this.getUIContext(), this.db, 'fanqie', fq)
    this.scroller.scrollEdge(Edge.Top)
    if (!fq && this.started) this.load()
  }
  private choose(b: Board): void {
    this.board = b
    this.period = ''
    this.category = ''
    this.level = 2
  }
  private months(): Option[] {
    const items: Option[] = []
    const now = new Date(Date.now()+28800000)
    for (let i=1;i<12;i++) {
      const d = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()-i,1))
      const m = ('0'+(d.getUTCMonth()+1)).slice(-2)
      items.push({name:d.getUTCFullYear()+'年'+m+'月',value:String(d.getUTCFullYear())+m})
    }
    return items
  }
  private async fetch(url:string, token:number, desktop:boolean, more:boolean = false):Promise<Ranking> {
    const web = desktop ? this.boardWeb : this.controller
    const empty = new Ranking()
    const monthly = !desktop && url.endsWith('/rank/yuepiao/')
    const key = 'rank.v2.' + url
    const script = desktop ? this.script : this.mobile
    // Match the document at extraction time, not the pending navigation URL.
    const guarded = '(location.origin+location.pathname.replace(/\\/$/,"")===' + JSON.stringify(url.slice(0,-1)) +
      ' && document.readyState!=="loading") ? ('+script.trim()+') : ""'
    let old = empty
    try {
      const cached = this.db?.getSync(key,'') as string;
      if (cached) {
        const ranking = JSON.parse(cached) as Ranking;
        if (ranking && Array.isArray(ranking.books)) old = ranking;
      }
    } catch (_) {
      console.warn('Cannot read cached chart, attempting refresh');
    }
    if (!script.trim()) return more ? empty : old;
    if (desktop && !more && !this.refreshing && Date.now()-old.time < 900000) return old
    try {
      if (!more || desktop || web.getUrl().split('?')[0]!==url) {
        web.loadUrl(url)
      } else {
        await web.runJavaScript('window.scrollTo(0,document.body.scrollHeight)')
      }
      for (let i=0;i<(desktop ? 45 : 27);i++) {
        await new Promise<void>((done)=>{ setTimeout(done,400) })
        if (this.serial !== token) return empty
        if (desktop && i===8 && !web.getTitle() && web.getProgress()===100) {
          web.loadUrl(url)
          continue
        }
        if (web.getUrl().split(/[?#]/)[0].replace(/\/$/,'') !== url.slice(0,-1)) continue
        let result = ''
        try {
          result = await web.runJavaScript(guarded)
        } catch (_) {
          // A navigation can invalidate the old JS context before the new one is ready.
          continue
        }
        if (token !== this.serial) return empty
        if (!result || result === 'null' || result === '""') continue
        const data = result.startsWith('"') ? JSON.parse(result) as string : result
        if (!data) continue
        const p = desktop ? JSON.parse(data) as Ranking : new Ranking()
        if (!desktop) p.books = JSON.parse(data) as RankBook[]
        if (!p.books.length || (more && !desktop && p.books.length <= this.page.books.length)) continue
        if (desktop && p.books.length<20 && web.getProgress()<100) continue
        const ids = new Set<string>()
        let ok = true
        const base = desktop && more ? this.page.books.length : 0
        for (let j=0;j<p.books.length;j++) {
          const b = p.books[j]
          if ((!desktop && monthly !== !!b.votes?.endsWith('月票')) || b.rank !== j+1+base || !b.title || !/^\d{1,16}$/.test(b.id) || ids.has(b.id)) { ok=false; break }
          ids.add(b.id)
        }
        if (!ok || token !== this.serial) continue
        p.time = Date.now()
        try {
          p.books.forEach((b:RankBook)=>{ if (b.author) this.db?.putSync(coverKey(b.title,b.author),b.id) })
          if (!more && JSON.stringify(p).length<18000) this.db?.putSync(key,JSON.stringify(p))
          this.db?.flush().catch(() => console.warn('Cannot persist cached chart'));
        } catch (_) {
          // Preference size limits must not discard a successfully parsed page.
          console.warn('Cannot store cached chart');
        }
        return p
      }
    } catch (_) {}
    if (!more && old.books.length && token === this.serial) this.message = '暂时无法刷新，显示上次结果'
    return more ? empty : old
  }
  private boardWeb: webview.WebviewController = new webview.WebviewController()
  private boardReady: boolean = false
  @State private renderBoard: boolean = false
  private homeMonthly: Ranking = new Ranking()

  private attachBoard(): void {
    // Request the desktop layout only in this Web, independently of the mobile homepage.
    try {
      const engine = this.boardWeb.getUserAgent().match(/Chrome\/[\d.]+/)
      this.boardWeb.setCustomUserAgent('Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
        (engine ? engine[0] : 'Chrome/132.0.0.0') + ' Safari/537.36')
    } catch (_) {
      console.warn('Cannot configure chart WebView, using default user agent');
    }
    setTimeout(()=>this.beginBoard(),500)
  }
  private beginBoard(): void {
    if (this.boardReady || !this.renderBoard) return
    this.boardReady = true
    if (this.level===2) this.load()
  }
  private refreshing:boolean = false
  private async load(more:boolean=false,refresh:boolean=false):Promise<void> {
    if (this.fanqie || (!this.started && this.level===0)) return
    if (this.level===1 || (this.level===2 && !this.boardReady)) return
    const token = ++this.serial
    this.message = ''
    this.refreshing = refresh
    this.busy = true
    if (!more) {
      this.scroller.scrollEdge(Edge.Top)
      if (!refresh) {
        const freshPage = new Ranking()
        if (this.level===2 && (this.period || this.category)) {
          freshPage.categories = this.page.categories
          freshPage.periods = this.page.periods
        }
        const currentMonth = this.level===2 && this.board.slug==='yuepiao' && !this.period && !this.category
        this.page = currentMonth ? this.homeMonthly : freshPage
      }
    }
    const desktop = this.level === 2
    let url = this.original()
    if (desktop && more) {
      const next = this.page.nextPath
      const prefix = this.board.slug === 'yuepiao' && this.period ? this.path().slice(0,-1)+'-' : this.path()
      if (!next.startsWith(prefix) || !/^\/rank\/[a-zA-Z0-9/-]+$/.test(next) ||
        !next.endsWith('page'+(this.page.books.length/20+1)+'/')) {
        this.message='没有更多可读排名'; this.busy=false; return
      }
      url = 'https://www.' + this.host() + next
    }
    if (!desktop && !more) {
      const picksUrl = 'https://m.'+this.host()+(this.female?'/strongrec/':'/rank/newbook/')
      let fresh = await this.fetch(picksUrl,token,false)
      if (token!==this.serial) return
      if (!fresh.books.length && !this.picks.length) {
        fresh = await this.fetch(picksUrl,token,false)
        if (token!==this.serial) return
      }
      this.picksFailed = !fresh.books.length;
      if (fresh.books.length) this.picks = fresh.books
    }
    const incoming = await this.fetch(url,token,desktop,more)
    if (token!==this.serial) return
    if (incoming.books.length > 0) {
      if (desktop && more) {
        const prior = this.page.books
        if (incoming.books.some((item:RankBook)=>prior.some((b:RankBook)=>b.id===item.id))) {
          this.message='排名已变化，请刷新'
          this.busy=false
          return
        }
        incoming.books = prior.concat(incoming.books)
      }
      if (!desktop) this.homeMonthly = incoming
      this.page = incoming
    } else if (!more && this.page.books.length) {
      this.message='暂时无法刷新，已保留当前排名'
    } else this.message=more?'暂无更多可读排名':'暂时没有读到榜单，请刷新或打开原榜'
    this.busy=false
  }

  private showBook(book: RankBook): void {
    this.featured = book;
    this.showing = true;
  }

  private navigateToSearch(value: string): void {
    this.showing = false;
    this.allPicks = false;
    this.onSearch(value);
  }

  private stamp(): string {
    const date = new Date(this.page.time);
    const channel = this.female ? '女频' : '男频';
    const label = this.level === 0 ? '当月 · ' + channel + '全站' : channel;
    if (!this.page.time) return label;
    return label + (this.level === 0 ? '   /   ' : '   ·   ') + (date.getMonth() + 1) + '月' + date.getDate() +
      '日 ' + String(date.getHours()).padStart(2,'0') + ':' + String(date.getMinutes()).padStart(2,'0') + ' 更新';
  }

  @Builder
  private grip() {
    Row().width(36).height(4).borderRadius(2).opacity(0.45)
      .backgroundColor($r('app.color.ui_text_muted')).margin({ top: 10, bottom: 4 })
  }

  @Styles
  private sheet() {
    .width('100%').constraintSize({ maxWidth: 560 }).borderRadius(26).clip(true)
    .backgroundColor($r('app.color.ui_background'))
  }

  @Builder
  private details() {
    Column() {
      Column() {
        this.grip()
        Scroll() {
          Column() {
            Row({ space: 16 }) {
              Column() {
                Jacket({ bid: this.featured.id, title: this.featured.title, remote: this.featured.cover || '' })
              }.width(95).height(133)
              Column() {
                Text(this.featured.title).fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
                Text(this.featured.author).fontSize(15).fontColor($r('app.color.ui_text_primary'))
                  .margin({ top: 8, bottom: 6 })
                Text([this.featured.category,this.featured.words].filter((v: string) => !!v).join(' · '))
                  .fontSize(13).fontColor($r('app.color.ui_text_muted'))
                Text(this.featured.votes).fontSize(14).fontColor(this.accent).fontWeight(FontWeight.Bold)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%').margin({ bottom: 22 })
            Row({ space: 8 }) {
              if (this.fanqie) {
                Button('查看目录与下载', { type: ButtonType.Normal }).layoutWeight(1).height(48).borderRadius(14)
                  .fontSize(15).fontWeight(FontWeight.Bold).backgroundColor(InkTheme.fill(this.tint))
                  .fontColor(Color.White).padding(4).onClick(() => this.navigateToSearch(FQ_SITE + '/page/' + this.featured.id))
              }
              Button('在线搜这本书', { type: ButtonType.Normal }).layoutWeight(1).height(48).borderRadius(14)
                .fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.fanqie ? this.accent : Color.White)
                .backgroundColor(this.fanqie ? InkTheme.soft(this.tint) : InkTheme.fill(this.tint))
                .padding(4).onClick(() => this.navigateToSearch(this.featured.title))
            }.width('100%')
            Row({ space: 5 }) {
              Text(this.fanqie ? '到番茄查看作品' : '到起点查看作品').fontSize(14).fontWeight(FontWeight.Bold)
                .fontColor(this.accent)
              InkIcon({ symbol: 15, side: 16, tint: this.accent })
            }.width('100%').height(48).justifyContent(FlexAlign.Center).margin({ bottom: 8 }).onClick(() => {
              this.open(this.fanqie ? FQ_SITE + '/page/' + this.featured.id : 'https://m.' + this.host() + '/book/' + this.featured.id + '/');
            })
            Text('作品简介').fontSize(20).fontWeight(FontWeight.Bold).width('100%').fontColor($r('app.color.ui_text_primary'))
            Text(this.featured.intro || '暂无简介').fontSize(16).lineHeight(27).width('100%')
              .fontColor($r('app.color.ui_text_primary')).margin({ top: 8 })
          }.width('100%').padding({ left: 20, top: 22, right: 20, bottom: 28 })
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
      }.sheet()
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  @Builder
  private popularList() {
    Column() {
      Column() {
        this.grip()
        Scroll() {
          Column() {
            Text('人气新书').fontSize(22).fontFamily('serif').fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary')).width('100%').margin({ bottom: 14 })
            ForEach(this.picks, (book: RankBook) => {
              RankedTitle({ book: book, picked: () => this.showBook(book) })
            }, (book: RankBook): string => book.id)
          }.width('100%').padding({ top: 16, left: 18, right: 18, bottom: 24 })
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
      }.sheet()
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  @Builder
  private selectionSheet() {
    Column() {
      Column() {
        this.grip()
        Scroll() {
          Column() {
            Text(this.byCategory ? '榜单分类' : '榜单周期').fontSize(21).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary')).width('100%').margin({ bottom: 12 })
            ForEach(this.pickerOptions, (item: Option) => {
              Row() {
                Text(item.name).layoutWeight(1).fontSize(14).fontWeight(FontWeight.Bold)
                  .fontColor((this.byCategory ? this.category : this.period) === item.value ?
                    this.accent : $r('app.color.ui_text_muted'))
                if ((this.byCategory ? this.category : this.period) === item.value) {
                  InkIcon({ symbol: 23, side: 18, tint: this.accent })
                }
              }.width('100%').constraintSize({ minHeight: 48 }).borderRadius(14)
                .padding({ left: 14, top: 10, right: 14, bottom: 10 })
                .backgroundColor((this.byCategory ? this.category : this.period) === item.value ?
                  InkTheme.soft(this.tint) : Color.Transparent)
                .onClick(() => {
                  this.filtering = false;
                  if ((this.byCategory ? this.category : this.period) === item.value) return;
                  if (this.byCategory) this.category = item.value;
                  else this.period = item.value;
                  this.load();
                })
            }, (item: Option): string => item.value)
          }.width('100%').padding({ top: 12, left: 16, right: 16, bottom: 22 })
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
      }.sheet()
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  private filterOptions(category: boolean): Option[] {
    const initial = new Option();
    initial.name = category ? '全部分类' : this.board.slug === 'yuepiao' ? '当月' : this.page.periods[0]?.name ?? '全部周期';
    const items = category ? this.page.categories : this.board.slug === 'yuepiao' ? this.months() : this.page.periods.slice(1);
    return [initial].concat(items.filter((item: Option): boolean => /^[0-9]{1,6}$/.test(item.value)));
  }

  private filterLabel(category: boolean): string {
    const opts = this.filterOptions(category);
    const id = category ? this.category : this.period;
    return opts.find((option: Option): boolean => option.value === id)?.name ?? opts[0].name;
  }

  @Builder
  private filter(category: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        Text(this.filterLabel(category)).fontSize(14).fontColor(this.accent).fontWeight(FontWeight.Bold)
        InkIcon({ symbol: 14, side: 16, tint: this.accent })
      }
    }.height(48).backgroundColor($r('app.color.ui_surface')).borderRadius(14)
      .onClick(() => {
        this.byCategory = category;
        this.pickerOptions = this.filterOptions(category);
        this.filtering = true;
      })
  }

  @Builder
  private channelPicker() {
    Row() {
      ForEach(['男频', '女频'], (name: string, i: number) => {
        Button(name, { type: ButtonType.Normal }).height(48).constraintSize({ minWidth: 64 })
          .layoutWeight(this.level === 1 ? 1 : 0).fontSize(this.level === 1 ? 15 : 14)
          .padding({ left: 10, right: 10 }).fontWeight(FontWeight.Bold).borderRadius(14)
          .fontColor(this.female === (i === 1) ? this.accent : $r('app.color.ui_text_muted'))
          .backgroundColor(this.female === (i === 1) ? InkTheme.soft(this.tint) : Color.Transparent)
          .accessibilitySelected(this.female === (i === 1))
          .animation({ duration: 190, curve: Curve.EaseOut }).onClick(() => this.channel(i === 1))
      })
    }.padding(4).backgroundColor($r('app.color.ui_surface')).borderRadius(18)
      .border({ color: $r('app.color.ui_border'), width: 0.65, radius: 18 })
  }

  @Builder
  private topBar() {
    if (this.level === 0) {
      Row() {
        Text('广场').fontSize(28).fontFamily('serif').fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        this.channelPicker()
      }.width('100%').padding({ left: 2, top: 2, bottom: 10 })
      Row() {
        ForEach(['起点中文网','番茄小说'], (site: string, index: number) => {
          Button(site, { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold)
            .fontColor(this.fanqie === (index === 1) ? this.accent : $r('app.color.ui_text_muted'))
            .backgroundColor(this.fanqie === (index === 1) ? InkTheme.soft(this.tint) : Color.Transparent)
            .accessibilitySelected(this.fanqie === (index === 1)).borderRadius(14).height(48).layoutWeight(1)
            .animation({ duration: 190, curve: Curve.EaseOut }).onClick(() => this.switchSite(index === 1))
        })
      }.width('100%').padding(4).backgroundColor($r('app.color.ui_surface')).borderRadius(18)
        .border({ color: $r('app.color.ui_border'), width: 0.65, radius: 18 }).margin({ bottom: 6 })
    } else {
      Row({ space: 12 }) {
        Button({ type: ButtonType.Normal }) {
          InkIcon({ symbol: 10, side: 22, tint: $r('app.color.ui_text_primary') })
        }.width(48).height(48).padding(0).borderRadius(14).backgroundColor($r('app.color.ui_surface'))
          .accessibilityText('返回').onClick(() => { this.level--; })
        Text(this.level === 1 ? '全部榜单' : this.board.name).fontSize(22).fontFamily('serif')
          .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        if (this.level === 2) {
          Text('原榜 ↗').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
            .height(48).onClick(() => this.open(this.original()))
        }
      }.width('100%').padding({ top: 24, bottom: 10 })
    }
  }

  @Builder
  private qidianPicks() {
    Row() {
      Text('人气新书  ›').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        .layoutWeight(1).height(48).onClick(() => { if (this.picks.length) this.allPicks = true; })
        .bindSheet($$this.allPicks, this.popularList(), discoverySheet(SheetSize.FIT_CONTENT))
      if (this.picks.length > 3) {
        Text('换一批').fontSize(14).fontColor(this.accent).fontWeight(FontWeight.Bold).height(48)
          .onClick(() => {
            this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut }, () => {
              this.rotation = (this.rotation + 3) % this.picks.length;
            });
          })
      }
    }.width('100%')
    if (this.picks.length) {
      FeaturedTitles({ books: this.picks, rotation: this.rotation, selectBook: (b: RankBook) => this.showBook(b) })
    } else if (!this.picksFailed) {
      Text('正在挑选人气新书…').width('100%').height(130).fontSize(14)
        .fontColor($r('app.color.ui_text_muted')).textAlign(TextAlign.Center)
    } else {
      Row() {
        Text('起点暂未返回榜单').fontSize(14).fontColor($r('app.color.ui_text_muted')).layoutWeight(1)
        Text('重试').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
          .height(48).onClick(() => this.load(false, true))
      }.width('100%')
    }
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        InkIcon({ symbol: 3, side: 19, tint: this.accent })
        Text('全部榜单').fontWeight(FontWeight.Bold).fontSize(16).fontColor(this.accent).layoutWeight(1)
        if (!this.compact) { Text('畅销 · 推荐 · 新书').fontSize(13).fontColor(this.accent) }
        InkIcon({ symbol: 20, side: 16, tint: this.accent })
      }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    }.width('100%').backgroundColor(InkTheme.soft(this.tint)).borderRadius(16)
      .constraintSize({ minHeight: 52 }).padding(0).margin({ bottom: 16 }).onClick(() => { this.level = 1; })
    Row() {
      Text('月票总榜').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
      Text('起点原榜 ↗').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
        .height(48).padding({ left: 8, right: 6 }).onClick(() => this.open(this.original()))
    }.width('100%')
  }

  build(){
    Stack(){
      if(this.render){
        Web({src:'about:blank',controller:this.controller})
          .width('100%').height('100%').opacity(0).hitTestBehavior(HitTestMode.None)
          .fileAccess(false).domStorageAccess(true)
          .onControllerAttached(()=>{this.attached=true
            setTimeout(()=>this.beginFirstLoad(),500)
          })
          .onPageEnd((event)=>{
            if (event?.url === 'about:blank') this.beginFirstLoad()
          })
      }
      if(this.renderBoard){
        Web({src:'about:blank',controller:this.boardWeb})
          .width(1200).height(900).opacity(0).hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no-hide-descendants').fileAccess(false).domStorageAccess(true)
          .onControllerAttached(()=>this.attachBoard())
          .onPageEnd((event)=>{if(event?.url==='about:blank') this.beginBoard()})
      }
      Column(){
        this.topBar()
        Scroll(this.scroller){
          Column(){
            if (this.fanqie) {
              if (this.render) {
                FanqiePanel({female:this.female,accent:this.accent,compact:this.compact,viewportHeight:this.viewportHeight,
                  selectBook:(book:RankBook)=>{this.featured=book;this.showing=true},
                  openRank:(url:string)=>this.open(url)})
              }
            } else if (this.level===1) {
              this.channelPicker()
              ForEach(['热门作品','新书排行'],(group:string)=>{
                Text(group).width('100%').fontSize(21).fontWeight(FontWeight.Bold).margin({top:22,bottom:12}).fontColor($r('app.color.ui_text_primary'))
                Flex({wrap:FlexWrap.Wrap,justifyContent:FlexAlign.SpaceBetween}){
                  ForEach((this.female?this.catalog.female:this.catalog.male).filter((b:Board)=>b.group===group),(b:Board)=>{
                    Row(){
                      Text(b.name).fontSize(15).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
                      InkIcon({symbol:20,side:15,tint:$r('app.color.ui_text_muted')})
                    }.width('48.5%').constraintSize({minHeight:54}).padding(12).borderRadius(16).margin({bottom:10})
                      .backgroundColor($r('app.color.ui_surface')).onClick(()=>this.choose(b))
                  },(b:Board)=>this.host()+b.slug)
                }
              })
              Text('起点排行榜 ↗').fontColor(this.accent).padding(15).onClick(()=>this.open(this.original()))
            } else {
              if (this.level === 0) { this.qidianPicks() }
              if (this.level === 2) {
                Row({ space: 8 }) {
                  if (this.page.categories.length) { this.filter(true) }
                  if (this.board.slug === 'yuepiao' || this.page.periods.length > 1) { this.filter(false) }
                }.width('100%').padding({ top: 6, bottom: 8 })
                  .bindSheet($$this.filtering, this.selectionSheet(), discoverySheet(SheetSize.FIT_CONTENT))
              }
              if (this.page.books.length || this.level === 2) {
                Row() {
                  Text(this.stamp()).layoutWeight(1).fontSize(12).fontColor($r('app.color.ui_text_muted'))
                  Text('刷新').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent).height(48)
                    .enabled(!this.busy).onClick(() => this.load(false, true))
                }.width('100%')
              }
              ForEach(this.page.books, (book: RankBook) => {
                RankedTitle({ book: book, picked: () => this.showBook(book) })
              }, (b: RankBook): string => b.id + ':' + b.rank + ':' + b.votes + ':' + b.words)
              if (this.message) {
                Text(this.message).padding(12).fontSize(14).fontColor($r('app.color.ui_text_muted'))
              }
              if (this.busy || (!this.page.books.length && !this.message)) {
                Text('正在读取排名…').width('100%').height(this.page.books.length ? 55 : this.level === 2 ? 80 : 130)
                  .fontSize(14).textAlign(TextAlign.Center).fontColor($r('app.color.ui_text_muted'))
              } else if (!this.page.books.length || this.level === 0 || this.page.nextPath) {
                Button(this.page.books.length ? '继续查看排名   ↓' : '重新加载', { type: ButtonType.Normal })
                  .width('100%').height(48).borderRadius(14).fontSize(15).fontWeight(FontWeight.Bold)
                  .backgroundColor(InkTheme.soft(this.tint)).fontColor(this.accent)
                  .onClick(() => this.load(this.page.books.length > 0,!this.page.books.length))
              }
            }
          }.width('100%').padding({ top: 4, bottom: 125 })
        }.width('100%').align(Alignment.Top).layoutWeight(1).scrollBar(BarState.Off)
      }.width('100%').height('100%').padding({left:18,right:18}).constraintSize({ maxWidth: 760 })
        .bindSheet($$this.showing, this.details(), discoverySheet(SheetSize.FIT_CONTENT))
        .onAreaChange((_: Area, area: Area) => {
          this.viewportHeight = Number(area.height);
          this.compact = Number(area.width) < 320 || (this.getUIContext().px2vp(this.getUIContext().fp2px(16)) / 16) > 1.25;
        })
    }.width('100%').height('100%').backgroundColor($r('app.color.ui_background')).onVisibleAreaChange([0.1],(_visible:boolean,ratio:number)=>{
      if(ratio>0.1 && !this.render){this.render=true}
    })
  }
}

@Component
struct FanqiePanel {
  @StorageLink('readerTint') private tint: number = 0
  @Prop compact: boolean = false
  @Prop viewportHeight: number = 720
  @State private rankError: boolean = false
  @Prop @Watch('reload') female: boolean = false
  @Prop accent: ResourceColor = $r('sys.color.brand')
  selectBook: (book:RankBook)=>void = ()=>{}
  openRank: (url:string)=>void = ()=>{}
  @State private fresh: boolean = false
  @State private category: FqCategory = { id:'1140',name:'东方仙侠' }
  @State private options: FqCategory[] = []
  @State private choosing: boolean = false
  @State private picks: RankBook[] = []
  @State private rotation: number = 0
  @State private chart: FqPage = new FqPage()
  @State private message: string = ''
  @State private homeError: boolean = false
  @State private loading: boolean = false
  private db?: preferences.Preferences
  private homeTicket: number = 0
  private rankTicket: number = 0
  private cache: Map<string,FqPage> = new Map<string,FqPage>()

  aboutToAppear(): void {
    this.db = openPlaza(this.getUIContext())
    this.reload()
  }
  aboutToDisappear(): void { this.homeTicket++; this.rankTicket++ }

  private cachePrefix(): string { return this.female ? 'fq.female.' : 'fq.male.' }
  private path(): string { return rankPath(this.female,this.fresh,this.category.id) }
  private reload(): void {
    this.category = this.female ? { id: '749', name: '青春甜宠' } : { id: '1140', name: '东方仙侠' };
    this.fresh = false;
    try {
      if (this.db) {
        const prefix = this.cachePrefix();
        const id = this.db.getSync(prefix + 'id', '') as string;
        const label = this.db.getSync(prefix + 'name', '') as string;
        const fresh = this.db.getSync(prefix + 'fresh', false) as boolean;
        if (label && /^[0-9]{1,9}$/.test(id)) this.category = { id: id, name: label };
        this.fresh = fresh;
      }
    } catch (_) {
      UiFeedback.toast(this.getUIContext(), '未能读取番茄榜单偏好，使用默认分类');
    }
    this.rotation = 0
    this.options = []
    this.home()
    this.rank()
  }
  private async home(force:boolean=false): Promise<void> {
    const token = ++this.homeTicket
    const key = this.cachePrefix()+'picks'
    const old = this.cache.get(key)
    this.picks = old?.books ?? []
    this.homeError = false
    if (old && !force && Date.now()-old.time<900000) return
    try {
      const page = await fetchChart(this.female,false,()=>this.homeTicket===token)
      if (token!==this.homeTicket) return
      this.picks = page.books
      if (!page.partial) this.cache.set(key,page)
    } catch (_) { if (token===this.homeTicket) this.homeError = true }
  }
  private async rank(force:boolean=false): Promise<void> {
    const token = ++this.rankTicket
    const path = this.path()
    const old = this.cache.get(path)
    this.rankError = false
    this.chart = old ?? new FqPage()
    this.message = ''
    this.loading = false
    if (old) this.options = old.categories
    if (old && !force && Date.now()-old.time<900000) return
    this.loading = true
    try {
      const page = await fetchChart(this.female,this.fresh,()=>this.rankTicket===token,this.category)
      if (token!==this.rankTicket) return
      this.chart = page
      this.options = page.categories
      if (page.partial) this.message = '部分作品暂未加载'
      else this.cache.set(path,page)
    } catch (_) {
      if (token===this.rankTicket) {
        this.rankError = true
        this.message = old ? '已保留上次结果' : '暂未获取榜单'
      }
    } finally { if (token===this.rankTicket) this.loading = false }
  }

  private switched(): void {
    this.persistCategory();
    this.rank()
  }

  private async persistCategory(): Promise<void> {
    const ui = this.getUIContext();
    try {
      if (!this.db) throw new Error('Preferences unavailable');
      const prefix = this.cachePrefix();
      this.db.putSync(prefix + 'fresh', this.fresh);
      this.db.putSync(prefix + 'id', this.category.id);
      this.db.putSync(prefix + 'name', this.category.name);
      await this.db.flush();
    } catch (_) {
      UiFeedback.toast(ui, '当前榜单分类未能保存，重启后可能恢复原值');
    }
  }

  @Builder
  private directory() {
    Column() {
      Column() {
        Row().width(36).height(4).borderRadius(2).opacity(0.45)
          .backgroundColor($r('app.color.ui_text_muted')).margin({ top: 10, bottom: 4 })
        Scroll() {
          Column() {
            Text((this.female ? '女频' : '男频') + (this.fresh ? '新书榜' : '阅读榜') + ' · 分类')
              .fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).width('100%')
            if (this.options.length) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.options, (choice: FqCategory) => {
                  Button(choice.name, { type: ButtonType.Normal })
                    .width(this.compact ? '48%' : '31.33%').constraintSize({ minHeight: 48 }).borderRadius(14)
                    .margin({ top: 10, left: '1%', right: '1%' }).padding({ left: 4, right: 4, top: 8, bottom: 8 })
                    .fontSize(14).fontWeight(FontWeight.Bold)
                    .fontColor(choice.id === this.category.id ? this.accent : $r('app.color.ui_text_primary'))
                    .backgroundColor(choice.id === this.category.id ? InkTheme.soft(this.tint) : $r('app.color.ui_surface'))
                    .onClick(() => {
                      this.choosing = false;
                      if (choice.id === this.category.id) return;
                      this.category = choice;
                      this.switched();
                    })
                }, (choice: FqCategory): string => choice.id)
              }.width('100%')
            } else {
              Text('重新读取分类').height(48).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
                .onClick(() => { this.choosing = false; this.rank(true); })
            }
            Text('查看番茄原榜  ↗').height(48).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
              .onClick(() => { this.choosing = false; this.openRank(FQ_SITE + this.path()); })
          }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 20 })
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
      }.width('100%').constraintSize({ maxWidth: 560 }).backgroundColor($r('app.color.ui_background'))
        .borderRadius(26).clip(true)
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }

  @Builder
  private boardTab(newBooks: boolean) {
    Button(newBooks ? '新书榜' : '阅读榜', { type: ButtonType.Normal })
      .height(48).layoutWeight(1).fontSize(15).fontWeight(FontWeight.Bold).borderRadius(14).padding(2)
      .fontColor(this.fresh === newBooks ? this.accent : $r('app.color.ui_text_muted'))
      .backgroundColor(this.fresh === newBooks ? InkTheme.soft(this.tint) : Color.Transparent)
      .animation({ duration: 190, curve: Curve.EaseOut })
      .onClick(() => {
        if (this.fresh === newBooks) return;
        this.fresh = newBooks;
        this.switched();
      })
  }

  build() {
    Column() {
      Row() {
        Text(this.female ? '女频精选' : '男频精选').fontSize(20).fontColor($r('app.color.ui_text_primary'))
          .fontWeight(FontWeight.Bold).height(48).layoutWeight(1)
        if (this.homeError) {
          Text('重试').fontSize(14).fontColor(this.accent).fontWeight(FontWeight.Bold).height(48)
            .onClick(() => this.home(true))
        } else if (this.picks.length > 3) {
          Text('换一批').fontSize(14).fontColor(this.accent).fontWeight(FontWeight.Bold).height(48)
            .onClick(() => {
              this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut }, () => {
                this.rotation = (this.rotation + 3) % this.picks.length;
              });
            })
        }
      }.width('100%')
      if (this.picks.length) {
        FeaturedTitles({ books: this.picks, rotation: this.rotation, selectBook: (book: RankBook) => this.selectBook(book) })
      } else {
        Text(this.homeError ? '精选暂不可用' : '正在读取精选作品…').width('100%').fontSize(14)
          .fontColor($r('app.color.ui_text_muted')).padding({ top: 12, bottom: 22 })
      }
      Row() {
        this.boardTab(false)
        this.boardTab(true)
        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            Text(this.category.name).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
            InkIcon({ symbol: 14, side: 16, tint: this.accent })
          }.width('100%').justifyContent(FlexAlign.Center)
        }.layoutWeight(1.5).constraintSize({ minHeight: 48 }).padding(2).backgroundColor(Color.Transparent)
          .borderRadius(14).onClick(() => { this.choosing = true; })
      }.width('100%').padding(4).backgroundColor($r('app.color.ui_surface'))
        .border({ width: 0.65, radius: 18, color: $r('app.color.ui_border') }).borderRadius(18)
        .bindSheet($$this.choosing, this.directory(), discoverySheet(SheetSize.FIT_CONTENT))
      Row({ space: 14 }) {
        Text(this.loading ? '正在更新…' : this.message || (this.chart.books.length ? '按在读人数排名' : '该分类暂无上榜作品'))
          .fontColor($r('app.color.ui_text_muted')).fontSize(13).layoutWeight(1)
        if (!this.loading) {
          Text(this.rankError ? '重试' : '刷新').fontColor(this.accent).fontSize(14).fontWeight(FontWeight.Bold)
            .height(48).onClick(() => this.rank(true))
        }
        Text('原榜 ↗').fontColor(this.accent).fontSize(14).fontWeight(FontWeight.Bold)
          .height(48).onClick(() => this.openRank(FQ_SITE + this.path()))
      }.width('100%').constraintSize({ minHeight: 48 })
      ForEach(this.chart.books, (book: RankBook) => {
        RankedTitle({ book: book, picked: () => this.selectBook(book) })
          .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({ y: 8 }))
            .animation({ duration: 190, curve: Curve.EaseOut }))
      }, (book: RankBook): string => this.path() + ':' + this.chart.time + ':' + book.id)
      if (!this.loading) {
        Button(this.chart.books.length ? '到番茄查看完整榜单  ↗' : '选择其他分类', { type: ButtonType.Normal })
          .fontSize(15).fontWeight(FontWeight.Bold).width('100%').height(48).borderRadius(14)
          .fontColor(this.accent).backgroundColor(InkTheme.soft(this.tint)).onClick(() => {
            if (this.chart.books.length) this.openRank(FQ_SITE + this.path());
            else this.choosing = true;
          })
      }
    }.width('100%')
  }
}

@Component
export struct CoverResolver {
  @Prop @Watch('scan') books: BookRecord[] = []
  @Link revision: number
  @State private needed:boolean=false
  private controller:webview.WebviewController=new webview.WebviewController()
  private db?:preferences.Preferences
  private busy:boolean=false
  private ready:boolean=false
  private active:boolean=false
  private attempted:Set<string>=new Set<string>()
  aboutToAppear():void{
    this.active=true
    this.db = openPlaza(this.getUIContext())
    this.scan()
  }
  aboutToDisappear():void{ this.active=false }
  private async scan():Promise<void>{
    const db = this.db;
    if(!this.active || this.busy || !db)return
    let candidate: BookRecord | undefined;
    try {
      candidate = this.books.find((b: BookRecord) => !b.coverPath && !!b.downloadKey && !!b.author &&
        b.author !== '未知作者' && !this.attempted.has(b.id) && !db.getSync(coverKey(b.title,b.author), ''));
    } catch (_) {
      console.warn('Cannot read cached covers, skipping lookup');
      return;
    }
    const book = candidate;
    if(!book)return
    if(!this.ready){this.needed=true;return}
    this.busy=true
    this.attempted.add(book.id)
    try {
      const data=this.getUIContext().getHostContext()!.resourceManager.getRawFileContentSync('QidianCoverLookup.js')
      const script=util.TextDecoder.create('utf-8').decodeToString(data)
      this.controller.loadUrl('https://m.qidian.com/search?kw='+encodeURIComponent(book.title))
      for(let i=0;i<14;i++){
        await new Promise<void>((done)=>{setTimeout(done,600)})
        if(!this.active)return
        if(!this.controller.getUrl().startsWith('https://m.qidian.com/'))continue
        const r=await this.controller.runJavaScript(script)
        if(!r || r==='null')continue
        const rows=JSON.parse(r.startsWith('"')?JSON.parse(r) as string:r) as RankBook[]
        if(!rows.length)continue
        const hit=rows.find((item:RankBook)=>item.title.trim()===book.title.trim() &&
          item.author.split('·')[0].trim()===book.author.trim() && /^\d{1,16}$/.test(item.id))
        if(hit){
          db.putSync(coverKey(book.title,book.author),hit.id)
          await db.flush();
          if (this.active) this.revision++
        }
        break
      }
    } catch(_) {
      console.warn('Cover lookup or cache update failed');
    } finally {
      this.busy=false
      if(this.active)setTimeout(()=>this.scan(),900)
    }
  }
  build(){
    if(this.needed){
      Web({src:'about:blank',controller:this.controller}).width(360).height(600)
        .fileAccess(false).opacity(0).hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        .onControllerAttached(()=>{this.ready=true;this.scan()})
    }
  }
}
