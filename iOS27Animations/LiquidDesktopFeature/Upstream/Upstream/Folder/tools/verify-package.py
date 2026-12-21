#!/usr/bin/env python3
"""Inspect an existing package only. Never builds, installs, injects or uploads."""
from pathlib import Path, PurePosixPath
import argparse, hashlib, io, json, platform, plistlib, struct, subprocess, tarfile, tempfile

def digest(raw): return hashlib.sha256(raw).hexdigest()
def require(ok,message):
    if not ok: raise ValueError(message)
def macho(raw,arch):
    require(len(raw)>=32,'Truncated Mach-O')
    magic,cpu,subtype,filetype,count,size,flags,reserved=struct.unpack_from('<8I',raw)
    require(magic==0xfeedfacf and cpu==0x100000c and filetype==6,'Not a thin arm64 MH_DYLIB')
    require(subtype=={'rootless':0,'roothide':0x80000002}[arch],'Wrong genuine CPU subtype')
    require(32+size<=len(raw),'Load commands exceed file')
    pos=32; dependencies=[]; signature=False
    for _ in range(count):
        require(pos+8<=32+size,'Truncated load command')
        cmd,cmdsize=struct.unpack_from('<II',raw,pos)
        require(cmdsize>=8 and pos+cmdsize<=32+size,'Invalid load command size')
        if cmd in (0xc,0x80000018,0x8000001f,0x80000023):
            require(cmdsize>=24,'Short dylib command')
            offset=struct.unpack_from('<I',raw,pos+8)[0]
            require(24<=offset<cmdsize,'Invalid dylib name offset')
            dependencies.append(raw[pos+offset:pos+cmdsize].split(b'\0')[0].decode())
        if cmd==0x1d:
            require(cmdsize>=16,'Short signature command')
            off,length=struct.unpack_from('<II',raw,pos+8)
            require(length>0 and off+length<=len(raw),'Invalid signature region')
            require(raw[off:off+4]==b'\xfa\xde\x0c\xc0','Missing embedded signature superblob')
            signature=True
        pos+=cmdsize
    require(pos==32+size,'Load command size mismatch')
    require(signature,'Missing LC_CODE_SIGNATURE')
    root='@loader_path/.jbroot/usr/lib/libroothide.dylib'
    require((root in dependencies)==(arch=='roothide'),'RootHide dependency isolation failed')
    return {'cpuType':hex(cpu),'cpuSubtype':hex(subtype),'fileType':'MH_DYLIB','embeddedSignature':True,'dependencies':dependencies}

def ar_members(raw):
    require(raw.startswith(b'!<arch>\n'),'Not Debian ar')
    pos=8; members={}
    while pos<len(raw):
        require(pos+60<=len(raw),'Truncated ar')
        header=raw[pos:pos+60]; require(header[58:60]==b'`\n','Bad ar header')
        name=header[:16].decode().strip().rstrip('/'); length=int(header[48:58])
        require(name not in members and length>=0,'Duplicate or invalid ar member')
        pos+=60; require(pos+length<=len(raw),'Truncated ar content')
        members[name]=raw[pos:pos+length]; pos+=length+(length%2)
    require(pos==len(raw),'Invalid ar padding'); return members

def unpack(raw):
    files={}; modes={}
    with tarfile.open(fileobj=io.BytesIO(raw),mode='r:gz') as archive:
        for member in archive.getmembers():
            path=PurePosixPath(member.name)
            require(not path.is_absolute() and '..' not in path.parts,'Unsafe archive path')
            require(member.uid==0 and member.gid==0,'Non-root package ownership')
            require(member.isfile() or member.isdir(),'Unexpected link/special member')
            if not member.isfile(): continue
            key=str(path); require(key not in files,'Duplicate archive path')
            files[key]=archive.extractfile(member).read(); modes[key]=member.mode
    return files,modes

def verify(deb,scheme):
    raw=deb.read_bytes(); members=ar_members(raw)
    require(set(members)=={'debian-binary','control.tar.gz','data.tar.gz'},'Unexpected deb members/compression')
    require(members['debian-binary']==b'2.0\n','Not Debian 2.0')
    controls,_=unpack(members['control.tar.gz']); files,modes=unpack(members['data.tar.gz'])
    require(set(controls)=={'control','md5sums'},'Unexpected maintainer scripts or metadata')
    control=dict(line.split(': ',1) for line in controls['control'].decode().splitlines() if line)
    require(control.get('Architecture')==('iphoneos-arm64' if scheme=='rootless' else 'iphoneos-arm64e'),'Wrong package architecture')
    require(control.get('Name')=='Folder 27' and control.get('Package')=='com.ning.glassfolder','Wrong package identity')
    require(control.get('Author')=='Ning' and control.get('Maintainer')=='Ning','Wrong authorship')
    require(int(control.get('Installed-Size','0'))>0,'Missing Installed-Size')
    require(('roothide (>= 0.0.1)' in control['Depends'])==(scheme=='roothide'),'Wrong runtime dependency')
    prefix='var/jb/' if scheme=='rootless' else ''
    base=prefix+'Library/MobileSubstrate/DynamicLibraries/'
    docs=prefix+'usr/share/doc/com.ning.glassfolder/'
    expected={base+n+e for n in ('GlassFolder','GlassFolderBackboard') for e in ('.dylib','.plist')}
    expected|={docs+n for n in ('NOTICE','Theseus-LICENSE','Theseus-NOTICE')}
    if scheme=='roothide': expected.add(docs+'RootHide-LICENSE')
    require(set(files)==expected,'Unexpected/missing package payload paths')
    md5={line.split('  ',1)[1]:line.split('  ',1)[0] for line in controls['md5sums'].decode().splitlines()}
    require(set(md5)==set(files),'Incomplete md5sums')
    require(all(hashlib.md5(data).hexdigest()==md5[name] for name,data in files.items()),'Payload hash mismatch')
    bins=[]
    require(platform.system()=='Darwin','Strict codesign verification requires macOS; do not report signature passed on Linux')
    with tempfile.TemporaryDirectory(prefix='gf-verify-') as temp:
        for name,bundle in [('GlassFolder','com.apple.springboard'),('GlassFolderBackboard','com.apple.backboardd')]:
            path=base+name+'.dylib'; require(modes[path]&0o111,'Dylib not executable')
            info=macho(files[path],scheme)
            require(plistlib.loads(files[base+name+'.plist'])=={'Filter':{'Bundles':[bundle]}},'Wrong injection filter')
            target=Path(temp)/(name+'.dylib'); target.write_bytes(files[path])
            result=subprocess.run(['codesign','--verify','--strict','--verbose=4',str(target)],capture_output=True,text=True)
            require(result.returncode==0,'codesign strict verification failed: '+result.stderr)
            info.update({'path':path,'sha256':digest(files[path]),'codesignStrictPassed':True}); bins.append(info)
    report={'scheme':scheme,'deb':deb.name,'bytes':len(raw),'sha256':digest(raw),'control':control,'binaries':bins,'files':{name:digest(data) for name,data in sorted(files.items())},'passed':True,'deviceTested':False}
    output=deb.with_name(deb.stem+'-verification.json'); output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report,ensure_ascii=False,indent=2)); return report

def main():
    p=argparse.ArgumentParser(); p.add_argument('--scheme',choices=['rootless','roothide'],required=True); p.add_argument('--deb',type=Path,required=True)
    a=p.parse_args(); verify(a.deb,a.scheme)
if __name__=='__main__': main()
