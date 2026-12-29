import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export class OnboardingStepInfo {
  id: string = '';
  title: string = '';
  body: string = '';
  section: string = '';
  tab: string = '';
  targetId: string = '';
  isWelcome: boolean = false;
  isReader: boolean = false;
  indexInSection: number = 0;
  sectionTotal: number = 0;

  constructor(id: string, title: string, body: string, section: string, tab: string, targetId: string,
    isWelcome: boolean, isReader: boolean, indexInSection: number, sectionTotal: number) {
    this.id = id;
    this.title = title;
    this.body = body;
    this.section = section;
    this.tab = tab;
    this.targetId = targetId;
    this.isWelcome = isWelcome;
    this.isReader = isReader;
    this.indexInSection = indexInSection;
    this.sectionTotal = sectionTotal;
  }
}

export class OnboardingTransition {
  nextStepId: string = '';
  deferred: boolean = false;
  completed: boolean = false;

  constructor(nextStepId: string, deferred: boolean, completed: boolean) {
    this.nextStepId = nextStepId;
    this.deferred = deferred;
    this.completed = completed;
  }
}

/** Versioned onboarding cursor (v2). Real user visits and books survive replay. */
export class OnboardingManager {
  static readonly VERSION: number = 2;
  private static readonly PREFS_NAME: string = 'onboarding';
  private static readonly VERSION_KEY: string = 'tutorialVersion';
  private static readonly CURSOR_KEY: string = 'tutorialStep';
  private static readonly DEFERRED_KEY: string = 'deferredReader';
  private static readonly READER_OPENED_KEY: string = 'readerOpened';
  private static readonly ONLINE_VISITED_KEY: string = 'onlineVisited';

  static readonly STEPS: Array<OnboardingStepInfo> = [
    new OnboardingStepInfo('NAV', '认识导航',
      '在「书架」继续阅读，去「发现」搜书，去「广场」看榜单。「足迹」记录阅读统计，「我的」可以管理账号和设置。',
      '初识 Zeroria', 'shelf', '', true, false, 1, 6),
    new OnboardingStepInfo('BOOKS', '导入书籍',
      '书架右上角点「＋」，或到「我的 → 本机导入」选择 TXT 或 EPUB（含漫画 EPUB）。导入后可离线阅读，进度、书签和笔记保存在本机。',
      '初识 Zeroria', 'shelf', '', true, false, 2, 6),
    new OnboardingStepInfo('FIND', '发现与广场',
      '在「发现」输入书名、作者、网址或番茄作品 ID，选择书源。也可以去「广场」逛起点和番茄榜单，点开作品查看详情。',
      '初识 Zeroria', 'shelf', '', true, false, 3, 6),
    new OnboardingStepInfo('SVIP', '番茄 SVIP',
      '我的 → 登录账号 → 番茄小说 → 去登录。\n在官网登录后点「完成」，所有番茄书共用登录状态。SVIP 可读取网页授权章节，登录后仍需手动选书下载。',
      '初识 Zeroria', 'shelf', '', true, false, 4, 6),
    new OnboardingStepInfo('READ', '阅读与下载',
      '在「发现」预览目录，选 TXT 或 EPUB。到「下载管理」查看进度、暂停或续传。\n轻触正文中间打开阅读菜单，长按文字可做标记和笔记。',
      '初识 Zeroria', 'shelf', '', true, false, 5, 6),
    new OnboardingStepInfo('PROFILE', '我的与同步',
      '在「我的」设置 WebDAV，或导出文字书备份。清除在线章节缓存不会删除书架上的书。',
      '初识 Zeroria', 'shelf', '', true, false, 6, 6),

    new OnboardingStepInfo('DISCOVER', '发现 · 在线搜书',
      '知道书名或作者时，切到「发现」页搜索多书源并合并同名结果。',
      '操作引导', 'discover', 'guide_discover_root', false, false, 1, 13),
    new OnboardingStepInfo('PLAZA', '广场 · 逛榜单',
      '还没想好读什么？这里有起点和番茄的热门作品与精选榜单。',
      '操作引导', 'plaza', 'guide_plaza_root', false, false, 2, 13),
    new OnboardingStepInfo('IMPORT', '本机导入',
      '点书架右上角菜单选择手机里的 TXT 或 EPUB，导入后直接离线阅读。',
      '操作引导', 'shelf', 'guide_shelf_import', false, false, 3, 13),
    new OnboardingStepInfo('SEARCH', '输入你想找的书',
      '输入书名、作者、详情页网址或番茄作品 ID，再点搜索。',
      '操作引导', 'discover', 'guide_discover_root', false, false, 4, 13),
    new OnboardingStepInfo('SOURCES', '选择书源',
      '可以同时搜索多个书源，点开同名作品后再对比来源和最新章。',
      '操作引导', 'discover', 'guide_discover_root', false, false, 5, 13),
    new OnboardingStepInfo('FORMAT', '选择下载格式',
      '在目录预览中选择 TXT 或 EPUB，确认可读章节后再开始后台下载。',
      '操作引导', 'discover', 'guide_discover_root', false, false, 6, 13),
    new OnboardingStepInfo('TASKS', '查看下载任务',
      '在下载管理查看进度。首章就绪出现「立即阅读」后，就能边下边读。',
      '操作引导', 'discover', 'guide_discover_root', false, false, 7, 13),
    new OnboardingStepInfo('SITES', '切换榜单来源',
      '在起点中文网和番茄小说之间切换，右上角可选男频、女频。',
      '操作引导', 'plaza', 'guide_plaza_root', false, false, 8, 13),
    new OnboardingStepInfo('CHARTS', '浏览全部榜单',
      '从这里挑选起点或番茄分类榜单。番茄作品详情页可直接查看目录与下载。',
      '操作引导', 'plaza', 'guide_plaza_root', false, false, 9, 13),
    new OnboardingStepInfo('ACCOUNT', '管理番茄账号',
      '未登录时点「登录账号」。已启用网页登录后，可随时切回「仅用公开章节」。',
      '操作引导', 'home', 'guide_home_account', false, false, 10, 13),
    new OnboardingStepInfo('SYNC', 'WebDAV 同步',
      '用自己的 WebDAV 目录同步书籍、进度和笔记。使用云端书架前，请确认其他设备也支持按书同步。',
      '操作引导', 'home', 'guide_home_sync', false, false, 11, 13),
    new OnboardingStepInfo('DOWNLOADS', '在线搜书与浏览器',
      '这里也能快速进入在线搜书或内置浏览器，网页阅读同样支持深浅色。',
      '操作引导', 'home', 'guide_home_online', false, false, 12, 13),
    new OnboardingStepInfo('CACHE', '清除缓存',
      '选择「清除在线章节缓存」释放临时空间，书架上的书和阅读进度会保留。',
      '操作引导', 'home', 'guide_home_cache', false, false, 13, 13),

    new OnboardingStepInfo('MENU', '轻触正文中间',
      '轻触正文中央呼出或收起顶部和底部悬浮菜单，随时查看进度或返回书架。',
      '阅读操作', 'reader', '', false, true, 1, 4),
    new OnboardingStepInfo('CATALOG', '目录与笔记',
      '点「目录」跳转章节。在侧栏可切换书签和笔记，漫画 EPUB 会展示缩略图网格。',
      '阅读操作', 'reader', 'guide_reader_0', false, true, 2, 4),
    new OnboardingStepInfo('BOOKMARK', '收藏与划线',
      '点「书签」收藏当前位置，再次点击可取消。长按正文可选中文字并划线写笔记。',
      '阅读操作', 'reader', 'guide_reader_1', false, true, 3, 4),
    new OnboardingStepInfo('SETTINGS', '设置阅读方式',
      '点「设置」调整字号、行距、纸张配色，选择上下滚动、左右翻页或仿真翻页。',
      '阅读操作', 'reader', 'guide_reader_3', false, true, 4, 4),

    new OnboardingStepInfo('EMPTY', '打开第一本书',
      '在「书架」导入书籍，或从「发现」下载。第一次打开文字书时，会继续介绍阅读菜单。',
      '操作引导', 'shelf', 'guide_shelf_import', false, false, 1, 1)
  ];

  private static memoryVersion: number = 0;
  private static memoryCursor: string = '';
  private static memoryDeferred: boolean = false;
  private static memoryReaderOpened: boolean = false;
  private static memoryOnlineVisited: boolean = false;

  private static openPrefs(context?: common.UIAbilityContext): preferences.Preferences | undefined {
    if (context === undefined) {
      return undefined;
    }
    try {
      return preferences.getPreferencesSync(context, { name: OnboardingManager.PREFS_NAME });
    } catch (_) {
      return undefined;
    }
  }

  private static read(db: preferences.Preferences | undefined, key: string, initial: preferences.ValueType,
    fallback: preferences.ValueType): preferences.ValueType {
    if (!db) return fallback;
    try {
      return db.getSync(key, initial);
    } catch (_) {
      console.warn('Cannot read tutorial state, using session values');
      return fallback;
    }
  }

  private static async flush(db: preferences.Preferences): Promise<void> {
    try {
      await db.flush();
    } catch (_) {
      console.warn('Cannot persist tutorial progress, keeping session values');
    }
  }

  static findStep(id: string): OnboardingStepInfo | undefined {
    return OnboardingManager.STEPS.find((item: OnboardingStepInfo): boolean => item.id === id);
  }

  private static savedStep(context?: common.UIAbilityContext): OnboardingStepInfo | undefined {
    const db = OnboardingManager.openPrefs(context);
    const version = OnboardingManager.read(db, OnboardingManager.VERSION_KEY, 0, OnboardingManager.memoryVersion) as number;
    if (version < OnboardingManager.VERSION) {
      return OnboardingManager.STEPS[0];
    }
    const cursor = OnboardingManager.read(db, OnboardingManager.CURSOR_KEY, '', OnboardingManager.memoryCursor) as string;
    if (cursor.length === 0) {
      return undefined;
    }
    return OnboardingManager.findStep(cursor) ?? OnboardingManager.STEPS[0];
  }

  private static isDeferred(context?: common.UIAbilityContext): boolean {
    const db = OnboardingManager.openPrefs(context);
    return OnboardingManager.read(db, OnboardingManager.DEFERRED_KEY, false, OnboardingManager.memoryDeferred) as boolean;
  }

  // A reader step must only appear over a real text book. A pre-v2 installation
  // with an existing library needs the changes guide, not a repeat of the basics.
  static resume(context: common.UIAbilityContext,existing: boolean): OnboardingStepInfo | undefined {
    const db = OnboardingManager.openPrefs(context);
    // Skip migration when the old cursor cannot be read. Never overwrite it with a default.
    if (!db) return undefined;
    const version = OnboardingManager.read(db, OnboardingManager.VERSION_KEY, 0, -1) as number;
    if (version < 0) return undefined;
    if (version < OnboardingManager.VERSION && (existing || version > 0)) {
      OnboardingManager.skip(context);
      return undefined;
    }
    const step = OnboardingManager.current(context);
    if (step?.isReader) {
      OnboardingManager.save(context,step.id,true);
      return undefined;
    }
    return step;
  }

  static current(context?: common.UIAbilityContext): OnboardingStepInfo | undefined {
    if (OnboardingManager.isDeferred(context)) {
      return undefined;
    }
    return OnboardingManager.savedStep(context);
  }

  static deferredReader(context?: common.UIAbilityContext): OnboardingStepInfo | undefined {
    if (!OnboardingManager.isDeferred(context)) {
      return undefined;
    }
    const step = OnboardingManager.savedStep(context);
    return step !== undefined && step.isReader ? step : undefined;
  }

  static save(context: common.UIAbilityContext | undefined, stepId: string, deferred: boolean): void {
    OnboardingManager.memoryVersion = OnboardingManager.VERSION;
    OnboardingManager.memoryCursor = stepId;
    OnboardingManager.memoryDeferred = deferred;
    const db = OnboardingManager.openPrefs(context);
    if (db !== undefined) {
      try {
        db.putSync(OnboardingManager.VERSION_KEY, OnboardingManager.VERSION);
        db.putSync(OnboardingManager.CURSOR_KEY, stepId);
        db.putSync(OnboardingManager.DEFERRED_KEY, deferred);
        OnboardingManager.flush(db);
      } catch (_) {
        console.warn('Cannot save tutorial progress, keeping session values');
      }
    }
  }

  static skip(context?: common.UIAbilityContext): void {
    OnboardingManager.save(context, '', false);
  }

  static replay(context?: common.UIAbilityContext): OnboardingStepInfo {
    OnboardingManager.save(context, 'NAV', false);
    return OnboardingManager.STEPS[0];
  }

  static prevStep(currentId: string): OnboardingStepInfo | undefined {
    const idx = OnboardingManager.STEPS.findIndex((s: OnboardingStepInfo): boolean => s.id === currentId);
    if (idx <= 0) {
      return undefined;
    }
    const step = OnboardingManager.STEPS[idx];
    if (!step.isWelcome) {
      return undefined;
    }
    return OnboardingManager.STEPS[idx - 1];
  }

  static nextTransition(currentId: string, hasTextBook: boolean, inDeferredReader: boolean): OnboardingTransition {
    if (currentId === 'EMPTY') {
      return new OnboardingTransition('MENU', true, false);
    }
    if (currentId === 'SETTINGS') {
      return new OnboardingTransition('', false, true);
    }
    if (currentId === 'CACHE') {
      if (hasTextBook) {
        return new OnboardingTransition('MENU', false, false);
      }
      return new OnboardingTransition('EMPTY', false, false);
    }
    const idx = OnboardingManager.STEPS.findIndex((s: OnboardingStepInfo): boolean => s.id === currentId);
    if (idx < 0 || idx + 1 >= OnboardingManager.STEPS.length) {
      return new OnboardingTransition('', false, true);
    }
    const next = OnboardingManager.STEPS[idx + 1];
    return new OnboardingTransition(next.id, inDeferredReader && next.isReader, false);
  }

  static markReaderOpened(context?: common.UIAbilityContext): void {
    OnboardingManager.memoryReaderOpened = true;
    const db = OnboardingManager.openPrefs(context);
    if (db !== undefined) {
      try {
        db.putSync(OnboardingManager.READER_OPENED_KEY, true);
        OnboardingManager.flush(db);
      } catch (_) {
        console.warn('Cannot save tutorial visit, keeping session values');
      }
    }
  }

  static hasOpenedReader(context?: common.UIAbilityContext): boolean {
    const db = OnboardingManager.openPrefs(context);
    return OnboardingManager.read(db, OnboardingManager.READER_OPENED_KEY, false,
      OnboardingManager.memoryReaderOpened) as boolean;
  }

  static markOnlineVisited(context?: common.UIAbilityContext): void {
    OnboardingManager.memoryOnlineVisited = true;
    const db = OnboardingManager.openPrefs(context);
    if (db !== undefined) {
      try {
        db.putSync(OnboardingManager.ONLINE_VISITED_KEY, true);
        OnboardingManager.flush(db);
      } catch (_) {
        console.warn('Cannot save tutorial visit, keeping session values');
      }
    }
  }

  static hasVisitedOnline(context?: common.UIAbilityContext): boolean {
    const db = OnboardingManager.openPrefs(context);
    return OnboardingManager.read(db, OnboardingManager.ONLINE_VISITED_KEY, false,
      OnboardingManager.memoryOnlineVisited) as boolean;
  }
}
