#!/usr/bin/env python3
"""Render preview.png: battery + USB-C assemblies, plus annotated top view."""
import struct, pathlib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Circle
from mpl_toolkits.mplot3d.art3d import Poly3DCollection
base = pathlib.Path(__file__).parent

def load(name):
    d = (base/name).read_bytes(); n = struct.unpack('<I', d[80:84])[0]
    return [[struct.unpack('<3f', d[84+50*i+12+12*k:84+50*i+24+12*k])
             for k in range(3)] for i in range(n)]

fig = plt.figure(figsize=(13, 4.6))
for j, (variant, title) in enumerate([('battery', 'Battery version'),
                                      ('usb', 'USB-C powered version')]):
    ax = fig.add_subplot(1, 3, j+1, projection='3d')
    ax.add_collection3d(Poly3DCollection(load(f'shell_{variant}.stl'), alpha=1,
                                         facecolor='#3a7bd5', edgecolor='none'))
    ax.add_collection3d(Poly3DCollection(load(f'cover_{variant}.stl'), alpha=1,
                                         facecolor='#e08a3c', edgecolor='none'))
    ax.set_xlim(-160, 160); ax.set_ylim(-115, 115); ax.set_zlim(-8, 26)
    ax.set_box_aspect((320, 230, 110)); ax.view_init(38, 125)
    ax.set_title(title); ax.axis('off')

ax = fig.add_subplot(1, 3, 3)  # annotated top view (lid back, hinge at bottom)
ax.add_patch(Rectangle((-152.05, -106.2), 304.1, 212.4, fill=False,
                       ec='0.4', ls='--', label='lid 304.1x212.4'))
ax.add_patch(Rectangle((-146.05, -100.2), 292.1, 200.4, fc='#dbe9f7', ec='#3a7bd5'))
ax.add_patch(Rectangle((-146, 70.2), 292, 30, fc='#f7e3db', ec='#d57a3a'))
ax.text(0, 85, 'antenna keep-out\n(plastic only)', ha='center', va='center', fontsize=8)
ax.add_patch(Circle((0, 0), 27, fc='white', ec='#3a7bd5'))
ax.text(0, 0, 'logo\nwindow', ha='center', va='center', fontsize=8)
ax.add_patch(Rectangle((-128, -90), 256, 64, fc='#bcd4f2', ec='#24507f'))
ax.add_patch(Rectangle((-111, -86), 28, 55, fc='#7fb069', ec='k', lw=0.6))
ax.text(-97, -58, 'ESP32\nantenna up', ha='center', va='center', fontsize=7)
ax.add_patch(Rectangle((-64, -82), 92, 50, fc='#f2c14e', ec='k', lw=0.6))
ax.text(-18, -57, 'LiPo bay\n(battery ver.)', ha='center', va='center', fontsize=7)
ax.add_patch(Rectangle((44, -86), 52, 30, fc='#c39bd3', ec='k', lw=0.6))
ax.text(70, -71, 'charger', ha='center', va='center', fontsize=7)
ax.annotate('USB-C cutouts\n(hinge-side wall)', xy=(-97, -90), xytext=(-150, -132),
            fontsize=8, arrowprops=dict(arrowstyle='->', lw=0.8))
ax.text(45, -112, 'hinge edge — no clips here', ha='center', fontsize=8, color='0.3')
for cx in (-95, 0, 95):
    ax.add_patch(Rectangle((cx-11, 98), 22, 8, fc='#888', ec='k', lw=0.4))
ax.text(120, 103, 'clips', fontsize=8)
ax.set_xlim(-165, 165); ax.set_ylim(-140, 120); ax.set_aspect('equal')
ax.set_title('Top view / layout'); ax.axis('off')
fig.tight_layout(); fig.savefig(base/'preview.png', dpi=130)
print('preview.png written')
