"""Stage a disposable, isolated phone regression build. Never installs or modifies the working tree."""
from pathlib import Path
import json
import comic_fixtures
import os
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / 'scripts/qa/build/parity-check/qa'
if DEST.is_symlink() or DEST.resolve() != DEST:
    sys.exit('Invalid staging directory')
DEST.mkdir(parents=True,exist_ok=True)
def ignored(folder, names):
    return [item for item in names if item in ('build','.hvigor','.git','.idea','scripts','.sign','.cxx','docs')]
for path in ['entry','AppScope','hvigor','oh_modules']:
    if (DEST/path).exists():
        shutil.rmtree(DEST/path)
    shutil.copytree(ROOT/path, DEST/path, symlinks=True, ignore=ignored)
for path in ['build-profile.json5','hvigorfile.ts','oh-package.json5','oh-package-lock.json5','code-linter.json5','local.properties']:
    if (ROOT/path).exists(): shutil.copy2(ROOT/path,DEST/path)
if not (DEST/'.sign').exists():
    (DEST/'.sign').symlink_to(ROOT/'.sign',target_is_directory=True)
ets = DEST/'entry/src/main/ets'
# Prevent access to daily books, private accounts, preferences or downloaded pages.
for f in list(ets.rglob('*.ets')) + list(ets.rglob('*.ts')):
    t = f.read_text()
    t = re.sub(r'\b((?:this\.)?context(?:\(\))?\.(?:filesDir|cacheDir))\b',r"(\1 + '/qa_parity')", t)
    t = re.sub(r"(getPreferencesSync\(.*?\{\s*name:\s*)", r"\1'qa_' + ", t)
    t = t.replace("return webview.WebCookieManager.fetchCookieSync(url, false);","return '';")
    t = t.replace("'novelreader.fanqie.v1'", "'qa.novelreader.fanqie.v1'")
    t = t.replace("return 'zeroria.secure.", "return 'qa.zeroria.secure.")
    if f.name == 'PrivateStore.ets':
        assert "return 'qa.zeroria.secure.'" in t
        t=t.replace('export class PrivateStore {', '''export class PrivateStore {
  static qaOnly(): boolean { return PrivateStore.alias('probe') === 'qa.zeroria.secure.probe'; }''')
    if f.name == 'ComicSchedule.ets':
        t=t.replace('ID: number = 6218','ID: number = 6219').replace('isPersisted: true','isPersisted: false')
    if f.name == 'Fanqie.ets':
        assert "'qa.novelreader.fanqie.v1'" in t
        t=t.replace('export class Fanqie {', '''export class Fanqie {
  static qaOnly(): boolean {
    const name = Fanqie.key().get(asset.Tag.ALIAS) as Uint8Array;
    return util.TextDecoder.create('utf-8').decodeToString(name) === 'qa.novelreader.fanqie.v1';
  }''')
    for line in t.splitlines():
        if re.search(r'\.(?:filesDir|cacheDir)\b',line) and '/qa_parity' not in line: sys.exit('unscoped path in ' + f.name)
        if 'getPreferencesSync(' in line and "'qa_' + " not in line: sys.exit('unscoped preferences in ' + f.name)
    f.write_text(t)
service = ets/'data/OnlineBookService.ets'
trial = service.read_text()
at = trial.index('    await this.ensureSources();', trial.index('  async trial('))
service.write_text(trial[:at] + """    if (result.sourceId === 'qa_fixture') {
      token.throwIfCancelled();
      return ('第 ' + (index + 1) + ' 章，山川相缪，郁乎苍苍。清风徐来，水波不兴。\\n白露横江，水光接天。纵一苇之所如，凌万顷之茫然。\\n').repeat(32);
    }
""" + trial[at:])
d = ets/'qa'
d.mkdir(exist_ok=True)
for f in Path(__file__).parent.glob('*.ets'):
    if f.name.endswith('.test.ets'):
        shutil.copy2(f,DEST/'entry/src/ohosTest/ets/test/Ability.test.ets')
    else: shutil.copy2(f,d/f.name)
index=ets/'pages/Index.ets'
screen="import { Motion } from '../qa/Motion';\n" + index.read_text()
last=screen.rindex("    .height('100%')")
screen=screen[:last]+"    .id('zMotionRoot')\n"+screen[last:]
for name in ['setShelf','openUtility','closeUtility','toggleMoreMenu','turnPageByTap',
             'toggleReaderControls','openSettings','closeSettings','openCatalog','closeCatalog']:
    ix=screen.index('{',screen.index('  private '+name+'('))+1
    screen=screen[:ix]+"\n    Motion.next(this.getUIContext(),'"+name+"');"+screen[ix:]
index.write_text(screen)
hub=ets/'pages/ComicHub.ets'
hub.write_text("import { ComicFixture } from '../qa/ComicFixture';\n" + hub.read_text().replace(
    'new ComicService(this.context())',
    "new ComicService(this.context(),AppStorage.get<boolean>('qaComicFixtures') ? new ComicFixture(this.context()) : undefined)"))
shutil.copy2(ROOT/'scripts/fixtures/cloud.json', DEST/'entry/src/main/resources/rawfile/qa-cloud.json')
comic_fixtures.generate(DEST/'entry/src/main/resources/rawfile')
cases=json.loads((ROOT/'scripts/fixtures/browser-profile.json').read_text())
(DEST/'entry/src/main/resources/rawfile/qa-browser.json').write_text(json.dumps([{'api':c['api'],'expect':c['expect'],'rule':{**cases['baseRule'],**c['fields']}} for c in cases['cases']]))
a=ets/'entryability/EntryAbility.ets'
src=a.read_text()
src="import { Regression } from '../qa/Regression';\n"+src
src=src.replace("    this.handleReaderWant(want);", """    Regression.start(this.context, want);
    this.handleReaderWant(want);""")
src=src.replace("      this.mainWindow = mainWindow;", "      this.mainWindow = mainWindow;\n      mainWindow.setWindowKeepScreenOn(true);")
src=src.replace('  private mainWindow:', '  private cleaning: boolean = false;\n  private mainWindow:')
src=src.replace('    Regression.start(this.context, want);', '''    if (want.parameters?.parity === 'cleanup') {
      this.cleaning = true;
      Regression.cleanup(this.context).catch((): void => Regression.report('cleanup','incomplete'));
      return;
    }
    Regression.start(this.context, want);''',1)
for signature in ['onWindowStageCreate(windowStage: window.WindowStage)', 'onForeground()', 'onBackground()',
                  'onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam)']:
    start='  '+signature+': void {'
    assert start in src
    src=src.replace(start,start+'\n    if (this.cleaning) return;')
src=src.replace('setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)',
                "setColorMode(want.parameters?.parity === 'darkqa' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)")
a.write_text(src)
app=json.loads((DEST/'AppScope/app.json5').read_text())
print('Isolated QA version',app['app']['versionName'])
