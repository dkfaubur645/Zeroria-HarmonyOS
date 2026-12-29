'use strict';
// Run with node --unhandled-rejections=strict scripts/test-ui-failures.cjs.
// Only in-memory stores and UI adapters are used. Exercise the actual ArkTS methods.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require(process.env.TYPESCRIPT_PATH || 'typescript');
const {load, kits} = require('./qa/runtime.cjs');
const {UiFeedback} = load('data/UiFeedback');

function pageMethod(page, signature) {
  const filename = path.resolve(__dirname, '../entry/src/main/ets/pages', page + '.ets');
  const source = fs.readFileSync(filename, 'utf8');
  const start = source.indexOf('  private ' + signature + '(');
  const end = source.indexOf('\n  }', start);
  assert.ok(start >= 0 && end > start, signature);
  const body = 'class Host {\n' + source.slice(start, end + 4) + '\n}\nreturn new Host();';
  const output = ts.transpileModule(body, {
    compilerOptions: {module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021}
  });
  return vm.compileFunction(output.outputText, ['UiFeedback'], {filename})(UiFeedback);
}

const fail = () => { throw new Error('simulated device failure'); };
const reject = async () => fail();
const ok = async () => {};
const notices = [];
const ui = {getPromptAction: () => ({showToast: ({message}) => notices.push(message)})};

async function feedback() {
  UiFeedback.toast({getPromptAction: fail}, 'detached window');
  UiFeedback.toast(ui, 'visible');
  assert.deepEqual(notices, ['visible']);
  notices.length = 0;
  const pushed = [];
  for (const pushUrl of [fail, reject, async options => pushed.push(options.url)]) {
    UiFeedback.push({...ui, getRouter: () => ({pushUrl})}, {url: 'pages/Browser'});
  }
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(pushed, ['pages/Browser']);
  assert.equal(notices.length, 2);
  assert.ok(notices.every(text => text.includes('打开')));

  notices.length = 0;
  for (const db of [undefined, {putSync: fail}, {putSync() {}, flush: fail}, {putSync() {}, flush: reject}]) {
    assert.equal(await UiFeedback.save(ui, db, 'format', 'epub', '未保存'), false);
  }
  const writes = [];
  const db = {putSync: (key, value) => writes.push([key, value]), flush: async () => writes.push('flush')};
  assert.equal(await UiFeedback.save(ui, db, 'format', 'epub'), true);
  assert.deepEqual(writes, [['format', 'epub'], 'flush']);
  assert.deepEqual(notices, Array(4).fill('未保存'));
  console.log('PASS toast, router and preference paths handle synchronous throws and asynchronous rejections');
}

async function history() {
  const search = pageMethod('OnlineSearch', 'async clearSearchHistory');
  search.getUIContext = () => ui;
  const store = new Map();
  const remove = key => store.delete(key);
  for (const [deleteSync, flush] of [[fail, ok], [remove, fail], [remove, reject], [remove, ok]]) {
    notices.length = 0;
    store.set('history', ['before']);
    search.history = ['before'];
    search.db = {deleteSync, flush, hasSync: key => store.has(key), putSync: (k, v) => store.set(k, v)};
    await search.clearSearchHistory();
    const success = deleteSync === remove && flush === ok;
    assert.deepEqual(search.history, success ? [] : ['before']);
    assert.deepEqual(store.get('history') ?? [], search.history);
    assert.equal(notices.length, success ? 0 : 1);
  }
  let failFlush;
  search.history = ['before'];
  search.db.flush = () => new Promise((_, reject) => { failFlush = reject; });
  const pending = search.clearSearchHistory();
  store.set('history', ['new']);
  search.history = ['new'];
  failFlush(new Error('late flush failure'));
  await pending;
  assert.deepEqual(search.history, ['new']);
  assert.deepEqual(store.get('history'), search.history);
  console.log('PASS search history deletion rolls back on failure without replacing newer searches');
}

function navigation() {
  const reader = pageMethod('OnlineReader', 'navigate');
  Object.assign(reader, {controller: {loadUrl: fail}, getUIContext: () => ui,
    visitedSitePages: new Set(['old']), pages: ['original']});
  reader.navigate('test', 1, 'chapter', 'loading');
  assert.equal(reader.loading, false);
  assert.deepEqual(reader.pages, ['original']);
  assert.ok(reader.visitedSitePages.has('old'));
  const loaded = [];
  reader.controller.loadUrl = url => loaded.push(url);
  reader.navigate('page2', 1, 'append', 'loading');
  assert.equal(reader.loading, true);
  assert.equal(reader.pendingLoadKind, 'append');
  assert.ok(reader.visitedSitePages.has('old'));
  reader.navigate('chapter2', 1, 'chapter', 'loading');
  assert.equal(reader.visitedSitePages.size, 0);
  assert.deepEqual(loaded, ['page2', 'chapter2']);
  console.log('PASS detached WebView leaves chapter intact and subsequent navigation can proceed');
}

async function webAccount() {
  const {FanqieWeb} = load('data/FanqieWeb');
  let value = true;
  const db = {getSync: () => value, putSync: fail, flush: reject};
  kits['@kit.ArkData'].preferences = {getPreferencesSync: () => db};
  assert.equal(FanqieWeb.enabled({}), true);
  assert.equal(await FanqieWeb.setEnabled({},false), false);
  assert.equal(FanqieWeb.enabled({}), false);
  db.putSync = (_, saved) => { value = saved; };
  assert.equal(await FanqieWeb.setEnabled({},false), false);
  db.flush = ok;
  assert.equal(await FanqieWeb.setEnabled({},true), true);
  assert.equal(FanqieWeb.enabled({}), true);
  console.log('PASS disabling an account survives failed settings writes in the current session');
}

async function tutorial() {
  let writes = 0;
  const db = {getSync: fail, putSync: () => writes++, flush: reject};
  kits['@kit.ArkData'].preferences = {getPreferencesSync: () => db};
  const {OnboardingManager: guide} = load('data/OnboardingManager');
  assert.equal(guide.resume({}, true), undefined);
  assert.equal(writes, 0);
  guide.save({}, 'BOOKS', false);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(guide.current({}).id, 'BOOKS');
  console.log('PASS unreadable tutorial state blocks migration and preserves session progress');
}

function shelfSettings() {
  const page = pageMethod('Index','readSetting');
  assert.equal(page.readSetting('theme', 0), 0);
  page.db = {getSync: fail};
  assert.equal(page.readSetting('comicColumns', 3), 3);
  page.db = {getSync: () => 'invalid'};
  assert.equal(page.readSetting('readerVolume', false), false);
  page.db = {getSync: key => key === 'showChecklist' ? false : 5};
  assert.equal(page.readSetting('theme', 0), 5);
  assert.equal(page.readSetting('showChecklist', true), false);
  console.log('PASS shelf reads persisted values and tolerates missing, invalid or unreadable preferences');
}

(async () => {
  shelfSettings();
  await feedback();
  await history();
  navigation();
  await tutorial();
  await webAccount();
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
