// Signed historical fixtures from Zeroria-Sources revisions 1..3 (7afe2df, 57bba93, db48e71).
// The notices and license live next to the embedded revision 4 index.
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path');
const {load,context,fixture,raw,fileIo,kits} = require('./qa/runtime.cjs');
const {SourceProtocol:P}=load('data/SourceProtocol'), {SourceCatalog,SourceTransfer}=load('data/SourceCatalog');
const {SourceHealth:H,HealthRow}=load('data/SourceHealth');
const {SimpleHtml:HTML}=load('data/SimpleHtml'), {OnlineRuleAdapter:A}=load('data/OnlineRuleAdapter');
const historic=name=>fs.readFileSync(path.resolve(__dirname,'fixtures/catalog',name));
const idx=i=>i===4?raw('catalog/source_versions.json'):historic('index-'+i+'.json');
const signature=i=>(i===4?raw('catalog/source_versions.sig'):historic('index-'+i+'.sig')).toString();
const index=i=>JSON.parse(idx(i));
const bundled=JSON.parse(raw('online_sources.json'));
function file(m) {
  if(m.id==='d8zw' && m.version===2) return historic('d8zw-2.json');
  return Buffer.from(JSON.stringify({version:m.version,api:m.api,rule:bundled.find(s=>s.id===m.id)},null,2)+'\n');
}
const browser=fixture('browser-profile.json');
assert.equal(browser.cases.length,19);
for(const t of browser.cases) {
  const s={...browser.baseRule,...t.fields};
  if(t.expect==='reject') assert.throws(()=>P.validate(s,t.api));
  else {P.validate(s,t.api);assert.equal(P.profile(s,t.api),t.expect)}
}
for (const m of index(4).novels) {
  const d=file(m);
  if(m.id==='fanqie') { assert.throws(()=>P.open(m,d)); continue; }
  assert.equal(P.open(m,d).version,m.version);
  const bad=Buffer.from(d);bad[10]^=1;
  assert.throws(()=>P.open(m,bad));
}
for(const invalid of [{chapter:{content:'#text@js:alert(1)'}},{toc:{item:'a',url:'https://localhost/%s/'}},
  {search:{disabled:true,cookies:'user=1'}},{baseUrl:'https://127.0.0.1/'},{baseUrl:'https://www.fanqienovel.com/'},
  {chapter:{content:'x',filterTxt:'(a+)+$'}},{chapter:{content:'x',unknown:true}},{crawl:{concurrency:100}}]){
  assert.throws(()=>P.validate({...browser.baseRule,...invalid},2),JSON.stringify(invalid));
}

async function upgrade(steps) {
  const ctx=context();
  try {
    // Test the updater against real old signatures. Only the meta fields are read from the old bundled catalog.
    ctx.resourceManager.getRawFileContentSync=name=>name==='catalog/source_versions.json'?idx(1):
      name==='catalog/source_versions.sig'?Buffer.from(signature(1)):raw(name);
    const cat=new SourceCatalog(ctx);
    let incoming;
    cat.fetch=async (name,limit,token)=>{
      token.guard();
      const m=index(incoming).novels.find(v=>name==='novels/'+v.id+'.json');
      return file(m);
    };
    const inspect=i=>cat.inspect(idx(i),signature(i));
    assert.equal(cat.list().length,35);
    let previous=1;
    for(const i of steps){
      incoming=i;
      const check=inspect(i);
      const before=cat.list();
      const ids=check.pending.map(m=>m.id);
      const token=new SourceTransfer();token.cancel();
      await assert.rejects(cat.install(check,ids,token));
      const real=cat.fetch;
      cat.fetch=async()=>Buffer.from('invalid');
      await assert.rejects(cat.install(check,ids));
      cat.fetch=real;
      const rename=fileIo.renameSync;
      fileIo.renameSync=(from,to)=>{if(to.endsWith('/current.json'))throw Error('disk full');rename(from,to)};
      try {await assert.rejects(cat.install(check,ids),/disk full/);}finally{fileIo.renameSync=rename}
      assert.deepEqual(cat.list(),before);
      assert.equal(await cat.install(check,ids.slice(0,1)),1);
      await assert.rejects(cat.install(check,ids),/已变化/);
      if(ids.length>1)assert.equal(await cat.install(inspect(i),ids.slice(1)),ids.length-1);
      assert.equal(inspect(i).pending.length,0);
      assert.throws(()=>inspect(previous));
      previous=i;
      for(const m of index(i).novels)assert.equal(cat.list().find(s=>s.id===m.id).version,m.version);
    }
    const state=path.join(ctx.filesDir,'source-catalog/current.json');
    const after=cat.list();
    cat.reset(true);
    assert.ok(inspect(4).pending.length>0);
    cat.reset(false);
    assert.deepEqual(cat.list(),after);
    cat.reset(true);
    fs.writeFileSync(state,'{bad');
    assert.deepEqual(cat.list(),after);
    assert.throws(()=>cat.inspect(idx(2),signature(1)));
  } finally {ctx.cleanup();}
}
const first=100000;
let row=new HealthRow();
const change=(n=12,v=4,r='连接失败')=>H.transition(row,v,n,'首页',r,first+row.failed,false,15);
row=change();row=change();
assert.equal(row.failed,2);assert.equal(change(0).failed,0);assert.equal(change(22).failed,1);assert.equal(change(12,5).failed,1);
row=change();
assert.match(H.describe(row,12,first+100),/暂时不可用/);
assert.doesNotMatch(H.describe(row,12,first+1800010),/暂时不可用/);
assert.equal(change(12,4,'需要验证').failed,0);
assert.equal(H.classify(403,'test'),'访问受限');
assert.equal(H.classify(200,'<title>安全检查</title>'),'需要验证');
assert.equal(H.classify(429,''),'请求限流');
assert.equal(H.classify(500,''),'站点响应 500');
const site='https://books.example.org/';
const dom=HTML.parse('<li class="on"></li><li><a href="/c/3">下一页</a></li>',site);
assert.equal(HTML.select(dom,'li.on + li > a[href*="/c/"]:contains(下一页)').length,1);
assert.equal(HTML.select(dom,'li.on + li > a[href*="/k/"]').length,0);
assert.equal(HTML.resolveUrl(site+'c/3?page=1','?page=2'),site+'c/3?page=2');
for(const ext of ['_2.html','-2.htm','/2.html','.html?page=2'])assert.ok(A.sameChapter(site+'c/3.html',site+'c/3'+ext));
assert.ok(!A.sameChapter(site+'c/3.html',site+'c/30_2.html'));
const links=HTML.parse('<style>li:nth-child(1){display:none}</style><ul class="x"><li>recent</li></ul>'+
  '<ul class="x"><li>skip</li><li><a href="/book_33/1.html">first</a></li><li><a onclick="read_tz(9)">second</a></li></ul>',site);
assert.deepEqual(A.tocLinks(links,'ul.x','ul.x > li > a',site+'book_%s/','11').map(l=>l.absoluteUrl('href')),
  [site+'book_33/1.html',site+'book_33/9.html']);
const script=HTML.parse('<script>var after="1_2.html";if(key===39){location.href=after}</script>',site);
assert.equal(A.nextScript(script,'keyboardRight'),'1_2.html');
(async()=>{
  await upgrade([4]);
  await upgrade([2,3,4]);
  console.log('PASS 31 rules + reserved adapter, 19 profiles, signed sequential and direct updates, interrupted and corrupted storage, availability and navigation');
})().catch(e=>{console.error(e);process.exitCode=1});
const pages=fixture('pages.json');
for(const s of bundled.concat(JSON.parse(raw('catalog/legacy.json')))) {
  if(s.id==='fanqie')continue;
  const p=pages[s.id];
  assert.ok(p,s.id);
  if(p.search) {
    const rows=HTML.select(HTML.parse(p.search,s.baseUrl),s.search.result);
    assert.equal(rows.length,1,s.id+' search rows');
    assert.equal(HTML.select(rows[0],s.search.bookName)[0]?.text(),'书名',s.id+' search name');
  }
  const toc=HTML.parse(p.toc,s.baseUrl);
  A.applyTocTransform(toc,s.id);
  const chapters=A.tocLinks(toc,s.toc.list??'',s.toc.item,s.toc.baseUri??'','1');
  assert.equal(chapters[0]?.text(),'第一章',s.id+' catalog');
  const ch=HTML.select(HTML.parse(p.chapter,s.baseUrl),A.selector(s.chapter.content))[0];
  assert.ok(ch,s.id+' body node');
  A.prepareChapterContent(ch,s.chapter.content);
  assert.equal(A.chapterText(ch,s.chapter.content),'样章正文',s.id+' chapter');
}
