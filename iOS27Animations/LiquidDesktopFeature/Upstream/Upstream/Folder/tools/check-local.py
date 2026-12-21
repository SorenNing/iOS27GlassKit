#!/usr/bin/env python3
"""Only AST/static checks, iOS -fsyntax-only, and explicitly allowed HOST unit tests."""
from pathlib import Path
import hashlib,json,os,platform,subprocess,sys,tempfile
P=Path(__file__).resolve().parents[1]
results=[]
def run(label,cmd,**kwargs):
    env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1')
    r=subprocess.run(cmd,cwd=P,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env,**kwargs)
    record={'label':label,'command':cmd,'exit':r.returncode,'output':r.stdout}
    results.append(record); print(label,r.returncode); print(r.stdout,flush=True)
    return r.returncode==0
run('source regression contracts',[sys.executable,'tests/test_contracts.py'])
run('folder lighting +60% gain proof',[sys.executable,'tests/test_lighting_gain.py'])
run('folder lighting 4-direction contour balance proof',[sys.executable,'tests/test_shade_distribution.py'])
run('backend production-entry regression (native skipped off macOS)',[sys.executable,'tests/test_backend_lifecycle.py'])
run('frontend direct-native-layer regression (native skipped off macOS)',[sys.executable,'tests/test_frontend_lifecycle.py'])
with tempfile.TemporaryDirectory(prefix='gf-host-only-') as temp:
    host=str(Path(temp)/'portable-test')
    if run('HOST portable test executable (NOT iOS codegen)',['g++','-std=c++17','-O0','-Isrc','tests/portable.cpp','-o',host]):
        run('HOST portable lifecycle and geometry execution',[host])
    run('C headers syntax and declaration order',['clang','-x','c','-std=c11','-fsyntax-only','-Werror=implicit-function-declaration','-Isrc','-'],input='#include "GFFolderIPC.h"\n#include "GFFolderSlots.h"\nint main(void) { return 0; }\n')
syntaxArgs=['--changed-only'] if os.environ.get('GF_SYNTAX_CHANGED_ONLY')=='1' else []
run('iOS ARM64 and ARM64E syntax only'+(' (changed files)' if syntaxArgs else ''),[sys.executable,'tools/check-syntax.py',*syntaxArgs])
sourceHashes={str(f.relative_to(P)):hashlib.sha256(f.read_bytes()).hexdigest() for folder in ('src','backboard','tools','tests','.github','packaging') for f in sorted((P/folder).rglob('*')) if f.is_file() and '__pycache__' not in f.parts}
report={'passed':all(x['exit']==0 for x in results),'host':platform.machine(),'results':results,'sourceSHA256':sourceHashes,'iosObjectCompilation':False,'iosLinking':False,'metalCompilation':False,'debBuilt':False,'hostPortableExecutableOnly':True,'workflowDispatched':False,'deviceTested':False}
(P/'evidence/local-checks.json').write_text(json.dumps(report,indent=2)+'\n')
print('LOCAL CHECKS', 'PASS' if report['passed'] else 'FAIL')
sys.exit(0 if report['passed'] else 1)
