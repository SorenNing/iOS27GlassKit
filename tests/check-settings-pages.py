#!/usr/bin/env python3
from pathlib import Path
import plistlib

root = Path(__file__).resolve().parents[1]
res = root / 'iOS27Animations/Prefs/Resources'
pages = {name: plistlib.loads((res / (name + '.plist')).read_bytes())
         for name in ('Root', 'TabBarHiddenTabs', 'Glass3D', 'PopupGlass', 'SystemGlass', 'BannerAnimation', 'NotificationGlass')}
rows = pages['Root']['items']

groups = [[]]
for row in rows:
    if row.get('cell') == 'PSGroupCell':
        if groups[-1]:
            groups.append([])
    elif 'key' in row or 'plist' in row or 'action' in row:
        groups[-1].append(row.get('key') or row.get('plist') or row.get('action'))

assert groups == [
    ['LiquidDesktopEnabled', 'LGDesktopMaterialMode', 'LGDesktopAppearanceMode'],
    ['TabBarEnabled', 'LGTabBarMaterialMode', 'LGTabBarAppearanceMode', 'TabBarStandaloneSearchEnabled', 'TabBarAdaptiveWidthEnabled', 'TabBarHiddenTabs'],
    ['Glass3DEnabled', 'LGGlass3DMaterialMode', 'LGGlass3DAppearanceMode', 'Glass3D'],
    ['PopupGlassEnabled', 'LGPopupMaterialMode', 'LGPopupAppearanceMode', 'PopupGlass'],
    ['GlassEditMenuEnabled', 'LGEditMenuMaterialMode', 'LGEditMenuAppearanceMode'],
    ['SystemGlassEnabled', 'LGSystemGlassMaterialMode', 'LGSystemGlassAppearanceMode', 'LGTopProgressiveBlurEnabled', 'SystemGlass'],
    ['NotificationGlassEnabled', 'LGNotificationMaterialMode', 'LGNotificationAppearanceMode', 'NotificationGlass'],
    ['LGSwitchEnabled', 'LGSliderEnabled', 'LGSegmentedEnabled', 'LGMaterialMode', 'LGAppearanceMode', 'LGFingerGlowEnabled', 'LGColorLoupeEnabled'],
    ['Flashlight27Enabled', 'BannerAnimationEnabled', 'BannerAnimation'],
    ['resetSettings', 'respring'],
], groups

for title, plist in (('隐藏底栏冗余按钮', 'TabBarHiddenTabs'), ('3D玻璃设置', 'Glass3D'), ('弹窗玻璃设置', 'PopupGlass'), ('系统全局玻璃设置', 'SystemGlass'), ('通知横幅动画', 'BannerAnimation'), ('通知液态玻璃设置', 'NotificationGlass')):
    assert any(x.get('label') == title and x.get('plist') == plist for x in rows), (title, plist)

for name, page in pages.items():
    for i, row in enumerate(page['items']):
        if row.get('cell') == 'PSSliderCell':
            assert i and page['items'][i - 1].get('cell') == 'PSStaticTextCell' and page['items'][i - 1].get('label'), (name, row)

print('PASS: per-feature card Root.plist matches exact target groups and slider captions')
