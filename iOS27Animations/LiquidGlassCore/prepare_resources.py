#!/usr/bin/env python3
"""Compile @glass-hq/liquid-glass Metal shader (`LiquidGlassCore/LiquidGlass.metal`)
into the shared `LiquidGlassResources.bundle/default.metallib` used by all in-app glass modules.
"""
import argparse
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
import hashlib
import os

CORE_DIR = Path(__file__).resolve().parent

def sha(data):
    return hashlib.sha256(data).hexdigest()

def json_bytes(obj):
    return (json.dumps(obj, sort_keys=True, indent=2) + '\n').encode()

def verified_library():
    bundle = Path(os.environ['I27_GLASS_BUNDLE'])
    receipt = json.loads((bundle / 'resource-build-manifest.json').read_text())
    lib = bundle / 'default.metallib'
    data = lib.read_bytes()
    if not data.startswith(b'MTLB') or len(data) <= 4096 or sha(data) != receipt['outputs'][lib.name]:
        raise ValueError('Shared Metal library corrupt or mismatched')
    for src in (SHADER, HEADER):
        if sha(src.read_bytes()) != receipt['input_hashes']['LiquidGlassCore/' + src.name]:
            raise ValueError('Shared Metal inputs changed: ' + src.name)
    return lib

SHADER = CORE_DIR / 'LiquidGlass.metal'
HEADER = CORE_DIR / 'LGShaderTypes.h'
INSTALL_RELATIVE = 'Library/Application Support/iOS27Animations/LiquidGlassResources.bundle'
BUNDLE_ID = 'com.ning.ios2627anims.liquidglassresources'
VERSION = '1.0.31'
MIN_IOS = '16.0'


def commands(sdk, directory):
    air = str(Path(directory) / 'LiquidGlass.air')
    metal = str(Path(directory) / 'default.metallib')
    return [
        ['xcrun', '--sdk', 'iphoneos', 'metal', '-target', 'air64-apple-ios' + MIN_IOS,
         '-isysroot', str(sdk), '-std=ios-metal2.4', '-O2',
         '-I', str(CORE_DIR), '-c', str(SHADER), '-o', air],
        ['xcrun', '--sdk', 'iphoneos', 'metallib', air, '-o', metal],
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', '--bundle', type=Path,
                        default=CORE_DIR / 'Generated/LiquidGlassResources.bundle',
                        help='output .bundle directory; package it at ' + INSTALL_RELATIVE)
    parser.add_argument('--sdk', type=Path, help='explicit iPhoneOS SDK (otherwise xcrun selects it)')
    parser.add_argument('--plan', action='store_true', help='print commands/metadata, never compile or write')
    args = parser.parse_args()
    if args.output.name != 'LiquidGlassResources.bundle':
        parser.error('output directory basename must be LiquidGlassResources.bundle')
    if not SHADER.is_file() or not HEADER.is_file():
        raise FileNotFoundError(f'Missing LiquidGlassCore shader sources in {CORE_DIR}')
    inputs = {
        'LiquidGlassCore/LiquidGlass.metal': sha(SHADER.read_bytes()),
        'LiquidGlassCore/LGShaderTypes.h': sha(HEADER.read_bytes()),
    }
    info = {'CFBundleIdentifier': BUNDLE_ID, 'CFBundleName': 'LiquidGlassResources',
            'CFBundlePackageType': 'BNDL', 'CFBundleVersion': VERSION,
            'CFBundleShortVersionString': VERSION, 'MinimumOSVersion': MIN_IOS}
    if args.plan:
        print(json.dumps({'output': str(args.output), 'install_relative': INSTALL_RELATIVE,
                          'info_plist': info, 'input_hashes': inputs,
                          'commands': commands(args.sdk or '$IPHONEOS_SDK', '$TEMP'),
                          'compilation_executed': False}, indent=2))
        return
    if not shutil.which('xcrun'):
        raise SystemExit('Metal compilation requires macOS/Xcode xcrun; use --plan for read-only inspection')
    sdk = args.sdk or Path(subprocess.check_output(
        ['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip())
    with tempfile.TemporaryDirectory(prefix='i27lg-metal-') as tmp:
        for command in commands(sdk, tmp):
            print('+ ' + ' '.join(command), flush=True)
            subprocess.run(command, check=True)
        metallib = (Path(tmp) / 'default.metallib').read_bytes()
    if not metallib.startswith(b'MTLB') or len(metallib) <= 4096:
        raise ValueError('Invalid/truncated Metal library')
    payload = {'default.metallib': metallib, 'Info.plist': plistlib.dumps(info, sort_keys=True)}
    receipt = {'schema': 2, 'engine': '@glass-hq/liquid-glass', 'input_hashes': inputs,
               'install_relative': INSTALL_RELATIVE,
               'outputs': {name: sha(data) for name, data in sorted(payload.items())},
               'bundle_identifier': BUNDLE_ID, 'version': VERSION}
    args.output.mkdir(parents=True, exist_ok=True)
    for name, data in payload.items():
        path = args.output / name
        if not path.exists() or path.read_bytes() != data:
            path.write_bytes(data)
    (args.output / 'resource-build-manifest.json').write_bytes(json_bytes(receipt))
    print('Prepared @glass-hq/liquid-glass LiquidGlassResources.bundle: ' + str(args.output))


if __name__ == '__main__':
    main()
