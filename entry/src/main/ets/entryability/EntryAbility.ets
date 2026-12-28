import { connection } from '@kit.NetworkKit';
import { ComicUpdates } from '../comic/ComicUpdates';
import { SourceHealth } from '../data/SourceHealth';
import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private watcher?: connection.NetConnection;
  private bearer: string = '';
  private wakeTimer: number = -1;

  private onNetwork(): void {
    let key = '';
    try {
      const net = connection.getDefaultNetSync();
      const caps = connection.getNetCapabilitiesSync(net);
      key = net.netId + ':' + caps.bearerTypes.join(',');
    } catch (_) { this.bearer = ''; return; }
    if (!key || key === this.bearer) return;
    this.bearer = key;
    clearTimeout(this.wakeTimer);
    this.wakeTimer = setTimeout(() => {
      if (!this.bearer || !AppStorage.get<boolean>('appInForeground')) return;
      AppStorage.setOrCreate<number>('networkRestoredAt',Date.now());
      ComicUpdates.foreground(this.context);
    },1400);
  }

  private observeNetwork(): void {
    if (this.watcher) return;
    try {
      const watcher = connection.createNetConnection();
      watcher.on('netAvailable',() => this.onNetwork());
      watcher.on('netCapabilitiesChange',() => this.onNetwork());
      watcher.on('netLost',() => { this.bearer = ''; this.onNetwork(); });
      watcher.register((error) => { if (error && this.watcher === watcher) this.watcher = undefined; });
      this.watcher = watcher;
    } catch (_) { this.watcher = undefined; }
  }

  private mainWindow: window.Window | undefined = undefined;
  private onAvoidAreaChanged = (options: window.AvoidAreaOptions): void => {
    if (options.type === window.AvoidAreaType.TYPE_CUTOUT || options.type === window.AvoidAreaType.TYPE_SYSTEM) {
      this.updateReaderTopInset();
    }
  };

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<boolean>('appInForeground', true);
    AppStorage.setOrCreate<number>('readerTopInsetPx', 0);
    AppStorage.setOrCreate<string>('onlineDownloadStatus', 'idle');
    AppStorage.setOrCreate<string>('onlineDownloadMessage', '');
    AppStorage.setOrCreate<number>('onlineDownloadCompleted', 0);
    AppStorage.setOrCreate<number>('onlineDownloadTotal', 0);
    AppStorage.setOrCreate<string>('onlineDownloadTitle', '');
    AppStorage.setOrCreate<number>('onlineDownloadUpdatedAt', 0);
    AppStorage.setOrCreate<string>('onlineDownloadBookId', '');
    AppStorage.setOrCreate<number>('onlineLibraryRevision', 0);
    AppStorage.setOrCreate<string>('openLocalBookId', '');
    this.handleReaderWant(want);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
    this.updateColorMode(this.context.config);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    clearTimeout(this.wakeTimer);
    try { this.watcher?.unregister(() => {}); } catch (_) {}
    this.watcher = undefined;
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.updateColorMode(newConfig);
  }

  private updateColorMode(config: Configuration): void {
    if (config.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_DARK &&
      config.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) return;
    const dark = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('systemDarkMode', dark);
    if (this.mainWindow === undefined) return;
    try {
      this.mainWindow.setWindowBackgroundColor(dark ? '#121317' : '#F5F5F7');
      this.mainWindow.setWindowSystemBarProperties({
        statusBarColor: dark ? '#121317' : '#F5F5F7',
        statusBarContentColor: dark ? '#FFFFFF' : '#202027',
        navigationBarColor: dark ? '#121317' : '#F5F5F7',
        navigationBarContentColor: dark ? '#FFFFFF' : '#111111'
      }).catch((err: Error): void => {
        hilog.error(DOMAIN, 'testTag', 'Failed to update navigation colors: %{public}s', String(err));
      });
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to update window colors: %{public}s', String(err));
    }
  }

  private updateReaderTopInset(): void {
    if (this.mainWindow === undefined) return;
    try {
      const cutout = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT).topRect;
      const system = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect;
      const cutoutBottom = cutout.height > 0 ? cutout.top + cutout.height : 0;
      const systemBottom = system.height > 0 ? system.top + system.height : 0;
      AppStorage.setOrCreate<number>('readerTopInsetPx', Math.max(cutoutBottom, systemBottom));
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to query reader camera inset: %{public}s', String(err));
    }
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleReaderWant(want);
  }

  private handleReaderWant(want: Want): void {
    const id = want.parameters?.openBookId;
    if (typeof id === 'string' && id.length > 0) AppStorage.setOrCreate<string>('openLocalBookId', id);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    try {
      const mainWindow = windowStage.getMainWindowSync();
      this.mainWindow = mainWindow;
      mainWindow.setWindowLayoutFullScreen(false);
      // Main pages keep the status bar. The reader owns its immersive session.
      mainWindow.setWindowSystemBarEnable(['status', 'navigation']);
      this.updateReaderTopInset();
      mainWindow.on('avoidAreaChange', this.onAvoidAreaChanged);
      this.updateColorMode(this.context.config);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to enter immersive mode. Cause: %{public}s', JSON.stringify(err));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      // Match the sans UI of the Android edition without changing system preferences.
      try {
        this.context.getApplicationContext().setFont('HarmonyOS Sans SC');
      } catch (_) {
        hilog.warn(DOMAIN, 'testTag', 'Using device default typeface');
      }
    });
  }

  onWindowStageDestroy(): void {
    try {
      this.mainWindow?.off('avoidAreaChange', this.onAvoidAreaChanged);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to detach avoid-area listener: %{public}s', String(err));
    }
    this.mainWindow = undefined;
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    AppStorage.setOrCreate<boolean>('appInForeground', true);
    this.updateReaderTopInset();
    this.updateColorMode(this.context.config);
    this.observeNetwork();
    SourceHealth.foreground(this.context);
    ComicUpdates.foreground(this.context);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    AppStorage.setOrCreate<boolean>('appInForeground', false);
    SourceHealth.pause();
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
