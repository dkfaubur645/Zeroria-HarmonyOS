import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

/** Device-only values. Never serialize these to application or WebDAV backups. */
export class PrivateStore {
  private static alias(name: string): string {
    return 'zeroria.secure.' + name;
  }

  private static key(name: string): asset.AssetMap {
    const map: asset.AssetMap = new Map();
    map.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto(PrivateStore.alias(name)));
    return map;
  }

  static get(name: string): string {
    const query = PrivateStore.key(name);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const hit = asset.querySync(query);
      if (hit.length === 0) return '';
      const bytes = hit[0].get(asset.Tag.SECRET) as Uint8Array;
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) return '';
      throw new Error('安全存储暂不可用，请解锁设备后重试');
    }
  }

  static put(name: string, value: string): void {
    const entry = PrivateStore.key(name);
    entry.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(value));
    entry.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    entry.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      asset.addSync(entry);
      if (PrivateStore.get(name) !== value) throw new Error('verify');
    } catch (_) {
      throw new Error('安全存储写入失败，请检查设备状态和配置长度');
    }
  }

  static remove(name: string): void {
    try {
      asset.removeSync(PrivateStore.key(name));
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new Error('清除本机凭据失败');
    }
  }
}
