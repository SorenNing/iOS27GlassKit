#!/usr/bin/env python3
"""Compile ONLY original 27TabBar Metal into its independent resources bundle.

No Swift/ObjC compilation, linking, dylib, signing, packaging, syncing or install.
--plan is read-only and never invokes xcrun. Actual compilation requires Xcode.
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
from source_tools import ROOT, UPSTREAM, json_bytes, sha, verify_upstream

VENDOR = UPSTREAM / 'Vendor/Theseus'
SHADER = VENDOR / 'Sources/Theseus/Shaders/TheseusShaders.metal'
INSTALL_RELATIVE = 'Library/Application Support/iOS27Animations/TabBarResources.bundle'
BUNDLE_ID = 'com.ning.ios2627anims.tabbarresources'
VERSION = '0.6.7'
MIN_IOS = '16.0'


def commands(sdk, directory):
    air = str(Path(directory) / 'I27TB_Theseus.air')
    metal = str(Path(directory) / 'default.metallib')
    return [
        ['xcrun', '--sdk', 'iphoneos', 'metal', '-target', 'air64-apple-ios' + MIN_IOS,
         '-isysroot', str(sdk), '-std=ios-metal2.4', '-O2', '-c', str(SHADER), '-o', air],
        ['xcrun', '--sdk', 'iphoneos', 'metallib', air, '-o', metal],
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', '--bundle', type=Path,
                        default=ROOT / 'Generated/TabBarResources.bundle',
                        help='output .bundle directory; package it at ' + INSTALL_RELATIVE)
    parser.add_argument('--sdk', type=Path, help='explicit iPhoneOS SDK (otherwise xcrun selects it)')
    parser.add_argument('--plan', action='store_true', help='print commands/metadata, never compile or write')
    args = parser.parse_args()
    if args.output.name != 'TabBarResources.bundle':
        parser.error('output directory basename must be TabBarResources.bundle')
    verify_upstream()
    inputs = {str(p.relative_to(ROOT)): sha(p.read_bytes()) for p in
              (SHADER, VENDOR / 'LICENSE', VENDOR / 'NOTICE')}
    info = {'CFBundleIdentifier': BUNDLE_ID, 'CFBundleName': 'TabBarResources',
            'CFBundlePackageType': 'BNDL', 'CFBundleVersion': VERSION,
            'CFBundleShortVersionString': VERSION, 'MinimumOSVersion': MIN_IOS}
    if args.plan:
        print(json.dumps({'output': str(args.output), 'install_relative': INSTALL_RELATIVE,
                          'info_plist': info, 'input_hashes': inputs,
                          'commands': commands(args.sdk or '$IPHONEOS_SDK', '$TEMP'),
                          'copies': ['LICENSE', 'NOTICE'], 'compilation_executed': False}, indent=2))
        return
    if not shutil.which('xcrun'):
        raise SystemExit('Metal compilation requires macOS/Xcode xcrun; use --plan for read-only inspection')
    sdk = args.sdk or Path(subprocess.check_output(
        ['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip())
    with tempfile.TemporaryDirectory(prefix='i27tb-metal-') as tmp:
        for command in commands(sdk, tmp):
            print('+ ' + ' '.join(command), flush=True)
            subprocess.run(command, check=True)
        metallib = (Path(tmp) / 'default.metallib').read_bytes()
    if not metallib.startswith(b'MTLB') or len(metallib) <= 8192:
        raise ValueError('Invalid/truncated Metal library')
    verify_upstream()
    payload = {'default.metallib': metallib, 'Info.plist': plistlib.dumps(info, sort_keys=True),
               **{name: (VENDOR / name).read_bytes() for name in ('LICENSE', 'NOTICE')}}
    receipt = {'schema': 1, 'input_hashes': inputs, 'install_relative': INSTALL_RELATIVE,
               'outputs': {name: sha(data) for name, data in sorted(payload.items())},
               'bundle_identifier': BUNDLE_ID, 'version': VERSION,
               'original_shader_unchanged': True, 'swift_or_objc_compiled': False}
    args.output.mkdir(parents=True, exist_ok=True)
    for name, data in payload.items():
        path = args.output / name
        if not path.exists() or path.read_bytes() != data:
            path.write_bytes(data)
    (args.output / 'resource-build-manifest.json').write_bytes(json_bytes(receipt))
    print('Prepared independent TabBarResources.bundle (not installed): ' + str(args.output))


if __name__ == '__main__':
    main()
