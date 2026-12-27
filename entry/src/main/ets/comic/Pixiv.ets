import { ComicList, ComicQuery, ComicSheet, ComicTag, ComicWork } from './Comics';
import { ComicTransport } from './ComicTransport';
import { SimpleHtml } from '../data/SimpleHtml';

interface PixText { workTitle: string; workCaption: string; }
interface PixName { zh: string; zh_tw: string; en: string; }
interface PixLabel { tag: string; translation: PixName; }
interface PixTags { tags: PixLabel[]; }
interface PixFlags { sexual: number; grotesque: boolean; }
interface PixUrls { small: string; regular: string; original: string; thumb_mini: string; }
interface PixLink { id: string; }
interface PixNav { seriesId: string; title: string; prev: PixLink; next: PixLink; }
interface PixItem {
  id: string;
  title: string;
  description: string;
  illustId: string;
  illustType: number;
  xRestrict: number;
  restrict: number;
  visibilityScope: number;
  isMasked: boolean;
  isUnlisted: boolean;
  isLoginOnly: boolean;
  illust_type: number | string;
  illust_id: number;
  illust_page_count: number | string;
  illust_content_type: PixFlags;
  is_masked: boolean;
  rank: number;
  view_count: number;
  viewCount: number;
  userName: string;
  userId: string;
  user_name: string;
  user_id: number;
  url: string;
  urls: PixUrls;
  createDate: string;
  pageCount: number;
  titleCaptionTranslation: PixText;
  tags: string[] | PixTags;
  seriesNavData: PixNav;
}
interface PixResults { data: PixItem[]; lastPage: number; }
interface PixSeriesWork { workId: string; order: number; }
interface PixSeries { series: PixSeriesWork[]; }
interface PixSeriesTitle { title: string; total: number; }
interface PixThumbnail { illust: PixItem[]; }
interface PixResponse {
  manga: PixResults;
  illust: PixResults;
  illusts: PixItem[];
  relatedTags: string[];
  tagTranslation: Record<string,PixName>;
  thumbnails: PixThumbnail;
  illustSeries: PixSeriesTitle[];
  page: PixSeries;
}
interface PixEnvelope { error: boolean; body: PixResponse; }
interface PixCharts { contents: PixItem[]; next: number; }
interface PixDetail { body: PixItem; }
interface PixSheet { urls: PixUrls; width: number; height: number; }
interface PixImages { body: PixSheet[]; }
interface PixArtist { illusts: Record<string,PixItem>; manga: Record<string,PixItem>; works: Record<string,PixItem>; }
interface PixArtistPage { body: PixArtist; }
interface PixSuggestion { thumbnails: PixItem[]; }
interface PixSuggestReply { body: PixSuggestion; }

const ROOT = 'https://www.pixiv.net/';
const API = ROOT + 'ajax/';

export class Pixiv {
  private api: ComicTransport;
  constructor(api: ComicTransport) { this.api = api; }

  static id(value: string, artist: boolean = false): string {
    const raw = value.trim();
    if (/^[1-9]\d{0,14}$/.test(raw)) return raw;
    if (!raw.startsWith(ROOT)) return '';
    const match = /^https:\/\/www\.pixiv\.net\/(?:[a-z]{2}(?:-[a-z]{2})?\/)?(users|artworks)\/([1-9]\d{0,14})\/?(?:[?#].*)?$/.exec(raw);
    return match && match[1] === (artist ? 'users' : 'artworks') ? match[2] : '';
  }

  private static text(raw: string): string {
    return SimpleHtml.cleanText(SimpleHtml.decodeEntities((raw || '').slice(0,18000).replace(/<[^>]*>/g,' '))).slice(0,5000);
  }

  private static chinese(raw: string): string {
    const v = Pixiv.text(raw);
    return /[\u3400-\u9fff]/.test(v) && !/[\u3040-\u30ff]/.test(v) ? v : '';
  }

  private static label(t: PixName): string {
    return t ? Pixiv.chinese(t.zh) || Pixiv.chinese(t.zh_tw) || Pixiv.chinese(t.en) : '';
  }

  private static work(row: PixItem,ranked: boolean): ComicWork | undefined {
    if (!row) return undefined;
    if (ranked) {
      const flags = row.illust_content_type;
      if (!flags || flags.sexual !== 0 || flags.grotesque || row.is_masked !== false) return undefined;
    } else if (row.xRestrict !== 0 || row.restrict !== 0 || row.visibilityScope ||
      row.isMasked || row.isUnlisted || row.isLoginOnly) return undefined;
    const type = ranked ? Number(row.illust_type) : row.illustType;
    const id = Pixiv.id(String(ranked ? row.illust_id : row.id));
    const count = ranked ? Number(row.illust_page_count) : row.pageCount;
    if (!id || ![0,1].includes(type) || !Number.isInteger(count) || count < 1 || count > 1000) return undefined;
    const work = new ComicWork('pixiv',id);
    const labels = row.tags;
    if (Array.isArray(labels)) {
      for (const t of labels) if (typeof t === 'string') work.tags.push(new ComicTag(t,t));
    } else if (labels && Array.isArray(labels.tags)) {
      for (const tag of labels.tags) if (tag.tag) work.tags.push(new ComicTag(tag.tag,Pixiv.label(tag.translation) || tag.tag));
    }
    if (work.tags.some((tag: ComicTag): boolean => /^R[-－]?18/i.test(tag.id))) return undefined;
    work.tags = work.tags.slice(0,24);
    work.type = type === 1 ? 'manga' : 'illustration';
    work.state = type === 1 ? '漫画' : '插画';
    work.count = count;
    work.original = Pixiv.text(row.title) || '作品 ' + id;
    work.caption = Pixiv.text(row.description);
    const title = Pixiv.chinese(row.titleCaptionTranslation?.workTitle || '');
    const caption = Pixiv.chinese(row.titleCaptionTranslation?.workCaption || '');
    work.chineseTitle = !!title;
    work.chineseSummary = !!caption;
    work.title = title || work.original;
    work.description = caption || work.caption;
    const artist = ranked ? row.user_name : row.userName;
    work.authors = artist ? [artist] : [];
    work.creator = Pixiv.id(String(ranked ? row.user_id : row.userId));
    work.link = ROOT + 'artworks/' + id;
    work.year = (row.createDate || '').slice(0,10);
    work.views = Number(ranked ? row.view_count || 0 : row.viewCount || 0);
    work.rank = row.rank || 0;
    const nav = row.seriesNavData;
    if (nav && Pixiv.id(String(nav.seriesId))) {
      work.series = String(nav.seriesId);
      work.seriesTitle = nav.title || '系列目录';
      work.next = Pixiv.id(String(nav.next?.id));
      work.previous = Pixiv.id(String(nav.prev?.id));
    }
    try { work.cover = ComicTransport.publicPicture('pixiv',row.url || row.urls?.small || row.urls?.regular); }
    catch (_) { return undefined; }
    return work;
  }

  private static list(rows: PixItem[],ranked: boolean = false): ComicList {
    const result = new ComicList();
    if (!Array.isArray(rows)) throw new Error('当前分类暂不可用，请稍后重试');
    const seen = new Set<string>();
    for (const entry of rows) {
      const work = Pixiv.work(entry,ranked);
      if (work && !seen.has(work.id)) {
        seen.add(work.id);
        result.items.push(work);
      }
    }
    return result;
  }

  private async read(path: string,query: string = ''): Promise<string> {
    const value = await this.api.json(API + path + '?lang=zh' + query);
    const response = JSON.parse(value) as PixEnvelope;
    if (response.error || !response.body) throw new Error('该内容可能需要登录或原站验证');
    return value;
  }

  async detail(id: string): Promise<ComicWork> {
    const value = await this.read('illust/' + ComicTransport.id(id,'pixiv'));
    const item = Pixiv.work((JSON.parse(value) as PixDetail).body,false);
    if (!item || item.id !== id) throw new Error('仅支持公开的全年龄漫画和静态插画');
    return item;
  }

  async pages(id: string): Promise<ComicSheet[]> {
    const work = await this.detail(id);
    const result = JSON.parse(await this.read('illust/' + id + '/pages')) as PixImages;
    if (!Array.isArray(result.body) || result.body.length !== work.count) throw new Error('作品页数已改变，请刷新详情');
    return result.body.map((row: PixSheet): ComicSheet => {
      const urls = row.urls;
      const page = ComicTransport.publicPicture('pixiv',urls.regular || urls.original);
      return new ComicSheet(page,urls.small ? ComicTransport.publicPicture('pixiv',urls.small) : '',
        urls.original ? ComicTransport.publicPicture('pixiv',urls.original) : '',row.width,row.height);
    });
  }

  async search(q: ComicQuery): Promise<ComicList> {
    const page = q.page + 1;
    if (!Number.isSafeInteger(page) || page < 1 || page > 500) throw new Error('已到列表末尾');
    if (q.kind === 'related') {
      const data = JSON.parse(await this.read('illust/' + ComicTransport.id(q.target,'pixiv') + '/recommend/init','&limit=18')) as PixEnvelope;
      const related = Pixiv.list(data.body.illusts || []);
      related.title = '相似作品';
      return related;
    }
    if (q.kind === 'series') {
      const data = JSON.parse(await this.read('series/' + ComicTransport.id(q.target,'pixiv'),'&p=' + page)) as PixEnvelope;
      const order = new Map<string,number>();
      for (const row of data.body.page.series) order.set(String(row.workId),row.order);
      const list = Pixiv.list(data.body.thumbnails.illust);
      list.items = list.items.filter((w: ComicWork): boolean => order.has(w.id));
      for (const work of list.items) work.rank = order.get(work.id) ?? 0;
      list.items.sort((a: ComicWork,b: ComicWork): number => b.rank - a.rank);
      list.more = order.size > 0 && Math.min(...Array.from(order.values())) > 1;
      list.title = data.body.illustSeries?.[0]?.title || '系列目录';
      return list;
    }
    if (q.kind === 'artist' || (q.term.startsWith(ROOT) && Pixiv.id(q.term,true))) {
      return this.artist(q.target || Pixiv.id(q.term,true),q.page);
    }
    const workId = Pixiv.id(q.term);
    if (workId) {
      const item = new ComicList();
      item.items.push(await this.detail(workId));
      return item;
    }
    const type = q.art ? 'illust' : 'manga';
    let term = q.term.trim();
    if (!term && q.period === 'new') term = q.art ? 'イラスト' : '漫画';
    if (!term && q.period === 'recommend' && q.page === 0) {
      const source = (JSON.parse(await this.read('search/suggestion')) as PixSuggestReply).body;
      const popular = Pixiv.list(source.thumbnails || []);
      popular.items = popular.items.filter((w: ComicWork): boolean => w.type === (q.art ? 'illustration' : 'manga'));
      if (popular.items.length) return popular;
    }
    if (!term) {
      const mode = ['daily','weekly','monthly'].includes(q.period) ? q.period : 'weekly';
      const charts = JSON.parse(await this.api.json(ROOT + 'ranking.php?mode=' + mode + '&content=' +
        type + '&format=json&p=' + page)) as PixCharts;
      const result = Pixiv.list(charts.contents,true);
      result.more = charts.next > page;
      return result;
    }
    if (term.length > 160 || term === '.' || term === '..' || /^https?:\/\//i.test(term)) throw new Error('请使用作品编号、公开链接或关键词');
    const word = encodeURIComponent(term);
    const response = JSON.parse(await this.read('search/' + (q.art ? 'illustrations' : 'manga') + '/' + word,
      '&word=' + word + '&mode=safe&s_mode=' + (q.fullText ? 's_tc' : 's_tag') + '&type=' + type + '&p=' + page)) as PixEnvelope;
    const group = q.art ? response.body.illust : response.body.manga;
    const found = Pixiv.list(group?.data);
    found.more = group.lastPage > page && group.data.length > 0;
    found.suggestions = (response.body.relatedTags || []).filter((t: string): boolean => typeof t === 'string' &&
      !/^R[-－]?18/i.test(t)).slice(0,15);
    const dictionary = response.body.tagTranslation;
    if (dictionary) for (const work of found.items) for (const tag of work.tags) {
      tag.title = Pixiv.label(dictionary[tag.id]) || tag.title;
    }
    return found;
  }

  async artist(id: string,page: number = -1): Promise<ComicList> {
    const base = 'user/' + ComicTransport.id(id,'pixiv') + '/profile/';
    const result = JSON.parse(await this.read(base + (page < 0 ? 'top' : 'all'))) as PixArtistPage;
    let rows: PixItem[] = [];
    let more = false;
    if (page < 0) {
      for (const group of [result.body.illusts,result.body.manga]) {
        if (group) for (const key of Object.keys(group)) rows.push(group[key]);
      }
    } else {
      const empty: Record<string,PixItem> = {};
      const ids = Object.keys(result.body.illusts || empty).concat(Object.keys(result.body.manga || empty))
        .filter((value: string): boolean => !!Pixiv.id(value)).sort((a: string,b: string): number => Number(b)-Number(a));
      const keys = ids.slice(page*24,page*24+24);
      if (!keys.length) return new ComicList();
      more = ids.length > page*24+24;
      const query = '&work_category=illustManga&is_first_page=' + (page === 0 ? '1' : '0') +
        keys.map((key: string): string => '&ids%5B%5D=' + key).join('');
      const works = (JSON.parse(await this.read(base + 'illusts',query)) as PixArtistPage).body.works;
      if (works) for (const key of keys) rows.push(works[key]);
    }
    const list = Pixiv.list(rows);
    list.items = list.items.filter((w: ComicWork): boolean => w.creator === id);
    list.items.sort((a: ComicWork,b: ComicWork): number => Number(b.id) - Number(a.id));
    list.more = more;
    list.title = list.items[0]?.authors[0] || '画师作品';
    return list;
  }
}
