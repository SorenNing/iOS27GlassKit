"""Verify the pinned originals, actual build inputs and preference coverage."""
from pathlib import Path
import hashlib, json, plistlib
app = Path(__file__).resolve().parents[1]/'iOS27Animations'
g = app/'GlassExtras'
manifest = json.loads((g/'upstream.json').read_bytes())
assert set(manifest) == {'liquid-3D', 'LiquidAlert'}
make = (app/'Makefile').read_text()
settings = app/'Prefs/Resources'
root = plistlib.loads((settings/'Root.plist').read_bytes())['items']
for repo, count, pin, src, dest, page in [
    ('liquid-3D', 28, '24eb950d77eec591f4eb7ecff143fa05d1b62987', 'src','Liquid3D','Glass3D'),
    ('LiquidAlert', 29, 'aabd30c5353a5cc60fbac4360e6eafebfad44229', 'Sources','LiquidAlert','PopupGlass')]:
    rec = manifest[repo]
    original = g/'Upstream'/repo
    assert rec['commit']==pin and len(rec['files'])==count
    assert rec['files']=={p.relative_to(original).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
        for p in original.rglob('*') if p.is_file()},repo
    copies = g/'Integrated'/dest
    expected = {p.name:p.read_bytes() for p in (original/src).iterdir()}
    if dest == 'Liquid3D':
        expected['L3GlassPlatterView.swift'] = expected['L3GlassPlatterView.swift'].replace(
            b'    private func applyAppearance() {\n        edgeKey = nil\n        setNeedsLayout()\n    }',
            b'    private func applyAppearance() {\n        edgeKey = nil\n        setNeedsLayout()\n        if window != nil && bounds.width > 2 && bounds.height > 2 {\n            UIView.performWithoutAnimation {\n                self.layoutIfNeeded()\n            }\n        }\n    }',
            1,
        )
    elif dest == 'LiquidAlert':
        expected['LiquidAlertGlassView.m'] = expected['LiquidAlertGlassView.m'].replace(
            b'    if (!previousTraitCollection ||\n        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection] ||\n        self.traitCollection.displayScale!=previousTraitCollection.displayScale) {\n        [self setNeedsLayout];\n    }',
            b'    if (!previousTraitCollection ||\n        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection] ||\n        self.traitCollection.displayScale!=previousTraitCollection.displayScale) {\n        [self setNeedsLayout];\n        if (self.window && self.bounds.size.width > 2.0 && self.bounds.size.height > 2.0) {\n            [UIView performWithoutAnimation:^{\n                [self layoutIfNeeded];\n            }];\n        }\n    }',
            1,
        )
        expected['Tweak.m'] = expected['Tweak.m'].replace(
            b'    else if (sel==@selector(traitCollectionDidChange:)) original=gTraitsChanged;\n    ((void(*)(id,SEL,id))original)(alert,sel,value);\n    LAQueueRefresh(alert);',
            b'    else if (sel==@selector(traitCollectionDidChange:)) original=gTraitsChanged;\n    ((void(*)(id,SEL,id))original)(alert,sel,value);\n    if (sel==@selector(traitCollectionDidChange:)) {\n        LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);\n        if (state.active && !state.closing && !state.updating) {\n            LAApplyPresentation(alert,YES);\n            return;\n        }\n    }\n    LAQueueRefresh(alert);',
            1,
        )
    assert {p.name:p.read_bytes() for p in copies.iterdir()}==expected, dest
    for p in copies.iterdir():
        if p.suffix not in ('.m','.mm','.swift'): continue
        rel = p.relative_to(g).as_posix()
        wrapper = {'L3Menu.mm':'MenuEntry.mm','LiquidAlertRuntime.m':'PopupRuntime.m'}.get(p.name)
        if wrapper: assert '#import "'+rel+'"' in (g/wrapper).read_text()
        assert make.count('GlassExtras/'+(wrapper or rel))==1
    before = plistlib.loads((original/'Prefs/Resources/Root.plist').read_bytes())['items']
    after = plistlib.loads((settings/(page+'.plist')).read_bytes())['items']
    for k in ('key','action'):
        assert [x[k] for x in before if k in x and x[k]!='Enabled']==[x[k] for x in after if k in x]
    for old in before:
        if 'key' in old and old['key']!='Enabled':
            new, = [r for r in after if r.get('key')==old['key']]
            assert old.items() <= new.items(),old
    toggle, = [x for x in root if x.get('key')==page+'Enabled']
    link, = [x for x in root if x.get('plist')==page]
    assert toggle['default'] is False and link['detail']=='I27'+page+'Page'
    assert '@implementation '+link['detail'] in (app/'Prefs'/(page+'Page.m')).read_text()
    assert (page+'Page.m') in (app/'Prefs/Makefile').read_text()
print('PASS: 57 pinned originals, 13 identical runtime inputs, both links, all keys, ranges and actions')
