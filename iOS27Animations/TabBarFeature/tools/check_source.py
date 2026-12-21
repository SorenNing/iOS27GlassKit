#!/usr/bin/env python3
"""Read-only source verification. JSON goes to stdout; no repository writes.

Temporary stage/diagnostic files live outside the project and are removed.
Swift parse is NOT iOS typechecking. Metal is NEVER compiled by this checker.
"""
import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
from source_tools import (ROOT, UPSTREAM, PREFIX, declarations, hash_tree, identifier,
                          original_stage, rewrite, sha, significant, tokenize, verify_upstream)
from prepare_sources import build_plan, assert_current


def run(command):
    proc = subprocess.run(list(map(str, command)), text=True, capture_output=True)
    return {'status': 'passed' if proc.returncode == 0 else 'failed',
            'command': list(map(str, command)), 'exit_code': proc.returncode,
            'diagnostics': (proc.stdout + proc.stderr).strip()}


def inventory(paths):
    globals_, types, extensions = defaultdict(list), defaultdict(list), defaultdict(list)
    for path in sorted(paths):
        a, b, c = declarations(path.read_text())
        for name in b:
            globals_[name].append(str(path.relative_to(ROOT.parent)))
        for name in a:
            types[name].append(str(path.relative_to(ROOT.parent)))
        for owner, name in c:
            if owner not in a:
                extensions[owner + '.' + name].append(str(path.relative_to(ROOT.parent)))
    return dict(globals_), dict(types), dict(extensions)


def explicit_objc_classes(paths):
    result = set()
    for path in paths:
        tokens = significant(path.read_text())
        words = [identifier(t) for t in tokens]
        for i in range(len(words) - 5):
            if words[i:i+3] == ['@', 'objc', '('] and words[i+4] == ')':
                tail = words[i+5:i+9]
                if 'class' in tail:
                    result.add(words[i+3])
    return result


def lexical_tests():
    mapping = {'TheseusView': 'I27TBTheseusView', 'NGSystemTabsBridge': 'I27TBSystemTabsBridge',
               'AnimationCurve': 'I27TBAnimationCurve', 'module': 'I27TBmodule'}
    sample = ('// TheseusView is an unmodified comment\n'
              '/* TheseusView /* nested */ TheseusView */\n'
              '@objc(NGSystemTabsBridge) class TheseusView {}\n'
              'let exact = "NGSystemTabsBridge"\n'
              'let longer = TheseusViewSuffix.self\n'
              'let escaped = "\\\" TheseusView"\n'
              'let raw = #"TheseusView \\(TheseusView.self)"#\n'
              'let rawCode = #"literal \\#(TheseusView.self)"#\n'
              'let multi = """\nTheseusView \\(TheseusView.self)\n"""\n'
              'let apple = UIView.AnimationCurve.self\n'
              'let own = Bundle.module\n')
    result = rewrite(sample, mapping, foreign_members={'module'})
    assert '@objc(I27TBSystemTabsBridge) class I27TBTheseusView' in result
    assert '"NGSystemTabsBridge"' in result and 'TheseusViewSuffix.self' in result
    assert '#"TheseusView \\(TheseusView.self)"#' in result
    assert '\\#(I27TBTheseusView.self)' in result
    assert 'UIView.AnimationCurve.self' in result and 'Bundle.I27TBmodule' in result
    for kind in ('comment', 'literal'):
        assert [t.text for t in tokenize(sample) if t.kind == kind] == [
            t.text for t in tokenize(result) if t.kind == kind]
    c_sample = ('@interface NGSystemTabsBridge : NSObject\n@end\n'
                'id c = objc_lookUpClass("NGSystemTabsBridge");\n'
                'SEL s = @selector(layoutSubviews); // NGSystemTabsBridge\n')
    c_result = rewrite(c_sample, mapping, swift=False)
    assert '@interface I27TBSystemTabsBridge : NSObject' in c_result
    assert 'objc_lookUpClass("NGSystemTabsBridge")' in c_result
    assert '@selector(layoutSubviews)' in c_result
    assert rewrite('I27TBIsEnabled I27TBSystemTabsBridge', mapping) == 'I27TBIsEnabled I27TBSystemTabsBridge'
    return {'status': 'passed', 'cases': ['nested-comments', 'escaped/raw/multiline-strings',
        'interpolation-code', 'objc-runtime-class-vs-conflict-literal', 'exact-token-not-substring',
        'Apple-nested-type', 'Bundle-custom-member', 'selectors-unchanged', 'existing-prefix-stable']}


def find_sdk(explicit):
    if explicit:
        return Path(explicit)
    if os.environ.get('SDKROOT') and Path(os.environ['SDKROOT']).exists():
        return Path(os.environ['SDKROOT'])
    if shutil.which('xcrun'):
        value = subprocess.run(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'],
                               text=True, capture_output=True)
        if value.returncode == 0:
            return Path(value.stdout.strip())
    local = Path('/var/minis/shared/sdks/iPhoneOS16.5.sdk')
    return local if local.exists() else None


def syntax_checks(swift_paths, objc_paths, sdk):
    checks = {}
    swiftc = shutil.which('swiftc')
    if swiftc:
        checks['swift_parse'] = run([swiftc, '-frontend', '-parse', '-parse-as-library',
                                    '-swift-version', '5', '-module-name', 'iOS2627Anims', *swift_paths])
    else:
        checks['swift_parse'] = {'status': 'skipped', 'reason': 'swiftc not available in this Linux environment'}
    checks['ios_swift_typecheck'] = {'status': 'not-run', 'reason': 'source-only task; no iOS typecheck/build claimed'}
    clang = shutil.which('clang')
    if clang:
        with tempfile.TemporaryDirectory(prefix='i27tb-syntax-') as tmp:
            source = Path(tmp) / 'geometry.c'
            source.write_text('#include "' + str(ROOT / 'Generated/I27TB_NativeGeometry.h') + '"\n')
            checks['native_geometry_strict_c'] = run([clang, '-std=c11', '-Wall', '-Wextra', '-Werror',
                                                     '-fsyntax-only', source])
    if clang and sdk:
        for path in objc_paths:
            # The parent owns the shared preference header; report it missing,
            # rather than using a fake declaration that would hide integration errors.
            dependencies = re.findall(r'(?m)^\s*#\s*(?:import|include)\s*"([^"]+)"', path.read_text())
            missing = [name for name in dependencies if not (path.parent / name).exists()]
            if missing:
                checks[path.name] = {'status': 'skipped', 'reason': 'missing real include dependency', 'missing': missing}
                continue
            for arch in ('arm64', 'arm64e'):
                checks[path.name + ':' + arch] = run([
                    clang, '-target', arch + '-apple-ios16.0', '-isysroot', sdk,
                    '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror', '-fsyntax-only', path])
    else:
        checks['objc_strict'] = {'status': 'skipped', 'reason': 'clang or real iPhoneOS SDK unavailable'}
    return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk', help='real iPhoneOS SDK for ObjC strict syntax-only')
    args = parser.parse_args()
    original_path = list(sys.path)
    before = {name: hash_tree(path) for name, path in (
        ('upstream', UPSTREAM), ('runtime', ROOT / 'Sources'),
        ('generated', ROOT / 'Generated'))}
    report = {'schema': 1, 'mode': 'read-only', 'metal_compilation': 'not-run',
              'lexical_regressions': lexical_tests()}
    try:
        outputs_a, manifest_a = build_plan()
        outputs_b, manifest_b = build_plan()
        assert outputs_a == outputs_b and manifest_a == manifest_b, 'generator is not idempotent'
        assert_current(outputs_a, manifest_a)
        assert sys.path == original_path, 'upstream sys.path leaked into caller'
        assert not any(name in sys.modules for name in
                       ('hosted_appearance', 'hosted_compositor', 'hosted_motion', 'stability', 'stage'))
        manifest = json.loads(manifest_a)
        report['manifest_hash_verification'] = {'status': 'passed',
            'input_count': len(manifest['input_hashes']), 'generated_output_count': len(outputs_a)}
        report['upstream_bytes'] = {'status': 'passed', 'file_count': len(verify_upstream()['files'])}
        report['idempotence'] = {'status': 'passed', 'independent_stage_runs': 2,
                                'caller_import_state_unchanged': True}
        generated = sorted((ROOT / 'Generated').glob('I27TB_*.swift'))
        g_global, g_types, g_ext = inventory(generated)
        nonprivate = sorted(name for name in g_types if not name.startswith(PREFIX))
        assert not nonprivate, repr(nonprivate)
        report['collision_scan'] = {'status': 'passed', 'generated_swift_count': len(generated),
            'unprefixed_custom_types': nonprivate}
        original = original_stage()
        original.update({p.name: p.read_text() for p in (ROOT / 'Sources').glob('*.swift')})
        for name, text in original.items():
            target = outputs_a['I27TB_' + name].decode()
            for kind in ('comment', 'literal'):
                assert [t.text for t in tokenize(text) if t.kind == kind] == [
                    t.text for t in tokenize(target) if t.kind == kind], (name, kind)
        integration = outputs_a['I27TB_TabBarIntegration.m'].decode()
        bridge = outputs_a['I27TB_Bridge.swift'].decode()
        assert 'objc_lookUpClass("NGSystemTabsBridge")' in integration
        assert '@interface I27TBSystemTabsBridge' in integration
        assert '@objc(I27TBSystemTabsBridge)' in bridge
        assert 'I27TBI27TB' not in '\n'.join(data.decode() for data in outputs_a.values())
        report['literal_comment_preservation'] = {'status': 'passed', 'swift_files': len(original),
            'objc_conflict_literal_original': True, 'private_objc_bridge': 'I27TBSystemTabsBridge'}
        shader = ROOT / manifest['resources']['shader']
        assert sha(shader.read_bytes()) == manifest['resources']['shader_sha256']
        report['shader'] = {'status': 'passed', 'tabbar_original_sha256': sha(shader.read_bytes()),
            'not_shared': True, 'metal_run': False}
        resource = subprocess.run([sys.executable, '-B', ROOT / 'tools/prepare_resources.py', '--plan'],
                                  text=True, capture_output=True, check=True)
        plan = json.loads(resource.stdout)
        assert plan['info_plist']['CFBundleIdentifier'] == 'com.ning.ios2627anims.tabbarresources'
        assert plan['info_plist']['CFBundleVersion'] == '0.6.7'
        assert not plan['compilation_executed'] and plan['copies'] == ['LICENSE', 'NOTICE']
        report['resource_plan'] = {'status': 'passed', **plan}
        objc_paths = sorted((ROOT / 'Generated').glob('I27TB_*.m'))
        report['syntax'] = syntax_checks(generated, objc_paths, find_sdk(args.sdk))
        failed = [name for name, value in report['syntax'].items() if value['status'] == 'failed']
        assert not failed, 'syntax check failures: ' + repr(failed)
        report['status'] = 'passed-with-explicit-unverified-items' if any(
            value['status'] in ('skipped', 'not-run') for value in report['syntax'].values()) else 'passed'
    except Exception as error:
        report['status'] = 'failed'
        report['error'] = str(error)
    after = {name: hash_tree(path) for name, path in (
        ('upstream', UPSTREAM), ('runtime', ROOT / 'Sources'),
        ('generated', ROOT / 'Generated'))}
    report['read_only_inputs_unchanged'] = before == after
    if before != after:
        report['status'] = 'failed'
        report['concurrent_input_change'] = [name for name in before if before[name] != after[name]]
    print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    return 1 if report['status'] == 'failed' else 0


if __name__ == '__main__':
    raise SystemExit(main())
