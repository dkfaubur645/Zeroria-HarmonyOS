"""Read-only safety guard for manual on-device replacement. No device or account data is printed."""
import sys
import json
import re
import hashlib
import base64
import zipfile
from pathlib import Path

def require(ok, label):
    if not ok:
        raise SystemExit('Stop before continuing: ' + label)

def attrs(name):
    raw=(q/name).read_text()
    def values(key):
        return re.findall(r'"'+key+r'":\s*"?([^",\s}]+)',raw)
    require(bundle in values('bundleName') and 'debug' in values('appProvisionType'), 'expected installed debug bundle')
    names=[v for v in values('versionName') if re.fullmatch(r'\d+\.\d+\.\d+',v)]
    return (max(names,key=lambda x:[int(v) for v in x.split('.')]), max(map(int,values('versionCode'))),
            values('fingerprint')[0].lower().replace(':',''), max(map(int,values('firstInstallTime'))))

q=Path(__file__).resolve().parent/'build/parity-check'
declared=json.loads(Path('AppScope/app.json5').read_text())['app']
bundle=declared['bundleName']
version,code,cert,first=attrs('pre.txt')
require(first>0 and len(cert)==64,'missing previous install metadata')
app=json.loads(zipfile.ZipFile(sys.argv[1]).read('module.json'))['app']
for key in ['bundleName','versionCode','versionName']:
    require(app[key]==declared[key], 'HAP metadata mismatch')
for file in ('verified.cer','verified.p7b'):
    certificates=re.findall(rb'-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----',(q/file).read_bytes(),re.S)
    fingerprints=[hashlib.sha256(base64.b64decode(m.replace(b'\\n',b''))).hexdigest() for m in certificates]
    require(cert in fingerprints,'signer mismatch')
require(('"bundle-name":"'+bundle+'"').encode() in (q/'verified.p7b').read_bytes().replace(b' ',b''),'profile mismatch')
a,b,c=map(int,version.split('.'))
require(app['versionName']==f'{a}.{b}.{c+1}' and app['versionCode']==code+100,'must increment patch version once')
if len(sys.argv)>2:
    require(attrs('post.txt')==(app['versionName'],code+100,cert,first),'different app or first installation time')
    print('Preserved signature, bundle and first installation',app['versionName'])
else:
    print('Verified replacement',version,app['versionName'])
