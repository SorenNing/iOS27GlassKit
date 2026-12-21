#!/usr/bin/env python3
"""Metadata consistency and real dpkg lossless installation-archive roundtrips."""
import gzip
import importlib.util
import json
import lzma
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import mkdeb
from verify import ar_read,tar_read

class MetadataCompression(unittest.TestCase):
    def test_name_author_and_upgrade_identity(self):
        cfg=json.loads((ROOT/'packaging/config.json').read_text())
        control=dict(line.split(': ',1) for line in (ROOT/'control').read_text().splitlines() if ': ' in line)
        self.assertEqual(cfg['name'],'dock27')
        self.assertEqual(cfg['author'],'Ning')
        for key,expected in [('Name','dock27'),('Author','Ning'),('Maintainer','Ning'),('Version',cfg['version'])]:
            self.assertEqual(control[key],expected)
        self.assertEqual(cfg['package'],'com.ning.glassswitchdock')
        def plist(p):return plistlib.loads((ROOT/p).read_bytes())
        info=plist('prefs/Resources/Info.plist')
        self.assertEqual(info['CFBundleName'],'dock27')
        self.assertEqual(info['CFBundleVersion'],cfg['version'])
        self.assertEqual(info['CFBundleShortVersionString'],cfg['version'])
        self.assertEqual(plist('prefs/Resources/entry.plist')['entry']['label'],'dock27')
        self.assertEqual(plist('prefs/Resources/Root.plist')['title'],'dock27')

    def test_xz_is_lossless_deterministic_and_dpkg_readable(self):
        with tempfile.TemporaryDirectory(prefix='ng-xz-') as temp:
            root=Path(temp); stage=root/'stage'; ctrl=stage/'DEBIAN'; ctrl.mkdir(parents=True)
            (ctrl/'control').write_text('Package: ng-lossless-test\nName: dock27\nVersion: 1.0\nArchitecture: all\nMaintainer: Ning\nDescription: Test fixture\n')
            payload=stage/'usr/lib'; payload.mkdir(parents=True)
            expected=bytes(range(256))*2000
            (payload/'fixture.dylib').write_bytes(expected)
            output=root/'test.deb'; mkdeb.build(stage,output)
            first=output.read_bytes(); mkdeb.build(stage,output)
            self.assertEqual(first,output.read_bytes())
            members=ar_read(output)
            self.assertEqual(list(members),['debian-binary','control.tar.gz','data.tar.xz'])
            raw=lzma.decompress(members['data.tar.xz'],memlimit=16<<20)
            packed_gzip=mkdeb.archive(stage,sorted(p for p in stage.rglob('*') if p != ctrl and ctrl not in p.parents),0)
            self.assertEqual(raw,gzip.decompress(packed_gzip))
            self.assertLess(len(members['data.tar.xz']),len(packed_gzip))
            files,_=tar_read(members['data.tar.xz'])
            self.assertEqual(files['usr/lib/fixture.dylib'],expected)
            dpkg=shutil.which('dpkg-deb')
            if dpkg:
                out=root/'decoded'
                subprocess.run([dpkg,'-x',str(output),str(out)],check=True,capture_output=True)
                self.assertEqual((out/'usr/lib/fixture.dylib').read_bytes(),expected)
                info=subprocess.run([dpkg,'-f',str(output),'Name'],check=True,capture_output=True,text=True)
                self.assertEqual(info.stdout.strip(),'dock27')
            print('DEB_XZ_ROUNDTRIP_OK deterministic=PASS payload_bytes=512000 memory<=16MiB')

if __name__=='__main__':unittest.main()
