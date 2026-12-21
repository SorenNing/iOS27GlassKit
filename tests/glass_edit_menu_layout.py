from pathlib import Path
import plistlib
import struct

ROOT = Path(__file__).resolve().parents[1]
MENU = ROOT / 'iOS27Animations/GlassEditMenu'


def objc_class_names(data):
    """Read embedded runtime names, which remain after strip -x."""
    assert len(data) >= 32 and data[:4] == b'\xcf\xfa\xed\xfe', 'expected thin Mach-O 64'
    ncmds, commands_size = struct.unpack_from('<II', data, 16)
    end = 32 + commands_size
    assert end <= len(data), 'truncated load commands'
    offset = 32
    result = set()
    for _ in range(ncmds):
        assert offset + 8 <= end, 'truncated load command'
        command, size = struct.unpack_from('<II', data, offset)
        assert 8 <= size <= end - offset, 'bad load command size'
        if command == 0x19:  # LC_SEGMENT_64 / section_64
            assert size >= 72, 'truncated segment'
            count, = struct.unpack_from('<I', data, offset + 64)
            assert 72 + 80 * count <= size, 'truncated section table'
            for i in range(count):
                section = offset + 72 + 80 * i
                if data[section:section + 16].rstrip(b'\0') != b'__objc_classname':
                    continue
                length, start = struct.unpack_from('<QI', data, section + 40)
                assert end <= start <= len(data) and length <= len(data) - start, 'truncated class names'
                names = data[start:start + length]
                assert names.endswith(b'\0'), 'unterminated class names'
                result.update(filter(None, names.split(b'\0')))
        offset += size
    assert offset == end, 'load commands size mismatch'
    return result


def verify_menu_payload(base, rows, main):
    groups = []
    for row in rows:
        if row.get('cell') == 'PSGroupCell':
            groups.append([])
        else:
            groups[-1].append(row.get('key') or row.get('plist') or row.get('action'))
    assert groups == [
        ['Enabled', 'AppAnimations'],
        ['LiquidSwitchEnabled', 'LiquidDesktopEnabled', 'TabBarEnabled', 'TabBarStandaloneSearchEnabled',
         'TabBarAdaptiveWidthEnabled', 'TabBarHiddenTabs'],
        ['Flashlight27Enabled','Glass3DEnabled','Glass3D','PopupGlassEnabled','PopupGlass','GlassEditMenuEnabled','SystemGlassEnabled','SystemGlass'],
        ['BannerAnimationEnabled', 'BannerAnimation', 'NotificationGlassEnabled', 'NotificationGlass'],
        ['KeyboardGlassEnabled', 'KeyboardGlass', 'KeyboardShellEnabled', 'KeyboardShell17'],
        ['resetSettings', 'respring'],
    ], groups
    by_key = {row['key']:row for row in rows if 'key' in row}
    assert by_key['GlassEditMenuEnabled'] == {'cell':'PSSwitchCell','label':'启用玻璃编辑菜单',
        'key':'GlassEditMenuEnabled','defaults':'com.ning.ios2627anims','default':False}
    assert by_key['SystemGlassEnabled'] == {'cell':'PSSwitchCell','label':'启用系统全局玻璃',
        'key':'SystemGlassEnabled','defaults':'com.ning.ios2627anims','default':False}
    assert by_key['Flashlight27Enabled']['label'] == '启用27手电筒'
    assert by_key['Flashlight27Enabled']['default'] is False
    names = objc_class_names(main.read_bytes())
    expected_classes = {b'I27EMMenuBridge', b'I27EMMenuGlassPlatterView', b'L3MenuState', b'LiquidAlertGlassView', b'LAActionState', b'I27GSGlassPlatterView', b'GSSafariBarHost', b'GSSafariCapsuleState'}
    bundle = base/'Library/PreferenceBundles/iOS2627AnimsPrefs.bundle'
    for page in ('Glass3D','PopupGlass','SystemGlass'):
        installed = plistlib.loads((bundle/(page+'.plist')).read_bytes())
        assert installed == plistlib.loads((ROOT/'iOS27Animations/Prefs/Resources'/(page+'.plist')).read_bytes())
        assert (bundle/'zh-Hans.lproj'/(page+'.strings')).is_file()
    assert expected_classes <= names, ('missing menu runtime classes in main dylib', expected_classes - names)
    assert not any('theseusmenu' in p.name.lower() or 'glasseditmenu' in p.name.lower() or 'glasssystemui' in p.name.lower()
                   for p in main.parent.glob('*.dylib'))
    profile = base/'Library/libSandy/GlassEditMenu_ReadConfig.plist'
    prefix = '' if base.as_posix().endswith('/var/jb') else '/rootfs'
    assert plistlib.loads(profile.read_bytes()) == {'AllowedProcesses':['*'], 'Extensions':[
        {'type':'file','extension_class':'com.apple.app-sandbox.read',
         'path':prefix+'/var/mobile/Library/Accessibility/iOS27Animations-editmenu.plist'}]}
    notices = base/'usr/share/doc/com.ning.ios2627anims/GlassEditMenu'
    for path in (MENU/'Upstream/licenses').iterdir():
        assert (notices/path.name).read_bytes() == path.read_bytes(), path.name
