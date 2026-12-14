#!/usr/bin/env python3
"""Validate the single merged design: exactly shell/lid-or-cover/assembly/
exploded STLs (binary size, triangle count, minimum bounding box in mm),
no obsolete suffixed STLs, no removed wireless-charging design in the
sources, plus .scad/README/BOM keywords and preview.png.
Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell.stl': (80, 90, 20), 'lid.stl': (70, 90, 8), 'assembly.stl': (80, 90, 27), 'exploded.stl': (80, 90, 45)}
stls = sorted(p.name for p in base.glob('*.stl'))
assert stls == sorted(expect), stls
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
scad = (base/'planechat_magsafe_esp32.scad').read_text()
for k in ['magsafe_ring_d = 56', 'magsafe_ring_id = 46', 'board_w = 28', 'board_l = 55', 'cavity_depth = 17.5', 'battery_w = 30', 'charger_bay_w', 'switch_slot_l', 'glue_channels', 'retention_lips', 'align_slot_l', 'antenna_bump', 'lanyard']:
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['BOM', 'USB-C', 'battery bay', 'charger bay', 'switch slot', 'TP4056', 'LiPo', 'attachment only', 'Printing', 'Assembly', 'Untested']:
    assert k.lower() in readme.lower(), k
print('README/BOM OK')
# Removed design must stay removed from every text source in this folder.
forbidden = ['q' + 'i ', 'co' + 'il', 'wireless ' + 'receiver', 'magsafe' + '_power',
             '_us' + 'b.stl', '_batt' + 'ery.stl', 'var' + 'iant']
for p in list(base.glob('*.py')) + list(base.glob('*.scad')) + list(base.glob('*.md')):
    text = p.read_text().lower()
    for k in forbidden:
        assert k not in text, (p.name, k)
print('removed-design check OK')
png = (base/'preview.png').read_bytes()
assert png[:8] == b'\x89PNG\r\n\x1a\n' and len(png) > 10000
print('preview.png OK', len(png), 'bytes')
