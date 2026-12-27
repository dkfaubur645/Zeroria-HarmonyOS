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
    new GuideItem('PAGES','comic','翻页和放大',
      '滑动切换页面，双指缩放查看细节。轻触画面打开阅读菜单，再点一次收起。','comic'),
    new GuideItem('THUMBS','comic','用缩略图跳转',
      '在阅读菜单打开目录，点缩略图跳到指定页。下次打开这本漫画时，可以从上次读到的地方继续。','comic'),
    new GuideItem('COMIC_SETTINGS','comic','每本漫画单独设置',
      '进入设置，选单页、双页或连续滚动。日漫可以调整翻页方向，长条漫画可用连续滚动，再选择自动滚动速度。','comic')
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
    return new OnboardingStepInfo(page.id,page.title,page.body,page.topic === 'comic' ? '漫画阅读' : '新增功能',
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
