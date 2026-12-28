// Shared reader layout, event dispatch, text offsets and brightness lifecycle.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const source = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/Index.ets'), 'utf8')
  .replace(/\r\n/g, '\n');
const controls = source.split('private ReaderBottomControls() {')[1].split('private ReaderPage() {')[0];
const chrome = fs.readFileSync(path.join(root,'entry/src/main/ets/components/ReaderChrome.ets'),'utf8');
const tray = chrome.split('export struct ReaderTray')[1].split('export struct ReaderSettingsSheet')[0];
const sheet = chrome.split('export struct ReaderSettingsSheet')[1];
const handler = source.match(/private handleReaderNavigation\(index: number\): void \{([\s\S]*?)\n  \}\n/);
assert.ok(handler);
const hints = [];
const handle = vm.runInNewContext(`(function(index) {${handler[1].replace(/error: BusinessError/g, 'error')}\n})`, {
  console: { warn: () => {} }
});
const newReader = () => {
  const actions = [];
  return {
    getUIContext: () => ({getPromptAction: () => ({openToast: ({ message }) => { hints.push(message); return Promise.resolve(); }})}),
    actions, readerControlsVisible: true, readerNavigationIndex: 0, chapterIndex: 5, readerPageIndex: 3,
    openCatalog: () => actions.push('catalog'),
    toggleBookmark: () => actions.push('bookmark'),
    openSettings: () => actions.push('settings')
  };
};
let checks = 0;
const test = (name, callback) => { callback(); checks++; console.log(`PASS ${name}`); };

test('both text readers use the same Android progress, brightness and action tray', () => {
  assert.match(controls,/ReaderTray\(\{/);
  assert.match(fs.readFileSync(path.join(root,'entry/src/main/ets/pages/OnlineReader.ets'),'utf8'), /ReaderTray\(\{/);
  assert.match(tray,/Progress\(\{ value: this\.progress/);
  assert.match(tray,/\.accessibilityText\('阅读亮度'\)/);
  assert.match(tray,/setWindowBrightness\(value === 0 \? -1 : Math\.max\(0\.02,value \/ 100\)\)/);
  assert.match(tray,/getSync\('novelLight',0\)/);
  assert.match(tray,/putSync\('novelLight',this\.light\)/);
  assert.match(tray,/if \(this\.adjusted\) this\.hostWindow\?\.setWindowBrightness\(this\.priorLight\)/);
  assert.match(tray,/\.borderRadius\(22\)/);
  assert.match(tray,/this\.bookmarked \? '已收藏' : '收藏'/);
  assert.match(tray,/\.accessibilitySelected\(this\.active\(index\)\)/);
  assert.deepEqual(Array.from(tray.matchAll(/this\.tool\((\d),(\d+)\)/g),m=>[+m[1],+m[2]]),[[1,10],[1,11],[0,22],[4,11],[3,13]]);
  assert.match(tray,/this\.trial \? '返回搜索' : '网页模式'/);
  assert.match(tray,/if \(this\.comic\) \{ this\.tool\(4,11\) \}/);
  assert.match(tray,/this\.action\(2\)/);
});

test('paper IDs retain existing local preferences and settings separate reading mode from transitions', () => {
  assert.deepEqual(Array.from(sheet.matchAll(/this\.option\('theme',(\d),'([^']+)'\)/g), m => [+m[1],m[2]]),
    [[0,'浅色'],[3,'深色'],[2,'护眼'],[1,'纸张'],[4,'灰白'],[5,'墨绿']]);
  assert.deepEqual(Array.from(sheet.matchAll(/this\.option\('(?:mode|curl)',\d,'([^']+)'\)/g),m=>m[1]),['翻页','滚动','滑动','仿真']);
  assert.match(sheet,/首行缩进/);
  assert.match(source,/Math\.min\(520, this\.readerViewportHeight \* 0\.72\)/);
});

test('catalog/bookmark/settings dispatch to existing operations without changing reading position', () => {
  const reader = newReader();
  for (const index of [0, 1, 3]) handle.call(reader, index);
  assert.deepEqual(reader.actions, ['catalog', 'bookmark', 'settings']);
  assert.equal(reader.chapterIndex, 5);
  assert.equal(reader.readerPageIndex, 3);
  assert.doesNotMatch(handler[1], /changeChapter|mainTab|currentBookId|readerPageIndex\s*=/);
});

test('repeated bookmark actions each dispatch exactly once', () => {
  const reader = newReader();
  handle.call(reader, 1);
  handle.call(reader, 1);
  assert.deepEqual(reader.actions, ['bookmark', 'bookmark']);
  assert.doesNotMatch(controls, /\.onTabBarClick\(/);
  assert.match(controls,/this\.handleReaderNavigation\(index\)/);
});

test('the long-press hint explains selection without creating an empty note or bookmark', () => {
  const reader = newReader();
  handle.call(reader, 2);
  assert.equal(hints.length, 1);
  assert.match(hints[0], /长按正文/);
  assert.deepEqual(reader.actions, []);
});

test('hidden footer rejects events and is excluded from touch and accessibility', () => {
  const reader = newReader();
  reader.readerControlsVisible = false;
  for (const index of [0, 1, 2, 3]) handle.call(reader, index);
  assert.deepEqual(reader.actions, []);
  assert.equal(hints.length, 1);
  assert.match(controls, /this\.readerControlsVisible && !this\.showSettings \? HitTestMode\.Default : HitTestMode\.None/);
  assert.match(controls, /this\.readerControlsVisible && !this\.showSettings \? 'auto' : 'no-hide-descendants'/);
  reader.readerControlsVisible = true;
  for (const index of [-1, 4]) handle.call(reader, index);
  assert.deepEqual(reader.actions, []);
});

test('control tray remains above the bottom status strip and does not repaginate', () => {
  assert.match(controls,/bottom:this\.readerViewportHeight < 460 \? 16 : 32/);
  assert.match(controls,/\(1 - this\.readerControlsProgress\) \* 24/);
  assert.doesNotMatch(controls,/readerViewportHeight\s*=|rebuildReaderPages/);
});

test('visual indentation never shifts existing note selections or synced source offsets', () => {
  const {ReaderTypography:T}=require('./qa/runtime.cjs').load('data/ReaderTypography');
  const source='　　第一段🙂\n\n　　第二段\n\n　　第三段';
  for (const indent of [0,1,2,3,4,8]) {
    const visual=T.display(source,indent);
    assert.equal(visual,'　'.repeat(indent)+'第一段🙂\n\n'+'　'.repeat(indent)+'第二段\n\n'+'　'.repeat(indent)+'第三段');
    for(const sample of ['第一段','🙂','第二段','第三段']) {
      for (const n of [0,sample.length]) {
        const original=source.indexOf(sample)+n;
        const displayed=visual.indexOf(sample)+n;
        assert.equal(T.offset(source,original,indent,false),displayed);
        assert.equal(T.offset(source,displayed,indent,true),original);
      }
    }
  }
});

const {load}=require('./qa/runtime.cjs');
const {ReaderTypography:T}=load('data/ReaderTypography');
const {LibrarySnapshot}=load('model/Models');
const {LibraryStore}=load('data/LibraryStore');
const {ComicDisplay}=load('data/ComicDisplay');
const {AppTheme}=load('data/AppTheme');
const {CloudExtras}=load('data/CloudExtras');
const online = fs.readFileSync(path.join(root,'entry/src/main/ets/pages/OnlineReader.ets'),'utf8');
const manga = fs.readFileSync(path.join(root,'entry/src/main/ets/components/OnlineComicReader.ets'),'utf8');
const ts = require(process.env.TYPESCRIPT_PATH || 'typescript');
const readerMethods = (body, names, bindings={}) => {
  const methods = names.map(name => {
    const start=body.indexOf('  private '+name+'(');
    assert.ok(start >= 0,name);
    const end=body.indexOf('\n  }',start);
    assert.ok(end > start,name);
    return body.slice(start,end+4);
  });
  const js=ts.transpileModule('class Reader {\n'+methods.join('\n')+'\n}\nreturn Reader;',{
    compilerOptions:{target:ts.ScriptTarget.ES2021,module:ts.ModuleKind.CommonJS}
  });
  const Reader=vm.compileFunction(js.outputText,Object.keys(bindings))(...Object.values(bindings));
  return new Reader();
};

test('new installs use Android settings, while locally configured scrolling and font preferences survive load',()=>{
  const missing=new LibrarySnapshot();
  delete missing.settings;
  const fresh=LibraryStore.normalizeSnapshot(missing).settings;
  assert.deepEqual([fresh.readMode,fresh.textSize,fresh.lineHeight,fresh.paragraphGap,fresh.pageMargin,fresh.firstLineIndent],
    [0,19,1.55,0,22,2]);
  assert.equal(T.lineBox(fresh.textSize,fresh.lineHeight),42);
  const old=new LibrarySnapshot();
  old.settings={readMode:1,textSize:23,lineHeight:1.65,paragraphGap:15,pageMargin:16,firstLineIndent:3,fontMode:1,themeMode:1};
  const expected={...old.settings};
  assert.deepEqual(LibraryStore.normalizeSnapshot(old).settings,expected);
  assert.equal(T.lineBox(old.settings.textSize,old.settings.lineHeight),54);
  assert.match(source,/this\.readerLineHeight = this\.snapshot\.settings\.lineHeight/);
  assert.match(online,/this\.lineHeight = snapshot\.settings\.lineHeight/);
});

test('collapsed paragraph separators preserve UTF-16 selections and spacing is measured per gap',()=>{
  const saved='　　A😀中\n\n　　B中国\n\n　　C丁';
  for(const gap of [0,6,15,36])for(const indent of [0,1,2,3,4,8]) {
    const visual=T.display(saved,indent,gap===0);
    const runs=T.runs(T.display(saved,indent),gap);
    assert.equal(runs.join(''),visual);
    assert.equal(T.spacing(saved,gap),2*gap);
    assert.equal(runs.filter(text=>text==='\n').length,gap===0 ? 0 : 2);
    for(const word of ['A😀中','B中国','C丁'])for(let i=0;i<=word.length;i++){
      const raw=saved.indexOf(word)+i,display=visual.indexOf(word)+i;
      assert.equal(T.offset(saved,raw,indent,false,gap===0),display);
      assert.equal(T.offset(saved,display,indent,true,gap===0),raw);
    }
  }
});

test('both page modes complete on the animation callback and an interrupted turn cannot commit stale content',()=>{
  const curves={cubicBezierCurve:(...args)=>args};
  for(const curl of [true,false])for(const direction of [-1,1]){
    const calls=[];
    let commits=0;
    const reader=Object.assign(readerMethods(source,['turnPageByTap','pageDragProgress','pageDragTargetX',
      'pageLayerTranslation','pageLayerOpacity','finishPageDrag','resetPageDrag'],{curves}),{
      curl,pageDragAnimationToken:0,readerViewportWidth:400,pageDragDirection:direction,preparePageTarget:()=>true,
      commitPageDrag(){commits++},
      getUIContext:()=>({animateTo(options,update){calls.push(options);update()}})
    });
    reader.turnPageByTap(direction);
    assert.equal(calls[0].duration,curl?260:280);
    assert.deepEqual(calls[0].curve,curl?[.25,0,.12,1]:[.22,0,0,1]);
    assert.equal(reader.pageLayerTranslation(true),0);
    assert.equal(reader.pageLayerOpacity(true),1);
    assert.ok(Math.abs(reader.pageLayerOpacity(false)-(curl ? .18 : .35))<0.0001);
    reader.resetPageDrag();
    calls[0].onFinish();
    assert.equal(commits,0);
    reader.pageDragActive=true;
    reader.pageDragDirection=direction;
    reader.pageDragDx=direction*39;
    reader.finishPageDrag(true);
    assert.equal(calls[1].duration,160);
    calls[1].onFinish();
    assert.equal(commits,0);
    reader.pageDragActive=true;
    reader.pageDragDirection=direction;
    reader.pageDragDx=direction*40;
    reader.finishPageDrag(true);
    assert.equal(calls[2].duration,180);
    calls[2].onFinish();
    assert.equal(commits,1);
    const site=Object.assign(readerMethods(online,['turnPage','slideOffset','rememberTrial'],{curves}),{
      curl,pageIndex:1,pages:['A','B','C'],fromPage:-1,turnTicket:0,viewportWidth:400,getUIContext:reader.getUIContext
    });
    site.turnPage(1-direction);
    assert.equal(calls[3].duration,curl?260:280);
    assert.equal(Math.abs(site.slideOffset(false)),0);
    calls[3].onFinish();
    assert.equal(site.fromPage,-1);
  }
});

test('comic options round-trip legacy fields and the four modes retain direction and page mapping',()=>{
  const old=ComicDisplay.options({rotation:1,quality:2,gap:14,rtl:true,volume:true,speed:26,mode:2});
  assert.deepEqual([old.rotation,old.quality,old.gap,old.rtl,old.volume,old.speed,old.mode],[1,2,14,true,true,26,2]);
  assert.deepEqual([old.paper,old.fitMode,old.cross,old.clock,old.hidePage],[0,0,false,false,false]);
  for(let value=0;value<4;value++){
    ComicDisplay.setMode(old,value);
    assert.equal(ComicDisplay.modeIndex(old),value);
  }
  const same=ComicDisplay.options({...old,paper:2,fitMode:3,cross:true,clock:true,hidePage:true});
  assert.deepEqual([same.paper,same.fitMode,same.cross,same.clock,same.hidePage],[2,3,true,true,true]);
  assert.equal(ComicDisplay.fitScale(0,200,3000,400,800),2);
  assert.equal(ComicDisplay.fitScale(1,1000,800,400,800),0.4);
  assert.equal(ComicDisplay.fitScale(2,1000,800,400,400),0.5);
  assert.equal(ComicDisplay.fitScale(3,1000,800,400,800),1);
  assert.equal(ComicDisplay.fitScale(1,0,0,400,800),0);
  assert.match(manga,/ComicBars\(\{title:this\.title/);
  assert.match(fs.readFileSync(path.join(root,'entry/src/main/ets/pages/Index.ets'),'utf8'),
    /ComicBars\(\{title:this\.currentBookTitle\(\)/);
  assert.match(manga,/padding\(\{left:14,right:14,bottom:36\}\)/);
  assert.match(manga,/this\.tool\('设置',13,'settings'\)[\s\S]*this\.tool\('模式',19,'mode'\)[\s\S]*this\.tool\('目录',22,'contents'\)/);
});

test('automatic comic continuation requires a decoded final page, opt-in, and no visible controls or coach mark',()=>{
  const calls=[];
  const reader=Object.assign(readerMethods(manga,['reachedEnd']),{
    options:{mode:1,cross:false},canNext:true,endReady:false,guiding:false,readerLayer:'',move:n=>calls.push(n)
  });
  reader.reachedEnd();
  reader.options.cross=true;
  reader.reachedEnd();
  reader.endReady=true;reader.guiding=true;
  reader.reachedEnd();
  reader.guiding=false;reader.readerLayer='bar';reader.reachedEnd();
  reader.readerLayer='';reader.options.mode=0;reader.reachedEnd();
  assert.deepEqual(calls,[]);
  reader.options.mode=1;reader.reachedEnd();reader.reachedEnd();
  assert.deepEqual(calls,[1]);
});

test('six paper IDs retain the existing cross-platform order and buffered settings do not alter unrelated fields',()=>{
  const expected=['#FAF7F0','#F4E4C6','#DCE8D2','#151515','#ECECEC','#12342F'];
  const device=new LibrarySnapshot();
  for(let id=0;id<6;id++) {
    device.settings.themeMode=id;
    assert.equal(LibraryStore.normalizeSnapshot(device).settings.themeMode,id);
    assert.equal(AppTheme.readerBackground(id,false),expected[id]);
    const wire=CloudExtras.values(device,'theme',{});
    assert.deepEqual(Object.keys(wire),['themeMode']);
    assert.equal(wire.themeMode,[0,3,2,1,4,5][id]);
  }
});

console.log(`${checks} reader navigation checks passed.`);
