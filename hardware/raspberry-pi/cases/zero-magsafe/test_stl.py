#!/usr/bin/env python3
"""Validate STLs: binary size, triangle count, minimum bounding box (mm);
plus parametric .scad and README keywords. Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell.stl': (80, 90, 23), 'lid.stl': (70, 90, 6), 'assembly.stl': (80, 90, 30), 'exploded.stl': (80, 90, 48)}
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
scad = (base/'planechat_pi_zero_magsafe.scad').read_text()
for k in ['board_w = 30', 'board_l = 65', 'magsafe_ring_d = 56', 'magsafe_ring_id = 46', 'hole_spacing_y = 58', 'antenna_keepout_l', 'usb_pwr_y', 'sd_slot_w', 'vent_slots', 'battery_bay', 'board_shelf_h', 'cell_max_w', 'charger_bay_l', 'switch_slot_w', 'MAGNETIC MOUNT ONLY', 'no wireless charging'] :
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['Pi Zero 2 W', '65 × 30', 'Printing', 'Assembly', 'antenna keep-out', 'micro-USB', 'Untested', 'merged', 'battery/UPS bay', 'slide-switch', 'magnetic mount only', 'no Qi', 'no wireless charging', '## BOM'] :
    assert k in readme, k
print('README OK')
