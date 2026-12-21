#!/usr/bin/env python3
"""MANUAL ONLY. Never invoked by checks, CI, upload, or Makefile defaults.
Requires a NEW explicit build authorization. This script has NOT been executed.
Produces native rootless arm64 or RootHide arm64e dylibs and a .deb on macOS/Xcode only.
No install, dispatch, upload, injection or respring support.
"""
from pathlib import Path
import argparse, os, platform, plistlib, shutil, subprocess, importlib.util, hashlib, json
P=Path(__file__).resolve().parents[1]
def main():
    a=argparse.ArgumentParser()
    a.add_argument('--authorization',required=True,choices=['I_HAVE_NEW_EXPLICIT_BUILD_PERMISSION'])
    a.add_argument('--scheme',required=True,choices=['rootless','roothide'])
    args=a.parse_args()
    if (os.environ.get('CI') or os.environ.get('GITHUB_ACTIONS')) and os.environ.get('GITHUB_EVENT_NAME')!='workflow_dispatch':
        raise SystemExit('CI builds are manual workflow_dispatch only; push and PR refused')
    arch='arm64' if args.scheme=='rootless' else 'arm64e'
    architecture='iphoneos-'+arch
    prefix='var/jb' if args.scheme=='rootless' else ''
    if platform.system()!='Darwin': raise SystemExit('macOS + full Xcode required; no Linux substitutes')
    out=P/('build/manual-'+args.scheme)
    if out.exists(): raise SystemExit('Refuse overwriting existing output; archive it manually first')
    out.mkdir(parents=True)
    def run(cmd): subprocess.run([str(x) for x in cmd],cwd=P,check=True)
    sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
    tool=lambda n:['xcrun','--sdk','iphoneos',n]
    target=['-target',arch+'-apple-ios15.0','-isysroot',sdk]
    spec=importlib.util.spec_from_file_location('folder_lighting',P/'tools/folder-lighting.py')
    lighting=importlib.util.module_from_spec(spec);spec.loader.exec_module(lighting)
    shader=out/'TheseusFolder.metal'
    lightingProof=lighting.build(shader)
    run(tool('metal')+['-target','air64-apple-ios15.0','-isysroot',sdk,'-std=ios-metal2.4','-O2','-c',shader,'-o',out/'Theseus.air'])
    run(tool('metallib')+[out/'Theseus.air','-o',out/'Theseus.metallib'])
    raw=(out/'Theseus.metallib').read_bytes()
    if not raw.startswith(b'MTLB'): raise SystemExit('Invalid native metallib')
    lightingProof['compiledMetallibSHA256']=hashlib.sha256(raw).hexdigest()
    lightingProof['scheme']=args.scheme
    (out/'folder-lighting.json').write_text(json.dumps(lightingProof,indent=2)+'\n')
    (out/'GFTheseusMetallib.inc').write_text('#include <stddef.h>\nstatic const size_t kGFTheseusMetallibSize='+str(len(raw))+';\nstatic const unsigned char kGFTheseusMetallibBytes[]={'+','.join(map(str,raw))+'};\n')
    stage=out/'stage'; dylibs=stage/prefix/'Library/MobileSubstrate/DynamicLibraries'
    dylibs.mkdir(parents=True)
    for name,folder,frameworks in [('GlassFolder','src',['Foundation','UIKit','QuartzCore','CoreGraphics']),('GlassFolderBackboard','backboard',['Foundation','Metal'])]:
        objects=[]
        for src in sorted((P/folder).glob('*.mm')):
            obj=out/(src.stem+'.o')
            run(tool('clang++')+target+['-O2','-fPIC','-fblocks','-fobjc-arc','-std=c++17','-stdlib=libc++','-I'+str(P/'src'),'-I'+str(P/'backboard'),'-I'+str(out),'-c',src,'-o',obj])
            objects.append(obj)
        dest=dylibs/(name+'.dylib')
        flags=[]
        if args.scheme=='roothide':
            flags+=['-L'+str(P/'packaging/stubs'),'-Wl,-needed-lroothide']
        for framework in frameworks: flags+=['-framework',framework]
        run(tool('clang++')+target+['-dynamiclib','-lc++','-Wl,-undefined,error','-Wl,-install_name,@rpath/'+name+'.dylib',*flags,*objects,'-o',dest])
        run(['codesign','--force','--sign','-','--timestamp=none',dest])
        run(['codesign','--verify','--strict',dest])
        shutil.copyfile(P/folder/'Filter.plist',dylibs/(name+'.plist'))
    metadata=stage/'DEBIAN'; metadata.mkdir()
    control=(P/'control').read_text().replace('Architecture: iphoneos-arm64\n','Architecture: '+architecture+'\n')
    if args.scheme=='roothide': control=control.replace('Depends: mobilesubstrate, firmware (>= 15.0)','Depends: mobilesubstrate, firmware (>= 15.0), roothide (>= 0.0.1)')
    (metadata/'control').write_text(control)
    docs=stage/prefix/'usr/share/doc/com.ning.glassfolder'; docs.mkdir(parents=True)
    shutil.copyfile(P/'NOTICE',docs/'NOTICE')
    shutil.copyfile(P/'Vendor/Theseus/LICENSE',docs/'Theseus-LICENSE')
    shutil.copyfile(P/'Vendor/Theseus/NOTICE',docs/'Theseus-NOTICE')
    if args.scheme=='roothide': shutil.copyfile(P/'packaging/include/roothide/LICENSE',docs/'RootHide-LICENSE')
    total=sum(f.stat().st_size for f in stage.rglob('*') if f.is_file() and metadata not in f.parents)
    (metadata/'control').write_text(control+'Installed-Size: '+str(max(1,(total+1023)//1024))+'\n')
    version=dict(line.split(': ',1) for line in control.splitlines() if ': ' in line)['Version']
    deb=out/('com.ning.glassfolder_'+version+'_'+architecture+'.deb')
    import mkdeb
    mkdeb.build(stage,deb,int(os.environ.get('SOURCE_DATE_EPOCH','0')))
    run(['python3',P/'tools/verify-package.py','--scheme',args.scheme,'--deb',deb])
    print('Native local package only. No install, upload, dispatch or respring performed.')
if __name__=='__main__': main()
