#!/usr/bin/env python3
"""MANUAL ONLY. Requires explicit authorization.
Builds native rootless arm64 or RootHide arm64e dylibs and .deb on macOS/Xcode.
"""
from pathlib import Path
import argparse, os, platform, shutil, subprocess

P = Path(__file__).resolve().parents[1]


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--authorization', required=True, choices=['I_HAVE_NEW_EXPLICIT_BUILD_PERMISSION'])
    a.add_argument('--scheme', required=True, choices=['rootless', 'roothide'])
    args = a.parse_args()
    if (os.environ.get('CI') or os.environ.get('GITHUB_ACTIONS')) and os.environ.get('GITHUB_EVENT_NAME') != 'workflow_dispatch':
        raise SystemExit('CI builds are manual workflow_dispatch only; push and PR refused')
    arch = 'arm64' if args.scheme == 'rootless' else 'arm64e'
    architecture = 'iphoneos-' + arch
    prefix = 'var/jb' if args.scheme == 'rootless' else ''
    if platform.system() != 'Darwin':
        raise SystemExit('macOS + full Xcode required; no Linux substitutes')
    out = P / ('build/manual-' + args.scheme)
    if out.exists():
        raise SystemExit('Refuse overwriting existing output; archive it manually first')
    out.mkdir(parents=True)

    def run(cmd):
        subprocess.run([str(x) for x in cmd], cwd=P, check=True)

    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    tool = lambda n: ['xcrun', '--sdk', 'iphoneos', n]
    target = ['-target', arch + '-apple-ios17.0', '-isysroot', sdk]

    stage = out / 'stage'
    dylibs = stage / prefix / 'Library/MobileSubstrate/DynamicLibraries'
    dylibs.mkdir(parents=True)
    obj = out / 'L3Menu.o'
    run(tool('clang++') + target + [
        '-O2', '-fPIC', '-fblocks', '-fobjc-arc', '-std=c++17',
        '-Wall', '-Wextra', '-Werror', '-c', P / 'src/L3Menu.mm', '-o', obj,
    ])
    dest = dylibs / 'Liquid3D.dylib'
    swift = tool('swiftc') + ['-target', arch + '-apple-ios17.0', '-sdk', sdk,
        '-swift-version', '5', '-O', '-whole-module-optimization', '-emit-library',
        '-module-name', 'Liquid3DPlatter', '-Xlinker', '-install_name',
        '-Xlinker', '@rpath/Liquid3D.dylib', '-lc++']
    for framework in ('Foundation', 'CoreFoundation', 'UIKit', 'QuartzCore', 'CoreGraphics', 'Accelerate'):
        swift += ['-framework', framework]
    if args.scheme == 'roothide':
        swift += ['-L' + str(P / 'packaging/stubs'), '-Xlinker', '-needed-lroothide']
    run(swift + [P / 'src/L3GlassPlatterView.swift', P / 'src/L3Material.swift', obj, '-o', dest])
    run(['codesign', '--force', '--sign', '-', '--timestamp=none', dest])
    run(['codesign', '--verify', '--strict', dest])
    shutil.copyfile(P / 'src/Filter.plist', dylibs / 'Liquid3D.plist')

    prefs = P / 'Prefs'
    bundle = stage / prefix / 'Library/PreferenceBundles/Liquid3DPrefs.bundle'
    loader = stage / prefix / 'Library/PreferenceLoader/Preferences'
    bundle.mkdir(parents=True)
    loader.mkdir(parents=True)
    executable = bundle / 'Liquid3DPrefs'
    link = ['-L' + str(P / 'packaging/stubs'), '-Wl,-needed-lroothide'] if args.scheme == 'roothide' else []
    run(tool('clang') + target + [
        '-O2', '-fblocks', '-fobjc-arc', '-std=c99', '-Wall', '-Wextra', '-Werror', '-bundle',
        '-F' + str(prefs / 'Stubs'), '-framework', 'Preferences', '-framework', 'UIKit',
        '-framework', 'Foundation', '-framework', 'CoreFoundation', '-framework', 'CoreGraphics',
        prefs / 'Liquid3DPrefsController.m', '-o', executable,
    ] + link)
    run(['codesign', '--force', '--sign', '-', '--timestamp=none', executable])
    run(['codesign', '--verify', '--strict', executable])
    for resource in ('Info.plist', 'Root.plist'):
        shutil.copyfile(prefs / 'Resources' / resource, bundle / resource)
    shutil.copyfile(prefs / 'entry.plist', loader / 'Liquid3D.plist')

    metadata = stage / 'DEBIAN'
    metadata.mkdir()
    control = (P / 'control').read_text().replace('Architecture: iphoneos-arm64\n', 'Architecture: ' + architecture + '\n')
    if args.scheme == 'roothide':
        control = control.replace(', preferenceloader\n', ', preferenceloader, roothide (>= 0.0.1)\n')
    docs = stage / prefix / 'usr/share/doc/com.ning.liquid3d'
    docs.mkdir(parents=True)
    shutil.copyfile(P / 'Vendor/GlassPlatter/NOTICE', docs / 'NOTICE')
    shutil.copyfile(P / 'Vendor/GlassPlatter/LICENSE', docs / 'GlassPlatter-LICENSE')
    if args.scheme == 'roothide':
        shutil.copyfile(P / 'packaging/include/roothide/LICENSE', docs / 'RootHide-LICENSE')

    total = sum(f.stat().st_size for f in stage.rglob('*') if f.is_file() and metadata not in f.parents)
    (metadata / 'control').write_text(control + 'Installed-Size: ' + str(max(1, (total + 1023) // 1024)) + '\n')
    version = dict(line.split(': ', 1) for line in control.splitlines() if ': ' in line)['Version']
    deb = out / ('com.ning.liquid3d_' + version + '_' + architecture + '.deb')
    import mkdeb
    mkdeb.build(stage, deb, int(os.environ.get('SOURCE_DATE_EPOCH', '0')))
    run(['python3', P / 'tools/verify-package.py', '--scheme', args.scheme, '--deb', deb])
    print('Native local package built and verified.')


if __name__ == '__main__':
    main()
