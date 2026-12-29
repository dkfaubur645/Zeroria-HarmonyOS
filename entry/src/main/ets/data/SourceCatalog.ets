import { StorageIO } from './StorageIO';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { DataCodec } from './DataCodec';
import { LibraryStore } from './LibraryStore';
import { OnlineSource } from './SourceModel';
import { SourceProtocol, SignedIndex, SourceMeta } from './SourceProtocol';

class Receipt {
  index: string = '';
  signature: string = '';
  file: string = '';
  id: string = '';
}

class Selection {
  revision: number = 0;
  updatedAt: number = 0;
  accepted: Receipt = new Receipt();
  active: Receipt[] = [];
  previous: Receipt[] = [];
  canUndo: boolean = false;
}

export class SourceCheck {
  index: SignedIndex = new SignedIndex();
  message: string = '';
  revision: number = 0;
  pending: SourceMeta[] = [];
  incompatible: string[] = [];
  receipt: Receipt = new Receipt();
}

export class RuleSettings {
  checkDaily: boolean = true;
  installDaily: boolean = false;
  retestDaily: boolean = false;
  checked: number = 0;
}

export class SourceTransfer {
  client?: http.HttpRequest;
  cancelled: boolean = false;
  cancel(): void {
    this.cancelled = true;
    this.client?.destroy();
    this.client = undefined;
  }
  guard(): void {
    if (this.cancelled) throw new Error('已取消，原规则仍有效');
  }
}

export class SourceCatalog {
  static generation: number = 0;
  private context: common.UIAbilityContext;
  private dir: string;
  private pem: string;
  private embedded: Receipt;
  private cache: Map<string, SignedIndex> = new Map<string, SignedIndex>();

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.dir = context.filesDir + '/source-catalog';
    this.pem = this.resource('catalog/public.pem');
    this.embedded = new Receipt();
    this.embedded.index = this.resource('catalog/source_versions.json');
    this.embedded.signature = this.resource('catalog/source_versions.sig');
  }

  private resource(path: string): string {
    try { return DataCodec.text(this.context.resourceManager.getRawFileContentSync(path)); }
    catch (e) { throw StorageIO.failure('无法读取内置书源资源，请检查应用完整性', e as Error); }
  }

  private verify(r: Receipt): SignedIndex {
    const key = r.index + '\n' + r.signature;
    const cached = this.cache.get(key);
    if (cached) return cached;
    const index = SourceProtocol.index(this.pem, r.signature, DataCodec.encode(r.index));
    this.cache.set(key,index);
    return index;
  }

  private decode(r: Receipt): OnlineSource {
    const index = this.verify(r);
    const meta = index.novels.find((n: SourceMeta): boolean => n.id === r.id);
    if (!meta || r.id === 'fanqie') throw new Error('该来源不可替换');
    return SourceProtocol.open(meta,DataCodec.encode(r.file));
  }

  settings(): RuleSettings {
    try { return JSON.parse(fs.readTextSync(this.dir + '/preferences.json')) as RuleSettings; }
    catch (_) { return new RuleSettings(); }
  }

  configure(settings: RuleSettings): void {
    LibraryStore.ensureDirectory(this.dir);
    LibraryStore.writeAtomic(this.dir + '/preferences.json', JSON.stringify(settings));
  }

  private read(): Selection {
    const path = this.dir + '/current.json';
    if (!StorageIO.exists(path) && !StorageIO.exists(path + '.previous')) return new Selection();
    for (const name of [path,path + '.previous']) {
      if (!StorageIO.exists(name) || StorageIO.size(name) > 56 * 1024 * 1024) continue;
      // Only a failed validation warrants restoring a previous generation.
      const text = StorageIO.readText(name);
      try {
        const data = JSON.parse(text) as Selection;
        if (!SourceProtocol.integer(data.revision, 0) || !Array.isArray(data.active) ||
          !Array.isArray(data.previous) || data.active.length > 128 || data.previous.length > 128 ||
          typeof data.canUndo !== 'boolean' || (data.active.length && !data.accepted.index) ||
          new Set<string>(data.active.map((r: Receipt): string => r.id)).size !== data.active.length) continue;
        if (data.accepted.index) this.verify(data.accepted);
        data.active.forEach((r: Receipt): void => {
          SourceProtocol.successor(this.verify(r), this.verify(data.accepted));
          this.decode(r);
        });
        if (name !== path) LibraryStore.writeAtomic(path, JSON.stringify(data));
        return data;
      } catch (_) { continue; }
    }
    throw new Error('本机规则损坏，已使用内置版本。可在书源管理中恢复内置规则');
  }

  private commit(s: Selection): void {
    LibraryStore.ensureDirectory(this.dir);
    const path = this.dir + '/current.json';
    const stage = this.dir + '/stage.json';
    s.updatedAt = Date.now();
    s.revision++;
    const text = JSON.stringify(s);
    LibraryStore.writeAtomic(stage, text);
    try {
      if (fs.accessSync(path)) {
        StorageIO.copy(path,path + '.previous.tmp');
        fs.renameSync(path + '.previous.tmp',path + '.previous');
      }
      fs.renameSync(stage,path);
    } catch (e) {
      StorageIO.discardTemporary(stage);
      StorageIO.discardTemporary(path + '.previous.tmp');
      throw StorageIO.failure('书源规则保存失败，原规则仍有效', e as Error);
    }
    SourceCatalog.generation++;
    AppStorage.setOrCreate<number>('sourceCatalogRevision', SourceCatalog.generation);
  }

  list(): OnlineSource[] {
    const rules = JSON.parse(this.resource('online_sources.json')) as OnlineSource[];
    const legacy = JSON.parse(this.resource('catalog/legacy.json')) as OnlineSource[];
    let state: Selection;
    try {
      const bundled = this.verify(this.embedded);
      rules.forEach((r: OnlineSource): void => {
        const item = bundled.novels.find((n: SourceMeta): boolean => n.id === r.id);
        if (!item || r.name !== item.name) throw new Error('内置目录与规则不匹配');
        r.version = item.version;
        r.api = item.api;
      });
      state = this.read();
      state.active.forEach((receipt: Receipt): void => {
        const next = this.decode(receipt);
        const position = rules.findIndex((r: OnlineSource): boolean => r.id === next.id);
        if (position < 0) rules.push(next);
        else if (rules[position].version < next.version) rules[position] = next;
      });
    } catch (_) {
      // The signed HAP's embedded resources remain readable without RSA support.
    }
    legacy.forEach((r: OnlineSource): void => {
      if (rules.some((item: OnlineSource): boolean => item.id === r.id)) return;
      r.historic = true;
      r.defaultSelected = false;
      r.name += ' · 历史兼容';
      rules.push(r);
    });
    return rules;
  }

  private async fetch(path: string, max: number, transfer: SourceTransfer): Promise<Uint8Array> {
    if (!/^(?:index\.(?:json|sig)|novels\/[a-z][a-z0-9_]{0,47}\.json)$/.test(path)) throw new Error('书源路径无效');
    const urls = ['https://api.github.com/repos/wjnocal/Zeroria-Sources/contents/' + path + '?ref=main',
      'https://raw.githubusercontent.com/wjnocal/Zeroria-Sources/main/' + path];
    for (let i = 0; i < urls.length; i++) {
      transfer.guard();
      const request = http.createHttp();
      transfer.client = request;
      try {
        const response = await request.request(urls[i], {
          method: http.RequestMethod.GET, header: { 'User-Agent': 'Zeroria-HarmonyOS',
            'Accept': i === 0 ? 'application/vnd.github.raw+json' : 'application/octet-stream' },
          expectDataType: http.HttpDataType.ARRAY_BUFFER, usingCache: false, maxRedirects: 0,
          maxLimit: max, connectTimeout: 6500, readTimeout: 11000
        });
        transfer.guard();
        if (response.responseCode !== 200) continue;
        const bytes = new Uint8Array(response.result as ArrayBuffer);
        if (bytes.length && bytes.length <= max) return bytes;
      } catch (_) { transfer.guard(); }
      finally {
        if (transfer.client === request) request.destroy();
        transfer.client = undefined;
      }
    }
    throw new Error('无法连接书源仓库，继续使用本机规则');
  }

  async check(transfer: SourceTransfer = new SourceTransfer()): Promise<SourceCheck> {
    const bytes = await this.fetch('index.json',131072,transfer);
    const signature = DataCodec.text(await this.fetch('index.sig',4096,transfer));
    const result = this.inspect(bytes,signature);
    const prefs = this.settings();
    prefs.checked = Date.now();
    this.configure(prefs);
    return result;
  }

  inspect(bytes: Uint8Array, signature: string): SourceCheck {
    const report = new SourceCheck();
    const incoming = SourceProtocol.index(this.pem,signature,bytes);
    report.receipt.index = DataCodec.text(bytes);
    report.receipt.signature = signature;
    const embedded = this.verify(this.embedded);
    const state = this.read();
    const accepted = state.accepted.index ? this.verify(state.accepted) : embedded;
    if (incoming.revision < embedded.revision && !state.accepted.index) {
      SourceProtocol.successor(incoming,embedded);
      report.message = '线上目录早于内置版本，继续使用内置书源';
      report.index = embedded;
      return report;
    }
    for (const known of [this.embedded, state.accepted]) {
      if (!known.index) continue;
      const base = this.verify(known);
      SourceProtocol.successor(base,incoming);
      if (base.revision === incoming.revision && known.index !== report.receipt.index) throw new Error('同批次目录内容不一致');
    }
    if (incoming.revision < accepted.revision) throw new Error('目录版本已过期');
    const local = this.list();
    report.revision = state.revision;
    report.index = incoming;
    incoming.novels.forEach((meta: SourceMeta): void => {
      if (meta.id === 'fanqie') return;
      if (meta.api > 2) { report.incompatible.push(meta.name); return; }
      const old = local.find((r: OnlineSource): boolean => r.id === meta.id);
      if (!old || old.version < meta.version) report.pending.push(meta);
    });
    report.message = '第 ' + incoming.revision + ' 批 · ' +
      (report.pending.length ? report.pending.length + ' 个可更新' : '已是最新') +
      (report.incompatible.length ? ' · 需升级客户端 ' + report.incompatible.join('、') : '');
    return report;
  }

  async install(report: SourceCheck, ids: string[], transfer: SourceTransfer = new SourceTransfer()): Promise<number> {
    const current = this.inspect(DataCodec.encode(report.receipt.index),report.receipt.signature);
    if (current.revision !== report.revision) throw new Error('本机目录已变化，请重新检查');
    const selection = this.read();
    const next = selection.active.slice();
    let installed = 0;
    for (const item of current.pending) {
      if (!ids.includes(item.id)) continue;
      const r = new Receipt();
      r.id = item.id;
      r.index = current.receipt.index;
      r.signature = current.receipt.signature;
      const data = await this.fetch('novels/' + item.id + '.json',65536,transfer);
      SourceProtocol.open(item,data);
      r.file = DataCodec.text(data);
      const i = next.findIndex((v: Receipt): boolean => v.id === item.id);
      if (i < 0) next.push(r);
      else next[i] = r;
      installed++;
    }
    transfer.guard();
    if (!installed) return 0;
    if (this.read().revision !== current.revision) throw new Error('其他操作已更改规则，请重试');
    selection.previous = selection.active;
    selection.canUndo = true;
    selection.accepted = current.receipt;
    selection.active = next;
    this.commit(selection);
    return installed;
  }

  reset(builtin: boolean): void {
    let state: Selection;
    try { state = this.read(); }
    catch (_) {
      if (!builtin) throw new Error('无法读取上一版');
      state = new Selection();
    }
    if (!builtin && !state.canUndo) throw new Error('没有可用的上一版');
    const old = state.active;
    const next = builtin ? new Array<Receipt>() : state.previous;
    next.forEach((r: Receipt): void => { this.decode(r); });
    state.active = next;
    state.previous = old;
    state.canUndo = true;
    this.commit(state);
  }
}
