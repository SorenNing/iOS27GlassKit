#!/usr/bin/env python3
"""Normalize deb archive ownership without modifying any packaged file bytes."""
import argparse,copy,gzip,hashlib,io,json,lzma,pathlib,tarfile

def members(data):
    assert data[:8]==b'!<arch>\n'
    result=[];offset=8
    while offset<len(data):
        header=data[offset:offset+60]
        assert len(header)==60 and header[58:60]==b'`\n'
        size=int(header[48:58]);body=data[offset+60:offset+60+size]
        assert len(body)==size
        result.append((header,header[:16].decode().strip().rstrip('/'),body))
        offset+=60+size+(size&1)
    assert offset==len(data)
    return result

def tar_bytes(name,data):
    if name.endswith('.lzma'):return lzma.decompress(data,format=lzma.FORMAT_ALONE)
    if name.endswith('.xz'):return lzma.decompress(data,format=lzma.FORMAT_XZ)
    if name.endswith('.gz'):return gzip.decompress(data)
    raise ValueError('unsupported tar compression: '+name)

def compress(name,data):
    if name.endswith('.lzma'):return lzma.compress(data,format=lzma.FORMAT_ALONE,preset=9|lzma.PRESET_EXTREME)
    if name.endswith('.xz'):
        # Compare against 0.3.59 using only standard, single-stream XZ/LZMA2.
        # No runtime unpacker or new decoder filters on the target device.
        def encode(lc,lp,pb,mb,depth):
            opts = dict(id=lzma.FILTER_LZMA2, preset=9|lzma.PRESET_EXTREME,
                        dict_size=mb*1024*1024, lc=lc, lp=lp, pb=pb, depth=depth)
            return lzma.compress(data, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64, filters=[opts])
        choices=[(3,0,2,4,0),(2,2,2,8,256),(1,2,2,8,512),(0,2,2,8,512),
                 (2,1,2,8,512),(3,0,2,8,512),(2,2,0,8,512),(3,1,2,8,512)]
        if not name.startswith('data.'): choices=choices[:1]
        best=None
        for style in choices:
            candidate=encode(*style)
            if best is None or len(candidate)<len(best): best=candidate
        assert lzma.decompress(best)==data
        return best
    if name.endswith('.gz'):return gzip.compress(data,compresslevel=9,mtime=0)
    raise ValueError('unsupported tar compression: '+name)

def entries(name,data):
    with tarfile.open(fileobj=io.BytesIO(tar_bytes(name,data))) as tar:
        out=[]
        for member in tar.getmembers():
            content=tar.extractfile(member).read() if member.isfile() else None
            out.append((member,content))
        return out

def signature(items):
    return [(m.name,m.type,m.mode,m.mtime,m.size,m.linkname,
             hashlib.sha256(content).hexdigest() if content is not None else None)
            for m,content in items]

def assert_no_pax_headers(raw_tar,label):
    offset=0
    while offset+512<=len(raw_tar):
        block=raw_tar[offset:offset+512]
        if block==b'\x00'*512:break
        tflag=chr(block[156]) if block[156] else ''
        assert tflag not in ('x','g'),f'{label}: unsupported PAX tar header type {tflag!r}'
        sz_s=block[124:136].rstrip(b'\x00 ').decode('ascii','replace')
        sz=int(sz_s,8) if sz_s else 0
        offset+=512+((sz+511)//512)*512

def normalize(source,destination):
    raw=source.read_bytes();original=members(raw);out=bytearray(b'!<arch>\n');count=0
    for header,name,data in original:
        body=data
        out_name=name
        if name.startswith(('data.tar.','control.tar.')):
            before=entries(name,data);buffer=io.BytesIO()
            # Use GNU tar format (longname 'L') so iOS dpkg never rejects PAX 'x' headers.
            with tarfile.open(fileobj=buffer,mode='w',format=tarfile.GNU_FORMAT) as tar:
                for member,content in before:
                    fixed=copy.copy(member);fixed.pax_headers={}
                    # Empty names make both dpkg and tar use numeric 0 on Linux and iOS.
                    fixed.uid=fixed.gid=0;fixed.uname=fixed.gname=''
                    tar.addfile(fixed,io.BytesIO(content) if content is not None else None)
            if name.startswith('data.tar.'):
                out_name='data.tar.xz'
            raw_tar=buffer.getvalue()
            assert_no_pax_headers(raw_tar,out_name)
            body=compress(out_name,raw_tar);after=entries(out_name,body)
            assert signature(before)==signature(after),'payload content/structure changed'
            assert all(m.uid==0 and m.gid==0 for m,_ in after)
            count+=len(after)
        name_field=out_name.encode().ljust(16)
        assert len(name_field)==16,out_name
        fixed_header=name_field+b'0'.ljust(12)+b'0'.ljust(6)+b'0'.ljust(6)+header[40:48]+str(len(body)).encode().ljust(10)+b'`\n'
        out.extend(fixed_header);out.extend(body)
        if len(body)&1:out.extend(b'\n')
    destination.parent.mkdir(parents=True,exist_ok=True)
    destination.write_bytes(out)
    return {'input':str(source),'input_sha256':hashlib.sha256(raw).hexdigest(),
            'output':str(destination),'sha256':hashlib.sha256(out).hexdigest(),'bytes':len(out),
            'normalized_entries':count,'file_bytes_modes_links_and_timestamps':'identical',
            'ownership':'numeric 0:0, empty owner/group names'}

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=pathlib.Path);parser.add_argument('output',type=pathlib.Path)
    args=parser.parse_args();print(json.dumps(normalize(args.source,args.output),indent=2))
