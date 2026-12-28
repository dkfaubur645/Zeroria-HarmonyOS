'use strict';
const assert = require('node:assert/strict'), fs = require('node:fs');
const {load, context, kits} = require('./qa/runtime.cjs');
kits['@kit.ImageKit'] ??= {};
const {ImportLog, ImportLine} = load('data/ImportLog');
const {AvatarFiles} = load('data/AvatarFiles');
const {ReaderNotes:N} = load('data/ReaderNotes');
const {LibraryStore:L} = load('data/LibraryStore');
const {BackupService:B} = load('data/BackupService');
const {NovelReading} = load('data/NovelReading');
const {ComicDisplay:D} = load('data/ComicDisplay');
const {ComicQueue} = load('comic/ComicQueue');
const {TrialSession:T} = load('data/TrialSession');
const {NoteRecord, BookRecord} = load('model/Models');
const c=context();
try {
  const book=Object.assign(new BookRecord(),{id:'b',title:'赤壁赋',totalChapters:14,currentChapterIndex:1});
  assert.equal(N.remaining(book),'约 1 小时 0 分钟');
  book.downloadComplete=false;
  assert.equal(N.complete(book),false);
  assert.equal(N.remaining(book),'下载完成后估算');
  const root=Object.assign(new NoteRecord(),{bookId:'a',syncId:'origin',createdAt:200,noteText:'段落',selectedText:'明月'});
  const other={...root,syncId:'other',createdAt:201};
  const android={...root,noteText:'\x01reply:9223372036854775807\x01正文',createdAt:230,syncId:'reply'};
  assert.equal(N.group([android,root])[0].replies[0],android);
  assert.equal(N.body(android.noteText),'正文');
  assert.equal(N.parent(android.noteText),'9223372036854775807');
  assert.equal(N.group([root,other,android]).length,3);
  const own={...android,replyTo:'origin',noteText:N.encode(N.number(root),'已编辑')};
  assert.deepEqual(N.group([android,root,other,own])[0].replies,[own]);
  assert.equal(N.group([other,own]).length,2);
  assert.equal(N.group([root,{...android,bookId:'b'}]).length,2);
  assert.ok(!N.display(android.noteText).includes('\x01'));
  console.log('OK note ownership, duplicate passages, missing parent and unfinished novels');

  const item={sourceId:'fixture',bookName:'测试',url:'https://example.org/novel'};
  const chapters=Array.from({length:20000},(_,i)=>({title:'第'+i+'章',url:item.url+'/'+i}));
  const launch=new T(item,{chapters},10009);
  const old=global.setTimeout;
  try {
    let expire;
    global.setTimeout=fn=>{expire=fn;};
    const key=launch.offer();
    assert.equal(T.take(key+1),undefined);
    assert.equal(T.take(key).getData(10009),chapters[10009]);
    assert.equal(T.take(key),undefined);
    launch.offer();expire();assert.equal(T.take(key),undefined);
  } finally {global.setTimeout=old;}
  new NovelReading(c).remember(item,'第1章',item.url+'/1',74,3);
  const recent=new NovelReading(c).recent();
  assert.deepEqual([recent[0].scroll,recent[0].page],[74,3]);
  console.log('OK one-use trial handoff, expiry and persisted page/scroll');

  const s=L.load(c);
  const androidPlan=B.inspect(JSON.stringify({version:2,books:[{title:'甲',originalFilePath:'/private/other',
    bookmarks:[{}],notes:[{},{}]}]}),s);
  assert.match(androidPlan.summary(),/1 个书签和 2 条笔记/);
  assert.ok(!androidPlan.summary().includes('/private'));
  assert.throws(()=>B.restore(c,androidPlan,'replace'),/预览/);
  ImportLog.append(c,[new ImportLine('/private/broken.epub',false,'失败','','Error: file:///private/id 无效')]);
  const lines=ImportLog.list(c);
  assert.equal(lines.length,1);
  assert.ok(!JSON.stringify(lines).includes('/private'));
  ImportLog.save(c,[]);assert.equal(ImportLog.list(c).length,0);
  const dir=c.filesDir+'/avatars';
  fs.mkdirSync(dir);
  const samples=[1,2,3,4].map(n=>dir+'/avatar_'+n+'.png');
  for (const path of samples) fs.writeFileSync(path,'stored');
  s.avatarPath=samples[0]; L.save(c,s);
  const protect=L.load(c);
  protect.avatarPath=samples[1];L.commit(c,protect,'photo');
  const active=L.load(c);
  active.avatarPath=samples[2]; L.save(c,active);
  fs.symlinkSync(samples[2],dir+'/avatar_5.png');
  assert.deepEqual(AvatarFiles.unused(c),[samples[3]]);
  assert.equal(AvatarFiles.clear(c,samples),1);
  assert.ok(samples.slice(0,3).every(p=>fs.existsSync(p)));
  console.log('OK Android preview is read-only, import privacy and current/backup/checkpoint avatar references');

  const jobs=[1,2,3].map(n=>({key:'komga:'+n,issue:{id:'a'},state:'等待',pages:3,completed:1,at:n}));
  const profile={jobs:structuredClone(jobs)},removed=[];
  const q=new ComicQueue({forDownloads:()=>({library:{profile:()=>profile,update:fn=>fn(profile)},
    cache:{removeSaved:(source,key)=>removed.push([source,key])}})});
  q.batch(jobs.slice(0,2),'pause');
  assert.deepEqual(profile.jobs.map(j=>j.state),['已暂停','已暂停','等待']);
  q.batch([jobs[0]],'resume');
  assert.equal(profile.jobs[0].completed,1);
  assert.throws(()=>q.batch([jobs[0],{...jobs[1],at:88}],'remove'),/变化/);
  assert.equal(removed.length,0);
  q.batch(jobs.slice(0,2),'remove');
  assert.equal(removed.length,6);assert.deepEqual(profile.jobs,[jobs[2]]);
  const opts=D.options({quality:1,brightness:100,pixivQuality:2,saver:true});
  assert.deepEqual([opts.brightness,D.quality(opts,'pixiv'),D.quality(opts,'mangadex'),D.quality(opts,'komga')],[0,2,0,1]);
  console.log('OK selected offline jobs only, interrupted state preserved, stale removal rejected, per-source rendering');
}finally{c.cleanup();}
