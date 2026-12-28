import { ComicSchedule } from './ComicSchedule';
import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { ComicService } from './ComicService';
import { ComicLibrary } from './ComicLibrary';
import { ComicQueue } from './ComicQueue';
import { ComicProfile, ComicSource, comicKey, comicError } from './Comics';
import { LibraryStore } from '../data/LibraryStore';

export class ComicUpdateResult {
  checked: number = 0;
  added: number = 0;
  failed: string[] = [];
  needsReview: number = 0;
}

export class ComicUpdates {
  private static busy: boolean = false;
  private service: ComicService;
  constructor(service: ComicService) { this.service = service; }

  static foreground(context: common.UIAbilityContext): void {
    try {
      const service = new ComicService(context);
      const state = service.library.profile();
      if (state.jobs.length) new ComicQueue(service).run().catch(() => {});
      ComicSchedule.configure(context.abilityInfo.bundleName,state.timed,!!state.trackWifi);
      if (state.timed && (!state.trackWifi || ComicSchedule.wifi()) && Date.now() - state.lastCheck >= ComicSchedule.INTERVAL) {
        new ComicUpdates(service).run(context,true).catch(() => {});
      }
    } catch (_) { /* manual management still shows the storage error */ }
  }

  static async permission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      if (!(await notificationManager.isNotificationEnabled())) await notificationManager.requestEnableNotification(context);
      return await notificationManager.isNotificationEnabled();
    } catch (_) { return false; }
  }

  private async notify(count: number): Promise<void> {
    if (!count || !this.service.library.profile().notify) return;
    try {
      if (!await notificationManager.isNotificationEnabled()) return;
      await notificationManager.publish({
        id: 3267,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: '漫画收藏有更新', text: '共 ' + count + ' 项新内容，打开漫画追更中心查看' }
        }
      });
    } catch (_) { /* The in-app unread status remains available without permission. */ }
  }

  async run(context: common.UIAbilityContext,automatic: boolean = false,alive?: () => boolean): Promise<ComicUpdateResult> {
    if (ComicUpdates.busy) throw new Error('正在检查收藏，请稍候');
    ComicUpdates.busy = true;
    const report = new ComicUpdateResult();
    const lib = this.service.library;
    const allowed = (): boolean => {
      if (!automatic) return true;
      const profile = lib.profile();
      return profile.timed && (!profile.trackWifi || ComicSchedule.wifi()) &&
        (alive ? alive() : AppStorage.get<boolean>('appInForeground') !== false);
    };
    try {
      const p = lib.profile();
      for (const book of lib.all()) {
        const sub = book.subscription;
        if (!sub || !sub.enabled || !lib.enabled(sub.work.source)) continue;
        if (!allowed()) return report;
        const work = sub.work;
        const key = comicKey(work);
        try {
          const stamp = ComicLibrary.revision(sub);
          if (work.source === 'pixiv') {
            if (!work.series) continue;
            const info = await this.service.detail(work);
            if (!allowed()) return report;
            const shelf = LibraryStore.load(context);
            const current = ComicLibrary.find(shelf,key)?.subscription;
            if (!current || !current.enabled || stamp !== ComicLibrary.revision(current)) continue;
            if (info.next && info.next !== work.next && info.series === work.series) {
              current.work.next = info.next;
              current.unread = ['id|' + info.next];
              report.added++;
              LibraryStore.commit(context,shelf,'series');
            }
          } else if (['mangadex','komga'].includes(work.source)) {
            const catalog = await this.service.directory(work,sub.language);
            if (!allowed()) return report;
            if (!lib.book(key)?.subscription?.enabled || !lib.enabled(work.source)) continue;
            const count = lib.refresh(key,catalog,sub.language,sub.group,false,stamp);
            if (count < 0) report.needsReview++;
            else report.added += count;
          } else continue;
          report.checked++;
        } catch (e) { report.failed.push(ComicSource.nameOf(work.source) + ' · ' + comicError(e)); }
      }
      if (lib.enabled('pixiv')) for (const artist of p.artists.slice(0,10)) {
        if (!allowed()) return report;
        try {
          const id = (await this.service.pix.artist(artist.id)).items[0]?.id;
          if (!allowed()) return report;
          if (!id || !lib.profile().artists.some((entry): boolean => entry.id === artist.id)) continue;
          lib.update((state: ComicProfile): void => {
            const prior = state.artistLatest[artist.id];
            if (prior && Number(id) > Number(prior)) {
              if (!state.artistUnread.includes(artist.id)) state.artistUnread.push(artist.id);
              report.added++;
            }
            if (!prior || Number(id) > Number(prior)) state.artistLatest[artist.id] = id;
          });
          report.checked++;
        } catch(e) { report.failed.push('Pixiv · ' + comicError(e)); }
      }
      if (!allowed()) return report;
      lib.update((state: ComicProfile): void => { state.lastCheck = Date.now(); });
      await this.notify(report.added);
      return report;
    } finally { ComicUpdates.busy = false; }
  }
}
