#!/usr/bin/env python3
"""Render preview.png: three case variants (base / MagSafe-powered / battery)."""
import struct, pathlib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d.art3d import Poly3DCollection
base = pathlib.Path(__file__).parent
def load(name):
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    return [ [struct.unpack('<3f', d[84+50*i+12+12*k:84+50*i+24+12*k]) for k in range(3)]
             for i in range(n) ]
fig = plt.figure(figsize=(12,4))
for j,(name,title) in enumerate([('assembly.stl','Base USB'),
        ('assembly_magsafe_power.stl','MagSafe-powered'),
        ('assembly_battery.stl','Battery')]):
    ax = fig.add_subplot(1,3,j+1,projection='3d')
    tris = load(name)
    ax.add_collection3d(Poly3DCollection(tris, alpha=1, facecolor='#3a7bd5', edgecolor='none'))
    ax.set_xlim(-45,50); ax.set_ylim(-55,55); ax.set_zlim(-5,30)
    ax.set_box_aspect((95,110,35)); ax.view_init(28,-55); ax.set_title(title); ax.axis('off')
fig.tight_layout(); fig.savefig(base/'preview.png', dpi=130)
print('preview.png written')
