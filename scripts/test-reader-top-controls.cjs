// Keep the shared reader chrome independent of the main navigation material.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8').replace(/\r\n/g, '\n');
const source = read('entry/src/main/ets/pages/Index.ets');
const ability = read('entry/src/main/ets/entryability/EntryAbility.ets');
const material = read('entry/src/main/ets/components/ReaderControlMaterial.ets');
const top = source.split('private ReaderTopControls() {')[1].split('private toggleComicFavorite(')[0];
const chrome = read('entry/src/main/ets/components/ReaderChrome.ets');
const header = chrome.split('export struct ReaderTopBar')[1].split('export struct ReaderTray')[0];
let checks = 0;
const test = (name, callback) => { callback(); checks++; console.log(`PASS ${name}`); };
const method = (name) => {
  const match = source.match(new RegExp(`private ${name}\\(\\): number \\{([\\s\\S]*?)\\n  \\}`));
  assert.ok(match, name);
  return vm.runInNewContext(`(function() {${match[1]}\n})`);
};

test('API 26 is targeted while the API 23 installation minimum is preserved', () => {
  assert.match(read('build-profile.json5'), /"targetSdkVersion": "26\.0\.0"/);
  assert.match(read('build-profile.json5'), /"compatibleSdkVersion": "6\.1\.0\(23\)"/);
  for (const file of ['oh-package.json5', 'hvigor/hvigor-config.json5']) {
    assert.match(read(file), /"modelVersion": "26\.0\.0"/);
  }
});

test('only main navigation requests immersive material, all readers use the Android dark panel', () => {
  const readers = [source.split('private ReaderTopControls() {')[1], chrome, read('entry/src/main/ets/pages/OnlineReader.ets'),
    read('entry/src/main/ets/components/OnlineComicReader.ets')];
  for (const item of readers) assert.doesNotMatch(item, /navigationGlass|barFloatingStyle|systemMaterial|HdsTabs|ImmersiveMaterial/);
  assert.match(source, /new ReaderControlMaterial\(true\)/);
  assert.equal((source.match(/systemMaterial: this\.navigationGlass\.getMaterial\(\)/g) || []).length,1);
  assert.match(header, /backgroundColor\(InkTheme\.panel\(this\.tint\)\)/);
  assert.match(top, /ReaderTopBar\(\{/);
  assert.match(readers[2], /ReaderTopBar\(\{/);
});

test('chapter title stays centered between equal back target and trailing gutter', () => {
  assert.match(header, /InkIcon\(\{symbol:10, side:24/);
  assert.match(header, /width\(48\)\.height\(48\)/);
  assert.match(header, /Blank\(\)\.width\(48\)/);
  assert.match(header, /Text\(this\.title\)[\s\S]*?\.layoutWeight\(1\)\.textAlign\(TextAlign\.Center\)\.maxLines\(1\).*TextOverflow\.Ellipsis/);
  assert.match(top, /this\.currentBookTitle\(\) : this\.currentChapter\(\)\.title/);
  assert.match(header, /\.accessibilityText\(this\.backLabel\)\.onClick\(\(\) => this\.back\(\)\)/);
  assert.equal((header.match(/\.onClick\(/g)||[]).length,1);
});

test('controls and pagination react to the actual camera inset in pixels, including window changes', () => {
  const position = method('readerControlsTop');
  const reader = { readerTopInsetPx: 150, getUIContext: () => ({ px2vp: (value) => value / 3 }) };
  assert.equal(position.call(reader), 58);
  reader.readerTopInsetPx = 0;
  assert.equal(position.call(reader), 32);
  assert.match(ability, /getWindowAvoidArea\(window\.AvoidAreaType\.TYPE_CUTOUT\)/);
  assert.match(ability, /cutout\.top \+ cutout\.height/);
  assert.match(ability, /on\('avoidAreaChange', this\.onAvoidAreaChanged\)/);
  assert.match(ability, /off\('avoidAreaChange', this\.onAvoidAreaChanged\)/);
  assert.match(source, /@Watch\('onReaderTopInsetChanged'\)/);
  assert.match(source, /private onReaderTopInsetChanged[\s\S]*?this\.rebuildReaderPages\(\)/);
  assert.match(source, /private readerSafeTop[\s\S]*?this\.readerControlsTop\(\) \+ 12/);
});

test('menus overlay the book without reserving button height or repaginating on visibility changes', () => {
  const safeTop = method('readerSafeTop');
  for (const controlsTop of [32, 48, 64, 80]) {
    const reader = { readerControlsTop: () => controlsTop, readerTextSize: 19,
      readerLineHeight: 1.65, readerPageMargin: 22 };
    const padding = safeTop.call(reader);
    const expected = Math.max(52, controlsTop + 12, Math.round(19 * 1.65 + 22));
    assert.equal(padding, expected);
    assert.ok(padding < controlsTop + 48);
  }
  const paddingSource = source.split('private readerSafeTop(): number {')[1].split('private onReaderTopInsetChanged')[0];
  assert.doesNotMatch(paddingSource, /readerControlsVisible|readerControlsProgress/);
  assert.match(source, /usableHeight = Math\.max\(240, this\.readerViewportHeight - this\.readerSafeTop\(\) - 66\)/);
  assert.match(source, /top: this\.readerSafeTop\(\), bottom: 60/);
});

test('overlay follows the Android 20dp motion and rejects touches when hidden', () => {
  assert.match(top, /this\.readerControlsVisible \? HitTestMode\.Default : HitTestMode\.None/);
  assert.match(top, /this\.readerControlsVisible \? 'auto' : 'no-hide-descendants'/);
  assert.match(top, /\.opacity\(this\.readerControlsProgress\)/);
  assert.match(top, /\(this\.readerControlsProgress - 1\) \* 20/);
  assert.match(top, /if \(this\.readerControlsVisible\) this\.closeReader\(\)/);
  assert.match(source, /duration: this\.readerControlsVisible \? 190 : 140/);
});

const loadMaterial = (api, supported = true, disabled = false, broken = false) => {
  let queried = 0;
  const transformed = material.replace(/^import.*\n/gm, '')
    .replace('export class ReaderControlMaterial', 'class ReaderControlMaterial')
    .replace('private material', 'material')
    .replace(/: uiMaterial\.ImmersiveMaterial \| undefined/g, '')
    .replace('interactive: boolean', 'interactive')
    .replace('instance: CommonAttribute', 'instance').replace('): void {', ') {');
  const native = {
    isImmersiveMaterialSupported: () => {
      queried++;
      if (broken) throw new Error('unavailable');
      return supported;
    },
    getMaterialInfo: () => ({ state: disabled ? 2 : 0 }),
    MaterialState: { DISABLE: 2 },
    ImmersiveStyle: { ULTRA_THIN: 0 },
    ImmersiveMaterial: class { constructor(options) { this.options = options; } }
  };
  const Material = vm.runInNewContext(`${transformed}\nReaderControlMaterial`, {
    deviceInfo: { sdkApiVersion: api }, uiMaterial: api >= 26 ? native : undefined,
    $r: (name) => name, console: { warn: () => {} }
  });
  return { Material, queries: () => queried };
};

test('HarmonyOS 7 supplies genuine ultra-thin material with the requested native interaction options', () => {
  const { Material } = loadMaterial(26);
  for (const interactive of [true, false]) {
    const rendered = new Material(interactive).getMaterial();
    assert.equal(rendered.options.style, 0);
    assert.equal(rendered.options.colorInvert, true);
    assert.equal(rendered.options.interactive, interactive);
    assert.equal(rendered.options.lightEffect === null, !interactive);
  }
});

test('older systems never access the API 26 module on the main navigation', () => {
  for (const api of [23, 24, 25]) {
    const { Material, queries } = loadMaterial(api);
    const rendered = new Material(true).getMaterial();
    assert.equal(queries(), 0);
    assert.equal(rendered, undefined);
  }
  assert.match(source, /if \(deviceInfo\.apiAvailable\('26\.0\.0'\)\)/);
});

test('disabled, unsupported, and failed material capabilities retain a readable themed fallback', () => {
  for (const capabilities of [[false, false, false], [true, true, false], [true, false, true]]) {
    const { Material } = loadMaterial(26, ...capabilities);
    assert.equal(new Material(false).getMaterial(), undefined);
  }
});

console.log(`${checks} reader top control checks passed.`);
