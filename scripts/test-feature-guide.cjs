'use strict';
const assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path'),vm=require('node:vm');
const ts=require(process.env.TYPESCRIPT_PATH||'typescript');
const {load,kits}=require('./qa/runtime.cjs');
const db=new Map(),ctx={};
kits['@kit.ArkData'].preferences={
  getPreferencesSync:(_ctx,opts)=>{
    assert.equal(opts.name,'onboarding');
    return {getSync:(key,other)=>db.has(key)?db.get(key):other,putSync:(key,v)=>db.set(key,v),flush:async()=>{}};
  }
};
const {OnboardingManager:G}=load('data/OnboardingManager');
const {FeatureGuide:F}=load('data/FeatureGuide');
const file=path.resolve(__dirname,'../entry/src/main/ets/pages/Index.ets');
const src=fs.readFileSync(file,'utf8');
const logic=src.slice(src.indexOf('  private leaveLesson():'),src.indexOf('  private clearAvatar():'));
assert.ok(logic.includes('advanceOnboarding'));
const {outputText}=ts.transpileModule('class Host {\n'+logic+'\n}\nreturn Host;',{
  compilerOptions:{target:ts.ScriptTarget.ES2021,module:ts.ModuleKind.CommonJS}
});
const Host=vm.compileFunction(outputText,['FeatureGuide','OnboardingManager','UiFeedback'],{filename:file})(F,G,load('data/UiFeedback').UiFeedback);
function host(hasBook=false) {
  return Object.assign(new Host(),{
    page:'shelf',appInForeground:true,context:()=>ctx,getUIContext:()=>({getPromptAction:()=>({showToast:()=>{}})}),isComicBook:()=>true,stopAutoCloud:()=>{},
    openLesson(step){ this.lesson=true; this.page='reader'; this.presentGuide(step); },
    scheduleCloud:()=>{},syncOnboardingContext:()=>{},closeUtility:()=>{},hasReadableTextBook:()=>hasBook
  });
}
function visit(h){
  const seen=[];
  while(h.onboardingVisible) {
    seen.push(h.onboardingStep.id);assert.ok(seen.length<=44);
    h.advanceOnboarding();
  }
  return seen;
}
const main=F.ITEMS.filter(item=>item.topic!=='comic').map(item=>item.id);
const comic=F.ITEMS.filter(item=>item.topic==='comic').map(item=>item.id);
assert.ok(main.length>=8);
assert.deepEqual(comic,['ADD_BARS','ADD_PAGES','ADD_MODE','ADD_COMIC_SETTINGS','ADD_THUMBS']);
const targetIds=F.ITEMS.filter(x=>x.topic==='comic').map(x=>x.target);
assert.deepEqual(targetIds,['guide_comic_center','guide_comic_slider','guide_comic_mode','guide_comic_settings','guide_comic_contents']);
assert.equal(new Set(main.concat(comic)).size,main.length+comic.length);
db.clear();
const fresh=host();
fresh.presentGuide(G.resume(ctx,false)??F.pending(ctx));
const seen=visit(fresh);
assert.deepEqual(seen.slice(0,19),G.STEPS.slice(0,19).map(step=>step.id));
assert.deepEqual(seen.slice(19,23),['MENU','CATALOG','BOOKMARK','SETTINGS']);
assert.deepEqual(seen.slice(23),main);assert.equal(fresh.readerSessionStartedAt,0);assert.equal(fresh.page,'shelf');
assert.equal(F.pending(ctx),undefined);
assert.equal(G.deferredReader(ctx),undefined);
fresh.replayOnboarding('reader');assert.equal(fresh.lesson,true);
assert.equal(G.deferredReader(ctx).id,'MENU');
fresh.presentGuide(G.deferredReader(ctx));
assert.equal(fresh.readerSessionStartedAt,0);
fresh.advanceOnboarding();
assert.equal(fresh.onboardingVisible,true);
assert.equal(G.deferredReader(ctx).id,'CATALOG');
fresh.dismissGuide();
assert.equal(G.resume(ctx,true),undefined);
const resumed=host(true);resumed.page='reader';
resumed.presentGuide(G.deferredReader(ctx));
assert.deepEqual(visit(resumed),['CATALOG','BOOKMARK','SETTINGS']);
assert.equal(G.deferredReader(ctx),undefined);
assert.ok(resumed.readerSessionStartedAt>0);
console.log('OK fresh continuous introduction + new features, standalone lesson and restart within the reader guide');
for(const version of [0,1,2]){
  db.clear();db.set('tutorialVersion',version);db.set('tutorialStep','');db.set('readerOpened',true);
  const old=host(true);
  old.presentGuide(G.resume(ctx,true)??F.pending(ctx));
  assert.equal(old.onboardingStep.id,main[0]);
  old.advanceOnboarding();old.advanceOnboarding();old.retreatOnboarding();old.dismissGuide();
  assert.equal(F.pending(ctx).id,main[1]);
  old.presentGuide(F.pending(ctx));assert.deepEqual(visit(old),main.slice(1));
  assert.equal(F.pending(ctx),undefined);assert.equal(G.hasOpenedReader(ctx),true);
  assert.equal(G.deferredReader(ctx),undefined);
}
db.set('tutorialStep','SEARCH');assert.equal(G.resume(ctx,true).id,'SEARCH');
db.set('tutorialStep','BOOKMARK');assert.equal(G.resume(ctx,true),undefined);
assert.equal(G.deferredReader(ctx).id,'BOOKMARK');G.skip(ctx);
console.log('OK upgraded readers only see changes, interrupted v2 tours continue and existing visit flags survive');
const reader=host(true);reader.page='reader';reader.comicIntro();
assert.equal(reader.onboardingStep.id,comic[0]);reader.advanceOnboarding();reader.dismissGuide();
assert.equal(F.pending(ctx,true).id,comic[1]);
const other=host(true);other.page='reader';other.comicIntro();
assert.deepEqual(visit(other),comic.slice(1));
assert.equal(F.pending(ctx,true),undefined);
assert.equal(F.pending(ctx),undefined);
other.replayOnboarding('comic');assert.equal(F.pending(ctx,true).id,comic[0]);
F.skip(ctx,true);
for(const topic of ['shelf','novel','manga','cloud']){
  const h=host(true);h.replayOnboarding(topic);
  assert.deepEqual(visit(h),F.ITEMS.filter(i=>i.topic===topic).map(i=>i.id));
  assert.equal(F.pending(ctx),undefined);
}
const first=host();first.replayOnboarding('intro');assert.equal(first.onboardingStep.id,'NAV');
first.skipOnboarding();assert.equal(G.resume(ctx,true),undefined);assert.equal(F.pending(ctx),undefined);
const prior=JSON.parse(db.get('features.main'));prior.done=prior.done.filter(id=>id!==main[2]);db.set('features.main',JSON.stringify(prior));
assert.equal(F.pending(ctx).id,main[2]);assert.equal(F.pending(ctx).sectionTotal,1);
F.skip(ctx);assert.equal(F.pending(ctx),undefined);
db.set('features.comic','{');assert.equal(F.pending(ctx,true).id,comic[0]);
assert.equal(F.pending(ctx),undefined);
console.log('OK local and online comics share a separate cursor, per-topic replay, skip, newly introduced steps, corrupt cursor recovery');
