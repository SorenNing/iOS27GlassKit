from pathlib import Path
import struct,json,re,hashlib,subprocess
from capstone import Cs,CS_ARCH_ARM64,CS_MODE_ARM
OUT=Path('/var/minis/workspace/LiquidFlashlight27/native-analysis');OUT.mkdir(parents=True,exist_ok=True)
ns={'__file__':str(OUT/'cache_reader.py')}
source=Path('/var/minis/workspace/local-isp-analysis).read_text().split("s=subprocess.check_output")[0]
exec(compile(source,'cache_reader_readonly','exec'),ns)
rd,ptr,cs=ns['rd'],ns['ptr'],ns['cs'];FW=ns['FW']
md=Cs(CS_ARCH_ARM64,CS_MODE_ARM);md.detail=True
raw=FW.read_bytes();sections={};segs=[];off=32;function_starts=None
for _ in range(struct.unpack_from('<I',raw,16)[0]):
 cmd,size=struct.unpack_from('<II',raw,off)
 if cmd==0x19:
  name=raw[off+8:off+24].split(b'\0')[0].decode();va,vs,fo,fs=struct.unpack_from('<4Q',raw,off+24);segs.append((va,vs,fo,fs,name))
  for i in range(struct.unpack_from('<I',raw,off+64)[0]):
   e=off+72+80*i;sn=raw[e:e+16].split(b'\0')[0].decode();sections[sn]=struct.unpack_from('<QQI',raw,e+32)
 if cmd==0x26:function_starts=struct.unpack_from('<II',raw,off+8)
 off+=size
textbase=next(s[0] for s in segs if s[4]=='__TEXT')
starts=[]
if function_starts:
 p,n=function_starts;a=textbase;end=p+n
 while p<end:
  v=0;sh=0
  while True:
   c=raw[p];p+=1;v|=(c&127)<<sh;sh+=7
   if c<128:break
  if not v:break
  a+=v;starts.append(a)
symbols={}
for l in subprocess.check_output(['llvm-nm','-nm',str(FW)],text=True).splitlines():
 try:
  a=int(l.split()[0],16);label=l.split(' ',2)[-1];symbols[a]=label
 except (ValueError,IndexError):pass
metadata=json.loads(Path('/var/minis/workspace/local-isp-analysis).read_text())
for c in metadata['classes']:
 for m in c.get('methods',[]):symbols[m['addr']]=c.get('name','?')+' '+m['name']
def string_label(a):
 try:
  # CFConstantString record: isa, flags, string pointer, length
  q=struct.unpack('<4Q',rd(a,32))
  if q[1] in (0x7c8,0x7c9,0x7d0,0x7d1):return '@'+repr(cs(ptr(a+16)))
  text=cs(a)
  if text and len(text)<180 and all(c.isprintable() for c in text):return repr(text)
 except (ValueError,struct.error):pass
 return symbols.get(a,'')
def call_label(a):
 if a in symbols:return symbols[a]
 try:
  ins=list(md.disasm(rd(a,32),a));known={}
  for i in ins:
   op=i.op_str
   if i.mnemonic=='adrp':reg,val=op.split(', ');known[reg]=int(val[1:],0)
   elif i.mnemonic=='add':
    pp=op.split(', ')
    if len(pp)==3 and pp[1] in known and pp[2].startswith('#'):
     known[pp[0]]=known[pp[1]]+int(pp[2][1:],0)
     if pp[0]=='x1':return 'objc_msgSend$'+cs(known['x1'])
   elif i.mnemonic=='ldr':
    m=re.fullmatch(r'(x\d+), \[(x\d+)(?:, #(0x[0-9a-f]+|\d+))?\]',op)
    if m and m[2] in known:
     va=known[m[2]]+int(m[3] or '0',0);q=ptr(va)
     if m[1]=='x1':return 'objc_msgSend$'+cs(q)
     if m[1] in ('x16','x17') and q in symbols:return symbols[q]
 except (ValueError,struct.error):pass
 return ''
def disasm(start,end):
 rows=[];known={}
 for i in md.disasm(rd(start,end-start),start):
  note='';op=i.op_str;parts=op.split(', ')
  if i.mnemonic in ('adrp','adr'):
   known[parts[0]]=int(parts[1][1:],0)
  elif i.mnemonic=='add' and len(parts)==3 and parts[1] in known and parts[2].startswith('#'):
   a=known[parts[1]]+int(parts[2][1:],0);known[parts[0]]=a;note=string_label(a)
  elif i.mnemonic in ('ldr','ldrsw','ldp'):
   m=re.fullmatch(r'([xwdsq]\d+), \[(x\d+)(?:, #(0x[0-9a-f]+|\d+))?\]',op)
   if m and m[2] in known:
    a=known[m[2]]+int(m[3] or '0',0)
    try:
     if m[1][0]=='d':note=f'constant double @{a:#x}: '+repr(struct.unpack('<d',rd(a,8))[0])
     elif m[1][0]=='s':note=f'constant float @{a:#x}: '+repr(struct.unpack('<f',rd(a,4))[0])
     elif i.mnemonic=='ldrsw':note=f'ivar offset @{a:#x}: '+str(struct.unpack('<i',rd(a,4))[0])
     elif m[1][0]=='x':note=f'pointer @{a:#x}: {ptr(a):#x} '+string_label(ptr(a));known[m[1]]=ptr(a)
    except (ValueError,struct.error):pass
  elif i.mnemonic in ('bl','b') and op.startswith('#'):
   note=call_label(int(op[1:],0))
   if i.mnemonic=='bl':known={k:v for k,v in known.items() if k not in [f'x{j}' for j in range(19)]}
  rows.append({'address':hex(i.address),'bytes':i.bytes.hex(),'mnemonic':i.mnemonic,'operands':op,'annotation':note})
 return rows
if __name__=='__main__':
 selected=[]
 for c in metadata['classes']:
  if c.get('name','') not in ('SBDynamicFlashlightActivityElementPackageLayerController','SBDynamicFlashlightActivityElementView','SBDynamicFlashlightActivityElementViewController','SBDynamicFlashlightSettings'):continue
  for m in c.get('methods',[]):
   a=m['addr'];end=min(x for x in starts if x>a) if any(x>a for x in starts) else a+4096
   selected.append({'class':c['name'],'selector':m['name'],'start':hex(a),'end':hex(end),'abi_type_encoding_verified':False,'instructions':disasm(a,end)})
 result={'source':str(FW),'sha256':hashlib.sha256(raw).hexdigest(),'address_kind':'unslid shared-cache VA','function_boundaries':'LC_FUNCTION_STARTS','sections':sections,'functions':selected}
 (OUT/'native27-key-disassembly.json').write_text(json.dumps(result,ensure_ascii=False,indent=2))
 (OUT/'native27-key-disassembly.txt').write_text('\n\n'.join(f['class']+' '+f['selector']+' '+f['start']+'..'+f['end']+'\n'+'\n'.join(r['address']+' '+r['mnemonic'].ljust(9)+r['operands'].ljust(45)+' ; '+r['annotation'] for r in f['instructions']) for f in selected))
 print('functions',len(selected),'starts',len(starts),'sections',sections)
 print('call probes',[(hex(a),call_label(a)) for a in (0x2300a7040,0x230131740,0x230142a90)])
