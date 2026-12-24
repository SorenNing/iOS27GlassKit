#!/usr/bin/env python3
"""Verify a real rootless arm64 package and signed binaries."""
import hashlib, io, json, pathlib, plistlib, re, struct, subprocess, sys, tarfile, tempfile

root = pathlib.Path(__file__).resolve().parents[1]
pkgs = pathlib.Path(sys.argv[1])
debs = list(pkgs.glob('*.deb'))
assert len(debs) == 1, debs
package = debs[0]

def run(*args):
    result = subprocess.run(args, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(f'{args[0]} exited {result.returncode}: {result.stderr[-2500:]}')
    return result.stdout

print(f'deb size: {package.stat().st_size} bytes')

with tempfile.TemporaryDirectory(prefix='ios27-arm64-verify-') as tmp:
    dest = pathlib.Path(tmp)
    control = run('dpkg-deb', '-f', str(package))
    fields = dict(line.split(': ', 1) for line in control.splitlines() if ': ' in line)
    assert fields['Package'] == 'com.ning.ios2627anims', fields
    source_fields = dict(line.split(': ', 1) for line in (root / 'iOS27Animations/control').read_text().splitlines() if ': ' in line)
    assert fields['Version'] == source_fields['Version'] and fields['Architecture'] == 'iphoneos-arm64', fields
    assert fields['Author'] == 'Ning' and fields['Maintainer'] == 'Ning', fields
    assert fields['Name'] == 'iOS27features' and 'Icon' not in fields, fields
    assert package.name == f"{fields['Package']}_{fields['Version']}_{fields['Architecture']}.deb"
    assert 'com.opa334.libsandy' in fields['Depends']
    run('dpkg-deb', '-x', str(package), str(dest))
    raw = subprocess.check_output(['dpkg-deb', '--fsys-tarfile', str(package)])
    def _no_pax(buf, lbl):
        o = 0
        while o + 512 <= len(buf):
            b = buf[o:o + 512]
            if b == b'\x00' * 512:
                break
            assert chr(b[156]) not in ('x', 'g'), f'{lbl}: unsupported PAX header {chr(b[156])!r}'
            s = b[124:136].rstrip(b'\x00 ').decode('ascii', 'replace')
            o += 512 + (((int(s, 8) if s else 0) + 511) // 512) * 512
    _no_pax(raw, 'data.tar')
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        members = {m.name.lstrip('./'): m for m in archive.getmembers()}
    files = [p.relative_to(dest).as_posix() for p in dest.rglob('*') if p.is_file()]
    assert not any(p.startswith('Library/') for p in files), files
    assert all(p.startswith('var/jb/') or p.startswith('usr/') or p.startswith('DEBIAN/') for p in files), files
    for name, allowed in {
        'GlassEditMenu_ReadConfig.plist': '/var/mobile/Library/Accessibility/iOS27Animations-editmenu.plist',
        'TabBar_ReadConfig.plist': '/var/mobile/Library/Accessibility/iOS27Animations-tabbar.plist',
        'LiquidAlert_ReadConfig.plist': '/var/mobile/Library/Accessibility/iOS27Animations-alert.plist',
        'LiquidGlassEngine_ReadConfig.plist': '/var/mobile/Library/Accessibility/iOS27Animations-liquidglass.plist',
    }.items():
        profile = dest / 'var/jb/Library/libSandy' / name
        assert plistlib.loads(profile.read_bytes()) == {'AllowedProcesses': ['*'], 'Extensions': [{'type': 'file', 'extension_class': 'com.apple.app-sandbox.read', 'path': allowed}]}
        member = members['var/jb/Library/libSandy/' + name]
        assert member.uid == member.gid == 0 and member.mode == 0o644
    ctrl_raw = subprocess.check_output(['dpkg-deb', '--ctrl-tarfile', str(package)])
    _no_pax(ctrl_raw, 'control.tar')
    with tarfile.open(fileobj=io.BytesIO(ctrl_raw)) as ctrl_archive:
        ctrl_members = {m.name.lstrip('./'): m for m in ctrl_archive.getmembers()}
    assert 'postinst' in ctrl_members and (ctrl_members['postinst'].mode & 0o111) == 0o111
    prefs = dest / 'var/jb/Library/PreferenceBundles/iOS2627AnimsPrefs.bundle'
    main = dest / 'var/jb/Library/MobileSubstrate/DynamicLibraries/iOS2627Anims.dylib'
    media_lib = dest / 'var/jb/Library/MobileSubstrate/DynamicLibraries/LiquidFlashlight27Media.dylib'
    desktop_bins = tuple(dest / ('var/jb/Library/MobileSubstrate/DynamicLibraries/' + name + '.dylib') for name in ('LiquidDesktop', 'LiquidDesktopBackboard', 'LiquidNotification', 'LiquidNotificationBackboard'))
    app = prefs / 'iOS2627AnimsPrefs'
    lf_bundle = dest / 'var/jb/Library/Application Support/iOS27Animations/LiquidFlashlight27.bundle'
    tb_bundle = dest / 'var/jb/Library/Application Support/iOS27Animations/TabBarResources.bundle'
    assert main.is_file() and media_lib.is_file() and app.is_file() and all(b.is_file() for b in desktop_bins) and (tb_bundle / 'default.metallib').stat().st_size > 1000
    assert (lf_bundle / 'Flashlight-Dynamic.ca/main.caml').is_file()
    for page in ('Root', 'TabBarHiddenTabs', 'Glass3D', 'PopupGlass', 'NotificationGlass'):
        assert (prefs / (page + '.plist')).is_file()
        assert (prefs / 'zh-Hans.lproj' / (page + '.strings')).is_file()
    def slices(binary, expected_subs=(0,)):
        data = binary.read_bytes()
        if data[:4] == b'\xcf\xfa\xed\xfe':
            cpu, subtype = struct.unpack_from('<II', data, 4)
            assert cpu == 0x100000c and subtype in expected_subs, (binary, hex(cpu), hex(subtype))
            return {str(subtype): {'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}}
        assert data[:4] == b'\xca\xfe\xba\xbe', binary
        _, count = struct.unpack_from('>II', data)
        found = {}
        for i in range(count):
            cpu, subtype, offset, size, _ = struct.unpack_from('>IIIII', data, 8 + 20 * i)
            assert cpu == 0x100000c and subtype in expected_subs, (binary, hex(cpu), hex(subtype))
            thin = data[offset:offset + size]
            assert thin[:4] == b'\xcf\xfa\xed\xfe'
            found[subtype] = {'bytes': size, 'sha256': hashlib.sha256(thin).hexdigest()}
        assert set(found) == set(expected_subs), (binary, found)
        return found
    binaries = []
    for binary, expected_subs in ((main, (0,)), (media_lib, (0, 0x80000002)), (app, (0,)), *((p, (0,)) for p in desktop_bins)):
        binaries.append({'path': binary.relative_to(dest).as_posix(), 'slices': slices(binary, expected_subs)})
        run('codesign', '--verify', '--strict', '--verbose=4', str(binary))
    report = {
        'status': 'passed', 'filename': package.name, 'bytes': package.stat().st_size,
        'sha256': hashlib.sha256(package.read_bytes()).hexdigest(), 'control': fields,
        'mach_o': binaries, 'file_count': len(files), 'rootless_layout': 'var/jb/',
    }
    (pkgs / 'verification-arm64.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(report, ensure_ascii=False, indent=2))
