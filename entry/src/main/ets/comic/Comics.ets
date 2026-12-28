import type { ComicOptions } from '../model/Models';

export class ComicSource {
  key: string;
  name: string;
  help: string;
  enabled: boolean;
  aggregate: boolean;
  latency: number = -1;
  message: string = '';
  constructor(key: string, name: string, help: string, enabled: boolean, aggregate: boolean = false) {
    this.key = key;
    this.name = name;
    this.help = help;
    this.enabled = enabled;
    this.aggregate = aggregate;
  }
  static defaults(): ComicSource[] {
    return [
      new ComicSource('mangadex','MangaDex','全年龄漫画，支持多语言与译本。只提供在线阅读。',true,true),
      new ComicSource('pixiv','Pixiv','单独搜索公开的全年龄漫画和静态插画。关注保存在本机。',true),
      new ComicSource('bangumi','Bangumi','只向站点查询公开作品名。匹配无歧义时补充中文资料和评分。',false),
      new ComicSource('xkcd','xkcd','按期号或最新一期浏览，互动作品到原站打开。',false,true),
      new ComicSource('komga','Komga','连接自己的 HTTPS 书库。支持授权下载和手动同步页码。',false),
      new ComicSource('kavita','Kavita','使用个人 HTTPS OPDS 目录。只显示同源子目录和可分页条目。',false)
    ];
  }
  static nameOf(source: string): string {
    return ComicSource.defaults().find((s: ComicSource): boolean => s.key === source)?.name ?? '未知来源';
  }
  static personal(source: string): boolean { return source === 'komga' || source === 'kavita'; }
  static publicReader(source: string): boolean { return ['mangadex','pixiv','xkcd'].includes(source); }
}

export class ComicQuery {
  term: string = '';
  page: number = 0;
  sort: string = 'rating';
  lang: string = '';
  tag: string = '';
  status: string = '';
  original: string = '';
  readable: boolean = false;
  period: string = 'weekly';
  art: boolean = false;
  fullText: boolean = false;
  kind: string = '';
  target: string = '';
}

export class ComicTag {
  id: string;
  title: string;
  constructor(id: string, title: string) { this.id = id; this.title = title; }
}

export class ComicWork {
  source: string;
  id: string;
  scope: string = '';
  title: string = '';
  original: string = '';
  description: string = '';
  caption: string = '';
  chineseTitle: boolean = false;
  chineseSummary: boolean = false;
  authors: string[] = [];
  aliases: string[] = [];
  year: string = '';
  state: string = '';
  languages: string[] = [];
  cover: string = '';
  link: string = '';
  tags: ComicTag[] = [];
  type: string = 'manga';
  score: string = '';
  creator: string = '';
  series: string = '';
  seriesTitle: string = '';
  next: string = '';
  previous: string = '';
  count: number = 0;
  views: number = 0;
  rank: number = 0;
  directory: boolean = false;
  // Only for in-memory browsing. Never include a personal endpoint in a stored work.
  location: string = '';
  constructor(source: string = '', id: string = '') {
    this.source = source;
    this.id = id;
  }
}

export class ComicList {
  title: string = '';
  more: boolean = false;
  suggestions: string[] = [];
  items: ComicWork[] = [];
  failures: ComicTag[] = [];
}

export class ComicIssue {
  id: string;
  title: string;
  number: string = '';
  volume: string = '';
  group: string = '';
  language: string = '';
  pages: number = 0;
  date: string = '';
  constructor(id: string = '',title: string = '',pages: number = 0) {
    this.id = id;
    this.title = title;
    this.pages = pages;
  }
  static identity(item: ComicIssue): string {
    return item.number ? 'v' + item.volume + '|c' + item.number : 'id|' + item.id;
  }

  static versions(issues: ComicIssue[], language: string, group: string, all: boolean): ComicIssue[] {
    if (all || !language) return issues.slice();
    const match = new Map<string,ComicIssue>();
    const score = (v: ComicIssue): number => (group && v.group === group ? 4 : 0) + (v.language === language ? 2 : 0);
    for (const issue of issues) {
      if (issue.language !== language && !(language.startsWith('zh') && issue.language.startsWith('zh'))) continue;
      const key = ComicIssue.identity(issue);
      const previous = match.get(key);
      if (!previous || score(issue) > score(previous)) match.set(key,issue);
    }
    return Array.from(match.values());
  }

  static additions(oldList: ComicIssue[], nextList: ComicIssue[]): number {
    const oldIds = new Set<string>(oldList.map((c: ComicIssue): string => ComicIssue.identity(c)));
    const available = new Set<string>(nextList.map((c: ComicIssue): string => c.id));
    if (oldList.some((c: ComicIssue): boolean => !available.has(c.id))) return -1;
    const additions = new Set<string>();
    for (const row of nextList) if (!oldIds.has(ComicIssue.identity(row))) additions.add(ComicIssue.identity(row));
    return additions.size;
  }
}

export class ComicSheet {
  uri: string;
  preview: string;
  original: string;
  width: number;
  height: number;
  constructor(uri: string,preview: string = '',original: string = '',width: number = 0,height: number = 0) {
    this.uri = uri;
    this.preview = preview;
    this.original = original;
    this.width = width;
    this.height = height;
  }
  static address(sheet: ComicSheet, quality: number): string {
    return (quality === 0 ? sheet.preview : quality === 2 ? sheet.original : '') || sheet.uri;
  }
}

export class ComicVisit {
  work: ComicWork = new ComicWork();
  issue: string = '';
  label: string = '';
  page: number = 0;
  total: number = 0;
  at: number = 0;
  options?: ComicOptions;
}

export class ComicSubscription {
  work: ComicWork = new ComicWork();
  issues: ComicIssue[] = [];
  language: string = '';
  group: string = '';
  currentId: string = '';
  enabled: boolean = true;
  unread: string[] = [];
  refresh: string = '';
  checkedAt: number = 0;
}

export class ComicJob {
  key: string = '';
  issue: ComicIssue = new ComicIssue();
  at: number = 0;
  completed: number = 0;
  pages: number = 0;
  state: string = '等待';
  message: string = '';
  paused: boolean = false;
}

export class ComicProfile {
  sources: ComicSource[] = ComicSource.defaults();
  history: ComicVisit[] = [];
  artists: ComicTag[] = [];
  blocked: string[] = [];
  queries: string[] = [];
  originals: string[] = [];
  jobs: ComicJob[] = [];
  columns: number = 2;
  script: string = '';
  timed: boolean = false;
  trackWifi: boolean = false;
  notify: boolean = false;
  wifi: boolean = true;
  lastCheck: number = 0;
  artistLatest: Record<string,string> = {};
  artistUnread: string[] = [];
}

export function comicKey(work: ComicWork): string {
  return work.source + ':' + work.scope + ':' + work.id;
}

export function comicError(e: Error): string {
  const message = e?.message || '';
  if (!/[\u4e00-\u9fa5]/.test(message) || /https?:|[\r\n]|@|token|secret|password/i.test(message)) return '无法完成请求，请检查网络后重试';
  return message.slice(0,95);
}
