#!/usr/bin/env python3
"""SIMPLE DESIGN: plain case, battery bay, board bay, USB power/charging hole(s) + minimal battery switch slot only. No vents/lanyard/antenna bump/LED/reset/extra indents. MagSafe ring pocket only on MagSafe versions.
Generate the single PlaneChat magnetic-ring ESP32 case STL set
(no OpenSCAD needed). Mirrors planechat_magsafe_esp32.scad. Units: mm.
One merged design: magnetic ring pocket for attachment only (no wireless
charging), USB-C power/charging cutouts for the ESP32 and the charger
board, LiPo battery bay, charger bay and switch slot. Meshes are
overlapping closed solids; most slicers union them automatically.
"""
import math, struct, pathlib
OUT = pathlib.Path(__file__).parent
W, L, R, WALL, FLOOR, CAV = 76.0, 98.0, 12.0, 2.4, 2.0, 19.5
# Board: ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15x27.94mm,
# pin rows 53.34mm long, 25.40mm between rows, dual USB-C side by side at
# short end (centres x=+-6.7), soldered headers protrude ~8.5mm below PCB.
BOARD_W, BOARD_L, PIN_ROW_L, PIN_SPACING = 27.94, 57.15, 53.34, 25.40
USB_CENTRES = (-6.7, 6.7)  # dual USB-C at -Y short end
HEADER_CLEAR = 9.5  # clearance under PCB for header plastic + pins
BATTERY_W, BATTERY_L, BATTERY_T = 30.0, 62.0, 8.0   # max LiPo cell, measure yours
CHARGER_W, CHARGER_L = 18.0, 24.0                   # TP4056 / IP5306 class board
SWITCH_SLOT_L = 14.0                                # slide-switch slot, right wall
LID_T = 2.2

def rrect(w, l, r, seg=10, cy=0.0, nx=38, ny=22):
    """Rounded-rect perimeter, CCW, straight edges subdivided (fixed nx/ny
    so outer/inner rings pair up and port gaps actually cut the wall)."""
    arcs = []
    for cx, cy0, a0 in [(w/2-r, l/2-r, 0), (-w/2+r, l/2-r, 90),
                        (-w/2+r, -l/2+r, 180), (w/2-r, -l/2+r, 270)]:
        arcs.append([(cx + r*math.cos(math.radians(a0 + 90*i/seg)),
                      cy + cy0 + r*math.sin(math.radians(a0 + 90*i/seg)))
                     for i in range(seg + 1)])
    pts = []
    for i, arc in enumerate(arcs):
        pts.extend(arc)
        nxt = arcs[(i + 1) % 4][0]
        n = nx if i % 2 == 0 else ny
        for k in range(1, n):
            tt = k / n
            pts.append((arc[-1][0] + (nxt[0]-arc[-1][0])*tt,
                        arc[-1][1] + (nxt[1]-arc[-1][1])*tt))
    return pts

class Mesh:
    def __init__(self): self.tris = []
    def tri(self, a, b, c): self.tris.append((a, b, c))
    def quad(self, a, b, c, d): self.tri(a, b, c); self.tri(a, c, d)
    def prism(self, pts, z0, z1):
        n = len(pts); c0 = (sum(p[0] for p in pts)/n, sum(p[1] for p in pts)/n)
        for i in range(n):
            a, b = pts[i], pts[(i+1) % n]
            self.quad((a[0],a[1],z0),(b[0],b[1],z0),(b[0],b[1],z1),(a[0],a[1],z1))
            self.tri((c0[0],c0[1],z0),(b[0],b[1],z0),(a[0],a[1],z0))
            self.tri((c0[0],c0[1],z1),(a[0],a[1],z1),(b[0],b[1],z1))
    def ring_wall(self, outer, inner, z0, z1, gaps=()):
        """Perimeter wall; gaps are predicates on a segment midpoint (x, y)
        for the USB-C and switch-slot cutouts."""
        n = len(outer); skipped=[]
        for i in range(n):
            j = (i+1) % n
            mx, my = (outer[i][0]+outer[j][0])/2, (outer[i][1]+outer[j][1])/2
            if any(g(mx, my) for g in gaps):
                skipped.append(i); continue
            o0,o1,i0,i1 = outer[i],outer[j],inner[i],inner[j]
            self.quad((o0[0],o0[1],z0),(o1[0],o1[1],z0),(o1[0],o1[1],z1),(o0[0],o0[1],z1))
            self.quad((i1[0],i1[1],z0),(i0[0],i0[1],z0),(i0[0],i0[1],z1),(i1[0],i1[1],z1))
            self.quad((o0[0],o0[1],z1),(o1[0],o1[1],z1),(i1[0],i1[1],z1),(i0[0],i0[1],z1))
            self.quad((o1[0],o1[1],z0),(o0[0],o0[1],z0),(i0[0],i0[1],z0),(i1[0],i1[1],z0))
        for i in skipped:  # cap gap ends
            for j in (i, (i+1) % n):
                if (j-1) % n not in skipped or j not in skipped:
                    o,inn=outer[j],inner[j]
                    self.quad((o[0],o[1],z0),(inn[0],inn[1],z0),(inn[0],inn[1],z1),(o[0],o[1],z1))
    def box(self, x, y, z, dx, dy, dz):
        p = [(x,y),(x+dx,y),(x+dx,y+dy),(x,y+dy)]
        self.prism(p, z, z+dz)
    def annulus(self, cx, cy, r_out, r_in, z0, z1, seg=72):
        o = [(cx+r_out*math.cos(2*math.pi*i/seg), cy+r_out*math.sin(2*math.pi*i/seg)) for i in range(seg)]
        i_ = [(cx+r_in*math.cos(2*math.pi*i/seg), cy+r_in*math.sin(2*math.pi*i/seg)) for i in range(seg)]
        self.ring_wall(o, i_, z0, z1)

def shell(cav=CAV):
    m = Mesh()
    m.prism(rrect(W, L, R), 0, FLOOR)                                  # floor
    outer, inner = rrect(W, L, R), rrect(W-2*WALL, L-2*WALL, R-WALL)
    gaps = [lambda x, y: y < -L/2+1 and abs(x+6.7) < 5.5,   # S3 USB-C 1 (UART)
            lambda x, y: y < -L/2+1 and abs(x-6.7) < 5.5,   # S3 USB-C 2 (native/OTG)
            lambda x, y: y < -L/2+1 and 19 < x < 31,         # charger USB-C, bottom right
            lambda x, y: x > W/2-1 and -8 < y < 6]           # switch slot, right wall
    # Port band raised: board sits on shelf so USB-C aligns ~FLOOR+HEADER_CLEAR
    m.ring_wall(outer, inner, FLOOR, FLOOR+13, gaps=gaps)     # lower band: port gaps
    m.ring_wall(outer, inner, FLOOR+13, FLOOR+cav)            # upper band: solid
    # Dedicated magnetic ring spot (attachment only, no charging): raised pad, recessed pocket for standard
    # 56mm OD / 46mm ID / ~1.2mm ring. Plain pocket only.
    m.annulus(0, 6, 31.5, 28.3, -2.0, 0)                              # pad outer wall (pocket OD 56.6)
    m.annulus(0, 6, 22.7, 20.0, -2.0, -0.5)                           # pocket inner wall (ID 45.4)
    m.annulus(0, 6, 28.3, 22.7, -0.5, -0.4)                           # pocket floor (depth 1.5 from pad face)
    # Board bay: PCB underside at FLOOR+HEADER_CLEAR, resting on centre shelf
    # strip between pin rows; 44 header pins hang in side channels
    # x=+-12.7 (25.40 spacing), channel width 3.6, length 53.34+clearance.
    m.box(-9, -44, FLOOR, 18, 54, HEADER_CLEAR)               # centre shelf (between pin rows)
    for x in (-16.3, 14.3): m.box(x, -46, FLOOR, 2, 58, HEADER_CLEAR+2.2)  # side rails, 28.6 inner
    for x in (-14, 11): m.box(x, 12.5, FLOOR, 3, 3, HEADER_CLEAR+4)  # antenna-end stops
    # Battery bay across top (clear of board/antenna): cell <=62x30 rotated
    m.box(-32, 15, FLOOR, 64, 30, 1.0)                        # battery bay floor pad
    m.box(-32, 15, FLOOR+1.0, 64, 2, 5.0); m.box(-32, 43, FLOOR+1.0, 64, 2, 5.0)
    m.box(-32, 15, FLOOR+1.0, 2, 30, 5.0); m.box(30, 15, FLOOR+1.0, 2, 30, 5.0)
    m.box(16, -44, FLOOR, CHARGER_W, CHARGER_L, 2.0)          # TP4056/IP5306 charger bay
    m.box(16, -22, FLOOR+2.0, CHARGER_W, 2, 2.0)              # charger bay end stop
    m.box(W/2-3, -8, FLOOR+4, 3, SWITCH_SLOT_L, 5)            # switch slot surround
    m.box(-2, -46, FLOOR, 4, 10, 1.2)                         # wiring channel battery->charger
    return m

def lid(zoff=0.0, cav=CAV):
    m = Mesh(); z = FLOOR + cav + zoff
    m.prism(rrect(W, L, R), z, z+LID_T)  # plain solid lid, no vents/bump
    m.ring_wall(rrect(W-2*WALL-0.6, L-2*WALL-0.6, R-WALL),
                rrect(W-2*WALL-4.6, L-2*WALL-4.6, R-WALL-2), z-2.6, z)
    return m

def write_stl(mesh, name):
    path = OUT / name
    with open(path, 'wb') as f:
        f.write(b'PlaneChat MagSafe ESP32 case'.ljust(80, b' '))
        f.write(struct.pack('<I', len(mesh.tris)))
        for a, b, c in mesh.tris:
            u = [b[i]-a[i] for i in range(3)]; v = [c[i]-a[i] for i in range(3)]
            n = [u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]]
            ln = math.sqrt(sum(x*x for x in n)) or 1.0
            f.write(struct.pack('<3f', *[x/ln for x in n]))
            for p in (a, b, c): f.write(struct.pack('<3f', *p))
            f.write(struct.pack('<H', 0))
    xs = [p[i] for t in mesh.tris for p in t for i in range(3)]
    pts = [p for t in mesh.tris for p in t]
    bb = [(min(p[i] for p in pts), max(p[i] for p in pts)) for i in range(3)]
    print(name, len(mesh.tris), 'tris bbox mm',
          [round(b[1]-b[0],1) for b in bb])
    return path

if __name__ == '__main__':
    s, l = shell(), lid()
    both = Mesh(); both.tris = s.tris + l.tris
    exp = Mesh(); exp.tris = s.tris + lid(zoff=18).tris
    for name, mesh in [('shell.stl', s), ('lid.stl', l),
                       ('assembly.stl', both), ('exploded.stl', exp)]:
        write_stl(mesh, name)
