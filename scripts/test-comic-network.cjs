/* Synthetic metadata and disposable storage only. No public traffic or credentials. */
const assert = require('node:assert/strict');
const {load,context,kits}=require('./qa/runtime.cjs');
const {ComicLibrary}=load('comic/ComicLibrary');
const {ComicTransport,ComicRequest}=load('comic/ComicTransport');
const {ComicIssue,ComicWork,ComicQuery,ComicSource,comicKey}=load('comic/Comics');
const {ComicService}=load('comic/ComicService');
const {Pixiv}=load('comic/Pixiv');
const {ComicMetadata}=load('comic/ComicMetadata');
const {PersonalLibrary}=load('comic/PersonalLibrary');
const {BookRecord,ComicOptions}=load('model/Models');
const {LibraryStore:L}=load('data/LibraryStore');
const {PrivateStore}=load('data/PrivateStore');
const path=require('node:path'),fs=require('node:fs');
const ctx=context();
const id=n=>'01234567-89ab-4def-8123-'+String(n).padStart(12,'0');
const dexRow={id:id(1),attributes:{title:{en:'Sample'},altTitles:[{ja:'原名'},{zh:'样本'}],
  originalLanguage:'ja',contentRating:'safe',year:2022,status:'completed',availableTranslatedLanguages:['zh','zh-hk','en'],
  description:{'zh-hk':'簡介',en:'Caption'},tags:[]},relationships:[{type:'author',attributes:{name:'QA'}}]};
const issue=(n,num,lang,group)=>({id:id(n),attributes:{chapter:String(num),title:'Chapter',translatedLanguage:lang,pages:2},relationships:[
  {type:'scanlation_group',attributes:{name:group}}]});
const rows=[issue(1,1,'zh','A'),issue(2,1,'zh-hk','B'),issue(3,2,'zh-hk','B')];
const pix={id:'42',creatorId:'61',userId:'61',title:'A',pageCount:2,illustType:1,tags:['sky'],xRestrict:0,restrict:0,
 url:'https://i.pximg.net/qa.jpg',titleCaptionTranslation:{workTitle:'云和天空'}};
const host='https://library.invalid';
const calls=[];
let malformed=false;
const fixture={send:async r=>{
 calls.push(r);
 const u=new URL(r.uri);
 const ok=(o)=>({code:200,bytes:Buffer.from(typeof o==='string'?o:JSON.stringify(o))});
 if (u.hostname==='api.mangadex.org') {
   if(u.pathname==='/manga') return ok({total:2,data:[dexRow,{...dexRow,id:id(4),attributes:{contentRating:'suggestive'}}]});
   if(u.pathname.endsWith('/feed')) return ok({total:malformed?99:3,data:rows});
   if(u.pathname.startsWith('/at-home')) return ok({baseUrl:'https://qa.mangadex.network',chapter:{hash:'test',data:['a.png','b.png'],dataSaver:['a.jpg','b.jpg']}});
   return ok({data:dexRow});
 }
 if(u.hostname==='www.pixiv.net'){
   assert.equal(r.headers.Referer,'https://www.pixiv.net/');
   const unsafe=[{xRestrict:1},{restrict:1},{isMasked:true},{isLoginOnly:true},{tags:['R-18']},{illustType:2},{url:'https://other.invalid/'},{isUnlisted:true}];
   if(u.pathname.includes('/search/')) return ok({body:{manga:{lastPage:1,data:[pix,...unsafe.map((d,i)=>({...pix,id:String(i+80),...d}))]}}});
   if(u.pathname.endsWith('/pages'))return ok({body:[{urls:{regular:pix.url}},{urls:{regular:pix.url}}]});
   return ok({body:pix});
 }
 if(u.hostname==='library.invalid'){
   if(u.pathname.startsWith('/path/api/v1/')){
     assert.equal(r.headers.Authorization,'Basic '+Buffer.from('名字:test').toString('base64'));
     if(u.pathname.endsWith('/file')) {assert.equal(r.headers.Range,'bytes=0-0');return {code:206,bytes:Buffer.from('P')}}
     if(u.pathname.endsWith('progress')) {assert.equal(r.method,'PATCH');assert.equal(JSON.parse(r.body).page,2);return {code:204,bytes:new Uint8Array()}}
     if(u.pathname.endsWith('books/a'))return ok({id:'a',media:{pagesCount:3},readProgress:{page:2}});
     if(u.pathname.endsWith('books')) return ok({last:true,content:[{id:'a',name:'Vol 1'}]});
     return ok({last:true,content:[{id:'book',name:'私人样本'}]});
   }
   return ok('<feed><entry><title>Example</title><link rel="pse/stream" href="read?key=sample&amp;page={pageNumber}" pse:count="2"/></entry>'+
     '<entry><title>Cross-site</title><link type="application/atom+xml" href="https://evil.invalid/key"/></entry>'+
     '<link rel="next" href="/opds/page/2"/></feed>');
 }
 if(u.hostname==='translate.invalid')return ok({translatedText:'示例译文'});
 return {code:403,bytes:new Uint8Array()};
}};
(async()=>{
 const service=new ComicService(ctx,fixture),library=service.library;
 const {ComicRows}=load('components/ComicRows');
 const lazy=new ComicRows();let changes=0;
 const listener={onDataReloaded(){changes++}};
 lazy.registerDataChangeListener(listener);
 const long=Array.from({length:50000},(_,i)=>({title:String(i)}));
 lazy.reset(long,true,true);assert.equal(lazy.totalCount(),25000);assert.equal(lazy.getData(0).title,'49998');
 lazy.reset(long);assert.equal(lazy.totalCount(),50000);assert.equal(lazy.getData(12).title,'12');
 lazy.unregisterDataChangeListener(listener);lazy.reset([]);assert.equal(changes,2);
 const q=new ComicQuery();
 q.term='sample';
 const found=await service.search('mangadex',q);
 assert.equal(found.items.length,1);
 const w=await service.detail(found.items[0]);
 assert.equal(w.title,'样本');assert.equal(w.description,'簡介');
 const list=await service.directory(w,'zh');
 assert.deepEqual(ComicIssue.versions(list,'zh','',false).map(x=>x.id),[id(1),id(3)]);
 assert.deepEqual(ComicIssue.versions(list,'zh','B',false).map(x=>x.id),[id(2),id(3)]);
 malformed=true;await assert.rejects(service.directory(w,'zh'),/目录不完整/);malformed=false;
 const sheets=await service.sheets(w,list[0]);assert.equal(sheets.length,2);
 assert.match(sheets[1].preview,/data-saver/);
 library.visit(w,list[0],1,2,new ComicOptions());
 assert.equal(library.all().length,0);
 library.add(service.api,w,list,'zh','');library.add(service.api,w,list,'zh','');
 assert.equal(library.all().length,1);
 const k=comicKey(w);
 assert.equal(library.book(k).currentPageIndex,1);
 assert.equal(library.refresh(k,list.slice(1),'zh',''),-1);
 assert.equal(library.book(k).subscription.issues.length,3);
 const next=new ComicIssue(id(4),'third');next.number='3';next.language='zh';
 const other=Object.assign(new ComicIssue(id(5),'third B'),{number:'3',language:'zh-hk'});
 assert.equal(library.refresh(k,[next,other,...list],'zh',''),1);
 assert.equal(library.book(k).currentChapterIndex,2);
 assert.equal(library.book(k).subscription.unread.length,1);
 library.visit(w,other,0,2,new ComicOptions());
 assert.equal(library.book(k).subscription.unread.length,0);
 library.source('mangadex',false);
 await assert.rejects(service.detail(w),/关闭/);
 assert.equal(library.book(k).currentChapterIndex,1);
 library.source('mangadex',true);
 const bg=Object.assign(new ComicWork('bangumi','3'),{title:'样本',year:'2022',original:'Candidate'});
 assert.equal(ComicMetadata.match(w,[bg]),bg);
 assert.equal(ComicMetadata.match(w,[bg,bg]),undefined);
 bg.year='2009';assert.equal(ComicMetadata.match(w,[bg]),undefined);
 bg.authors=['QA'];assert.equal(ComicMetadata.match(w,[bg]),bg);
 q.term='空';const results=await service.search('pixiv',q);assert.equal(results.items.length,1);
 assert.equal(results.items[0].title,'云和天空');
 assert.equal(Pixiv.id('https://www.pixiv.net/artworks/42'),'42');
 assert.equal(Pixiv.id('https://www.pixiv.net@other.invalid/artworks/42'),'');
 assert.equal((await service.pix.pages('42')).length,2);
 library.follow('61','Alice');assert.equal(library.profile().artists.length,1);
 library.follow('61','Alice');assert.equal(library.profile().artists.length,0);
 const personal=PersonalLibrary.create(service.api,'komga',host+'/path/','名字','test');personal.save();
 library.source('komga',true);
 const komga=(await personal.search('',0)).items[0];
 const issues=await personal.issues('book');
 assert.equal((await personal.pages(komga,'a')).length,3);
 await personal.authorize('a');await personal.sendPage('a',1);
 assert.equal(await personal.readPage('a'),1);
 library.add(service.api,komga,issues,'','');
 PersonalLibrary.create(service.api,'komga',host+'/changed','名字','test').save();
 assert.throws(()=>service.check(komga),/另一书库/);
 const opds=PersonalLibrary.create(service.api,'kavita',host+'/opds?key=sample');opds.save();
 const entries=await opds.browse();assert.equal(entries.items.length,2);
 const stream=entries.items[0];assert.equal(stream.count,2);
 opds.remember(stream);const saved=ComicLibrary.local(stream);
 assert.equal(saved.location,'');
 assert.match((await opds.pages(saved,stream.id))[1].uri,/key=sample&page=1/);
 assert.equal(entries.items[1].title,'下一页');
 library.source('kavita',true);
 const cat=await service.directory(stream,'');library.add(service.api,stream,cat,'','');
 library.visit(stream,cat[0],1,2,new ComicOptions());
 for (const file of [JSON.stringify(L.load(ctx)),JSON.stringify(library.profile())])assert.doesNotMatch(file,/key=sample|library\.invalid|Basic |Authorization/);
 for(const bad of ['http://x.invalid','https://user:p@host/','https://x.invalid\\@evil.invalid/','https://x.invalid/../#x'])
   assert.throws(()=>ComicTransport.root(bad));
 for(const input of ['https://x.invalid/a','https://a.pximg.net/a','https://i.pximg.net/limit/p','https://i.pximg.net:443@evil.invalid/'])
   assert.throws(()=>ComicTransport.publicPicture('pixiv',input));
 assert.throws(()=>ComicTransport.same(host,host,'https://library.invalid:444/a'));
 assert.throws(()=>ComicTransport.same(host,host,'//other.invalid/key'));
 assert.throws(()=>ComicTransport.id('../key','komga'));
 const {ComicQueue}=load('comic/ComicQueue');
 const queue=new ComicQueue(service);
 assert.throws(()=>queue.enqueue(w,[list[0]],true),/授权/);
 assert.throws(()=>queue.enqueue(komga,issues,false),/授权/);
 const before=calls.length;
 ComicMetadata.setService('https://translate.invalid');
 await assert.rejects(service.metadata.translate(komga,true));
 await assert.rejects(service.metadata.translate(w,false));
 assert.equal(calls.length,before);
 assert.equal(await service.metadata.translate(w,true),'示例译文');
 const policy=new ComicTransport({send:async()=>({code:302,bytes:Buffer.from('')})});
 await assert.rejects(policy.load(new ComicRequest(host)),/跳转/);
 library.move(1,0);assert.equal(library.profile().sources[0].key,'pixiv');
 console.log('PASS comic adapters, restricted works, separate trials, language selection, unique metadata, tracking, stale origins, OPDS and explicit consent');
})().catch(e=>{console.error(e);process.exitCode=1}).finally(()=>ctx.cleanup());
