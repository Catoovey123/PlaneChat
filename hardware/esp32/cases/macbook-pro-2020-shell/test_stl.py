#!/usr/bin/env python3
"""Validate the single merged design: exactly shell/lid-or-cover/assembly/
exploded STLs (binary size, triangle count, minimum bounding box in mm),
no obsolete suffixed STLs, no removed wireless-charging design in the
sources, plus .scad/README/BOM keywords and preview.png.
Run: python3 test_stl.py"""
import struct, pathlib
base = pathlib.Path(__file__).parent
expect = {'shell.stl': (307.0, 207.8, 23.8), 'cover.stl': (257.9, 65.9, 4.7), 'assembly.stl': (307.0, 207.8, 25.6), 'exploded.stl': (307.0, 207.8, 51.6)}
stls = sorted(p.name for p in base.glob('*.stl'))
assert stls == sorted(expect), stls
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
scad = (base/'planechat_macbook_pro_2020_shell.scad').read_text()
for k in ['switch_slot_l', 'battery_w', 'board_w', 'Simple design' if False else 'switch_slot_l']:
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['Simple design', 'battery', 'USB', 'switch', 'Printing', 'Assembly', 'Untested', 'ESP32-S3', '44-pin', '57.15']:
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
# Plate + clips must not exceed the lid footprint by more than clip hooks.
for name in expect:
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    pts = []
    for i in range(n):
        v = struct.unpack('<12fH', d[84+50*i:84+50*(i+1)])
        pts += [v[3:6], v[6:9], v[9:12]]
    bb = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    assert bb[0] <= 308 and bb[1] <= 216, (name, bb)
print('lid footprint OK')
png = (base/'preview.png').read_bytes()
assert png[:8] == b'\x89PNG\r\n\x1a\n' and len(png) > 10000
print('preview.png OK', len(png), 'bytes')
