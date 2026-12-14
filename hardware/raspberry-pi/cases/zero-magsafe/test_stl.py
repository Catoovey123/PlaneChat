#!/usr/bin/env python3
"""Validate STLs: binary size, triangle count, minimum bounding box (mm);
plus parametric .scad and README keywords. Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell.stl': (71.9, 91.9, 23.9), 'lid.stl': (71.9, 91.9, 4.7), 'assembly.stl': (71.9, 91.9, 26.1), 'exploded.stl': (71.9, 91.9, 44.1)}
for name, (mx, my, mz) in expect.items():
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    assert len(d) == 84 + 50*n and n > 20, name
    pts = []
    for i in range(n):
        v = struct.unpack('<12fH', d[84+50*i:84+50*(i+1)])
        pts += [v[3:6], v[6:9], v[9:12]]
    bb = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    assert bb[0] >= mx and bb[1] >= my and bb[2] >= mz, (name, bb)
    print(name, n, 'tris bbox', [round(x, 1) for x in bb], 'OK')
scad = (base/'planechat_pi_zero_magsafe.scad').read_text()
for k in ['switch_slot_l', 'battery_w', 'board_w', 'Simple design' if False else 'switch_slot_l']:
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['Simple design', 'battery', 'USB', 'switch', 'Printing', 'Assembly', 'Untested']:
    assert k in readme, k
print('README OK')
