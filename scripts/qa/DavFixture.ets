import { CloudAction, CloudSession } from '../data/CloudSession';
import { LibraryStore } from '../data/LibraryStore';
import { BookRecord, ChapterRecord } from '../model/Models';
import { TextAnchors } from '../data/TextAnchors';
import { common } from '@kit.AbilityKit';
import { WebDavConfig } from '../model/Models';
import { WebDavClient, WebDavSyncService } from '../data/WebDavSyncService';
import { CloudDav } from '../data/CloudDav';
import { CloudLedger } from '../data/CloudLedger';

export class DavFixture {
  static config(path: string = 'second/'): WebDavConfig {
    const config = new WebDavConfig();
    if (!['','second/','volume/'].includes(path)) throw new Error('测试目录无效');
    config.url = 'http://127.0.0.1:46837/fixture/' + path;
    config.username = 'parity';
    config.password = 'isolated-fixture';
    return config;
  }

  static async run(ctx: common.UIAbilityContext, name: string): Promise<string> {
    const c = DavFixture.config(name === 'davComics' ? '' : name === 'davVolume' ? 'volume/' : 'second/');
    const peer = new CloudSession(ctx,c,undefined,(): boolean => true);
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
    if (name === 'davReturn') {
      const snapshot = LibraryStore.load(ctx);
      const first = snapshot.books.find((b: BookRecord): boolean => b.title === '测试小说 247');
      if (!first) throw new Error('先接收 Android 书籍');
      first.currentChapterIndex = 2;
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
