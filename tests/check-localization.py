#!/usr/bin/env python3
import os, pathlib, plistlib, re

root = pathlib.Path(__file__).resolve().parents[1]
prefs = root / 'iOS27Animations/Prefs'
original = root / 'iOS27Animations'

expected_scheme = os.environ.get('PACKAGE_SCHEME', 'roothide')
assert f'THEOS_PACKAGE_SCHEME = {expected_scheme}' in (original / 'Makefile').read_text()
expected_arch_line = 'ARCHS = arm64' if expected_scheme == 'rootless' else 'ARCHS = arm64e'
assert expected_arch_line in (original / 'Makefile').read_text()
assert expected_arch_line in (prefs / 'Makefile').read_text()
assert sorted(p.name for p in (prefs / 'Resources').glob('*.lproj')) == ['zh-Hans.lproj']
assert '-F$(THEOS_PROJECT_DIR)/Prefs/linker' in (prefs / 'Makefile').read_text()
stub = prefs / 'linker/Preferences.framework/Preferences.tbd'
assert 'PSListController._specifiers' in stub.read_text()
assert 'PSTableCell' in stub.read_text()
assert 'PSSpecifier' in stub.read_text()
assert '/System/Library/PrivateFrameworks/Preferences.framework/Preferences' in stub.read_text()

for page in ('Root', 'TabBarHiddenTabs', 'Glass3D', 'PopupGlass', 'SystemGlass', 'BannerAnimation', 'NotificationGlass'):
    r = prefs / 'Resources'
    data = plistlib.loads((r / (page + '.plist')).read_bytes())
    s = (r / 'zh-Hans.lproj' / (page + '.strings')).read_text()
    translations = dict(re.findall(r'^"([^"\n]+)"\s*=\s*"([^"\n]*)";', s, re.M))
    keys = {item.get('label') for item in data['items'] if item.get('label')}
    keys.add(data['title'])
    assert not (keys - set(translations) - {'@bazik1337', 'GitHub'}), keys - set(translations)
    assert all(translations.values())
    print(page, len(data['items']), len(translations))

for p in root.rglob('*.plist'):
    if p.name == 'iOS2627Anims.plist':
        assert 'com.apple.springboard' in p.read_text()
        assert 'com.apple.Preferences' in p.read_text()
    else:
        plistlib.loads(p.read_bytes())

entry = plistlib.loads((prefs / 'layout/Library/PreferenceLoader/Preferences/iOS2627AnimsPrefs.plist').read_bytes())['entry']
assert entry['label'] == 'iOS27features' and entry['icon'] == 'icon.png'
control = dict(line.split(': ', 1) for line in (original / 'control').read_text().splitlines() if ': ' in line)
assert control['Version'] == os.environ.get('PACKAGE_VERSION', '1.0.20') and control['Architecture'] == os.environ.get('PACKAGE_ARCH', 'iphoneos-arm64e')
assert control['Package'] == 'com.ning.ios2627anims'
assert control['Name'] == 'iOS27features' and 'Icon' not in control
assert control['Author'] == 'Ning' and control['Maintainer'] == 'Ning'
wf = (root / '.github/workflows/build-roothide.yml').read_text()
assert 'workflow_dispatch:' in wf and not re.search(r'^\s+(push|pull_request|schedule):', wf, re.M)
print('PASS slimmed source and localized resources (static only)')
