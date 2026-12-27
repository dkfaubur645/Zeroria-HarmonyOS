'use strict';
// Regressions for user intent after an offline action, and content replacement safety.
const assert=require('node:assert/strict'), fs=require('node:fs'), crypto=require('node:crypto');
const {load,context}=require('./qa/runtime.cjs');
const {DavDouble,config,root}=require('./qa/dav.cjs');
const {CloudSession,CloudAction,CloudView}=load('data/CloudSession');
const {CloudBooks}=load('data/CloudBooks');
const {LibraryStore:S}=load('data/LibraryStore');
const {BookRecord,ChapterRecord,NoteRecord,LibrarySnapshot}=load('model/Models');
const {TextAnchors}=load('data/TextAnchors');
const {DataCodec:C}=load('data/DataCodec');
const uuid=()=>crypto.randomUUID();
function setup() {
  const c=context(), own=config('intent-'+uuid()), server=new DavDouble(own);
  let connected=true;
  function peer(){return new CloudSession(c,own,server,()=>connected);}
  const run=(op,ids=[],mode='',extra={})=>peer().run(Object.assign(new CloudAction(op,ids,mode),extra));
  function change(fn){const s=S.load(c);fn(s);S.save(c,s);}
  function add(id,complete=true) {
    const b=Object.assign(new BookRecord(),{id,syncId:uuid(),title:id,author:'甲',fileType:'txt',totalChapters:1,
      downloadComplete:complete,createdAt:1});
    b.chapterFilePath=S.generation(c,b.id)+'/chapters.json';
    S.saveChapters(b.chapterFilePath,[new ChapterRecord('第一章','0123456789 abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ')]);
    change(s=>s.books.push(b));return b;
  }
  return {c,own,server,peer,run,change,add,wifi(value){connected=value;}};
}
async function stop() {
  const {c,server,peer,run,add,wifi}=setup();
  try {
    const b=add('manual');
    await run('enable');
    let v=await run('upload',[b.id],'sync');
    assert.ok(v.device().selected.has(b.syncId));
    wifi(false);
    v=await run('upload',[b.id],'sync');
    assert.equal(v.state.queued.length,1);
    v=await run('select',[b.syncId],'stop');
    assert.equal(v.state.queued.length,0,'stopping should revoke a waiting transfer');
    wifi(true);
    const before=server.events().length;
    v=await run('sync');
    assert.ok(!v.device().selected.has(b.syncId));
    assert.equal(server.events().length,before);
    assert.equal(S.load(c).books.length,1);
    await run('select',[b.syncId],'sync');
    server.offline=true;
    await assert.rejects(run('upload',[b.id],'sync'));
    assert.equal(peer().offline().state.queued.length,1);
    server.offline=false;
    server.inject(server.log().event(uuid(),'select',v.me,{ids:[b.syncId],on:false}));
    v=await run('sync');
    assert.equal(v.state.queued.length,0);
    assert.ok(!v.device().selected.has(b.syncId),'do not silently reverse a newer remote deselection');
    console.log('OK local and remote stop both revoke pending synchronization without removing books');
  } finally {c.cleanup();}
}
async function auto() {
  const {c,server,run,change,add,wifi}=setup();
  try {
    const prior=add('old-incomplete',false);
    await run('enable');
    await run('device',[],'',{allow:{newBooks:true}});
    await run('sync');
    change(s=>s.books[0].downloadComplete=true);
    let v=await run('sync');
    assert.ok(!v.ledger.books.has(prior.syncId),'pre-existing incomplete books are not new books');
    wifi(false);
    const waiting=add('waiting');
    v=await run('sync');
    assert.equal(v.state.queued.length,1);
    await run('device',[],'',{allow:{newBooks:false}});
    wifi(true);
    v=await run('sync');
    assert.equal(v.state.queued.length,0);
    assert.ok(!v.ledger.books.has(waiting.syncId),'disabling auto upload cancels automatic transfers only');
    await run('device',[],'',{allow:{newBooks:true}});
    const explicit=add('manual');
    server.offline=true;
    await assert.rejects(run('upload',[explicit.id],'once'));
    server.offline=false;
    await run('device',[],'',{allow:{newBooks:false}});
    v=await run('sync');
    assert.ok(v.ledger.books.has(explicit.syncId));
    assert.ok(!v.device().selected.has(explicit.syncId));
    console.log('OK auto upload starts with new books and respects revoked consent, explicit requests stay separate');
  } finally {c.cleanup();}
}
async function olderPackage(){
  const {c,server,add,run}=setup();
  try {
    const original=add('legacy-sample');
    const tmp=S.generation(c,'v1');
    const {execFileSync}=require('node:child_process');
    const {ArchiveGuard}=load('parser/ArchiveGuard');
    const relative='chapters/00000/chapter.txt';
    fs.mkdirSync(tmp+'/chapters/00000',{recursive:true});
    fs.writeFileSync(tmp+'/book.json',JSON.stringify({format:1,chapters:[{index:0,title:'第一章',path:'payload/'+relative}]}));
    fs.writeFileSync(tmp+'/'+relative,'一代旧数据；本机打包时没有 payload 目录');
    execFileSync('python3',['-B','-c','import sys,zipfile\nwith zipfile.ZipFile("old.zip","w") as z:\n z.write("book.json"); z.write(sys.argv[1])',relative],{cwd:tmp});
    const blob=new Uint8Array(fs.readFileSync(tmp+'/old.zip'));
    const id=uuid(), hash=C.hash(blob);
    const data={...CloudBooks.snapshot(S.load(c),original).content,syncId:id,contentHash:hash,updatedAt:Date.now()};
    const manifest=C.encode(JSON.stringify({schema:1,books:[data]}));
    server.files.set(root+'manifest.json',manifest);
    server.files.set(root+'objects/'+hash+'.zip',blob);
    await run('enable');
    let v=await run('preview');
    v=await run('migrate',[id],'',{stamp:v.legacy.stamp()});
    const repaired=v.ledger.books.get(id).data.content.contentHash;
    assert.notEqual(repaired,hash);
    assert.deepEqual(server.files.get(root+'objects/'+hash+'.zip'),blob);
    assert.deepEqual(server.files.get(root+'manifest.json'),manifest);
    const clean=server.files.get(root+'objects/'+repaired+'.zip');
    fs.writeFileSync(tmp+'/new.zip',clean);
    assert.ok(ArchiveGuard.check(tmp+'/new.zip').includes('payload/'+relative));
    v=await run('download',[id]);
    const selected=v.local.find(b=>b.syncId===id);
    assert.equal(S.loadChapters(selected)[0].content,'一代旧数据；本机打包时没有 payload 目录');
    const other=uuid(), invalid=structuredClone(v.ledger.books.get(id).data);
    invalid.content.contentHash=hash;invalid.content.syncId=invalid.id=other;
    server.inject(server.log().event(uuid(),'book',other,invalid));
    await assert.rejects(run('download',[other]),/缺失/);
    assert.ok(!S.load(c).books.some(b=>b.syncId===other));
    console.log('OK v1 nonstandard payload migrated to new immutable v2 object, legacy bytes unchanged and regular v2 stays strict');
  } finally {c.cleanup();}
}
async function version() {
  const {c,server,add,run,change}=setup();
  try {
    const b=add('book');
    const oldOriginal=S.generation(c,b.id)+'/original.txt';
    fs.writeFileSync(oldOriginal,'旧原件');
    change(s=>{s.books[0].originalFilePath=oldOriginal;});
    await run('enable');
    const before=await run('upload',[b.id],'sync');
    const old=before.ledger.books.get(b.syncId).data.content.contentHash;
    const other=add('second-edition');
    const next=await run('upload',[other.id],'once');
    const content=structuredClone(next.ledger.books.get(other.syncId).data.content);
    content.syncId=b.syncId;
    assert.notEqual(content.contentHash,old);
    const ch=S.loadChapters(other)[0];
    const anchor=TextAnchors.encode(b.syncId,0,ch,29);
    const progress={currentChapterIndex:0,currentPageIndex:0,currentPageStartOffset:29,scrollY:123,textAnchor:anchor};
    server.inject(server.log().event(uuid(),'book',b.syncId,{content,progress}));
    const sync=await run('sync');
    const replacement=sync.local.find(item=>item.syncId===b.syncId);
    assert.equal(replacement.originalFilePath,'');
    assert.equal(replacement.position.offset,29);
    assert.equal(replacement.scrollOffset,0);
    assert.equal(fs.readFileSync(oldOriginal,'utf8'),'旧原件');
    assert.ok(S.history(c).some(file=>fs.readFileSync(S.rootDir(c)+'/recovery/'+file,'utf8').includes(oldOriginal)));
    const unusual={...progress,currentPageStartOffset:31,textAnchor:{...anchor,offset:26,unit:'wrong'}};
    server.inject(server.log().event(uuid(),'book',b.syncId,{progress:unusual}));
    const fallback=(await run('sync')).local.find(item=>item.syncId===b.syncId);
    assert.equal(fallback.position.offset,31);assert.equal(fallback.scrollOffset,123);
    console.log('OK content generation switches without exporting an older original, anchor and raw position fallback');
  } finally {c.cleanup();}
}
async function conflicts() {
  for (const choice of ['cloud','local']) {
    const {c,server,add,run,change}=setup();
    try {
      const b=add('novel-'+choice);
      const local=()=>S.load(c).books.find(item=>item.id===b.id);
      change(s=>s.notes.push(Object.assign(new NoteRecord(),{id:'old',syncId:uuid(),bookId:b.id,noteText:'原笔记'})));
      await run('enable');await run('upload',[b.id],'sync');
      const other=add('new-edition');
      S.saveChapters(other.chapterFilePath,[new ChapterRecord('第一章','对端正文')]);
      const alt=await run('upload',[other.id],'once');
      const content=structuredClone(alt.ledger.books.get(other.syncId).data.content);
      content.syncId=b.syncId;
      const here=S.generation(c,b.id)+'/chapters.json';
      S.saveChapters(here,[new ChapterRecord('第一章','本机正文')]);
      change(s=>{
        s.books[0].syncContentHash='';s.books[0].chapterFilePath=here;
        s.notes.push(Object.assign(new NoteRecord(),{id:'new',bookId:b.id,noteText:'离线笔记',createdAt:4,updatedAt:4}));
      });
      const note={syncId:uuid(),bookSyncId:b.syncId,chapterIndex:0,pageIndex:0,pageStartOffset:0,noteText:'另一台笔记',createdAt:2,updatedAt:2};
      server.inject(server.log().event(uuid(),'book',b.syncId,{content,notes:[note]}));
      let v=await run('sync');
      assert.ok(v.conflicts(b.syncId).includes('content'));
      v=await run('resolve',[b.syncId],choice,{stamp:CloudView.token(v.ledger.books.get(b.syncId))});
      assert.equal(v.conflicts(b.syncId).length,0);
      assert.equal(S.loadChapters(local())[0].content,choice==='local'?'本机正文':'对端正文');
      const all=['原笔记','离线笔记','另一台笔记'].sort();
      assert.deepEqual(S.load(c).notes.map(n=>n.noteText).sort(),all);
      assert.deepEqual(v.ledger.books.get(b.syncId).data.notes.map(n=>n.noteText).sort(),all);
      assert.equal((await run('sync')).ledger.events.length,v.ledger.events.length);
    } finally {c.cleanup();}
  }
  console.log('OK choosing either content edition retains and merges annotations independently');
}
(async()=>{for (const test of [stop,auto,olderPackage,version,conflicts]) try{await test();}catch(e){console.error(e);process.exitCode=1;}})();
