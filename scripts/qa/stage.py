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
for f in ets.rglob('*.ets'):
    t = f.read_text()
    t = re.sub(r'\b((?:this\.)?context(?:\(\))?\.(?:filesDir|cacheDir))\b',r"(\1 + '/qa_parity')", t)
    t = re.sub(r"(getPreferencesSync\(.*?\{\s*name:\s*)", r"\1'qa_' + ", t)
    t = t.replace("return webview.WebCookieManager.fetchCookieSync(url, false);","return '';")
    t = t.replace("'novelreader.fanqie.v1'", "'qa.novelreader.fanqie.v1'")
    t = t.replace("return 'zeroria.secure.", "return 'qa.zeroria.secure.")
    f.write_text(t)
d = ets/'qa'
d.mkdir(exist_ok=True)
for f in Path(__file__).parent.glob('*.ets'):
    if f.name.endswith('.test.ets'):
        shutil.copy2(f,DEST/'entry/src/ohosTest/ets/test/Ability.test.ets')
    else: shutil.copy2(f,d/f.name)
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
a.write_text(src)
app=json.loads((DEST/'AppScope/app.json5').read_text())
print('Isolated QA version',app['app']['versionName'])
