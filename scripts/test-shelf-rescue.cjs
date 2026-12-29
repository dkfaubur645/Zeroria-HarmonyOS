'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {context,load,fileIo}=require('./qa/runtime.cjs');
const {AvatarFiles}=load('data/AvatarFiles');
const {LibraryStore:L}=load('data/LibraryStore');
const {LibrarySnapshot,BookRecord,NoteRecord,ChapterRecord}=load('model/Models');
for (const missing of [false,true]) {
  const c=context();
  try {
    const s=new LibrarySnapshot(), b=new BookRecord(), n=new NoteRecord();
    b.title='样本'; b.id='rescue1'; b.chapterFilePath=L.generation(c,b.id)+'/chapters.json';
    L.saveChapters(b.chapterFilePath,[new ChapterRecord('开始','正文')]);
    s.books=[b]; n.noteText='留存';n.bookId=b.id;s.notes=[n];s.cloudEpoch='old';
    L.save(c,s);
    const name=L.checkpoint(c,'sample',s.revision)+'.json';
    const path=L.rootDir(c)+'/library.json';
    assert.throws(()=>L.rescue(c,name),/状态已变化/);
    const pristine=fs.readFileSync(path);
    fs.writeFileSync(path+'.bak',pristine);
    fs.writeFileSync(path,'{');
    assert.equal(L.load(c).books[0].id,'rescue1');
    assert.throws(()=>L.rescue(c,name),/状态已变化/);
    fs.writeFileSync(path+'.bak','broken');
    if (missing)fs.unlinkSync(path);
    const original=fs.readFileSync(b.chapterFilePath);
    assert.throws(()=>L.load(c),/停止写入/);
    assert.throws(()=>L.save(c,new LibrarySnapshot()),/停止写入/);
    assert.throws(()=>L.rescue(c,'../library.json'));
    const originalCopy=fileIo.copyFileSync,originalRename=fileIo.renameSync;
    try {
      fileIo.copyFileSync=(_source,to)=>fs.writeFileSync(to,'');
      assert.throws(()=>L.rescue(c,name),/无法确认/);
      fileIo.copyFileSync=originalCopy;
      fileIo.renameSync=()=>{throw Error('ENOSPC');};
      assert.throws(()=>L.rescue(c,name),/ENOSPC/);
    } finally {fileIo.copyFileSync=originalCopy;fileIo.renameSync=originalRename;}
    assert.equal(fs.readFileSync(path+'.bak','utf8'),'broken');
    if(!missing) assert.equal(fs.readFileSync(path,'utf8'),'{');
    else assert.equal(fs.existsSync(path),false);
    const avatars = c.filesDir + '/avatars';
    fs.mkdirSync(avatars);
    const portrait = avatars + '/avatar_1.png';
    fs.writeFileSync(portrait, 'temporary');
    assert.throws(()=>AvatarFiles.clear(c,[portrait]),/检查书库恢复点/);
    assert.equal(fs.existsSync(portrait),true);
    L.rescue(c,name);
    const restored=L.load(c);
    assert.deepEqual(fs.readFileSync(path + '.bak'), fs.readFileSync(path));
    assert.equal(AvatarFiles.clear(c,[portrait]),1);
    fs.writeFileSync(path, '{');
    assert.equal(L.load(c).notes[0].noteText,'留存');
    fs.copyFileSync(path + '.bak',path);
    assert.notEqual(restored.cloudEpoch,'old');
    assert.equal(restored.notes[0].noteText,'留存');
    assert.deepEqual(fs.readFileSync(restored.books[0].chapterFilePath),original);
    const dir=L.rootDir(c)+'/recovery/'+restored.operationId;
    if(!missing) assert.equal(fs.readFileSync(dir+'/library.json','utf8'),'{');
    assert.equal(fs.readFileSync(dir+'/library.json.bak','utf8'),'broken');
    assert.deepEqual(L.history(c),[name]);
    assert.throws(()=>L.rescue(c,name),/状态已变化/);
    console.log('OK valid backup preferred, double damage blocks writes, interrupted rescue and manual checkpoint recovery, main missing='+missing);
  } finally {c.cleanup();}
}
