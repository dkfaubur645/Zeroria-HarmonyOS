export class SourceSearchData {
  name: string = '';
  s: string = '';
  searchkey: string = '';
  searchtype: string = '';
  Submit: string = '';
  submit: string = '';
  searchKey: string = '';
  type: string = '';
}

export class SourceSearchRule {
  timeoutMillis: number = 0;
  url: string = '';
  method: string = 'get';
  data: SourceSearchData = new SourceSearchData();
  result: string = '';
  bookName: string = '';
  author: string = '';
  category: string = '';
  latestChapter: string = '';
  lastUpdateTime: string = '';
  status: string = '';
  nextPage: string = '';
  disabled: boolean = false;
  stripTitlePrefix: boolean = false;
  cookies: string = '';
  minIntervalMillis: number = 0;
}

export class SourceBookRule {
  timeoutMillis: number = 0;
  url: string = '';
  bookName: string = '';
  author: string = '';
  category: string = '';
  intro: string = '';
}

export class SourceTocRule {
  timeoutMillis: number = 0;
  url: string = '';
  baseUri: string = '';
  item: string = '';
  list: string = '';
  nextPage: string = '';
  isDesc: boolean = false;
}

export class SourceChapterRule {
  timeoutMillis: number = 0;
  title: string = '';
  content: string = '';
  filterTxt: string = '';
  filterTag: string = '';
  nextPage: string = '';
  nextPageInJs: string = '';
  nextChapterLink: string = '';
  sameChapterOnly: boolean = false;
}

export class SourceCrawlRule {
  timeoutMillis: number = 15000;
  minIntervalMillis: number = 0;
  maxIntervalMillis: number = 0;
  maxRetries: number = 2;
  concurrency: number = 1;
}

export class OnlineSource {
  version: number = 0;
  api: number = 1;
  browserProfile?: string;
  defaultSelected?: boolean;
  mayRequireVerification?: boolean;
  historic?: boolean;
  id: string = '';
  name: string = '';
  baseUrl: string = '';
  enabled: boolean = true;
  needProxy: boolean = false;
  comment: string = '';
  search: SourceSearchRule = new SourceSearchRule();
  book: SourceBookRule = new SourceBookRule();
  toc: SourceTocRule = new SourceTocRule();
  chapter: SourceChapterRule = new SourceChapterRule();
  crawl: SourceCrawlRule = new SourceCrawlRule();
}
