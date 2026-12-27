const assert = require('node:assert/strict');
const {load,context,kits,raw}=require('./qa/runtime.cjs');
const {NovelReading:N,NovelPreferences}=load('data/NovelReading');
const {OnlineBookService,OnlineDownloadCancelToken,ChapterReference,CatalogPreview}=load('data/OnlineBookService');
const {LibraryStore}=load('data/LibraryStore');
const {SimpleHtml:HTML}=load('data/SimpleHtml');
const {SourceCatalog}=load('data/SourceCatalog');
const fs=require('node:fs');
const ctx=context();
const cat=new SourceCatalog(ctx);
const token=()=>new OnlineDownloadCancelToken();
const repo=new N(ctx);
const service=new OnlineBookService(ctx);
const prefs=new NovelPreferences();
const online=(src,url)=>({sourceId:src.id,sourceName:src.name,bookName:'测试',author:'作者',url:src.baseUrl+url});
const mock=(html,status=200)=>({responseCode:status,result:new TextEncoder().encode(html).buffer,header:{}});
const create=(source,path)=>{
  const detail=new CatalogPreview();detail.version=source.version;
  const r=new ChapterReference();r.title='样章';r.url=source.baseUrl+path;detail.chapters.push(r);
  return detail;
};
kits['@kit.NetworkKit'].http={createHttp:()=>({destroy(){}}),HttpDataType:{ARRAY_BUFFER:1},RequestMethod:{GET:'GET',POST:'POST'}};
const source=id=>cat.list().find(s=>s.id===id);
service.waitForSource=async()=>{};
async function follow(id,pages) {
  const requests=[];
  const s=source(id),xszj=id==='xszj';
  const page=n=>xszj?'b/1/c/1'+(n===1?'':'?page='+n):'7/71/99'+(n===1?'':'_'+n)+'.html';
  service.requestResponse=async(_,url,options)=>{
    const idx=requests.length+1;
    assert.ok(idx<=pages);
    assert.equal(url,s.baseUrl+page(idx));requests.push(url);
    if (s.chapter.timeoutMillis) assert.equal(options.readTimeout,s.chapter.timeoutMillis);
    if(s.browserProfile==='desktop')assert.ok(!options.header['User-Agent'].includes('Mobile'));
    const target=idx===pages?'7/71/100.html':page(idx+1);
    const label=idx===pages?'下一章':(id==='xbiqugeinfo'?'继续阅读':'下一页');
    const a='<a class="btn-primary" id="next1" href="/'+target+'">'+label+'</a>';
    return mock(xszj?'<article class="reader"><div id="booktxt"><p>正文'+idx+'</p><script>广告</script></div>'+
      '<nav>'+a+'</nav></article>':'<article class="font_max">正文'+idx+' 第('+idx+'/'+pages+')页</article>'+a);
  };
  const body=await service.trial(online(s,'b/1'),create(s,page(1)),0,token());
  assert.equal(requests.length,pages);
  assert.equal(body.replace(/\s+/g,''),Array.from({length:pages},(_,i)=>'正文'+(i+1)).join(''));
}
async function run(){
  for(const [id,n] of [['xszj',5],['d8zw',3],['xbiqugeinfo',3],['fsshu',3]])await follow(id,n);
  const f=source('fsshu');
  for(const book of ['1/12','1_12']){
    const url=f.baseUrl+'biquge/'+book+'/';
    const r=online(f,'biquge/'+book+'/');
    service.requestResponse=async(_,target)=>{
      if(target===url)return mock('<h1>作品</h1>');
      assert.equal(target,url+'index_1.html');
      return mock('<div class="book_list2"><ul><li><a href="1.html">一</a></li></ul></div>');
    };
    const detail=await service.previewDetail(r,token());
    assert.equal(detail.chapters[0].url,url+'1.html');
  }
  const z=source('zeroxs'),book=online(z,'txt_1/42.html');
  service.requestResponse=async(_,target)=>target===book.url?
    mock('<div class="catalog panel"><ul><li><a href="/txt_1/42/2.html">二</a></li><li><a href="/txt_1/41/3.html">其他书</a></li></ul></div>'):
    mock('',404);
  const detail=await service.previewDetail(book,token());
  assert.equal(detail.partial,true);assert.deepEqual(detail.chapters.map(r=>r.title),['二']);
  await assert.rejects(service.downloadToLibrary(book),/404|目录/);
  assert.equal(LibraryStore.load(ctx).books.length,0);
  const x=source('xbiqugecc');
  let attempts=0;
  service.requestResponse=async()=>{attempts++;return mock('<div class="info_dv1"><h2>标题</h2><p>章节正在手打中，稍后请刷 新页面。</p></div>')};
  await assert.rejects(service.trial(online(x,'book/1/'),create(x,'book/1/1.html'),0,token()),/尚未/);
  assert.equal(attempts,1);
  assert.equal(repo.recent().length,0);
  for(let i=0;i<16;i++)repo.remember(online(x,'book/'+i+'/'),'章节 '+i,x.baseUrl+'book/'+i+'/1.html',25+i);
  const fresh=new N(ctx);
  assert.equal(fresh.recent().length,12);
  assert.equal(fresh.recent()[0].scroll,40);
  const first=fresh.recent()[0];
  fresh.remember(first.item,'章节 16',first.link,0);
  assert.equal(repo.recent()[0].chapter,'章节 16');
  fresh.remember(first.item,'隐私',first.link+'?token=bad',0);
  assert.equal(repo.recent()[0].chapter,'章节 16');
  fresh.clear();assert.equal(repo.recent().length,0);
  assert.equal(N.body('xszj','正文\n请收藏本站\n',prefs),'正文');
  assert.equal(N.body('fanqie','正文\n请收藏本站\n',prefs),'正文\n请收藏本站');
  prefs.removeAds=false;repo.save(prefs);
  assert.equal(new N(ctx).settings().removeAds,false);
  assert.equal(N.body('xszj','正文\n请收藏本站\n',prefs),'正文\n请收藏本站');
  N.cachePut('a',[book],100);
  N.cacheGet('a',200)[0].bookName='other';
  assert.equal(N.cacheGet('a',45099)[0].bookName,book.bookName);
  assert.equal(N.cacheGet('a',45100),undefined);
  assert.equal(N.cacheGet('b',200),undefined);
  console.log('PASS trial paging, stage timeout, two Fsshu IDs, preview-only Zero, placeholder, recent history, search expiry and text options');
}
run().catch(e=>{console.error(e);process.exitCode=1}).finally(()=>ctx.cleanup());
