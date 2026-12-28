// A byte-preserving, local-only DAV double. Never uses a saved account or the network.
const assert=require('node:assert/strict');
const {execFileSync}=require('node:child_process');
const {load,kits}=require('./runtime.cjs');
const {WebDavClient}=load('data/WebDavSyncService');
// Map the SDK's streaming transport to the existing byte-preserving DAV double.
// Only the transport is doubled. Hash checks and conditional creation run in ArkTS.
WebDavClient.prototype.stream=async function(path,file,write) {
  const fs=require('node:fs');
  const r=await this.request(write?'PUT':'GET',path,write?new Uint8Array(fs.readFileSync(file)):undefined,'','',write?'*':'');
  if (!write && r.code===200) fs.writeFileSync(file,r.data);
  return r.code;
};
const {DataCodec:C}=load('data/DataCodec');
const {CloudLedger}=load('data/CloudLedger');
const root='NovelReaderSync/',eventPath=root+'v2/events/';
const config=(name='test')=>({username:name,password:'unused-fixture',url:'https://test.invalid/A+B/'});
const python=(code,...args)=>execFileSync('python3',['-B','-c',code,...args]);
const encode=v=>C.encode(JSON.stringify(v));
kits['@kit.BasicServicesKit'].zlib={
  decompressFile:async(file,out)=>python('import sys,zipfile\nwith zipfile.ZipFile(sys.argv[1]) as z: z.extractall(sys.argv[2])',file,out)
};
class DavDouble extends WebDavClient {
  constructor(conf=config()) {
    super(conf);
    this.files=new Map();
    this.calls=[];
    this.offline=false;
    this.hide='';
    this.fail='';
    this.afterPut=null;
  }
  events() { return [...this.files.keys()].filter(k=>k.startsWith(eventPath)).map(k=>JSON.parse(C.text(this.files.get(k)))); }
  inject(event){this.files.set(eventPath+event.id+'.json',encode(event));}
  log(){ return CloudLedger.replay(this.events()); }
  async request(method,key,body,depth,destination,precondition) {
    this.calls.push([method,key]);
    if(this.offline) throw Error('offline');
    let data=new Uint8Array(0),code=200;
    if(method==='PROPFIND') {
      code=207;
      const hrefs=[key,...(depth==='1'?[...this.files.keys()].filter(k=>k.startsWith(key)&&!k.endsWith(this.hide||'!')):[])];
      data=C.encode('<d:multistatus xmlns:d="DAV:">'+hrefs.map(k=>'<d:response><d:href>/A+B/'+k+'</d:href></d:response>').join('')+'</d:multistatus>');
    } else if(method==='HEAD'||method==='MKCOL') code=method==='HEAD'?200:201;
    else if(method==='GET'){
      code=this.files.has(key)?200:404;
      if(code===200) data=this.files.get(key);
      if(this.fail==='missing'&&key.startsWith(eventPath)) code=404;
    } else if(method==='PUT') {
      assert.equal(precondition,'*','Only create immutable objects');
      assert.match(key,/^NovelReaderSync\/(v2\/events|avatars|objects)\//);
      if(this.files.has(key)||this.fail==='reject') code=412;
      else {
        if(this.fail!=='drop') this.files.set(key,body.slice());
        if(this.afterPut) this.afterPut(key);
        if(this.fail==='lost') throw Error('disconnected');
        if(this.fail==='race') code=409;
        else code=201;
      }
    } else assert.fail('unexpected DAV write '+method);
    return {code,data};
  }
}
module.exports={DavDouble,config,root,eventPath,encode};
