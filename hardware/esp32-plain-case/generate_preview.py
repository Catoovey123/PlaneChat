#!/usr/bin/env python3
"""Render preview.png from the assembly/exploded STLs."""
import struct, pathlib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d.art3d import Poly3DCollection
base = pathlib.Path(__file__).parent
PANELS = [('assembly_usb.stl', 'USB'), ('assembly_battery.stl', 'Battery'), ('exploded.stl', 'Exploded (USB)')]
LIM = ((-26, 34), (-40, 40), (-2, 40))  # (xlim, ylim, zlim)
def load(name):
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    return [[struct.unpack('<3f', d[84+50*i+12+12*k:84+50*i+24+12*k]) for k in range(3)]
            for i in range(n)]
fig = plt.figure(figsize=(4*len(PANELS), 4))
for j, (name, title) in enumerate(PANELS):
    ax = fig.add_subplot(1, len(PANELS), j+1, projection='3d')
    ax.add_collection3d(Poly3DCollection(load(name), alpha=1,
                                         facecolor='#3a7bd5', edgecolor='none'))
    ax.set_xlim(*LIM[0]); ax.set_ylim(*LIM[1]); ax.set_zlim(*LIM[2])
    ax.set_box_aspect(tuple(b-a for a, b in LIM))
    ax.view_init(28, -55); ax.set_title(title); ax.axis('off')
fig.tight_layout(); fig.savefig(base/'preview.png', dpi=130)
print('preview.png written')
