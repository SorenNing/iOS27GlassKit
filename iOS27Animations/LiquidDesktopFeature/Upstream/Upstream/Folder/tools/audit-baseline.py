#!/usr/bin/env python3
"""Read-only baseline input; emits review evidence, never compiles."""
from pathlib import Path
import argparse, hashlib, json, zipfile, difflib
P=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(); p.add_argument('--zip',required=True); p.add_argument('--origin',required=True)
a=p.parse_args(); origin=Path(a.origin); archive=Path(a.zip)
sha=lambda b:hashlib.sha256(b).hexdigest()
def normalized(s):
    return (s.replace('NGDock','GFFolder').replace('NG_DOCK','GF_FOLDER').replace('NG','GF')
        .replace('GF_TESTIGF','GF_TESTING').replace('com.ning.glassswitchdock','com.ning.glassfolder')
        .replace('gsd-','gf-').replace('0x47534447u','0x47464747u').replace('0x47534449u','0x47464749u'))
zip_checks=[]
with zipfile.ZipFile(archive) as z:
    for info in z.infolist():
        if info.is_dir(): continue
        parts=Path(info.filename).parts
        if parts[0] != origin.name: raise SystemExit('Unexpected ZIP root')
        rel=Path(*parts[1:]); data=z.read(info); actual=(origin/rel).read_bytes()
        zip_checks.append({'path':str(rel),'sha256':sha(data),'equal':data==actual})
vendor=[]
for f in sorted((origin/'Vendor').rglob('*')):
    if f.is_file():
        rel=f.relative_to(origin); dest=P/rel
        vendor.append({'path':str(rel),'sha256':sha(f.read_bytes()),'equal':dest.is_file() and dest.read_bytes()==f.read_bytes()})
comparisons=[]
for f in sorted((origin/'backboard').glob('*')):
    if f.suffix not in ('.h','.mm','.plist'): continue
    dest=P/'backboard'/f.name.replace('NG','GF')
    before=normalized(f.read_text()); after=dest.read_text()
    diff=''.join(difflib.unified_diff(before.splitlines(True),after.splitlines(True),fromfile='normalized-baseline/'+f.name,tofile=str(dest.relative_to(P))))
    name=f.name.replace('NG','GF')+'.diff'
    (P/'evidence'/name).write_text(diff)
    comparisons.append({'path':str(dest.relative_to(P)),'baselineSHA256':sha(f.read_bytes()),'actualSHA256':sha(dest.read_bytes()),'prefixNormalizedEqual':before==after,'diff':'evidence/'+name})
before=normalized((origin/'backboard/NGTheseusClearRenderer.mm').read_text())
after=(P/'backboard/GFTheseusClearRenderer.mm').read_text()
optics=[]
for start,end in [('void GFTheseusComputeBlurSpec(', 'void GFTheseusComputeGaussianWeights('),('void GFTheseusComputeGaussianWeights(', 'void GFTheseusBuildClearParams('),('void GFTheseusBuildClearParams(', 'BOOL GFTheseusRenderToDestination('),('static id<MTLBuffer> WeightsBufferLocked(', 'static id<MTLTexture> CheckoutScratchLocked('),('static id<MTLTexture> CheckoutScratchLocked(', 'static void CheckinScratchTriple(')]:
    original=before[before.index(start):before.index(end)].encode()
    current=after[after.index(start):after.index(end)].encode()
    optics.append({'function':start,'start':start,'end':end,'normalizedSHA256':sha(original),'equal':current==original})
report={'baseline':'GlassSwitchDock 0.1.25 e51729f','opticalAndLRUFunctions':optics,'originalPackerByteEqual':(P/'tools/mkdeb.py').read_bytes()==(origin/'tools/mkdeb.py').read_bytes(),'zipSHA256':sha(archive.read_bytes()),'zipMembers':zip_checks,'allOriginBytesMatchZIP':all(x['equal'] for x in zip_checks),'vendor':vendor,'allVendorBytesMatch':all(x['equal'] for x in vendor),'backboard':comparisons,'built':False}
(P/'evidence/baseline.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps({k:report[k] for k in ('baseline','zipSHA256','allOriginBytesMatchZIP','allVendorBytesMatch','backboard')},indent=2))
if not report['allOriginBytesMatchZIP'] or not report['allVendorBytesMatch'] or not report['originalPackerByteEqual'] or not all(x['equal'] for x in optics): raise SystemExit(1)
