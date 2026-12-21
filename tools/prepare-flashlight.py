#!/usr/bin/env python3
"""Verify immutable LiquidFlashlight27 source and stage SpringBoard files into Generated/.

Never modifies iOS27Animations/FlashlightFeature/Upstream/.
"""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FEATURE = ROOT / 'iOS27Animations' / 'FlashlightFeature'
UPSTREAM = FEATURE / 'Upstream'
MANIFEST = FEATURE / 'source-manifest.json'
GENERATED = FEATURE / 'Generated'

COPY_FILES = [
    'backend/LF27BackendCore.c',
    'backend/LF27BackendCore.h',
    'backend/LF27BeamProtocol.c',
    'backend/LF27BeamProtocol.h',
    'backend/LF27TorchBridge.h',
    'backend/LF27TorchBridge.mm',
    'frontend/LF27Math.hpp',
    'frontend/LF27NativeAnimator.h',
    'frontend/LF27NativeAnimator.mm',
    'frontend/LF27PackageController.h',
    'frontend/LF27PackageController.mm',
    'frontend/LF27PanelController.h',
    'frontend/LF27PanelController.mm',
    'frontend/LF27ResourceManifest.inc',
    'integration/LF27Integration.h',
    'integration/LF27Integration.mm',
    'integration/LF27RuntimeABI.hpp',
    'integration/LF27StatePolicy.hpp',
]


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def verify_upstream() -> dict:
    manifest = json.loads(MANIFEST.read_text(encoding='utf-8'))
    actual = {
        p.relative_to(UPSTREAM).as_posix(): sha(p.read_bytes())
        for p in sorted(UPSTREAM.rglob('*'))
        if p.is_file()
    }
    if actual != manifest['files']:
        missing = sorted(set(manifest['files']) - set(actual))
        extra = sorted(set(actual) - set(manifest['files']))
        changed = sorted(k for k in actual.keys() & manifest['files'].keys() if actual[k] != manifest['files'][k])
        raise SystemExit(f'LiquidFlashlight27 immutable source mismatch: missing={missing} extra={extra} changed={changed}')
    return manifest


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f'prepare-flashlight: expected 1 match for {label}, found {count}')
    return text.replace(old, new, 1)


def stage_integration_h(text: str) -> str:
    return replace_once(
        text,
        '__attribute__((visibility("default"))) void LF27InstallIntegration(NSBundle *resourceBundle);',
        '__attribute__((visibility("default"))) void LF27InstallIntegration(NSBundle *resourceBundle);\n'
        '__attribute__((visibility("default"))) void LF27SetIntegrationEnabled(BOOL enabled, NSBundle *resourceBundle);',
        'LF27Integration.h',
    )


def stage_integration_mm(text: str) -> str:
    old = '''extern "C" void LF27InstallIntegration(NSBundle *resourceBundle) {
    if (!resourceBundle) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *bid = NSBundle.mainBundle.bundleIdentifier;
            NSString *proc = NSProcessInfo.processInfo.processName;
            if (![bid isEqualToString:@"com.apple.springboard"] && ![proc isEqualToString:@"SpringBoard"]) return;
            LF27InitHotSelectors();
            gManager = [LF27ActivityManager new];
            gManager.bundle = resourceBundle;
            NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
            [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
                (void)n;
                dispatch_async(dispatch_get_main_queue(), ^{ if (!gManager.started) [gManager startFromUserAction]; });
            }];
            [nc addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
                (void)n;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!gManager.started) [gManager startFromUserAction];
                    else if (gManager.wasOn || gManager.element) [gManager requestRefresh];
                });
            }];
            [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
                (void)n;
                if (NSThread.isMainThread) [gManager stop];
                else dispatch_sync(dispatch_get_main_queue(), ^{ [gManager stop]; });
            }];
            [gManager start];
        });
    });
}'''
    new = '''static void LF27EnsureLifecycleObservers(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        LF27InitHotSelectors();
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            dispatch_async(dispatch_get_main_queue(), ^{ if (gManager && !gManager.terminating && !gManager.started) [gManager startFromUserAction]; });
        }];
        [nc addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!gManager || gManager.terminating) return;
                if (!gManager.started) [gManager startFromUserAction];
                else if (gManager.wasOn || gManager.element) [gManager requestRefresh];
            });
        }];
        [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            if (NSThread.isMainThread) [gManager stop];
            else dispatch_sync(dispatch_get_main_queue(), ^{ [gManager stop]; });
        }];
    });
}

extern "C" void LF27SetIntegrationEnabled(BOOL enabled, NSBundle *resourceBundle) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *bid = NSBundle.mainBundle.bundleIdentifier;
        NSString *proc = NSProcessInfo.processInfo.processName;
        if (![bid isEqualToString:@"com.apple.springboard"] && ![proc isEqualToString:@"SpringBoard"]) return;
        if (!enabled) {
            if (gManager) {
                [gManager stop];
                gManager = nil;
                LF27WriteDiag(@"disabled", @"integration disabled by preference", nil);
            }
            return;
        }
        if (!resourceBundle) return;
        LF27EnsureLifecycleObservers();
        if (gManager && !gManager.terminating) {
            if (!gManager.started) [gManager startFromUserAction];
            return;
        }
        gManager = [LF27ActivityManager new];
        gManager.bundle = resourceBundle;
        [gManager start];
    });
}

extern "C" void LF27InstallIntegration(NSBundle *resourceBundle) {
    LF27SetIntegrationEnabled(YES, resourceBundle);
}'''
    return replace_once(text, old, new, 'LF27Integration.mm')


def stage_resource_manifest(text: str) -> str:
    lossless_dir = FEATURE / 'Lossless'
    lossless = json.loads((lossless_dir / 'manifest.json').read_text(encoding='utf-8'))
    fw_manifest = json.loads((UPSTREAM / 'firmware-manifest.json').read_text(encoding='utf-8'))
    fw_prefix = '24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework/'
    entries = {}
    for row in fw_manifest['files']:
        if not row['path'].startswith(fw_prefix):
            continue
        rel = row['path'][len(fw_prefix):]
        digest = row['sha256']
        if rel.endswith('.png'):
            comp_digest = lossless[digest][0]
            comp_path = lossless_dir / f'{digest}.png'
            assert sha(comp_path.read_bytes()) == comp_digest, rel
            digest = comp_digest
        entries[rel] = digest
    assert len(entries) == 26
    lines = ['// Generated from original 24C5058a / iPhone16,2 with verified lossless PNG digests; do not substitute sample resources.', '@{']
    for k, v in sorted(entries.items()):
        lines.append(f'    @"{k}": @"{v}",')
    lines.append('}')
    staged = '\n'.join(lines) + '\n'
    assert len(text) > 0
    return staged


def build_outputs() -> dict:
    verify_upstream()
    outputs = {}
    for rel in COPY_FILES:
        p = UPSTREAM / rel
        if rel == 'integration/LF27Integration.h':
            outputs[rel] = stage_integration_h(p.read_text(encoding='utf-8')).encode('utf-8')
        elif rel == 'integration/LF27Integration.mm':
            outputs[rel] = stage_integration_mm(p.read_text(encoding='utf-8')).encode('utf-8')
        elif rel == 'frontend/LF27ResourceManifest.inc':
            outputs[rel] = stage_resource_manifest(p.read_text(encoding='utf-8')).encode('utf-8')
        else:
            outputs[rel] = p.read_bytes()
    return outputs


def write_if_changed(path: Path, data: bytes) -> None:
    if not path.exists() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(path.name + '.tmp')
        tmp.write_bytes(data)
        tmp.replace(path)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--check', action='store_true')
    args = ap.parse_args()
    outputs = build_outputs()
    if args.check:
        for rel, data in outputs.items():
            target = GENERATED / rel
            if not target.exists() or target.read_bytes() != data:
                raise SystemExit(f'Stale/missing generated Flashlight file: {target}')
        actual = {p.relative_to(GENERATED).as_posix() for p in GENERATED.rglob('*') if p.is_file()}
        if actual != set(outputs):
            raise SystemExit(f'Unexpected generated Flashlight files: {sorted(actual ^ set(outputs))}')
        print(f'PASS: LiquidFlashlight27 upstream verified (141 files) and {len(outputs)} staged files current')
    else:
        for rel, data in outputs.items():
            write_if_changed(GENERATED / rel, data)
        for p in sorted(GENERATED.rglob('*')):
            if p.is_file() and p.relative_to(GENERATED).as_posix() not in outputs:
                p.unlink()
        print(f'Staged {len(outputs)} LiquidFlashlight27 files into {GENERATED}')


if __name__ == '__main__':
    main()
