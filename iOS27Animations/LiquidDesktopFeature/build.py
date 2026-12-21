#!/usr/bin/env python3
"""Compile pinned Liquid Desktop sources into the existing iOS 27 package stage."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
SOURCE = HERE / 'Upstream'
DOCK = SOURCE / 'Upstream/Dock'
FOLDER = SOURCE / 'Upstream/Folder'
DYLIBS = Path('Library/MobileSubstrate/DynamicLibraries')
RES = Path('Library/Application Support/GlassSwitchDock/GlassSwitchDockResources.bundle')
DOCS = Path('usr/share/doc/com.ning.ios2627anims/LiquidDesktop')
PIN = 'd571f6f5eecde39e919ed12220afcf39e15e1e4f'
# No Python-generated files in the immutable source copy.
sys.dont_write_bytecode = True


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def check():
    manifest = json.loads((HERE / 'upstream-lock.json').read_text())
    expect = manifest['files']
    require(manifest['commit'] == PIN and len(expect) == 217, 'Unexpected upstream lock')
    actual = {p.relative_to(SOURCE).as_posix(): p for p in SOURCE.rglob('*') if p.is_file() or p.is_symlink()}
    require(actual.keys() == expect.keys(), f'Changed upstream file list: {actual.keys() ^ expect.keys()}')
    for path, blob in expect.items():
        p = actual[path]
        require(not p.is_symlink(), f'Unexpected link: {path}')
        data = p.read_bytes()
        require(hashlib.sha1(f'blob {len(data)}\0'.encode() + data).hexdigest() == blob,
                f'Upstream source bytes changed: {path}')
    upstream = load('i27ld_upstream', SOURCE / 'tools/build.py')
    performance_sources()
    raw, variants = upstream.shader_inputs()
    require(set(variants) == {'NG', 'GF'}, 'Missing original shader variant')
    gf_opt = load('i27ld_gf_shader', HERE / 'folder_fast_shader.py')
    variants = dict(variants)
    variants['NG'] = gf_opt.optimize_dock(variants['NG'])
    variants['GF'] = gf_opt.optimize(variants['GF'])
    print(f'Liquid Desktop: {len(expect)} original files verified ({PIN})', flush=True)
    return upstream, {'default': raw, **variants}


def performance_sources(profile=False):
    # Apply only to generated copies. Exact, unique anchors prevent silent drift
    # when upgrading the pinned upstream or accidentally applying a patch twice.
    perf = load('i27ld_performance', HERE / 'performance.py')
    runtime = load('i27ld_runtime', HERE / 'desktop_runtime.py')
    return perf.sources(SOURCE, profile=profile, runtime=runtime)


def stage_payload(stage, scheme, receipt, profile=False):
    upstream, shaders = check()
    require(sys.platform == 'darwin', 'Native Xcode is required for final Metal and dylib compilation')
    require((stage / DYLIBS / 'iOS2627Anims.dylib').is_file(), 'Expected a prepared 27 Animations stage')
    arch = 'arm64e' if scheme == 'roothide' else 'arm64'
    sdk = upstream.xcrun('--show-sdk-path', capture=True)
    target = ['-target', f'{arch}-apple-ios15.0', '-isysroot', sdk]
    compile_flags = ['-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1', '-DNG_ROOTHIDE=1'] if scheme == 'roothide' else []
    link_flags = ['-L' + str(DOCK / 'packaging/stubs'), '-Wl,-needed-lroothide'] if compile_flags else []
    if profile:
        compile_flags.append('-DI27LD_PROFILE_APP_LIBRARY=1')
    payload = {}
    with tempfile.TemporaryDirectory(prefix='i27-liquid-desktop-') as temp:
        tmp = Path(temp)
        shutil.copyfile(HERE/'I27LDTextureAdmission.h', tmp/'I27LDTextureAdmission.h')
        if profile:
            shutil.copyfile(HERE/'AppLibraryProfile.h', tmp/'AppLibraryProfile.h')
        for name, text in performance_sources(profile=profile).items():
            (tmp / name).write_text(text)
        libs = {}
        for name, shader in shaders.items():
            src, air, lib = (tmp / f'{name}.{ext}' for ext in ('metal','air','metallib'))
            src.write_bytes(shader)
            upstream.xcrun('metal','-target','air64-apple-ios15.0','-isysroot',sdk,'-std=ios-metal2.4',
                           '-O2','-c',src,'-o',air)
            upstream.xcrun('metallib',air,'-o',lib)
            blob = libs[name] = lib.read_bytes()
            require(blob.startswith(b'MTLB'), f'Invalid {name} Metal library')
            if name != 'default':
                contents = ',\n'.join(','.join(map(str, blob[i:i+24])) for i in range(0,len(blob),24))
                (tmp / f'{name}TheseusMetallib.inc').write_text(
                    f'#include <stddef.h>\nstatic const size_t k{name}TheseusMetallibSize = {len(blob)};\n'
                    f'static const unsigned char k{name}TheseusMetallibBytes[] = {{\n{contents}\n}};\n')
        require(len(set(libs.values())) == 3, 'Desktop Metal libraries must stay independent')
        payload[RES / 'default.metallib'] = (libs['default'], 0o644)
        payload[RES / 'Info.plist'] = (plistlib.dumps({
            'CFBundleIdentifier':'com.ning.glassswitchdock.resources','CFBundleName':'GlassSwitchDockResources',
            'CFBundlePackageType':'BNDL','CFBundleVersion':'0.1.35',
        }),0o644)
        includes = ['-I'+str(tmp)] + ['-I'+str(tree / folder) for tree in (DOCK,FOLDER)
                    for folder in ('src','backboard','packaging/include')]
        adapters = {'Upstream/Folder/src/GFFolder.mm': HERE/'FolderSettings.mm',
                    'Integration/DockDefaults.m': HERE/'DockSettings.m',
                    'Upstream/Dock/src/Tweak.m': tmp/'I27LD_NGDockTweak.m',
                    'Upstream/Dock/src/NGDock.mm': tmp/'I27LD_NGDock.mm',
                    'Upstream/Dock/backboard/NGTheseusClearRenderer.mm': tmp/'NGTheseusClearRenderer.mm',
                    'Upstream/Folder/backboard/GFBackboardRender.mm': tmp/'GFBackboardRender.mm',
                    'Upstream/Dock/backboard/NGBackboardRender.mm': tmp/'NGBackboardRender.mm',
                    'Integration/Backboard.mm': tmp/'I27LD_Backboard.mm',
                    'Upstream/Folder/backboard/GFTheseusClearRenderer.mm': tmp/'GFTheseusClearRenderer.mm'}
        verifier = load('i27ld_verify', FOLDER/'tools/verify-package.py')
        for name, (sources, frameworks, filter_path, bundle) in upstream.TARGETS.items():
            objects = []
            for i, rel in enumerate(sources):
                source = adapters.get(rel, SOURCE/rel)
                obj = tmp/f'{name}-{i}.o'
                cxx = ['-std=c++17','-stdlib=libc++'] if source.suffix == '.mm' else []
                upstream.xcrun('clang++' if cxx else 'clang', *target, '-O2','-fPIC','-fblocks','-fobjc-arc',
                    '-fno-ptrauth-objc-class-ro', *cxx, *includes, *compile_flags, '-c', source, '-o', obj)
                objects.append(obj)
            flags = [flag for f in frameworks for flag in ('-framework',f)]
            out = tmp/f'{name}.dylib'
            upstream.xcrun('clang++', *target, '-dynamiclib','-lc++','-Wl,-undefined,error','-Wl,-twolevel_namespace',
                    f'-Wl,-install_name,@rpath/{out.name}', *objects, *flags, *link_flags, '-o', out)
            if not profile: upstream.xcrun('strip','-x',out)
            upstream.run('codesign','--force','--sign','-','--timestamp=none',out)
            upstream.run('codesign','--verify','--strict','--verbose=4',out)
            raw = out.read_bytes()
            verifier.macho(raw,scheme)
            require((b'AppLibraryPerformance\x00' in raw) == profile,
                    f'Unexpected App Library instrumentation in {out.name}')
            for variant in ('NG','GF'):
                require((libs[variant] in raw) == (name == 'LiquidDesktopBackboard'),f'Bad placement: {name}/{variant}')
            payload[DYLIBS/out.name] = (raw,0o755)
            original_filter = (DOCK/filter_path).read_bytes()
            require(plistlib.loads(original_filter) == {'Filter':{'Bundles':[bundle]}},f'Unexpected {name} filter')
            payload[DYLIBS/f'{name}.plist'] = (original_filter,0o644)
    docs = {f'Theseus-{name}': DOCK/'Vendor/Theseus'/name for name in ('LICENSE','NOTICE','UPSTREAM.json')}
    docs.update({'vendor-manifest.json': DOCK/'Vendor/manifest.json','Folder-NOTICE':FOLDER/'NOTICE',
                 'Upstream-README.md':SOURCE/'README.md'})
    if scheme == 'roothide':
        docs['RootHide-LICENSE'] = FOLDER/'packaging/include/roothide/LICENSE'
    for name, path in docs.items():
        payload[DOCS/name] = (path.read_bytes(),0o644)
    for rel, (blob, mode) in payload.items():
        dest = stage/rel
        require(not dest.exists(), f'Staging conflict: {dest}')
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(blob)
        dest.chmod(mode)
    receipt.write_text(json.dumps({'upstream':PIN,'files':{str(p):sha(d[0]) for p,d in payload.items()},
        'scheme':scheme,'profileAppLibrary':profile,'shaderTextSHA256':{k:sha(v) for k,v in shaders.items()},
        'metallibSHA256':{k:sha(v) for k,v in libs.items()}},indent=2)+'\n')


def verify_payload(root, receipt, scheme):
    report = json.loads(receipt.read_text())
    require(report['upstream'] == PIN and report['scheme'] == scheme, 'Unexpected desktop build receipt')
    prefix = root/('var/jb' if scheme == 'rootless' else '')
    for path, digest in report['files'].items():
        require(sha((prefix/path).read_bytes()) == digest, f'Package payload mismatch: {path}')
    profile = report.get('profileAppLibrary', False)
    require(type(profile) is bool, 'Invalid profiling marker in desktop receipt')
    for name in ('LiquidDesktop.dylib', 'LiquidDesktopBackboard.dylib'):
        raw = (prefix / DYLIBS / name).read_bytes()
        require((b'AppLibraryPerformance\x00' in raw) == profile,
                f'Profiling marker does not match receipt: {name}')
    require(set(report['metallibSHA256']) == {'default','NG','GF'}, 'Missing shader receipts')
    print('Liquid Desktop source-built binaries, original filters, Metal and attribution match staging')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument('--check',action='store_true')
    modes.add_argument('--stage',type=Path)
    modes.add_argument('--verify-extracted',type=Path)
    parser.add_argument('--scheme',choices=['rootless','roothide'])
    parser.add_argument('--receipt',type=Path)
    parser.add_argument('--profile-app-library', action='store_true',
                        help='Emit diagnostic Instruments signposts; leave off for release builds')
    args = parser.parse_args()
    if args.profile_app_library and not (args.check or args.stage):
        parser.error('--profile-app-library requires --check or --stage')
    if args.check:
        check()
        if args.profile_app_library:
            performance_sources(profile=True)
    elif not args.receipt or not args.scheme:
        parser.error('--stage/--verify-extracted requires --scheme and --receipt')
    elif args.stage:
        stage_payload(args.stage.resolve(),args.scheme,args.receipt.resolve(),
                      profile=args.profile_app_library)
    else:
        verify_payload(args.verify_extracted,args.receipt,args.scheme)
