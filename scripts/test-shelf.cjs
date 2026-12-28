const assert = require('node:assert/strict');
const fs = require('node:fs');
const {execFileSync}=require('node:child_process');
const {load,context} = require('./qa/runtime.cjs');
const {BookRecord,ChapterRecord,LibrarySnapshot}=load('model/Models');
const {LibraryStore:L}=load('data/LibraryStore');
const {ShelfService:S}=load('data/ShelfService');
const {OnlineBookExporter:X}=load('data/OnlineBookExporter');
const {ArchiveGuard:G}=load('parser/ArchiveGuard');
const {LocalFiles:F}=load('data/LocalFiles');
const {TxtParser:T}=load('parser/TxtParser');
// ArkUI keeps the same builder branch mounted when switching shelves. A mutable
// prop passed by value here used to leave the first tab highlighted forever.
const shelfSwitch=fs.readFileSync('entry/src/main/ets/components/ShelfSwitch.ets','utf8');
assert.doesNotMatch(shelfSwitch,/this\.(?:tab|actionText)\([^\n]*this\.(?:comic|novels|group)/);
assert.match(shelfSwitch,/\.backgroundColor\(this\.comic === target \?/);
assert.match(shelfSwitch,/\.accessibilitySelected\(this\.comic === target\)/);
assert.match(shelfSwitch,/\.accessibilityText\(label \+ '书架，共 ' \+ \(target \? this\.comics : this\.novels\)/);
assert.match(shelfSwitch,/InkIcon\(\{ symbol: target \? 29 : 34/);
assert.match(shelfSwitch,/\.layoutWeight\(1\)\.justifyContent\(FlexAlign.Center\)/);
// Use one recognizer per item. Releasing a long press must never open the reader.
const indexPage=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
const bookItems=indexPage.split('private BookshelfContent() {')[1].split('private shelfOption(')[0];
assert.equal((bookItems.match(/\.priorityGesture\(GestureGroup\(GestureMode\.Exclusive,\s*LongPressGesture\(\{duration:450\}\)\.onAction\(\(\)=>this\.openBookActions\(book\)\),\s*TapGesture\(\)\.onAction\(\(\)=>this\.selectBook\(book\)\)/g)||[]).length,2);
const {ReadingDuration:D}=load('data/ReadingDuration');
assert.deepEqual([0,1,59999,60000,3600000,3660000].map(D.summary),
  ['0 分钟','不足 1 分钟','不足 1 分钟','1 分钟','1 小时 0 分钟','1 小时 1 分钟']);
assert.equal(D.chart(59000),'<1m');
assert.equal(D.percent(30000,1),50);
assert.equal(D.percent(150000,1),100);
assert.equal(D.percent(60000,0),0);
const savedComic=Object.assign(new BookRecord(),{fileType:'cbz',totalChapters:3,currentChapterIndex:2});
assert.equal(S.comicProgress(savedComic),'第 3 / 3 页');
assert.equal(S.comicPosition(savedComic),'本地漫画 · 第 3 页');
assert.equal(S.comicPercent(savedComic),100);
savedComic.totalChapters=2;
savedComic.currentChapterIndex=1;
savedComic.currentPageIndex=1;
savedComic.subscription={currentId:'two',issues:[{pages:1},{pages:4}]};
assert.equal(S.comicProgress(savedComic),'第 2 话 · 2 / 4 页');
assert.equal(S.comicPosition(savedComic),'第 2 话 · 第 2 页');
assert.equal(S.comicPercent(savedComic),50);
assert.equal(S.countLabel(savedComic),'2 话');
assert.equal(S.countLabel(Object.assign(new BookRecord(),{fileType:'txt',totalChapters:9})),'9章');
(async()=>{
 const c=context();
 try {
  const s=new LibrarySnapshot();
  for(const id of ['old','comic','illust']){
   const b=Object.assign(new BookRecord(),{id,title:'标题',fileType:id==='old'?'txt':'epub-comic',category:'奇幻',author:'作者'});
   if(id==='illust') b.comicKind='illustration';
   s.books.push(b);
  }
  const g=S.group(s,false,'待看'),g2=S.group(s,true,'待看');
  S.move(s,false,['old','comic'],g);S.move(s,true,['illust'],g2);
  s.novels.group=g;s.comics.group=g2;
  assert.deepEqual(S.filter(s,false).map(b=>b.id),['old']);
  assert.deepEqual(S.filter(s,true).map(b=>b.id),['illust']);
  S.dissolve(s,false,g);
  assert.equal(s.books[0].category,'奇幻');assert.equal(s.comics.group,g2);
  s.comics.filter='漫画';assert.equal(S.filter(s,true).length,0);
  s.comics.grid=false;L.save(c,s);
  assert.equal(L.load(c).novels.grid,true);assert.equal(L.load(c).comics.grid,false);
  const now=new Date(2025,4,5,0,0,3).getTime();
  S.elapsed(s,now-10000,now);
  assert.equal(S.period(s,'今日',now),3000);
  assert.equal(S.period(s,'本周',now),3000);
  assert.equal(S.period(s,'本月',now),10000);
  const b=s.books[0],dir=L.bookDirectory(c,b.id);
  b.originalFilePath=dir+'/original.txt';b.chapterFilePath=dir+'/data.json';
  const text='幕间.1\n小楼。\n幕间.2\n第二行。';
  fs.writeFileSync(b.originalFilePath,text);
  const chapters=T.parse(text,'标题',0,'幕间.').chapters;
  assert.equal(chapters.length,2);
  assert.equal(T.parse('幕间X1\n文字\n幕间X2\n第二行。','标题',0,'幕间.').chapters.length,1);
  L.saveChapters(b.chapterFilePath,chapters);
  s.notes=[{bookId:'old',selectedText:'第二行',noteText:'笔记',chapterIndex:1}];
  L.save(c,s);
  const preview=F.preview(c,b.id,0,'幕间.');
  assert.equal(preview.uncertain,0);F.split(c,preview);
  assert.equal(L.load(c).notes[0].chapterIndex,1);
  assert.match(F.markdown(s,b,chapters),/> 第二行/);
  assert.equal(fs.readFileSync(b.originalFilePath,'utf8'),text);
  const img=dir+'/cover.png';fs.copyFileSync('entry/src/main/resources/base/media/river.png',img);
  chapters[0].images=[img];
  const epub=await X.write(dir,'标题','作者','简介',chapters,'epub',img,dir);
  const names=G.check(epub);assert.equal(names[0],'mimetype');
  assert(names.includes('OEBPS/Images/cover.png'));assert(names.includes('OEBPS/Images/picture1.png'));
  assert.match(execFileSync('unzip',['-p',epub,'OEBPS/content.opf']).toString(),/cover-image/);
  assert.match(execFileSync('unzip',['-p',epub,'OEBPS/Text/chapter1.xhtml']).toString(),/picture1.png/);
  const bad=Buffer.from(fs.readFileSync(epub));
  bad.write('../x.txt',30);fs.writeFileSync(dir+'/bad.zip',bad);assert.throws(()=>G.check(dir+'/bad.zip'));
  assert.equal(G.validPath('image/../book.jpg'),false);
  console.log('OK separate shelves, group identity, day/week/month, literal split, annotations, original, EPUB cover and image, archive bounds');
 } finally{c.cleanup()}
})().catch(e=>{console.error(e);process.exitCode=1});
