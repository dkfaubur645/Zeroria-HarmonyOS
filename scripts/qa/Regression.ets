import { ShelfService } from '../data/ShelfService';
import { TrialSession } from '../data/TrialSession';
import { AvatarFiles } from '../data/AvatarFiles';
import { OnboardingManager } from '../data/OnboardingManager';
import { FeatureGuide } from '../data/FeatureGuide';
import { ImportLog } from '../data/ImportLog';
import { CatalogPreview, ChapterReference } from '../data/OnlineBookService';
import { OnlineBookResult } from '../model/Models';

import { preferences } from '@kit.ArkData';
import { CloudIdentity } from '../data/CloudIdentity';
import { FanqieWeb } from '../data/FanqieWeb';
import { Fanqie } from '../data/Fanqie';
import { DavFixture } from './DavFixture';
import { OnlineBookService, OnlineDownloadCancelToken } from '../data/OnlineBookService';
import { NovelReading, NovelPreferences } from '../data/NovelReading';
import { ComicStorage } from '../data/ComicStorage';
import { SourceCatalog, SourceTransfer } from '../data/SourceCatalog';
import { SourceHealth, HealthRow } from '../data/SourceHealth';
import { SourceProtocol } from '../data/SourceProtocol';
import { OnlineSource } from '../data/SourceModel';
import { SimpleHtml } from '../data/SimpleHtml';
import { DataCodec } from '../data/DataCodec';
import { TextAnchors } from '../data/TextAnchors';
import { CloudLedger, CloudEvent } from '../data/CloudLedger';
import { PrivateStore } from '../data/PrivateStore';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { http } from '@kit.NetworkKit';
import { window } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { BookRecord, BookmarkRecord, NoteRecord, ChapterRecord, LibrarySnapshot, SyncTombstoneRecord } from '../model/Models';
import { LibraryStore } from '../data/LibraryStore';
import { StorageIO } from '../data/StorageIO';

import { OnlineBookExporter } from '../data/OnlineBookExporter';
import { BookImporter } from '../parser/BookImporter';
import { ComicArchive } from '../parser/ComicArchive';
import { EpubParser } from '../parser/EpubParser';

import { ComicLibrary } from '../comic/ComicLibrary';
import { ComicFixture } from './ComicFixture';
import { ComicSchedule } from '../comic/ComicSchedule';
import { workScheduler } from '@kit.BackgroundTasksKit';
import { Pixiv } from '../comic/Pixiv';
import { MangaDex } from '../comic/MangaDex';
import { ComicMetadata } from '../comic/ComicMetadata';
import { ComicQuery, comicError } from '../comic/Comics';
import { ComicTransport } from '../comic/ComicTransport';

interface FaultFields {
  time?: number;
  bundle_version?: string;
  crash_type?: string;
}

class BrowserCase {
  api: number = 0;
  expect: string = '';
  rule: OnlineSource = new OnlineSource();
}
export class Regression {
  private static results: string[] = [];
  static report(name: string, detail: string): void {
    Regression.results.push(name + ' ' + detail);
    hilog.info(0x0000, 'ZParity', '%{public}s', name + ' ' + detail);
  }

  private static isolated(ctx: common.UIAbilityContext): void {
    if (LibraryStore.rootDir(ctx) !== ctx.filesDir + '/qa_parity/novelreader' ||
      !PrivateStore.qaOnly() || !Fanqie.qaOnly()) throw new Error('Isolation');
  }

  // Only staged builds contain these methods or keys. No general-purpose path,
  // account, credential name or cleanup argument comes from the incoming want.
  static async cleanup(ctx: common.UIAbilityContext): Promise<void> {
    Regression.isolated(ctx);
    await ComicSchedule.configure(ctx.abilityInfo.bundleName,false,false);
    const epochs = new Set<string>(['']);
    const root = LibraryStore.rootDir(ctx);
    if (StorageIO.exists(root)) {
      epochs.add(LibraryStore.load(ctx).cloudEpoch);
      for (const file of LibraryStore.history(ctx)) {
        const data = JSON.parse(StorageIO.readText(root + '/recovery/' + file)) as LibrarySnapshot;
        if (data.cloudEpoch) epochs.add(data.cloudEpoch);
      }
    }
    const keys = ['v2.active','dav','test-only','comic.komga','comic.kavita','comic.translate'];
    for (const path of ['','second/','volume/']) {
      const account = CloudIdentity.account(DavFixture.config(path));
      keys.push('v2.selected.' + account);
      epochs.forEach((epoch: string): void => { keys.push('v2.device.' + DataCodec.digest(account + ':' + epoch)); });
    }
    for (const key of keys) {
      PrivateStore.remove(key);
      if (PrivateStore.get(key)) throw new Error('fixture credential');
    }
    Fanqie.clear();
    for (const key of ['onboarding','plaza','discovery','fanqie_web_books','comic_links','comic_visits']) {
      try {
        await preferences.deletePreferences(ctx,'qa_' + key);
      } catch (e) { throw StorageIO.failure('隔离测试偏好清理失败', e as Error); }
    }
    for (const dir of [ctx.filesDir + '/qa_parity',ctx.cacheDir + '/qa_parity']) {
      LibraryStore.deleteRecursively(dir);
      if (StorageIO.exists(dir)) throw new Error('fixture path');
    }
    Regression.report('cleanup','files=0 cache=0 credentials=0');
  }

  static start(ctx: common.UIAbilityContext, want: Want): void {
    Regression.isolated(ctx);
    try {
      for (const d of [ctx.filesDir + '/qa_parity', ctx.cacheDir + '/qa_parity']) {
        LibraryStore.ensureDirectory(d);
      }
    } catch (_) {
      Regression.report('setup','fixture directory unavailable');
      return;
    }
    if (!LibraryStore.bookDirectory(ctx,'qa-1').startsWith(ctx.filesDir + '/qa_parity/')) throw new Error('Isolation');
    if (want.parameters?.parity === 'results') hilog.info(0x0000,'ZParity','%{public}s',Regression.results.slice(-24).join(' | '));
    const operation = String(want.parameters?.parity ?? '');
    if (operation.startsWith('record-')) {
      AppStorage.setOrCreate<string>('qaMotion',operation.slice(7));
      return;
    }
    if (operation === 'mangaqa') {
      AppStorage.setOrCreate<boolean>('qaComicFixtures',true);
      setTimeout(async ():Promise<void> => {
        try {
          const w = await window.getLastWindow(ctx);
          await w.getUIContext().getRouter().pushUrl({url:'pages/ComicHub'});
        } catch (_) { Regression.report('mangaqa','route failed'); }
      },550);
    }
    if (operation === 'comicGuide') FeatureGuide.replay(ctx,'comic');
    if (operation === 'guideQA') FeatureGuide.replay(ctx,'all');
    if (operation === 'introQA') OnboardingManager.replay(ctx);
    if (operation === 'lessonQA') OnboardingManager.save(ctx,'MENU',true);
    if (operation === 'lessonQA' || operation === 'verifyQA' || operation === 'guideQA') {
      const s = LibraryStore.load(ctx);
      const ms = s.dailyReading.reduce((n:number,row):number => n + row.readingMillis,0);
      Regression.report(operation,'revision=' + s.revision + ' books=' + s.books.length + ' ms=' + ms +
        ' notes=' + s.notes.length + ' imports=' + ImportLog.list(ctx).length +
        ' step=' + (OnboardingManager.deferredReader(ctx)?.id ?? 'done'));
    }
    if (operation === 'warningQA') {
      Regression.warningChecks(ctx).catch(() => Regression.report(operation,'failed'));
    }
    if (operation === 'avatarQA') {
      let draft: string;
      try { draft = Regression.fixture(ctx,ctx.cacheDir + '/qa_parity','picture.png'); }
      catch (_) { Regression.report(operation,'image fixture unavailable'); return; }
      AvatarFiles.crop(ctx,draft,1.6,0.3,0.1).then(async (file:string) => {
        const pix = await AvatarFiles.preview(file);
        const info = await pix.getImageInfo();
        await pix.release();
        const cleared = AvatarFiles.clear(ctx,[file]);
        Regression.report(operation,info.size.width + 'x' + info.size.height + ' removed=' + cleared);
      }).catch((e:Error) => Regression.report(operation,'error ' + e.message.slice(0,100)));
    }
    if (operation === 'thread') {
      const snap = LibraryStore.load(ctx);
      const b = snap.books.find((book:BookRecord):boolean => book.title === 'Harmony Roundtrip');
      if (!b) return;
      const rows = LibraryStore.loadChapters(b);
      for (const i of [0,1]) {
        const n = new NoteRecord();
        n.id = i ? 'qa-android-reply' : 'qa-android-root';
        n.syncId = n.id;
        n.bookId = b.id;
        n.chapterIndex = b.currentChapterIndex;
        n.createdAt = 1000 + i;
        n.updatedAt = n.createdAt;
        n.selectedText = rows[n.chapterIndex].content.split('\n')[0].slice(0,24);
        n.noteText = i ? '\u0001reply:43\u0001这是一条回复。' : '这是一条段落评论。';
        if (!snap.notes.some((item:NoteRecord):boolean => item.id === n.id)) snap.notes.push(n);
      }
      LibraryStore.save(ctx,snap);
      Regression.report(operation,'notes=' + snap.notes.length);
    }
    if (operation === 'trial' || operation === 'trialResume') {
      const sample = new OnlineBookResult();
      sample.sourceId = 'qa_fixture';
      sample.sourceName = '本地回归';
      sample.bookName = '赤壁赋';
      sample.url = 'https://example.org/fixture';
      const catalog = new CatalogPreview();
      for (let i = 0; i < 2000; i++) {
        const row = new ChapterReference();
        row.title = '第 ' + (i + 1) + ' 章  ' + (i % 2 ? '水光接天' : '清风徐来');
        row.url = sample.url + '/' + i;
        catalog.chapters.push(row);
      }
      const entry = new NovelReading(ctx).recent().find((p):boolean => p.item.sourceId === 'qa_fixture');
      const index = operation === 'trialResume' && entry ? catalog.chapters.findIndex((r):boolean => r.url === entry.link) : 0;
      const trial = new TrialSession(sample,catalog,Math.max(0,index),operation === 'trialResume' ? entry?.scroll : 0,
        operation === 'trialResume' ? entry?.page : 0);
      window.getLastWindow(ctx).then(async (w:window.Window) => {
        await w.getUIContext().getRouter().pushUrl({url:'pages/OnlineReader',params:{trialId:trial.offer()}});
        Regression.report(operation,'index=' + trial.index + ' scroll=' + trial.scroll + ' page=' + trial.page);
      }).catch(() => Regression.report(operation,'failed'));
    }
    if (operation === 'displayqa' || operation === 'displayreset') {
      const app = ctx.getApplicationContext();
      const scale = ctx.config.fontSizeScale ?? 1;
      if (operation === 'displayqa') AppStorage.setOrCreate<number>('originalQaScale',scale);
      app.setFontSizeScale(operation === 'displayqa' ? 1.45 : AppStorage.get<number>('originalQaScale') ?? scale);
      setTimeout((): void => {
        Regression.report(operation,'scale=' + ctx.config.fontSizeScale + ' mode=' + ctx.config.colorMode);
      },550);
    }
    if (operation === 'positions') {
      const library = LibraryStore.load(ctx);
      const comic = library.books.find((b: BookRecord): boolean => b.title === 'Harmony CBZ');
      const text = library.books.find((b: BookRecord): boolean => b.id === 'qa-1');
      Regression.report('positions','mode=' + library.settings.readMode + ' cbz=' + comic?.currentChapterIndex +
        ' novel=' + text?.currentChapterIndex + ' y=' + Math.round(text?.scrollOffset ?? 0) + ' anchor=' + text?.position?.bodyOffset);
    }
    if (operation === 'damage') {
      const s = LibraryStore.load(ctx);
      if (!s.books.some((b: BookRecord): boolean => b.id === 'qa-1' && b.author === '本地回归')) throw new Error('fixture');
      LibraryStore.checkpoint(ctx,'sample',s.revision);
      const path = ctx.filesDir + '/qa_parity/novelreader/library.json';
      LibraryStore.writeAtomic(path + '.bak','fixture-only');
      LibraryStore.writeAtomic(path,'{');
      Regression.report('damage','fixture ready books=' + s.books.length + ' notes=' + s.notes.length);
    }
    if (operation.startsWith('dav')) {
      DavFixture.run(ctx,operation).then((v: string) => Regression.report(operation,v))
        .catch((error: Error) => Regression.report(operation,'error ' + error.message.slice(0,110)));
    }
    if (want.parameters?.parity === 'change') {
      const sample = LibraryStore.load(ctx);
      LibraryStore.commit(ctx,sample,'fixture');
      Regression.report('change','revision=' + sample.revision);
    }
    if (want.parameters?.parity === 'fixture' || want.parameters?.parity === 'live') {
      AppStorage.setOrCreate<boolean>('qaComicFixtures',want.parameters?.parity === 'fixture');
      Regression.report('comicTransport',want.parameters?.parity === 'fixture' ? 'fixture' : 'live');
    }
    if (want.parameters?.parity === 'rotate' || want.parameters?.parity === 'upright') {
      const requested = want.parameters?.parity === 'rotate' ? window.Orientation.LANDSCAPE : window.Orientation.UNSPECIFIED;
      window.getLastWindow(ctx).then((w: window.Window) => w.setPreferredOrientation(requested))
        .then(() => Regression.report('rotate','ok')).catch(() => Regression.report('rotate','restricted'));
    }
    if (want.parameters?.parity === 'cache') {
      try {
        const space = new ComicStorage(ctx).space();
        const dir = ctx.cacheDir + '/qa_parity/comic-pages/mangadex';
        const n = fs.accessSync(dir) ? fs.listFileSync(dir).length : 0;
        Regression.report('cache','dex=' + n + ' bytes=' + space.find((s): boolean => s.source === 'mangadex')?.bytes);
      } catch (_) { Regression.report('cache','empty'); }
    }
    if (want.parameters?.parity === 'visits') {
      const lib = new ComicLibrary(ctx);
      const p = lib.profile();
      Regression.report('visits','collections=' + lib.all().length + ' history=' + p.history.length +
        ' latest=' + p.history[0]?.work.source + ' page=' + p.history[0]?.page + ' first=' + p.sources[0].key +
        ' queue=' + p.jobs[0]?.state + ' artists=' + p.artists.length);
    }
    if (operation === 'schedule') {
      const bundle = ctx.abilityInfo.bundleName;
      ComicSchedule.configure(bundle,true,true).then(async (ok:boolean):Promise<void> => {
        try {
          const work = await workScheduler.getWorkStatus(ComicSchedule.ID);
          Regression.report('schedule','accepted=' + ok + ' interval=' + work.repeatCycleTime +
            ' wifi=' + (work.networkType === workScheduler.NetworkType.NETWORK_TYPE_WIFI));
        } finally {
          Regression.report('schedule','stopped=' + await ComicSchedule.configure(bundle,false,true));
        }
      }).catch(() => Regression.report('schedule','unavailable'));
    }
    if (operation === 'stress') {
      Regression.stress(ctx).catch(() => Regression.report(operation,'failed'));
    }
    if (operation === 'restartQueue') {
      new ComicFixture(ctx).restart(ctx).then((result:string) => Regression.report(operation,result))
        .catch((e:Error) => Regression.report(operation,comicError(e)));
    }
    if (operation === 'queue' || operation === 'backgroundQueue') {
      new ComicFixture(ctx).queue(ctx,operation === 'backgroundQueue').then((v: string) => Regression.report(operation,v)).catch((error: Error) => {
        const loc = error.stack?.match(/(?:ComicFixture|ComicQueue|ComicService|ComicLibrary)\.ets:\d+/g);
        Regression.report('queue',comicError(error) + ' ' + (loc ? loc.slice(0,4).join(' ') : ''));
      });
    }
    if (want.parameters?.parity === 'personal') {
      new ComicFixture(ctx).test(ctx).then((v: string) => Regression.report('fixture',v)).catch((error: Error) => {
        const loc = error.stack?.match(/(?:ComicFixture|ComicTransport|Pixiv|PersonalLibrary)\.ets:\d+/g);
        Regression.report('fixture',comicError(error) + ' ' + (loc ? loc.slice(0,4).join(' ') : ''));
      });
    }
    if (want.parameters?.parity === 'pixiv') Regression.pixiv(ctx);
    if (want.parameters?.parity === 'public') Regression.publicSites(ctx);
    if (want.parameters?.parity === 'faults') Regression.faults();
    if (want.parameters?.parity === 'comic') Regression.comic(ctx);
    if (want.parameters?.parity === 'archives') Regression.archives(ctx);
    if (want.parameters?.parity === 'novel') Regression.novel(ctx);
    if (want.parameters?.parity === 'sources') Regression.sources(ctx);
    if (want.parameters?.parity === 'files') Regression.files(ctx);
    if (want.parameters?.parity === 'seed') Regression.seed(ctx);
    if (want.parameters?.parity === 'probe') Regression.probe();
    if (want.parameters?.parity === 'check') Regression.check(ctx);
  }

  private static async pixiv(ctx: common.UIAbilityContext): Promise<void> {
    const api = new ComicTransport();
    const service = new Pixiv(api);
    try {
      const q = new ComicQuery();
      q.term = '猫';
      const list = await service.search(q);
      const pages = await service.pages(list.items[0].id);
      const file = await new ComicStorage(ctx).put('pixiv','qa-public',await api.image('pixiv',pages[0].preview || pages[0].uri));
      Regression.report('pixiv','safe=' + list.items.length + ' pages=' + pages.length + ' decoded=' + fs.accessSync(file));
    } catch(e) { Regression.report('pixiv',comicError(e)); }
  }

  private static async publicSites(ctx: common.UIAbilityContext): Promise<void> {
    const http = new ComicTransport();
    const dex = new MangaDex(http);
    const data = new ComicMetadata(http);
    const cache = new ComicStorage(ctx);
    const query = new ComicQuery();
    query.term = 'Yotsuba';
    query.sort = '';
    query.lang = 'en';
    let stage = 'search';
    try {
      const list = await dex.search(query);
      stage = 'detail';
      const work = await dex.detail(list.items[0].id);
      stage = 'feed';
      const issues = await dex.directory(work.id,'en');
      stage = 'node';
      const pages = await dex.pages(issues[0].id);
      stage = 'picture';
      const bytes = await http.image(work.source,pages[0].preview || pages[0].uri);
      const file = await cache.put(work.source,'qa-dex',bytes);
      Regression.report('dex','results=' + list.items.length + ' issues=' + issues.length + ' pages=' + pages.length + ' decoded=' + fs.accessSync(file));
    } catch(e) { Regression.report('dex',stage + ' ' + comicError(e)); }
    try {
      const issue = await data.xkcd('1');
      const picture = await http.image(issue.source,issue.cover);
      const file = await cache.put('xkcd','qa-xkcd',picture);
      Regression.report('xkcd','decoded=' + fs.accessSync(file));
    } catch(e) { Regression.report('xkcd',comicError(e)); }
    try {
      const entries = await data.bangumi('葬送的芙莉莲');
      Regression.report('bgm','entries=' + entries.length);
    } catch(e) { Regression.report('bgm',comicError(e)); }
  }

  private static async faults(): Promise<void> {
    // Only subscribe during the explicit QA probe. Never export raw payloads or
    // follow log paths supplied by a system event.
    const watcher: hiAppEvent.Watcher = {
      name: 'ZParityFaults',
      appEventFilters: [{ domain: hiAppEvent.domain.OS,
        names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE] }]
    };
    let active = false;
    try {
      const holder = hiAppEvent.addWatcher(watcher);
      if (!holder) throw new Error('Fault subscription unavailable');
      active = true;
      holder.setRow(10);
      await new Promise<void>((done) => setTimeout(done, 1000));
      const events: hiAppEvent.AppEventInfo[] = holder.takeNext()?.appEventInfos ?? [];
      let found = 0;
      for (const event of events) {
        const fields = event.params as FaultFields;
        const timestamp = Number(fields.time);
        if (!Number.isFinite(timestamp) || timestamp < Date.now() - 3600000 || timestamp > Date.now() + 1000) continue;
        const info = JSON.stringify(event.params);
        const type = event.name === hiAppEvent.event.APP_FREEZE ? 4 :
          /js/i.test(fields.crash_type ?? '') ? 3 : /native|cpp/i.test(fields.crash_type ?? '') ? 2 : 0;
        const frames = info.match(/(?:Index|LibraryStore|ComicReader|ComicService|ComicHub|OnlineComicReader|ComicQueue|ComicSites|SourceCatalog|ComicArchive|BookImporter)\.ets:\d+(?::\d+)?/g);
        const version = (fields.bundle_version ?? '').match(/^([0-9.]{3,20})$/);
        const reason = info.match(/(?:Error name|Error type|Exception|Reason|"name"|"reason")\s*[:=]\s*"?([a-zA-Z0-9_]{1,30})/);
        const mentions = ['书库已更新','停止写入','TypeError','ReferenceError','RangeError','SyntaxError','BusinessError','onAppForegroundChanged','onPageShow','reloadLibrary','persistProgress','onDownloadedChaptersChanged','saveView','loadChapters','setShelf'].filter((s: string): boolean => info.includes(s));
        Regression.report('local-fault','ageSec=' + Math.floor((Date.now()-timestamp)/1000) +
          ' version=' + (version ? version[1] : 'unknown') + ' reason=' + (reason ? reason[1] : 'unknown') +
          ' tags=' + mentions.join(',') + ' type=' + type + ' stale=' + info.includes('书库已更新') + ' loc=' +
          (frames ? frames.slice(0,4).join(' ') : 'other'));
        found++;
      }
      Regression.report('local-fault','count=' + found);
    } catch (e) {
      Regression.report('local-fault','not available ' + String(e.code));
    } finally {
      if (active) {
        try { hiAppEvent.removeWatcher(watcher); }
        catch (_) { Regression.report('local-fault','watcher cleanup failed'); }
      }
    }
  }

  private static rawFixture(ctx: common.UIAbilityContext, name: string): Uint8Array {
    try {
      return ctx.resourceManager.getRawFileContentSync('qa-' + name);
    } catch (e) { throw StorageIO.failure('无法读取内置测试样本', e as Error); }
  }

  private static fixture(ctx: common.UIAbilityContext, root: string, name: string): string {
    const path = root + '/' + name;
    const bytes = Regression.rawFixture(ctx, name);
    const mode = fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC;
    StorageIO.using<void>(path, mode, (f: fs.File): void => {
      try {
        const written = fs.writeSync(f.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length));
        if (written !== bytes.length) throw new Error('测试样本写入不完整');
      } catch (e) { throw StorageIO.failure('测试样本写入失败', e as Error); }
    });
    return path;
  }

  private static async comic(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const files = new ComicStorage(ctx);
      const bytes = ctx.resourceManager.getRawFileContentSync('qa-picture.png');
      await files.put('komga','qa',bytes);
      const offline = await files.put('komga','qa',bytes,true);
      const other = await files.put('xkcd','qa',bytes);
      const released = files.clear('komga') > 0;
      const kept = fs.accessSync(offline) && fs.accessSync(other) && files.find('komga','qa') === '';
      const s = LibraryStore.load(ctx);
      const comic = s.books.find((b: BookRecord): boolean => b.fileType === 'cbz');
      Regression.report('comic','mode=' + comic?.comicOptions?.mode + ' page=' + comic?.currentChapterIndex +
        ' released=' + released + ' kept=' + kept + ' local=' + (files.space()[0].bytes > 0));
    } catch(e) { Regression.report('comic','error ' + String(e.message).slice(0,80)); }
  }

  static async archives(ctx: common.UIAbilityContext): Promise<void> {
    const dir = ctx.cacheDir + '/qa_parity/fixture-pack';
    try {
      LibraryStore.ensureDirectory(dir);
      const file = Regression.fixture(ctx,dir,'sample.cbz');
      const invalid = Regression.fixture(ctx,dir,'broken.zip');
      const bad = Regression.fixture(ctx,dir,'escape.zip');
      const reject = await BookImporter.importSelection(ctx,[invalid,bad]);
      const skip = async (): Promise<string> => 'skip';
      const result = await BookImporter.importSelection(ctx,[file],skip);
      const check = LibraryStore.load(ctx).books.find((b: BookRecord): boolean => b.fileType === 'cbz');
      const pages = check ? LibraryStore.loadChapters(check) : [];
      Regression.report('archives','rejected=' + reject.errors.length + ' pages=' + pages.length + ' widths=' +
        pages.map((p: ChapterRecord): number => p.imageWidth ?? 0).join(',') + ' errors=' + (result.errors[0] ?? 'none').slice(0,100));
      const duplicate = await BookImporter.importSelection(ctx,[file],skip);
      const folder = dir + '/绘册';
      LibraryStore.ensureDirectory(folder);
      const original = Regression.fixture(ctx,folder,'picture.png');
      const imported = await BookImporter.importSelection(ctx,[folder],skip,true);
      Regression.report('folder','duplicateSkipped=' + (!duplicate.books.length && !duplicate.errors.length) +
        ' preserved=' + fs.accessSync(original) + ' count=' + imported.books.length + ' errors=' + (imported.errors[0] ?? 'none').slice(0,90));
    } catch (e) { Regression.report('archives','failure ' + String(e.message).slice(0,96)); }
    finally { LibraryStore.deleteRecursively(dir); }
  }

  static async novel(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const p = new NovelPreferences();
      const clean = NovelReading.body('xszj','请收藏本站\n你好',p) === '你好';
      p.conversion = 'traditional';
      const traditional = NovelReading.body('fanqie','汉语',p);
      p.conversion = 'simplified';
      const simplified = NovelReading.body('xszj',traditional,p);
      Regression.report('novel','filter=' + clean + ' traditional=' + traditional + ' simplified=' + simplified +
        ' recent=' + new NovelReading(ctx).recent().length + ' offset=' + (new NovelReading(ctx).recent()[0]?.scroll ?? -1));
    } catch (e) { Regression.report('novel','conversion unavailable ' + String(e.message).slice(0,55)); }
    let phase = 'catalog';
    try {
      const service = new OnlineBookService(ctx);
      const result = await service.resultForUrl('7077516958534470656',['fanqie']);
      const token = new OnlineDownloadCancelToken();
      const detail = await service.previewDetail(result,token);
      Regression.report('trial','catalog=' + detail.chapters.length + ' locked=' + detail.locked);
      phase = 'chapter';
      const text = await service.trial(result,detail,0,token);
      Regression.report('trial','public readable=' + (text.length > 20));
    } catch (e) { Regression.report('trial',phase + ' ' + String(e.message).slice(0,90)); }
  }

  static async sources(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const c = new SourceCatalog(ctx);
      const rules = c.list();
      const bytes = ctx.resourceManager.getRawFileContentSync('qa-browser.json');
      const tests = JSON.parse(DataCodec.text(bytes)) as BrowserCase[];
      let passed = 0;
      for (const t of tests) {
        let result = 'reject';
        try { SourceProtocol.validate(t.rule,t.api); result = SourceProtocol.profile(t.rule,t.api); }
        catch (_) { result = 'reject'; }
        if (result === t.expect) passed++;
      }
      let row = new HealthRow();
      for (let i = 0; i < 3; i++) row = SourceHealth.transition(row,1,2,'首页','连接失败',i,false,100);
      const offline = SourceHealth.describe(row,2,10).includes('暂时不可用') &&
        !SourceHealth.describe(row,2,1800010).includes('暂时不可用');
      const node = SimpleHtml.parse('<li class="active"></li><li><a href="/c/4">下一页</a></li>', 'https://books.example.org/');
      const selector = SimpleHtml.select(node, 'li.active + li > a[href*="/c/"]:contains(下一页)').length === 1;
      const sig = DataCodec.text(ctx.resourceManager.getRawFileContentSync('catalog/source_versions.sig'));
      const bad = ctx.resourceManager.getRawFileContentSync('catalog/source_versions.json');
      bad[10] ^= 1;
      let blocked = false;
      try { c.inspect(bad,sig); } catch (_) { blocked = true; }
      Regression.report('sources','rules=' + rules.length + ' signed=' + rules.filter((r: OnlineSource): boolean => r.version > 0).length +
        ' profiles=' + passed + ' selector=' + selector + ' badBlocked=' + blocked + ' health=' + offline);
      const check = await c.check(new SourceTransfer());
      Regression.report('remote','revision=' + check.index.revision + ' pending=' + check.pending.length);
    } catch (e) { Regression.report('sources','notice ' + String(e.message).slice(0,85)); }
  }

  static async files(ctx: common.UIAbilityContext): Promise<void> {
    let phase = 'seed';
    try {
      const s = LibraryStore.load(ctx);
      const comic = s.books.find((b: BookRecord): boolean => b.id === 'qa-4');
      const book = s.books.find((b: BookRecord): boolean => b.id === 'qa-1');
      if (!book || !comic) throw new Error('Missing QA records');
      const root = LibraryStore.generation(ctx, comic.id);
      const data = ctx.resourceManager.getMediaContentSync($r('app.media.river').id);
      const cover = root + '/page.png';
      const file = fs.openSync(cover, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { fs.writeSync(file.fd,data.buffer.slice(data.byteOffset,data.byteOffset+data.length)); }
      finally { fs.closeSync(file); }
      const pages = [new ChapterRecord('上','image:' + cover),new ChapterRecord('下','image:' + cover)];
      comic.fileType = 'epub-comic';
      comic.coverPath = cover;
      comic.chapterFilePath = root + '/images.json';
      LibraryStore.saveChapters(comic.chapterFilePath,pages);
      comic.currentChapterIndex = 0;
      comic.currentPageIndex = 0;
      LibraryStore.save(ctx,s);
      const original = LibraryStore.loadChapters(book);
      phase = 'write';
      const epub = await OnlineBookExporter.write(root,'示例','回归','',original,'epub',cover,root);
      phase = 'read';
      const parsed = await EpubParser.parse(epub,root+'/extract','示例',root+'/stored');
      const txt = await OnlineBookExporter.write(root,'示例','回归','',original,'txt');
      Regression.report('files','epub=' + parsed.chapters.length + ' cover=' + !!parsed.coverPath +
        ' txt=' + fs.readTextSync(txt).includes('再读这一段') + ' note=' + s.notes.length);
    } catch (e) { Regression.report('files',phase + ' failed ' + String(e.message).slice(0,110)); }
  }

  private static async warningChecks(ctx: common.UIAbilityContext): Promise<void> {
    Regression.isolated(ctx);
    const dir = ctx.cacheDir + '/qa_parity/warning-check';
    const file = dir + '/sample';
    let result = '';
    try {
      LibraryStore.ensureDirectory(dir);
      LibraryStore.writeAtomic(file,'original');
      LibraryStore.ensureDirectory(file + '.tmp');
      let rejected = false;
      try { LibraryStore.writeAtomic(file,'replacement'); } catch (_) { rejected = true; }
      const kept = rejected && fs.readTextSync(file) === 'original' && fs.statSync(file + '.tmp').isDirectory();
      const manager = ctx.resourceManager;
      const bytes = manager.getRawFileContentSync('catalog/source_versions.json');
      const pem = DataCodec.text(manager.getRawFileContentSync('catalog/public.pem'));
      const sig = DataCodec.text(manager.getRawFileContentSync('catalog/source_versions.sig'));
      const signed = DataCodec.verifyIndex(pem,sig,bytes);
      bytes[0] ^= 1;
      const rejectedChange = !DataCodec.verifyIndex(pem,sig,bytes);
      const prefs = preferences.getPreferencesSync(ctx,{name:'qa_discovery'});
      prefs.putSync('warning-probe',true);
      await prefs.flush();
      const saved = prefs.getSync('warning-probe',false) === true &&
        await FanqieWeb.setEnabled(ctx,false) && !FanqieWeb.enabled(ctx);
      result = 'oldFile=' + kept + ' signature=' + signed +
        ' rejectedChange=' + rejectedChange + ' preferences=' + saved;
    } catch (e) {
      throw StorageIO.failure('隔离存储或验签测试无法完成', e as Error);
    } finally {
      LibraryStore.deleteRecursively(dir);
    }
    Regression.report('warningQA',result);
  }

  static async check(ctx: common.UIAbilityContext): Promise<void> {
    const s = LibraryStore.load(ctx);
    try {
      const raw = (name: string): Uint8Array => ctx.resourceManager.getRawFileContentSync(name);
      const signed = DataCodec.verifyIndex(DataCodec.text(raw('catalog/public.pem')),
        DataCodec.text(raw('catalog/source_versions.sig')), raw('catalog/source_versions.json'));
      const events = JSON.parse(DataCodec.text(raw('qa-cloud.json'))) as CloudEvent[];
      const book = CloudLedger.replay(events.reverse()).books.get(events[1].target);
      const p = book?.data.progress;
      const text = new ChapterRecord('第一章', '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz');
      const offset = p?.textAnchor ? TextAnchors.resolve(events[1].target, 0, text, p.currentPageStartOffset, p.textAnchor) : -1;
      PrivateStore.put('test-only','synthetic');
      const secured = PrivateStore.get('test-only') === 'synthetic';
      PrivateStore.remove('test-only');
      Regression.report('protocol', 'signature=' + signed + ' position=' + offset + '/' + p?.textAnchor?.offset +
        ' vault=' + secured);
    } catch (e) { Regression.report('protocol', 'failed ' + String(e.code)); }
    Regression.report('QA', 'books=' + s.books.length + ' notes=' + s.notes.length + ' bookmarks=' +
      s.bookmarks.length + ' tombstones=' + s.syncTombstones.length);
  }

  static async stress(ctx: common.UIAbilityContext): Promise<void> {
    const sample = new LibrarySnapshot();
    const book = new BookRecord();
    book.id = 'qa-load';
    book.chapterFilePath = ctx.cacheDir + '/qa_parity/long.json';
    let start = Date.now();
    for (let i = 0; i < 1000; i++) {
      const item = new BookRecord();
      item.title = '回归书籍' + (1000-i);
      item.id = 'book-' + i;
      item.fileType = 'txt';
      sample.books.push(item);
    }
    const total = ShelfService.filter(sample,false).length;
    const listTime = Date.now()-start;
    start = Date.now();
    const chapter = new ChapterRecord('大章节','清风徐来，水波不兴。'.repeat(50000));
    LibraryStore.saveChapters(book.chapterFilePath,[chapter]);
    const original = LibraryStore.loadChapters(book)[0];
    const pos = TextAnchors.capture(original,420021);
    const offset = TextAnchors.locate(original,pos);
    const time = Date.now()-start;
    start = Date.now();
    const src = image.createImageSource(Regression.rawFixture(ctx,'large.png').buffer);
    try {
      const pixels = await src.createPixelMap();
      const info = await pixels.getImageInfo();
      Regression.report('stress','books=' + total + ' listMs=' + listTime + ' chars=' + original.content.length +
        ' offset=' + offset + ' chapterMs=' + time + ' img=' + info.size.width + 'x' + info.size.height +
        ' decodeMs=' + (Date.now()-start) + ' bytes=' + pixels.getPixelBytesNumber());
      await new Promise<void>((ok) => setTimeout(ok,3000));
      pixels.release();
    } finally { src.release(); }
  }

  static seed(ctx: common.UIAbilityContext): void {
    if (LibraryStore.load(ctx).books.length > 0) return;
    const s = new LibrarySnapshot();
    for (let i = 1; i <= 5; i++) {
      const b = new BookRecord();
      b.id = 'qa-' + i;
      b.title = ['同名样本','同名样本','续传样本','漫画样本','缺原件样本'][i - 1];
      b.author = '本地回归';
      b.fileType = i === 4 ? 'EPUB' : 'TXT';
      b.syncId = i === 1 ? '9f4ca653-a011-4c70-a2f0-c4566d30af24' : '';
      const root = LibraryStore.bookDirectory(ctx, b.id);
      b.chapterFilePath = root + '/chapters.json';
      b.originalFilePath = root + '/source.txt';
      const text = ('第' + i + '本。第一段。\n重复行🌙\n再读这一段。\n').repeat(60);
      LibraryStore.saveChapters(b.chapterFilePath, [new ChapterRecord('开篇',text),new ChapterRecord('下一章',text+'终')]);
      b.totalChapters = 2;
      b.currentChapterIndex = 1;
      b.currentPageIndex = 2;
      b.availableChapters = 2;
      if (i === 3) {
        b.downloadKey = 'sample/unfinished';
        b.downloadComplete = false;
        b.downloadRevision = 1;
      }
      if (i !== 5) LibraryStore.writeAtomic(b.originalFilePath, text);
      s.books.push(b);
    }
    const note = new NoteRecord();
    note.id = 'qa-n'; note.bookId = s.books[0].id; note.noteText = '必须保留'; note.selectedText = '第一段';
    s.notes.push(note);
    const mark = new BookmarkRecord();
    mark.id = 'qa-b'; mark.bookId = s.books[1].id; mark.chapterIndex = 1;
    s.bookmarks.push(mark);
    const removed = new SyncTombstoneRecord();
    removed.type = 'book'; removed.syncId = 'qa-old-removed'; removed.deletedAt = Date.now();
    s.syncTombstones.push(removed);
    LibraryStore.save(ctx, s);
    Regression.check(ctx);
  }

  static async get(name: string, url: string, marker: string, post: string = ''): Promise<void> {
    const client = http.createHttp();
    try {
      const img = marker === 'image';
      const options: http.HttpRequestOptions = {
        connectTimeout: 10000, readTimeout: 13000, usingCache: false,
        expectDataType: img ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING,
        header: { 'User-Agent': 'Zeroria-HarmonyOS/1.3 (https://github.com/wjnocal/Zeroria-HarmonyOS)',
          'Content-Type': 'application/json', 'Referer': name === 'pixiv' ? 'https://www.pixiv.net/' : '' },
        method: post ? http.RequestMethod.POST : http.RequestMethod.GET
      };
      if (post) options.extraData = post;
      const r = await client.request(url, options);
      let valid = false;
      if (r.responseCode === 200 && img) {
        const src = image.createImageSource(r.result as ArrayBuffer);
        const pixels = await src.createPixelMap();
        valid = (await pixels.getImageInfo()).size.height > 0;
        await pixels.release();
        await src.release();
      } else if (r.responseCode === 200) valid = (r.result as string).includes(marker);
      Regression.report(name, String(r.responseCode) + (valid ? ' validated' : ' invalid'));
    } catch (e) {
      Regression.report(name, 'error ' + String(e.code));
    } finally { client.destroy(); }
  }

  static async probe(): Promise<void> {
    await Promise.all([
      Regression.get('mangadex','https://api.mangadex.org/manga?limit=3&contentRating%5B%5D=safe','"attributes"'),
      Regression.get('xkcd','https://xkcd.com/1/info.0.json','barrel_cropped'),
      Regression.get('image','https://imgs.xkcd.com/comics/barrel_cropped_(1).jpg','image'),
      Regression.get('pixiv','https://www.pixiv.net/ajax/search/manga/%E7%8C%AB?word=%E7%8C%AB&mode=safe&s_mode=s_tag&type=manga&p=1&lang=zh','"illustType"'),
      Regression.get('bangumi','https://api.bgm.tv/v0/search/subjects?limit=3','"name_cn"','{"keyword":"葬送的芙莉莲","filter":{"type":[1],"nsfw":false}}'),
      Regression.get('sources','https://raw.githubusercontent.com/wjnocal/Zeroria-Sources/main/index.json','"novels"'),
      Regression.get('github','https://api.github.com/repos/wjnocal/Zeroria-HarmonyOS/releases/latest','"tag_name"'),
      Regression.get('fanqie','https://fanqienovel.com/api/reader/directory/detail?bookId=7077516958534470656','"allItemIds"')
    ]);
    Regression.report('probe', 'done');
  }
}
