import { http } from '@kit.NetworkKit';
import { url } from '@kit.ArkTS';
import { DataCodec } from '../data/DataCodec';

export class ComicRequest {
  uri: string;
  headers: Record<string,string> = { 'User-Agent': 'wjnocal/Zeroria-HarmonyOS (https://github.com/wjnocal/Zeroria-HarmonyOS)' };
  method: string = 'GET';
  body: string = '';
  limit: number = 5242880;
  constructor(uri: string) { this.uri = uri; }
}

export class ComicReply {
  code: number;
  bytes: Uint8Array;
  constructor(code: number, bytes: Uint8Array) { this.code = code; this.bytes = bytes; }
}

export interface ComicPort {
  send(req: ComicRequest): Promise<ComicReply>;
}

export class ComicHTTP implements ComicPort {
  private active: Set<http.HttpRequest> = new Set<http.HttpRequest>();
  private cancelled: boolean = false;

  cancel(): void {
    this.cancelled = true;
    this.active.forEach((client: http.HttpRequest): void => client.destroy());
    this.active.clear();
  }

  async send(req: ComicRequest): Promise<ComicReply> {
    if (this.cancelled) throw new Error('已取消');
    const client = http.createHttp();
    this.active.add(client);
    try {
      const opt: http.HttpRequestOptions = {
        method: req.method as http.RequestMethod, header: req.headers, usingCache: false, maxRedirects: 0,
        maxLimit: req.limit, connectTimeout: 6500, readTimeout: 14500, expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      if (req.body) opt.extraData = req.body;
      const reply = await client.request(req.uri,opt);
      if (this.cancelled) throw new Error('已取消');
      return new ComicReply(reply.responseCode,new Uint8Array(reply.result as ArrayBuffer));
    } catch (e) {
      if (this.cancelled) throw new Error('已取消');
      if (e.code === 2300028) throw new Error('连接超时，请稍后再试');
      if (e.code === 2300047) throw new Error('站点要求跳转或验证，请检查地址');
      if (e.code === 2300060) throw new Error('服务器证书无效，请检查地址');
      throw new Error('连接失败，请检查网络或来源设置');
    } finally {
      if (this.active.delete(client)) client.destroy();
    }
  }
}

export class ComicTransport {
  private port: ComicPort;
  constructor(port: ComicPort = new ComicHTTP()) { this.port = port; }

  static parse(raw: string,base: string = ''): url.URL {
    if (!raw || raw.length > 8192 || /[\\\u0000-\u0020\u007f]/.test(raw)) throw new Error('地址格式无效');
    try {
      const obj = base ? url.URL.parseURL(raw,base) : url.URL.parseURL(raw);
      if (obj.protocol === 'https:' && !obj.username && !obj.password && !obj.hash && obj.hostname &&
        !/^https:\/\/[^/?#]*@/i.test(raw)) return obj;
    } catch (_) { /* generic error avoids exposing a private URL */ }
    throw new Error('请使用不含账号、密码和片段的 HTTPS 地址');
  }

  static root(raw: string,allowQuery: boolean = false): string {
    const parsed = ComicTransport.parse(raw.trim());
    if ((!allowQuery && parsed.search) || /%(?:2f|5c|2e)/i.test(parsed.pathname)) throw new Error('请检查书库根地址和子路径');
    return allowQuery ? parsed.href : parsed.href.replace(/\/+$/,'');
  }

  static same(root: string,base: string,link: string): string {
    const addr = ComicTransport.parse(link,base);
    if (addr.origin !== ComicTransport.parse(root).origin) throw new Error('已跳过站外链接');
    return addr.href;
  }

  static publicPicture(site: string,raw: string): string {
    const addr = ComicTransport.parse(raw);
    if (addr.port && addr.port !== '443') throw new Error('图片来源不可用');
    const host = addr.hostname.toLowerCase();
    const path = addr.pathname;
    if (site === 'pixiv' && host === 'i.pximg.net' && !path.includes('/limit/')) return addr.href;
    if (site === 'xkcd' && host === 'imgs.xkcd.com' && path.startsWith('/comics/')) return addr.href;
    if (site === 'mangadex') {
      if (host === 'uploads.mangadex.org' && path.startsWith('/covers/')) return addr.href;
      if ((/^[a-z0-9.-]+\.mangadex\.network$/.test(host) || host === 'uploads.mangadex.org') &&
        /^\/data(?:-saver)?\/[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+$/.test(path)) return addr.href;
    }
    throw new Error('未识别的图片节点，请刷新或前往原站');
  }

  static id(id: string,source: string): string {
    if (source === 'mangadex' && /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id)) return id;
    if (source === 'xkcd' && /^[1-9]\d{0,6}$/.test(id)) return id;
    if (source === 'pixiv' && /^[1-9]\d{0,14}$/.test(id)) return id;
    if (source === 'komga' && /^[a-zA-Z0-9_-]{1,128}$/.test(id)) return id;
    if (source === 'kavita' && /^[a-f0-9]{64}$/.test(id)) return id;
    throw new Error('作品或章节编号无效');
  }

  async load(request: ComicRequest): Promise<Uint8Array> {
    ComicTransport.parse(request.uri);
    const result = await this.port.send(request);
    const code = result.code;
    if (code === 401) throw new Error('登录已过期，请检查书库凭据');
    if (code === 403) throw new Error('站点限制访问或账号未获授权');
    if (code === 404) throw new Error('内容暂时不存在，请检查编号或重新加载');
    if (code === 429) throw new Error('请求过于频繁，请稍后重试');
    if (code >= 300 && code < 400) throw new Error('站点要求跳转或验证，请检查地址');
    if (![200,204,206].includes(code)) throw new Error('站点异常，响应码 ' + code);
    if (result.bytes.length > request.limit) throw new Error('内容超过大小限制');
    return result.bytes;
  }

  async request(req: ComicRequest): Promise<string> {
    const bytes = await this.load(req);
    try {
      const value = DataCodec.text(bytes);
      if (value.trim().startsWith('<')) throw new Error('验证');
      JSON.parse(value);
      return value;
    } catch (_) { throw new Error('接口格式已变化或站点要求验证'); }
  }

  async json(uri: string,body: string = ''): Promise<string> {
    const req = new ComicRequest(uri);
    if (uri.startsWith('https://www.pixiv.net/')) req.headers['Referer'] = 'https://www.pixiv.net/';
    if (body) {
      req.method = 'POST';
      req.body = body;
      req.headers['Content-Type'] = 'application/json';
    }
    return this.request(req);
  }

  async image(site: string,uri: string): Promise<Uint8Array> {
    const req = new ComicRequest(ComicTransport.publicPicture(site,uri));
    req.limit = 32 * 1024 * 1024;
    if (site === 'pixiv') req.headers['Referer'] = 'https://www.pixiv.net/';
    return this.load(req);
  }
}
