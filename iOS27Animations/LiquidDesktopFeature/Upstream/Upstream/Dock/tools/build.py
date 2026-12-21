#!/usr/bin/env python3
"""Native Xcode-only build, separate real arm64 rootless / arm64e RootHide packages."""
import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import shlex
import shutil
import subprocess
import sys
import time
from project import ROOT, CONFIG, check, discover, icon_source, rel, sha256, vendor_manifest
from no_blur_shader import without_background_blur
import mkdeb
import verify


def write_metallib_header(metallib_path, header_path):
    raw = Path(metallib_path).read_bytes()
    if not raw.startswith(b'MTLB'):
        raise RuntimeError(f'Compiled metallib missing MTLB magic: {metallib_path}')
    lines = [
        '#pragma once',
        '#include <stddef.h>',
        f'static const size_t kNGTheseusMetallibSize = {len(raw)};',
        'static const unsigned char kNGTheseusMetallibBytes[] = {',
    ]
    for i in range(0, len(raw), 16):
        chunk = ', '.join(f'0x{b:02x}' for b in raw[i:i+16])
        lines.append('    ' + chunk + ',')
    lines.append('};')
    Path(header_path).write_text('\n'.join(lines) + '\n')


class Build:
    def __init__(self, variant, smoke=False, harness=False):
        self.variant = variant
        self.smoke = smoke
        self.harness = harness
        self.sdkname = 'iphonesimulator' if smoke else 'iphoneos'
        self.arch = ('arm64' if platform.machine() == 'arm64' else 'x86_64') if smoke else variant
        self.target = f'{self.arch}-apple-ios{CONFIG["deployment"]}' + ('-simulator' if smoke else '')
        self.out = ROOT / 'build' / ('simulator' if smoke else variant)
        self.obj = self.out / 'obj'
        self.evidence = ROOT / 'evidence' / ('simulator' if smoke else variant)
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.commands = []
        self.started = time.time()
        self.log = (self.evidence / 'build.log').open('w')
        self.sdk = None

    def run(self, cmd, capture=False):
        cmd = [str(x) for x in cmd]
        self.commands.append(cmd)
        self.log.write('$ ' + shlex.join(cmd) + '\n')
        self.log.flush()
        print('$ ' + shlex.join(cmd), flush=True)
        result = subprocess.run(cmd, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.log.write(result.stdout)
        self.log.flush()
        if not capture or result.returncode:
            print(result.stdout, end='', flush=True)
        if result.returncode:
            raise RuntimeError(f'Command failed ({result.returncode}): {shlex.join(cmd)}\n{result.stdout[-12000:]}')
        return result.stdout

    def tool(self, name):
        return ['xcrun', '--sdk', self.sdkname, name]

    def link_flags(self, frameworks, include_swift=False):
        flags = ['-target', self.target, '-isysroot', self.sdk, '-Wl,-undefined,error',
                 '-Wl,-twolevel_namespace', '-lc++']
        if include_swift:
            flags += ['-L' + str(self.swift_runtime), '-L' + str(self.swift_static),
                      '-L' + str(Path(self.sdk) / 'usr/lib/swift'), '-Wl,-rpath,/usr/lib/swift']
        for name in frameworks:
            flags += ['-framework', name]
        if not self.smoke and self.variant == 'arm64e':
            flags += ['-L' + str(ROOT / 'packaging/stubs'), '-Wl,-needed-lroothide']
        return flags

    def prepare(self):
        if platform.system() != 'Darwin':
            raise RuntimeError('Native iOS build requires macOS + Xcode; Linux does not substitute for Apple arm64e linker')
        self.run(['xcodebuild', '-version'])
        self.sdk = self.run(['xcrun', '--sdk', self.sdkname, '--show-sdk-path'], True).strip()
        self.swift = Path(self.run(['xcrun', '--find', 'swiftc'], True).strip())
        self.toolchain = self.swift.parents[2]
        self.run([self.swift, '--version'])
        self.run(self.tool('clang') + ['--version'])
        if self.out.exists():
            shutil.rmtree(self.out)
        self.obj.mkdir(parents=True)
        result = check()
        (self.evidence / 'source-check.json').write_text(json.dumps(result, indent=2) + '\n')
        self.src = discover()
        self.includes = [ROOT / 'src', ROOT / 'backboard', self.obj, ROOT / 'packaging/include', ROOT / 'tests/Harness']
        if self.harness:
            (self.obj / 'FixtureConfig.h').write_text('#pragma once\n#define NG_PREFERENCE_DOMAIN @"' + CONFIG['package'] + '"\n')
        self.ccbase = ['-target', self.target, '-isysroot', self.sdk, '-O2', '-fblocks', '-fmodules',
                       '-fmodules-cache-path=' + str(self.out / 'ModuleCache'), '-fPIC']
        for path in self.includes:
            self.ccbase += ['-I', str(path)]
        self.defines = ['-DNG_TESTING=1'] if self.smoke else []
        if not self.smoke and self.variant == 'arm64e':
            self.defines += ['-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1', '-DNG_ROOTHIDE=1']
        self.swift_runtime = self.toolchain / 'usr/lib/swift' / self.sdkname
        self.swift_static = self.toolchain / 'usr/lib/swift_static' / self.sdkname

    def swift_library(self):
        sources = list(self.src['swift'])
        if self.harness:
            sources += sorted((ROOT / 'tests/Harness').glob('*.swift'))
        archive = self.obj / 'libGlassSwitchDockSwift.a'
        cmd = [self.swift, '-target', self.target, '-sdk', self.sdk, '-swift-version', '5', '-O',
               '-parse-as-library', '-whole-module-optimization', '-module-name', 'GlassSwitchDock',
               '-import-objc-header', ROOT / 'src/Bridge.h', '-emit-library', '-static',
               '-emit-module', '-emit-module-path', self.obj / 'GlassSwitchDock.swiftmodule',
               '-emit-objc-header', '-emit-objc-header-path', self.obj / 'GlassSwitchDock-Swift.h',
               '-module-cache-path', self.out / 'ModuleCache', '-Xcc', '-fblocks', '-o', archive]
        for path in self.includes:
            cmd += ['-I', path, '-Xcc', '-I' + str(path)]
        for define in self.defines:
            cmd += ['-Xcc', define]
        if self.smoke:
            cmd += ['-D', 'NG_TESTING']
        cmd += sources
        self.run(cmd)
        self.archive = archive
        dry = [self.swift, '-###', '-emit-library', '-target', self.target, '-sdk', self.sdk,
               '-module-name', 'GlassSwitchDock', '-o', self.obj / 'swift-link-plan.dylib', archive]
        plan = self.run(dry, True)
        (self.evidence / 'swift-link-plan.txt').write_text(plan)
        linker = None
        for line in plan.splitlines():
            try:
                tokens = shlex.split(line)
            except ValueError:
                continue
            if tokens and any(flag in tokens for flag in ('-dylib', '-dynamiclib')):
                name = Path(tokens[0]).name
                if name.startswith(('ld', 'clang')):
                    linker = tokens
        if linker is None:
            raise RuntimeError('Cannot obtain native Swift linker plan from swiftc -###')
        flags = []
        i = 1
        while i < len(linker):
            token = linker[i]
            if token in ('-L', '-F', '-framework', '-weak_framework', '-l') and i + 1 < len(linker):
                nxt = linker[i + 1]
                if token in ('-L', '-F') or 'swift' in nxt.lower() or nxt in ('System', 'c++', 'objc'):
                    flags += [token, nxt]
                i += 2
                continue
            if token.startswith(('-L', '-lswift')) or ('libswiftCompatibility' in token and token.endswith('.a')):
                flags.append(token)
            elif token == '-force_load' and i + 1 < len(linker) and 'swift' in linker[i + 1].lower():
                flags += ['-Xlinker', '-force_load', '-Xlinker', linker[i + 1]]
                i += 2
                continue
            i += 1
        (self.evidence / 'swift-runtime-link-flags.json').write_text(json.dumps(flags, indent=2) + '\n')
        self.swift_link = flags

    def compile(self, sources, tag='obj'):
        objects = []
        for source in sources:
            output = self.obj / (tag + '_' + rel(source).replace('/', '_') + '.o')
            cpp = source.suffix in ('.mm', '.cpp', '.cc', '.cxx')
            cmd = self.tool('clang++' if cpp else 'clang') + self.ccbase + self.defines
            if cpp:
                cmd += ['-std=gnu++17', '-stdlib=libc++']
            if source.suffix in ('.m', '.mm'):
                cmd += ['-fobjc-arc']
            cmd += ['-c', source, '-o', output]
            self.run(cmd)
            objects.append(output)
        return objects

    def resources(self, destination):
        destination.mkdir(parents=True, exist_ok=True)
        ident = 'com.ning.glassswitchdock.resources'
        air = []
        for index, source in enumerate(self.src['theseus_metal']):
            output = self.obj / (ident + f'.{index}.air')
            metal_target = ('air64-apple-ios15.0-simulator' if self.smoke else 'air64-apple-ios15.0')
            self.run(self.tool('metal') + ['-target', metal_target, '-isysroot', self.sdk, '-std=ios-metal2.4',
                     '-O2', '-I', source.parent, '-c', source, '-o', output])
            air.append(output)
        metallib = destination / 'default.metallib'
        self.run(self.tool('metallib') + [*air, '-o', metallib])
        # Keep default.metallib original for the vendor view/legacy baseline.
        # Only the backboard renderer embeds the narrowly derived 029 library.
        original = self.src['theseus_metal'][0].read_text()
        variants = [('no-blur', without_background_blur(original))]
        if self.harness:
            import importlib.util
            spec = importlib.util.spec_from_file_location('reference029', ROOT / 'tests/reference029.py')
            reference = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(reference)
            variants.append(('reference029', reference.reference_shader(original)))
            variants.append(('reference029-noshadow', reference.reference_shader(original, glow_mix=0.48, no_ring_shadow=True)))
            variants.append(('reference029-fullglow', reference.reference_shader(original, glow_mix=1.0)))
            variants.append(('reference029-prev030', reference.reference_shader(original, original_band=False, dark_custom=True, lateral_only=False, shade_gain=1.80, glow_mix=0.60)))
        for name, text in variants:
            shader = self.obj / (name + '.metal')
            shader.write_text(text)
            output = self.obj / (name + '.air')
            self.run(self.tool('metal') + ['-target', metal_target, '-isysroot', self.sdk, '-std=ios-metal2.4',
                     '-O2', '-c', shader, '-o', output])
            target_lib = (destination if self.harness else self.obj) / (name + '.metallib')
            self.run(self.tool('metallib') + [output, '-o', target_lib])
            if name == 'no-blur':
                write_metallib_header(target_lib, self.obj / 'NGTheseusMetallib.inc')
        (destination / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': ident,
            'CFBundleName': destination.stem,
            'CFBundlePackageType': 'BNDL',
            'CFBundleVersion': CONFIG['version'],
        }))
        return destination

    def core(self):
        if self.harness:
            self.swift_library()
            objects = self.compile(self.src['core'], tag='core')
            objects += self.compile([ROOT / 'backboard/NGTheseusClearRenderer.mm'], tag='bb')
            return self.harness_app(objects)

        self.resources(self.out / 'GlassSwitchDockResources.bundle')
        sb_objects = self.compile(self.src['core'], tag='sb')
        sb_dylib = self.out / 'GlassSwitchDock.dylib'
        self.run(self.tool('clang++') + self.link_flags(CONFIG['frameworks'], include_swift=False) +
                 ['-dynamiclib', '-Wl,-install_name,@rpath/GlassSwitchDock.dylib', *sb_objects, '-o', sb_dylib])
        self.run(['codesign', '--force', '--sign', '-', '--timestamp=none', sb_dylib])
        self.run(['codesign', '--verify', '--strict', '--verbose=4', sb_dylib])

        bb_objects = self.compile(self.src['backboard'], tag='bb')
        bb_dylib = self.out / 'GlassSwitchDockBackboard.dylib'
        self.run(self.tool('clang++') + self.link_flags(CONFIG['backboard_frameworks'], include_swift=False) +
                 ['-dynamiclib', '-Wl,-install_name,@rpath/GlassSwitchDockBackboard.dylib', *bb_objects, '-o', bb_dylib])
        self.run(['codesign', '--force', '--sign', '-', '--timestamp=none', bb_dylib])
        self.run(['codesign', '--verify', '--strict', '--verbose=4', bb_dylib])
        return sb_dylib, bb_dylib

    def preferences(self):
        candidates = []
        if os.environ.get('THEOS'):
            candidates.append(Path(os.environ['THEOS']) / 'sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks')
        candidates += [ROOT / '.toolchain/theos-sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks',
                       Path(self.sdk) / 'System/Library/PrivateFrameworks', ROOT / 'packaging/stubs']
        interface = next((p for p in candidates if (p / 'Preferences.framework/Preferences.tbd').is_file()), None)
        if interface is None:
            raise RuntimeError('No explicit Preferences.framework link interface')
        objects = self.compile(self.src['prefs'] + [ROOT / 'src/NGResources.m'], tag='prefs')
        output = self.out / 'GlassSwitchDockPrefs'
        self.run(self.tool('clang++') + self.link_flags(CONFIG['frameworks'], include_swift=False) +
                 ['-bundle', '-F' + str(interface), '-framework', 'Preferences', *objects, '-o', output])
        self.run(['codesign', '--force', '--sign', '-', '--timestamp=none', output])
        self.run(['codesign', '--verify', '--strict', '--verbose=4', output])
        (self.evidence / 'preferences-interface.json').write_text(json.dumps({
            'path': str(interface),
            'sha256': sha256(interface / 'Preferences.framework/Preferences.tbd'),
        }, indent=2) + '\n')
        return output

    def harness_app(self, objects):
        root = ROOT / 'tests/Harness'
        harness = sorted([*root.glob('*.m'), *root.glob('*.mm')])
        if not any(p.stem == 'main' for p in harness):
            raise RuntimeError('make smoke needs tests/Harness/main.m or main.mm')
        (self.obj / 'FixtureConfig.h').write_text('#pragma once\n#define NG_PREFERENCE_DOMAIN @"' + CONFIG['package'] + '"\n')
        objects = objects + self.compile(harness, tag='harness')
        app = self.out / 'GlassSwitchDockHarness.app'
        app.mkdir(parents=True, exist_ok=True)
        output = app / 'GlassSwitchDockHarness'
        self.run(self.tool('clang++') + self.link_flags(CONFIG['harness_frameworks'], include_swift=True) +
                 ['-Xlinker', '-force_load', '-Xlinker', self.archive, *objects, *self.swift_link, '-o', output])
        info = {'CFBundleIdentifier': 'com.minis.GlassSwitchDockHarness', 'CFBundleName': 'GlassSwitchDockHarness',
                'CFBundleExecutable': output.name, 'CFBundlePackageType': 'APPL',
                'CFBundleVersion': CONFIG['version'], 'CFBundleShortVersionString': CONFIG['version'],
                'MinimumOSVersion': CONFIG['deployment'], 'LSRequiresIPhoneOS': True,
                'UIDeviceFamily': [1, 2], 'UILaunchScreen': {},
                'UISupportedInterfaceOrientations': ['UIInterfaceOrientationPortrait']}
        supplied = root / 'Info.plist'
        if supplied.is_file():
            info.update(plistlib.loads(supplied.read_bytes()))
        (app / 'Info.plist').write_bytes(plistlib.dumps(info))
        self.resources(app / 'GlassSwitchDockResources.bundle')
        self.run(['codesign', '--force', '--sign', '-', '--timestamp=none', app])
        self.run(['codesign', '--verify', '--strict', '--verbose=4', app])
        return app

    def package(self, sb_dylib, bb_dylib, prefs):
        vendor_manifest()
        stage = self.out / 'stage'
        variant = CONFIG['variants'][self.variant]
        base = stage / variant['prefix']
        lib = base / 'Library/MobileSubstrate/DynamicLibraries'
        pb = base / 'Library/PreferenceBundles/GlassSwitchDockPrefs.bundle'
        entry = base / 'Library/PreferenceLoader/Preferences'
        icons = base / 'usr/share/icons'
        resources = base / 'Library/Application Support/GlassSwitchDock'
        docs = base / 'usr/share/doc' / CONFIG['package']
        for p in (lib, pb, entry, icons, resources, docs, stage / 'DEBIAN'):
            p.mkdir(parents=True, exist_ok=True)
        shutil.copy2(sb_dylib, lib / 'GlassSwitchDock.dylib')
        shutil.copy2(ROOT / 'src/Filter.plist', lib / 'GlassSwitchDock.plist')
        shutil.copy2(bb_dylib, lib / 'GlassSwitchDockBackboard.dylib')
        shutil.copy2(ROOT / 'backboard/Filter.plist', lib / 'GlassSwitchDockBackboard.plist')
        shutil.copy2(prefs, pb / 'GlassSwitchDockPrefs')
        for src in sorted((ROOT / 'prefs/Resources').rglob('*')):
            if src.is_file() and src.name != 'entry.plist':
                dest = pb / src.relative_to(ROOT / 'prefs/Resources')
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dest)
        for name in ('icon.png', 'icon@2x.png', 'icon@3x.png'):
            shutil.copy2(icon_source(name), pb / name)
        shutil.copy2(ROOT / 'prefs/Resources/entry.plist', entry / 'GlassSwitchDock.plist')
        shutil.copy2(icon_source('pkgicon.png'), icons / (CONFIG['package'] + '.png'))
        shutil.copytree(self.out / 'GlassSwitchDockResources.bundle', resources / 'GlassSwitchDockResources.bundle')
        for vendor in ('Theseus',):
            for filename in ('LICENSE', 'LICENSE.md', 'NOTICE', 'UPSTREAM.json'):
                src = ROOT / 'Vendor' / vendor / filename
                if src.is_file():
                    shutil.copy2(src, docs / (vendor + '-' + filename))
        shutil.copy2(ROOT / 'Vendor/manifest.json', docs / 'vendor-manifest.json')
        control = {}
        template = ROOT / 'control'
        if template.is_file():
            for line in template.read_text().splitlines():
                if ': ' in line:
                    k, v = line.split(': ', 1)
                    control[k] = v
        icon_prefix = ('/' + variant['prefix']) if variant['prefix'] else ''
        control.update({
            'Package': CONFIG['package'],
            'Name': CONFIG['name'],
            'Version': CONFIG['version'],
            'Architecture': variant['architecture'],
            'Depends': variant['depends'],
            'Author': CONFIG['author'],
            'Maintainer': CONFIG.get('maintainer', 'Ning'),
            'Icon': f'file://{icon_prefix}/usr/share/icons/{CONFIG["package"]}.png',
        })
        (stage / 'DEBIAN/control').write_text(''.join(f'{k}: {v}\n' for k, v in control.items()))
        shutil.copy2(ROOT / 'packaging/postinst', stage / 'DEBIAN/postinst')
        for p in stage.rglob('*'):
            p.chmod(0o755 if p.is_dir() else 0o644)
        for p in (lib / 'GlassSwitchDock.dylib', lib / 'GlassSwitchDockBackboard.dylib',
                  pb / 'GlassSwitchDockPrefs', stage / 'DEBIAN/postinst'):
            p.chmod(0o755)
        self.run(['codesign', '--force', '--sign', '-', '--timestamp=none', pb])
        self.run(['codesign', '--verify', '--strict', '--verbose=4', pb])
        name = f'{CONFIG["package"]}_{CONFIG["version"]}_{variant["architecture"]}.deb'
        output = ROOT / 'dist' / name
        result = mkdeb.build(stage, output, int(os.environ.get('SOURCE_DATE_EPOCH', '0')))
        metadata = verify.verify(output, self.variant, native=True)
        (self.evidence / 'verification.json').write_text(json.dumps(metadata, indent=2) + '\n')
        (ROOT / 'dist' / (name + '.metadata.json')).write_text(json.dumps(metadata, indent=2) + '\n')
        (ROOT / 'dist' / (name + '.sha256')).write_text(result['sha256'] + '  ' + name + '\n')
        return result

    def execute(self):
        result = {'status': 'failed', 'variant': self.variant, 'smoke': self.smoke, 'target': self.target}
        try:
            self.prepare()
            core_out = self.core()
            if self.smoke:
                result.update({'status': 'passed', 'output': str(core_out), 'NG_TESTING': True,
                               'native_runtime_executed': False})
            else:
                sb_dylib, bb_dylib = core_out
                result.update({'status': 'passed', 'package': self.package(sb_dylib, bb_dylib, self.preferences())})
            return result
        except Exception as e:
            result['error'] = str(e)
            raise
        finally:
            result['elapsed_seconds'] = round(time.time() - self.started, 3)
            (self.evidence / 'commands.json').write_text(json.dumps(self.commands, indent=2) + '\n')
            (self.evidence / 'build-result.json').write_text(json.dumps(result, indent=2) + '\n')
            self.log.close()


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--arch', choices=['arm64', 'arm64e', 'all'], default='arm64e')
    p.add_argument('--smoke', action='store_true')
    p.add_argument('--harness', action='store_true')
    args = p.parse_args()
    if args.harness and not args.smoke:
        p.error('--harness requires --smoke')
    variants = ['simulator'] if args.smoke else (['arm64', 'arm64e'] if args.arch == 'all' else [args.arch])
    failed = False
    for variant in variants:
        try:
            print(json.dumps(Build(variant, args.smoke, args.harness).execute(), indent=2))
        except Exception as e:
            print(str(e), file=sys.stderr)
            failed = True
    sys.exit(1 if failed else 0)
