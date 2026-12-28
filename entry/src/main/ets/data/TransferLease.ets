import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';

// Both download queues belong to EntryAbility. The system releases its transfer
// notification at ability scope, so only the final owner may stop it.
export class TransferLease {
  private static owners: number = 0;
  private static operation: Promise<void> = Promise.resolve();
  private static host: common.UIAbilityContext | undefined = undefined;

  static acquire(context: common.UIAbilityContext): Promise<boolean> {
    let held = false;
    TransferLease.operation = TransferLease.operation.then(async (): Promise<void> => {
      if (TransferLease.owners === 0) {
        try {
          const agent = await wantAgent.getWantAgent({
            wants: [{bundleName:context.abilityInfo.bundleName,abilityName:context.abilityInfo.name}],
            actionType: wantAgent.OperationType.START_ABILITY,
            requestCode: 1001,
            actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
          });
          if (!agent) return;
          await backgroundTaskManager.startBackgroundRunning(context,
            backgroundTaskManager.BackgroundMode.DATA_TRANSFER,agent);
          TransferLease.host = context;
        } catch (_) { return; }
      }
      TransferLease.owners++;
      held = true;
    });
    return TransferLease.operation.then((): boolean => held);
  }

  static release(): Promise<void> {
    TransferLease.operation = TransferLease.operation.then(async (): Promise<void> => {
      if (!TransferLease.owners || --TransferLease.owners > 0) return;
      const host = TransferLease.host;
      TransferLease.host = undefined;
      if (host) {
        try { await backgroundTaskManager.stopBackgroundRunning(host); }
        catch (_) { /* The system may have already revoked the lease. */ }
      }
    });
    return TransferLease.operation;
  }
}
