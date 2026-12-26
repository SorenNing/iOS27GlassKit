#!/usr/bin/env python3
import plistlib
import shutil
from pathlib import Path

root = Path(__file__).resolve().parents[1] / 'iOS27Animations/Prefs/Resources'
D = 'com.ning.ios2627anims'
N = D + '/changed'

def load(name):
    path = root / f'{name}.plist'
    return path, plistlib.loads(path.read_bytes())

def save(path, data):
    content = plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=False)
    if path.read_bytes() != content:
        path.write_bytes(content)

def grp(label=None):
    return {'cell': 'PSGroupCell', **({'label': label} if label else {})}

def sw(label, key, default=False, notify=True):
    d = {'cell': 'PSSwitchCell', 'label': label, 'key': key, 'defaults': D, 'default': default}
    if notify:
        d['PostNotification'] = N
    return d

def mat_app(mk, ak, mdef=0):
    return [
        {'cell': 'PSStaticTextCell', 'label': '玻璃材质'},
        {'cell': 'PSSegmentCell', 'key': mk, 'defaults': D, 'default': mdef,
         'validValues': [0, 1], 'validTitles': ['常规 Regular', '透明 Clear'], 'PostNotification': N},
        {'cell': 'PSStaticTextCell', 'label': '外观模式'},
        {'cell': 'PSSegmentCell', 'key': ak, 'defaults': D, 'default': 0,
         'validValues': [0, 1, 2], 'validTitles': ['自动', '浅色', '深色'], 'PostNotification': N},
    ]

def lnk(label, detail, plist):
    return {'cell': 'PSLinkCell', 'detail': detail, 'isController': True, 'label': label, 'plist': plist}

rp, main = load('Root')
rows = main['items']
main['items'] = [
    grp('液态桌面'), sw('启用液态桌面', 'LiquidDesktopEnabled', False, False),
    *mat_app('LGDesktopMaterialMode', 'LGDesktopAppearanceMode', 1),

    grp('液态底栏'), sw('启用液态底栏', 'TabBarEnabled', False, True),
    *mat_app('LGTabBarMaterialMode', 'LGTabBarAppearanceMode', 0),
    sw('启用独立搜索', 'TabBarStandaloneSearchEnabled', True, True),
    sw('底栏自适应宽度', 'TabBarAdaptiveWidthEnabled', False, True),
    lnk('隐藏底栏冗余按钮', 'CG27PageController', 'TabBarHiddenTabs'),

    grp('3D玻璃'), sw('启用3D玻璃', 'Glass3DEnabled', False, False),
    *mat_app('LGGlass3DMaterialMode', 'LGGlass3DAppearanceMode', 0),
    lnk('3D玻璃设置', 'I27Glass3DPage', 'Glass3D'),

    grp('弹窗玻璃'), sw('启用弹窗玻璃', 'PopupGlassEnabled', False, False),
    *mat_app('LGPopupMaterialMode', 'LGPopupAppearanceMode', 0),
    lnk('弹窗玻璃设置', 'I27PopupGlassPage', 'PopupGlass'),

    grp('玻璃编辑菜单'), sw('启用玻璃编辑菜单', 'GlassEditMenuEnabled', False, False),
    *mat_app('LGEditMenuMaterialMode', 'LGEditMenuAppearanceMode', 0),

    grp('系统全局玻璃'), sw('启用系统全局玻璃', 'SystemGlassEnabled', False, False),
    *mat_app('LGSystemGlassMaterialMode', 'LGSystemGlassAppearanceMode', 0),
    sw('启用顶部渐变模糊', 'LGTopProgressiveBlurEnabled', False, True),
    lnk('系统全局玻璃设置', 'I27SystemGlassPage', 'SystemGlass'),

    grp('通知液态玻璃'), sw('启用通知液态玻璃', 'NotificationGlassEnabled', False, False),
    *mat_app('LGNotificationMaterialMode', 'LGNotificationAppearanceMode', 0),
    lnk('通知液态玻璃设置', 'I27NotificationGlassPage', 'NotificationGlass'),

    grp('液态交互控件'),
    sw('启用液态开关', 'LGSwitchEnabled', False, True),
    sw('启用液态滑块', 'LGSliderEnabled', False, True),
    sw('启用液态分段控件', 'LGSegmentedEnabled', False, True),
    *mat_app('LGMaterialMode', 'LGAppearanceMode', 0),
    sw('指尖跟随光斑', 'LGFingerGlowEnabled', True, True),
    sw('水滴取色镜', 'LGColorLoupeEnabled', True, True),

    grp('动效与手电筒'),
    sw('启用27手电筒', 'Flashlight27Enabled', False, True),
    sw('启用通知横幅动画', 'BannerAnimationEnabled', False, True),
    lnk('通知横幅动画', 'CG27PageController', 'BannerAnimation'),

    grp(),
    next(x for x in rows if x.get('action') == 'resetSettings'),
    next(x for x in rows if x.get('action') == 'respring'),
]
save(rp, main)

for lang in ('en.lproj', 'ru.lproj'):
    shutil.rmtree(root / lang, ignore_errors=True)
for page_path in sorted(root.glob('*.plist')):
    page_data = plistlib.loads(page_path.read_bytes())
    if 'items' not in page_data:
        continue
    titled = []
    for row in page_data['items']:
        if row.get('cell') == 'PSSliderCell':
            if not titled or titled[-1].get('cell') != 'PSStaticTextCell' or not titled[-1].get('label'):
                title = row.get('label')
                if not title:
                    raise ValueError(f"Slider {row.get('key')} has no caption in {page_path.name}")
                titled.append({'cell': 'PSStaticTextCell', 'label': title})
        titled.append(row)
    page_data['items'] = titled
    save(page_path, page_data)
print('per-feature root cards and slider captions merged')
