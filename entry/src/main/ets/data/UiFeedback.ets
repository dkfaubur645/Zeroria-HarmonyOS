import { router, UIContext } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';

export class UiFeedback {
  static toast(context: UIContext, message: string): void {
    try {
      context.getPromptAction().showToast({ message: message });
    } catch (_) {
      // The window can close before an asynchronous operation finishes.
      // Avoid logging message contents, which can include user data.
      console.warn('Cannot display message in the current window');
    }
  }

  static push(context: UIContext, options: router.RouterOptions): void {
    const failed = (): void => UiFeedback.toast(context, '页面未能打开，请返回后重试');
    try {
      context.getRouter().pushUrl(options).catch(failed);
    } catch (_) {
      failed();
    }
  }

  // UI-only preferences still apply for this session if persistence fails.
  static async save(context: UIContext, db: preferences.Preferences | undefined,
    key: string, value: preferences.ValueType, failure: string = '本次设置未能保存，重启后可能恢复原值'): Promise<boolean> {
    try {
      if (!db) {
        UiFeedback.toast(context, failure);
        return false;
      }
      db.putSync(key, value);
      await db.flush();
      return true;
    } catch (_) {
      UiFeedback.toast(context, failure);
      return false;
    }
  }
}
