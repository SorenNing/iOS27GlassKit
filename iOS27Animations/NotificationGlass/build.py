#!/usr/bin/env python3
"""Compile integrated NotificationGlass using the unified @glass-hq/liquid-glass clear Metal shader."""
import argparse
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
CORE = HERE.parent / 'LiquidGlassCore'


def write_metallib_inc(metallib_path: Path, inc_path: Path):
    data = metallib_path.read_bytes()
    hex_bytes = ', '.join(f'0x{b:02x}' for b in data)
    content = (
        '#pragma once\n'
        '#include <stddef.h>\n'
        '#include <stdint.h>\n'
        f'static const uint8_t kGFTheseusMetallibBytes[] = {{ {hex_bytes} }};\n'
        f'static const size_t kGFTheseusMetallibSize = {len(data)}U;\n'
    )
    inc_path.write_text(content)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--stage', required=True, help='Path to stage root containing Library/MobileSubstrate/DynamicLibraries')
    parser.add_argument('--scheme', required=True, choices=['rootless', 'roothide'])
    args = parser.parse_args()

    if platform.system() != 'Darwin':
        raise SystemExit('macOS + Xcode required to compile NotificationGlass')

    arch = 'arm64' if args.scheme == 'rootless' else 'arm64e'
    stage_root = Path(args.stage).resolve()
    dylibs = stage_root / 'Library/MobileSubstrate/DynamicLibraries'
    dylibs.mkdir(parents=True, exist_ok=True)

    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    tool = lambda name: ['xcrun', '--sdk', 'iphoneos', name]
    target = ['-target', f'{arch}-apple-ios16.0', '-isysroot', sdk]

    cxx_flags = ['-O2', '-fPIC', '-fblocks', '-fobjc-arc', '-std=c++17', '-Wall', '-Wextra', '-Werror']
    link_flags = ['-dynamiclib', '-lc++', '-Wl,-undefined,error', '-Wl,-twolevel_namespace']
    if args.scheme == 'roothide':
        cxx_flags.append('-fno-ptrauth-objc-class-ro')
        link_flags += ['-L' + str(HERE / 'stubs'), '-Wl,-needed-lroothide']

    def run(cmd):
        subprocess.run([str(x) for x in cmd], cwd=HERE, check=True)

    with tempfile.TemporaryDirectory(prefix='i27-notifglass-') as tmp:
        out = Path(tmp)

        # 1. Compile unified @glass-hq/liquid-glass LiquidGlass.metal -> LN.metallib -> LNTheseusMetallib.inc
        air = out / 'LiquidGlass.air'
        metallib = out / 'LN.metallib'
        inc = out / 'LNTheseusMetallib.inc'
        run(tool('metal') + [
            '-target', 'air64-apple-ios15.0', '-isysroot', sdk, '-std=ios-metal2.4', '-O2',
            '-I', CORE,
            '-c', CORE / 'LiquidGlass.metal', '-o', air,
        ])
        run(tool('metallib') + [air, '-o', metallib])
        write_metallib_inc(metallib, inc)

        # 2. SpringBoard frontend (LiquidNotification.dylib)
        sb_obj = out / 'LNNotification.o'
        run(tool('clang++') + target + cxx_flags + ['-c', HERE / 'src/LNNotification.mm', '-o', sb_obj])
        sb_dest = dylibs / 'LiquidNotification.dylib'
        run(tool('clang++') + target + link_flags + [
            '-Wl,-install_name,@rpath/LiquidNotification.dylib',
            '-framework', 'Foundation', '-framework', 'UIKit', '-framework', 'QuartzCore', '-framework', 'CoreGraphics',
            sb_obj, '-o', sb_dest,
        ])
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', sb_dest])
        run(['codesign', '--verify', '--strict', sb_dest])
        shutil.copyfile(HERE / 'src/Filter.plist', dylibs / 'LiquidNotification.plist')

        # 3. backboardd Metal backend (LiquidNotificationBackboard.dylib) using unified LGBackboardClearRenderer
        bb_srcs = [
            HERE / 'backboard/LNBackboardRegister.mm',
            HERE / 'backboard/GFBackboardResolver.mm',
            HERE / 'backboard/GFBackboardRender.mm',
            HERE / 'backboard/GFTheseusClearRenderer.mm',
            CORE / 'LGBackboardClearRenderer.mm',
        ]
        bb_objs = []
        for src in bb_srcs:
            obj = out / (src.stem + '.o')
            run(tool('clang++') + target + cxx_flags + ['-I' + str(out), '-I' + str(CORE), '-c', src, '-o', obj])
            bb_objs.append(obj)
        bb_dest = dylibs / 'LiquidNotificationBackboard.dylib'
        run(tool('clang++') + target + link_flags + [
            '-Wl,-install_name,@rpath/LiquidNotificationBackboard.dylib',
            '-framework', 'Foundation', '-framework', 'CoreFoundation',
            '-framework', 'Metal', '-framework', 'QuartzCore', '-framework', 'CoreGraphics',
            *bb_objs, '-o', bb_dest,
        ])
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', bb_dest])
        run(['codesign', '--verify', '--strict', bb_dest])
        shutil.copyfile(HERE / 'backboard/Filter.plist', dylibs / 'LiquidNotificationBackboard.plist')

    print(f'NotificationGlass ({args.scheme}/{arch}): compiled unified @glass-hq/liquid-glass clear renderer into {dylibs}', flush=True)


if __name__ == '__main__':
    main()
