// Exercise actual storage services on an isolated filesystem with injected SDK errors.
'use strict';
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { load, context, fileIo, kits } = require('./qa/runtime.cjs');
const { LibraryStore: store } = load('data/LibraryStore');
const { StorageIO: io } = load('data/StorageIO');
const { ComicLibrary } = load('comic/ComicLibrary');
const { OnlineBookExporter } = load('data/OnlineBookExporter');
const { BookImporter } = load('parser/BookImporter');
const { EpubParser } = load('parser/EpubParser');
const { BookRecord, ParsedBook, ChapterRecord } = load('model/Models');

const fault = () => { throw Object.assign(new Error('private /path/to/book'), {code: 13900012}); };
function withFault(name, inject, test) {
  const original = fileIo[name];
  fileIo[name] = (...args) => inject(original, ...args);
  try { test(); } finally { fileIo[name] = original; }
}

function indexFailures(c) {
  const live = store.rootDir(c) + '/library.json';
  const snapshot = store.load(c);
  snapshot.userName = 'first';
  store.save(c, snapshot);
  snapshot.userName = 'second';
  store.save(c, snapshot);
  const original = fs.readFileSync(live);
  const revision = snapshot.revision;
  snapshot.userName = 'third';
  for (const method of ['accessSync', 'readTextSync']) {
    withFault(method, (real, path) => path === live ? fault() : real(path), () => {
      // Never downgrade to an older backup on temporary access failure.
      assert.throws(() => store.load(c), e => e.message.includes('13900012') && !e.message.includes('private'));
      assert.throws(() => store.save(c, snapshot), /13900012/);
    });
  }
  withFault('closeSync', (real, f) => { real(f); fault(); }, () => {
    assert.throws(() => store.save(c, snapshot), /关闭文件失败/);
    assert.equal(snapshot.revision, revision);
  });
  withFault('renameSync', (real, from, to) => to === live ? fault() : real(from, to), () => {
    const previous = JSON.stringify(snapshot);
    assert.throws(() => store.commit(c, snapshot, 'restore'), /13900012/);
    assert.equal(JSON.stringify(snapshot), previous);
  });
  assert.equal(fs.existsSync(live + '.tmp'), false);
  assert.equal(fs.existsSync(live + '.bak.tmp'), false);
  assert.deepEqual(fs.readFileSync(live), original);
  assert.equal(store.load(c).userName, 'second');
}

function profileFailures(c) {
  const comics = new ComicLibrary(c);
  const path = c.filesDir + '/comic-state/profile.json';
  comics.update(p => p.columns = 3);
  comics.update(p => p.columns = 4);
  const bytes = fs.readFileSync(path);
  withFault('readTextSync', (real, f) => f === path ? fault() : real(f), () => {
    assert.throws(() => comics.update(p => p.columns = 6), /13900012/);
  });
  assert.deepEqual(fs.readFileSync(path), bytes);
  fs.writeFileSync(path, '{');
  assert.equal(comics.profile().columns, 3);
  comics.update(p => p.columns = 5);
  assert.equal(comics.profile().columns, 5);
  assert.equal(JSON.parse(fs.readFileSync(path + '.bak')).columns, 3);
}

function replaceFailures(c) {
  const dir = c.cacheDir + '/media';
  fs.mkdirSync(dir);
  fs.writeFileSync(dir + '/picture.png', 'data');
  const source = c.cacheDir + '/new.epub';
  fs.writeFileSync(source, 'test');
  const book = Object.assign(new BookRecord(), {id: 'live', coverPath: 'old.png'});
  const payload = () => Object.assign(new ParsedBook(), {
    coverPath: dir + '/picture.png',
    chapters: [Object.assign(new ChapterRecord('test', 'text'), {images: [dir + '/picture.png']})]
  });
  const replace = () => BookImporter.updateExistingBook(c, book, payload(), source, 'epub', dir);
  const old = JSON.stringify(book);
  withFault('copyFileSync', (_, from, to) => fs.writeFileSync(to, ''), () => {
    assert.throws(replace, /未完整复制/);
  });
  withFault('writeSync', fault, () => assert.throws(replace, /13900012/));
  assert.equal(JSON.stringify(book), old);
  assert.deepEqual(fs.readdirSync(store.bookDirectory(c, book.id)), []);
  replace();
  const picture = store.loadChapters(book)[0].images[0];
  assert.equal(picture, book.coverPath);
  assert.ok(picture.startsWith(store.bookDirectory(c, book.id) + '/'));
  assert.equal(fs.readFileSync(picture, 'utf8'), 'data');
}

async function transferFailures(c) {
  const original = fileIo.writeSync;
  fileIo.writeSync = () => 1;
  try {
    await assert.rejects(OnlineBookExporter.write(c.cacheDir, 'test', 'author', '', [], 'txt'), /不完整/);
  } finally { fileIo.writeSync = original; }
  const dir = c.cacheDir + '/unpack';
  const epub = await OnlineBookExporter.write(c.cacheDir, 'test', 'author', '', [new ChapterRecord('章', '文')], 'epub');
  const services = kits['@kit.BasicServicesKit'];
  const zlib = services.zlib;
  services.zlib = {decompressFile: async () => { fs.writeFileSync(dir + '/part', '1'); fault(); }};
  try {
    await assert.rejects(EpubParser.parse(epub, dir, ''), /13900012/);
    assert.equal(fs.existsSync(dir), false);
  } finally { services.zlib = zlib; }
  let fd;
  await assert.rejects(io.usingAsync(epub, fileIo.OpenMode.READ_ONLY, async file => {
    fd = file.fd;
    await Promise.resolve();
    assert.ok(fs.fstatSync(fd).size > 0);
    fault();
  }), /13900012/);
  assert.throws(() => fs.fstatSync(fd), {code: 'EBADF'});
}

const c = context();
(async () => {
  try {
    indexFailures(c);
    profileFailures(c);
    replaceFailures(c);
    await transferFailures(c);
    console.log('PASS transient read errors, close failure, rollback, profile backup, staged replacement, short write and failed extraction');
  } finally { c.cleanup(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
