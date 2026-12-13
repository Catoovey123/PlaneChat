#!/usr/bin/env python3
"""Validate STLs: binary size, triangle count, minimum bounding box (mm);
plus parametric .scad and README keywords. Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell_usb.stl': (50, 70, 12), 'lid_usb.stl': (42, 70, 6), 'assembly_usb.stl': (50, 70, 18), 'exploded.stl': (50, 70, 34), 'shell_battery.stl': (50, 70, 19), 'lid_battery.stl': (42, 70, 6), 'assembly_battery.stl': (50, 70, 25)}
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
scad = (base/'planechat_esp32_plain.scad').read_text()
for k in ['board_w = 28', 'board_l = 55', 'variant', 'battery_w = 34', 'antenna_keepout_l', 'usb_w', 'vent_slots', 'lanyard', 'switch_slot_l']:
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['USB variant', 'Battery variant', 'Printing', 'Assembly', 'antenna keep-out', 'TP4056', 'Untested']:
    assert k in readme, k
print('README OK')
