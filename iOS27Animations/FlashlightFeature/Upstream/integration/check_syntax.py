#!/usr/bin/env python3
from pathlib import Path
import subprocess,json,hashlib
p=Path(__file__).resolve().parent
sdk='/var/minis/shared/sdks/iPhoneOS16.5.sdk'
results=[]
for arch in ('arm64','arm64e'):
 cmd=['clang++','-target',arch+'-apple-ios17.0','-isysroot',sdk,'-std=c++17','-fobjc-arc','-fblocks','-fsyntax-only','-Wall','-Wextra','-Werror','-Wno-deprecated-declarations',str(p/'LF27Integration.mm')]
 r=subprocess.run(cmd,text=True,capture_output=True)
 results.append({'arch':arch,'command':cmd,'returncode':r.returncode,'stdout':r.stdout,'stderr':r.stderr})
receipt={'kind':'syntax-only, NOT link/package/runtime proof','sdk':sdk,'sources':{n:hashlib.sha256((p/n).read_bytes()).hexdigest() for n in ['LF27Integration.h','LF27RuntimeABI.hpp','LF27Integration.mm']},'checks':results}
(p/'syntax-check.json').write_text(json.dumps(receipt,indent=2)+'\n')
print(json.dumps(receipt,indent=2))
raise SystemExit(any(r['returncode'] for r in results))
