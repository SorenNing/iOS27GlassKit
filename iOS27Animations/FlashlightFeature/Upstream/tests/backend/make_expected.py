#!/usr/bin/env python3
"""Independent Python IEEE-binary32 fixture; no target binaries/devices loaded.
Ning. Avoid using the implementation's C arithmetic to derive expected P.
"""
import struct
import sys

def f32(x):
    return struct.unpack('<f', struct.pack('<f', x))[0]

def p(low):
    return int(min(f32(f32(low / 1_000_000.0) * 100.0), 100.0))

thresholds = [0]
for percent in range(1, 101):
    left, right = 0, 1_000_000
    while left < right:
        middle = (left + right) // 2
        if p(middle) >= percent:
            right = middle
        else:
            left = middle + 1
    assert p(left) == percent and p(left - 1) == percent - 1
    thresholds.append(left)
with open(sys.argv[1], 'w') as out:
    out.write('/* Generated independently by Python struct.pack binary32. */\n')
    out.write('static const unsigned expected_thresholds[101] = {\n')
    out.write(','.join(map(str, thresholds)))
    out.write('\n};\n')
print('Independent binary32 boundary fixtures: 101 thresholds')
