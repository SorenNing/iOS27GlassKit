#!/usr/bin/env python3
"""Build and verify one native iOS package. Not invoked automatically on push."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DOCK, FOLDER = ROOT / 'Upstream/Dock', ROOT / 'Upstream/Folder'
METAL = 'Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal'
AUTH = 'I_HAVE_NEW_EXPLICIT_BUILD_PERMISSION'
TARGETS = {
    'LiquidDesktop': (['Upstream/Dock/src/Tweak.m', 'Upstream/Dock/src/NGDock.mm',
        'Upstream/Folder/src/GFFolder.mm', 'Integration/DockDefaults.m'],
        ('Foundation', 'CoreFoundation', 'UIKit', 'QuartzCore', 'CoreGraphics'),
        'src/Filter.plist', 'com.apple.springboard'),
    'LiquidDesktopBackboard': (['Integration/Backboard.mm',
        'Upstream/Dock/backboard/NGBackboardResolver.mm',
        'Upstream/Dock/backboard/NGBackboardRender.mm',
        'Upstream/Dock/backboard/NGTheseusClearRenderer.mm',
        'Upstream/Folder/backboard/GFBackboardRender.mm',
        'Upstream/Folder/backboard/GFTheseusClearRenderer.mm'],
        ('Foundation', 'CoreFoundation', 'Metal'),
        'backboard/Filter.plist', 'com.apple.backboardd'),
}
SHADERS = {
    'NG': '7209ba73c1f0f9db15570cac234e5fa61b108e94e0ef03c033a11928ae74128c',
    'GF': '4176fb29a5faa9df5c2036f1eef68f9a43f74fb1ccaab3e53359d9517f1533dc',
}


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def require(ok, error):
    if not ok:
        raise ValueError(error)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def shader_inputs():
    for upstream in (DOCK, FOLDER):
        for path, expected in json.loads((upstream / 'Vendor/manifest.json').read_bytes())['files'].items():
            require(sha((upstream / path).read_bytes()) == expected, f'Vendor changed: {upstream.name}/{path}')
    raw = (DOCK / METAL).read_bytes()
    require(raw == (FOLDER / METAL).read_bytes(), 'Original shaders differ')
    variants = {
        'NG': load('no_blur', DOCK / 'tools/no_blur_shader.py').without_background_blur(raw.decode()).encode(),
        'GF': load('folder_lighting', FOLDER / 'tools/folder-lighting.py').transform(raw.decode()).encode(),
    }
    for name, actual in variants.items():
        require(sha(actual) == SHADERS[name], f'{name} optical shader changed: {sha(actual)}')
    return raw, variants


def run(*args, capture=False):
    args = list(map(str, args))
    if capture:
        return subprocess.check_output(args, cwd=ROOT, text=True).strip()
    print('+', *args, flush=True)
    subprocess.run(args, cwd=ROOT, check=True)


def xcrun(*args, **kw):
    return run('xcrun', '--sdk', 'iphoneos', *args, **kw)


def control_data(arch, scheme, size):
    fields = dict(line.split(': ', 1) for line in (ROOT / 'control').read_text().splitlines())
    fields['Architecture'] = 'iphoneos-' + arch
    fields['Installed-Size'] = str(max(1, (size + 1023) // 1024))
    if scheme == 'roothide':
        fields['Depends'] += ', roothide (>= 0.0.1)'
    require('Icon' not in fields and 'preferenceloader' not in fields['Depends'], 'Old Settings/Sileo metadata')
    return fields


def build(scheme):
    require(platform.system() == 'Darwin', 'Native macOS/Xcode required')
    require(not os.environ.get('CI') or os.environ.get('GITHUB_EVENT_NAME') == 'workflow_dispatch', 'CI must be manual')
    raw, variants = shader_inputs()
    arch, prefix = ('arm64', 'var/jb') if scheme == 'rootless' else ('arm64e', '')
    output = ROOT / 'dist' / scheme
    require(not output.exists(), f'Refusing to overwrite {output}')
    sdk = xcrun('--show-sdk-path', capture=True)
    target = ['-target', f'{arch}-apple-ios15.0', '-isysroot', sdk]
    verifier = load('verify_upstream', FOLDER / 'tools/verify-package.py')
    mkdeb = load('mkdeb_upstream', FOLDER / 'tools/mkdeb.py')
    with tempfile.TemporaryDirectory(prefix='liquid-desktop-') as temp:
        tmp = Path(temp)
        stage = tmp / 'stage'
        base = stage / prefix
        dylibs = base / 'Library/MobileSubstrate/DynamicLibraries'
        resources = base / 'Library/Application Support/GlassSwitchDock/GlassSwitchDockResources.bundle'
        docs = base / 'usr/share/doc/com.ning.liquiddesktop'
        metadata = stage / 'DEBIAN'
        for path in (dylibs, resources, docs, metadata):
            path.mkdir(parents=True, exist_ok=True)
        libraries = {}
        for name, shader in {'default': raw, **variants}.items():
            src, air, lib = (tmp / f'{name}.{s}' for s in ('metal', 'air', 'metallib'))
            src.write_bytes(shader)
            xcrun('metal', '-target', 'air64-apple-ios15.0', '-isysroot', sdk, '-std=ios-metal2.4',
                  '-O2', '-c', src, '-o', air)
            xcrun('metallib', air, '-o', lib)
            blob = libraries[name] = lib.read_bytes()
            require(blob.startswith(b'MTLB'), f'{name} is not a Metal library')
            if name == 'default':
                (resources / 'default.metallib').write_bytes(blob)
            else:
                data = ',\n'.join(','.join(map(str, blob[i:i+24])) for i in range(0, len(blob), 24))
                (tmp / f'{name}TheseusMetallib.inc').write_text(
                    f'#include <stddef.h>\nstatic const size_t k{name}TheseusMetallibSize = {len(blob)};\n'
                    f'static const unsigned char k{name}TheseusMetallibBytes[] = {{\n{data}\n}};\n')
        require(len(set(libraries.values())) == 3, 'Metal libraries unexpectedly identical')
        (resources / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.ning.glassswitchdock.resources',
            'CFBundleName': 'GlassSwitchDockResources', 'CFBundlePackageType': 'BNDL',
            'CFBundleVersion': '0.1.35',
        }))
        includes = ['-I' + str(tmp)] + ['-I' + str(tree / folder) for tree in (DOCK, FOLDER)
                    for folder in ('src', 'backboard', 'packaging/include')]
        rh_compile = ['-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1', '-DNG_ROOTHIDE=1'] if scheme == 'roothide' else []
        rh_link = ['-L' + str(DOCK / 'packaging/stubs'), '-Wl,-needed-lroothide'] if rh_compile else []
        for name, (sources, frameworks, filter_path, _bundle) in TARGETS.items():
            objects = []
            for source in map(Path, sources):
                obj = tmp / (source.stem + '.o')
                cxx = ['-std=c++17', '-stdlib=libc++'] if source.suffix == '.mm' else []
                xcrun('clang++' if cxx else 'clang', *target, '-O2', '-fPIC', '-fblocks', '-fobjc-arc',
                      *cxx, *includes, *rh_compile, '-c', ROOT / source, '-o', obj)
                objects.append(obj)
            flags = [flag for framework in frameworks for flag in ('-framework', framework)]
            path = dylibs / (name + '.dylib')
            xcrun('clang++', *target, '-dynamiclib', '-lc++', '-Wl,-undefined,error', '-Wl,-twolevel_namespace',
                  f'-Wl,-install_name,@rpath/{path.name}', *objects, *flags, *rh_link, '-o', path)
            run('codesign', '--force', '--sign', '-', '--timestamp=none', path)
            path.chmod(0o755)
            shutil.copyfile(DOCK / filter_path, dylibs / (name + '.plist'))
        for name in ('LICENSE', 'NOTICE', 'UPSTREAM.json'):
            shutil.copyfile(DOCK / 'Vendor/Theseus' / name, docs / ('Theseus-' + name))
        shutil.copyfile(DOCK / 'Vendor/manifest.json', docs / 'vendor-manifest.json')
        shutil.copyfile(FOLDER / 'NOTICE', docs / 'Folder-NOTICE')
        if rh_compile:
            shutil.copyfile(FOLDER / 'packaging/include/roothide/LICENSE', docs / 'RootHide-LICENSE')
        expected = {p.relative_to(stage).as_posix(): p.read_bytes() for p in base.rglob('*') if p.is_file()}
        fields = control_data(arch, scheme, sum(map(len, expected.values())))
        (metadata / 'control').write_text(''.join(f'{k}: {v}\n' for k, v in fields.items()))
        deb = tmp / f'{fields["Package"]}_{fields["Version"]}_{fields["Architecture"]}.deb'
        mkdeb.build(stage, deb, int(os.getenv('SOURCE_DATE_EPOCH', '0')))
        proof = verify(deb, verifier, scheme, expected, fields, libraries, tmp)
        output.mkdir(parents=True)
        shutil.copyfile(deb, output / deb.name)
        (output / 'verification.json').write_text(json.dumps(proof, indent=2) + '\n')
        (output / 'SHA256SUMS').write_text(f'{proof["sha256"]}  {deb.name}\n')
        print('Verified:', output / deb.name)


def verify(deb, verifier, scheme, expected, fields, libraries, tmp):
    raw = deb.read_bytes()
    members = verifier.ar_members(raw)
    require(set(members) == {'debian-binary', 'control.tar.gz', 'data.tar.gz'} and
            members['debian-binary'] == b'2.0\n', 'Unexpected Debian archive format')
    data, modes = verifier.unpack(members['data.tar.gz'])
    meta, _ = verifier.unpack(members['control.tar.gz'])
    require(data == expected, 'Archived payload differs from signed staging tree')
    require(set(meta) == {'control', 'md5sums'}, 'Unexpected control archive files')
    control = dict(line.split(': ', 1) for line in meta['control'].decode().splitlines())
    require(control == fields, 'Unexpected control fields')
    md5s = dict(tuple(reversed(line.split('  ', 1))) for line in meta['md5sums'].decode().splitlines())
    require(md5s == {p: hashlib.md5(b).hexdigest() for p, b in data.items()}, 'Bad archived md5sums')
    dylibdir = ('var/jb/' if scheme == 'rootless' else '') + 'Library/MobileSubstrate/DynamicLibraries/'
    require({p for p in data if p.endswith('.dylib')} == {dylibdir + n + '.dylib' for n in TARGETS}, 'Extra/missing dylib')
    require(not any(p.endswith('.png') or 'Preference' in p or 'sileo' in p.lower() for p in data), 'Legacy settings or store resources present')
    binaries = {}
    for name, (_, _, _, bundle) in TARGETS.items():
        path = dylibdir + name + '.dylib'
        blob = data[path]
        require(modes[path] == 0o755, f'Not executable: {path}')
        require(plistlib.loads(data[dylibdir + name + '.plist']) == {'Filter': {'Bundles': [bundle]}}, f'Wrong filter: {name}')
        proof = verifier.macho(blob, scheme)
        require(not any('swift' in d.lower() or '/Preferences.framework/' in d for d in proof['dependencies']), 'Unintended product dependency')
        restored = tmp / (name + '.dylib')
        restored.write_bytes(blob)
        run('codesign', '--verify', '--strict', '--verbose=4', restored)
        for key in ('NG', 'GF'):
            require((libraries[key] in blob) == (name == 'LiquidDesktopBackboard'), f'{key} embedded in wrong binary')
        binaries[name] = dict(proof, sha256=sha(blob), filter=bundle, strictSignature=True)
    default = [v for k, v in data.items() if k.endswith('/default.metallib')]
    require(default == [libraries['default']], 'Original standalone metallib missing')
    return {'scheme': scheme, 'sha256': sha(raw), 'bytes': len(raw), 'control': control,
            'commit': os.environ.get('GITHUB_SHA'), 'binaries': binaries,
            'shaderTextSHA256': SHADERS, 'metallibSHA256': {k: sha(v) for k, v in libraries.items()},
            'payload': sorted(data)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument('--check', action='store_true', help='Read-only verification of pinned source inputs')
    modes.add_argument('--scheme', choices=['rootless', 'roothide'])
    parser.add_argument('--authorization', choices=[AUTH])
    args = parser.parse_args()
    if args.check:
        shader_inputs()
        for name, (paths, _, filter_path, bundle) in TARGETS.items():
            require(all((ROOT / p).is_file() for p in paths), f'Missing source in {name}')
            for tree in (DOCK, FOLDER):
                require(plistlib.loads((tree / filter_path).read_bytes()) == {'Filter': {'Bundles': [bundle]}}, f'Drift in {tree.name} filter')
        print('Pinned Vendor files, independent derived shader bytes and source manifests verified')
    elif args.authorization == AUTH:
        build(args.scheme)
    else:
        parser.error('A native build requires explicit --authorization')


if __name__ == '__main__':
    main()
