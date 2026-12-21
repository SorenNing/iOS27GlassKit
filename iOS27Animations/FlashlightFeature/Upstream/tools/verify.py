#!/usr/bin/env python3
"""Independent archive, architecture, resource and CodeDirectory page validation."""
from pathlib import Path
import hashlib,io,json,lzma,plistlib,struct,tarfile
P=Path(__file__).resolve().parents[1]
def signature_pages(b,off,size):
 sig=b[off:off+size];magic,length,count=struct.unpack_from('>III',sig)
 assert magic==0xfade0cc0 and length<=len(sig) and count<64
 pages=0;directories=0
 for i in range(count):
  kind,at=struct.unpack_from('>II',sig,12+8*i)
  if at+8>len(sig):raise AssertionError('signature entry out of range')
  if struct.unpack_from('>I',sig,at)[0]!=0xfade0c02:continue
  cd=sig[at:];cdlen,version,flags,hofs,ident,special,n,limit=struct.unpack_from('>8I',cd,4)
  hs,ht,platform,ps=struct.unpack_from('4B',cd,36)
  assert cdlen<=len(cd) and 8<=ps<=16 and ht in (1,2,3)
  if version>=0x20300 and limit==0:limit=struct.unpack_from('>Q',cd,56)[0]
  assert limit<=off and n==(limit+(1<<ps)-1)//(1<<ps)
  fn=hashlib.sha1 if ht==1 else hashlib.sha256
  for j in range(n):
   expected=cd[hofs+j*hs:hofs+(j+1)*hs]
   actual=fn(b[j*(1<<ps):min(limit,(j+1)*(1<<ps))]).digest()[:hs]
   assert actual==expected,('signature page mismatch',j)
  pages+=n;directories+=1
 assert directories and pages
 return {'code_directories':directories,'code_pages_verified':pages}
def verify_thin_macho(b,expected_sub):
 magic,cpu,sub=struct.unpack_from('<III',b)
 assert magic==0xfeedfacf and cpu==0x100000c
 assert sub==expected_sub,(hex(expected_sub),hex(sub))
 p=32;sig=None;platform=None;encrypted=False;dependencies=[]
 for i in range(struct.unpack_from('<I',b,16)[0]):
  cmd,n=struct.unpack_from('<II',b,p);assert n>=8 and p+n<=len(b)
  if cmd==0x1d:sig=struct.unpack_from('<II',b,p+8)
  if cmd==0x32:platform=struct.unpack_from('<I',b,p+8)[0]
  if cmd==0x2c:encrypted=bool(struct.unpack_from('<I',b,p+16)[0])
  if cmd in (0xc,0x80000018,0x8000001f,0x80000023,0x20):
   nameoff=struct.unpack_from('<I',b,p+8)[0];assert 24<=nameoff<n
   dependencies.append(b[p+nameoff:p+n].split(b'\0',1)[0].decode())
  p+=n
 assert sig and platform==2 and not encrypted
 return {'cpusubtype':hex(sub),'platform':'iOS','dependencies':dependencies,**signature_pages(b,*sig)}
def verify_macho(b,arch):
 if arch=='arm64e':
  return verify_thin_macho(b,0x80000002)
 # Normal Rootless (iphoneos-arm64.deb) must be Fat (arm64 0x0 + arm64e 0x80000002).
 fat_magic,nfat=struct.unpack_from('>II',b)
 assert fat_magic==0xcafebabe and nfat==2,(arch,hex(fat_magic),nfat)
 slices={};all_deps=[];total_pages=0;total_cds=0
 for i in range(nfat):
  cpu,sub,off,sz,align=struct.unpack_from('>IIIII',b,8+i*20)
  assert cpu==0x100000c and off+sz<=len(b) and sub not in slices
  info=verify_thin_macho(b[off:off+sz],sub)
  slices[sub]=info
  total_pages+=info['code_pages_verified']
  total_cds+=info['code_directories']
  for d in info['dependencies']:
   if d not in all_deps:all_deps.append(d)
 assert set(slices)=={0,0x80000002},set(map(hex,slices))
 return {'fat':True,'cpusubtypes':['0x0','0x80000002'],'platform':'iOS','dependencies':all_deps,'code_directories':total_cds,'code_pages_verified':total_pages,'slices':{'0x0':slices[0],'0x80000002':slices[0x80000002]}}
def archive(b):
 assert b[:8]==b'!<arch>\n';p=8;parts={}
 while p<len(b):
  h=b[p:p+60];assert len(h)==60 and h[-2:]==b'`\n'
  n=int(h[48:58]);name=h[:16].decode().strip().rstrip('/');assert name not in parts
  parts[name]=b[p+60:p+60+n];assert len(parts[name])==n;p+=60+n+n%2
 assert p==len(b) and parts['debian-binary']==b'2.0\n'
 return parts
def untar(b,with_modes=False):
 out={};modes={}
 with tarfile.open(fileobj=io.BytesIO(b),mode='r:*') as t:
  for f in t:
   assert not f.issym() and not f.islnk()
   n=f.name.removeprefix('./');assert not n.startswith('/') and '..' not in Path(n).parts
   if f.isfile():assert n not in out;out[n]=t.extractfile(f).read();modes[n]=f.mode
 return (out,modes) if with_modes else out
def verify_deb(deb,arch):
 b=deb.read_bytes();parts=archive(b)
 assert set(parts)=={'debian-binary','control.tar.gz','data.tar.xz'}
 ctl,ctl_modes=untar(parts['control.tar.gz'],with_modes=True)
 raw=lzma.decompress(parts['data.tar.xz'],memlimit=16<<20);assert len(raw)<50_000_000
 data=untar(raw)
 assert set(ctl)=={'control','md5sums','postinst'},set(ctl)
 assert (ctl_modes['postinst']&0o111)==0o111,oct(ctl_modes['postinst'])
 postinst_text=ctl['postinst'].decode()
 assert 'mediaserverd' in postinst_text and 'cameracaptured' in postinst_text and 'exit 0' in postinst_text
 info=dict(l.split(': ',1) for l in ctl['control'].decode().splitlines() if ': ' in l)
 assert info['Package']=='com.ning.liquidflashlight27' and info['Name']=='Flashlight 27' and info['Version']=='0.1.15'
 assert info['Architecture']=='iphoneos-'+arch and info['Author']==info['Maintainer']=='Ning'
 assert 'Conflicts' not in info, info
 md5={p:h for h,p in (l.split('  ',1) for l in ctl['md5sums'].decode().splitlines())};assert set(md5)==set(data)
 for n,v in data.items():assert hashlib.md5(v).hexdigest()==md5[n],n
 root='var/jb/' if arch=='arm64' else ''
 assert all(n.startswith(root) for n in data)
 if arch=='arm64e':assert not any(n.startswith(('var/jb/','var/mobile/')) for n in data)
 dyn=root+'Library/MobileSubstrate/DynamicLibraries/'
 dylibs={n:verify_macho(v,arch) for n,v in data.items() if n.endswith('.dylib')}
 assert set(dylibs)=={dyn+'LiquidFlashlight27.dylib',dyn+'LiquidFlashlight27Media.dylib'}
 media=dylibs[dyn+'LiquidFlashlight27Media.dylib']
 assert not any('/Frameworks/' in n for n in media['dependencies']),media
 assert '/usr/lib/libobjc.A.dylib' in media['dependencies'],media
 assert plistlib.loads(data[dyn+'LiquidFlashlight27.plist'])=={'Filter':{'Bundles':['com.apple.springboard']}}
 assert plistlib.loads(data[dyn+'LiquidFlashlight27Media.plist'])=={'Filter':{'Executables':['mediaserverd','cameracaptured']}}
 prefix='24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework/'
 manifest=json.loads((P/'firmware-manifest.json').read_text());resources=0
 for f in manifest['files']:
  if not f['path'].startswith(prefix):continue
  name=root+'Library/Application Support/LiquidFlashlight27.bundle/'+f['path'][len(prefix):]
  v=data[name];assert len(v)==f['bytes'] and hashlib.sha256(v).hexdigest()==f['sha256'],name;resources+=1
 assert resources==26
 return {'file':deb.name,'size':len(b),'sha256':hashlib.sha256(b).hexdigest(),'arch':arch,'dylibs':dylibs,'postinst_verified':True,'resources_verified':resources,'payload_files':len(data),'installed_or_executed':False}
if __name__=='__main__':
 import argparse
 ap=argparse.ArgumentParser();ap.add_argument('deb',type=Path);ap.add_argument('--arch',required=True,choices=['arm64','arm64e']);a=ap.parse_args();print(json.dumps(verify_deb(a.deb,a.arch),indent=2))
