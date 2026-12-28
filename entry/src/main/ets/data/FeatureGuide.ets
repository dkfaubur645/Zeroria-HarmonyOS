import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { OnboardingStepInfo } from './OnboardingManager';

class GuideItem {
  id: string;
  topic: string;
  title: string;
  body: string;
  tab: string;
  target: string;
  constructor(key: string,topic: string,title: string,body: string,tab: string,target: string = '') {
    this.id = 'ADD_' + key;
    this.topic = topic;
    this.title = title;
    this.body = body;
    this.tab = tab;
    this.target = target;
  }
}

class GuideProgress {
  done: string[] = [];
  route: string[] = [];
  at: number = 0;
}

// The stable item IDs, not the app build number, control what returning readers see.
// A comic opened from either shelf shares the same independent reader tutorial.
export class FeatureGuide {
  static readonly ITEMS: GuideItem[] = [
    new GuideItem('SHELVES','shelf','小说和漫画分开展示',
      '在书架顶部切换小说和漫画。两边可以各自选布局、排序和分组。长按一本书，就能进入书籍管理或多选。','shelf','guide_shelves'),
    new GuideItem('EXPORT','shelf','带走原书和笔记',
      '长按文字书可导出原文件，也能用本机章节重建 TXT 或 EPUB。想保留原排版时选原文件，笔记可以单独导出。','shelf'),
    new GuideItem('PREVIEW','novel','先读一章再决定',
      '在「发现」搜索小说，打开目录后点可读章节就能试读。回到「最近在线阅读」可接着读，试读不会自动加入书架。','discover'),
    new GuideItem('RULES','novel','在应用内更新书源',
      '在「我的」打开小说书源管理，检查规则更新或测试连接。首页能访问时，仍可能有个别章节暂时无法读取。','home','guide_novel_sources'),
    new GuideItem('MANGA','manga','搜索漫画和插画',
      '打开「书架 → 漫画 → 搜漫画」。试读会留下浏览进度，点收藏后作品才加入漫画书架。点右上角「来源」管理漫画网站。','shelf','guide_shelves'),
    new GuideItem('MANGA_FILES','manga','导入和离线阅读',
      '用书架右上角的「＋」导入漫画 EPUB、CBZ、ZIP 或图片目录。清除漫画临时缓存会保留本机导入和明确保存的离线页。','shelf','guide_shelf_import'),
    new GuideItem('CLOUD','cloud','自己选书，再同步',
      '在「我的 → WebDAV 同步」先预览云端书架。启用后，选择仅下载副本、上传一次或持续同步。旧版清单仍保留，进度不会继续跟随新版。','home','guide_home_sync'),
    new GuideItem('DEVICES','cloud','给不同设备分配书单',
      '进入云端书架的「设备」页，分别选书和同步内容。停止同步会保留两端副本。同一账号仍可看到云端目录和已上传的笔记。','home','guide_home_sync'),
    new GuideItem('BATCH','cloud','批量管理云端书架',
      '多选后可选中已显示的书，也能全选筛选结果。确认前请核对书名、数量和受影响的设备。','home','guide_home_sync'),
    new GuideItem('HISTORY','shelf','查看导入结果',
      '在「我的 → 导入历史」查看失败原因，重新选择原文件即可重试。清空记录不会影响已导入的书。','home'),
    new GuideItem('OFFLINE','manga','管理离线分册',
      '在漫画离线管理中按分册多选暂停、续传或移除。移除只清理本机副本，收藏和页码保留。','shelf','guide_shelves'),
    new GuideItem('BARS','comic','轻触画面中间',
      '轻点画面中间隐藏或显示工具栏，专心看漫画。','comic','guide_comic_center'),
    new GuideItem('PAGES','comic','翻页与定位',
      '单页模式下左右滑动或点画面两侧翻页。拖动底部进度条可以跳到指定页。','comic','guide_comic_slider'),
    new GuideItem('MODE','comic','选择阅读模式',
      '可切换左右翻页方向。长条漫画适合纵向连续滚动，横屏时可以选择双页阅读。','comic','guide_comic_mode'),
    new GuideItem('COMIC_SETTINGS','comic','调整阅读体验',
      '点「设置」调整亮度、背景、缩放和裁边。阅读偏好可按作品保存。','comic','guide_comic_settings'),
    new GuideItem('THUMBS','comic','打开漫画目录',
      '点「目录」切换章节或选页。回到书架后，在继续阅读卡片上接着上次的位置阅读。','comic','guide_comic_contents')
  ];
  private static memory: Map<string,string> = new Map<string,string>();

  static owns(id: string): boolean { return id.startsWith('ADD_'); }

  private static storage(context: common.UIAbilityContext): preferences.Preferences | undefined {
    try { return preferences.getPreferencesSync(context,{name:'onboarding'}); } catch (_) { return undefined; }
  }

  private static items(topic: string): GuideItem[] {
    return FeatureGuide.ITEMS.filter((item: GuideItem): boolean => topic === 'all' ? item.topic !== 'comic' : item.topic === topic);
  }

  private static read(context: common.UIAbilityContext,comic: boolean): GuideProgress {
    const key = comic ? 'features.comic' : 'features.main';
    const db = FeatureGuide.storage(context);
    let raw = FeatureGuide.memory.get(key) ?? '';
    try { if (db) raw = db.getSync(key,'') as string; } catch (_) {}
    if (raw) {
      try {
        const value = JSON.parse(raw) as GuideProgress;
        const allowed = FeatureGuide.items(comic ? 'comic' : 'all').map((item: GuideItem): string => item.id);
        if (Array.isArray(value.done) && Array.isArray(value.route) && Number.isSafeInteger(value.at) && value.at >= 0) {
          value.done = value.done.filter((id: string): boolean => allowed.includes(id));
          value.route = value.route.filter((id: string): boolean => allowed.includes(id));
          if (value.at >= value.route.length) { value.route = []; value.at = 0; }
          return value;
        }
      } catch (_) {}
    }
    return new GuideProgress();
  }

  private static write(context: common.UIAbilityContext,comic: boolean,state: GuideProgress): void {
    const key = comic ? 'features.comic' : 'features.main';
    const raw = JSON.stringify(state);
    FeatureGuide.memory.set(key,raw);
    try {
      const db = FeatureGuide.storage(context);
      if (db) {
        db.putSync(key,raw);
        db.flush().catch(() => {});
      }
    } catch (_) {}
  }

  private static show(state: GuideProgress): OnboardingStepInfo | undefined {
    const page = FeatureGuide.ITEMS.find((item: GuideItem): boolean => item.id === state.route[state.at]);
    if (!page) return undefined;
    return new OnboardingStepInfo(page.id,page.title,page.body,page.topic === 'comic' ? '漫画阅读器' : '新增功能',
      page.tab,page.target,false,page.topic === 'comic',state.at+1,state.route.length);
  }

  static pending(context: common.UIAbilityContext,comic: boolean = false): OnboardingStepInfo | undefined {
    const state = FeatureGuide.read(context,comic);
    if (!state.route.length) {
      state.route = FeatureGuide.items(comic ? 'comic' : 'all').map((item: GuideItem): string => item.id)
        .filter((key: string): boolean => !state.done.includes(key));
      state.at = 0;
      if (!state.route.length) return undefined;
      FeatureGuide.write(context,comic,state);
    }
    return FeatureGuide.show(state);
  }

  static replay(context: common.UIAbilityContext, topic: string): OnboardingStepInfo | undefined {
    const comic = topic === 'comic';
    const state = FeatureGuide.read(context,comic);
    state.route = FeatureGuide.items(topic).map((item: GuideItem): string => item.id);
    state.at = 0;
    if (!state.route.length) return undefined;
    FeatureGuide.write(context,comic,state);
    return FeatureGuide.show(state);
  }

  static move(context: common.UIAbilityContext,id: string,delta: number): OnboardingStepInfo | undefined {
    const comic = FeatureGuide.items('comic').some((item: GuideItem): boolean => item.id === id);
    const state = FeatureGuide.read(context,comic);
    if (state.route[state.at] !== id) return FeatureGuide.show(state);
    if (delta > 0) {
      if (!state.done.includes(id)) state.done.push(id);
      state.at++;
      if (state.at >= state.route.length) { state.at = 0; state.route = []; }
    } else if (state.at > 0) state.at--;
    FeatureGuide.write(context,comic,state);
    return FeatureGuide.show(state);
  }

  static skip(context: common.UIAbilityContext,comic: boolean = false): void {
    const state = FeatureGuide.read(context,comic);
    const ids = state.route.length ? state.route : FeatureGuide.items(comic ? 'comic' : 'all').map((item: GuideItem): string => item.id);
    state.done = Array.from(new Set<string>(state.done.concat(ids)));
    state.at = 0;
    state.route = [];
    FeatureGuide.write(context,comic,state);
  }
}
