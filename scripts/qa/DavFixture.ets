import { ArchiveTransfer } from '../data/ArchiveTransfer';
import { CloudAction, CloudSession, CloudView } from '../data/CloudSession';
import { LibraryStore } from '../data/LibraryStore';
import { StorageIO } from '../data/StorageIO';
import { BookRecord, ChapterRecord } from '../model/Models';
import { TextAnchors } from '../data/TextAnchors';
import { common } from '@kit.AbilityKit';
import { WebDavConfig } from '../model/Models';
import { WebDavClient, WebDavSyncService } from '../data/WebDavSyncService';
import { CloudDav } from '../data/CloudDav';
import { CloudLedger } from '../data/CloudLedger';
import { fileIo as fs, hash } from '@kit.CoreFileKit';
import { ComicArchive } from '../parser/ComicArchive';

export class DavFixture {
  static config(path: string = 'second/'): WebDavConfig {
    const config = new WebDavConfig();
    if (!['','second/','volume/','legacy/'].includes(path)) throw new Error('测试目录无效');
    config.url = 'http://127.0.0.1:46837/fixture/' + path;
    config.username = 'parity';
    config.password = 'isolated-fixture';
    return config;
  }

  static async run(ctx: common.UIAbilityContext, name: string): Promise<string> {
    const c = DavFixture.config(name === 'davComics' ? '' : name === 'davVolume' ? 'volume/' : 'second/');
    if (name === 'davLegacy' || name === 'davDisconnect') {
      const service = new WebDavSyncService(ctx);
      const n = LibraryStore.load(ctx).books.length;
      service.disconnect();
      if (name === 'davDisconnect') return 'before=' + n + ' after=' + LibraryStore.load(ctx).books.length;
      const legacy = DavFixture.config('legacy/');
      const preview = await service.preview(legacy);
      const result = await service.sync(legacy,preview);
      return 'books=' + result.books.length + ' comic=' + result.books.filter((b):boolean => b.title.startsWith('Harmony ')).length;
    }
    if (name === 'davSizes' || name === 'davSmall') {
      const client = new WebDavClient(c);
      const root = ctx.cacheDir + '/qa_parity';
      const file = root + '/stream-fixture.bin';
      const sizes = name === 'davSmall' ? [1] : [99,100,101];
      const times:string[] = [];
      await client.test();
      await client.ensureDirectory('NovelReaderSync/objects/');
      for (const size of sizes) {
        const began = Date.now();
        ComicArchive.space(root, size*2*1048576);
        try {
          const mode = fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC;
          StorageIO.using<void>(file, mode, (out: fs.File): void => {
            const data = new Uint8Array(1048576);
            for (let i=0;i<size;i++) {
              data.fill(i+size);
              try {
                if (fs.writeSync(out.fd,data.buffer)!==data.length) throw new Error('short write');
              } catch (e) { throw StorageIO.failure('测试文件写入失败', e as Error); }
            }
          });
          if (StorageIO.size(file) !== size * 1048576) throw new Error('测试文件大小异常');
          let digest: string;
          try {
            digest = (await hash.hash(file,'sha256')).toLowerCase();
          } catch (e) { throw StorageIO.failure('测试文件摘要计算失败', e as Error); }
          await client.publishArchive(digest,file);
          times.push(size + 'MiB=' + (Date.now()-began) + 'ms');
        } finally { LibraryStore.deleteRecursively(file); }
      }
      return times.join(' ') + ' verified=true';
    }
    const peer = new CloudSession(ctx,c,undefined,(): boolean => true);
    if (name === 'davFaults') {
      const root = ctx.cacheDir + '/qa_parity';
      let space = false;
      try { ComicArchive.space(root,Number.MAX_SAFE_INTEGER-20000000); } catch (_) { space = true; }
      const before = LibraryStore.load(ctx);
      const file = root + '/interrupted-download';
      const missing = 'a'.repeat(64);
      const client = new WebDavClient(c);
      const source = before.books.find((b):boolean => b.title === 'Harmony Roundtrip');
      if (!source || !source.syncContentHash) throw new Error('缺少互测正文');
      const digest = source.syncContentHash;
      const initial = LibraryStore.loadChapters(source);
      let damaged = false;
      let cancelled = false;
      let recovered = false;
      try {
        await client.fetchArchive(digest,file);
        LibraryStore.writeAtomic(file,'truncated');
        try { await ArchiveTransfer.verify(file,digest); } catch (_) { damaged = true; }
        const second = new WebDavClient(c);
        const attempt = second.fetchArchive(digest,file);
        second.cancelTransfer();
        try { await attempt; } catch (_) { cancelled = true; }
        if (await client.fetchArchive(missing,file)) throw new Error('错误接收不存在的正文');
        if (StorageIO.readText(file) !== 'truncated') throw new Error('临时文件覆盖了旧副本');
        recovered = await client.fetchArchive(digest,file);
      } finally { LibraryStore.deleteRecursively(file); }
      const kept = before.revision === LibraryStore.load(ctx).revision &&
        JSON.stringify(initial) === JSON.stringify(LibraryStore.loadChapters(source));
      return 'space=' + space + ' invalid=' + damaged + ' cancelled=' + cancelled + ' retry=' + recovered + ' kept=' + kept;
    }
    if (name === 'davHistory') {
      let view = await peer.run(new CloudAction('refresh'));
      const prev = Array.from(view.ledger.books.values()).find((b):boolean => b.data.title === 'Harmony Roundtrip');
      if (!prev || prev.trash || !prev.heads.length) throw new Error('缺少双端样本');
      const first = view.ledger.events.find((e):boolean => e.target === prev.id && !!e.data.progress &&
        e.data.progress.currentChapterIndex !== prev.data.progress?.currentChapterIndex);
      if (!first) throw new Error('缺少首次上传');
      const head = prev.heads[0];
      let now = prev;
      const results:string[] = [];
      for (const id of [first.id,head.id]) {
        const action = new CloudAction('revert',[prev.id]);
        action.version = id;
        action.stamp = CloudView.token(now);
        view = await peer.run(action);
        now = view.ledger.books.get(prev.id)!;
        results.push(String(now.data.progress?.currentChapterIndex));
      }
      const scope = Array.from(view.ledger.books.values()).filter((b):boolean =>
        ['Harmony Roundtrip','测试小说 247'].includes(b.data.title ?? '') && !b.trash);
      if (scope.length !== 2) throw new Error('错误的互测书单');
      const ids = scope.map((b):string => b.id);
      const local = LibraryStore.load(ctx).books.length;
      const move = new CloudAction('trash',ids,'cloud');
      for (const b of scope) move.stamps.set(b.id,CloudView.token(b));
      view = await peer.run(move);
      const restore = new CloudAction('restore',ids);
      for (const id of ids) restore.stamps.set(id,view.ledger.books.get(id)?.trash?.id ?? '');
      view = await peer.run(restore);
      return 'history=' + results.join('/') + ' restored=' + ids.filter((id):boolean =>
        !!view.ledger.books.get(id) && !view.ledger.books.get(id)?.trash).length +
        ' kept=' + (LibraryStore.load(ctx).books.length === local);
    }
    if (name === 'davVolume') {
      const v = await peer.run(new CloudAction('enable'));
      const titles = ['测试小说 3001','测试小说 3050','测试小说 3100'];
      const all = Array.from(v.ledger.books.values());
      const chosen = all.filter((b): boolean => titles.includes(b.data.title ?? '')).map((b): string => b.id);
      if (chosen.length !== 3 || all.length !== 100) throw new Error('测试书单数量异常');
      const first = await peer.run(new CloudAction('select',chosen,'sync'));
      const second = await peer.run(new CloudAction('sync'));
      const books = second.local.filter((b: BookRecord): boolean => v.ledger.books.has(b.syncId));
      const ok = books.every((b: BookRecord): boolean => {
        const chapters = LibraryStore.loadChapters(b);
        return chosen.includes(b.syncId) && chapters.length === 4 &&
          chapters.every((row: ChapterRecord): boolean => row.content.includes('独立测试正文 ' + b.title.slice(-4)));
      });
      return 'cloud=' + all.length + ' selected=' + second.device()?.selected.size + ' local=' + books.length +
        ' contents=' + ok + ' extraEvents=' + (second.ledger.events.length-first.ledger.events.length);
    }
    if (name === 'davComics') {
      const v = await peer.run(new CloudAction('enable'));
      const ids = Array.from(v.ledger.books.values()).filter((b): boolean =>
        ['Harmony CBZ','Harmony xkcd'].includes(b.data.title ?? '')).map((b): string => b.id);
      if (ids.length !== 2) throw new Error('没有找到漫画样本');
      const saved = await peer.run(new CloudAction('download',ids));
      const local = saved.local.find((b: BookRecord): boolean => b.title === 'Harmony CBZ');
      const remote = saved.local.find((b: BookRecord): boolean => b.title === 'Harmony xkcd');
      if (!local || !remote) throw new Error('漫画没有保存');
      return 'local=' + local.fileType + ' page=' + (local.currentChapterIndex+1) + '/' + LibraryStore.loadChapters(local).length +
        ' source=' + remote.subscription?.work.source + ' remoteId=' + remote.subscription?.work.id + ' queue=' + saved.state.queued.length;
    }
    if (name === 'davPick100') {
      new WebDavSyncService(ctx).saveConfig(DavFixture.config('volume/'));
      return 'saved 100 only';
    }
    if (name === 'davSave') {
      new WebDavSyncService(ctx).saveConfig(c);
      return 'saved local fixture';
    }
    if (name === 'davReceive') {
      const view = await peer.run(new CloudAction('enable'));
      const book = Array.from(view.ledger.books.values()).find((b): boolean => b.data.title === '测试小说 247');
      if (!book) throw new Error('没有对端作品');
      const ready = await peer.run(new CloudAction('select',[book.id],'sync'));
      const saved = ready.local.find((b: BookRecord): boolean => b.syncId === book.id);
      if (!saved) throw new Error('副本没有入架');
      const rows = LibraryStore.loadChapters(saved);
      return 'saved=' + rows.length + ' chapter=' + (saved.currentChapterIndex+1) + ' body=' +
        rows[1].content.includes('独立测试正文 247') + ' devices=' + ready.ledger.devices.size;
    }
    if (name === 'davReturn' || name === 'davStandalone') {
      // A fresh loopback server needs no second device or personal WebDAV account.
      if (name === 'davStandalone') await peer.run(new CloudAction('enable'));
      const snapshot = LibraryStore.load(ctx);
      if (name === 'davReturn') {
        const first = snapshot.books.find((b: BookRecord): boolean => b.title === '测试小说 247');
        if (!first) throw new Error('先接收 Android 书籍');
        first.currentChapterIndex = 2;
      }
      let second = snapshot.books.find((b: BookRecord): boolean => b.title === 'Harmony Roundtrip');
      if (!second) {
        second = new BookRecord();
        second.id = LibraryStore.unique('qa');
        second.title = 'Harmony Roundtrip';
        second.author = '对端测试';
        second.fileType = 'txt';
        second.totalChapters = 3;
        second.currentChapterIndex = 1;
        second.createdAt = Date.now();
        const rows = ['第一章','第二章','第三章'].map((title: string): ChapterRecord =>
          new ChapterRecord(title,'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'));
        second.chapterFilePath = LibraryStore.generation(ctx,second.id) + '/chapters.json';
        LibraryStore.saveChapters(second.chapterFilePath,rows);
        second.position = TextAnchors.capture(rows[1],24);
        snapshot.books.push(second);
      }
      LibraryStore.commit(ctx,snapshot,'fixture');
      await peer.run(new CloudAction('upload',[second.id],'sync'));
      const view = await peer.run(new CloudAction('sync'));
      const remote = Array.from(view.ledger.books.values()).find((b): boolean => b.data.title === 'Harmony Roundtrip');
      return 'books=' + view.ledger.books.size + ' position=' + remote?.data.progress?.currentPageStartOffset +
        '/' + remote?.data.progress?.textAnchor?.offset + ' queue=' + view.state.queued.length + ' events=' + view.ledger.events.length;
    }
    if (name === 'davSync') {
      const v = await peer.run(new CloudAction('sync'));
      const b = v.local.find((b: BookRecord): boolean => b.title === 'Harmony Roundtrip');
      return 'books=' + v.ledger.books.size + ' localChapter=' + ((b?.currentChapterIndex ?? -1)+1) +
        ' selected=' + v.device()?.selected.size + ' conflict=' + Object.keys(v.state.conflicts).length + ' events=' + v.ledger.events.length;
    }
    const dav = new CloudDav(new WebDavClient(c),ctx.filesDir + '/qa_parity/dav-second');
    const ledger = await dav.open(false);
    const first = Array.from(ledger.books.values())[0];
    const content = first?.data.content;
    if (!content) throw new Error('没有样本');
    const blob = await dav.object(content.contentHash);
    let denied = false;
    try { await dav.append(ledger.events[0]); } catch (_) { denied = true; }
    const still = await dav.open(false);
    return 'readOnly=' + denied + ' events=' + still.events.length + ' devices=' + ledger.devices.size +
      ' chapter=' + ((first.data.progress?.currentChapterIndex ?? -1)+1) + '/' + content.totalChapters +
      ' bytes=' + blob.length + ' digest=' + CloudLedger.digest('QA').length;
  }
}
