import { util, url } from '@kit.ArkTS';
import { DataCodec } from './DataCodec';
import { PrivateStore } from './PrivateStore';
import { WebDavConfig } from '../model/Models';

export class CloudIdentity {
  static base(config: WebDavConfig): string {
    const input = config.url.trim();
    if (!/^https?:\/\/[^/?#]+/i.test(input) || /[\u0000-\u0020\\?#]/.test(input) ||
      /(?:^|\/)(?:\.|%2e){1,2}(?:\/|$)/i.test(input) || /%(?:2f|5c|00)/i.test(input)) throw new Error('请填写不含账号、查询或跳转参数的 WebDAV 目录地址');
    let parsed: url.URL;
    try {
      parsed = url.URL.parseURL(input);
    } catch (_) {
      // Parser diagnostics may include credentials embedded in the original input.
      throw new Error('无法解析 WebDAV 目录地址，请检查域名和端口');
    }
    if (!parsed.host || parsed.username || parsed.password || !config.username.trim() ||
      /[:\r\n]/.test(config.username) || !config.password) throw new Error('请检查 WebDAV 地址、用户名和应用密码');
    return parsed.origin.toLowerCase() + parsed.pathname.replace(/\/+$/,'') + '/';
  }

  static account(config: WebDavConfig): string {
    return DataCodec.digest(CloudIdentity.base(config) + '\n' + config.username.trim());
  }

  // A restored library receives a fresh epoch, even on the original device. Never adopt
  // a copied queue or ID when the device-only credential or the epoch is missing.
  static id(account: string, epoch: string, create: boolean = false): string {
    const key = 'v2.device.' + DataCodec.digest(account + ':' + epoch);
    let value = PrivateStore.get(key);
    if (!value && create) {
      value = util.generateRandomUUID().toLowerCase();
      PrivateStore.put(key,value);
    }
    if (value && !/^[0-9a-f-]{36}$/.test(value)) throw new Error('本机同步标识异常');
    return value;
  }

  static chosen(account: string): boolean {
    return PrivateStore.get('v2.selected.' + account) === 'yes';
  }

  static choose(account: string): void {
    PrivateStore.put('v2.selected.' + account,'yes');
  }

  static active(): string { return PrivateStore.get('v2.active'); }

  static onAccountSaved(config: WebDavConfig): void {
    const active = CloudIdentity.active();
    if (!active) return;
    if (!config.url || !config.username || !config.password || CloudIdentity.account(config) !== active) {
      PrivateStore.remove('v2.active');
    }
  }

  static deletionAccount(): string {
    try { return CloudIdentity.active(); } catch (_) { return ''; }
  }
  static activate(account: string): void { PrivateStore.put('v2.active',account); }
}
