"""Numerical geometry checks, NOT measurements of UIKit or device memory."""
from math import ceil, erfc, exp, floor, pi, sqrt
from functools import lru_cache
from pathlib import Path
from random import Random

source = (Path(__file__).resolve().parents[1] / 'src/L3GlassPlatterView.swift').read_text()
for expr in ('2 * cap + 4', 'max(cornerRadius * scale, 56)', '8 * sigma',
             'margin + corner + abs(offset)', 'tile.trimY', 'tile.trimX',
             'let sigma: CGFloat = 2.8', 'let offset: CGFloat = 8.03', 'opacity: 0.012'):
    assert expr in source, expr

# Caps include every nonzero straight-edge alpha, both light and dark.
assert 255 * .021 * exp(-(56/35)**2) < 1
assert 255 * .016 * exp(-((56-33)/18)**2) < 1


def dim(x):
    return floor(x + .5)


def project(x, n, cap):
    if n <= 2 * cap + 4 or x < cap:
        return x
    if x >= n - cap:
        return x - (n - (2 * cap + 4))
    return cap + 1


def rim(x, y, width, height, radius, px, py):
    # Return the inputs shared by the two lighting profiles. At a depth
    # beyond the last visible byte, orientation no longer affects the result.
    dx = x + .5 - px - width / 2
    dy = y + .5 - py - height / 2
    qx = abs(dx) - (width / 2 - radius)
    qy = abs(dy) - (height / 2 - radius)
    if min(qx, qy) > 0:
        return (qx, qy, dy < 0)
    d = max(qx, qy) - radius
    if d < -56:
        return None
    return (d, 0 if qx > qy else (1 if dy > 0 else -1))


@lru_cache(maxsize=256)
def scan(width, height, radius, x):
    rows = []
    for i in range(dim(height)):
        y = max(0, abs(i + .5 - height/2) - (height/2 - radius))
        half = sqrt(max(0, radius*radius-y*y))
        left, right = 34 + radius - half, 34 + width - radius + half
        rows.append(.5 * (erfc((x + .5 - right)/(5.6*sqrt(2))) -
                           erfc((x + .5 - left)/(5.6*sqrt(2)))))
    return rows


def alpha(width, height, radius, x, y, compact):
    top, sd = (17 + 8.03)*2, 5.6
    rows = scan(width, height, radius, x)
    lo, hi = 0, len(rows)
    if compact:
        lo = max(0, y - ceil(top + 8*sd))
        hi = min(hi, y - floor(top - 8*sd) + 1)
    result = sum(rows[i] * exp(-.5*((y-i-top)/sd)**2) for i in range(lo, hi))
    return dim(result * (255*.012) / (sd * sqrt(2*pi)))


def samples(n, cap):
    return sorted({x for x in (0, 33, 40, 49, 55, cap-1, cap, n//2,
                                n-cap-1, n-cap, n-36, n-20, n-1) if 0 <= x < n})


def check():
    rng = Random(16)
    edges = shadows = 0
    for w, h in [(88, 12), (250, 41 + 2/3), (250, 125 + 2/3), (320, 540), (430, 932)]:
        for requested in (0, 20, 44):
            r = min(requested, w/2, h/2)
            for scale in (2, 3):
                cap = ceil(max(r * scale, 56) + scale) + 3
                px, py = scale+.25, scale+.75
                W, H = ceil(w*scale+px+scale), ceil(h*scale+py+scale)
                for _ in range(512):
                    x, y = rng.randrange(W), rng.randrange(H)
                    a, b = project(x, W, cap), project(y, H, cap)
                    a += W - 2*cap - 4 if a >= cap+2 and W > 2*cap+4 else 0
                    b += H - 2*cap - 4 if b >= cap+2 and H > 2*cap+4 else 0
                    geom = (w*scale, h*scale, r*scale, px, py)
                    assert rim(x, y, *geom) == rim(a, b, *geom)
                    edges += 1
            cap = ceil((17+r+8.03+8*2.8)*2)+2
            W, H = dim(2*w)+68, dim(2*h)+68
            tw, th = min(W, 2*cap+4), min(H, 2*cap+4)
            for x in samples(W, cap):
                for y in samples(H, cap):
                    full = alpha(2*w, 2*h, 2*r, x, y, False)
                    tiled = alpha(2*w-(W-tw), 2*h-(H-th), 2*r,
                                  project(x,W,cap), project(y,H,cap), True)
                    assert full == tiled, (w,h,r,x,y,full,tiled)
                    shadows += 1
            scan.cache_clear()
    print(f'PASS: {edges} rim geometry samples, {shadows} quantized shadow samples')
    # The supplied 250 x 125 2/3 pt menu, aligned at 3x, 20pt radius.
    # Two RGBA edge planes and one RGBA shadow plane. No scratch or GPU estimates.
    old = 8*756*383 + 4*568*319
    new = 8*136*136 + 4*278*278
    print(f'Model: 3 raw planes {old} -> {new} bytes ({100*(1-new/old):.1f}% smaller)')


if __name__ == '__main__':
    check()
