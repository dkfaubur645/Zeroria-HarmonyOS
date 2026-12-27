import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { LibraryStore } from './LibraryStore';
import { OnlineSource } from './SourceModel';
import { SourceProtocol, SourceMeta } from './SourceProtocol';
import { SourceCatalog, SourceTransfer } from './SourceCatalog';

export class HealthRow {
  version: number = 0;
  network: number = 0;
  last: number = 0;
  automatic: number = 0;
  failed: number = 0;
  stage: string = '';
  status: string = '';
  elapsed: number = 0;
  quietUntil: number = 0;
}

export type HealthObserver = (id: string, message: string, completed: number) => void;

/** Only consecutive connection failures on one network count. Never persist response bodies. */
export class SourceHealth {
  static readonly DAY: number = 24 * 60 * 60 * 1000;
  private static readonly HOLD: number = 30 * 60 * 1000;
  private static auto?: SourceTransfer;
  private static checking: boolean = false;
  private static attempt: number = 0;
  private context: common.UIAbilityContext;
  private file: string;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.file = context.filesDir + '/source-catalog/health.json';
  }

  static network(): number {
    try { return connection.hasDefaultNetSync() ? connection.getDefaultNetSync().netId : 0; }
    catch (_) { return -1; }
  }

  private read(): Record<string, HealthRow> {
    try { return JSON.parse(fs.readTextSync(this.file)) as Record<string, HealthRow>; }
    catch (_) { return {}; }
  }

  static transition(old: HealthRow, version: number, network: number, stage: string, status: string,
    now: number, automatic: boolean, elapsed: number): HealthRow {
    const recent = network > 0 && version === old.version && network === old.network && now >= old.last &&
      now - old.last < SourceHealth.HOLD;
    const row = new HealthRow();
    row.version = version;
    row.network = network;
    row.last = now;
    row.automatic = automatic ? now : old.automatic;
    row.elapsed = elapsed;
    row.stage = stage;
    row.status = status;
    row.failed = status === '连接失败' && network > 0 ? Math.min(3,(recent ? old.failed : 0) + 1) : 0;
    if (status === '访问受限' || status === '需要验证' || status === '请求限流') row.quietUntil = now + SourceHealth.HOLD;
    return row;
  }

  static describe(row: HealthRow, network: number, now: number): string {
    if (row.network !== network) return '网络已变化，可重新检测';
    if (now - row.last >= SourceHealth.HOLD || now < row.last) return '检测结果已过期';
    if (row.failed >= 3) return row.stage + ' · 站点暂时不可用';
    if (row.failed) return row.stage + ' · 连接失败 ' + row.failed + '/3';
    return row.stage + ' · ' + row.status + (row.status === '可达' ? ' ' + row.elapsed + ' ms' : '');
  }

  summaries(sources: OnlineSource[]): Record<string, string> {
    const rows = this.read();
    const net = SourceHealth.network();
    const out: Record<string,string> = {};
    for (const src of sources) {
      const row = rows[src.id];
      out[src.id] = row && row.version === (src.version ?? 0) ? SourceHealth.describe(row, net, Date.now()) : '尚未检测';
    }
    return out;
  }

  static classify(code: number, html: string): string {
    if (code === 429 || /访问过于频繁|too many requests|rate limit exceeded/i.test(html)) return '请求限流';
    if (/cf-chl-|<title>[^<]*(?:验证|just a moment|安全检查)|captcha-container/i.test(html)) return '需要验证';
    if ([401,403,451].includes(code) || /<title>[^<]*access denied/i.test(html)) return '访问受限';
    if (code >= 300 && code < 400 || code === 2300047) return '站点跳转，待确认';
    if (code >= 200 && code < 300) return html.trim() ? '可达' : '空响应';
    if (code >= 400 && code < 600) return '站点响应 ' + code;
    return '连接失败';
  }

  record(src: OnlineSource, stage: string, status: string, net: number, elapsed: number, auto: boolean = false): string {
    if (!SourceProtocol.id(src.id)) return '无效的书源';
    if (net === 0 || SourceHealth.network() === 0) return '当前未联网，不计入失败';
    if (net !== SourceHealth.network()) return '网络已变化，请重试';
    const all = this.read();
    const row = SourceHealth.transition(all[src.id] ?? new HealthRow(),src.version ?? 0,net,stage,status,Date.now(),auto,elapsed);
    all[src.id] = row;
    try {
      LibraryStore.ensureDirectory(this.context.filesDir + '/source-catalog');
      LibraryStore.writeAtomic(this.file,JSON.stringify(all));
    } catch (_) { return stage + ' · ' + status + '，未保存检测记录'; }
    return SourceHealth.describe(row,net,Date.now());
  }

  private async probe(src: OnlineSource, token: SourceTransfer, automatic: boolean): Promise<string> {
    token.guard();
    if (!SourceProtocol.origin(src.baseUrl)) return '首页地址无效';
    const net = SourceHealth.network();
    if (net === 0) return '当前未联网，不计入失败';
    const start = Date.now();
    const request = http.createHttp();
    token.client = request;
    let status = '';
    try {
      const response = await request.request(src.baseUrl, {
        method: http.RequestMethod.GET, header: { 'User-Agent': src.browserProfile === 'desktop' ?
          SourceProtocol.DESKTOP : SourceProtocol.MOBILE, 'Accept': 'text/html,application/xhtml+xml' },
        expectDataType: http.HttpDataType.STRING, usingCache: false, maxRedirects: 0,
        maxLimit: 2 * 1024 * 1024, connectTimeout: 5000, readTimeout: 7000
      });
      status = SourceHealth.classify(response.responseCode, String(response.result).slice(0,16384));
    } catch (e) { status = SourceHealth.classify(Number(e.code), ''); }
    finally {
      if (token.client === request) request.destroy();
      token.client = undefined;
    }
    token.guard();
    return this.record(src,'首页',status,net,Date.now() - start,automatic);
  }

  async test(sources: OnlineSource[], token: SourceTransfer, update: HealthObserver, automatic: boolean = false): Promise<void> {
    let done = 0;
    const rows = this.read();
    for (const src of sources) {
      token.guard();
      if (automatic && !AppStorage.get<boolean>('appInForeground')) return;
      const last = rows[src.id];
      if (automatic && last && Date.now() - Math.max(last.automatic,last.last) < SourceHealth.DAY) continue;
      if (SourceHealth.network() === 0) throw new Error('当前未联网，不计入失败');
      if (last && last.quietUntil > Date.now() && last.network === SourceHealth.network()) {
        update(src.id, SourceHealth.describe(last,last.network,Date.now()),++done);
        continue;
      }
      const message = await this.probe(src,token,automatic);
      update(src.id,message,++done);
    }
  }

  static pause(): void { SourceHealth.auto?.cancel(); }

  static async foreground(context: common.UIAbilityContext): Promise<void> {
    const now = Date.now();
    if (SourceHealth.checking || now - SourceHealth.attempt < 60000 || SourceHealth.network() === 0) return;
    const token = new SourceTransfer();
    SourceHealth.auto = token;
    SourceHealth.checking = true;
    SourceHealth.attempt = now;
    try {
      const catalog = new SourceCatalog(context);
      const prefs = catalog.settings();
      if (prefs.checkDaily && now - prefs.checked >= SourceHealth.DAY) {
        try {
          const found = await catalog.check(token);
          AppStorage.setOrCreate<string>('novelRuleNotice', found.message);
          if (found.pending.length && catalog.settings().installDaily && AppStorage.get<boolean>('appInForeground')) {
            await catalog.install(found,found.pending.map((m: SourceMeta): string => m.id),token);
            AppStorage.setOrCreate<string>('novelRuleNotice','已更新 ' + found.pending.length + ' 个来源');
          }
        } catch (_) {
          if (!token.cancelled) AppStorage.setOrCreate<string>('novelRuleNotice','检查更新失败，本机书源仍可使用');
        }
      }
      if (prefs.retestDaily && !token.cancelled) {
        await new SourceHealth(context).test(catalog.list().filter((s: OnlineSource): boolean => s.enabled !== false &&
          !s.historic && !s.mayRequireVerification),token,(): void => {},true);
      }
    } catch (_) { /* Foreground checks must never block the library. */ }
    finally { SourceHealth.auto = undefined; SourceHealth.checking = false; }
  }
}
