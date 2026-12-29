import { common } from '@kit.AbilityKit';
import { StorageIO } from './StorageIO';
import { util } from '@kit.ArkTS';
import { DailyReadingRecord, LibrarySnapshot } from '../model/Models';
import { ComicArchive } from '../parser/ComicArchive';
import { CloudData, CloudDevice, CloudGroup, CloudLedger, CloudStat } from './CloudLedger';
import { CloudDav } from './CloudDav';
import { DataCodec } from './DataCodec';
import { LibraryStore } from './LibraryStore';
import { WebDavSyncService } from './WebDavSyncService';

export class ExtraState {
  here: Record<string,CloudGroup> = {};
  there: Record<string,CloudGroup> = {};
  // Shared events do not authenticate a device. Require local approval for private groups.
  allow: Record<string,boolean> = {};
}

export type PublishExtras = (kind: string, data: CloudData) => Promise<void>;

export class CloudExtras {
  private static values(s: LibrarySnapshot, group: string, allow: Record<string,boolean>): CloudGroup {
    const d: CloudGroup = {};
    const r = s.settings;
    if (group === 'profile') {
      if (allow.name) d['name'] = s.userName;
      if (allow.avatar) d['avatarHash'] = (s.avatarHash || '').toLowerCase();
    } else if (group === 'font') {
      d['fontMode'] = r.fontMode;
      d['textSizeSp'] = r.textSize;
    } else if (group === 'theme') {
      d['themeMode'] = [0,3,2,1,4,5][r.themeMode] ?? 0;
    } else if (group === 'layout') {
      d['readMode'] = r.readMode;
      d['pageMarginDp'] = r.pageMargin;
      d['lineSpacingMultiplier'] = r.lineHeight;
      d['paragraphSpacingDp'] = r.paragraphGap;
      d['firstLineIndentEm'] = r.firstLineIndent;
    }
    return d;
  }

  private static async apply(context: common.UIAbilityContext,s: LibrarySnapshot,values: CloudGroup,dav: CloudDav): Promise<void> {
    const keys = Object.keys(values);
    if (keys.includes('name')) {
      const name = values['name'];
      if (typeof name !== 'string' || name.length > 128) throw new Error('云端昵称格式无效');
      s.userName = name || '默认用户';
      s.profileUpdatedAt = Date.now();
    }
    if (keys.includes('avatarHash')) {
      const sha = values['avatarHash'];
      if (typeof sha !== 'string') throw new Error('头像标识无效');
      let path = '';
      if (sha) {
        const bytes = await dav.object(sha,true);
        const dir = context.filesDir + '/avatars';
        LibraryStore.ensureDirectory(dir);
        path = dir + '/' + LibraryStore.unique('cloud') + '.img';
        try {
          new WebDavSyncService(context).writeBytes(path,bytes);
          const size = await ComicArchive.dimensions(path);
          if (size.width > 2048 || size.height > 2048) throw new Error('头像不能超过 2048 像素');
        } catch (_) {
          try {
            StorageIO.remove(path);
          } catch (cleanup) {
            throw new Error('云端头像无效，临时文件清理失败，已保留原头像');
          }
          throw new Error('云端头像无效或尺寸过大，保留原头像');
        }
      }
      s.avatarHash = sha;
      s.avatarPath = path;
      s.avatarUpdatedAt = Date.now();
    }
    const r = s.settings;
    const within = (key: string,lo: number,hi: number,old: number): number => {
      const n = values[key];
      return typeof n === 'number' && n >= lo && n <= hi ? n : old;
    };
    r.textSize = within('textSizeSp',14,32,r.textSize);
    r.fontMode = Math.floor(within('fontMode',0,2,r.fontMode));
    const theme = within('themeMode',0,5,-1);
    if (theme >= 0 && Number.isInteger(theme)) r.themeMode = [0,3,2,1,4,5][theme];
    r.readMode = Math.round(within('readMode',0,1,r.readMode));
    r.pageMargin = within('pageMarginDp',8,48,r.pageMargin);
    r.lineHeight = within('lineSpacingMultiplier',1.2,2.2,r.lineHeight);
    r.paragraphGap = within('paragraphSpacingDp',0,60,r.paragraphGap);
    r.firstLineIndent = within('firstLineIndentEm',0,8,r.firstLineIndent);
    if (keys.some((key: string): boolean => key !== 'name' && key !== 'avatarHash')) s.settingsUpdatedAt = Date.now();
  }

  static async sync(context: common.UIAbilityContext,s: LibrarySnapshot,account: string,dav: CloudDav,device: CloudDevice,
    state: ExtraState,send: PublishExtras): Promise<void> {
    const publish: Record<string,CloudGroup> = {};
    const incoming: CloudGroup = {};
    const groups = CloudLedger.EXTRA.filter((name: string): boolean => !!device.options[name]);
    for (const group of groups) {
      const local = CloudExtras.values(s,group,state.allow);
      const blank: CloudGroup = {};
      const remote = dav.ledger.globals[group] ?? blank;
      const patch = JSON.parse(JSON.stringify(remote)) as CloudGroup;
      let dirty = false;
      for (const key of Object.keys(local)) {
        const prior = state.here[group]?.[key];
        const wire = state.there[group]?.[key];
        if (remote[key] !== undefined && (prior === undefined || remote[key] !== wire)) {
          if (local[key] !== remote[key]) incoming[key] = remote[key];
        } else if ((local[key] !== prior || remote[key] === undefined) && remote[key] !== local[key]) {
          patch[key] = local[key];
          dirty = true;
          if (key === 'avatarHash' && s.avatarHash) {
            if (!s.avatarPath.startsWith(context.filesDir + '/') || s.avatarPath.includes('..') || !StorageIO.exists(s.avatarPath) ||
              StorageIO.size(s.avatarPath) > 12582912) throw new Error('未找到可同步头像或大小超过 12 MiB');
            const size = await ComicArchive.dimensions(s.avatarPath);
            if (size.width > 2048 || size.height > 2048) throw new Error('头像不能超过 2048 像素');
            const bytes = new WebDavSyncService(context).readBytes(s.avatarPath, 12582912);
            if (DataCodec.hash(bytes) !== s.avatarHash.toLowerCase()) throw new Error('头像摘要发生变化');
            await dav.putObject(s.avatarHash.toLowerCase(),bytes,true);
          }
        }
      }
      if (dirty) publish[group] = patch;
    }
    await CloudExtras.apply(context,s,incoming,dav);
    if (Object.keys(publish).length) await send('settings',JSON.parse(JSON.stringify(publish)) as CloudData);
    for (const group of groups) {
      state.here[group] = CloudExtras.values(s,group,state.allow);
      if (dav.ledger.globals[group]) state.there[group] = dav.ledger.globals[group];
    }
    if (!device.options.statistics || !state.allow.statistics) return;
    const seen = new Set<string>();
    let batch: CloudStat[] = [];
    for (const item of s.dailyReading) {
      if (!item.syncId) item.syncId = util.generateRandomUUID().toLowerCase();
      if (seen.has(item.syncId)) continue;
      seen.add(item.syncId);
      const owner = s.cloudOwners[item.syncId];
      if (owner && owner !== account) continue;
      if (item.readingMillis <= 0 || !Number.isSafeInteger(item.readingMillis) ||
        !/^\d{4}-\d{2}-\d{2}$/.test(item.date) || !CloudLedger.validId(item.syncId)) continue;
      s.cloudOwners[item.syncId] = account;
      if (dav.ledger.stats.has(item.syncId)) continue;
      const ev = new CloudStat();
      ev.syncId = item.syncId;
      ev.date = item.date;
      ev.createdAt = item.createdAt || Date.now();
      ev.readingMillis = item.readingMillis;
      batch.push(ev);
      if (batch.length === 500) {
        const data = new CloudData();
        data.events = batch;
        await send('statistics',data);
        batch = [];
      }
    }
    if (batch.length > 0) {
      const data = new CloudData();
      data.events = batch;
      await send('statistics',data);
    }
    dav.ledger.stats.forEach((row: CloudStat): void => {
      if (seen.has(row.syncId)) return;
      const stat = new DailyReadingRecord(row.date,row.readingMillis);
      stat.syncId = row.syncId;
      stat.createdAt = row.createdAt;
      s.dailyReading.push(stat);
      s.cloudOwners[row.syncId] = account;
      seen.add(row.syncId);
    });
  }
}
