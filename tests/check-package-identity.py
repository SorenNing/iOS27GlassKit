#!/usr/bin/env python3
"""Package identity is independent of the saved-preferences namespace."""
import os
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]
NEW = 'com.ning.ios2627anims'
control = dict(line.split(': ', 1) for line in
               (ROOT / 'iOS27Animations/control').read_text().splitlines() if ': ' in line)
assert control['Package'] == NEW
assert control['Name'] == 'iOS27features'
assert control['Author'] == 'Ning' and control['Maintainer'] == 'Ning'
expected_arch = os.environ.get('PACKAGE_ARCH', 'iphoneos-arm64e')
expected_ver = os.environ.get('PACKAGE_VERSION', '1.0.27')
assert control['Version'] == expected_ver and control['Architecture'] == expected_arch
assert 'firmware (>= 16.0)' in control['Depends']
assert {'com.banshengnianhua.theseusmenu', 'com.ning.theseusmenu'} <= set(control['Conflicts'].split(', '))
assert 'com.ning.liquidflashlight27' in control['Conflicts'].split(', ')
assert 'com.ning.liquidflashlight27' in control['Replaces'].split(', ')
assert 'Icon' not in control
for field in ('Conflicts', 'Replaces'):
    entries = [x.strip() for x in control[field].split(',')]
    assert NEW not in entries, (field, entries)
expected = f"{control['Package']}_{control['Version']}_{control['Architecture']}.deb"
assert expected == f"com.ning.ios2627anims_{expected_ver}_{expected_arch}.deb"

res = ROOT / 'iOS27Animations/Prefs/Resources'
for page in ('Root',):
    rows = plistlib.loads((res / (page + '.plist')).read_bytes())['items']
    for row in rows:
        if 'key' in row:
            assert row['defaults'] == NEW
            if row['key'] in ('LiquidDesktopEnabled', 'GlassEditMenuEnabled', 'Glass3DEnabled', 'PopupGlassEnabled', 'SystemGlassEnabled', 'NotificationGlassEnabled'):
                assert 'PostNotification' not in row, 'Controller-only notification must not be duplicated'
            else:
                assert row['PostNotification'] == NEW + '/changed'

controller = (ROOT / 'iOS27Animations/Prefs/CG27RootListController.m').read_text()
assert 'static NSString *const kCG27Changed = @"com.ning.ios2627anims/changed";' in controller
assert 'CG27MigrateLegacyPreferences' not in controller
assert 'com.bazik1337.ios2627anims' not in controller
workflow = (ROOT / '.github/workflows/build-roothide.yml').read_text()
assert all(f'usr/share/doc/{NEW}/' in step for step in workflow.splitlines() if 'usr/share/doc/' in step)
assert workflow.count(f'usr/share/doc/{NEW}/LiquidFlashlight27') == 4
assert workflow.count(f'usr/share/doc/{NEW}/GlassSystemUI') == 3
assert 'python3 tests/check-package-identity.py' in workflow
assert not re.search(r'^\s+(push|pull_request|schedule):', workflow, re.M)
rootless = (ROOT / '.github/workflows/build-arm64-rootless.yml').read_text()
assert 'PACKAGE_SCHEME: rootless' in rootless and 'PACKAGE_ARCH: iphoneos-arm64' in rootless
assert 'verify-arm64-rootless.py' in rootless and 'MACHO_SUBTYPE:' in rootless
print('PASS package identity: Sileo name iOS27features; Author Ning / Maintainer Ning; ' + expected)
