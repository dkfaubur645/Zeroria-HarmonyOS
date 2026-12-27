import { bundleManager } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { DataCodec } from './DataCodec';

class ReleaseFile {
  name: string = '';
  browser_download_url: string = '';
  size: number = 0;
}

class ReleaseMetadata {
  tag_name: string = '';
  html_url: string = '';
  prerelease: boolean = false;
  draft: boolean = false;
  assets: ReleaseFile[] = [];
  body?: string;
  name?: string;
}

export class InstalledBuild {
  version: string = '';
  channel: string = '本机安装';
  api: number = 0;
  signed: boolean = false;

  static read(): InstalledBuild {
    const current = new InstalledBuild();
    current.api = deviceInfo.sdkApiVersion;
    try {
      const flags = bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION |
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_SIGNATURE_INFO;
      const info = bundleManager.getBundleInfoForSelfSync(flags);
      if (info.name !== 'com.wjnocal.novelreader') return current;
      current.version = info.versionName;
      // Only the presence of a signing identity is needed. Do not send or display it.
      current.signed = !!info.signatureInfo?.fingerprint;
      const app = info.appInfo;
      if (app?.debug || app?.appProvisionType === 'debug') current.channel = '调试版';
      else if (app?.appDistributionType === 'app_gallery') current.channel = '应用市场';
      else if (app?.appDistributionType?.startsWith('enterprise')) current.channel = '企业分发';
      else if (app?.appProvisionType === 'release') current.channel = '发行版';
    } catch (_) { /* Leave version unknown. Never assume that an older release is an upgrade. */ }
    return current;
  }
}

export class ReleaseStatus {
  version: string = '';
  title: string = '';
  notes: string = '';
  message: string = '';
  help: string = '';
  link: string = '';
  newer: boolean = false;
  unsigned: boolean = false;
}

export class HarmonyReleases {
  static readonly REPOSITORY: string = 'https://github.com/wjnocal/Zeroria-HarmonyOS/releases';
  static readonly LATEST: string = 'https://api.github.com/repos/wjnocal/Zeroria-HarmonyOS/releases/latest';
  static readonly LIMIT: number = 1024 * 1024;
  private static readonly VERSION: RegExp = /^v?(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})$/;
  private active?: http.HttpRequest;
  private abort?: () => void;

  static compare(left: string,right: string): number {
    const a = HarmonyReleases.VERSION.exec(left);
    const b = HarmonyReleases.VERSION.exec(right);
    if (!a || !b) throw new Error('无法比较此版本号');
    for (let i = 1; i <= 3; i++) {
      const diff = Number(a[i])-Number(b[i]);
      if (diff !== 0) return diff > 0 ? 1 : -1;
    }
    return 0;
  }

  private static plain(text: string,limit: number): string {
    // Release notes are inert text. The separate repository link is the only action.
    return text.slice(0,limit).replace(/\r/g,'').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g,'')
      .replace(/!?\[([^\]\n]{0,300})\]\([^\n)]{0,600}\)/g,'$1')
      .replace(/<[^>\n]*>/g,'').replace(/https?:\/\/\S+/gi,'')
      .replace(/^#{1,6}\s+/gm,'').replace(/\*\*|__/g,'').replace(/^\s*[-*] /gm,'• ')
      .replace(/\n{3,}/g,'\n\n').trim() + (text.length > limit ? '\n…' : '');
  }

  static parse(bytes: Uint8Array,installed: InstalledBuild): ReleaseStatus {
    const meta = JSON.parse(DataCodec.json(bytes,HarmonyReleases.LIMIT,24)) as ReleaseMetadata;
    if (!meta || meta.draft !== false || meta.prerelease !== false || typeof meta.tag_name !== 'string' ||
      !HarmonyReleases.VERSION.test(meta.tag_name) || !Array.isArray(meta.assets) ||
      meta.html_url !== HarmonyReleases.REPOSITORY + '/tag/' + meta.tag_name) {
      throw new Error('未识别到本项目的鸿蒙正式版');
    }
    const result = new ReleaseStatus();
    result.version = meta.tag_name.replace(/^v/,'');
    result.link = HarmonyReleases.REPOSITORY + '/tag/' + meta.tag_name;
    result.title = typeof meta.name === 'string' && meta.name.trim() ? HarmonyReleases.plain(meta.name,120) :
      'Zeroria ' + result.version;
    result.notes = typeof meta.body === 'string' && meta.body.trim() ? HarmonyReleases.plain(meta.body,6400) : '本次发布没有附带版本说明。';
    const haps = meta.assets.filter((asset: ReleaseFile): boolean => {
      if (!asset || typeof asset.name !== 'string' || !Number.isSafeInteger(asset.size) || asset.size < 1 ||
        asset.browser_download_url !== HarmonyReleases.REPOSITORY + '/download/' + meta.tag_name + '/' + asset.name) return false;
      const format = /^Zeroria-HarmonyOS-v?(\d+\.\d+\.\d+)(?:-(?:un)?signed)?\.hap$/i.exec(asset.name);
      return !!format && format[1] === result.version;
    });
    result.unsigned = haps.length > 0 && haps.every((a: ReleaseFile): boolean => /-unsigned\.hap$/i.test(a.name));
    if (!HarmonyReleases.VERSION.test(installed.version)) result.message = '本机版本未知，请对照发布说明';
    else {
      const change = HarmonyReleases.compare(result.version,installed.version);
      result.newer = change > 0;
      result.message = change > 0 ? '有新的鸿蒙版本 ' + result.version :
        change === 0 ? '已是最新公开版本' : '当前版本高于公开版本，无需降级';
    }
    if (installed.channel === '应用市场' || installed.channel === '企业分发') {
      result.help = '请从原' + installed.channel + '渠道更新，GitHub 页面仅供查阅版本说明。';
    } else if (result.unsigned) {
      result.help = '该版本仅提供未签名的 HAP。请使用原签名构建后覆盖安装。不要为升级卸载现有应用。';
    } else if (!haps.length) {
      result.help = '没有识别到对应版本的鸿蒙安装文件，请查看项目发布说明。';
    } else {
      result.help = '升级前请备份。未核验远端安装文件的签名，请从原安装渠道获取兼容版本。';
    }
    return result;
  }

  cancel(): void {
    const request = this.active;
    this.active = undefined;
    this.abort?.();
    this.abort = undefined;
    if (request) {
      try { request.destroy(); } catch (_) {}
    }
  }

  async check(installed: InstalledBuild): Promise<ReleaseStatus> {
    this.cancel();
    const request = http.createHttp();
    this.active = request;
    let timer = -1;
    try {
      const response = await new Promise<http.HttpResponse>((resolve,reject) => {
        // Some network stacks do not settle the pending request after destroy().
        this.abort = (): void => reject(new Error('已取消检查'));
        timer = setTimeout(() => reject(new Error('timeout')),18000);
        request.request(HarmonyReleases.LATEST,{
          method:http.RequestMethod.GET,header:{'User-Agent':'Zeroria-HarmonyOS','Accept':'application/vnd.github+json'},
          usingCache:false,maxRedirects:0,connectTimeout:6500,readTimeout:11000,maxLimit:HarmonyReleases.LIMIT,
          expectDataType:http.HttpDataType.ARRAY_BUFFER
        }).then((reply: http.HttpResponse): void => resolve(reply)).catch((): void => reject(new Error('network')));
      });
      if (this.active !== request) throw new Error('已取消检查');
      if (response.responseCode === 404) throw new Error('暂未找到公开的鸿蒙正式版');
      if (response.responseCode === 403 || response.responseCode === 429) throw new Error('GitHub 暂时限制请求，请稍后重试');
      if (response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) throw new Error('无法读取鸿蒙发布页，请稍后重试');
      return HarmonyReleases.parse(new Uint8Array(response.result),installed);
    } catch (error) {
      const reason = (error as Error).message ?? '';
      if (/^(已取消检查|暂未找到公开|GitHub 暂时|无法读取鸿蒙|未识别到本项目)/.test(reason)) throw new Error(reason);
      throw new Error('版本检查未完成，请检查网络或稍后重试');
    } finally {
      clearTimeout(timer);
      if (this.active === request) {
        this.abort = undefined;
        this.cancel();
      }
    }
  }
}
