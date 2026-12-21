#!/usr/bin/env python3
"""No device execution, install, injection or CI. Only local source/resource tests."""
from pathlib import Path
from urllib.parse import unquote
import hashlib,json,re,plistlib,xml.etree.ElementTree as ET,subprocess,tempfile
import os,platform,shlex,shutil,sys
root=Path(__file__).resolve().parents[2]
front=root/'frontend'
base=root/'firmware-original/24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework'
manifest=dict(re.findall(r'@"([^"]+)": @"([a-f0-9]{64})"',(front/'LF27ResourceManifest.inc').read_text()))
assert len(manifest)==26
for p,digest in manifest.items():assert hashlib.sha256((base/p).read_bytes()).hexdigest()==digest,p
pkg=base/'Flashlight-Dynamic.ca'
index=plistlib.loads((pkg/'index.xml').read_bytes())
bindings=re.findall(r'@"([^"]+)"',(front/'LF27PackageController.mm').read_text().split('NSArray<NSString *> *names=@[')[1].split('];')[0])
assert len(bindings)==23 and set(bindings)<=set(index['publishedObjectNames'])
xml=ET.parse(pkg/'main.caml');ns={'c':'http://www.apple.com/CoreAnimation/1.0'}
states={node.attrib.get('name') for node in xml.findall('.//c:LKState',ns)}
assert {'State 0','State 1','State 1 - narrowest','Off','touching','normal','showing_max'}<=states
references={node.attrib['src'] for node in xml.findall('.//c:contents',ns) if 'src' in node.attrib}
for src in references:assert (pkg/unquote(src)).is_file(),src
for f in front.glob('*.mm'):
 text=f.read_text();assert '.advance(' not in text and 'CADisplayLink' not in text
 assert 'UIWindow alloc' not in text and 'drawRect:' not in text and 'TODO' not in text
panel=(front/'LF27PanelController.h').read_text()
for public in ['initWithResourceBundle:','updateIntensity:','setExpanded:','panelRequestedIntensity:','panelRequestedPower:','isReady','isCompatibleWithRuntime']:assert public in panel
cxx=shlex.split(os.environ.get('CXX',''))
if not cxx:
 candidates=('clang++','g++') if sys.platform=='darwin' else ('g++','clang++')
 cxx=next(([shutil.which(c)] for c in candidates if shutil.which(c)),[])
if not cxx or not shutil.which(cxx[0]):raise RuntimeError('No C++ compiler: set CXX or install clang++/g++')
# iSH's shared mount may not be directly executable; keep native test binaries in
# /tmp, and only use the native musl loader when it actually exists on Linux.
with tempfile.TemporaryDirectory(prefix='lf27-frontend-',dir='/tmp' if sys.platform.startswith('linux') else None) as t:
 executable=str(Path(t)/'math-test')
 compile_command=cxx+['-std=c++17','-Wall','-Wextra','-Werror',str(front/'tests/math_test.cpp'),'-o',executable]
 print('+',shlex.join(compile_command),flush=True)
 subprocess.run(compile_command,check=True,timeout=300)
 loader=Path('/lib')/f'ld-musl-{platform.machine()}.so.1'
 run_command=[str(loader),executable] if sys.platform.startswith('linux') and loader.is_file() else [executable]
 print('+',shlex.join(run_command),flush=True)
 subprocess.run(run_command,check=True,timeout=20)
print(f'PASS: {len(manifest)} original firmware hashes; {len(bindings)} published bindings; {len(references)} image references; all state names; no custom panel/window/portable production animation')
