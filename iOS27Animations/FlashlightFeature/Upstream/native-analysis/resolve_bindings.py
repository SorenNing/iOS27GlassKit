import sys, json, re
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
import extract as e
out=Path(__file__).parent
rows=[]
oldrd=e.rd
def rd(a,n):
 try:return oldrd(a,n)
 except ValueError:
  for va,vs,fo,fs,name in e.segs:
   if va<=a and a+n<=va+fs:return e.raw[fo+a-va:fo+a-va+n]
  raise
e.rd=rd
for a in range(0x26b836658,0x26b836bf8,0x20):
 try:
  q=e.ptr(a+16)
  if q>>36:q=0x180000000+(q&((1<<34)-1))
  rows.append(f'{a:#x} {e.cs(q)!r}')
 except Exception as ex: rows.append(str(ex))
for a in (0x23013cc20,0x23013cc10,0x230142550,0x230130d50,0x230131b80):
 rows.append(f'HELPER {a:#x} {e.call_label(a)}')
 try: rows.extend(f"{r['address']} {r['mnemonic']} {r['operands']} ; {r['annotation']}" for r in e.disasm(a,a+64))
 except Exception as ex:rows.append(str(ex))
(out/'resolved-bindings.txt').write_text('\n'.join(rows))
meta=e.metadata
(out/'native-method-abi.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2))
print('\n'.join(rows))
