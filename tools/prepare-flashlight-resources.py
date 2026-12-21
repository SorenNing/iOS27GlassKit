#!/usr/bin/env python3
"""Prepare LiquidFlashlight27 firmware bundle and compile LiquidFlashlight27Media.dylib."""
import argparse
import hashlib
import json
import pathlib
import plistlib
import shutil
import struct
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
UPSTREAM = ROOT / 'iOS27Animations' / 'FlashlightFeature' / 'Upstream'
FW_PREFIX = '24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework/'


def prepare_bundle(out_dir: pathlib.Path) -> pathlib.Path:
    manifest = json.loads((UPSTREAM / 'firmware-manifest.json').read_text(encoding='utf-8'))
    bundle = out_dir / 'LiquidFlashlight27.bundle'
    if bundle.exists():
        shutil.rmtree(bundle)
    bundle.mkdir(parents=True, exist_ok=True)
    count = 0
    lossless = UPSTREAM.parent / 'Lossless'
    images = json.loads((lossless/'manifest.json').read_text())
    before = after = pngs = 0
    for row in manifest['files']:
        if not row['path'].startswith(FW_PREFIX):
            continue
        src = UPSTREAM / 'firmware-original' / row['path']
        data = src.read_bytes()
        assert len(data) == row['bytes'] and hashlib.sha256(data).hexdigest() == row['sha256'], str(src)
        dst = bundle / row['path'][len(FW_PREFIX):]
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.suffix == '.png':
            # Frozen optipng -nx -o2 outputs. Original inputs are never overwritten.
            candidate = (lossless / (row['sha256'] + '.png')).read_bytes()
            digest, _, mode, w, h = images[row['sha256']]
            assert hashlib.sha256(candidate).hexdigest() == digest
            assert candidate[:33] == data[:33] and len(candidate) <= len(data)
            assert struct.unpack_from('>II', candidate, 16) == (w, h)
            before += len(data)
            after += len(candidate)
            pngs += 1
            data = candidate
        dst.write_bytes(data)
        count += 1
    assert pngs == 17 and len(images) == 16
    print('Lossless PNG bytes:', before, '->', after)
    assert count == 26, f'Expected 26 firmware files, got {count}'
    version = next(
        line.split(': ', 1)[1]
        for line in (ROOT / 'iOS27Animations' / 'control').read_text(encoding='utf-8').splitlines()
        if line.startswith('Version: ')
    )
    (bundle / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'com.ning.ios2627anims.flashlightresources',
        'CFBundleName': 'LiquidFlashlight27',
        'CFBundlePackageType': 'BNDL',
        'CFBundleVersion': version,
    }, fmt=plistlib.FMT_XML, sort_keys=True))
    print(f'prepared flashlight resource bundle ({count} files): {bundle}')
    return bundle


def compile_media_slice(slice_arch: str, sdk: str, work: pathlib.Path) -> pathlib.Path:
    out = work / 'slices' / slice_arch
    out.mkdir(parents=True, exist_ok=True)
    backend = UPSTREAM / 'backend'
    common = [
        'xcrun', '--sdk', 'iphoneos', 'clang++',
        '-target', f'{slice_arch}-apple-ios16.0',
        '-isysroot', sdk,
        '-fblocks', '-O2', '-fvisibility=hidden',
        '-Wall', '-Wextra', '-Werror', '-Wno-deprecated-declarations',
        '-I', str(backend),
    ]
    sources = [backend / 'LF27Media.mm', backend / 'LF27BeamProtocol.c', backend / 'LF27BackendCore.c']
    objects = []
    for src in sources:
        obj = out / (src.stem + '.o')
        flags = ['-x', 'c', '-std=c11'] if src.suffix == '.c' else ['-x', 'objective-c++', '-std=c++17', '-fobjc-arc']
        subprocess.run(common + flags + ['-c', str(src), '-o', str(obj)], check=True)
        objects.append(obj)
    dst = out / 'LiquidFlashlight27Media.dylib'
    subprocess.run(
        common + [
            '-dynamiclib', *map(str, objects),
            '-Wl,-install_name,@rpath/LiquidFlashlight27Media.dylib',
            '-Wl,-undefined,error', '-lobjc', '-o', str(dst),
        ],
        check=True,
    )
    subprocess.run(['xcrun','strip','-x',str(dst)], check=True)
    subprocess.run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(dst)], check=True)
    subprocess.run(['codesign', '--verify', '--strict', '--all-architectures', str(dst)], check=True)
    undefined = subprocess.check_output(['nm', '-u', str(dst)], text=True)
    assert not any('LF27' in line for line in undefined.splitlines()), undefined
    raw = dst.read_bytes()
    cpu, sub = struct.unpack_from('<II', raw, 4)
    assert raw[:4] == b'\xcf\xfa\xed\xfe' and cpu == 0x100000c and sub == (0x80000002 if slice_arch == 'arm64e' else 0)
    return dst


def build_media(out_dir: pathlib.Path, arch: str) -> pathlib.Path:
    if sys.platform != 'darwin':
        raise SystemExit('--build-media requires macOS Xcode')
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    work = out_dir / 'media-build'
    work.mkdir(parents=True, exist_ok=True)
    dst = out_dir / 'LiquidFlashlight27Media.dylib'
    if arch == 'arm64e':
        thin = compile_media_slice('arm64e', sdk, work)
        shutil.copyfile(thin, dst)
        subprocess.run(['codesign', '--verify', '--strict', '--all-architectures', str(dst)], check=True)
    else:
        s64 = compile_media_slice('arm64', sdk, work)
        s64e = compile_media_slice('arm64e', sdk, work)
        subprocess.run(['lipo', '-create', '-output', str(dst), str(s64), str(s64e)], check=True)
        subprocess.run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(dst)], check=True)
        subprocess.run(['codesign', '--verify', '--strict', '--all-architectures', str(dst)], check=True)
    shutil.copyfile(UPSTREAM / 'packaging' / 'LiquidFlashlight27Media.plist', out_dir / 'LiquidFlashlight27Media.plist')
    print(f'compiled media helper ({arch}): {dst}')
    return dst


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('output', type=pathlib.Path)
    ap.add_argument('--build-media', action='store_true')
    ap.add_argument('--arch', choices=['arm64', 'arm64e'], default='arm64e')
    args = ap.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    prepare_bundle(out)
    if args.build_media:
        build_media(out, args.arch)


if __name__ == '__main__':
    main()
