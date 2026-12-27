import { util } from '@kit.ArkTS';
import { ComicSource, ComicIssue, ComicList, ComicSheet, ComicWork } from './Comics';
import { ComicRequest, ComicTransport } from './ComicTransport';
import { DataCodec } from '../data/DataCodec';
import { PrivateStore } from '../data/PrivateStore';
import { SimpleHtml, HtmlNode } from '../data/SimpleHtml';

interface KomgaMeta { title: string; summary: string; }
interface KomgaMedia { pagesCount: number; }
interface KomgaRead { page: number; }
interface KomgaBook {
  id: string;
  name: string;
  metadata: KomgaMeta;
  booksCount: number;
  deleted: boolean;
  media: KomgaMedia;
  readProgress: KomgaRead;
}
interface KomgaReply { content: KomgaBook[]; last: boolean; totalPages: number; }
class KomgaQuery { fullTextSearch?: string; }
class LibraryLogin {
  address: string = '';
  user: string = '';
  secret: string = '';
}

export class PersonalLibrary {
  private api: ComicTransport;
  private login: LibraryLogin;
  source: string;
  scope: string;

  constructor(api: ComicTransport,site: string,login: LibraryLogin) {
    if (!ComicSource.personal(site)) throw new Error('请选择个人书库');
    this.source = site;
    this.api = api;
    this.login = login;
    const account = login.user || (site === 'komga' ? DataCodec.digest(login.secret) : '');
    this.scope = DataCodec.digest(site + '|' + login.address + '|' + account).slice(0,32);
  }

  static create(api: ComicTransport,site: string,address: string,user: string = '',secret: string = ''): PersonalLibrary {
    const config = new LibraryLogin();
    config.address = ComicTransport.root(address,site === 'kavita');
    if (site === 'komga') {
      config.user = user.trim();
      config.secret = secret;
      if (!secret || /[:\r\n]/.test(config.user) || /[\r\n]/.test(secret)) throw new Error('请检查账号和密码，或填写 API Key');
    }
    return new PersonalLibrary(api,site,config);
  }

  static current(api: ComicTransport,site: string,scope: string = ''): PersonalLibrary {
    if (!ComicSource.personal(site)) throw new Error('无效书库');
    const value = PrivateStore.get('comic.' + site);
    if (!value) throw new Error('请先连接个人书库');
    const config = JSON.parse(value) as LibraryLogin;
    const lib = PersonalLibrary.create(api,site,config.address,config.user,config.secret);
    if (scope && scope !== lib.scope) throw new Error('此收藏属于另一书库，请切回原连接');
    return lib;
  }

  save(): void { PrivateStore.put('comic.' + this.source,JSON.stringify(this.login)); }

  static forget(site: string): void {
    if (ComicSource.personal(site)) PrivateStore.remove('comic.' + site);
  }

  private request(path: string): ComicRequest {
    if (this.source !== 'komga' || !/^(?:series|books|libraries)(?:\/|$)/.test(path) ||
      path.includes('..') || /[\\%#]/.test(path)) throw new Error('书库路径无效');
    const root = this.login.address + '/api/v1/';
    const uri = ComicTransport.same(root,root,path);
    if (!uri.startsWith(root)) throw new Error('只允许访问当前书库');
    const req = new ComicRequest(uri);
    if (this.login.user) {
      req.headers['Authorization'] = 'Basic ' + new util.Base64Helper().encodeToStringSync(
        DataCodec.encode(this.login.user + ':' + this.login.secret));
    } else req.headers['X-API-Key'] = this.login.secret;
    return req;
  }

  private series(row: KomgaBook): ComicWork {
    const w = new ComicWork('komga',ComicTransport.id(row.id,'komga'));
    w.title = row.metadata?.title || row.name || '未命名系列';
    w.description = row.metadata?.summary || '';
    w.scope = this.scope;
    w.state = (row.booksCount || 0) + ' 册';
    w.cover = 'thumbnail:' + w.id;
    return w;
  }

  async search(term: string,page: number): Promise<ComicList> {
    if (page < 0 || !Number.isInteger(page)) throw new Error('书库页码无效');
    const req = this.request('series/list?size=20&page=' + page);
    req.method = 'POST';
    const query = new KomgaQuery();
    if (term) query.fullTextSearch = term.slice(0,160);
    req.body = JSON.stringify(query);
    req.headers['Content-Type'] = 'application/json';
    const result = JSON.parse(await this.api.request(req)) as KomgaReply;
    if (!Array.isArray(result.content)) throw new Error('请检查是否为 Komga 书库');
    const list = new ComicList();
    list.items = result.content.filter((row: KomgaBook): boolean => !row.deleted)
      .map((row: KomgaBook): ComicWork => this.series(row));
    list.more = !result.last && page+1 < result.totalPages;
    return list;
  }

  async detail(work: ComicWork): Promise<ComicWork> {
    if (work.scope !== this.scope) throw new Error('书库已更换');
    if (this.source === 'kavita') {
      const saved = this.opdsLink(work);
      if (!saved) throw new Error('请重新选择这个目录条目');
      return work;
    }
    const item = this.series(JSON.parse(await this.api.request(this.request('series/' + ComicTransport.id(work.id,'komga')))) as KomgaBook);
    if (item.id !== work.id) throw new Error('服务器返回了不同的系列');
    return item;
  }

  async issues(series: string): Promise<ComicIssue[]> {
    const base = 'series/' + ComicTransport.id(series,'komga') + '/books?size=100&page=';
    const rows: ComicIssue[] = [];
    const seen = new Set<string>();
    for (let page = 0; page < 100; page++) {
      const result = JSON.parse(await this.api.request(this.request(base + page + '&sort=metadata.numberSort,asc'))) as KomgaReply;
      if (!Array.isArray(result.content)) throw new Error('分册目录格式异常');
      for (const book of result.content) {
        if (book.deleted || seen.has(book.id)) continue;
        seen.add(book.id);
        const issue = new ComicIssue(ComicTransport.id(book.id,'komga'),book.metadata?.title || book.name || '未命名分册');
        issue.pages = book.media?.pagesCount || 0;
        issue.group = 'Komga';
        rows.push(issue);
      }
      if (result.last || page+1 >= result.totalPages || result.totalPages === undefined) return rows;
      if (result.content.length === 0) break;
    }
    throw new Error('书库目录不完整，已保留旧目录');
  }

  private async book(id: string): Promise<KomgaBook> {
    const data = JSON.parse(await this.api.request(this.request('books/' + ComicTransport.id(id,'komga')))) as KomgaBook;
    if (data.id !== id || data.deleted) throw new Error('分册已更换或不再可用');
    return data;
  }

  async readPage(id: string): Promise<number> {
    const book = await this.book(id);
    const page = book.readProgress?.page;
    if (!Number.isSafeInteger(page) || page < 1 || page > book.media?.pagesCount) throw new Error('服务器没有可用的阅读记录');
    return page-1;
  }

  async sendPage(id: string,index: number): Promise<void> {
    if (!Number.isInteger(index) || index < 0 || index >= 50000) throw new Error('页码无效');
    const req = this.request('books/' + ComicTransport.id(id,'komga') + '/read-progress');
    req.method = 'PATCH';
    req.headers['Content-Type'] = 'application/json';
    req.body = JSON.stringify({page:index+1});
    await this.api.load(req);
  }

  async authorize(id: string): Promise<void> {
    const req = this.request('books/' + ComicTransport.id(id,'komga') + '/file');
    req.headers['Range'] = 'bytes=0-0';
    req.limit = 65536;
    const bytes = await this.api.load(req);
    if (bytes.length === 0 || bytes[0] === 60) throw new Error('书库没有授予下载权限');
  }

  private static opdsKey(id: string): string {
    return 'comic.item.' + ComicTransport.id(id,'kavita');
  }

  remember(work: ComicWork): void {
    if (work.source !== 'kavita' || work.scope !== this.scope || work.directory) throw new Error('无效的流式条目');
    if (work.location) PrivateStore.put(PersonalLibrary.opdsKey(work.id),this.opdsLink(work));
  }

  static forgetItem(id: string): void { PrivateStore.remove(PersonalLibrary.opdsKey(id)); }

  private opdsLink(work: ComicWork): string {
    const link = work.location || PrivateStore.get(PersonalLibrary.opdsKey(work.id));
    if (!link || work.scope !== this.scope || work.id !== DataCodec.digest(this.scope + '|' + link) ||
      !link.includes('ZR_PAGE_INDEX')) throw new Error('此条目需要重新连接原书库');
    return ComicTransport.same(this.login.address,this.login.address,link);
  }

  private entry(link: HtmlNode,title: string,base: string,next: boolean): ComicWork | undefined {
    let address = link.attr('href').replace(/%7B/gi,'{').replace(/%7D/gi,'}');
    if (!address || address.includes('ZR_PAGE_INDEX')) return undefined;
    const stream = link.attr('rel').endsWith('/stream') && address.includes('{pageNumber}');
    if (!stream && !next && !link.attr('type').includes('atom+xml')) return undefined;
    address = address.replace(/\{pageNumber\}/g,'ZR_PAGE_INDEX').replace(/\{maxWidth\}/g,'1920');
    if (/[{}]/.test(address)) return undefined;
    try {
      const value = ComicTransport.same(this.login.address,base,address);
      const item = new ComicWork('kavita',DataCodec.digest(this.scope + '|' + value));
      item.scope = this.scope;
      item.title = title || '未命名条目';
      item.directory = !stream;
      item.location = value;
      if (stream) {
        const pages = Number(link.attr('pse:count') || link.attr('count'));
        if (!Number.isSafeInteger(pages) || pages < 1 || pages > 50000) return undefined;
        item.count = pages;
      }
      item.state = stream ? item.count + ' 页' : '目录';
      return item;
    } catch (_) { return undefined; }
  }

  async browse(parent: string = ''): Promise<ComicList> {
    if (this.source !== 'kavita') throw new Error('请选择 OPDS 书库');
    const root = this.login.address;
    const base = parent ? ComicTransport.same(root,root,parent) : root;
    const req = new ComicRequest(base);
    req.limit = 4194304;
    req.headers['Accept'] = 'application/atom+xml, application/xml, text/xml';
    const xml = DataCodec.text(await this.api.load(req));
    if (/<!DOCTYPE|<!ENTITY/i.test(xml)) throw new Error('目录格式不受支持');
    const doc = SimpleHtml.parse(xml.replace(/<\?xml[^>]*\?>/i,'').replace(/<(\/?)atom:/gi,'<$1')
      .replace(/<\/link\s*>/gi,''),base);
    const feed = doc.children.find((n: HtmlNode): boolean => n.tag === 'feed');
    if (!feed) throw new Error('请检查是否为 OPDS 目录');
    const result = new ComicList();
    const seen = new Set<string>();
    let next: ComicWork | undefined = undefined;
    for (const item of feed.children) {
      if (item.tag === 'link' && item.attr('rel') === 'next') next = this.entry(item,'下一页',base,true);
      if (item.tag === 'title') result.title = item.text();
      if (item.tag !== 'entry') continue;
      const name = item.children.find((n: HtmlNode): boolean => n.tag === 'title')?.text() || '';
      let work: ComicWork | undefined = undefined;
      for (const node of item.children) if (node.tag === 'link') {
        const row = this.entry(node,name,base,false);
        if (row) work = row;
        if (row && !row.directory) break;
      }
      if (work && !seen.has(work.id)) { result.items.push(work); seen.add(work.id); }
    }
    if (next && !seen.has(next.id) && next.location !== base) result.items.push(next);
    return result;
  }

  async pages(work: ComicWork,issue: string): Promise<ComicSheet[]> {
    if (work.scope !== this.scope || work.source !== this.source) throw new Error('当前书库与作品不匹配');
    const result: ComicSheet[] = [];
    if (this.source === 'kavita') {
      const location = this.opdsLink(work);
      if (work.id !== issue || work.count < 1 || work.count > 50000) throw new Error('流式条目无效');
      for (let i = 0; i < work.count; i++) result.push(new ComicSheet(location.replace(/ZR_PAGE_INDEX/g,String(i))));
    } else {
      const count = (await this.book(issue)).media?.pagesCount;
      if (!Number.isSafeInteger(count) || count < 1 || count > 50000) throw new Error('没有可读页面');
      for (let i = 1; i <= count; i++) result.push(new ComicSheet('books/' + issue + '/pages/' + i));
    }
    return result;
  }

  async image(input: string): Promise<Uint8Array> {
    let req: ComicRequest;
    if (this.source === 'komga') {
      if (input.startsWith('thumbnail:')) req = this.request('series/' + ComicTransport.id(input.slice(10),'komga') + '/thumbnail');
      else if (/^books\/[a-zA-Z0-9_-]+\/pages\/[1-9][0-9]{0,4}$/.test(input)) req = this.request(input);
      else throw new Error('无效的书库图片');
    } else req = new ComicRequest(ComicTransport.same(this.login.address,this.login.address,input));
    req.limit = 32 * 1024 * 1024;
    return this.api.load(req);
  }
}
