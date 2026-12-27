'use strict';
// Run the app's foreground callback with the scroller states seen on the phone.
const ts=require(process.env.TYPESCRIPT_PATH||'typescript');
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const file=path.resolve(__dirname,'../entry/src/main/ets/pages/Index.ets');
const source=fs.readFileSync(file,'utf8');
const methods=['scrollY','updateScrollOffset','moveTextTo','onAppForegroundChanged','capturePosition'].map(name=>{
  const start=source.indexOf('  private '+name+'(');
  assert.ok(start>=0,name);
  const end=source.indexOf('\n  }',start);
  return source.slice(start,end+4);
});
const js=ts.transpileModule('class Reader {\n'+methods.join('\n')+'\n}\nreturn Reader;',{
  compilerOptions:{target:ts.ScriptTarget.ES2021,module:ts.ModuleKind.CommonJS}
});
const {load}=require('./qa/runtime.cjs');
const {TextAnchors}=load('data/TextAnchors');
const Reader=vm.compileFunction(js.outputText,['TextAnchors'],{filename:file})(TextAnchors);
const chapter={title:'标题',content:'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'};
function sample(comic,mode,read) {
  const b={scrollOffset:189,position:TextAnchors.capture(chapter,20)};
  let reads=0,saves=0,scrolls=0;
  const h=Object.assign(new Reader(),{
    appInForeground:false,readerSessionStartedAt:100,page:'reader',currentBook:()=>b,
    isComicBook:()=>comic,readerReadMode:mode,chapterIndex:0,chapters:[chapter],currentChapter:()=>chapter,
    readerScroller:{currentOffset(){reads++;return read()},scrollTo(){scrolls++}},
    stopAutoCloud:()=>{},scheduleCloud:()=>{},currentPageAbsoluteStart:()=>0,visibleParagraphs:new Set(),
    persistProgress(){saves++; if(mode===1)this.capturePosition(b)}
  });
  h.onAppForegroundChanged();
  assert.equal(saves,1);assert.equal(h.readerSessionStartedAt,0);
  assert.equal(b.position.bodyOffset,20);
  h.moveTextTo(100);
  h.appInForeground=true;h.onAppForegroundChanged();assert.ok(h.readerSessionStartedAt>0);
  h.onboardingVisible=true;h.onAppForegroundChanged();assert.equal(h.readerSessionStartedAt,0);
  return {reads,saves,scrolls,offset:b.scrollOffset};
}
const detached=()=>{throw Error('view detached')};
for(const [comic,mode] of [[true,1],[true,0],[false,0]]) {
  assert.deepEqual(sample(comic,mode,detached),{reads:0,saves:1,scrolls:0,offset:189});
}
for(const read of [detached,()=>undefined,()=>null,()=>({}),()=>({yOffset:NaN}),()=>({yOffset:Infinity})]){
  assert.deepEqual(sample(false,1,read),{reads:2,saves:1,scrolls:0,offset:189});
}
for(const yOffset of [0,252,-7,40.5]){
  assert.deepEqual(sample(false,1,()=>({yOffset})),{reads:2,saves:1,scrolls:1,offset:Math.max(0,yOffset)});
}
console.log('OK comics, paged prose, detached or missing layouts, overscroll, preserved body anchor, resume and tutorial time');
