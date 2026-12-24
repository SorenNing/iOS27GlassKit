#!/usr/bin/env python3
import hashlib, io, json, pathlib, plistlib, struct, subprocess, sys, tarfile, tempfile

root = pathlib.Path(__file__).resolve().parents[1]
pkgs = pathlib.Path(sys.argv[1])
debs = list(pkgs.glob('*.deb'))
assert len(debs) == 1, debs
p = debs[0]

def run(*args):
    result = subprocess.run(args, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(f'{args[0]} exited {result.returncode}: {result.stderr.strip()[-3000:]}')
    return result.stdout

print(f'deb size: {p.stat().st_size} bytes')

with tempfile.TemporaryDirectory() as tmp:
    d = pathlib.Path(tmp)
    control = run('dpkg-deb', '-f', str(p))
    fields = dict(x.split(': ', 1) for x in control.splitlines() if ': ' in x)
    assert fields['Architecture'] == 'iphoneos-arm64e', fields
    source_control = dict(x.split(': ', 1) for x in (root / 'iOS27Animations/control').read_text().splitlines() if ': ' in x)
    assert fields['Version'] == source_control['Version'], fields
    assert fields['Author'] == 'Ning' and fields['Maintainer'] == 'Ning', fields
    assert fields['Package'] == 'com.ning.ios2627anims', fields
    assert fields['Name'] == 'iOS27features' and 'Icon' not in fields, fields
    assert p.name == f"{fields['Package']}_{fields['Version']}_{fields['Architecture']}.deb", p.name
    assert 'com.opa334.libsandy' in fields['Depends'], fields
    run('dpkg-deb', '-x', str(p), str(d))
    archive = subprocess.check_output(['dpkg-deb', '--fsys-tarfile', str(p)])
    def _no_pax(buf, lbl):
        o = 0
        while o + 512 <= len(buf):
            b = buf[o:o + 512]
            if b == b'\x00' * 512:
                break
            assert chr(b[156]) not in ('x', 'g'), f'{lbl}: unsupported PAX header {chr(b[156])!r}'
            s = b[124:136].rstrip(b'\x00 ').decode('ascii', 'replace')
            o += 512 + ((int(s, 8) if s else 0) + 511) // 512 * 512
    _no_pax(archive, 'data.tar')
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        members = {x.name.lstrip('./'): x for x in tar.getmembers()}
    for profile_name, allowed in (
        ('TabBar_ReadConfig.plist', '/rootfs/var/mobile/Library/Accessibility/iOS27Animations-tabbar.plist'),
        ('GlassEditMenu_ReadConfig.plist', '/rootfs/var/mobile/Library/Accessibility/iOS27Animations-editmenu.plist'),
        ('LiquidAlert_ReadConfig.plist', '/rootfs/var/mobile/Library/Accessibility/iOS27Animations-alert.plist'),
        ('SystemGlass_ReadConfig.plist', '/rootfs/var/mobile/Library/Accessibility/iOS27Animations-systemglass.plist'),
        ('LiquidGlassEngine_ReadConfig.plist', '/rootfs/var/mobile/Library/Accessibility/iOS27Animations-liquidglass.plist'),
    ):
        item = d / 'Library/libSandy' / profile_name
        assert item.is_file(), profile_name
        assert plistlib.loads(item.read_bytes()) == {'AllowedProcesses': ['*'], 'Extensions': [{'type': 'file', 'extension_class': 'com.apple.app-sandbox.read', 'path': allowed}]}
        member = members.get('Library/libSandy/' + profile_name)
        assert member is not None and member.uid == member.gid == 0 and member.mode == 0o644
    ctrl_archive = subprocess.check_output(['dpkg-deb', '--ctrl-tarfile', str(p)])
    _no_pax(ctrl_archive, 'control.tar')
    with tarfile.open(fileobj=io.BytesIO(ctrl_archive)) as ctrl_tar:
        ctrl_members = {x.name.lstrip('./'): x for x in ctrl_tar.getmembers()}
    assert 'postinst' in ctrl_members and (ctrl_members['postinst'].mode & 0o111) == 0o111
    files = [x.relative_to(d).as_posix() for x in d.rglob('*') if x.is_file()]
    assert not any(x.startswith('var/jb/') for x in files), files
    lib = d / 'Library/MobileSubstrate/DynamicLibraries/iOS2627Anims.dylib'
    media_lib = d / 'Library/MobileSubstrate/DynamicLibraries/LiquidFlashlight27Media.dylib'
    desktop_bins = tuple(d / ('Library/MobileSubstrate/DynamicLibraries/' + name + '.dylib') for name in ('LiquidDesktop', 'LiquidDesktopBackboard', 'LiquidNotification', 'LiquidNotificationBackboard'))
    prefs = d / 'Library/PreferenceBundles/iOS2627AnimsPrefs.bundle'
    app = prefs / 'iOS2627AnimsPrefs'
    assert lib.is_file() and media_lib.is_file() and app.is_file()
    assert all(b.is_file() for b in desktop_bins), desktop_bins
    assert plistlib.loads((d / 'Library/MobileSubstrate/DynamicLibraries/LiquidFlashlight27Media.plist').read_bytes()) == {'Filter': {'Executables': ['mediaserverd', 'cameracaptured']}}
    lf_bundle = d / 'Library/Application Support/iOS27Animations/LiquidFlashlight27.bundle'
    assert (lf_bundle / 'Flashlight-Dynamic.ca/main.caml').is_file()
    tb_bundle = d / 'Library/Application Support/iOS27Animations/TabBarResources.bundle'
    assert (tb_bundle / 'default.metallib').stat().st_size > 1000
    for name in ('README.md', 'NOTICE.md', 'firmware-manifest.json'):
        assert (d / 'usr/share/doc/com.ning.ios2627anims/LiquidFlashlight27' / name).is_file()
    for name in ('LICENSE', 'NOTICE'):
        assert (d / 'usr/share/doc/com.ning.ios2627anims/GlassSystemUI' / name).is_file()
    entry = plistlib.loads((d / 'Library/PreferenceLoader/Preferences/iOS2627AnimsPrefs.plist').read_bytes())['entry']
    assert entry['icon'] == 'icon.png' and entry['isController'] is True
    for page in ('Root', 'TabBarHiddenTabs', 'Glass3D', 'PopupGlass', 'SystemGlass', 'BannerAnimation', 'NotificationGlass'):
        assert (prefs / (page + '.plist')).is_file()
        assert (prefs / 'zh-Hans.lproj' / (page + '.strings')).is_file()
    prefs_info = plistlib.loads((prefs / 'Info.plist').read_bytes())
    assert prefs_info['CFBundleShortVersionString'] == prefs_info['CFBundleVersion'] == fields['Version']
    out = []
    for f in (lib, media_lib, app, *desktop_bins):
        data = f.read_bytes()
        assert data[:4] == b'\xcf\xfa\xed\xfe', (str(f), data[:4])
        cpu, sub = struct.unpack_from('<II', data, 4)
        assert cpu == 0x100000c and sub == 0x80000002, (f, hex(cpu), hex(sub))
        run('codesign', '--verify', '--strict', '--verbose=4', str(f))
        out.append({'path': f.relative_to(d).as_posix(), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'subtype': hex(sub), 'signature': 'strict-pass'})
    report = {'status': 'passed', 'filename': p.name, 'bytes': p.stat().st_size, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest(), 'control': fields, 'mach_o': out, 'file_count': len(files)}
    (pkgs / 'verification.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(report, ensure_ascii=False, indent=2))
