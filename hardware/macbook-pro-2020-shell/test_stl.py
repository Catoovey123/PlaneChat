#!/usr/bin/env python3
"""Validate generated STLs + key parameters. Run after generate_stl.py."""
import struct, pathlib
base = pathlib.Path(__file__).parent
# name: (min bbox x, y, z) -- plate 292.1x200.4 (+clips to ~304x212),
# battery housing taller than USB housing
expect = {
    'shell.stl':            (300, 207, 18),
    'cover.stl':            (255, 63, 4),
    'assembly.stl':         (300, 207, 20),
    'exploded.stl':         (300, 207, 46),
    'shell_battery.stl':    (300, 207, 18),
    'cover_battery.stl':    (255, 63, 4),
    'assembly_battery.stl': (300, 207, 20),
    'shell_usb.stl':        (300, 207, 15),
    'cover_usb.stl':        (255, 63, 4),
    'assembly_usb.stl':     (300, 207, 17),
}
for name, (mx, my, mz) in expect.items():
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    assert len(d) == 84 + 50*n and n > 500, name
    pts = []
    for i in range(n):
        v = struct.unpack('<12fH', d[84+50*i:84+50*(i+1)])
        pts += [v[3:6], v[6:9], v[9:12]]
    bb = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    assert bb[0] >= mx and bb[1] >= my and bb[2] >= mz, (name, bb)
    # must not exceed the lid footprint by more than clip hooks (~1.5mm/side)
    assert bb[0] <= 308 and bb[1] <= 216, (name, bb)
    print(name, n, 'tris bbox', [round(x, 1) for x in bb], 'OK')
# battery housing must be taller than USB housing
def zspan(name):
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    zs = [struct.unpack('<12fH', d[84+50*i:84+50*(i+1)])[k]
          for i in range(n) for k in (5, 8, 11)]
    return max(zs) - min(zs)
assert zspan('assembly_battery.stl') > zspan('assembly_usb.stl') + 2
print('battery taller than usb OK')
scad = (base/'planechat_macbook_pro_2020_shell.scad').read_text()
for k in ['lid_w = 304.1', 'lid_d = 212.4', 'A2338', 'A2251', 'A2289',
          'logo_window', 'keepout_d', 'use_clips', 'use_tape_pads',
          'variant = "battery"', 'board_w = 28', 'battery_w = 92',
          'usb_w', 'MEASURE FIRST']:
    assert k in scad, k
print('scad params OK')
readme = (base/'README.md').read_text()
for k in ['304.1', '212.4', 'measure', 'hinge', 'airline', 'heat',
          'tape', 'keep-out', 'USB-C', 'LiPo']:
    assert k.lower() in readme.lower(), k
print('README OK')
assert (base/'preview.png').stat().st_size > 10000
print('preview.png OK')
