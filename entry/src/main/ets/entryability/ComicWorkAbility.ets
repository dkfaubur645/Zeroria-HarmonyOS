import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { common } from '@kit.AbilityKit';
import { ComicSchedule } from '../comic/ComicSchedule';
import { ComicUpdates } from '../comic/ComicUpdates';
import { ComicService } from '../comic/ComicService';

export default class ComicWorkAbility extends WorkSchedulerExtensionAbility {
  private generation: number = 0;
  private service?: ComicService;

  onWorkStart(job: workScheduler.WorkInfo): void {
    if (job.workId !== ComicSchedule.ID || this.service) return;
    // The storage and transport subset only requires the common context.
    const base: common.Context = this.context;
    const host = base as common.UIAbilityContext;
    const ticket = ++this.generation;
    try {
      const service = new ComicService(host);
      const profile = service.library.profile();
      if (!profile.timed || (profile.trackWifi && !ComicSchedule.wifi()) ||
        Date.now() - profile.lastCheck < ComicSchedule.INTERVAL) return;
      this.service = service;
      new ComicUpdates(service).run(host,true,(): boolean => ticket === this.generation)
        .catch(() => {}).finally(() => {
          if (ticket === this.generation) this.service = undefined;
        });
    } catch (_) { this.service = undefined; }
  }

  onWorkStop(job: workScheduler.WorkInfo): void {
    if (job.workId !== ComicSchedule.ID) return;
    this.generation++;
    this.service?.cancel();
    this.service = undefined;
  }
}
