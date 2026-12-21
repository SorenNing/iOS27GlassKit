#!/usr/bin/env python3
"""Pure Clang syntax checking: never emits objects, links, or packages."""
from pathlib import Path
import subprocess,json,hashlib,sys,tempfile
P=Path(__file__).resolve().parents[1]
sdk=Path('/opt/theos/sdks/iPhoneOS16.5.sdk')
if not sdk.is_dir(): raise SystemExit('iPhoneOS16.5 SDK missing')
results=[]
changedOnly='--changed-only' in sys.argv
sources=sorted((P/'src').glob('*.mm'))+sorted((P/'backboard').glob('*.mm'))
if changedOnly:
    changed=set(subprocess.check_output(['git','diff','--name-only','HEAD','--','src','backboard'],cwd=P,text=True).splitlines())
    sources=[f for f in sources if str(f.relative_to(P)) in changed]
    if not sources: raise SystemExit('No changed translation units to check')
with tempfile.TemporaryDirectory(prefix='gf-syntax-') as temp:
    # Declaration-only stand-in for generated metallib bytes, not a built library.
    Path(temp,'GFTheseusMetallib.inc').write_text('#include <stddef.h>\nstatic const size_t kGFTheseusMetallibSize=0;\nstatic const unsigned char kGFTheseusMetallibBytes[]={0};\n')
    for arch in ('arm64','arm64e'):
        for source in sources:
            cmd=['clang++','-target',arch+'-apple-ios15.0','-isysroot',str(sdk),'-std=c++17','-stdlib=libc++','-fobjc-arc','-fblocks','-fsyntax-only','-Werror=implicit-function-declaration','-Werror=return-type','-I'+str(P/'src'),'-I'+str(P/'backboard'),'-I'+temp,str(source)]
            print('CHECK',arch,str(source.relative_to(P)),flush=True)
            try:
                r=subprocess.run(cmd,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=120)
                code,output=r.returncode,r.stdout
            except subprocess.TimeoutExpired:
                code,output=124,'Syntax check timed out after 120s; not a pass'
            results.append({'source':str(source.relative_to(P)),'target':arch,'exit':code,'output':output,'command':cmd})
report={'scope':'changed translation units only' if changedOnly else 'all translation units','mode':'syntax-only, no object/link/Metal/deb','sdk':str(sdk),'results':results,'passed':all(r['exit']==0 for r in results),'nativeUIKitExecuted':False,'MetalCompiled':False,'debBuilt':False}
(P/'evidence/syntax.json').write_text(json.dumps(report,indent=2)+'\n')
for r in results:
 print(r['target'],r['source'],r['exit']);print(r['output'])
sys.exit(not report['passed'])
