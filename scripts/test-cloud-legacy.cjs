'use strict';
// Both the legacy and v2 protocols share one directory. Fail closed on a stale preview.
const assert=require('node:assert/strict'), fs=require('node:fs');
const {load,context}=require('./qa/runtime.cjs');
const {config,root,encode}=require('./qa/dav.cjs');
const {WebDavSyncService:D,WebDavClient:Client}=load('data/WebDavSyncService');
const {LibraryStore:S}=load('data/LibraryStore');
const {CloudIdentity}=load('data/CloudIdentity');
const {CloudLegacy}=load('data/CloudLegacy');
const {CloudLedger}=load('data/CloudLedger');
const {BookRecord,ChapterRecord}=load('model/Models');
const {DataCodec:C}=load('data/DataCodec');
const c=context(), own=config('legacy'), service=new D(c);
const manifest=root+'manifest.json', history=root+'history/previous-manifest.json';
const initial=encode({schema:1,updatedAt:1,extra:{peer:'future'},books:[
  {syncId:'unrecognized',fileType:'future-format',title:'未来格式',peerField:4}
],tombstones:[]});
const files=new Map([[manifest,initial]]), calls=[];
const etag=()=>'"'+C.hash(files.get(manifest))+'"';
let failure='';
Client.prototype.request=async function(verb,key,body,depth,destination,conditional) {
  calls.push([verb,key]);
  const reply=(code,data=new Uint8Array(),headers='')=>({code,data,headers});
  if(verb==='PROPFIND') {
    if(failure==='login') return reply(200,C.encode('<html>Sign in</html>'));
    return reply(207,C.encode('<d:multistatus xmlns:d="DAV:"><d:response><d:href>/</d:href></d:response></d:multistatus>'));
  }
  if(verb==='GET') return files.has(key)?reply(200,files.get(key)):reply(404);
  if(verb==='HEAD') return files.has(key)?reply(200,undefined,JSON.stringify({etag:etag()})):reply(404);
  if(verb==='MKCOL') return reply(405);
  if(verb==='PUT') {
    if(key===manifest) {
      assert.equal(conditional,etag());
      if(failure==='race') return reply(412);
      if(failure==='lost') return reply(200);
    }
    if(key.startsWith(root+'objects/')){
      assert.equal(conditional,'*');assert.ok(!files.has(key));
      if(failure==='short') body=body.subarray(0,20);
    }
    files.set(key,body.slice());return reply(201);
  }
  if(verb==='MOVE') {
    const backup=key.startsWith(history+'.cache-')?history:root+'history/previous-comics.json';
    assert.equal(destination,this.urlFor(backup));
    assert.ok(key.startsWith(backup+'.cache-'));
    files.set(backup,files.get(key));files.delete(key);return reply(201);
  }
  assert.fail('Unexpected action '+verb);
};
async function main(){
  const legacy=new CloudLegacy();
  const comic={schema:1,books:[{
    syncId:'public-comic',title:'漫画',author:'作者',fileType:'remote-manga',contentHash:'',totalChapters:1,
    publicComic:{id:'1',source:'xkcd',chapters:[{id:'1',title:'章节',pages:1,url:'PRIVATE-URL',cookie:'PRIVATE-COOKIE'}]}
  }],notes:[{bookSyncId:'public-comic',syncId:'old-note',noteText:'批注',location:'PRIVATE-LOCAL'}]};
  const originalComic=encode(comic);
  await legacy.preview({ledger:new CloudLedger(),legacy:async comics=>comics?originalComic:undefined});
  const prepared=legacy.books.get('public-comic');
  assert.equal(prepared.notes[0].noteText,'批注');
  assert.ok(!JSON.stringify(prepared).includes('PRIVATE-'));
  assert.deepEqual(encode(comic),originalComic);
  console.log('OK importing only recognized public catalogue and annotation fields leaves legacy source data intact');
  const s=S.load(c),b=Object.assign(new BookRecord(),{id:'sample',title:'本地小说',author:'匿名',fileType:'txt',totalChapters:1,createdAt:1});
  b.chapterFilePath=S.generation(c,b.id)+'/chapters.json';
  S.saveChapters(b.chapterFilePath,[new ChapterRecord('开始','旧清单兼容测试')]);
  s.books.push(b);S.save(c,s);
  failure='login';await assert.rejects(service.preview(own),/WebDAV 目录/);failure='';
  const review=await service.preview(own);
  await assert.rejects(service.sync(config('another'),review),/重新预览/);
  files.set(manifest,encode({schema:1,books:[]}));
  await assert.rejects(service.sync(own,review),/重新预览/);
  files.set(manifest,initial);
  s.userName='新昵称';S.save(c,s);
  await assert.rejects(service.sync(own,review),/重新预览/);
  assert.ok(calls.every(([v])=>['PROPFIND','GET','HEAD'].includes(v)));
  assert.deepEqual(files.get(manifest),initial);
  console.log('OK reject login page and stale legacy confirmation after changes to account, manifest or bookshelf, zero writes');
  const original=S.load(c);
  for(const fail of ['short','race','lost']){
    failure=fail;
    const again=await service.preview(own);
    await assert.rejects(service.sync(own,again),fail==='short'?/正文回读/:fail==='race'?/另一台/:/云端回读/);
    assert.deepEqual(S.load(c),original);assert.deepEqual(files.get(manifest),initial);
    for(const name of [...files.keys()])if(name.startsWith(root+'objects/'))files.delete(name);
  }
  failure='';
  const ready=await service.preview(own);
  const saved=await service.sync(own,ready);
  assert.deepEqual(files.get(history),initial);
  assert.equal(saved.books.length,1);
  const current=JSON.parse(C.text(files.get(manifest)));
  assert.equal(current.books.length,2);assert.equal(current.books[1].peerField,4);
  assert.equal(current.extra.peer,'future');
  assert.ok(files.has(root+'objects/'+current.books[0].contentHash+'.zip'));
  const other=context();
  try {
    const read=new D(other);
    const synced=await read.sync(own,await read.preview(own));
    assert.equal(synced.books.length,1);
    assert.equal(S.loadChapters(synced.books[0])[0].content,'旧清单兼容测试');
  } finally {other.cleanup();}
  const comicPath=root+'comics.json';
  const beforeComic=await service.preview(own);
  const comicBytes=encode({...comic,tombstones:[],books:[{...comic.books[0],updatedAt:7}]});
  const localNovel=S.load(c).books.find(b=>b.fileType==='txt');
  files.set(comicPath,encode({...comic,books:[],tombstones:[
    {type:'book',syncId:localNovel.syncId,deletedAt:Date.now()+10}]}));
  await assert.rejects(service.preview(own),/编号冲突/);
  assert.ok(S.load(c).books.some(b=>b.id===localNovel.id));
  files.set(comicPath,comicBytes);
  await assert.rejects(service.sync(own,beforeComic),/漫画清单已变化/);
  const withComic=await service.sync(own,await service.preview(own));
  assert.equal(withComic.books.find(b=>b.syncId==='public-comic').subscription.work.id,'1');
  assert.ok(!JSON.parse(C.text(files.get(manifest))).books.some(b=>b.fileType==='remote-manga'));
  const edit=withComic.books.find(b=>b.syncId==='public-comic');
  edit.title='本机重命名'; edit.syncUpdatedAt=Date.now();S.save(c,withComic);
  await service.sync(own,await service.preview(own));
  assert.equal(JSON.parse(C.text(files.get(comicPath))).books[0].title,'本机重命名');
  assert.deepEqual(files.get(root+'history/previous-comics.json'),comicBytes);
  const otherLibrary=context();
  try {
    const local=S.load(otherLibrary),copy=Object.assign(new BookRecord(),{
      id:'local',syncId:'fresh-id',title:'本地小说',fileType:'txt',totalChapters:1,currentPageIndex:2,createdAt:1});
    copy.chapterFilePath=S.generation(otherLibrary,copy.id)+'/chapters.json';
    S.saveChapters(copy.chapterFilePath,[new ChapterRecord('独立','本机不同正文')]);
    local.books.push(copy);S.save(otherLibrary,local);
    const otherService=new D(otherLibrary),review=await otherService.preview(own);
    assert.equal(review.conflicts.length,1);
    await assert.rejects(otherService.sync(own,review),/同名书进度/);
    review.conflicts[0].choice='local';
    const merged=await otherService.sync(own,review);
    const both=merged.books.filter(x=>x.fileType==='txt');
    assert.deepEqual(both.map(x=>x.currentPageIndex),[2,2]);
    assert.deepEqual(both.map(x=>S.loadChapters(x)[0].content),['本机不同正文','旧清单兼容测试']);
    assert.equal((await otherService.preview(own)).conflicts.length,0);
  } finally {otherLibrary.cleanup();}
  const loaded=S.load(c);
  service.disconnect();
  assert.deepEqual(S.load(c),loaded);
  assert.equal(service.loadConfig().password,'');
  console.log('OK v1 comic preview, independent history, manual progress with both originals, local disconnect');
  const sentinel=files.get(manifest);
  CloudIdentity.choose(CloudIdentity.account(own));
  await assert.rejects(service.sync(own,ready),/已启用/);
  assert.deepEqual(files.get(manifest),sentinel);
  console.log('OK lost writes, conditional conflict, v1 first round trip, unknown extensions retained and v2 write barrier');
}
main().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>c.cleanup());
