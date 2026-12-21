#!/usr/bin/env python3
"""Host-only archive/signature parser tests. Synthetic data is not Apple signing."""
from pathlib import Path
import importlib.util,struct,hashlib,io,tarfile,gzip,plistlib,shutil,subprocess,sys,tempfile
P=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(P/'tools'))
def module(name):
 s=importlib.util.spec_from_file_location(name,P/'tools'/(name+'.py'));m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
v=module('verify');bld=module('build')
entries=[('var/jb/Library/Application Support/Bundle/assets/a.png',b'PNG\0bytes',0o644),('var/jb/Library/MobileSubstrate/DynamicLibraries/x.dylib',b'test',0o755)]
tar=bld.tarpack(entries);assert v.untar(gzip.compress(tar,mtime=0))=={n:d for n,d,_ in entries}
for name in ['/bad','../escape','a/../../bad']:
 try:bld.tarpack([(name,b'bad',0o644)])
 except AssertionError:pass
 else:raise AssertionError('unsafe path accepted')
# CodeDirectory version 0x20400 with one SHA256 page; tests parser offsets/tampering.
page=b'A'*4096;ident=b'synthetic-test\0';hofs=88+len(ident);length=hofs+32
cd=bytearray(length);struct.pack_into('>9I',cd,0,0xfade0c02,length,0x20400,0,hofs,88,0,1,len(page));struct.pack_into('4B',cd,36,32,2,0,12);cd[88:88+len(ident)]=ident;cd[hofs:]=hashlib.sha256(page).digest()
sig=struct.pack('>5I',0xfade0cc0,20+len(cd),1,0,20)+cd
assert v.signature_pages(page+sig,len(page),len(sig))['code_pages_verified']==1
try:v.signature_pages(b'B'+page[1:]+sig,len(page),len(sig))
except AssertionError:pass
else:raise AssertionError('tampered code page accepted')
def synthetic_thin_macho(slice_arch,deps):
 subtype=0x80000002 if slice_arch=='arm64e' else 0
 cmds=bytearray(struct.pack('<6I',0x32,24,2,0x110000,0x110000,0))
 for d in deps:
  raw=d.encode()+b'\0';sz=(24+len(raw)+7)&~7
  cmds+=struct.pack('<6I',0xc,sz,24,0,0,0)+raw+b'\0'*(sz-24-len(raw))
 cmds+=struct.pack('<4I',0x1d,16,4096,len(sig))
 header=struct.pack('<8I',0xfeedfacf,0x100000c,subtype,6,2+len(deps),len(cmds),0,0)
 code=header+bytes(cmds);assert len(code)<=4096;code+=b'\0'*(4096-len(code))
 c=bytearray(cd);c[hofs:]=hashlib.sha256(code).digest()
 return code+struct.pack('>5I',0xfade0cc0,20+len(c),1,0,20)+bytes(c)
def synthetic_fat_macho(deps):
 s0=synthetic_thin_macho('arm64',deps);s1=synthetic_thin_macho('arm64e',deps)
 off0=16384;off1=off0+((len(s0)+16383)&~16383)
 hdr=struct.pack('>II',0xcafebabe,2)+struct.pack('>IIIII',0x100000c,0,off0,len(s0),14)+struct.pack('>IIIII',0x100000c,0x80000002,off1,len(s1),14)
 out=bytearray(off1+len(s1));out[:len(hdr)]=hdr;out[off0:off0+len(s0)]=s0;out[off1:off1+len(s1)]=s1
 return bytes(out)
def synthetic_pkg_macho(arch,deps):
 return synthetic_thin_macho('arm64e',deps) if arch=='arm64e' else synthetic_fat_macho(deps)
res_e=v.verify_macho(synthetic_pkg_macho('arm64e',['/usr/lib/libSystem.B.dylib']),'arm64e')
assert res_e['dependencies']==['/usr/lib/libSystem.B.dylib'] and res_e['platform']=='iOS' and res_e['code_pages_verified']==1 and res_e['cpusubtype']=='0x80000002'
res_f=v.verify_macho(synthetic_pkg_macho('arm64',['/usr/lib/libSystem.B.dylib']),'arm64')
assert res_f['fat'] is True and res_f['cpusubtypes']==['0x0','0x80000002'] and res_f['code_pages_verified']==2
# Negative control: single-slice arm64 must be rejected for rootless arm64 package.
try:v.verify_macho(synthetic_thin_macho('arm64',['/usr/lib/libSystem.B.dylib']),'arm64')
except AssertionError:pass
else:raise AssertionError('single-slice arm64 unexpectedly accepted for rootless package')
# End-to-end production pack() + verify_deb() with real plists/resources and synthetic Mach-O fixtures.
with tempfile.TemporaryDirectory(prefix='lf27-packtest-',dir='/tmp' if sys.platform.startswith('linux') else None) as td:
 td=Path(td)
 for arch in ('arm64','arm64e'):
  stage=td/('stage-'+arch);root=stage/('var/jb' if arch=='arm64' else '')
  dyn=root/'Library/MobileSubstrate/DynamicLibraries';dyn.mkdir(parents=True)
  (dyn/'LiquidFlashlight27.dylib').write_bytes(synthetic_pkg_macho(arch,['/usr/lib/libSystem.B.dylib','/System/Library/Frameworks/UIKit.framework/UIKit']))
  (dyn/'LiquidFlashlight27Media.dylib').write_bytes(synthetic_pkg_macho(arch,['/usr/lib/libSystem.B.dylib','/usr/lib/libobjc.A.dylib']))
  for n in ('LiquidFlashlight27.plist','LiquidFlashlight27Media.plist'):shutil.copyfile(P/'packaging'/n,dyn/n)
  bundle=root/'Library/Application Support/LiquidFlashlight27.bundle';bundle.mkdir(parents=True)
  for f in sorted(bld.RESOURCE.rglob('*')):
   if not f.is_file():continue
   dst=bundle/f.relative_to(bld.RESOURCE);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(f,dst)
  (bundle/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':'com.ning.liquidflashlight27.resources','CFBundleName':'LiquidFlashlight27','CFBundlePackageType':'BNDL','CFBundleVersion':'0.1.15'}))
  docs=root/'usr/share/doc'/bld.PKG;docs.mkdir(parents=True)
  for n in ('README.md','NOTICE.md','firmware-manifest.json'):shutil.copyfile(P/n,docs/n)
  deb=td/(bld.PKG+'_0.1.15_iphoneos-'+arch+'.deb')
  rep=bld.pack(stage,deb,arch)
  assert rep['resources_verified']==26 and rep['arch']==arch and rep['postinst_verified'] is True
  if shutil.which('dpkg-deb'):
   subprocess.run(['dpkg-deb','-I',str(deb)],check=True,stdout=subprocess.DEVNULL)
   subprocess.run(['dpkg-deb','-c',str(deb)],check=True,stdout=subprocess.DEVNULL)
   subprocess.run(['dpkg-deb','-x',str(deb),str(td/('unpacked-'+arch))],check=True)
  # Negative control 1: reproduce run 47721885541 OpenStep plist rejection.
  (dyn/'LiquidFlashlight27.plist').write_text('{ Filter = { Bundles = ("com.apple.springboard"); }; }\n')
  try:bld.pack(stage,td/('bad-plist-'+arch+'.deb'),arch)
  except plistlib.InvalidFileException:pass
  else:raise AssertionError('OpenStep plist unexpectedly accepted')
  shutil.copyfile(P/'packaging/LiquidFlashlight27.plist',dyn/'LiquidFlashlight27.plist')
  # Negative control 2: Media dylib must reject Framework linkage.
  (dyn/'LiquidFlashlight27Media.dylib').write_bytes(synthetic_pkg_macho(arch,['/usr/lib/libSystem.B.dylib','/usr/lib/libobjc.A.dylib','/System/Library/Frameworks/UIKit.framework/UIKit']))
  try:bld.pack(stage,td/('bad-media-'+arch+'.deb'),arch)
  except AssertionError:pass
  else:raise AssertionError('Media framework linkage unexpectedly accepted')
print('LF27_ARCHIVE_AND_CODEDIRECTORY_PARSER_OK synthetic_fixture=true hardware_test=false')
