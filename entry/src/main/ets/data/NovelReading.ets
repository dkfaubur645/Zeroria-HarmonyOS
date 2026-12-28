import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { i18n } from '@kit.LocalizationKit';
import { OnlineBookResult } from '../model/Models';
import { LibraryStore } from './LibraryStore';
import { SourceProtocol } from './SourceProtocol';

export class NovelPreferences {
  removeAds: boolean = true;
  conversion: string = '';
  pictures: boolean = true;
}

export class TrialPosition {
  item: OnlineBookResult = new OnlineBookResult();
  chapter: string = '';
  link: string = '';
  scroll: number = 0;
  page: number = 0;
  time: number = 0;
}

class CachedTitles {
  saved: number = 0;
  data: string = '';
}

/** No cookies, credentials or chapter bodies are stored in the history. */
export class NovelReading {
  private static cache: Map<string,CachedTitles> = new Map<string,CachedTitles>();
  private base: string;
  constructor(context: common.UIAbilityContext) {
    this.base = context.filesDir + '/novel-reading';
  }

  private write(filename: string, text: string): void {
    LibraryStore.ensureDirectory(this.base);
    LibraryStore.writeAtomic(this.base + '/' + filename,text);
  }

  settings(): NovelPreferences {
    try {
      return NovelReading.sanitize(JSON.parse(fs.readTextSync(this.base + '/preferences.json')) as NovelPreferences);
    } catch (_) { return new NovelPreferences(); }
  }

  static sanitize(options: NovelPreferences): NovelPreferences {
    const next = new NovelPreferences();
    next.removeAds = options?.removeAds !== false;
    next.conversion = ['simplified','traditional'].includes(options?.conversion) ? options.conversion : '';
    next.pictures = options?.pictures !== false;
    return next;
  }

  save(settings: NovelPreferences): void {
    if (settings.conversion && !NovelReading.converter(settings.conversion)) throw new Error('当前系统未提供该简繁转换，请保持原文');
    this.write('preferences.json',JSON.stringify(NovelReading.sanitize(settings)));
  }

  private static converter(style: string): i18n.Transliterator | undefined {
    if (!style) return undefined;
    const choices = style === 'simplified' ? ['Traditional-Simplified','Hant-Hans'] : ['Simplified-Traditional','Hans-Hant'];
    try {
      const ids = i18n.Transliterator.getAvailableIDs();
      const id = ids.find((key: string): boolean => choices.includes(key));
      return id ? i18n.Transliterator.getInstance(id) : undefined;
    } catch (_) { return undefined; }
  }

  static body(source: string, raw: string, options: NovelPreferences): string {
    let text = raw.trim();
    if (source !== 'fanqie' && options.removeAds) {
      text = text.split('\n').filter((line: string): boolean => {
        const compact = line.replace(/\s+/g,'');
        if (!compact || compact.length > 130) return true;
        return !/^(?:[（【(]?(?:请|敬请|记得|喜欢本书请)?(?:收藏本站|记住本站|记住本书|记住本域名|加入书签|一秒记住|牢记本站|下载本站|请收藏本页)|(?:最新网址|本站网址|更新最快的小说网|手机用户请浏览|请用手机访问|本章未完[，,]请点击下一页|天才一秒记住本站地址))/.test(compact) &&
          !/^(?:请|欢迎)?(?:下载|安装).{0,20}(?:小说|阅读器|读书)(?:APP|客户端).{0,24}(?:免费|无广告|看书|阅读)/i.test(compact);
      }).join('\n').trim();
    }
    if (!text) throw new Error('本页没有有效正文，未保存');
    if (!options.conversion) return text;
    const converter = NovelReading.converter(options.conversion);
    if (!converter) throw new Error('系统暂时无法简繁转换，已暂停下载');
    const converted = converter.transform(text);
    if (!converted.trim()) throw new Error('转换未成功，原章节保持不变');
    return converted;
  }

  static pending(id: string, text: string): boolean {
    if (!text.trim()) return true;
    const compact = text.replace(/[\s\u200b\u3000]+/g,'');
    if (compact.length > 1024) return false;
    if (id === 'xbiqugecc' && (/手打中.*刷新页面|正在手打中[，,]请稍|内容更新后[，,]请重新刷新页面|本章正文暂未发布|本章节内容尚未更新/.test(compact) ||
      compact === '正在手打中')) return true;
    return /^(?:本章(?:节)?(?:内容)?(?:正在|尚未|暂未|暂时无法)(?:更新|加载|显示)|章节内容正在手打中|正文加载中|正在转码|您需要登录才能|请先登录后阅读|请完成人机验证)/.test(compact);
  }

  static cacheGet(key: string, now: number = Date.now()): OnlineBookResult[] | undefined {
    const hit = NovelReading.cache.get(key);
    if (!hit || now < hit.saved || now - hit.saved >= 45000) {
      NovelReading.cache.delete(key);
      return undefined;
    }
    return JSON.parse(hit.data) as OnlineBookResult[];
  }

  static cachePut(key: string, list: OnlineBookResult[], now: number = Date.now()): void {
    if (!list.length) return;
    if (NovelReading.cache.size >= 64) NovelReading.cache.delete(Array.from(NovelReading.cache.keys())[0]);
    const hit = new CachedTitles();
    hit.saved = now;
    hit.data = JSON.stringify(list.slice(0,60));
    if (hit.data.length <= 256 * 1024) NovelReading.cache.set(key,hit);
  }

  static clearSearchCache(): void { NovelReading.cache.clear(); }

  recent(): TrialPosition[] {
    try {
      const file = this.base + '/recent.json';
      if (!fs.accessSync(file) || fs.statSync(file).size > 262144) return [];
      const all = JSON.parse(fs.readTextSync(file)) as TrialPosition[];
      return all.filter((p: TrialPosition): boolean => this.valid(p)).slice(0,12);
    } catch (_) { return []; }
  }

  private valid(p: TrialPosition): boolean {
    return !!p?.item && SourceProtocol.id(p.item.sourceId) && !!p.chapter?.trim() &&
      typeof p.item.bookName === 'string' && p.item.bookName.length <= 512 && p.chapter.length <= 512 &&
      Number.isFinite(p.scroll) && p.scroll >= 0 && [p.item.url,p.link].every((url: string): boolean =>
      typeof url === 'string' && url.length <= 2048 && !!SourceProtocol.origin(url) &&
      !/[?&](?:auth|key|password|access_token|token|session|cookie|sign|signature)=/i.test(url));
  }

  remember(book: OnlineBookResult, title: string, link: string, scroll: number, page: number = 0): TrialPosition[] {
    const entry = new TrialPosition();
    entry.item.sourceId = book.sourceId;
    entry.item.sourceName = (book.sourceName ?? '').slice(0,80);
    entry.item.bookName = book.bookName.slice(0,512);
    entry.item.author = (book.author ?? '').slice(0,160);
    entry.item.url = book.url;
    entry.chapter = title;
    entry.link = link;
    entry.page = Math.max(0,Math.floor(page));
    entry.scroll = Math.max(0,Math.round(scroll));
    entry.time = Date.now();
    const all = this.recent();
    if (!this.valid(entry)) return all;
    const next = [entry].concat(all.filter((p: TrialPosition): boolean =>
      p.item.sourceId !== book.sourceId || p.item.url !== book.url)).slice(0,12);
    this.write('recent.json',JSON.stringify(next));
    return next;
  }

  clear(): void { this.write('recent.json','[]'); }
}
