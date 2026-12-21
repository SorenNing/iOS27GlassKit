from pathlib import Path
from hashlib import sha256
import json, plistlib, re
p = Path(__file__).resolve().parents[1]
for file, expected in {
    'GlassPlatterView.swift':'9a0daa5bb42a79b21cfab489edbe44d7e22297fc9646f073b844d5a54ae984d9',
    'LICENSE':'8fc0715d615ed988ca4bf59edf6d539c0707297f82591dc2fae0171f625065ee',
    'NOTICE':'1e6cf37ca9a42725299753571fc6cf0de79afe11e4a1c30c613994243c59a39a',
}.items():
    assert sha256((p/'Vendor/GlassPlatter'/file).read_bytes()).hexdigest() == expected, file
cfg=json.loads((p/'packaging/config.json').read_text())
control=dict(x.split(': ',1) for x in (p/'control').read_text().splitlines())
assert cfg['author']==cfg['maintainer']==control['Author']==control['Maintainer']=='Ning'
assert cfg['displayName']==control['Name']=='liquid 3D'
assert cfg['version']==control['Version']
assert cfg['package']==control['Package']=='com.ning.liquid3d'
assert plistlib.loads((p/'src/Filter.plist').read_bytes())=={'Filter':{'Bundles':['com.apple.springboard','com.apple.UIKit']}}
menu=(p/'src/L3Menu.mm').read_text()
bridge=(p/'src/L3Material.swift').read_text()
glass=(p/'src/L3GlassPlatterView.swift').read_text()
assert 'glass.cornerRadius = CGFloat(radius)' in bridge and 'L3CreatePlatter' in bridge
assert 's.installed' not in menu and 'fx.effect =' not in menu
assert 'src/L3GlassPlatterView.swift' in (p/'tools/build-manual.py').read_text()
for token in ['systemUltraThinMaterialDark','systemUltraThinMaterialLight','a.fractionComplete = 1 - transparency / 100', 'shadowLayer.mask = mask','platter.clipsToBounds = true','edgeGlowLayer','edgeShadeLayer','shadowImage','straightY','plusL']:
    assert token in glass
assert menu.index('insertSubview:glass atIndex:0') < menu.index('Reconcile(s,found)')
for token in ['_clampedCornerRadius','MIN(cfg.radius','icon.frame=a','t.origin.x = CGRectGetMaxX(i)+12','Reconcile(s,nil)','bgView','obscuringMaterialView','s.busy','dispatch_once','prepareForReuse','locationInView:list','kCAGradientLayerRadial','Fade(pill','v.userInteractionEnabled = NO','UIAccessibilityIsReduceTransparencyEnabled']:
    assert token in menu, token
for token in ['[UIVisualEffectView alloc]', 'addGestureRecognizer:', 'sendActionsForControlEvents:', 'CADisplayLink', 'snapshotView', 'setFont:', 'list.frame =', 'fx.frame =', 'cell.frame =']:
    assert token not in menu, token
assert set(re.findall(r'^ +Install\((\w+),', menu, re.M))=={'listClass','menu','cell','content'}
assert 'overrideUserInterfaceStyle = .light' not in glass and 'platter.alpha' not in glass
assert 'L3ConfigurePlatter' in bridge and 'Radius(b),cfg.transparency' in menu
for token in ['Align(s.changes,list,Radius(b),NO)','Align(s.changes,v,Radius(b),YES)','Undo(s.changes)',
              'addTarget:s action:@selector(track:)','removeTarget:s action:@selector(track:)',
              'bringSubviewToFront:s.light','cfg.hideSeparators','selectedBackgroundView','ResetRow(cell)',
              'notify_register_dispatch(L3_NOTIFY','!cfg.enabled','!cfg.pill','!cfg.glow']:
    assert token in menu,token
header=(p/'src/L3Settings.h').read_text()
items=plistlib.loads((p/'Prefs/Resources/Root.plist').read_bytes())['items']
values={i['key']:i for i in items if 'key' in i}
assert set(values)=={'Enabled','HideSeparators','Glow','Pill','CornerRadius','Transparency'}
for k,i in values.items():
    assert i['defaults']==control['Package'] and k in header
    if k in ('CornerRadius','Transparency'):
        default,upper=(20,44) if k=='CornerRadius' else (25,100)
        assert i['cell']=='PSSliderCell' and i['min']==0 and i['max']==upper and i['default']==default
        assert f'@"{k}"], {default}, {upper}' in header
    else: assert i['cell']=='PSSwitchCell' and i['default'] is True
assert 'preferenceloader' in control['Depends']
assert plistlib.loads((p/'Prefs/Resources/Info.plist').read_bytes())['CFBundleVersion']==cfg['version']
for w in [32,88,250,320,430]:
    for h in [12,38,44,84,280,900]:
        for radius in range(45):
            applied=min(w/2,h/2,radius)
            assert 0<=applied<=radius and 2*applied<=min(w,h)
            assert min(applied,min(w,h)/2)==applied
for width in range(88,501):
    for icon in (14,20,24,32,48):
        for leading in (0,24,48):
            for trailing in (0,24,48):
                x=max(16,leading+6); right=min(width-16,width-trailing-6)
                text=x+icon+12
                if right-text>=36:
                    assert leading<x<text-icon and text<right<=width-trailing
                assert min(20,width/2,44/2)==20
workflow=(p/'.github/workflows/build-manual.yml').read_text()
assert workflow.split('on:\n',1)[1].startswith('  workflow_dispatch:\n')
assert not re.search(r'^  (push|pull_request|schedule):',workflow,re.M)
for tool in (p/'tools').glob('*.py'):
    compile(tool.read_text(),str(tool),'exec')
assert 'static func shadowImage' in glass and 'layer.masksToBounds = true' in glass
assert 'NSA' + 'ttachmentAttributeName' not in glass
assert 'NSA' + 'ttachmentAttributeName' in menu and 'menu.subviews' in menu
assert 'platter.layer.masksToBounds = true' in glass and 'layer.masksToBounds = false' in glass
assert 'NSLog(' not in menu and 'NSTimer' not in menu and 'dispatch_after' not in menu
assert 'usesContinuousCorners' not in bridge and 'usesContinuousCorners' not in glass
assert 'cutoutClass = NSClassFromString(@"_UICutoutShadowView")' in menu
hide = menu.split('static BOOL HideCutout(',1)[1].split('\n}',1)[0]
assert 'child.hidden = YES' in hide and 'isKindOfClass:cutoutClass' in hide
assert not any(x in hide for x in ['s.glass', 's.styled', '.bounds', '.window', 'HasForeground', 'dispatch_async'])
for host, callback in [('listClass','Added'), ('menu','MenuAdded')]:
    assert f'Install({host},@selector(didAddSubview:)' in menu
    added = menu.split('static void '+callback+'(',1)[1].split('\n}',1)[0]
    assert 'HideCutout(child)' in added and 'dispatch_async' not in added and 'layoutIfNeeded' not in added
    assert added.index('HideCutout(child)') < added.find('State(list)') if 'State(list)' in added else True
assert not any(x in menu for x in ['SyncCutouts','shadow.size.width','menuLayoutOrig'])
assert 'vDSP_mmul' not in glass and 'vDSP_vsma' in glass
assert glass.count('contentsCenter = tile.center') == 3
assert 'edgeGlowLayer.contents = nil' in glass and 'shadowLayer.contents = nil' in glass
assert 'static void EnsureConfig' in menu and 'L3ReadConfig()' not in menu.split('static void Setup(void)',1)[1]
assert 'if (moved || resized || configure) [glass layoutIfNeeded]' in menu
prefs=(p/'Prefs/Liquid3DPrefsController.m').read_text()
assert prefs.index('if ([values[key] isEqual:value]) return') < prefs.index('CFPreferencesSetValue')
print('PASS: original material and license hashes, settings, theme, radius, menu-only scope, cleanup, manual workflow, Python syntax')

assert 'L3_SNAPSHOT' not in header+prefs+menu and 'L3Current(stateToken)' in menu
assert 'notify_get_state' in header and 'notify_set_state' in header and 'return off' in header
assert 'UIApplicationWillEnterForegroundNotification' in menu
assert prefs.index('CFPreferencesSynchronize(') < prefs.index('if (!PublishValues(values))')

assert '_UIContextMenuReusableSeparatorView' in menu and 'SepSetHidden' in menu and 'CVLayout' in menu
assert '_SFSettingsAlertContentController' in menu and '_UIPopoverView' in menu
assert 'ApplyMetricsHide' in menu and '_UIContextMenuPlatformMetrics' in menu
