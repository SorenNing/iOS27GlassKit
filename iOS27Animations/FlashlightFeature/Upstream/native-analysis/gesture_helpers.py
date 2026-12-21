from pathlib import Path
import sys,re,json
sys.path.insert(0,str(Path(__file__).parent));import extract as e
out=Path(__file__).parent
rows=[]
for a,b in [(0x22a72bdc0,0x22a72bf14),(0x22a72bf14,0x22a72bff8)]:
 rows.append(f'FUNCTION {a:#x}')
 rows.extend(f"{r['address']} {r['mnemonic']} {r['operands']} ; {r['annotation']}" for r in e.disasm(a,b))
(out/'gesture-helpers.txt').write_text('\n'.join(rows))
print('\n'.join(rows))
x=json.loads((out/'native27-key-disassembly.json').read_text())
for f in x['functions']:
 if f['selector']=='initWithPackageView:':
  print('BINDINGS')
  for r in f['instructions']:
   if r['mnemonic']=='add' and r['operands'].startswith('x2, x2, #'):print(r['operands'])
   if r['mnemonic']=='str' and r['operands'].startswith('x0, [x21'):print(r['operands'])
