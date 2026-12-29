// Host adapters for running the real ArkTS services against isolated files.
const fs = require('node:fs'), os = require('node:os'), path = require('node:path');
const crypto = require('node:crypto');
const ts = require(process.env.TYPESCRIPT_PATH || 'typescript');
const root = path.resolve(__dirname, '../../entry/src/main');
const raw = file => fs.readFileSync(path.join(root, 'resources/rawfile',file));
const fixture = file => JSON.parse(fs.readFileSync(path.join(__dirname,'../fixtures',file),'utf8'));
function context() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(),'zeroria-test-'));
  fs.mkdirSync(path.join(dir,'cache'));
  return {filesDir:dir,cacheDir:path.join(dir,'cache'),resourceManager:{getRawFileContentSync:raw,getRawFileContent:async f=>raw(f)},
    cleanup(){ fs.rmSync(dir,{recursive:true,force:true}); }};
}
const fileIo = {
  OpenMode:{CREATE:1,WRITE_ONLY:2,TRUNC:4,READ_ONLY:8,READ_WRITE:16},
  accessSync:fs.existsSync, mkdirSync:(p,r)=>fs.mkdirSync(p,{recursive:r}),readTextSync:p=>fs.readFileSync(p,'utf8'),
  openSync:(p,m)=>({fd:fs.openSync(p,m&8?'r':m&16?'r+':'w')}),
  writeSync:(fd,v)=>{
    if (typeof v!=='string' && !(v instanceof ArrayBuffer)) throw Error('CoreFileKit requires a string or ArrayBuffer');
    return fs.writeSync(fd,typeof v==='string'?v:Buffer.from(v));
  },
  readSync:(fd,b,opts)=>fs.readSync(fd,Buffer.from(b),0,opts?.length??b.byteLength,opts?.offset??null),
  fsyncSync:fs.fsyncSync, closeSync:f=>fs.closeSync(f.fd??f),statSync:p=>typeof p==='number'?fs.fstatSync(p):fs.statSync(p),
  lstatSync:fs.lstatSync,listFileSync:fs.readdirSync,copyFileSync:fs.copyFileSync,renameSync:fs.renameSync,unlinkSync:fs.unlinkSync,rmdirSync:fs.rmdirSync
};
// Only advertise the crypto operations implemented by this host adapter.
const capabilities = new Set(['MessageDigest','Key.AsymKey','Signature'].map(name =>
  'SystemCapability.Security.CryptoFramework.' + name));
global.canIUse = name => capabilities.has(name);
const app = new Map();
global.AppStorage ??= {get:k=>app.get(k),setOrCreate:(k,v)=>app.set(k,v)};
const store = new Map();
const alias=q=>Buffer.from(q.get(1)).toString();
const asset={
  Tag:{ALIAS:1,SECRET:2,RETURN_TYPE:3,ACCESSIBILITY:4,CONFLICT_RESOLUTION:5},
  ReturnType:{ALL:0},Accessibility:{DEVICE_FIRST_UNLOCKED:1},ConflictResolution:{OVERWRITE:0},ErrorCode:{NOT_FOUND:24000002},
  querySync:q=>store.has(alias(q))?[store.get(alias(q))]:[],
  addSync:q=>store.set(alias(q),q),removeSync:q=>store.delete(alias(q))
};
const kits={
  '@kit.RemoteCommunicationKit':{},
  '@kit.NotificationKit':{},'@kit.AbilityKit':{},'@kit.ArkData':{},'@kit.ArkWeb':{},'@kit.NetworkKit':{},'@kit.ImageKit':{},
  '@kit.BasicServicesKit':{},'@kit.BackgroundTasksKit':{},'@kit.AssetStoreKit':{asset},
  '@kit.CoreFileKit': {fileIo,statfs:{getFreeSizeSync:()=>2**38},hash:{hash:async p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex')}},
  '@kit.ArkTS':{url:{URL:{parseURL:(s,b)=>new URL(s,b)}},util:{TextDecoder:{create:enc=>({decodeToString:b=>new TextDecoder(enc).decode(b)})},
    TextEncoder:class{ encodeInto(s){return new TextEncoder().encode(s)} },
    Base64Helper:class{ decodeSync(s){return Buffer.from(s,'base64')} encodeToStringSync(b){return Buffer.from(b).toString('base64')} },
    generateRandomUUID:()=>crypto.randomUUID()}},
  '@kit.LocalizationKit': { i18n:{} },
  '@kit.CryptoArchitectureKit':{cryptoFramework:{
    createMd:alg=>{const md=crypto.createHash(alg);return {updateSync:v=>md.update(v.data),digestSync:()=>({data:md.digest()})}},
    createAsyKeyGenerator:()=>({convertKeySync:({data})=>({pubKey:crypto.createPublicKey({key:data,type:'spki',format:'der'})})}),
    createVerify:()=>{let key;return{initSync:k=>key=k,verifySync:(m,sig)=>crypto.verify('sha256',m.data,key,sig.data)}}
  }}
};
const loaded=new Map();
function load(name) {
  const file=path.resolve(root,'ets',/\.e?ts$/.test(name)?name:name+(fs.existsSync(path.resolve(root,'ets',name+'.ets'))?'.ets':'.ts'));
  if(loaded.has(file))return loaded.get(file).exports;
  const output=ts.transpileModule(fs.readFileSync(file,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2021}}).outputText;
  const module={exports:{}};
  loaded.set(file,module);
  const localRequire=id=>id.startsWith('.')?load(path.resolve(path.dirname(file),id)):kits[id]??require(id);
  const run = require('node:vm').compileFunction(output,['require','module','exports'],{filename:file});
  run(localRequire,module,module.exports);
  return module.exports;
}
module.exports={load,raw,context,kits,fileIo,asset,fixture};
