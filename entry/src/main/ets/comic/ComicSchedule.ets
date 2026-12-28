import { workScheduler } from '@kit.BackgroundTasksKit';
import { connection } from '@kit.NetworkKit';

export class ComicSchedule {
  static readonly ID: number = 6218;
  static readonly INTERVAL: number = 6 * 60 * 60 * 1000;
  private static pending: Promise<void> = Promise.resolve();

  static wifi(): boolean {
    try {
      const caps = connection.getNetCapabilitiesSync(connection.getDefaultNetSync());
      return caps.bearerTypes.includes(connection.NetBearType.BEARER_WIFI);
    } catch (_) { return false; }
  }

  static configure(bundle: string, enabled: boolean, wireless: boolean): Promise<boolean> {
    let ok = false;
    ComicSchedule.pending = ComicSchedule.pending.then(async (): Promise<void> => {
      try {
        const next: workScheduler.WorkInfo = {
          workId: ComicSchedule.ID, bundleName: bundle, abilityName: 'ComicWorkAbility',
          networkType: wireless ? workScheduler.NetworkType.NETWORK_TYPE_WIFI : workScheduler.NetworkType.NETWORK_TYPE_ANY,
          isRepeat: true, repeatCycleTime: ComicSchedule.INTERVAL, isPersisted: true
        };
        const prior = (await workScheduler.obtainAllWorks()).find((work: workScheduler.WorkInfo): boolean =>
          work.workId === ComicSchedule.ID && work.abilityName === next.abilityName);
        if (prior && (!enabled || prior.networkType !== next.networkType || prior.repeatCycleTime !== next.repeatCycleTime)) {
          workScheduler.stopWork(prior,true);
        } else if (prior) { ok = true; return; }
        if (enabled) workScheduler.startWork(next);
        ok = true;
      } catch (_) { /* foreground refresh remains available */ }
    });
    return ComicSchedule.pending.then(():boolean => ok);
  }
}
