import { url } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { CloudEvent, CloudLedger } from './CloudLedger';
import { LibraryStore } from './LibraryStore';
import { DataCodec } from './DataCodec';
import { WebDavClient } from './WebDavSyncService';

const ROOT = 'NovelReaderSync/';
const EVENTS = ROOT + 'v2/events/';
const MB = 1024 * 1024;

/** Only response/href children of a DAV multistatus can name events. Never follow a returned URL. */
export class DavListing {
  static names(xml: string, directory: string): string[] {
    if (/<!(?:DOCTYPE|ENTITY|\[CDATA\[)/i.test(xml)) throw new Error('WebDAV 目录含未允许的 XML 声明');
    let base: url.URL;
    let prefix: string;
    try {
      base = url.URL.parseURL(directory);
      prefix = decodeURIComponent(base.pathname);
    } catch (_) {
      throw new Error('无法解析 WebDAV 目录地址或路径编码');
    }
    const ids = new Set<string>();
    const stack: string[] = [];
    const tokens = /<([^>]+)>/g;
    const data = xml.replace(/<!--[\s\S]*?-->/g,'');
    let prior = 0;
    let root = false;
    let match: RegExpExecArray | null = null;
    while ((match = tokens.exec(data)) !== null) {
      const tag = match[1].trim();
      const text = data.slice(prior,match.index);
      prior = tokens.lastIndex;
      if (tag.startsWith('?xml') && !root) continue;
      const close = tag.startsWith('/');
      const name = tag.replace(/^\/|\/$/g,'').split(/\s/)[0];
      const key = name.split(':').pop() ?? '';
      if (!/^[A-Za-z_][\w.:-]*$/.test(name) || stack.length > 64 || text.includes('<')) throw new Error('云端目录格式错误');
      if (close) {
        if (stack.pop() !== name) throw new Error('云端目录不完整');
        if (key === 'href' && stack.length === 2 && stack[1].split(':').pop() === 'response') {
          const id = DavListing.child(text.trim().replace(/&amp;/g,'&'),base.origin,prefix,directory);
          if (id) ids.add(id);
        }
      } else {
        if (stack.length === 0) {
          if (root || key !== 'multistatus' || !/xmlns(?::[\w.-]+)?\s*=\s*["']DAV:["']/.test(tag)) throw new Error('服务器没有返回 WebDAV 目录');
          root = true;
        }
        if (!tag.endsWith('/')) stack.push(name);
      }
    }
    if (!root || stack.length || data.slice(prior).trim()) throw new Error('WebDAV 目录不完整');
    return Array.from(ids).sort();
  }

  private static child(href: string, origin: string, prefix: string, directory: string): string {
    if (!href || /[\\?#\u0000-\u001f]|%(?:2f|5c|00)|(?:^|\/)(?:\.|%2e){1,2}(?:\/|$)/i.test(href) ||
      href.startsWith('//')) return '';
    try {
      const link = url.URL.parseURL(href,directory);
      if (link.origin.toLowerCase() !== origin.toLowerCase() || link.username || link.password) return '';
      const path = decodeURIComponent(link.pathname);
      if (!path.startsWith(prefix)) return '';
      const name = path.slice(prefix.length);
      const id = name.slice(0,-5);
      return name.endsWith('.json') && CloudLedger.UUID.test(id) ? id : '';
    } catch (_) { return ''; }
  }
}

class EventQuota {
  bytes: number = 0;
  count: number = 0;

  include(bytes: Uint8Array, event: CloudEvent): void {
    this.bytes += bytes.length;
    if (this.bytes > 32 * MB) throw new Error('同步记录超过 32 MiB，已停止以保护现有书架');
    this.visit(event);
  }

  private visit(value: Object | null): void {
    if (++this.count > 750000) throw new Error('同步记录数量超出限制，未写入任何新记录');
    if (value === null || typeof value !== 'object') return;
    if (Array.isArray(value)) (value as Object[]).forEach((v: Object): void => this.visit(v));
    else {
      const obj = value as Record<string,Object>;
      Object.keys(obj).forEach((name: string): void => this.visit(obj[name]));
    }
  }
}

export class CloudDav {
  private client: WebDavClient;
  private cache: string;
  private writable: boolean = false;
  private quota: EventQuota = new EventQuota();
  private checks: Record<string,string> = {};
  private cancelled: boolean = false;
  ledger: CloudLedger = new CloudLedger();

  constructor(client: WebDavClient, cache: string) {
    this.client = client;
    this.cache = cache;
    LibraryStore.ensureDirectory(cache);
  }

  cancel(): void { this.cancelled = true; this.client.cancelTransfer(); }

  check(): void {
    if (this.cancelled) throw new Error('已取消同步。已确认的书籍和操作会保留');
  }

  private requireWrite(): void {
    this.check();
    if (!this.writable) throw new Error('当前为只读预览，请先在本机启用云端书架');
  }

  private readChecks(index: string): Record<string,string> {
    // A missing index is normal at first use. An unreadable one cannot safely
    // be discarded because it pins previously accepted events to their bytes.
    try {
      if (!fs.accessSync(index)) return {};
      const checks = JSON.parse(fs.readTextSync(index)) as Record<string,string>;
      if (!checks || typeof checks !== 'object' || Array.isArray(checks) ||
        Object.keys(checks).some((id: string): boolean => !CloudLedger.UUID.test(id) ||
          typeof checks[id] !== 'string' || !/^[a-f0-9]{64}$/.test(checks[id]))) {
        throw new Error('同步索引格式无效');
      }
      return checks;
    } catch (_) {
      throw new Error('本机同步索引损坏或无法读取，已停止同步并保留原记录');
    }
  }

  private readCachedEvent(path: string): Uint8Array | undefined {
    try {
      return fs.accessSync(path) ? DataCodec.encode(fs.readTextSync(path)) : undefined;
    } catch (_) {
      throw new Error('无法读取本机同步记录，请检查存储空间后重试');
    }
  }

  async open(write: boolean = false,initialize: boolean = true): Promise<CloudLedger> {
    this.writable = false;
    this.quota = new EventQuota();
    this.check();
    await this.client.test();
    if (write && initialize) {
      const checked = new Set<string>();
      for (const path of [EVENTS,ROOT + 'objects/',ROOT + 'avatars/',ROOT + 'tmp/',ROOT + 'history/']) {
        this.check();
        await this.client.ensureDirectory(path,checked);
      }
    }
    const response = await this.client.request('PROPFIND',EVENTS,undefined,'1','','',16 * MB);
    if (response.code !== 207 && (response.code !== 404 || write)) {
      throw new Error('无法读取同步目录，HTTP ' + response.code);
    }
    const names: string[] = response.code === 404 ? [] :
      DavListing.names(DataCodec.text(response.data),this.client.urlFor(EVENTS));
    const listed = new Set<string>(names);
    const index = this.cache + '/digests.json';
    this.checks = this.readChecks(index);
    for (const id of Object.keys(this.checks)) {
      if (!listed.has(id)) throw new Error('云端缺少已有记录，请确认地址与服务器状态。未覆盖本机书库');
    }
    const events: CloudEvent[] = [];
    for (const id of names) {
      this.check();
      const path = this.cache + '/' + id;
      const cached = this.checks[id] ? this.readCachedEvent(path) : undefined;
      const bytes = cached ?? await this.bounded(EVENTS + id + '.json',8 * MB);
      if (!bytes) throw new Error('部分事件暂时无法下载，请刷新后重试');
      const hash = DataCodec.hash(bytes);
      if (this.checks[id] && this.checks[id] !== hash) throw new Error('同步记录校验失败，已停止同步');
      const event = CloudLedger.read(id,bytes);
      this.quota.include(bytes,event);
      if (!cached) LibraryStore.writeAtomic(path,DataCodec.text(bytes));
      this.checks[id] = hash;
      events.push(event);
    }
    this.ledger = CloudLedger.replay(events);
    LibraryStore.writeAtomic(index,JSON.stringify(this.checks));
    this.writable = write;
    return this.ledger;
  }

  private async bounded(path: string, max: number): Promise<Uint8Array | undefined> {
    this.check();
    const r = await this.client.request('GET',path,undefined,'','','',max);
    this.check();
    if (r.code === 404) return undefined;
    if (r.code !== 200 || r.data.length < 1 || r.data.length > max) throw new Error('云端文件读取失败或大小异常，HTTP ' + r.code);
    return r.data;
  }

  async legacy(comics: boolean): Promise<Uint8Array | undefined> {
    return await this.bounded(ROOT + (comics ? 'comics.json' : 'manifest.json'),16 * MB);
  }

  private async immutable(path: string, bytes: Uint8Array, max: number): Promise<void> {
    this.requireWrite();
    let found = await this.bounded(path,max);
    if (!found) {
      this.requireWrite();
      try {
        const r = await this.client.request('PUT',path,bytes,'','','*',MB);
        if ((r.code < 200 || r.code >= 300) && r.code !== 409 && r.code !== 412) throw new Error('创建云端文件失败');
      } catch (error) {
        // The server may have accepted the request but lost the response. Verify the same bytes.
        found = await this.bounded(path,max);
        if (!found) throw new Error((error as Error).message);
      }
      if (!found) found = await this.bounded(path,max);
    }
    if (!found || !DataCodec.equal(found,bytes)) throw new Error('云端文件冲突或回读校验失败，未覆盖远端文件');
  }

  async append(event: CloudEvent, original: string = ''): Promise<void> {
    this.requireWrite();
    const bytes = DataCodec.encode(original || JSON.stringify(event));
    const checked = CloudLedger.read(event.id,bytes);
    const seen = this.checks[checked.id];
    const digest = DataCodec.hash(bytes);
    if (seen && seen !== digest) throw new Error('重试的同步记录与原文件不一致');
    if (!seen) this.quota.include(bytes,checked);
    const next = CloudLedger.replay(this.ledger.events.concat([checked]));
    await this.immutable(EVENTS + checked.id + '.json',bytes,8 * MB);
    LibraryStore.writeAtomic(this.cache + '/' + checked.id,DataCodec.text(bytes));
    this.checks[checked.id] = digest;
    LibraryStore.writeAtomic(this.cache + '/digests.json',JSON.stringify(this.checks));
    this.ledger = next;
  }

  private objectPath(hash: string, avatar: boolean): string {
    if (!/^[0-9a-f]{64}$/.test(hash)) throw new Error('云端文件摘要无效');
    return ROOT + (avatar ? 'avatars/' + hash + '.png' : 'objects/' + hash + '.zip');
  }

  async downloadArchive(hash:string,file:string): Promise<void> {
    this.check();
    if (!await this.client.fetchArchive(hash,file)) throw new Error('云端正文缺失，保留本机副本');
    this.check();
  }

  async uploadArchive(hash:string,file:string): Promise<void> {
    this.requireWrite();
    await this.client.publishArchive(hash,file);
    this.check();
  }

  async object(hash: string, avatar: boolean = false): Promise<Uint8Array> {
    const bytes = await this.bounded(this.objectPath(hash,avatar),avatar ? 12 * MB : 100 * MB);
    if (!bytes || DataCodec.hash(bytes) !== hash) throw new Error('云端文件缺失或摘要不符，保留本机副本');
    return bytes;
  }

  async putObject(hash: string, bytes: Uint8Array, avatar: boolean = false): Promise<void> {
    const max = (avatar ? 12 : 100) * MB;
    if (!bytes.length || bytes.length > max || DataCodec.hash(bytes) !== hash) throw new Error('本机文件过大或摘要不符');
    await this.immutable(this.objectPath(hash,avatar),bytes,max);
  }
}
