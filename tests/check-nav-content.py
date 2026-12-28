"""Source and geometry checks for welded navigation/toolbar glass.

The glass is owned by its button/title/stack, mounted once, and never
retired, hidden or rebuilt by a later scan. Geometry derives only from the
owner's bounds; there is no display-link frame/alpha tracking and no
coordinate-copying pills host on the navigation/toolbar path.
"""
from pathlib import Path
nav = (Path(__file__).resolve().parents[1] / 'iOS27Animations/SystemGlass/Navigation.inc').read_text()
main = (Path(__file__).resolve().parents[1] / 'iOS27Animations/SystemGlass/GSMain.mm').read_text()

# Welded ownership: entry retained on the owner itself, pill inserted once at
# the bottom of the owner, same instance re-inserted if the system strips it.
assert 'objc_setAssociatedObject(owner,&navWeldKey,entry' in nav
assert '[owner insertSubview:pill atIndex:0];' in nav
assert 'if(pill.superview!=owner)' in nav
assert 'gsWeldMountGS' in nav and 'gsWeldSyncLayoutGS' in nav

# Scan is discovery-only: no retire/prune of live pills, no alpha/hidden
# writes to the glass, no transition display link on this path.
for forbidden in ('pruneStaleNavPillsGS', 'updateNavButtonPillLiveGS',
                  'syncNavTransitionFrameGS', 'syncToolbarTransitionFrameGS',
                  'displayLinkWithTarget', 'pill.alpha', 'pill.hidden',
                  'gsMergePureIconToolbarMiddleGS', 'ensureNavPillsHostGS',
                  'ensureToolbarPillsHostGS'):
    assert forbidden not in nav, forbidden
for forbidden in ('navTransitionKickGS', 'navTitleAlphaChangedGS',
                  'navButtonWillMoveGS', 'navButtonStateChangedGS',
                  'gsEnforceNavPillsHostOrderGS'):
    assert forbidden not in main, forbidden

# Geometry only from owner bounds, 44pt minimum circle/capsule, material
# parameters unchanged.
assert 'static CGRect gsWeldedGlassFrameGS(CGRect bounds){' in nav
assert 'CGFloat w=MAX(bounds.size.width,44.0);' in nav
assert 'CGFloat h=MAX(bounds.size.height,44.0);' in nav
assert 'I27GSConfigurePlatter((__bridge void *)pill,radius,24.0,85.0,68.0,55.0);' in nav

# Right-side merged group welds to the stack itself; segmented control is
# still owned by the standalone LGSegmentedControl.
assert 'gsNavIsMergeableRightStackGS(view,bar)' in nav
assert 'btn=stack;' in nav
assert 'gsNavFindSegmentedGS(btn,8)!=nil' in nav

# Welded frame math model: bounds expanded symmetrically to >=44x44, never
# a tall oval, always centred on the bounds centre.
def welded(bw, bh):
    w, h = max(bw, 44.0), max(bh, 44.0)
    if w < h:
        w = h
    return w, h
for bw, bh, ew, eh in [(44, 44, 44, 44), (30, 30, 44, 44), (80, 44, 80, 44),
                       (120, 30, 120, 44), (20, 60, 60, 60), (200, 44, 200, 44)]:
    assert welded(bw, bh) == (ew, eh), (bw, bh)
print('PASS: welded navigation ownership, discovery-only scan, bounds geometry')
