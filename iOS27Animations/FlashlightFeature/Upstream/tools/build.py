#!/usr/bin/env python3
"""Native Xcode-only dual-architecture build. No Linux arm64e substitution."""
from pathlib import Path
import argparse,gzip,hashlib,io,json,lzma,plistlib,shutil,struct,subprocess,sys,tarfile
P=Path(__file__).resolve().parents[1]
PKG='com.ning.liquidflashlight27'
RESOURCE=P/'firmware-original/24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework'
POSTINST=(
 '#!/bin/sh\n'
 'PATH="/usr/bin:/bin:/usr/sbin:/sbin:/var/jb/usr/bin:/var/jb/bin:$PATH"\n'
 'for p in mediaserverd cameracaptured; do\n'
 '    killall -9 "$p" >/dev/null 2>&1 || launchctl kickstart -k "system/com.apple.$p" >/dev/null 2>&1 || true\n'
 'done\n'
 'exit 0\n'
).encode()
def run(args):
 print('+',' '.join(map(str,args)),flush=True)
 subprocess.run(list(map(str,args)),check=True,cwd=P)
def tarpack(entries):
 buf=io.BytesIO();dirs={'.'}
 for name,_,_ in entries:
  path=Path(name)
  assert not path.is_absolute() and '..' not in path.parts
  dirs.update(str(x) for x in path.parents)
 with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
  for d in sorted(dirs,key=lambda x:(len(Path(x).parts),x)):
   ti=tarfile.TarInfo('./' if d=='.' else './'+d+'/');ti.type=tarfile.DIRTYPE;ti.mode=0o755;ti.uid=ti.gid=0;ti.uname=ti.gname='root';ti.mtime=0;t.addfile(ti)
  for name,data,mode in entries:
   ti=tarfile.TarInfo('./'+name);ti.size=len(data);ti.mode=mode;ti.uid=ti.gid=0;ti.uname=ti.gname='root';ti.mtime=0;t.addfile(ti,io.BytesIO(data))
 return buf.getvalue()
def pack(stage,out,arch):
 files=sorted(x for x in stage.rglob('*') if x.is_file())
 control='\n'.join('Architecture: iphoneos-'+arch if x.startswith('Architecture:') else x for x in (P/'control').read_text().splitlines())+'\n'
 control+='Installed-Size: '+str((sum(x.stat().st_size for x in files)+1023)//1024)+'\n'
 md5=''.join(hashlib.md5(f.read_bytes()).hexdigest()+'  '+str(f.relative_to(stage))+'\n' for f in files)
 entries=[(str(f.relative_to(stage)),f.read_bytes(),0o755 if f.suffix=='.dylib' else 0o644) for f in files]
 ctl_entries=[('control',control.encode(),0o644),('md5sums',md5.encode(),0o644),('postinst',POSTINST,0o755)]
 parts=[('debian-binary',b'2.0\n'),('control.tar.gz',gzip.compress(tarpack(ctl_entries),mtime=0)),('data.tar.xz',lzma.compress(tarpack(entries),format=lzma.FORMAT_XZ,check=lzma.CHECK_CRC64,filters=[{'id':lzma.FILTER_LZMA2,'preset':9|lzma.PRESET_EXTREME,'dict_size':1<<20}]))]
 result=bytearray(b'!<arch>\n')
 for name,data in parts:
  result+=f'{name+"/":<16}{0:<12}{0:<6}{0:<6}{"100644":<8}{len(data):<10}`\n'.encode()+data
  if len(data)%2:result+=b'\n'
 out.write_bytes(result)
 from verify import verify_deb
 return verify_deb(out,arch)
def compile_slice(slice_arch,sdk,cache):
 if slice_arch in cache:return cache[slice_arch]
 out=P/'build'/'slices'/slice_arch;out.mkdir(parents=True,exist_ok=True)
 common=['xcrun','--sdk','iphoneos','clang++','-target',slice_arch+'-apple-ios17.0','-isysroot',sdk,'-fblocks','-O2','-fvisibility=hidden','-Wall','-Wextra','-Werror','-Wno-deprecated-declarations','-I',P/'backend','-I',P/'frontend','-I',P/'integration']
 cores=[P/'backend/LF27BeamProtocol.c',P/'backend/LF27BackendCore.c']
 targets=[('LiquidFlashlight27',[*sorted((P/'src').glob('*.mm')),*sorted((P/'frontend').glob('*.mm')),*sorted((P/'integration').glob('*.mm')),P/'backend/LF27TorchBridge.mm',*cores]),('LiquidFlashlight27Media',[P/'backend/LF27Media.mm',*cores])]
 built={}
 for name,sources in targets:
  assert sources and all(x.is_file() for x in sources),(name,sources)
  objects=[]
  for source in sources:
   obj=out/(source.stem+'.o')
   flags=['-x','c','-std=c11'] if source.suffix=='.c' else ['-x','objective-c++','-std=c++17','-fobjc-arc']
   run(common+flags+['-c',source,'-o',obj]);objects.append(obj)
  dst=out/(name+'.dylib')
  cmd=common+['-dynamiclib',*objects,'-Wl,-install_name,@rpath/'+name+'.dylib','-Wl,-undefined,error']
  # No UIKit/QuartzCore dependency is allowed in mediaserverd/cameracaptured.
  frameworks=['Foundation','CoreFoundation','UIKit','CoreGraphics','QuartzCore'] if name=='LiquidFlashlight27' else []
  for fw in frameworks:cmd+=['-framework',fw]
  # ARC retains libdispatch objects even without Foundation. Object-only linking
  # does not make clang++ add libobjc; keep Media's runtime dependency explicit.
  if name=='LiquidFlashlight27Media':cmd+=['-lobjc']
  run(cmd+['-o',dst]);run(['codesign','--force','--sign','-','--timestamp=none',dst]);run(['codesign','--verify','--strict','--all-architectures',dst])
  undefined=subprocess.check_output(['nm','-u',dst],text=True)
  assert not any('LF27' in line for line in undefined.splitlines()),('unresolved internal symbol',undefined)
  b=dst.read_bytes();cpu,sub=struct.unpack_from('<II',b,4)
  assert b[:4]==b'\xcf\xfa\xed\xfe' and cpu==0x100000c and sub==(0x80000002 if slice_arch=='arm64e' else 0),(name,hex(cpu),hex(sub))
  built[name]=dst
 cache[slice_arch]=built
 return built
def build(arch,sdk,slice_cache=None):
 if slice_cache is None:slice_cache={}
 out=P/'build'/arch;out.mkdir(parents=True,exist_ok=True)
 products=[]
 if arch=='arm64e':
  arm64e=compile_slice('arm64e',sdk,slice_cache)
  for name in ('LiquidFlashlight27','LiquidFlashlight27Media'):
   dst=out/(name+'.dylib');shutil.copyfile(arm64e[name],dst)
   run(['codesign','--verify','--strict','--all-architectures',dst])
   products.append((name,dst))
 else:
  # Normal Rootless (iphoneos-arm64.deb) must carry Fat arm64 + arm64e slices so
  # A12+ arm64e SpringBoard/mediaserverd/cameracaptured processes on Dopamine/NathanLR load it.
  arm64=compile_slice('arm64',sdk,slice_cache)
  arm64e=compile_slice('arm64e',sdk,slice_cache)
  for name in ('LiquidFlashlight27','LiquidFlashlight27Media'):
   dst=out/(name+'.dylib')
   run(['lipo','-create','-output',dst,arm64[name],arm64e[name]])
   run(['codesign','--force','--sign','-','--timestamp=none',dst])
   run(['codesign','--verify','--strict','--all-architectures',dst])
   products.append((name,dst))
 stage=out/'stage'
 if stage.exists():shutil.rmtree(stage)
 root=stage/('var/jb' if arch=='arm64' else '')
 dylibs=root/'Library/MobileSubstrate/DynamicLibraries';dylibs.mkdir(parents=True)
 for name,dst in products:
  shutil.copyfile(dst,dylibs/dst.name);shutil.copyfile(P/'packaging'/(name+'.plist'),dylibs/(name+'.plist'))
 bundle=root/'Library/Application Support/LiquidFlashlight27.bundle';bundle.mkdir(parents=True)
 for f in sorted(RESOURCE.rglob('*')):
  if not f.is_file():continue
  dst=bundle/f.relative_to(RESOURCE);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(f,dst)
 version=next(x.split(': ',1)[1] for x in (P/'control').read_text().splitlines() if x.startswith('Version:'))
 (bundle/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':'com.ning.liquidflashlight27.resources','CFBundleName':'LiquidFlashlight27','CFBundlePackageType':'BNDL','CFBundleVersion':version}))
 docs=root/'usr/share/doc'/PKG;docs.mkdir(parents=True)
 for name in ['README.md','NOTICE.md','firmware-manifest.json']:shutil.copyfile(P/name,docs/name)
 dist=P/'dist';dist.mkdir(exist_ok=True)
 deb=dist/(PKG+'_'+version+'_iphoneos-'+arch+'.deb')
 return pack(stage,deb,arch)
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('--arch',choices=['both','arm64','arm64e'],default='both');a=ap.parse_args()
 if sys.platform!='darwin':raise SystemExit('Requires macOS Xcode; local portable tests are not an iOS build.')
 sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
 cache={}
 rows=[build(arch,sdk,cache) for arch in (['arm64','arm64e'] if a.arch=='both' else [a.arch])]
 (P/'dist/build-receipt.json').write_text(json.dumps(rows,indent=2)+'\n')
 (P/'dist/SHA256SUMS').write_text(''.join(x['sha256']+'  '+x['file']+'\n' for x in rows))
 print(json.dumps(rows,indent=2))
