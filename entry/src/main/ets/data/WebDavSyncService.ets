import { LegacyComics } from './LegacyComics';
import { OldBook } from './CloudLegacy';
import { ArchiveTransfer } from './ArchiveTransfer';
import { CloudIdentity } from './CloudIdentity';
import { DataCodec } from './DataCodec';
import { OnlineBookExporter } from './OnlineBookExporter';
import { ComicArchive } from '../parser/ComicArchive';
import { ArchiveGuard } from '../parser/ArchiveGuard';
import { common } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { fileIo as fs, hash } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import {
  BookRecord,
  BookmarkRecord,
  ChapterRecord,
  DailyReadingRecord,
  LibrarySnapshot,
  NoteRecord,
  SyncTombstoneRecord,
  TextPosition,
  WebDavConfig
} from '../model/Models';
import { ErrorText } from './ErrorText';
import { PrivateStore } from './PrivateStore';
import { LibraryStore } from './LibraryStore';
import { StorageIO } from './StorageIO';

const SYNC_ROOT = 'NovelReaderSync/';
const MANIFEST_PATH = `${SYNC_ROOT}manifest.json`;
const CONFIG_FILE = 'webdav.json';

export class DavResponse {
  code: number = 0;
  data: Uint8Array = new Uint8Array(0);
  headers: string = '';
}

interface SyncIdentified {
  syncId: string;
}

class SyncProfile {
  name: string = '默认用户';
  nameUpdatedAt: number = 0;
  avatarHash: string = '';
  avatarUpdatedAt: number = 0;
}

class SyncReaderSettings {
  updatedAt: number = 0;
  textSizeSp: number = 19;
  lineSpacingMultiplier: number = 1.65;
  themeMode: number = 0;
  readMode: number = 1;
  fontMode: number = 0;
  paragraphSpacingDp: number = 0;
  firstLineIndentEm: number = 2;
  pageMarginDp: number = 22;
  pageTurnMode: number = 0;
}

export class SyncBook {
  syncId: string = '';
  contentHash: string = '';
  updatedAt: number = 0;
  title: string = '';
  author: string = '';
  fileType: string = 'txt';
  category: string = '未分类';
  description: string = '';
  totalChapters: number = 0;
  currentChapterIndex: number = 0;
  scrollY: number = 0;
  currentPageIndex: number = 0;
  currentPageStartOffset: number = 0;
  chapterSplitMode: number = 0;
  pinnedAt: number = 0;
  finishedAt: number = 0;
  createdAt: number = 0;
}

class SyncBookmark {
  syncId: string = '';
  bookSyncId: string = '';
  chapterIndex: number = 0;
  pageIndex: number = 0;
  pageStartOffset: number = 0;
  chapterTitle: string = '';
  summary: string = '';
  createdAt: number = 0;
  updatedAt: number = 0;
}

class SyncNote {
  replyTo?: string;
  syncId: string = '';
  bookSyncId: string = '';
  chapterIndex: number = 0;
  pageIndex: number = 0;
  pageStartOffset: number = 0;
  chapterTitle: string = '';
  selectedText: string = '';
  noteText: string = '';
  color: number = 0x66FFE08A;
  createdAt: number = 0;
  updatedAt: number = 0;
}

class SyncFolder {
  syncId: string = '';
  name: string = '';
  pinnedAt: number = 0;
  updatedAt: number = 0;
}

class SyncReadingEvent {
  syncId: string = '';
  date: string = '';
  readingMillis: number = 0;
  createdAt: number = 0;
}

export class SyncTombstone {
  type: string = '';
  syncId: string = '';
  deletedAt: number = 0;
}

export class SyncManifest {
  schema: number = 1;
  deviceId: string = '';
  updatedAt: number = 0;
  profile: SyncProfile = new SyncProfile();
  readerSettings: SyncReaderSettings = new SyncReaderSettings();
  localArchives?: OldBook[];
  books: Array<SyncBook> = new Array<SyncBook>();
  bookmarks: Array<SyncBookmark> = new Array<SyncBookmark>();
  notes: Array<SyncNote> = new Array<SyncNote>();
  folders: Array<SyncFolder> = new Array<SyncFolder>();
  readingEvents: Array<SyncReadingEvent> = new Array<SyncReadingEvent>();
  tombstones: Array<SyncTombstone> = new Array<SyncTombstone>();
}

class ArchiveChapterMeta {
  index: number = 0;
  title: string = '';
  path: string = '';
}

class ArchiveMeta {
  format: number = 1;
  original: string = '';
  cover: string = '';
  chapters: Array<ArchiveChapterMeta> = new Array<ArchiveChapterMeta>();
}

export class ArchiveResult {
  path: string = '';
  sha256: string = '';
}

export type WebDavProgress = (message: string, percent: number) => void;

export class LegacyProgress {
  local: BookRecord;
  remote: SyncBook;
  choice: string = '';
  constructor(local: BookRecord, remote: SyncBook) {
    this.local = local;
    this.remote = remote;
  }

  static pairs(s: LibrarySnapshot, remote: SyncManifest): LegacyProgress[] {
    const result: LegacyProgress[] = [];
    const localIds = new Set<string>(s.books.map((b): string => b.syncId));
    const ids = new Set<string>(remote.books.map((r): string => r.syncId));
    const local = new Map<string,BookRecord | undefined>();
    const candidates = new Map<string,SyncBook | undefined>();
    const gone = new Set<string>();
    for (const t of remote.tombstones) if (t.type === 'book') gone.add(t.syncId);
    for (const t of s.syncTombstones) if (!t.account && t.type === 'book') gone.add(t.syncId);
    for (const b of s.books) {
      if (!b.syncId || ids.has(b.syncId) || gone.has(b.syncId) || b.subscription || !b.downloadComplete ||
        !/^(online-)?(epub|txt)$/.test(b.fileType)) continue;
      const title = b.title.trim();
      if (title) local.set(title,local.has(title) ? undefined : b);
    }
    for (const r of remote.books) {
      if (!r.syncId || localIds.has(r.syncId) || gone.has(r.syncId) || !r.totalChapters ||
        !/^(online-)?(epub|txt)$/.test(r.fileType)) continue;
      const title = r.title.trim();
      if (local.get(title)) candidates.set(title,candidates.has(title) ? undefined : r);
    }
    for (const pair of candidates) {
      const b = local.get(pair[0]);
      if (b && pair[1]) result.push(new LegacyProgress(b,pair[1]));
    }
    return result;
  }

  apply(s: LibrarySnapshot): void {
    if (this.choice === 'separate') return;
    const local = s.books.find((b): boolean => b.syncId === this.local.syncId);
    const remote = s.books.find((b): boolean => b.syncId === this.remote.syncId);
    if (!local || !remote || !['local','remote'].includes(this.choice)) throw new Error('请重新确认同名书进度');
    const source = this.choice === 'remote' ? remote : local;
    const target = this.choice === 'remote' ? local : remote;
    const chapter = source.currentChapterIndex;
    if (!Number.isInteger(chapter) || chapter < 0 || chapter >= target.totalChapters) {
      throw new Error('同名书目录不同，无法对齐进度。请重新预览并选择分开保留');
    }
    target.currentChapterIndex = chapter;
    target.currentPageIndex = source.currentPageIndex;
    target.scrollOffset = source.scrollOffset;
    target.position = new TextPosition();
    target.position.offset = source.position?.offset ?? 0;
    target.finishedAt = source.finishedAt;
    target.syncUpdatedAt = Math.max(Date.now(),target.syncUpdatedAt+1);
    target.updatedAt = target.syncUpdatedAt;
  }
}


export class LegacyReview {
  conflicts: LegacyProgress[] = [];
  comics: string = '';
  account: string = '';
  digest: string = '';
  revision: number = 0;
  summary: string = '';

  assertCurrent(config: WebDavConfig, bytes: Uint8Array | undefined, revision: number): void {
    if (this.account !== CloudIdentity.account(config) || (bytes ? DataCodec.hash(bytes) : '') !== this.digest ||
      this.revision !== revision) throw new Error('账号、云端清单或本机书架已变化，请重新预览');
  }
}

export class WebDavClient {
  private config: WebDavConfig;
  private authorization: string;
  private archive: ArchiveTransfer = new ArchiveTransfer();

  cancelTransfer(): void { this.archive.cancel(); }

  async stream(path:string,file:string,write:boolean): Promise<number> {
    return this.archive.transfer(this.urlFor(path),this.authorization,file,write);
  }

  async fetchArchive(digest:string, file:string): Promise<boolean> {
    if (!/^[0-9a-f]{64}$/.test(digest)) throw new Error('书籍摘要无效');
    this.archive.check();
    const pending = file + '.' + LibraryStore.unique('incoming');
    try {
      const status = await this.stream(SYNC_ROOT+'objects/'+digest+'.zip',pending,false);
      this.archive.check();
      if (status === 404) return false;
      if (status !== 200) throw new Error('正文读取失败， HTTP ' + status);
      await ArchiveTransfer.verify(pending,digest);
      this.archive.check();
      try {
        fs.renameSync(pending,file);
      } catch (e) {
        throw StorageIO.failure('无法保存已校验的正文，已保留原文件',e as Error);
      }
      return true;
    } finally { LibraryStore.deleteRecursively(pending); }
  }

  async publishArchive(digest:string, file:string): Promise<void> {
    await ArchiveTransfer.verify(file,digest);
    const checkFile = file + '.verify-' + LibraryStore.unique('read');
    try {
      if (await this.fetchArchive(digest,checkFile)) return;
      this.archive.check();
      try {
        const code = await this.stream(SYNC_ROOT+'objects/'+digest+'.zip',file,true);
        if ((code < 200 || code >= 300) && code !== 412 && code !== 409) throw new Error('正文上传失败');
      } catch (_) { this.archive.check(); }
      if (!await this.fetchArchive(digest,checkFile)) throw new Error('上传回读失败，未发布清单');
    } finally { LibraryStore.deleteRecursively(checkFile); }
  }

  constructor(config: WebDavConfig) {
    this.config = config;
    const credentials = new util.TextEncoder().encodeInto(`${config.username}:${config.password}`);
    this.authorization = `Basic ${new util.Base64Helper().encodeToStringSync(credentials)}`;
  }

  async test(): Promise<void> {
    const response = await this.request('PROPFIND', '', new Uint8Array(0), '0');
    if (!this.success(response.code)) throw new Error(this.errorMessage('WebDAV 连接失败', response.code));
    const xml = DataCodec.text(response.data);
    if (!/<(?:[\w.-]+:)?multistatus\b[^>]*\bxmlns(?::[\w.-]+)?\s*=\s*['"]DAV:['"]/i.test(xml) ||
      !/<(?:[\w.-]+:)?response\b/i.test(xml)) throw new Error('此地址没有返回 WebDAV 目录，请检查是否填入了网页登录地址');
  }

  async ensureDirectory(path: string, checked?: Set<string>): Promise<void> {
    let current = '';
    const segments = path.split('/');
    for (let index = 0; index < segments.length; index++) {
      if (segments[index].length === 0) {
        continue;
      }
      current += `${segments[index]}/`;
      if (checked?.has(current)) continue;
      const response = await this.request('MKCOL', current, new Uint8Array(0));
      if (response.code === 405) {
        // Collections without an index can return 403/404 to HEAD even when present.
        const existing = await this.request('PROPFIND',current,undefined,'0');
        if (existing.code === 207) { checked?.add(current); continue; }
      }
      if (!this.success(response.code)) {
        throw new Error(this.errorMessage('无法创建同步目录', response.code));
      }
      checked?.add(current);
    }
  }

  async exists(path: string): Promise<boolean> {
    const response = await this.request('HEAD', path);
    if (this.success(response.code)) {
      return true;
    }
    if (response.code === 405) {
      const property = await this.request('PROPFIND', path, new Uint8Array(0), '0');
      return property.code === 207 || this.success(property.code);
    }
    return false;
  }

  async etag(path: string): Promise<string> {
    const response = await this.request('HEAD', path);
    if (response.code === 404) {
      return '';
    }
    if (response.code === 405) {
      const property = await this.request('PROPFIND', path, new Uint8Array(0), '0');
      if (property.code !== 207 && !this.success(property.code)) {
        return '';
      }
      const xml = util.TextDecoder.create('utf-8').decodeToString(property.data);
      const match = xml.match(/<(?:[a-z0-9_-]+:)?getetag[^>]*>([^<]+)<\/(?:[a-z0-9_-]+:)?getetag>/i);
      return match === null ? '' : match[1].replace(/&quot;/g, '"').trim();
    }
    const jsonMatch = response.headers.match(/"etag"\s*:\s*"((?:\\.|[^"])*)"/i);
    if (jsonMatch !== null) {
      return jsonMatch[1].replace(/\\"/g, '"');
    }
    const plainMatch = response.headers.match(/etag\s*[:=]\s*([^\r\n,\x7D]+)/i);
    return plainMatch === null ? '' : plainMatch[1].trim();
  }

  async get(path: string): Promise<Uint8Array | undefined> {
    const response = await this.request('GET', path);
    if (response.code === 404) {
      return undefined;
    }
    if (!this.success(response.code)) {
      throw new Error(this.errorMessage('下载同步数据失败', response.code));
    }
    return response.data;
  }

  async putAtomic(path: string, bytes: Uint8Array, ifMatch: string = ''): Promise<void> {
    if (ifMatch.length > 0) {
      const conditional = await this.request('PUT', path, bytes, '', '', ifMatch);
      if (conditional.code === 412) {
        throw new Error('服务器数据已被另一台设备更新，请重试');
      }
      if (!this.success(conditional.code)) {
        throw new Error(this.errorMessage('发布同步数据失败', conditional.code));
      }
      return;
    }
    const temporary = `${path}.cache-${WebDavSyncService.uuid()}`;
    const staged = await this.request('PUT', temporary, bytes);
    if (!this.success(staged.code)) {
      throw new Error(this.errorMessage('上传同步数据失败', staged.code));
    }
    const destination = this.urlFor(path);
    const moved = await this.request('MOVE', temporary, new Uint8Array(0), '', destination);
    if (this.success(moved.code)) {
      return;
    }
    const direct = await this.request('PUT', path, bytes);
    if (!this.success(direct.code)) {
      throw new Error(this.errorMessage('发布同步数据失败', direct.code));
    }
    try {
      await this.request('DELETE', temporary);
    } catch (error) {
      // The destination is already published; stale cache cleanup is best effort.
      console.warn('同步完成，但服务器临时文件清理失败');
    }
  }

  async request(method: string, path: string, body?: Uint8Array, depth: string = '',
    destination: string = '', ifMatch: string = '', max: number = 100 * 1024 * 1024): Promise<DavResponse> {
    const request = http.createHttp();
    const options: http.HttpRequestOptions = {
      customMethod: method,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      maxRedirects: 0,
      maxLimit: max,
      usingCache: false,
      connectTimeout: 20000,
      readTimeout: 30000
    };
    if (body !== undefined && body.byteLength > 0) {
      options.extraData = body.buffer.slice(body.byteOffset, body.byteOffset + body.byteLength);
    }
    if (destination.length > 0 && ifMatch.length > 0) {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'NovelReader-WebDAV/3.0',
        'Accept': '*/*', 'Accept-Charset': 'utf-8', 'Content-Type': 'application/octet-stream',
        'Destination': destination, 'Overwrite': 'T', 'If-Match': ifMatch
      };
    } else if (destination.length > 0) {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'NovelReader-WebDAV/3.0',
        'Accept': '*/*', 'Accept-Charset': 'utf-8', 'Content-Type': 'application/octet-stream',
        'Destination': destination, 'Overwrite': 'T'
      };
    } else if (ifMatch === '*') {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'Zeroria-HarmonyOS',
        'Content-Type': 'application/octet-stream', 'If-None-Match': '*'
      };
    } else if (ifMatch.length > 0) {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'NovelReader-WebDAV/3.0',
        'Accept': '*/*', 'Accept-Charset': 'utf-8', 'Content-Type': 'application/octet-stream', 'If-Match': ifMatch
      };
    } else if (depth.length > 0) {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'NovelReader-WebDAV/3.0',
        'Accept': '*/*', 'Accept-Charset': 'utf-8', 'Content-Type': 'text/xml; charset=utf-8', 'Depth': depth
      };
    } else {
      options.header = {
        'Authorization': this.authorization, 'User-Agent': 'NovelReader-WebDAV/3.0',
        'Accept': '*/*', 'Accept-Charset': 'utf-8', 'Content-Type': 'application/octet-stream'
      };
    }
    try {
      const response = await request.request(this.urlFor(path), options);
      const output = new DavResponse();
      output.code = response.responseCode;
      output.headers = JSON.stringify(response.header);
      if (response.result instanceof ArrayBuffer) {
        output.data = new Uint8Array(response.result as ArrayBuffer);
      }
      return output;
    } catch (error) {
      throw new Error('WebDAV 网络请求失败，请检查网络、地址和证书');
    } finally {
      request.destroy();
    }
  }

  urlFor(path: string): string {
    if (path.split('/').some((part: string): boolean => part === '..' || part === '.')) throw new Error('云端路径无效');
    const base = CloudIdentity.base(this.config);
    return `${base}${path.split('/').map((part: string): string => encodeURIComponent(part)).join('/')}`;
  }

  private success(code: number): boolean {
    return code >= 200 && code < 300;
  }

  private errorMessage(prefix: string, code: number): string {
    return code === 401 || code === 403 ? `${prefix}：用户名或应用密码错误` : `${prefix}：HTTP ${code}`;
  }
}

export class WebDavSyncService {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  private parseConfig(text: string): WebDavConfig {
    let config: WebDavConfig;
    try {
      config = JSON.parse(text) as WebDavConfig;
    } catch (_) {
      // A JSON parser error may quote part of the saved password.
      throw new Error('WebDAV 配置无法读取，已保留原配置');
    }
    if (!config || typeof config.url !== 'string' || typeof config.password !== 'string' ||
      typeof config.username !== 'string') throw new Error('原配置异常，已保留原配置');
    return config;
  }

  loadConfig(): WebDavConfig {
    const value = PrivateStore.get('dav');
    if (value) return this.parseConfig(value);
    const path = this.configPath();
    if (!StorageIO.exists(path)) return new WebDavConfig();
    const config = this.parseConfig(StorageIO.readText(path));
    this.saveConfig(config);
    return config;
  }

  disconnect(): void {
    // Invalidate automatic work before removing the saved login. A migrated
    // plaintext file must not silently reconnect after a subsequent launch.
    const path = this.configPath();
    PrivateStore.remove('v2.active');
    StorageIO.remove(path);
    PrivateStore.remove('dav');
    if (PrivateStore.get('dav') || CloudIdentity.active()) throw new Error('断开未完成，请重试');
  }

  saveConfig(config: WebDavConfig): void {
    config.url = config.url.trim();
    config.username = config.username.trim();
    config.enabled = config.url.length > 0;
    CloudIdentity.onAccountSaved(config);
    PrivateStore.put('dav', JSON.stringify(config));
    StorageIO.remove(this.configPath());
  }

  async preview(config: WebDavConfig): Promise<LegacyReview> {
    this.validateConfig(config);
    this.onlyLegacy(config);
    const client = new WebDavClient(config);
    await client.test();
    const bytes = await client.get(MANIFEST_PATH);
    const local = LibraryStore.load(this.context);
    const review = new LegacyReview();
    review.account = CloudIdentity.account(config);
    review.revision = local.revision;
    review.digest = bytes ? DataCodec.hash(bytes) : '';
    const other = await client.get(LegacyComics.PATH);
    review.comics = other ? DataCodec.hash(other) : '';
    const comics = new LegacyComics();
    if (!bytes) {
      comics.read(new SyncManifest(),other);
      review.summary = '远端还没有旧版书架。将上传本机所有可同步小说、EPUB 漫画、书签、笔记、个人资料、时长和阅读设置。' + comics.describe(local);
      return review;
    }
    const remote = JSON.parse(DataCodec.json(bytes,16777216)) as SyncManifest;
    if (remote.schema !== 1 || !Array.isArray(remote.books)) throw new Error('云端清单格式不受支持');
    this.normalizeManifest(remote);
    comics.read(remote,other);
    review.conflicts = LegacyProgress.pairs(local,remote);
    const add = remote.books.filter((x: SyncBook): boolean =>
      !local.books.some((b: BookRecord): boolean => b.syncId === x.syncId)).length;
    const removes = remote.tombstones.filter((x: SyncTombstone): boolean =>
      x.type === 'book' && local.books.some((b: BookRecord): boolean => b.syncId === x.syncId &&
        b.syncUpdatedAt <= x.deletedAt)).length;
    review.summary = '本机 ' + local.books.length + ' 本，云端 ' + remote.books.length + ' 本。预计新增 ' + add +
      ' 本，移至恢复区 ' + removes + ' 本。将双向同步小说、EPUB 漫画、书签、笔记、个人资料、时长和阅读设置，自动保留本机恢复点。' + comics.describe(local);
    return review;
  }

  async test(config: WebDavConfig): Promise<void> {
    this.validateConfig(config);
    await new WebDavClient(config).test();
  }

  async sync(config: WebDavConfig, review: LegacyReview, progress?: WebDavProgress): Promise<LibrarySnapshot> {
    this.validateConfig(config);
    this.onlyLegacy(config);
    const client = new WebDavClient(config);
    this.progress(progress, '连接 WebDAV 服务器', 4);
    await client.test();
    const etag = await client.etag(MANIFEST_PATH);
    const remoteBytes = await client.get(MANIFEST_PATH);
    review.assertCurrent(config,remoteBytes,LibraryStore.load(this.context).revision);
    const comics = new LegacyComics();
    const comicTag = await client.etag(LegacyComics.PATH);
    const prior = await client.get(LegacyComics.PATH);
    if ((prior ? DataCodec.hash(prior) : '') !== review.comics) throw new Error('漫画清单已变化，请重新预览');
    if (prior && !comicTag) throw new Error('服务器未提供漫画版本标识，已停止同步');
    let remote = new SyncManifest();
    if (remoteBytes !== undefined && remoteBytes.length > 0) {
      remote = JSON.parse(DataCodec.json(remoteBytes,16777216)) as SyncManifest;
      if (remote.schema !== 1) {
        throw new Error(`不支持的 WebDAV 同步格式：${remote.schema}`);
      }
      this.normalizeManifest(remote);
    }
    comics.read(remote,prior);
    if (remoteBytes && !etag) throw new Error('服务器未提供版本标识，为避免覆盖已停止同步');
    if (remoteBytes && !remoteBytes.length) throw new Error('云端清单为空，已停止同步');
    await client.ensureDirectory(`${SYNC_ROOT}objects/`);
    await client.ensureDirectory(`${SYNC_ROOT}avatars/`);
    await client.ensureDirectory(`${SYNC_ROOT}tmp/`);
    await client.ensureDirectory(`${SYNC_ROOT}history/`);
    let snapshot = LibraryStore.load(this.context);
    review.assertCurrent(config,remoteBytes,snapshot.revision);
    comics.checkLocal(snapshot);
    const choices = LegacyProgress.pairs(snapshot,remote);
    for (const pair of choices) {
      pair.choice = review.conflicts.find((c): boolean => c.local.syncId === pair.local.syncId &&
        c.remote.syncId === pair.remote.syncId)?.choice ?? '';
      if (!['local','remote','separate'].includes(pair.choice)) throw new Error('请先选择同名书进度');
    }
    const checkpoint = LibraryStore.checkpoint(this.context, 'sync', snapshot.revision);
    this.prepareLocal(snapshot, remote.updatedAt === 0);
    this.progress(progress, '合并服务器数据', 18);
    await this.mergeRemote(snapshot, remote, client, progress);
    for (const pair of choices) pair.apply(snapshot);
    await comics.merge(this.context,client,snapshot,remote);
    this.progress(progress, '准备并上传书籍', 52);
    const manifest = await this.buildManifest(snapshot, remote, client, progress);
    this.onlyLegacy(config);
    if (snapshot.revision !== LibraryStore.load(this.context).revision) throw new Error('同步期间书库发生变化，请重试');
    const comicOutput = comics.prepare(manifest);
    const output = new util.TextEncoder().encodeInto(JSON.stringify(manifest));
    if (output.length > 16777216) throw new Error('旧版清单超过 16 MiB，已停止发布');
    if (remoteBytes !== undefined) {
      await client.putAtomic(`${SYNC_ROOT}history/previous-manifest.json`, remoteBytes);
    }
    this.progress(progress, '发布同步清单', 92);
    await comics.publish(client,comicTag,comicOutput);
    await client.putAtomic(MANIFEST_PATH, output, etag || '*');
    const published = await client.get(MANIFEST_PATH);
    if (!published || !DataCodec.equal(output,published)) throw new Error('云端回读与上传清单不同，已保留本机版本，请重新预览');
    LibraryStore.commit(this.context, snapshot, 'sync', checkpoint);
    config.lastSyncAt = Date.now();
    config.lastStatus = '同步完成';
    config.enabled = true;
    this.saveConfig(config);
    this.progress(progress, '同步完成', 100);
    snapshot = LibraryStore.load(this.context);
    return snapshot;
  }

  private async mergeRemote(snapshot: LibrarySnapshot, manifest: SyncManifest, client: WebDavClient,
    progress?: WebDavProgress): Promise<void> {
    this.mergeAndApplyTombstones(snapshot, manifest.tombstones);
    if (manifest.readerSettings !== undefined && manifest.readerSettings.updatedAt > snapshot.settingsUpdatedAt) {
      snapshot.settings.textSize = manifest.readerSettings.textSizeSp;
      snapshot.settings.lineHeight = manifest.readerSettings.lineSpacingMultiplier;
      snapshot.settings.themeMode = manifest.readerSettings.themeMode;
      snapshot.settings.firstLineIndent = manifest.readerSettings.firstLineIndentEm;
      snapshot.settings.pageMargin = manifest.readerSettings.pageMarginDp;
      snapshot.settings.readMode = manifest.readerSettings.readMode === 0 ? 0 : 1;
      snapshot.settingsUpdatedAt = manifest.readerSettings.updatedAt;
    }
    if (manifest.profile !== undefined && manifest.profile.nameUpdatedAt > snapshot.profileUpdatedAt) {
      snapshot.userName = manifest.profile.name;
      snapshot.profileUpdatedAt = manifest.profile.nameUpdatedAt;
    }
    if (manifest.profile !== undefined && manifest.profile.avatarUpdatedAt > snapshot.avatarUpdatedAt) {
      const remoteHash = manifest.profile.avatarHash ?? '';
      if (remoteHash.length === 0) {
        snapshot.avatarPath = '';
        snapshot.avatarHash = '';
        snapshot.avatarUpdatedAt = manifest.profile.avatarUpdatedAt;
      } else if (remoteHash !== snapshot.avatarHash || snapshot.avatarPath.length === 0 || !StorageIO.exists(snapshot.avatarPath)) {
        if (!/^[0-9a-f]{64}$/i.test(remoteHash)) throw new Error('头像摘要无效');
        const avatarBytes = await client.get(`${SYNC_ROOT}avatars/${remoteHash}`);
        if (avatarBytes !== undefined && avatarBytes.length > 0) {
          const avatarDir = `${this.context.filesDir}/avatars`;
          LibraryStore.ensureDirectory(avatarDir);
          const localAvatar = `${avatarDir}/avatar_${remoteHash.substring(0, 12) + WebDavSyncService.uuid()}.img`;
          try {
            this.writeBytes(localAvatar, avatarBytes);
            if ((await hash.hash(localAvatar, 'sha256')).toLowerCase() !== remoteHash.toLowerCase()) {
              throw new Error('头像校验失败');
            }
          } catch (e) {
            try { StorageIO.remove(localAvatar); }
            catch (_) { console.warn('同步头像校验失败，临时文件清理失败'); }
            throw StorageIO.failure('头像写入或校验失败，已保留原头像',e as Error);
          }
          snapshot.avatarPath = localAvatar;
          snapshot.avatarHash = remoteHash;
          snapshot.avatarUpdatedAt = manifest.profile.avatarUpdatedAt;
        }
      }
    }
    for (let index = 0; index < manifest.books.length; index++) {
      const remote = manifest.books[index];
      if (!/^((online-)?(txt|epub)|epub-comic)$/.test(remote.fileType)) continue;
      if (this.isDeleted(snapshot, 'book', remote.syncId, remote.updatedAt)) {
        continue;
      }
      let local = snapshot.books.find((book: BookRecord): boolean => book.syncId === remote.syncId);
      if (local && (!this.legacyBook(local) || (local.fileType === 'epub-comic') !== (remote.fileType === 'epub-comic'))) {
        throw new Error('云端书籍类型已变化，保留本机版本');
      }
      if (local === undefined) {
        this.progress(progress, `恢复书籍 ${remote.title}`, 20 + Math.min(28, index * 28 / Math.max(1, manifest.books.length)));
        local = await this.restoreRemoteBook(remote, client);
        snapshot.books.push(local);
      } else if (remote.updatedAt >= local.syncUpdatedAt) {
        const previousContentHash = local.syncContentHash;
        local.syncId = remote.syncId;
        this.applyRemoteBook(remote, local);
        if (remote.contentHash.length > 0 && (previousContentHash !== remote.contentHash || !local.chapterFilePath ||
          !StorageIO.exists(local.chapterFilePath))) {
          await this.replaceBookPayload(local, remote, client);
        }
      }
    }
    this.mergeRemoteBookmarks(snapshot, manifest.bookmarks);
    this.mergeRemoteNotes(snapshot, manifest.notes);
    this.mergeRemoteReading(snapshot, manifest.readingEvents);
  }

  private async buildManifest(snapshot: LibrarySnapshot, previous: SyncManifest, client: WebDavClient,
    progress?: WebDavProgress): Promise<SyncManifest> {
    // Preserve extension keys, unrecognised rows and remote-only annotations from legacy peers.
    const manifest = JSON.parse(JSON.stringify(previous)) as SyncManifest;
    manifest.books = [];
    manifest.bookmarks = [];
    manifest.notes = [];
    manifest.readingEvents = [];
    manifest.deviceId = snapshot.syncDeviceId;
    manifest.updatedAt = Date.now();
    manifest.profile.name = snapshot.userName;
    manifest.profile.nameUpdatedAt = snapshot.profileUpdatedAt;
    if (snapshot.avatarUpdatedAt >= previous.profile.avatarUpdatedAt) {
      if (snapshot.avatarHash.length > 0) {
        if (!/^[a-f0-9]{64}$/i.test(snapshot.avatarHash)) throw new Error('本机头像摘要无效');
        const remoteAvatarPath = `${SYNC_ROOT}avatars/${snapshot.avatarHash}`;
        if (!(await client.exists(remoteAvatarPath))) {
          if (!snapshot.avatarPath || !StorageIO.exists(snapshot.avatarPath)) {
            throw new Error('本机头像文件缺失，请重新选择头像');
          }
          const bytes = this.readBytes(snapshot.avatarPath,100 * 1024 * 1024);
          if (!bytes.length || DataCodec.hash(bytes) !== snapshot.avatarHash.toLowerCase()) {
            throw new Error('本机头像已变化，已停止上传');
          }
          await client.putAtomic(remoteAvatarPath, bytes);
        }
      }
      manifest.profile.avatarHash = snapshot.avatarHash;
      manifest.profile.avatarUpdatedAt = snapshot.avatarUpdatedAt;
    } else {
      manifest.profile.avatarHash = previous.profile.avatarHash;
      manifest.profile.avatarUpdatedAt = previous.profile.avatarUpdatedAt;
    }
    manifest.readerSettings.updatedAt = snapshot.settingsUpdatedAt;
    manifest.readerSettings.textSizeSp = snapshot.settings.textSize;
    manifest.readerSettings.lineSpacingMultiplier = snapshot.settings.lineHeight;
    manifest.readerSettings.themeMode = snapshot.settings.themeMode;
    manifest.readerSettings.readMode = snapshot.settings.readMode === 0 ? 0 : 1;
    manifest.readerSettings.fontMode = previous.readerSettings.fontMode;
    manifest.readerSettings.paragraphSpacingDp = previous.readerSettings.paragraphSpacingDp;
    manifest.readerSettings.firstLineIndentEm = snapshot.settings.firstLineIndent;
    manifest.readerSettings.pageMarginDp = snapshot.settings.pageMargin;
    manifest.readerSettings.pageTurnMode = previous.readerSettings.pageTurnMode;
    manifest.tombstones = this.mergedTombstones(previous.tombstones, snapshot.syncTombstones.filter((t): boolean => !t.account));
    manifest.folders = previous.folders;
    for (let index = 0; index < snapshot.books.length; index++) {
      const book = snapshot.books[index];
      if (book.downloadComplete === false || !this.legacyBook(book)) continue;
      if (!/^[0-9a-f]{64}$/i.test(book.syncContentHash) || !(await client.exists(`${SYNC_ROOT}objects/${book.syncContentHash}.zip`))) {
        const archive = await this.createArchive(book);
        try {
          await client.publishArchive(archive.sha256,archive.path);
          book.syncContentHash = archive.sha256;
        } finally { LibraryStore.deleteRecursively(archive.path); }
      }
      manifest.books.push(this.bookToSync(book));
      this.progress(progress, `上传书籍 ${index + 1}/${snapshot.books.length}`,
        52 + Math.min(34, (index + 1) * 34 / Math.max(1, snapshot.books.length)));
    }
    snapshot.bookmarks.forEach((bookmark: BookmarkRecord): void => {
      const book = snapshot.books.find((item: BookRecord): boolean => item.id === bookmark.bookId);
      if (book !== undefined && book.downloadComplete !== false && this.legacyBook(book)) {
        manifest.bookmarks.push(this.bookmarkToSync(bookmark, book.syncId));
      }
    });
    snapshot.notes.forEach((note: NoteRecord): void => {
      const book = snapshot.books.find((item: BookRecord): boolean => item.id === note.bookId);
      if (book !== undefined && book.downloadComplete !== false && this.legacyBook(book)) {
        manifest.notes.push(this.noteToSync(note, book));
      }
    });
    snapshot.dailyReading.forEach((daily: DailyReadingRecord): void => {
      if (snapshot.cloudOwners[daily.syncId]) return;
      const event = new SyncReadingEvent();
      event.syncId = daily.syncId;
      event.date = daily.date;
      event.readingMillis = daily.readingMillis;
      event.createdAt = daily.createdAt;
      manifest.readingEvents.push(event);
    });
    this.retain(manifest.books,previous.books);
    this.retain(manifest.bookmarks,previous.bookmarks);
    this.retain(manifest.notes,previous.notes);
    this.retain(manifest.readingEvents,previous.readingEvents);
    return manifest;
  }

  private retain<T extends SyncIdentified>(out: T[], prior: T[]): void {
    const positions = new Map<string,number>();
    out.forEach((row: T,i: number): void => { positions.set(row.syncId,i); });
    prior.forEach((row: T): void => {
      const at = positions.get(row.syncId);
      if (at === undefined) out.push(row);
      else {
        const fields = JSON.parse(JSON.stringify(out[at])) as Record<string,Object>;
        const old = JSON.parse(JSON.stringify(row)) as Record<string,Object>;
        Object.keys(old).forEach((key: string): void => { if (fields[key] === undefined) fields[key] = old[key]; });
        out[at] = JSON.parse(JSON.stringify(fields)) as T;
      }
    });
  }

  async createArchive(book: BookRecord): Promise<ArchiveResult> {
    const root = `${this.context.cacheDir}/sync-${WebDavSyncService.uuid()}`;
    LibraryStore.ensureDirectory(root);
    const zipPath = this.context.cacheDir + '/book-' + WebDavSyncService.uuid() + '.zip';
    try {
      const meta = new ArchiveMeta();
      if(book.coverPath && book.coverPath.startsWith(this.context.filesDir+'/') && !book.coverPath.includes('/../') && fs.accessSync(book.coverPath)){
        LibraryStore.ensureDirectory(root+'/payload/cover')
        meta.cover='payload/cover/cover.jpg'
        fs.copyFileSync(book.coverPath,root+'/'+meta.cover)
      }
      const chapters = LibraryStore.loadChapters(book);
      if(!chapters.length || chapters.length !== book.totalChapters || !book.downloadComplete)throw new Error('没有完整可同步的章节')
      if(book.originalFilePath.startsWith(this.context.filesDir+'/novelreader/books/') &&
         !book.originalFilePath.includes('..') && fs.accessSync(book.originalFilePath)){
        LibraryStore.ensureDirectory(root+'/payload/original')
        meta.original='payload/original/book.'+(book.fileType.includes('epub')?'epub':'txt')
        fs.copyFileSync(book.originalFilePath,root+'/'+meta.original)
      }
      chapters.forEach((chapter: ChapterRecord, index: number): void => {
        const directory = `${root}/payload/chapters/${index.toString().padStart(5, '0')}`;
        LibraryStore.ensureDirectory(directory);
        const folder = 'payload/chapters/' + index.toString().padStart(5, '0') + '/';
        let relative = folder + 'chapter.txt';
        if (chapter.content.startsWith('image:')) {
          const path = chapter.content.slice(6);
          if (book.fileType !== 'epub-comic' || !path.startsWith(LibraryStore.rootDir(this.context) + '/books/') ||
            path.includes('..') || !fs.accessSync(path) || fs.lstatSync(path).isSymbolicLink()) throw new Error('漫画页文件缺失');
          const ext = ComicArchive.checkImage(this.readBytes(path));
          if (!ext) throw new Error('漫画页类型无效');
          relative = folder + 'page.' + ext;
          fs.copyFileSync(path,root + '/' + relative);
        } else {
          if (!chapter.content.trim()) throw new Error('存在空白章节，已取消上传');
          this.writeText(root + '/' + relative,chapter.content);
        }
        const item = new ArchiveChapterMeta();
        item.index = index;
        item.title = chapter.title;
        item.path = relative;
        meta.chapters.push(item);
      });
      if (book.fileType === 'epub-comic' && !meta.original) throw new Error('EPUB 漫画原件缺失，请先重新关联');
      this.writeText(`${root}/book.json`, JSON.stringify(meta));
      // System compressFiles strips the selected folder name. Preserve the exact
      // payload/ paths referenced by the Android and HarmonyOS book.json readers.
      const names = meta.chapters.map((c: ArchiveChapterMeta): string => c.path);
      if (meta.original) names.push(meta.original);
      if (meta.cover) names.push(meta.cover);
      names.push('book.json');
      OnlineBookExporter.writeCloudPayload(zipPath,root,names);
      const actual = ArchiveGuard.check(zipPath,536870912,60000,undefined,104857600);
      if (names.length !== actual.length || names.some((name: string,i: number): boolean => name !== actual[i])) {
        throw new Error('云端书籍打包不完整，未上传');
      }
      const output = new ArchiveResult();
      output.path = zipPath;
      output.sha256 = (await hash.hash(zipPath, 'sha256')).toLowerCase();
      return output;
    } catch (error) {
      LibraryStore.deleteRecursively(zipPath);
      throw new Error((error as Error).message || '准备同步文件失败');
    } finally {
      LibraryStore.deleteRecursively(root);
    }
  }

  private async restoreRemoteBook(remote: SyncBook, client: WebDavClient): Promise<BookRecord> {
    const book = new BookRecord();
    book.id = `${Date.now()}_sync_${Math.floor(Math.random() * 100000)}`;
    book.syncId = remote.syncId;
    const directory = LibraryStore.bookDirectory(this.context, book.id);
    book.chapterFilePath = `${directory}/chapters.json`;
    this.applyRemoteBook(remote, book);
    await this.replaceBookPayload(book, remote, client);
    return book;
  }

  private async replaceBookPayload(book: BookRecord, remote: SyncBook, client: WebDavClient): Promise<void> {
    if (!/^[a-f0-9]{64}$/i.test(remote.contentHash)) throw new Error('云端正文摘要无效');
    const file = this.context.cacheDir + '/' + LibraryStore.unique('legacy') + '.zip';
    try {
      if (!await client.fetchArchive(remote.contentHash.toLowerCase(),file)) throw new Error('服务器缺少书籍文件');
      await this.unpackFile(book,remote,file,true);
    } finally { LibraryStore.deleteRecursively(file); }
  }

  async unpack(book: BookRecord, remote: SyncBook, bytes: Uint8Array, legacy: boolean = false): Promise<void> {
    const file = this.context.cacheDir + '/' + LibraryStore.unique('restore') + '.zip';
    if (bytes.length > ArchiveTransfer.LIMIT || DataCodec.hash(bytes) !== remote.contentHash.toLowerCase()) {
      throw new Error('正文过大或文件摘要不匹配');
    }
    try {
      this.writeBytes(file,bytes);
      await this.unpackFile(book,remote,file,legacy);
    } finally { LibraryStore.deleteRecursively(file); }
  }

  async unpackFile(book: BookRecord, remote: SyncBook, zipPath: string, legacy: boolean = false): Promise<void> {
    await ArchiveTransfer.verify(zipPath,remote.contentHash.toLowerCase());
    const dir = this.context.cacheDir + '/restore-' + WebDavSyncService.uuid();
    const generation = LibraryStore.generation(this.context,book.id);
    LibraryStore.ensureDirectory(dir);
    try {
      const sizes = new Map<string, number>();
      const entries = ArchiveGuard.check(zipPath,536870912,60000,sizes,104857600);
      let expanded = 0;
      sizes.forEach((n: number): void => { expanded += n; });
      ComicArchive.space(dir,expanded * 2);
      if (!legacy && !entries.includes('book.json')) throw new Error('同步书籍包根目录缺少 book.json');
      await zlib.decompressFile(zipPath,dir);
      const metaPath = legacy ? this.findFile(dir,'book.json') : dir + '/book.json';
      if (!metaPath || !fs.accessSync(metaPath)) throw new Error('同步书籍包缺少 book.json');
      const meta = JSON.parse(DataCodec.json(this.readBytes(metaPath,8 * 1024 * 1024),8 * 1024 * 1024)) as ArchiveMeta;
      const root = metaPath.substring(0,metaPath.length - 'book.json'.length);
      if (meta.format !== 1 || !Array.isArray(meta.chapters) || !meta.chapters.length ||
        meta.chapters.length !== remote.totalChapters || meta.chapters.length > 50000) throw new Error('云端目录和章节数不符');
      // 1.3.0's system ZIP writer could drop precisely the payload/ prefix. Accept
      // that layout only for a verified legacy book, and rebuild it before publishing.
      const oldLayout = legacy && entries.includes('book.json') && entries.length ===
        1 + meta.chapters.length + (meta.original ? 1 : 0) + (meta.cover ? 1 : 0) &&
        entries.every((n: string): boolean => /^(?:book\.json|chapters\/\d{5}\/chapter\.txt|original\/book\.(?:epub|txt)|cover\/cover\.jpg)$/.test(n));
      const names = new Set<string>();
      const pathOf = (name: string): string => {
        if (!name || !name.startsWith('payload/') || !ArchiveGuard.validPath(name) || names.has(name)) {
          throw new Error('云端文件名无效或重复');
        }
        names.add(name);
        const path = root + (oldLayout ? name.slice('payload/'.length) : name);
        if (path === metaPath || !fs.accessSync(path)) throw new Error('云端书籍包文件缺失');
        const stat = fs.lstatSync(path);
        if (!stat.isFile() || stat.isSymbolicLink() || !stat.size ||
          stat.size !== sizes.get(path.slice(dir.length + 1))) throw new Error('云端书籍文件不完整');
        return path;
      };
      const chapters: ChapterRecord[] = [];
      for (const item of meta.chapters) {
        if (item.index !== chapters.length || typeof item.title !== 'string') throw new Error('云端章节序号不连续');
        const path = pathOf(item.path);
        const content = this.readBytes(path);
        const ext = ComicArchive.checkImage(content);
        if (remote.fileType === 'epub-comic' && ext) {
          const page = generation + '/p' + item.index + '.' + ext;
          await ComicArchive.dimensions(path);
          fs.copyFileSync(path,page);
          chapters.push(new ChapterRecord(item.title,'image:' + page));
        } else {
          const text = DataCodec.text(content);
          if (!text.trim() || text.startsWith('image:')) throw new Error('章节为空或引用了外部文件');
          chapters.push(new ChapterRecord(item.title,text));
        }
      }
      if (remote.fileType === 'epub-comic' && !meta.original) throw new Error('缺少漫画 EPUB 原件');
      let original = '';
      let cover: string | undefined = undefined;
      if (meta.original) {
        original = generation + '/original.' + (remote.fileType.includes('epub') ? 'epub' : 'txt');
        fs.copyFileSync(pathOf(meta.original),original);
      }
      if (meta.cover) {
        const from = pathOf(meta.cover);
        if (fs.statSync(from).size > 12582912) throw new Error('封面过大');
        cover = generation + '/cover.jpg';
        fs.copyFileSync(from,cover);
      }
      const chapterPath = generation + '/chapters.json';
      LibraryStore.saveChapters(chapterPath,chapters);
      // A replacement is one generation. Never export the old edition as the
      // original of the new one. The previous paths remain in the recovery point.
      book.originalFilePath = original;
      book.coverPath = cover;
      book.chapterFilePath = chapterPath;
      book.totalChapters = chapters.length;
      book.syncContentHash = oldLayout || metaPath !== dir + '/book.json' ? '' : remote.contentHash;
    } catch (err) {
      LibraryStore.deleteRecursively(generation);
      throw new Error((err as Error).message || '书籍包校验失败，已保留原书');
    } finally {
      LibraryStore.deleteRecursively(dir);
    }
  }

  private mergeRemoteBookmarks(snapshot: LibrarySnapshot, items: Array<SyncBookmark>): void {
    items.forEach((remote: SyncBookmark): void => {
      if (this.isDeleted(snapshot, 'bookmark', remote.syncId, remote.updatedAt)) {
        return;
      }
      const book = snapshot.books.find((item: BookRecord): boolean => item.syncId === remote.bookSyncId);
      if (book === undefined) {
        return;
      }
      let local = snapshot.bookmarks.find((item: BookmarkRecord): boolean => item.syncId === remote.syncId);
      if (local !== undefined && local.updatedAt > remote.updatedAt) {
        return;
      }
      if (local === undefined) {
        local = new BookmarkRecord();
        local.id = `${Date.now()}_sync_bookmark_${snapshot.bookmarks.length}`;
        snapshot.bookmarks.push(local);
      }
      local.syncId = remote.syncId;
      local.bookId = book.id;
      local.chapterIndex = remote.chapterIndex;
      local.pageIndex = remote.pageIndex;
      local.scrollOffset = remote.pageStartOffset;
      local.chapterTitle = remote.chapterTitle;
      local.summary = remote.summary;
      local.createdAt = remote.createdAt;
      local.updatedAt = remote.updatedAt;
    });
  }

  private mergeAndApplyTombstones(snapshot: LibrarySnapshot, remoteItems: Array<SyncTombstone>): void {
    remoteItems.forEach((remote: SyncTombstone): void => {
      const existing = snapshot.syncTombstones.find((item: SyncTombstoneRecord): boolean =>
        !item.account && item.type === remote.type && item.syncId === remote.syncId);
      if (existing === undefined) {
        const item = new SyncTombstoneRecord();
        item.type = remote.type;
        item.syncId = remote.syncId;
        item.deletedAt = remote.deletedAt;
        snapshot.syncTombstones.push(item);
      } else if (remote.deletedAt > existing.deletedAt) {
        existing.deletedAt = remote.deletedAt;
      }
    });
    snapshot.syncTombstones.forEach((item: SyncTombstoneRecord): void => {
      if (item.account) return;
      if (item.type === 'book') {
        const removedBooks = snapshot.books.filter((book: BookRecord): boolean => (this.legacyBook(book) || LegacyComics.eligible(book)) && book.syncId === item.syncId &&
          book.syncUpdatedAt <= item.deletedAt);
        const removedIds = removedBooks.map((book: BookRecord): string => book.id);
        // Files remain reachable from the recovery index until explicit cleanup.
        snapshot.books = snapshot.books.filter((book: BookRecord): boolean => !(this.legacyBook(book) || LegacyComics.eligible(book)) || book.syncId !== item.syncId ||
          book.syncUpdatedAt > item.deletedAt);
        snapshot.bookmarks = snapshot.bookmarks.filter((bookmark: BookmarkRecord): boolean =>
          removedIds.indexOf(bookmark.bookId) < 0);
        snapshot.notes = snapshot.notes.filter((note: NoteRecord): boolean => removedIds.indexOf(note.bookId) < 0);
      } else if (item.type === 'bookmark') {
        snapshot.bookmarks = snapshot.bookmarks.filter((bookmark: BookmarkRecord): boolean =>
          bookmark.syncId !== item.syncId || bookmark.updatedAt > item.deletedAt);
      } else if (item.type === 'note') {
        snapshot.notes = snapshot.notes.filter((note: NoteRecord): boolean =>
          note.syncId !== item.syncId || note.updatedAt > item.deletedAt);
      } else if (item.type === 'reading') {
        snapshot.dailyReading = snapshot.dailyReading.filter((daily: DailyReadingRecord): boolean =>
          daily.syncId !== item.syncId || daily.createdAt > item.deletedAt);
      }
    });
  }

  private mergedTombstones(remoteItems: Array<SyncTombstone>, localItems: Array<SyncTombstoneRecord>): Array<SyncTombstone> {
    const output = remoteItems.slice();
    localItems.forEach((local: SyncTombstoneRecord): void => {
      const existing = output.find((item: SyncTombstone): boolean => item.type === local.type && item.syncId === local.syncId);
      if (existing === undefined) {
        const item = new SyncTombstone();
        item.type = local.type;
        item.syncId = local.syncId;
        item.deletedAt = local.deletedAt;
        output.push(item);
      } else if (local.deletedAt > existing.deletedAt) {
        existing.deletedAt = local.deletedAt;
      }
    });
    return output;
  }

  private isDeleted(snapshot: LibrarySnapshot, type: string, syncId: string, changedAt: number): boolean {
    const tombstone = snapshot.syncTombstones.find((item: SyncTombstoneRecord): boolean =>
      !item.account && item.type === type && item.syncId === syncId);
    return tombstone !== undefined && tombstone.deletedAt >= changedAt;
  }

  private mergeRemoteNotes(snapshot: LibrarySnapshot, items: Array<SyncNote>): void {
    items.forEach((remote: SyncNote): void => {
      if (this.isDeleted(snapshot, 'note', remote.syncId, remote.updatedAt)) {
        return;
      }
      const book = snapshot.books.find((item: BookRecord): boolean => item.syncId === remote.bookSyncId);
      if (book === undefined) {
        return;
      }
      let local = snapshot.notes.find((item: NoteRecord): boolean => item.syncId === remote.syncId);
      if (local !== undefined && local.updatedAt > remote.updatedAt) {
        return;
      }
      if (local === undefined) {
        local = new NoteRecord();
        local.id = `${Date.now()}_sync_note_${snapshot.notes.length}`;
        snapshot.notes.push(local);
      }
      local.syncId = remote.syncId;
      local.bookId = book.id;
      local.chapterIndex = remote.chapterIndex;
      local.paragraphIndex = 0;
      local.selectedText = remote.selectedText;
      local.noteText = remote.noteText;
      local.replyTo = remote.replyTo;
      local.color = this.androidColorToHex(remote.color);
      local.createdAt = remote.createdAt;
      local.updatedAt = remote.updatedAt;
      const chapters = LibraryStore.loadChapters(book);
      if (remote.chapterIndex >= 0 && remote.chapterIndex < chapters.length && remote.selectedText.length > 0) {
        const paragraphs = chapters[remote.chapterIndex].content.replace(/\r\n/g, '\n').replace(/\r/g, '\n')
          .split(/\n+/).map((value: string): string => value.trim()).filter((value: string): boolean => value.length > 0);
        for (let index = 0; index < paragraphs.length; index++) {
          const start = paragraphs[index].indexOf(remote.selectedText);
          if (start >= 0) {
            local.paragraphIndex = index;
            // Let the reader derive canonical chapter offsets from the paragraph.
            local.textStartOffset = -1;
            local.textEndOffset = -1;
            break;
          }
        }
      }
    });
  }

  private mergeRemoteReading(snapshot: LibrarySnapshot, events: Array<SyncReadingEvent>): void {
    events.forEach((event: SyncReadingEvent): void => {
      if (this.isDeleted(snapshot, 'reading', event.syncId, event.createdAt)) {
        return;
      }
      const synchronized = snapshot.dailyReading.find((item: DailyReadingRecord): boolean => item.syncId === event.syncId);
      if (synchronized !== undefined) {
        synchronized.readingMillis = Math.max(synchronized.readingMillis, event.readingMillis);
        return;
      }
      const existing = snapshot.dailyReading.find((item: DailyReadingRecord): boolean => item.date === event.date && item.syncId.length === 0);
      if (existing !== undefined) {
        existing.syncId = event.syncId;
        existing.readingMillis = Math.max(existing.readingMillis, event.readingMillis);
        existing.createdAt = event.createdAt;
      } else {
        const daily = new DailyReadingRecord(event.date, event.readingMillis);
        daily.syncId = event.syncId;
        daily.createdAt = event.createdAt;
        snapshot.dailyReading.push(daily);
      }
    });
  }

  private prepareLocal(snapshot: LibrarySnapshot, initializeMetadata: boolean): void {
    const now = Date.now();
    if (snapshot.syncDeviceId.length === 0) {
      snapshot.syncDeviceId = WebDavSyncService.uuid();
    }
    if (snapshot.profileUpdatedAt === 0 && initializeMetadata) {
      snapshot.profileUpdatedAt = now;
    }
    if (snapshot.settingsUpdatedAt === 0 && initializeMetadata) {
      snapshot.settingsUpdatedAt = now;
    }
    if (snapshot.syncTombstones === undefined) {
      snapshot.syncTombstones = new Array<SyncTombstoneRecord>();
    }
    snapshot.books.forEach((book: BookRecord): void => {
      if (book.syncId === undefined || book.syncId.length === 0) {
        book.syncId = WebDavSyncService.uuid();
      }
      if (book.syncContentHash === undefined) {
        book.syncContentHash = '';
      }
      if (book.syncUpdatedAt === undefined || book.syncUpdatedAt === 0) {
        book.syncUpdatedAt = book.updatedAt > 0 ? book.updatedAt : now;
      }
    });
    snapshot.bookmarks.forEach((bookmark: BookmarkRecord): void => {
      if (bookmark.syncId === undefined || bookmark.syncId.length === 0) {
        bookmark.syncId = WebDavSyncService.uuid();
      }
      if (bookmark.updatedAt === undefined || bookmark.updatedAt === 0) {
        bookmark.updatedAt = bookmark.createdAt > 0 ? bookmark.createdAt : now;
      }
    });
    snapshot.notes.forEach((note: NoteRecord): void => {
      if (note.syncId === undefined || note.syncId.length === 0) {
        note.syncId = WebDavSyncService.uuid();
      }
    });
    snapshot.dailyReading.forEach((daily: DailyReadingRecord): void => {
      if (daily.syncId === undefined || daily.syncId.length === 0) {
        daily.syncId = WebDavSyncService.uuid();
      }
      if (daily.createdAt === undefined || daily.createdAt === 0) {
        daily.createdAt = now;
      }
    });
  }

  private applyRemoteBook(remote: SyncBook, local: BookRecord): void {
    local.title = remote.title;
    local.author = remote.author;
    local.fileType = remote.fileType;
    local.category = remote.category;
    local.description = remote.description;
    local.totalChapters = remote.totalChapters;
    local.currentChapterIndex = remote.currentChapterIndex;
    local.position = new TextPosition();
    local.position.offset = Math.max(0, remote.currentPageStartOffset ?? 0);
    local.scrollOffset = remote.scrollY;
    local.currentPageIndex = remote.currentPageIndex;
    local.pinnedAt = remote.pinnedAt;
    local.finishedAt = remote.finishedAt;
    local.createdAt = remote.createdAt;
    local.updatedAt = remote.updatedAt;
    local.syncUpdatedAt = remote.updatedAt;
    local.syncContentHash = remote.contentHash;
  }

  private legacyBook(book: BookRecord): boolean {
    return !book.subscription && /^((online-)?(txt|epub)|epub-comic)$/.test(book.fileType.toLowerCase());
  }

  private bookToSync(book: BookRecord): SyncBook {
    const item = new SyncBook();
    item.syncId = book.syncId;
    item.contentHash = book.syncContentHash;
    item.updatedAt = book.syncUpdatedAt;
    item.title = book.title;
    item.author = book.author;
    item.fileType = book.fileType;
    item.category = book.category;
    item.description = book.description;
    item.totalChapters = book.totalChapters;
    item.currentChapterIndex = book.currentChapterIndex;
    item.scrollY = Math.floor(book.scrollOffset);
    item.currentPageIndex = book.currentPageIndex;
    item.currentPageStartOffset = book.position?.offset ?? 0;
    item.pinnedAt = book.pinnedAt;
    item.finishedAt = book.finishedAt;
    item.createdAt = book.createdAt;
    return item;
  }

  private bookmarkToSync(bookmark: BookmarkRecord, bookSyncId: string): SyncBookmark {
    const item = new SyncBookmark();
    item.syncId = bookmark.syncId;
    item.bookSyncId = bookSyncId;
    item.chapterIndex = bookmark.chapterIndex;
    item.pageIndex = bookmark.pageIndex;
    item.pageStartOffset = Math.floor(bookmark.scrollOffset);
    item.chapterTitle = bookmark.chapterTitle;
    item.summary = bookmark.summary;
    item.createdAt = bookmark.createdAt;
    item.updatedAt = bookmark.updatedAt;
    return item;
  }

  private noteToSync(note: NoteRecord, book: BookRecord): SyncNote {
    const item = new SyncNote();
    item.syncId = note.syncId;
    item.bookSyncId = book.syncId;
    item.chapterIndex = note.chapterIndex;
    item.pageStartOffset = Math.max(0, note.textStartOffset);
    item.selectedText = note.selectedText;
    item.noteText = note.noteText;
    item.replyTo = note.replyTo;
    item.color = this.hexToAndroidColor(note.color);
    const chapters = LibraryStore.loadChapters(book);
    if (note.chapterIndex >= 0 && note.chapterIndex < chapters.length) {
      item.chapterTitle = chapters[note.chapterIndex].title;
    }
    item.createdAt = note.createdAt;
    item.updatedAt = note.updatedAt;
    return item;
  }

  private normalizeManifest(manifest: SyncManifest): void {
    if (manifest.books === undefined) manifest.books = new Array<SyncBook>();
    if (manifest.bookmarks === undefined) manifest.bookmarks = new Array<SyncBookmark>();
    if (manifest.notes === undefined) manifest.notes = new Array<SyncNote>();
    if (manifest.folders === undefined) manifest.folders = new Array<SyncFolder>();
    if (manifest.readingEvents === undefined) manifest.readingEvents = new Array<SyncReadingEvent>();
    if (manifest.tombstones === undefined) manifest.tombstones = new Array<SyncTombstone>();
    if (manifest.profile === undefined) manifest.profile = new SyncProfile();
    if (manifest.readerSettings === undefined) manifest.readerSettings = new SyncReaderSettings();
  }

  private onlyLegacy(config: WebDavConfig): void {
    if (CloudIdentity.chosen(CloudIdentity.account(config))) throw new Error('此账号已启用云端书架。旧清单已保留，请在云端书架同步。');
  }

  private validateConfig(config: WebDavConfig): void {
    CloudIdentity.base(config);
    if (!/^https?:\/\//i.test(config.url.trim())) {
      throw new Error('请输入完整的 http:// 或 https:// WebDAV 地址');
    }
    if (config.username.trim().length === 0 || config.password.length === 0) {
      throw new Error('请输入用户名和应用密码');
    }
  }

  private configPath(): string {
    const root = `${this.context.filesDir}/novelreader`;
    LibraryStore.ensureDirectory(root);
    return `${root}/${CONFIG_FILE}`;
  }


  readBytes(path: string, max: number = ArchiveTransfer.LIMIT): Uint8Array {
    return StorageIO.using<Uint8Array>(path, fs.OpenMode.READ_ONLY, (file: fs.File): Uint8Array => {
      try {
        const size = fs.statSync(file.fd).size;
        if (!Number.isSafeInteger(size) || size < 0 || size > max) throw new Error('同步文件大小超出限制');
        const buffer = new ArrayBuffer(size);
        if (fs.readSync(file.fd, buffer) !== size) throw new Error('同步文件读取不完整');
        return new Uint8Array(buffer);
      } catch (e) {
        throw StorageIO.failure('读取同步文件失败，请检查访问权限',e as Error);
      }
    });
  }

  writeBytes(path: string, bytes: Uint8Array): void {
    const mode = fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC;
    StorageIO.using<void>(path, mode, (file: fs.File): void => {
      try {
        const payload = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length);
        if (bytes.length && fs.writeSync(file.fd,payload) !== bytes.length) throw new Error('数据写入不完整');
      } catch (e) {
        throw StorageIO.failure('同步文件保存失败，请检查存储空间',e as Error);
      }
    });
  }

  private writeText(path: string, value: string): void {
    this.writeBytes(path,DataCodec.encode(value));
  }

  private findFile(root: string, name: string): string {
    try {
      for (const entry of StorageIO.list(root)) {
        const path = root + '/' + entry;
        const stat = fs.lstatSync(path);
        if (stat.isSymbolicLink()) throw new Error('同步压缩包中含不允许的链接');
        if (stat.isFile() && entry === name) return path;
        if (stat.isDirectory()) {
          const found = this.findFile(path, name);
          if (found) return found;
        }
      }
      return '';
    } catch (e) {
      throw StorageIO.failure('无法读取旧版同步压缩包目录',e as Error);
    }
  }

  private androidColorToHex(value: number): string {
    const rgb = (value >>> 0).toString(16).padStart(8, '0').substring(2).toUpperCase();
    return `#${rgb}`;
  }

  private hexToAndroidColor(value: string): number {
    const clean = value.replace('#', '');
    const rgb = clean.length >= 6 ? clean.substring(clean.length - 6) : 'FFE08A';
    return parseInt(`66${rgb}`, 16);
  }

  private progress(callback: WebDavProgress | undefined, message: string, percent: number): void {
    if (callback !== undefined) {
      callback(message, Math.round(percent));
    }
  }

  static uuid(): string {
    const template = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx';
    return template.replace(/[xy]/g, (character: string): string => {
      const random = Math.floor(Math.random() * 16);
      const value = character === 'x' ? random : (random & 0x3) | 0x8;
      return value.toString(16);
    });
  }
}
