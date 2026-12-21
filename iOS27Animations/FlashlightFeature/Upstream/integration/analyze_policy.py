#!/usr/bin/env python3
"""Bounded read-only follow-up to existing native-analysis extraction; outputs only here."""
from pathlib import Path
import json
HERE=Path(__file__).resolve().parent
project=HERE.parent
ns={'__file__':str(project/'native-analysis/extract.py'),'__name__':'lf27_policy_reader'}
source=(project/'native-analysis/extract.py').read_text().split("if __name__=='__main__':")[0]
exec(compile(source,'existing_static_reader','exec'),ns)
selected=[]
wanted={
 'SBFlashlightActivityManager':{'dynamicFlashlightActivityElementDidUpdatePersistedIntensity:width:'},
 'SBDynamicFlashlightActivityElement':{'_canShowWhileLocked','shouldSuppressElementWhileOnCoversheet','shouldSuppressElementWhileOnContinuityDisplay','elementOrientation','restrictedCapabilities','dynamicFlashlightViewControllerUpdatePersistedIntensity:width:'},
}
for c in ns['metadata']['classes']:
 name=c.get('name','')
 for m in c.get('methods',[]):
  if m['name'] not in wanted.get(name,set()):continue
  a=m['addr'];end=next(v for v in ns['starts'] if v>a)
  selected.append({'class':name,'selector':m['name'],'start':hex(a),'end':hex(end),'instructions':ns['disasm'](a,end)})
(HERE/'policy-native-targeted.txt').write_text('\n\n'.join(f['class']+' '+f['selector']+' '+f['start']+'..'+f['end']+'\n'+'\n'.join(r['address']+' '+r['mnemonic'].ljust(9)+r['operands'].ljust(45)+' ; '+r['annotation'] for r in f['instructions']) for f in selected)+'\n')
print('Read-only targeted functions:',len(selected))
for f in selected:print(f['class'],f['selector'],f['start'],f['end'])
