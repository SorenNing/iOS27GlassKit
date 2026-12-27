"""Static contracts and screen-edge geometry for native context menu glass."""
from math import ceil
from pathlib import Path

app = Path(__file__).resolve().parents[1] / 'iOS27Animations'
menu = app / 'GlassExtras/Integrated/Liquid3D'
platter = (menu / 'L3GlassPlatterView.swift').read_text()
rows = (menu / 'L3Menu.mm').read_text()
surface = (app / 'LiquidGlassCore/LGGlassSurface.swift').read_text()
animator = (app / 'LiquidGlassCore/LGControlsHooks.swift').read_text()
assert 'surface.featureModule = .glass3D' in platter and 'surface.frame = bounds' in platter
assert 'host.isDescendant(of: container)' in animator
assert 'host.superview === container' not in animator
assert 'surface.mergeShapes.append((drop, face.corner * min(sx, sy)))' in animator
assert 'Align(s.changes,list,Radius(b),NO)' in rows and 'CGRectGetMinX(b)+16' in rows
assert 'pad = LGBackboardUIBridge.outsetFor(' in surface
assert 'shape.frame.insetBy(dx: -pad, dy: -pad)' in surface
assert 'ignoresScreenClip: featureModule == .glass3D' in surface
assert '"ignoresScreenClip", "setIgnoresScreenClip:", NSNumber(value: ignoresScreenClip)' in surface


def outset(side, regular):
    t = max(0, min(1, (side - 64) / 96))
    return ceil((4 + 20 * t) * 1.7 + 8) if regular else 15


def solve(total, regular):
    # LNUIGlassSolveInsetFromTotal: only the delivered texture size is available.
    if not regular or total <= 94:
        return 15
    if total >= 258:
        return 49
    lo, hi = 64, 160
    for _ in range(12):
        mid = (lo + hi) / 2
        if mid + 2 * outset(mid, True) < total:
            lo = mid
        else:
            hi = mid
    return outset((lo + hi) / 2, True)


def edges(start, length, limit, other, regular, clipped):
    pad = outset(min(length, other), regular)
    lo, hi = start - pad, start + length + pad
    if clipped:
        lo, hi = max(0, lo), min(limit, hi)
    inset = solve(min(hi - lo, other + 2 * pad), regular)
    return lo + inset, hi - inset


# 248 x 125 pt, 10 pt from screen left, 16 pt leading icon inset, @3x.
assert outset(125, True) == 37
assert edges(10, 248, 390, 125, True, True)[0] * 3 == 111 > (10 + 16) * 3
assert edges(10, 248, 390, 125, True, False) == (10, 258)
for regular in (False, True):
    for side in (44, 64, 125, 160, 240):
        for limit, length, other in ((390, 248, side), (844, side, 248)):
            for start in (0, 10, 60, limit - length - 10, limit - length):
                assert edges(start, length, limit, other, regular, False) == (start, start + length)
print('PASS: native 3D menu screen-edge bounds and 16 pt icon inset')
