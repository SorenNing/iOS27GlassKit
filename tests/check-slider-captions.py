#!/usr/bin/env python3
"""Every native slider must have its own visible caption; static resource check."""
from pathlib import Path
import plistlib,re
ROOT=Path(__file__).resolve().parents[1]
RES=ROOT/'iOS27Animations/Prefs/Resources'
# Reborn has no animation sliders; lock the remaining controls by key, not just count.
expected = {
    'BannerAnimation': ['BannerElasticity', 'BannerTransitionScale', 'BannerDwellScale'],
    'Glass3D': ['CornerRadius', 'Transparency'],
    'NotificationGlass': ['MilkyOpacity', 'JellyStrength', 'RefractionStrength', 'BlurStrength', 'RimDarkness'],
    'PopupGlass': ['CornerRadius','RimGlow','RimShade','CardShadow','GlassTransparency'],
}
seen = {}
for path in sorted(RES.glob('*.plist')):
    page=plistlib.loads(path.read_bytes())
    rows=page.get('items',[])
    strings=RES/'zh-Hans.lproj'/(path.stem+'.strings')
    trans=dict(re.findall(r'^"([^"\n]+)"\s*=\s*"([^"\n]*)";',strings.read_text(),re.M)) if strings.exists() else {}
    for index,row in enumerate(rows):
        if row.get('cell')!='PSSliderCell':continue
        assert index>0,(path.name,row.get('key'))
        caption=rows[index-1]
        assert caption.get('cell')=='PSStaticTextCell' and caption.get('label'),(path.name,row.get('key'),'missing caption')
        assert caption['label'] in trans and trans[caption['label']],(path.name,caption['label'],'missing Chinese label')
        assert not {'key','defaults','get','set'} & caption.keys(),'caption must not replace the preference control'
        seen.setdefault(path.stem, []).append(row['key'])
assert seen == expected, (seen, expected)
count = sum(map(len, seen.values()))
print('PASS:',count,'native sliders, each immediately preceded by a visible localized caption; no UIKit claim.')
