'use strict';
// Release checks never open an external app, retrieve an attachment or send a device identifier.
const assert=require('node:assert/strict');
const {load,kits}=require('./qa/runtime.cjs');
const info={name:'com.wjnocal.novelreader',versionName:'1.3.20',
  appInfo:{debug:true,appDistributionType:'app_gallery',appProvisionType:'debug'},
  signatureInfo:{fingerprint:'must-remain-local'}};
kits['@kit.AbilityKit'].bundleManager={BundleFlag:{GET_BUNDLE_INFO_WITH_APPLICATION:1,
  GET_BUNDLE_INFO_WITH_SIGNATURE_INFO:128},getBundleInfoForSelfSync(flags){assert.equal(flags,129);return info;}};
kits['@kit.BasicServicesKit'].deviceInfo={sdkApiVersion:26};
const endpoint='https://api.github.com/repos/wjnocal/Zeroria-HarmonyOS/releases/latest';
const releases='https://github.com/wjnocal/Zeroria-HarmonyOS/releases';
const enc=v=>new TextEncoder().encode(typeof v==='string'?v:JSON.stringify(v));
function asset(name){return {name,size:1024,browser_download_url:releases+'/download/v1.3.0/'+name};}
const metadata={tag_name:'v1.3.0',draft:false,prerelease:false,html_url:releases+'/tag/v1.3.0',
  name:'Zeroria 1.3.0',assets:[asset('Zeroria-HarmonyOS-v1.3.0-unsigned.hap'),asset('wrong.apk')],
  body:'## 示例\n[查看](https://example.invalid/redirect)\n<img src=https://example.invalid/img>\n**内容**\u202e'};
let code=200, made=0,destroyed=0;
kits['@kit.NetworkKit'].http={RequestMethod:{GET:'GET'},HttpDataType:{ARRAY_BUFFER:2},createHttp(){
  made++;
  return {
    request(url,opts){
      assert.equal(url,endpoint);assert.equal(opts.method,'GET');assert.equal(opts.maxRedirects,0);
      assert.deepEqual(Object.keys(opts.header).sort(),['Accept','User-Agent']);
      assert.equal(opts.usingCache,false);
      assert.ok(!/fingerprint|must-remain|cookie|password|authorization|1\.3\.20/i.test(JSON.stringify(opts)));
      if(code==='hang')return new Promise(()=>{});
      if(code==='offline')return Promise.reject(Error('https://private.invalid/token'));
      return Promise.resolve({responseCode:code,result:enc(metadata).buffer});
    },destroy(){destroyed++;}
  };
}};
const {InstalledBuild:I,HarmonyReleases:R}=load('data/HarmonyReleases');
const local=I.read();
const parse=(patch={},current=local)=>R.parse(enc({...metadata,...patch}),current);
async function main(){
  assert.equal(local.version,'1.3.20');assert.equal(local.channel,'调试版');assert.equal(local.signed,true);
  assert.ok(!JSON.stringify(local).includes('must-remain-local'));
  assert.equal(R.compare('1.3.11','v1.3.9'),1);assert.equal(R.compare('v1.4.0','1.3.92'),1);
  assert.equal(R.compare('1.2.3','v1.2.3'),0);assert.equal(R.compare('0.9.0','1.0.0'),-1);
  for(const value of ['4.229','v1.3.01','1.3.2-beta','v1.3.0/extra','1.2.3 ','1.2.99999999']) assert.throws(()=>R.compare('1.2.3',value));
  assert.equal(parse().unsigned,true);
  assert.match(parse().message,/无需降级/);assert.match(parse().help,/未签名/);
  assert.match(parse({},{...local,version:'1.3.0'}).message,/最新/);
  assert.equal(parse({},{...local,version:'1.2.5'}).newer,true);
  const v2File='Zeroria-HarmonyOS-v2.0.0-unsigned.hap';
  const v2={tag_name:'v2.0.0',name:'Zeroria 2.0.0',html_url:releases+'/tag/v2.0.0',
    assets:[{name:v2File,size:1024,browser_download_url:releases+'/download/v2.0.0/'+v2File}]};
  for(const version of ['1.3.0','1.3.47']){
    const update=parse(v2,{...local,version});
    assert.equal(update.newer,true);
    assert.equal(update.unsigned,true);
    assert.match(update.help,/未签名/);
  }
  assert.equal(parse(v2,{...local,version:'2.0.0'}).newer,false);
  assert.equal(parse({},{...local,version:''}).newer,false);
  assert.equal(parse().link,metadata.html_url);
  assert.ok(!/https|<img|\u202e/.test(parse().notes));
  assert.ok(parse({body:'长'.repeat(70000)}).notes.length<6500);
  assert.match(parse({assets:[asset('Zeroria-HarmonyOS-v1.3.0-signed.hap')]}).help,/未核验/);
  for(const file of [asset('zeroria.apk'),asset('Zeroria-HarmonyOS-v2.0.0.hap'),asset('not-a-release.hap'),
    {...metadata.assets[0],browser_download_url:'https://example.invalid/payload'}]) {
    assert.equal(parse({assets:[file]}).unsigned,false);assert.match(parse({assets:[file]}).help,/没有识别/);
  }
  info.appInfo={appDistributionType:'app_gallery',appProvisionType:'release'};
  assert.match(parse({},I.read()).help,/应用市场/);
  info.name='different.package';assert.equal(I.read().version,'');
  for(const patch of [{draft:true},{prerelease:true},{html_url:releases+'/tag/v2.1.3'},
    {html_url:'https://example.invalid/release'},{assets:null},{tag_name:'../1.3.0'}])assert.throws(()=>parse(patch));
  assert.throws(()=>R.parse(new Uint8Array(R.LIMIT+1),local));
  console.log('OK numeric releases, distribution and unsigned HAP guidance, fixed origins, inert text, no APK or misleading update');
  const client=new R();
  assert.equal((await client.check(local)).version,'1.3.0');
  for(const [status,pattern] of [[403,/限制/],[429,/限制/],[404,/暂未找到/],[302,/无法读取/],[503,/无法读取/],['offline',/网络/]]){
    code=status;
    await assert.rejects(client.check(local),e=>pattern.test(e.message)&&!e.message.includes('private.invalid'));
  }
  code='hang';
  const stale=client.check(local);
  code=200;
  const next=client.check(local);
  await assert.rejects(stale,/取消/);assert.equal((await next).version,'1.3.0');
  code='hang';const pending=client.check(local);client.cancel();
  await assert.rejects(pending,/取消/);
  const oldTimer=global.setTimeout;
  try{
    global.setTimeout=(callback)=>oldTimer(callback,4);
    await assert.rejects(client.check(local),/网络/);
  } finally {global.setTimeout=oldTimer;}
  assert.equal(made,destroyed);
  console.log('OK anonymous request only, errors and rate limits, replacement, cancellation, timeouts and cleanup');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
