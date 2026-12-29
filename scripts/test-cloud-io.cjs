'use strict';
// All credentials, directories and remote calls live in the in-memory QA adapters.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { context, load, kits, fileIo, fixture } = require('./qa/runtime.cjs');
const { config, DavDouble, root } = require('./qa/dav.cjs');
const { WebDavSyncService } = load('data/WebDavSyncService');
const { CloudDav } = load('data/CloudDav');
const { CloudSession, CloudAction } = load('data/CloudSession');
const { CloudIdentity } = load('data/CloudIdentity');
const { DataCodec } = load('data/DataCodec');
const { ArchiveTransfer } = load('data/ArchiveTransfer');
const { BackupService } = load('data/BackupService');
const { LibraryStore } = load('data/LibraryStore');

const c = context(), service = new WebDavSyncService(c);
const fail = () => { throw Object.assign(new Error('private-file-or-account'), { code: 13900013 }); };
async function fault(method, replacement, test) {
  const normal = fileIo[method];
  fileIo[method] = replacement;
  try { await test(); } finally { fileIo[method] = normal; }
}
async function run() {
  LibraryStore.ensureDirectory(LibraryStore.rootDir(c));
  const prefs = LibraryStore.rootDir(c) + '/webdav.json';
  fs.writeFileSync(prefs, '{"password":private-file-or-account}');
  assert.throws(() => service.loadConfig(), /配置无法读取/);
  assert.equal(fs.readFileSync(prefs,'utf8'), '{"password":private-file-or-account}');
  await fault('accessSync', fail, () => assert.throws(() => service.loadConfig(),
    e => e.message.includes('13900013') && !e.message.includes('private-file-or-account')));
  assert.throws(() => CloudIdentity.base({ ...config(), url:'https://host:wrong-port' }), /解析/);
  console.log('OK unreadable configuration remains in place, invalid URL and OS errors omit account details');

  const file = c.cacheDir + '/stage';
  const payload = DataCodec.encode('A中文🚀B');
  service.writeBytes(file, payload.subarray(1, payload.length - 1));
  assert.equal(DataCodec.text(service.readBytes(file)), '中文🚀');
  assert.throws(() => service.readBytes(file, 2), /大小超出/);
  await fault('readSync', () => 1, () => {
    assert.throws(() => service.readBytes(file), /不完整/);
    assert.throws(() => BackupService.readUriText(file), /不完整/);
  });
  await fault('writeSync', () => 1, () => assert.throws(() => service.writeText(file,'中文'), /不完整/));
  const close = fileIo.closeSync;
  const rejectClose = handle => { close(handle); fail(); };
  await fault('closeSync', rejectClose, () => assert.throws(() => service.writeBytes(file,payload), /13900013/));
  console.log('OK byte slices, bounded reads, truncated backup and text writes, late close error');

  const dav = new DavDouble(), folder = c.cacheDir + '/events';
  const cache = new CloudDav(dav,folder);
  dav.inject(fixture('cloud.json')[0]);
  await cache.open();
  const index = folder + '/digests.json';
  for (const invalid of ['{', '[]', '{"untrusted":""}']) {
    fs.writeFileSync(index,invalid);
    await assert.rejects(cache.open(true,false), /同步索引/);
    assert.equal(fs.readFileSync(index,'utf8'), invalid);
  }
  assert.ok(dav.calls.every(([m]) => m === 'PROPFIND' || m === 'GET'));
  const server = new DavDouble(), account = config('isolated');
  const peer = () => new CloudSession(c,account,server,() => true);
  const me = (await peer().run(new CloudAction('enable'))).me;
  const own = LibraryStore.rootDir(c) + '/cloud/' + CloudIdentity.account(account) + '/' + me;
  const before = server.events();
  fs.writeFileSync(own+'.pending','{');
  await assert.rejects(peer().run(new CloudAction('device')), /待发记录/);
  assert.equal(fs.readFileSync(own+'.pending','utf8'),'{');
  fs.writeFileSync(own+'.json','{');
  await assert.rejects(peer().run(new CloudAction('sync')), /同步记录/);
  assert.deepEqual(server.events(),before);
  console.log('OK corrupt digest index, outbox and local state block new writes');

  const original = c.cacheDir + '/original.zip';
  fs.writeFileSync(original,'original');
  const bytes = DataCodec.encode('valid archive payload'), digest = DataCodec.hash(bytes);
  server.files.set(root+'objects/'+digest+'.zip',bytes);
  await fault('renameSync', fail, () => assert.rejects(server.fetchArchive(digest,original), /13900013/));
  assert.equal(fs.readFileSync(original,'utf8'),'original');
  assert.ok(!fs.readdirSync(c.cacheDir).some(p => p.startsWith('original.zip.')));
  const kit = kits['@kit.RemoteCommunicationKit'];
  kit.rcp = { createSession: fail };
  const transfer = new ArchiveTransfer();
  const stream = () => transfer.transfer('https://test.invalid/archive','unused',file,false);
  await assert.rejects(stream(), /传输会话/);
  let closed = 0;
  kit.rcp.Request = class {};
  kit.rcp.createSession = () => ({
    async fetch(req) { req.destination(bytes.buffer); return { statusCode:200 }; },
    close() { closed++; }
  });
  await fault('closeSync', rejectClose, () => assert.rejects(stream(), /13900013/));
  assert.equal(closed,1);
  transfer.cancel();
  await assert.rejects(stream(), /取消/);
  console.log('OK failed archive promotion preserves original, transfer session errors and cancellation propagate');
}
run().catch(error => { console.error(error); process.exitCode=1; }).finally(() => c.cleanup());
