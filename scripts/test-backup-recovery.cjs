'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs');
const {context,load,kits,fileIo}=require('./qa/runtime.cjs');
const first=context(), target=context(), output=first.cacheDir+'/user-backup.json';
fs.writeFileSync(output,'');
kits['@kit.CoreFileKit'].picker={
  DocumentSelectOptions:class{},DocumentSaveOptions:class{},
  DocumentViewPicker:class{async save(){return [output];}async select(){return [output];}}
};
const {BookRecord,ChapterRecord,BookmarkRecord,NoteRecord,DailyReadingRecord}=load('model/Models');
const {LibraryStore:S}=load('data/LibraryStore');
const {BackupService:B}=load('data/BackupService');
const {TextAnchors:T}=load('data/TextAnchors');
async function test(){
  const s=S.load(first);
  const b=Object.assign(new BookRecord(),{id:'book-1',syncId:'stable-book-1',fileType:'txt',title:'同名测试',author:'示例',totalChapters:2});
  b.chapterFilePath=S.generation(first,b.id)+'/chapters.json';
  b.origin={sourceId:'test',url:'https://private.invalid/session-leak',author:'示例'};
  b.currentChapterIndex=1;b.downloadKey='private-queue-key';
  const second=new ChapterRecord('第二章','中文😀🙂行内字母 A B C。后半段 😀 保留文字位置。');
  b.position=T.capture(second,6);b.position.before='sensitive-local-context';
  S.saveChapters(b.chapterFilePath,[new ChapterRecord('第一章','正文'),second]);
  const privateBook=Object.assign(new BookRecord(),{id:'private',fileType:'remote-manga',syncId:'private-xxx',subscription:{work:{location:'opaque-address'}}});
  const img=Object.assign(new BookRecord(),{id:'archive',fileType:'cbz',title:'图片',totalChapters:1,author:'示例'});
  img.chapterFilePath=S.generation(first,img.id)+'/chapters.json';
  S.saveChapters(img.chapterFilePath,[new ChapterRecord('图','image:/opaque-local-dir/1.png')]);
  s.books.push(b,privateBook,img);
  s.notes.push(Object.assign(new NoteRecord(),{bookId:b.id,id:'note1',noteText:'注释',chapterIndex:1,textStartOffset:2,textEndOffset:4,selectedText:'😀'}));
  s.notes.push(Object.assign(new NoteRecord(),{bookId:privateBook.id,id:'private',noteText:'private-library-note'}));
  s.bookmarks.push(Object.assign(new BookmarkRecord(),{bookId:b.id,id:'bookmark',chapterIndex:1,pageIndex:2,summary:'书签内容'}));
  s.settings.unknown='private-setting';
  s.dailyReading.push(Object.assign(new DailyReadingRecord('2026-12-19',20123),{opaque:'private-record'}));
  S.save(first,s);
  const original=fs.readFileSync(S.rootDir(first)+'/library.json');
  const normal=fileIo.writeSync;
  fileIo.writeSync=(fd,bytes)=>normal(fd,bytes.slice(0,37));
  try{await assert.rejects(B.exportBackup(first,s),/写入不完整/);}finally{fileIo.writeSync=normal;}
  await B.exportBackup(first,s);
  assert.deepEqual(fs.readFileSync(S.rootDir(first)+'/library.json'),original);
  const text=fs.readFileSync(output,'utf8');
  for(const needle of ['session-leak','private-library-note','opaque-address','opaque-local-dir','private-queue-key',
    'sensitive-local-context','private-setting','private-record',first.filesDir]) assert.ok(!text.includes(needle),needle);
  const plan=await B.preview(target);
  assert.equal(plan.missing,1);assert.equal(plan.document.books.length,2);
  assert.equal(B.restore(target,plan,'skip',true),1);
  const copy=S.load(target);
  assert.equal(copy.books[0].position.offset,11);assert.equal(copy.books[0].position.bodyOffset,6);
  assert.equal(copy.books[0].position.before,'中文😀🙂');
  assert.equal(copy.books[0].syncId,b.syncId);
  assert.equal(copy.notes[0].selectedText,'😀');assert.equal(copy.bookmarks[0].summary,'书签内容');
  assert.equal(copy.dailyReading[0].readingMillis,20123);
  assert.ok(copy.cloudEpoch);assert.equal(copy.books[0].origin,undefined);
  assert.equal(B.restore(target,B.inspect(text,copy),'skip'),0);
  assert.equal(B.restore(target,B.inspect(text,copy),'copy'),1);
  const pair=S.load(target);
  assert.notEqual(pair.books[0].syncId,pair.books[1].syncId);
  assert.equal(pair.notes.length,2);
  assert.equal(pair.bookmarks.length,2);
  assert.ok(!pair.books.some(x=>x.id==='private'));
  console.log('OK actual backup picker adapters, short-write rejection, local metadata filtering, UTF-16, copy vs restore IDs');
  const current=S.load(target);
  for(const mutate of [
    d=>{d.books[0].book.fileType=17;},d=>{d.books[0].book.scrollOffset='NaN';},d=>{d.books[0].book.category={};},
    d=>{d.notes[0].selectedText=[];},d=>{d.notes[0].color={};},d=>{d.bookmarks[0].summary={};},
    d=>{d.settings.textSize=[];},d=>{d.dailyReading[0].readingMillis=-10;}, d=>{d.books[0].book.id='../test';},
    d=>{d.books[0].book.subscription={};},d=>{d.books[0].book.currentChapterIndex=-1;}
  ]) {const doc=JSON.parse(text);mutate(doc);assert.throws(()=>B.inspect(JSON.stringify(doc),current));}
  assert.throws(()=>B.inspect(text.replace('"version":1','"version":2,"version":1'),current),/重复/);
  assert.deepEqual(S.load(target),current);
  const nested=target.cacheDir+'/detached-temp';
  fs.mkdirSync(nested);fs.symlinkSync(S.rootDir(first),nested+'/alias','dir');
  S.deleteRecursively(nested);
  assert.ok(!fs.existsSync(nested));assert.deepEqual(fs.readFileSync(S.rootDir(first)+'/library.json'),original);
  console.log('OK cleanup unlinks a nested alias without traversing its target');
  console.log('OK malformed metadata, settings, source ownership and duplicate JSON keys rejected before replacement');
}
test().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>{first.cleanup();target.cleanup();});
