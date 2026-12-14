#!/usr/bin/env python3
"""Validate STLs: binary size, triangle count, minimum bounding box (mm);
plus parametric .scad and README keywords. Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell.stl': (102, 72, 42), 'lid.stl': (102, 72, 7), 'assembly.stl': (102, 72, 47), 'exploded.stl': (102, 72, 69)}
for name, (mx, my, mz) in expect.items():
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    assert len(d) == 84 + 50*n and n > 500, name
    pts = []
    for i in range(n):
        v = struct.unpack('<12fH', d[84+50*i:84+50*(i+1)])
        pts += [v[3:6], v[6:9], v[9:12]]
    bb = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    assert bb[0] >= mx and bb[1] >= my and bb[2] >= mz, (name, bb)
    print(name, n, 'tris bbox', [round(x, 1) for x in bb], 'OK')
scad = (base/'planechat_pi_pc.scad').read_text()
for k in ['board_w = 85', 'board_l = 56', 'hole_spacing_x = 58', 'fan_size = 40', 'fan_hole_spacing = 32', 'usb_eth_w', 'vent_band_h', 'feet', 'antenna_keepout_l', 'battery_bay', 'board_shelf_h', 'cell_max_w', 'charger_bay_l', 'switch_slot_w', 'battery_band_h'] :
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['Pi 4', 'Pi 5', '85 × 56', 'fan', 'Printing', 'Assembly', 'antenna keep-out', 'Untested', 'merged', 'battery/UPS bay', 'slide-switch', 'USB-C mains', '## BOM'] :
    assert k in readme, k
print('README OK')
