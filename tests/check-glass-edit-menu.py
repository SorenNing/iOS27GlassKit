#!/usr/bin/env python3
"""Verify pinned source, isolated runtime build inputs and settings wiring."""
from pathlib import Path
import hashlib
import json
import os
import plistlib

from glass_edit_menu_layout import ROOT, MENU
app = ROOT / 'iOS27Animations'
manifest = json.loads((MENU / 'upstream.json').read_text())
assert manifest['repository'] == 'https://github.com/ning682/TheseusMenu'
assert manifest['commit'] == '3761c89d7334978fcf3e3e677bee300b6dc3b0ea'
up = MENU / 'Upstream'
assert {p.relative_to(up).as_posix() for p in up.rglob('*') if p.is_file()} == set(manifest['files'])
for name, expected in manifest['files'].items():
    assert hashlib.sha256((up / name).read_bytes()).hexdigest() == expected, name
makefile = (app / 'Makefile').read_text()
for rel in ('Gate.m', 'Runtime/I27EMRuntime.m', 'Runtime/I27EMMenuBridge.swift', 'Runtime/I27EMMenuGlassPlatterView.swift'):
    assert makefile.count(f'GlassEditMenu/{rel}') == 1, rel
assert 'GlassEditMenu/Upstream' not in makefile
assert 'GlassEditMenu/Tests' not in makefile
runtime = (MENU / 'Runtime/I27EMRuntime.m').read_text()
assert 'I27EMEnabled()' in runtime and 'I27EMRestoreMenus();' in runtime and 'I27EMStopObserving();' in runtime
assert '[I27EMMenuBridge removeMenu:menu]' in runtime and 'class_addMethod' in runtime
bridge = (MENU / 'Runtime/I27EMMenuBridge.swift').read_text()
assert '@objc(I27EMMenuBridge)' in bridge and 'UIPasteboard' not in bridge and 'attributedText' not in bridge
platter = (MENU / 'Runtime/I27EMMenuGlassPlatterView.swift').read_text()
assert '.systemUltraThinMaterialDark' in platter and '.systemUltraThinMaterialLight' in platter
assert 'Metal' not in platter and 'UIGraphicsImageRenderer' not in platter
controller = (app / 'Prefs/CG27RootListController.m').read_text()
assert 'I27EMPublish(flag)' in controller and 'I27EMPublish(NO)' in controller
path = '/var/mobile/Library/Accessibility/iOS27Animations-editmenu.plist'
if os.environ.get('PACKAGE_SCHEME') != 'rootless': path = '/rootfs' + path
profile = plistlib.loads((app / 'layout/Library/libSandy/GlassEditMenu_ReadConfig.plist').read_bytes())
assert profile['Extensions'] == [{'type':'file', 'extension_class':'com.apple.app-sandbox.read','path':path}]
print(f'PASS: {len(manifest["files"])} upstream files, single-library sources and menu gate')
