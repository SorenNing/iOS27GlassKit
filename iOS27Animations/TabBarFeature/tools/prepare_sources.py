#!/usr/bin/env python3
"""Generate 27TabBar 0.6.7 sources for the existing iOS2627Anims Swift module.

No compiler, linker, git, second dylib, or SwitchFeature implementation is used.
Inputs are immutable Upstream + the separately maintained runtime Sources copy.
"""
import argparse
import json
from pathlib import Path
import sys
sys.dont_write_bytecode = True
from source_tools import (ROOT, PREFIX, align_includes, hash_tree, json_bytes,
                          make_mapping, original_stage, rewrite, sha, verify_upstream)

GENERATED = ROOT / 'Generated'
MANIFEST = ROOT / 'generation-manifest.json'
RUNTIME_FILES = {'Bridge.swift', 'TabPresentation.swift', 'Host.m', 'Host.h',
                 'NativeGeometry.h', 'TabBarIntegration.m', 'TabBarIntegration.h'}
SHADER = 'Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal'


def build_plan():
    upstream = verify_upstream()
    sources = ROOT / 'Sources'
    paths = sorted(p for p in sources.iterdir() if p.suffix in ('.swift', '.m', '.h'))
    names = {p.name for p in paths}
    if names != RUNTIME_FILES:
        raise ValueError('Runtime source set mismatch: ' + repr(sorted(names ^ RUNTIME_FILES)))
    runtime_bytes = {p.name: p.read_bytes() for p in paths}
    staged = original_stage()
    swift = dict(staged)
    objc = {}
    for name, data in runtime_bytes.items():
        target = swift if name.endswith('.swift') else objc
        if name in target:
            raise ValueError('Duplicate runtime/vendor source basename: ' + name)
        target[name] = data.decode('utf-8')
    if len(swift) != 35:
        raise ValueError('Expected original 33 + runtime 2 Swift sources')
    mapping, extensions = make_mapping(swift, objc)
    result = {}
    foreign_members = {name for _, name in extensions}
    for name, text in sorted(swift.items()):
        out = rewrite(text, mapping, foreign_members=foreign_members)
        if name == 'TabPresentation.swift':
            out = out.replace('appearanceDuration: TimeInterval = 0.15', 'appearanceDuration: TimeInterval = 0', 1)
        result['I27TB_' + name] = out.encode()
    for name, text in sorted(objc.items()):
        text = rewrite(text, mapping, swift=False)
        text = align_includes(text, names)
        if name == 'Host.h' and '"I27TB_TabBarIntegration.h"' not in text:
            text = '#import "I27TB_TabBarIntegration.h"\n' + text
        result['I27TB_' + name] = text.encode()
    # Refuse mixed snapshots if the runtime agent is writing during generation.
    if any((sources / name).read_bytes() != data for name, data in runtime_bytes.items()):
        raise ValueError('Runtime changed during generation; rerun after runtime edit completes')
    verify_upstream()
    generators = {str(p.relative_to(ROOT)): sha(p.read_bytes())
                  for p in sorted((ROOT / 'tools').glob('*.py'))}
    manifest = {
        'schema': 1, 'namespace': PREFIX, 'swift_module': 'iOS2627Anims',
        'upstream': {k: upstream[k] for k in ('repository', 'version', 'commit', 'tree')},
        'input_hashes': {
            **{'Upstream/' + k: v for k, v in upstream['files'].items()},
            **{'Sources/' + k: sha(v) for k, v in runtime_bytes.items()},
            'source-manifest.json': sha((ROOT / 'source-manifest.json').read_bytes()),
            **generators,
        },
        'original_staged_hashes': {k: sha(v.encode()) for k, v in sorted(staged.items())},
        'identifier_mapping': mapping,
        'foreign_extension_members': extensions,
        'outputs': {'Generated/' + k: sha(v) for k, v in sorted(result.items())},
        'compile': {
            'swift_module': 'iOS2627Anims',
            'swift': ['Generated/' + k for k in sorted(result) if k.endswith('.swift')],
            'objc': ['Generated/' + k for k in sorted(result) if k.endswith('.m')],
            'bridging_header_import': 'Generated/I27TB_Host.h',
            'headers': ['Generated/' + k for k in sorted(result) if k.endswith('.h')],
        },
        'resources': {
            'shader': 'Upstream/' + SHADER, 'shader_sha256': upstream['files'][SHADER],
            'bundle_identifier': 'com.ning.ios2627anims.tabbarresources', 'version': '0.6.7',
            'install_relative': 'Library/Application Support/iOS27Animations/TabBarResources.bundle',
            'compiler': 'tools/prepare_resources.py',
        },
        'policy': {
            'original_stage_called': True, 'vendor_swift_count': 33,
            'runtime_swift_count': 2, 'shader_modified': False,
            'second_dylib': False, 'switch_feature_modified_or_reused': False,
            'literal_comments_untouched_by_namespace': True,
            'include_filename_edits': True, 'upstream_imports_isolated_in_child': True,
        },
    }
    return result, json_bytes(manifest)


def assert_current(outputs, manifest):
    problems = []
    if not MANIFEST.exists() or MANIFEST.read_bytes() != manifest:
        problems.append('generation-manifest.json stale/missing')
    for name, data in outputs.items():
        p = GENERATED / name
        if not p.exists() or p.read_bytes() != data:
            problems.append('Generated/' + name + ' stale/missing')
    actual = {p.name for p in GENERATED.glob('I27TB_*') if p.suffix in ('.swift', '.h', '.m')}
    if actual != set(outputs):
        problems.append('Generated source set mismatch: ' + repr(sorted(actual ^ set(outputs))))
    if problems:
        raise ValueError('\n'.join(problems))


def write_if_changed(path, data):
    if not path.exists() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        temporary = path.with_name(path.name + '.tmp')
        temporary.write_bytes(data)
        temporary.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='read-only verify inputs, generation and hashes')
    parser.add_argument('--list', action='store_true', help='print the complete compile-input list')
    args = parser.parse_args()
    outputs, manifest = build_plan()
    if args.check:
        assert_current(outputs, manifest)
    else:
        GENERATED.mkdir(parents=True, exist_ok=True)
        for name, data in outputs.items():
            write_if_changed(GENERATED / name, data)
        for path in GENERATED.glob('I27TB_*'):
            if path.suffix in ('.swift', '.h', '.m') and path.name not in outputs:
                path.unlink()
        write_if_changed(MANIFEST, manifest)
    if args.list:
        print(json.dumps(json.loads(manifest)['compile'], indent=2))
    else:
        print('I27TB: 33 staged + 2 runtime Swift, 2 ObjC, 3 headers; ' +
              ('verified (read-only)' if args.check else 'generated (no compile/link)'))


if __name__ == '__main__':
    main()
