#!/usr/bin/env python3
import plistlib
import shutil
from pathlib import Path

root = Path(__file__).resolve().parents[1] / 'iOS27Animations/Prefs/Resources'
def load(name):
    path = root / f'{name}.plist'
    return path, plistlib.loads(path.read_bytes())
def save(path, data):
    content = plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=False)
    if path.read_bytes() != content:
        path.write_bytes(content)

rp, main = load('Root')
rows = main['items']
desktop_toggle = {'cell':'PSSwitchCell','label':'启用液态桌面','key':'LiquidDesktopEnabled',
                  'defaults':'com.ning.ios2627anims','default':False}
tabbar_toggle = {'cell':'PSSwitchCell','label':'启用液态底栏','key':'TabBarEnabled',
                 'defaults':'com.ning.ios2627anims','default':False,
                 'PostNotification':'com.ning.ios2627anims/changed'}
tabbar_search_toggle = {'cell':'PSSwitchCell','label':'启用独立搜索','key':'TabBarStandaloneSearchEnabled',
                        'defaults':'com.ning.ios2627anims','default':False,
                        'PostNotification':'com.ning.ios2627anims/changed'}
tabbar_adaptive_toggle = {'cell':'PSSwitchCell','label':'底栏自适应宽度','key':'TabBarAdaptiveWidthEnabled',
                          'defaults':'com.ning.ios2627anims','default':False,
                          'PostNotification':'com.ning.ios2627anims/changed'}
tabbar_hidden_link = {'cell':'PSLinkCell','detail':'CG27PageController','isController':True,
                     'label':'隐藏底栏冗余按钮','plist':'TabBarHiddenTabs'}
flashlight_toggle = {'cell':'PSSwitchCell','label':'启用27手电筒','key':'Flashlight27Enabled',
                     'defaults':'com.ning.ios2627anims','default':False,
                     'PostNotification':'com.ning.ios2627anims/changed'}
glass_edit_menu_toggle = {'cell':'PSSwitchCell','label':'启用玻璃编辑菜单','key':'GlassEditMenuEnabled',
                          'defaults':'com.ning.ios2627anims','default':False}
system_glass_toggle = {'cell':'PSSwitchCell','label':'启用系统全局玻璃','key':'SystemGlassEnabled',
                       'defaults':'com.ning.ios2627anims','default':False}
system_glass_link = {'cell':'PSLinkCell','detail':'I27SystemGlassPage','isController':True,
                     'label':'系统全局玻璃设置','plist':'SystemGlass'}
banner_toggle = {'cell':'PSSwitchCell','label':'启用通知横幅动画','key':'BannerAnimationEnabled',
                 'defaults':'com.ning.ios2627anims','default':False,
                 'PostNotification':'com.ning.ios2627anims/changed'}
banner_link = {'cell':'PSLinkCell','detail':'CG27PageController','isController':True,
               'label':'通知横幅动画','plist':'BannerAnimation'}
notif_glass_toggle = {'cell':'PSSwitchCell','label':'启用通知液态玻璃','key':'NotificationGlassEnabled',
                      'defaults':'com.ning.ios2627anims','default':False}
notif_glass_link = {'cell':'PSLinkCell','detail':'I27NotificationGlassPage','isController':True,
                    'label':'通知液态玻璃设置','plist':'NotificationGlass'}
lg_material_title = {'cell':'PSStaticTextCell','label':'玻璃材质'}
lg_material_seg = {'cell':'PSSegmentCell','key':'LGMaterialMode','defaults':'com.ning.ios2627anims','default':0,
                   'validValues':[0, 1],'validTitles':['常规 Regular', '透明 Clear'],
                   'PostNotification':'com.ning.ios2627anims/changed'}
lg_appearance_title = {'cell':'PSStaticTextCell','label':'外观模式'}
lg_appearance_seg = {'cell':'PSSegmentCell','key':'LGAppearanceMode','defaults':'com.ning.ios2627anims','default':0,
                     'validValues':[0, 1, 2],'validTitles':['自动', '浅色', '深色'],
                     'PostNotification':'com.ning.ios2627anims/changed'}
lg_finger_glow = {'cell':'PSSwitchCell','label':'指尖跟随光斑','key':'LGFingerGlowEnabled',
                  'defaults':'com.ning.ios2627anims','default':True,
                  'PostNotification':'com.ning.ios2627anims/changed'}
lg_switch_toggle = {'cell':'PSSwitchCell','label':'启用液态开关','key':'LGSwitchEnabled',
                    'defaults':'com.ning.ios2627anims','default':False,
                    'PostNotification':'com.ning.ios2627anims/changed'}
lg_slider_toggle = {'cell':'PSSwitchCell','label':'启用液态滑块','key':'LGSliderEnabled',
                    'defaults':'com.ning.ios2627anims','default':False,
                    'PostNotification':'com.ning.ios2627anims/changed'}
lg_segmented_toggle = {'cell':'PSSwitchCell','label':'启用液态分段控件','key':'LGSegmentedEnabled',
                       'defaults':'com.ning.ios2627anims','default':False,
                       'PostNotification':'com.ning.ios2627anims/changed'}
main['items'] = [
    {'cell':'PSGroupCell'},
    desktop_toggle, tabbar_toggle, tabbar_search_toggle, tabbar_adaptive_toggle, tabbar_hidden_link,
    {'cell':'PSGroupCell'},
    flashlight_toggle,
    {'cell': 'PSSwitchCell', 'label': '启用3D玻璃', 'key': 'Glass3DEnabled', 'defaults': 'com.ning.ios2627anims', 'default': False},
    {'cell': 'PSLinkCell', 'detail': 'I27Glass3DPage', 'isController': True, 'label': '3D玻璃设置', 'plist': 'Glass3D'},
    {'cell': 'PSSwitchCell', 'label': '启用弹窗玻璃', 'key': 'PopupGlassEnabled', 'defaults': 'com.ning.ios2627anims', 'default': False},
    {'cell': 'PSLinkCell', 'detail': 'I27PopupGlassPage', 'isController': True, 'label': '弹窗玻璃设置', 'plist': 'PopupGlass'},
    glass_edit_menu_toggle, system_glass_toggle, system_glass_link, banner_toggle, banner_link, notif_glass_toggle, notif_glass_link,
    {'cell':'PSGroupCell','label':'液态玻璃光学引擎与控件'},
    lg_material_title, lg_material_seg, lg_appearance_title, lg_appearance_seg,
    lg_finger_glow, lg_switch_toggle, lg_slider_toggle, lg_segmented_toggle,
    {'cell':'PSGroupCell'},
    next(x for x in rows if x.get('action') == 'resetSettings'),
    next(x for x in rows if x.get('action') == 'respring'),
]
save(rp, main)

for lang in ('en.lproj','ru.lproj'):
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
                titled.append({'cell':'PSStaticTextCell', 'label':title})
        titled.append(row)
    page_data['items'] = titled
    save(page_path, page_data)
print('slimmed root cards and slider captions merged')
