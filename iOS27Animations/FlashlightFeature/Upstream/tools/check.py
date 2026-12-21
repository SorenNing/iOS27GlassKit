#!/usr/bin/env python3
"""Fail before spending a build authorization on missing source/resources."""
from pathlib import Path
import hashlib,json,plistlib,subprocess,sys,xml.etree.ElementTree as E
from urllib.parse import unquote,urlparse
P=Path(__file__).resolve().parents[1]
def run(cmd):
 print('+',' '.join(map(str,cmd)),flush=True);subprocess.run(list(map(str,cmd)),cwd=P,check=True)
def main():
 required=['frontend/LF27PanelController.h','integration/LF27Integration.h','integration/LF27StatePolicy.hpp','integration/tests/test_policy.py','backend/LF27Media.mm','backend/LF27BeamProtocol.c','backend/LF27BackendCore.c','backend/LF27TorchBridge.mm','src/LF27Entry.mm','README.md','NOTICE.md']
 for p in required:assert (P/p).is_file(),('missing implementation',p)
 manifest=json.loads((P/'firmware-manifest.json').read_text());assert manifest['firmware']['ProductVersion']=='27.3' and manifest['firmware']['ProductBuildVersion']=='24C5058a'
 assert manifest['sample_resources_substituted'] is False and manifest['executed'] is False
 for row in manifest['files']:
  p=P/'firmware-original'/row['path'];b=p.read_bytes();assert len(b)==row['bytes'] and hashlib.sha256(b).hexdigest()==row['sha256'],str(p)
 resources=P/'firmware-original/24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework'
 count=0
 for f in resources.rglob('*.caml'):
  root=E.parse(f).getroot()
  for e in root.iter():
   src=e.attrib.get('src')
   if not src:continue
   u=urlparse(src);assert not u.scheme and not src.startswith('/') and '..' not in Path(unquote(src)).parts,src
   assert (f.parent/unquote(src)).is_file(),(f,src);count+=1
 files=[f for f in resources.rglob('*') if f.is_file()];assert len(files)==26
 assert b'27.3' in (P/'firmware-original/24C5058a__iPhone16,2/System/Library/CoreServices/SystemVersion.plist').read_bytes()
 workflow=(P/'.github/workflows/build.yml').read_text();assert 'workflow_dispatch:' in workflow and '  push:' not in workflow
 expected_filters={'LiquidFlashlight27.plist':{'Filter':{'Bundles':['com.apple.springboard']}},'LiquidFlashlight27Media.plist':{'Filter':{'Executables':['mediaserverd','cameracaptured']}}}
 assert {p.name for p in (P/'packaging').glob('*.plist')}==set(expected_filters)
 for name,expected in sorted(expected_filters.items()):
  p=P/'packaging'/name
  assert plistlib.loads(p.read_bytes())==expected,p
  if sys.platform=='darwin':run(['plutil','-lint',p])
 run(['sh',P/'tests/backend/run_tests.sh'])
 run([sys.executable,P/'frontend/tests/test_frontend.py'])
 for test in sorted((P/'integration/tests').glob('test_*.py')):run([sys.executable,test])
 for test in sorted((P/'tests').glob('test_*.py')):run([sys.executable,test])
 print(json.dumps({'check':'LF27_SOURCE_AND_FIRMWARE_OK','resources':len(files),'resolved_asset_references':count,'hardware_verified':False}))
if __name__=='__main__':main()
