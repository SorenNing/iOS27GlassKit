"""Source and geometry checks for Photos navigation and toolbar pills."""
from pathlib import Path
from math import ceil
nav = (Path(__file__).resolve().parents[1] / 'iOS27Animations/SystemGlass/Navigation.inc').read_text()
assert nav.index('static BOOL gsNavIsMergeableRightStackGS(') < nav.index('static UIView *gsNavMergedOwnerGS(')
assert nav.count('gsNavSupersededGS(btn,bar)') == 3  # prune, live update, transition
assert 'gsUnifyStackSurfaceGS(btn,state)' in nav
assert 'v!=stack && [v isDescendantOfView:stack] && other.pill' in nav
assert 'gsRetireButtonPillGS(other)' in nav and 'if(stack)btn=stack;' in nav
assert 'if(!hasLabel){\n        w=h;' in nav
assert 'if(hasLabel && navRectGS(btnInHost)' in nav
assert 'w=MAX(h,ceil(contentBox.size.width+36.0));' in nav
assert 'frameInHost.size.width+=delta' not in nav
assert nav.index('gsNavUnifySmallButtonFontGS(btn,6,entry)') < nav.index('gsNavContentInHostGS(btn,bar,pillsHost')
assert 'sizeThatFits:CGSizeMake(CGFLOAT_MAX,CGFLOAT_MAX)' in nav
assert 'gsMergePureIconToolbarMiddleGS(tb,pillsHost,state)' in nav
# Test settlement repeatedly (without compounding this pass's translation).
for centre in [17, 19, 23, 27, 34]:
    previous, current = 0, centre
    for _ in range(50):
        base = current - previous
        previous = min(12, max(0, ceil(5 + 22 - base)))
        current = base + previous
        assert current == max(centre, 27)
        assert current - 22 >= 5
print('PASS: navigation ownership, title measurement order, round buttons and shift stability')
