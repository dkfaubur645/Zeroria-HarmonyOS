import { ComicWork, ComicList, ComicQuery, ComicTag, ComicIssue, ComicSheet } from './Comics';
import { ComicTransport } from './ComicTransport';

type Labels = Record<string,string>;
interface DexInfo {
  title: Labels;
  altTitles: Labels[];
  originalLanguage: string;
  status: string;
  year: number;
  description: Labels;
  availableTranslatedLanguages: string[];
  contentRating: string;
  tags: DexTag[];
}
interface DexTagInfo { name: Labels; }
interface DexTag { id: string; attributes: DexTagInfo; }
interface DexTags { data: DexTag[]; }
interface DexNames { name: string; fileName: string; }
interface DexRelation { type: string; attributes?: DexNames; }
interface DexEntry { id: string; attributes: DexInfo; relationships: DexRelation[]; }
interface DexResult { total: number; data: DexEntry[]; }
interface DexDetail { data: DexEntry; }
interface DexChapter {
  title: string;
  volume: string;
  chapter: string;
  translatedLanguage: string;
  publishedAt: string;
  pages: number;
  isUnavailable: boolean;
  externalUrl: string;
}
interface DexRow { id: string; attributes: DexChapter; relationships: DexRelation[]; }
interface DexFeed { total: number; data: DexRow[]; }
interface DexImageList { hash: string; data: string[]; dataSaver: string[]; }
interface DexPages { baseUrl: string; chapter: DexImageList; }

const API = 'https://api.mangadex.org';
const INCLUDE = 'includes%5B%5D=cover_art&includes%5B%5D=author&includes%5B%5D=artist';

export class MangaDex {
  private api: ComicTransport;
  constructor(api: ComicTransport) { this.api = api; }

  private static pick(labels: Labels[],preferred: string[],fallback: boolean = false): string {
    for (const lang of preferred) for (const names of labels) {
      if (names && typeof names[lang] === 'string' && names[lang].trim()) return names[lang].trim();
    }
    if (fallback) for (const row of labels) {
      if (row) for (const key of Object.keys(row)) if (typeof row[key] === 'string' && row[key].trim()) return row[key].trim();
    }
    return '';
  }

  private static tag(row: DexTag): ComicTag {
    const title = MangaDex.pick([row.attributes.name],['zh','zh-hk','en'],true);
    const translated: Record<string,string> = { 'Adventure':'冒险','Action':'动作','Comedy':'喜剧','Drama':'剧情',
      'Fantasy':'奇幻','Romance':'恋爱','Slice of Life':'日常','School Life':'校园','Sports':'运动','Mystery':'推理',
      'Historical':'历史','Sci-Fi':'科幻','Animals':'动物','Magic':'魔法','Cooking':'美食','Music':'音乐',
      'Completed':'已完结','One-Shot':'短篇','Supernatural':'超自然','Time Travel':'穿越','Full Color':'全彩' };
    return new ComicTag(ComicTransport.id(row.id,'mangadex'),translated[title] || title);
  }

  private static work(row: DexEntry): ComicWork {
    const a = row?.attributes;
    if (!a || a.contentRating !== 'safe') throw new Error('只支持全年龄公开漫画');
    const work = new ComicWork('mangadex',ComicTransport.id(row.id,'mangadex'));
    const names: Labels[] = [a.title].concat(a.altTitles || []);
    const cn = MangaDex.pick(names,['zh','zh-hk','zh-tw']);
    const summary = MangaDex.pick([a.description],['zh','zh-hk','zh-tw']);
    work.original = MangaDex.pick(names,[a.originalLanguage,'ja','en'],true);
    work.title = cn || work.original || '未命名漫画';
    work.chineseTitle = !!cn;
    work.aliases = [];
    for (const group of names) {
      if (!group) continue;
      for (const key of Object.keys(group)) {
        if (typeof group[key] === 'string' && group[key] && !work.aliases.includes(group[key])) work.aliases.push(group[key]);
      }
    }
    work.chineseSummary = !!summary;
    work.caption = MangaDex.pick([a.description],[a.originalLanguage,'en','ja'],true);
    work.description = (summary || work.caption).replace(/\s+/g,' ').slice(0,6000);
    const states: Record<string,string> = { 'completed':'已完结','ongoing':'连载中','hiatus':'休刊中','cancelled':'已停更' };
    work.state = states[a.status] || '';
    work.year = a.year ? String(a.year) : '';
    work.languages = (a.availableTranslatedLanguages || []).filter((v: string): boolean => !!v && /^[a-z-]{2,7}$/.test(v));
    work.tags = (a.tags || []).map((r: DexTag): ComicTag => MangaDex.tag(r));
    for (const rel of row.relationships || []) {
      const label = rel.attributes?.name;
      if (label && ['author','artist'].includes(rel.type) && !work.authors.includes(label)) work.authors.push(label);
      const file = rel.attributes?.fileName;
      if (rel.type === 'cover_art' && file && /^[a-z0-9_-]+\.(png|jpe?g|webp)$/i.test(file)) {
        work.cover = 'https://uploads.mangadex.org/covers/' + work.id + '/' + file + '.256.jpg';
      }
    }
    work.link = 'https://mangadex.org/title/' + work.id;
    return work;
  }

  async tags(): Promise<ComicTag[]> {
    const reply = JSON.parse(await this.api.json(API + '/manga/tag')) as DexTags;
    return reply.data.map((row: DexTag): ComicTag => MangaDex.tag(row));
  }

  async search(q: ComicQuery): Promise<ComicList> {
    const start = q.page * 20;
    if (!Number.isSafeInteger(start) || start < 0 || start > 9980) throw new Error('已到目录末尾');
    const params: string[] = ['limit=20','offset=' + start,'contentRating%5B%5D=safe',INCLUDE];
    if (q.term) params.push('title=' + encodeURIComponent(q.term.trim().slice(0,160)));
    if (['rating','latestUploadedChapter','followedCount'].includes(q.sort)) params.push('order%5B' + q.sort + '%5D=desc');
    // Match Android's Chinese recommendation feed without narrowing keyword searches.
    const chinese = q.lang === 'zh-all' || (!q.lang && !q.term.trim());
    const language = q.lang === 'any' ? '' : chinese ? 'zh' : q.lang;
    if (language) params.push('availableTranslatedLanguage%5B%5D=' + encodeURIComponent(language));
    if (chinese) params.push('availableTranslatedLanguage%5B%5D=zh-hk');
    if (q.tag) params.push('includedTags%5B%5D=' + ComicTransport.id(q.tag,'mangadex'));
    if (q.status) params.push('status%5B%5D=' + encodeURIComponent(q.status));
    if (q.original === 'other') {
      for (const code of ['ja','ko','zh']) params.push('excludedOriginalLanguage%5B%5D=' + code);
    } else if (q.original) params.push('originalLanguage%5B%5D=' + encodeURIComponent(q.original));
    const reply = JSON.parse(await this.api.json(API + '/manga?' + params.join('&'))) as DexResult;
    if (!Array.isArray(reply.data)) throw new Error('漫画搜索接口已变化');
    const list = new ComicList();
    let errors = 0;
    for (const row of reply.data) {
      if (row.attributes?.contentRating !== 'safe') continue;
      const work = MangaDex.work(row);
      if (q.readable) {
        try {
          if (!(await this.directory(work.id,language || 'zh',true)).length) continue;
        } catch (e) { if (e.message === '已取消') throw new Error('已取消'); errors++; continue; }
      }
      list.items.push(work);
    }
    if (errors) list.failures.push(new ComicTag('mangadex',errors + ' 本目录暂时无法确认'));
    list.more = reply.data.length > 0 && start + reply.data.length < Math.min(10000,reply.total);
    return list;
  }

  async detail(id: string): Promise<ComicWork> {
    const reply = JSON.parse(await this.api.json(API + '/manga/' + ComicTransport.id(id,'mangadex') + '?' + INCLUDE)) as DexDetail;
    if (reply.data?.id !== id) throw new Error('返回的作品编号不匹配');
    return MangaDex.work(reply.data);
  }

  async directory(id: string,language: string,first: boolean = false): Promise<ComicIssue[]> {
    const allowed = language.startsWith('zh') ? ['zh','zh-hk'] : [language || 'en'];
    const args = allowed.map((v: string): string => 'translatedLanguage%5B%5D=' + encodeURIComponent(v)).join('&');
    const base = API + '/manga/' + ComicTransport.id(id,'mangadex') + '/feed?limit=100&order%5Bvolume%5D=asc' +
      '&order%5Bchapter%5D=asc&' + args + '&includes%5B%5D=scanlation_group&includeFutureUpdates=false';
    const issues: ComicIssue[] = [];
    const seen = new Set<string>();
    for (let at = 0; at < 10000; at += 100) {
      const reply = JSON.parse(await this.api.json(base + '&offset=' + at)) as DexFeed;
      if (!Array.isArray(reply.data) || !Number.isSafeInteger(reply.total)) throw new Error('目录格式已变化');
      for (const row of reply.data) {
        const ch = row.attributes;
        if (!ch || !allowed.includes(ch.translatedLanguage) || ch.isUnavailable || ch.externalUrl ||
          !Number.isSafeInteger(ch.pages) || ch.pages < 1 || seen.has(row.id)) continue;
        const title = (ch.chapter ? '第 ' + ch.chapter + ' 话 ' : '') + (ch.title || '');
        const item = new ComicIssue(ComicTransport.id(row.id,'mangadex'),title.trim() || '短篇',ch.pages);
        item.number = ch.chapter || '';
        item.volume = ch.volume || '';
        item.language = ch.translatedLanguage;
        item.date = (ch.publishedAt || '').slice(0,10);
        for (const rel of row.relationships || []) {
          if (rel.type === 'scanlation_group' && rel.attributes?.name) item.group = rel.attributes.name;
        }
        issues.push(item);
        seen.add(row.id);
        if (first) return issues;
      }
      if (at + reply.data.length >= reply.total) return issues;
      if (reply.data.length < 100 || at >= 9900) throw new Error('目录不完整，已保留旧目录');
    }
    throw new Error('目录太大，无法完整加载');
  }

  async pages(chapter: string): Promise<ComicSheet[]> {
    const reply = JSON.parse(await this.api.json(API + '/at-home/server/' + ComicTransport.id(chapter,'mangadex'))) as DexPages;
    const data = reply.chapter;
    if (!data || !data.data?.length || data.data.length > 5000 || !/^[a-zA-Z0-9_-]+$/.test(data.hash)) {
      throw new Error('图片节点没有可用页面');
    }
    const link = (dir: string,file: string): string => {
      if (!/^[a-z0-9_-][a-z0-9_.-]+$/i.test(file)) throw new Error('图片名称无效');
      return ComicTransport.publicPicture('mangadex',reply.baseUrl + '/' + dir + '/' + data.hash + '/' + file);
    };
    return data.data.map((file: string,i: number): ComicSheet => new ComicSheet(link('data',file),
      data.dataSaver?.length === data.data.length ? link('data-saver',data.dataSaver[i]) : ''));
  }
}
