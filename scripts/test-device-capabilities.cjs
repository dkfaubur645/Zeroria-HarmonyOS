'use strict';
const assert = require('node:assert/strict');
const {load, kits, raw, asset} = require('./qa/runtime.cjs');
const {DataCodec} = load('data/DataCodec');
const {Fanqie, FanqieConfig} = load('data/Fanqie');
const native = kits['@kit.CryptoArchitectureKit'].cryptoFramework;
const pem = raw('catalog/public.pem').toString();
const signature = raw('catalog/source_versions.sig').toString();
const index = raw('catalog/source_versions.json');
const verify = () => DataCodec.verifyIndex(pem, signature, index);
const check = global.canIUse;
const fail = () => { throw new Error('sensitive data'); };
function withField(object, key, value, test) {
  const original = object[key];
  try { object[key] = value; test(); } finally { object[key] = original; }
}
assert.ok(verify());
const reference = DataCodec.digest('signed content');
for (const cap of ['MessageDigest', 'Key.AsymKey', 'Signature']) {
  withField(global, 'canIUse', key => !key.endsWith('.' + cap) && check(key), () => {
    assert.equal(verify(), false);
    if (cap === 'MessageDigest') assert.throws(() => DataCodec.digest('signed content'), /不支持/);
    else assert.equal(DataCodec.digest('signed content'), reference);
  });
}
for (const key of ['createMd', 'createAsyKeyGenerator', 'createVerify']) {
  for (const value of [undefined, fail]) withField(native, key, value, () => assert.equal(verify(), false));
}
withField(native, 'createMd', () => ({ digestSync: () => ({data:new Uint8Array(1)}) }),
  () => assert.throws(() => DataCodec.digest(''), /已停止校验/));
withField(native, 'createAsyKeyGenerator', () => ({convertKeySync: () => ({})}),
  () => assert.equal(verify(), false));
assert.ok(verify());
const config = new FanqieConfig();
config.endpoint = 'https://fixture.invalid';
withField(asset, 'addSync', fail, () => assert.throws(() => Fanqie.save(config),
  err => err.message.includes('未能保存') && !err.message.includes('sensitive')));
console.log('PASS platform capabilities, missing native APIs, digest length, signature and credential errors');
