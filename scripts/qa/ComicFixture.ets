import { common } from '@kit.AbilityKit';
import { ComicPort, ComicRequest, ComicReply, ComicTransport } from '../comic/ComicTransport';
import { ComicStorage } from '../data/ComicStorage';
import { DataCodec } from '../data/DataCodec';
import { PersonalLibrary } from '../comic/PersonalLibrary';
import { ComicQuery } from '../comic/Comics';
import { Pixiv } from '../comic/Pixiv';
import { ComicService } from '../comic/ComicService';
import { ComicQueue } from '../comic/ComicQueue';
import { ComicProfile, comicKey } from '../comic/Comics';
import { ComicOptions } from '../model/Models';
import { ComicMetadata } from '../comic/ComicMetadata';

export class ComicFixture implements ComicPort {
  private image: Uint8Array;
  private page: number = 1;
  blockPage: boolean = false;
  firstPageCalls: number = 0;
  private delayed: boolean = false;
  private inBackground: number = 0;
  private pix: string = '{"id":"520","userId":"44","userName":"示例画师","title":"雲と空","description":"Example","illustType":1,' +
    '"pageCount":3,"url":"https://i.pximg.net/test.jpg","xRestrict":0,"restrict":0,"tags":["空"],' +
    '"titleCaptionTranslation":{"workTitle":"云和天空","workCaption":"测试专用的三张色卡"}}';
  private series: string = '{"id":"book","metadata":{"title":"示例系列","summary":"本机验证"},"booksCount":2}';
  constructor(ctx: common.UIAbilityContext) { this.image = ctx.resourceManager.getRawFileContentSync('qa-picture.png'); }

  private reply(value: string): ComicReply { return new ComicReply(200,DataCodec.encode(value)); }

  async send(req: ComicRequest): Promise<ComicReply> {
    const uri = req.uri;
    if (uri.startsWith('https://example.invalid/sub/api/v1/')) {
      if (req.headers['X-API-Key'] !== 'test-only') return new ComicReply(401,new Uint8Array(0));
      if (uri.includes('series/list?') && req.method === 'POST') return this.reply('{"last":true,"content":[' + this.series + ']}');
      if (uri.endsWith('series/book')) return this.reply(this.series);
      if (uri.includes('/book/books?')) return this.reply('{"last":true,"content":[{"id":"a","name":"上册"},{"id":"b","name":"下册"}]}');
      if (uri.endsWith('/books/a') || uri.endsWith('/books/b')) {
        return this.reply('{"id":"' + uri.slice(-1) + '","media":{"pagesCount":3},"readProgress":{"page":' + this.page + '}}');
      }
      if (uri.endsWith('read-progress') && req.method === 'PATCH' && req.body === '{"page":2}') {
        this.page = 2;
        return new ComicReply(204,new Uint8Array(0));
      }
      if (uri.endsWith('/file') && req.headers['Range'] === 'bytes=0-0') return new ComicReply(206,DataCodec.encode('P'));
      if (uri.endsWith('/pages/1')) this.firstPageCalls++;
      if (this.delayed && uri.includes('/pages/')) {
        await new Promise<void>((resolve) => setTimeout(resolve,1100));
        if (AppStorage.get<boolean>('appInForeground') === false) this.inBackground++;
      }
      if (this.blockPage && uri.endsWith('/pages/2')) return new ComicReply(503,new Uint8Array(0));
      if (uri.includes('/pages/') || uri.endsWith('thumbnail')) return new ComicReply(200,this.image);
    }
    if (uri === 'https://opds.invalid/v/root?token=sample') {
      return this.reply('<?xml version="1.0"?><feed><title>示例书库</title><entry><title>子目录</title>' +
        '<link type="application/atom+xml" href="child?key=local"/></entry><link rel="next" href="//untrusted.invalid/external"/></feed>');
    }
    if (uri === 'https://opds.invalid/v/child?key=local') {
      return this.reply('<feed><entry><title>分页条目</title>' +
        '<link rel="http://vaemendis.net/opds-pse/stream" href="../reader/%7BpageNumber%7D?w={maxWidth}&amp;k=sample" pse:count="2"/>' +
        '</entry><link rel="next" href="root?token=sample"/></feed>');
    }
    if (/^https:\/\/opds\.invalid\/reader\/[01]\?w=1920&k=sample$/.test(uri)) return new ComicReply(200,this.image);
    if (uri.startsWith('https://www.pixiv.net/ajax/') && req.headers['Referer'] === 'https://www.pixiv.net/') {
      if (uri.includes('search/manga/')) return this.reply('{"body":{"manga":{"lastPage":1,"data":[' + this.pix + ',{"id":"19","xRestrict":1}]}}}');
      if (uri.includes('illust/520/pages')) {
        const row = '{"width":120,"height":210,"urls":{"regular":"https://i.pximg.net/test.jpg"}}';
        return this.reply('{"body":[' + [row,row,row].join(',') + ']}');
      }
      if (uri.includes('illust/520?')) return this.reply('{"body":' + this.pix + '}');
    }
    if (uri === 'https://i.pximg.net/test.jpg' && req.headers['Referer'] === 'https://www.pixiv.net/') return new ComicReply(200,this.image);
    if (uri.startsWith('https://api.bgm.tv/')) return this.reply('{"data":[{"id":123,"type":1,"name_cn":"样本","name":"Example",' +
      '"date":"2025-01-01","infobox":[{"key":"作者","value":"QA"}],"rating":{"score":7.5},"summary":"示例简介"}]}');
    return new ComicReply(403,new Uint8Array(0));
  }

  async restart(ctx: common.UIAbilityContext): Promise<string> {
    const service = new ComicService(ctx,this);
    const queue = new ComicQueue(service);
    const p = service.library.profile();
    const row = p.jobs.find((j):boolean => j.key.startsWith('komga:'));
    if (!row || !row.completed || row.completed >= 3) throw new Error('进程未在中间页中断');
    queue.batch([row],'pause');
    await queue.run();
    const paused = service.library.profile().jobs.find((j):boolean => j.key === row.key);
    if (!paused?.paused || paused.completed !== row.completed) throw new Error('暂停失败');
    queue.batch([row],'resume');
    await queue.run();
    const saved = service.library.profile().jobs.find((j):boolean => j.key === row.key);
    if (this.firstPageCalls || saved?.completed !== 3) throw new Error('重复请求');
    const book = service.library.book(row.key);
    queue.batch([row],'remove');
    const after = service.library.book(row.key);
    const kept = book && after && book.id === after.id && book.currentPageIndex === after.currentPageIndex;
    return 'interrupted=' + row.completed + ' reused=true complete=3 kept=' + !!kept +
      ' removed=' + !service.library.profile().jobs.some((j):boolean => j.key === row.key);
  }

  async queue(ctx: common.UIAbilityContext, background: boolean = false): Promise<string> {
    const service = new ComicService(ctx,this);
    const library = service.library;
    const personal = PersonalLibrary.create(service.api,'komga','https://example.invalid/sub/','','test-only');
    personal.save();
    library.source('komga',true);
    library.update((p: ComicProfile): void => { p.wifi = false; });
    const work = (await personal.search('',0)).items[0];
    const issues = await personal.issues(work.id);
    const download = new ComicQueue(service);
    const key = comicKey(work);
    for (const j of library.profile().jobs) if (j.key === key) download.remove(j);
    library.add(service.api,work,issues,'','');
    download.enqueue(work,[issues[0]],true);
    if (background) {
      this.delayed = true;
      await download.run();
      const item = library.profile().jobs.find((job): boolean => job.key === key);
      return 'state=' + item?.state + ' pages=' + item?.completed + ' background=' + this.inBackground;
    }
    this.blockPage = true;
    await download.run();
    const interrupted = library.profile().jobs[0];
    if (interrupted.state !== '需重试' || interrupted.completed !== 1) throw new Error('断点状态错误');
    download.pause(interrupted,true);
    this.blockPage = false;
    await download.run();
    download.pause(interrupted,false);
    await download.run();
    const saved = library.profile().jobs[0];
    if (saved.state !== '已保存' || this.firstPageCalls !== 1) throw new Error('断点续传异常');
    service.clear('komga');
    const sheets = download.offline(work,issues[0]);
    const rows = ComicService.chapters(work,issues[0],sheets);
    const uri = await service.resolve(work,issues[0],sheets,rows[1],1,false);
    library.visit(work,issues[0],1,3,new ComicOptions());
    const restored = library.position(work);
    if (!uri || restored?.page !== 1) throw new Error('续读异常');
    library.update((p: ComicProfile): void => { p.wifi = true; });
    return 'interrupted=' + interrupted.completed + ' offline=' + sheets.length + ' requests1=' + this.firstPageCalls +
      ' resume=' + restored.page;
  }

  async test(ctx: common.UIAbilityContext): Promise<string> {
    const api = new ComicTransport(this);
    const storage = new ComicStorage(ctx);
    const komga = PersonalLibrary.create(api,'komga','https://example.invalid/sub/','','test-only');
    const work = (await komga.search('',0)).items[0];
    const issues = await komga.issues((await komga.detail(work)).id);
    const pages = await komga.pages(work,issues[0].id);
    await komga.authorize(issues[0].id);
    await storage.put('komga','qa-1',await komga.image(pages[0].uri),true);
    await komga.sendPage(issues[0].id,1);
    komga.save();
    const back = await PersonalLibrary.current(api,'komga',work.scope).readPage(issues[0].id);
    const kavita = PersonalLibrary.create(api,'kavita','https://opds.invalid/v/root?token=sample');
    const root = await kavita.browse();
    const feed = await kavita.browse(root.items[0].location);
    const entry = feed.items[0];
    kavita.save();
    kavita.remember(entry);
    entry.location = '';
    const streams = await kavita.pages(entry,entry.id);
    await storage.put('kavita','qa-1',await kavita.image(streams[1].uri));
    PersonalLibrary.forgetItem(entry.id);
    const pix = new Pixiv(api);
    const search = new ComicQuery();
    search.term = '空';
    const list = await pix.search(search);
    const art = await pix.pages(list.items[0].id);
    await storage.put('pixiv','qa-1',await api.image('pixiv',art[0].uri));
    const bg = await new ComicMetadata(api).bangumi('Example');
    if (back !== 1 || root.items.length !== 1 || feed.items.length !== 2 || streams.length !== 2 ||
      bg[0].score !== '7.5' || list.items.length !== 1 || list.items[0].title !== '云和天空') throw new Error('样本不符');
    return 'komga=' + issues.length + '/' + pages.length + ' patch=' + back + ' opds=' + streams.length +
      ' pix=' + art.length + ' bg=' + bg.length;
  }
}
