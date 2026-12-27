import { DataCodec } from './DataCodec';
import { OnlineSource } from './SourceModel';

export class SourceMeta {
  id: string = '';
  name: string = '';
  api: number = 0;
  version: number = 0;
  sha256: string = '';
}

export class SignedIndex {
  revision: number = 0;
  schema: number = 0;
  novels: SourceMeta[] = [];
}

export class RuleEnvelope {
  version: number = 0;
  api: number = 0;
  rule: OnlineSource = new OnlineSource();
}

/** All inputs are data. The few legacy aliases below select fixed, local extractors. */
export class SourceProtocol {
  private static readonly CLEAR: string[] = ['xbiqugu:ibiqugu.net','mcxs:mcxs.la','nines:99wx.info',
    'xbiquwk:xbiquwk.com','ujxsw:ujxsw.org','yeudusk:yeudusk.com','xhytd:xhytd.com','dongtanxs:dongtanxs.com'];
  static readonly MOBILE: string = 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36';
  static readonly DESKTOP: string = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static integer(n: number, lo: number = 1, hi: number = 2147483647): boolean {
    return Number.isSafeInteger(n) && n >= lo && n <= hi;
  }

  static id(value: string): boolean {
    return typeof value === 'string' && /^[a-z][a-z0-9_]{0,47}$/.test(value);
  }

  static index(pem: string, signature: string, bytes: Uint8Array): SignedIndex {
    if (!DataCodec.verifyIndex(pem,signature,bytes)) throw new Error('书源目录签名验证失败');
    const x = JSON.parse(DataCodec.json(bytes,131072)) as SignedIndex;
    if (x.schema !== 1 || !SourceProtocol.integer(x.revision) || !Array.isArray(x.novels) ||
      !x.novels.length || x.novels.length > 128 || Object.keys(x).length !== 3) throw new Error('书源目录格式不支持');
    const ids = new Set<string>();
    x.novels.forEach((m: SourceMeta): void => {
      if (!SourceProtocol.id(m.id) || ids.has(m.id) || typeof m.name !== 'string' || !m.name.trim() ||
        m.name.length > 80 || Object.keys(m).length !== 5 || !SourceProtocol.integer(m.version) ||
        !SourceProtocol.integer(m.api) || !/^[a-f0-9]{64}$/.test(m.sha256) ||
        (m.id === 'fanqie' && (m.api !== 1 || m.version !== 1))) throw new Error('书源版本信息异常');
      ids.add(m.id);
    });
    return x;
  }

  static successor(old: SignedIndex, next: SignedIndex): void {
    if (next.revision < old.revision) throw new Error('书源目录批次过旧');
    old.novels.forEach((m: SourceMeta): void => {
      const n = next.novels.find((v: SourceMeta): boolean => v.id === m.id);
      if (!n || n.version < m.version || n.api < m.api || (n.version === m.version &&
        (n.sha256 !== m.sha256 || n.name !== m.name || n.api !== m.api))) throw new Error('书源目录版本倒退或摘要不一致');
    });
  }

  static origin(url: string): string {
    const m = /^(https?):\/\/((?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63})(?:\/|$)/i.exec(url);
    if (!m || /[\\\u0000-\u0020]/.test(url) || /(?:^|\.)(?:localhost|local|lan|home|internal|arpa|invalid|test|example|onion|localdomain)$/i.test(m[2])) return '';
    return m[1].toLowerCase() + '://' + m[2].toLowerCase().replace(/^www\./,'');
  }

  static allowed(source: OnlineSource, url: string, search: boolean = false): boolean {
    const origin = SourceProtocol.origin(url);
    const root = SourceProtocol.origin(source.baseUrl);
    if (!root || !origin) return false;
    if (search && (source.id === 'tianxibook' || source.id === 'xiaoshuohu') &&
      origin === 'https://sososhu.com') return true;
    return origin === root || (root.startsWith('http://') && origin === 'https://' + root.slice(7));
  }

  static profile(src: OnlineSource, api: number): string {
    if ((api !== 1 && api !== 2) || src.id === 'fanqie' || !SourceProtocol.id(src.id) ||
      !src.baseUrl || !src.search || !src.toc || !src.chapter) throw new Error('书源能力不支持');
    const has = Object.keys(src).includes('browserProfile');
    if (has && (api !== 2 || (src.browserProfile !== 'desktop' && src.browserProfile !== 'mobile'))) {
      throw new Error('请求配置无效');
    }
    const root = SourceProtocol.origin(src.baseUrl);
    if (!root || !/^https?:\/\/[^/?#]+\/$/.test(src.baseUrl) ||
      /(?:^|[./])(?:fanqienovel|snssdk)\.com$/.test(root) ||
      (root.startsWith('http://') && !SourceProtocol.CLEAR.includes(src.id + ':' + root.slice(7)))) throw new Error('站点地址不受支持');
    const fields = 'id name baseUrl search book chapter toc crawl browserProfile enabled defaultSelected mayRequireVerification needProxy comment'.split(' ');
    if (Object.keys(src).some((k: string): boolean => !fields.includes(k))) throw new Error('书源包含未知字段');
    for (const link of [src.toc.url,src.toc.baseUri]) {
      if (link && (!SourceProtocol.allowed(src,link) || !link.includes('%s') || !src.book?.url)) throw new Error('目录地址超出站点范围');
    }
    return src.browserProfile ?? 'mobile';
  }

  private static fields(value: Object, permitted: string): void {
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('规则分区应为对象');
    const set = permitted.split(' ');
    const record = value as Record<string,Object>;
    Object.keys(record).forEach((k: string): void => {
      if (!set.includes(k)) throw new Error('未知字段 ' + k);
      const v = record[k];
      if (k === 'data') {
        SourceProtocol.fields(v,'name s type Submit submit searchtype searchKey searchkey');
        return;
      }
      if (['disabled','stripTitlePrefix','paragraphTagClosed','sameChapterOnly','isDesc'].includes(k)) {
        if (typeof v !== 'boolean') throw new Error('开关字段错误');
        return;
      }
      if (['timeoutMillis','minIntervalMillis','maxIntervalMillis','maxRetries','concurrency'].includes(k)) {
        const min = k === 'timeoutMillis' ? 1000 : k === 'concurrency' ? 1 : 0;
        const max = k === 'timeoutMillis' ? 120000 : k.endsWith('IntervalMillis') ? 60000 : 5;
        if (!SourceProtocol.integer(v as number,min,max)) throw new Error('请求限额不合法');
        return;
      }
      if (typeof v !== 'string' || v.length > 4096 || /[\u0000\r\n]/.test(v)) throw new Error('书源字段类型或长度错误');
      if (k === 'content' && /@java:(?:writelnBase64|base64\.decode\(\))$/.test(v) && v.split('@').length === 2) return;
      if (k === 'url' && v === '@js:quanben5-search') return;
      if (k === 'nextPageInJs' && ['keyboardRight','//*[@id="readbg"]/script[4]@js:r=r.match(/nextpage = "(.*?)"/)[1]'].includes(v)) return;
      if (k === 'nextPageInJs' || /@(?:js|java)\s*:|(?:java|vb)script\s*:|<\s*script\b/i.test(v)) throw new Error('不支持脚本规则');
      if (k !== 'url' && /:(?!not\(|nth-child\(|nth-of-type\(|contains\()[a-zA-Z-]+\(/.test(v)) throw new Error('选择器不受支持');
    });
  }

  static validate(src: OnlineSource, api: number): void {
    SourceProtocol.profile(src, api);
    if (!src.name?.trim() || !src.toc.item?.trim() || !src.chapter.content?.trim()) throw new Error('目录或正文规则缺失');
    const meta = 'bookName author category latestChapter lastUpdateTime status timeoutMillis';
    SourceProtocol.fields(src.search, 'url result method data disabled nextPage cookies stripTitlePrefix minIntervalMillis ' + meta);
    if (src.book) SourceProtocol.fields(src.book,'url intro ' + meta);
    SourceProtocol.fields(src.toc,'baseUri url item list nextPage isDesc timeoutMillis');
    SourceProtocol.fields(src.chapter,'title content paragraphTagClosed filterTxt filterTag nextPage nextPageInJs nextChapterLink sameChapterOnly timeoutMillis');
    if (src.crawl) SourceProtocol.fields(src.crawl,'timeoutMillis minIntervalMillis maxIntervalMillis concurrency maxRetries');
    if ((src.crawl?.maxIntervalMillis ?? 60000) < (src.crawl?.minIntervalMillis ?? 0)) throw new Error('请求间隔有误');
    if (src.search.cookies !== undefined && !(src.id === 'shuhaige' && src.search.cookies === "waf_sc=''; HMACCOUNT=''")) {
      throw new Error('不允许外部 Cookie');
    }
    const url = src.search.url ?? '';
    if (src.search.method && !['get','post'].includes(src.search.method)) throw new Error('不支持此请求方式');
    if (!src.search.disabled && (!url || !src.search.bookName || !src.search.result)) throw new Error('搜索规则不完整');
    if (url && !SourceProtocol.allowed(src,url,true) &&
      !(src.id === 'quanben5' && src.baseUrl === 'https://quanben5.com/' && url === '@js:quanben5-search')) {
      throw new Error('搜索地址超出站点范围');
    }
    for (const p of [src.book?.url,src.chapter.filterTxt,src.chapter.nextChapterLink]) {
      if (!p) continue;
      // Two reviewed legacy filters use a domain expression or a backreference.
      const knownFilter = p === src.chapter.filterTxt && ['dc7107e99c13b5e499a656b50b85aedb6553cce14e5224471956ed31564cbccd', '8706cf34c3f26fe0ce90f46cc0e24b45a16cf388c615d16008a1a4ebbb048ab9'].includes(DataCodec.digest(p));
      if (!knownFilter && (p.length > 2048 || /\([^)]*[+*][^)]*\)[+*]|\\[1-9]/.test(p))) throw new Error('不支持的匹配表达式');
      new RegExp(p);
    }
  }

  static open(meta: SourceMeta, bytes: Uint8Array): OnlineSource {
    if (!SourceProtocol.id(meta.id) || !bytes.length || bytes.length > 65536 || DataCodec.hash(bytes) !== meta.sha256) {
      throw new Error('书源摘要不一致');
    }
    const item = JSON.parse(DataCodec.json(bytes,65536)) as RuleEnvelope;
    if (item.version !== meta.version || item.api !== meta.api || item.rule?.id !== meta.id ||
      item.rule?.name !== meta.name || Object.keys(item).length !== 3) throw new Error('书源与目录不一致');
    SourceProtocol.validate(item.rule,item.api);
    item.rule.version = item.version;
    item.rule.api = item.api;
    return item.rule;
  }
}
