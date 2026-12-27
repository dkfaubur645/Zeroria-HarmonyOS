import { ComicWork, ComicTag } from './Comics';
import { ComicTransport } from './ComicTransport';
import { NovelPreferences, NovelReading } from '../data/NovelReading';
import { PrivateStore } from '../data/PrivateStore';

interface XkcdIssue { num: number; title: string; img: string; alt: string; year: string; }
interface BgmName { key: string; value: string; }
interface BgmRating { score: number; }
interface BgmEntry {
  id: number;
  nsfw: boolean;
  type: number;
  name: string;
  name_cn: string;
  date: string;
  summary: string;
  infobox: BgmName[];
  rating: BgmRating;
}
class BgmFilter {
  type: number[] = [1];
  tag: string[] = ['漫画'];
  nsfw: boolean = false;
}
interface BgmList { data: BgmEntry[]; }
interface Translation { translatedText: string; }

export class ComicMetadata {
  private api: ComicTransport;
  constructor(api: ComicTransport) { this.api = api; }

  async xkcd(id: string = ''): Promise<ComicWork> {
    const route = id ? ComicTransport.id(id,'xkcd') + '/' : '';
    const result = JSON.parse(await this.api.json('https://xkcd.com/' + route + 'info.0.json')) as XkcdIssue;
    const item = new ComicWork('xkcd',ComicTransport.id(String(result.num),'xkcd'));
    if (id && item.id !== id) throw new Error('期号不匹配');
    item.title = '#' + item.id + ' · ' + result.title;
    item.original = item.title;
    item.authors = ['Randall Munroe'];
    item.link = 'https://xkcd.com/' + item.id + '/';
    item.year = result.year;
    item.description = result.alt;
    // Some entries use a static preview in the JSON feed for an interactive work.
    if (!['1110','1350','1416','1608','1663','1975','2067','2198','2288','2601','2765','2916'].includes(item.id)) {
      try { item.cover = ComicTransport.publicPicture('xkcd',result.img); } catch (_) { item.cover = ''; }
    }
    item.count = item.cover ? 1 : 0;
    return item;
  }

  async bangumi(term: string): Promise<ComicWork[]> {
    const json = await this.api.json('https://api.bgm.tv/v0/search/subjects?limit=20&offset=0',
      JSON.stringify({ keyword: term.slice(0,150), filter: new BgmFilter() }));
    const results: ComicWork[] = [];
    const entries = (JSON.parse(json) as BgmList).data;
    if (!Array.isArray(entries)) throw new Error('条目资料暂不可用');
    for (const entry of entries) {
      if (entry.nsfw || entry.type !== 1 || !Number.isSafeInteger(entry.id)) continue;
      const item = new ComicWork('bangumi',String(entry.id));
      item.original = entry.name || '';
      item.chineseTitle = !!entry.name_cn;
      item.title = entry.name_cn || item.original;
      item.year = (entry.date || '').slice(0,4);
      item.score = entry.rating?.score ? String(entry.rating.score) : '';
      item.description = (entry.summary || '').slice(0,6000);
      for (const prop of entry.infobox || []) {
        if (prop.key === '作者' && typeof prop.value === 'string') item.authors.push(prop.value);
      }
      results.push(item);
    }
    return results;
  }

  private static norm(value: string): string {
    return (value || '').normalize('NFKC').toLowerCase().replace(/[^a-z0-9\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/g,'');
  }

  static match(work: ComicWork,rows: ComicWork[]): ComicWork | undefined {
    const names = [work.title,work.original].concat(work.aliases).map(ComicMetadata.norm).filter((n: string): boolean => !!n);
    const authors = work.authors.map(ComicMetadata.norm).filter((n: string): boolean => !!n);
    const good = rows.filter((candidate: ComicWork): boolean => {
      const first = ComicMetadata.norm(candidate.title);
      const second = ComicMetadata.norm(candidate.original);
      if (!names.includes(first) && !names.includes(second)) return false;
      const sameAuthor = candidate.authors.some((a: string): boolean => authors.includes(ComicMetadata.norm(a)));
      if (work.year && candidate.year && work.year !== candidate.year && !sameAuthor) return false;
      return sameAuthor || (!!work.year && candidate.year === work.year) ||
        (first !== second && names.includes(first) && names.includes(second));
    });
    return good.length === 1 ? good[0] : undefined;
  }

  async enrich(work: ComicWork): Promise<ComicWork> {
    if (work.source !== 'mangadex') return work;
    const choice = ComicMetadata.match(work,await this.bangumi(work.original || work.title));
    if (!choice) return work;
    const shown = JSON.parse(JSON.stringify(work)) as ComicWork;
    shown.score = choice.score;
    if (!work.chineseTitle && choice.chineseTitle) { shown.title = choice.title; shown.chineseTitle = true; }
    if (!work.chineseSummary && /[\u3400-\u9fff]/.test(choice.description) && !/[\u3040-\u30ff]/.test(choice.description)) {
      shown.description = choice.description;
      shown.chineseSummary = true;
    }
    return shown;
  }

  static script(text: string,style: string): string {
    if (!text || !['traditional','simplified'].includes(style)) return text;
    const prefs = new NovelPreferences();
    prefs.removeAds = false;
    prefs.conversion = style;
    try { return NovelReading.body('comic',text,prefs); } catch (_) { return text; }
  }

  static setService(raw: string): void {
    if (raw.trim()) PrivateStore.put('comic.translate',ComicTransport.root(raw));
    else PrivateStore.remove('comic.translate');
  }

  static translationText(work: ComicWork): string {
    if (work.source === 'mangadex') return work.description.slice(0,3500);
    if (work.source !== 'pixiv') throw new Error('只处理公开作品文字');
    return [work.title,work.description,work.tags.map((t: ComicTag): string => t.id).join(' ')].join('\n').slice(0,3500);
  }

  async translate(work: ComicWork,consent: boolean): Promise<string> {
    if (!consent) throw new Error('翻译需要确认');
    const input = ComicMetadata.translationText(work);
    if (!input.trim()) throw new Error('没有可翻译的文字');
    const service = PrivateStore.get('comic.translate');
    if (!service) throw new Error('请在漫画源管理中配置翻译服务');
    const reply = JSON.parse(await this.api.json(ComicTransport.root(service) + '/translate',
      JSON.stringify({q:input,source:'auto',target:'zh',format:'text'}))) as Translation;
    if (!reply.translatedText?.trim()) throw new Error('翻译服务未返回结果');
    return reply.translatedText.trim().slice(0,8000);
  }
}
