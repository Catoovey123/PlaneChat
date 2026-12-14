#!/usr/bin/env python3
"""Generate the single PlaneChat magnetic-ring ESP32 case STL set
(no OpenSCAD needed). Mirrors planechat_magsafe_esp32.scad. Units: mm.
One merged design: magnetic ring pocket for attachment only (no wireless
charging), USB-C power/charging cutouts for the ESP32 and the charger
board, LiPo battery bay, charger bay and switch slot. Meshes are
overlapping closed solids; most slicers union them automatically.
"""
import math, struct, pathlib
OUT = pathlib.Path(__file__).parent
W, L, R, WALL, FLOOR, CAV = 76.0, 98.0, 12.0, 2.4, 2.0, 17.5
BATTERY_W, BATTERY_L, BATTERY_T = 30.0, 62.0, 8.0   # max LiPo cell, measure yours
CHARGER_W, CHARGER_L = 18.0, 24.0                   # TP4056 / IP5306 class board
SWITCH_SLOT_L = 14.0                                # slide-switch slot, right wall
LID_T = 2.2

def rrect(w, l, r, seg=10, cy=0.0, nx=18, ny=22):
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
    def tube_x(self, cx, cy, cz, r_out, r_in, length, seg=36):
        """Hollow half-pipe antenna bump along X (open underside sits on lid)."""
        for i in range(seg):
            a0, a1 = math.pi*i/seg, math.pi*(i+1)/seg
            def P(r, a, x): return (x, cy + r*math.cos(a), cz + r*math.sin(a))
            x0, x1 = cx-length/2, cx+length/2
            self.quad(P(r_out,a0,x0),P(r_out,a1,x0),P(r_out,a1,x1),P(r_out,a0,x1))
            self.quad(P(r_in,a1,x0),P(r_in,a0,x0),P(r_in,a0,x1),P(r_in,a1,x1))
            self.quad(P(r_out,a0,x0),P(r_out,a0,x1),P(r_in,a0,x1),P(r_in,a0,x0)) if i in (0, seg-1) else None
        # close underside strips (outer->inner at both spring lines)
        for sgn in (1,-1):
            self.quad((cx-length/2,cy+sgn*r_out,cz),(cx+length/2,cy+sgn*r_out,cz),
                      (cx+length/2,cy+sgn*r_in,cz),(cx-length/2,cy+sgn*r_in,cz))
        for x in (cx-length/2, cx+length/2):
            for i in range(seg):
                a0, a1 = math.pi*i/seg, math.pi*(i+1)/seg
                def P(r, a, x=x): return (x, cy + r*math.cos(a), cz + r*math.sin(a))
                if x < cx: self.quad(P(r_out,a1),P(r_out,a0),P(r_in,a0),P(r_in,a1))
                else: self.quad(P(r_out,a0),P(r_out,a1),P(r_in,a1),P(r_in,a0))

def shell(cav=CAV):
    m = Mesh()
    m.prism(rrect(W, L, R), 0, FLOOR)                                  # floor
    outer, inner = rrect(W, L, R), rrect(W-2*WALL, L-2*WALL, R-WALL)
    gaps = [lambda x, y: y < -L/2+1 and abs(x) < 7,          # ESP32 USB-C, bottom centre
            lambda x, y: y < -L/2+1 and 19 < x < 31,         # charger USB-C, bottom right
            lambda x, y: x > W/2-1 and -8 < y < 6]           # switch slot, right wall
    m.ring_wall(outer, inner, FLOOR, FLOOR+6, gaps=gaps)      # lower band: port gaps
    m.ring_wall(outer, inner, FLOOR+6, FLOOR+cav)             # upper band: solid
    # Dedicated magnetic ring spot (attachment only, no charging): raised pad, recessed pocket for standard
    # 56mm OD / 46mm ID / ~1.2mm ring, glue channels, retention lips.
    m.annulus(0, 6, 31.5, 28.3, -2.0, 0)                              # pad outer wall (pocket OD 56.6)
    m.annulus(0, 6, 22.7, 20.0, -2.0, -0.5)                           # pocket inner wall (ID 45.4)
    m.annulus(0, 6, 28.3, 22.7, -0.5, -0.4)                           # pocket floor (depth 1.5 from pad face)
    for i in range(8):                                                # radial glue channels (raised ribs in floor gaps)
        a=math.radians(i*45+22.5); cx,cy=25.5*math.cos(a),6+25.5*math.sin(a)
        m.box(cx-0.8, cy-0.8, -0.4, 1.6, 1.6, 0.25)
    for i in range(4):                                                # retention lips over ring outer edge
        a=math.radians(45+i*90); cx,cy=27.8*math.cos(a),6+27.8*math.sin(a)
        m.box(cx-1.6, cy-2.5, -2.0, 3.2, 5.0, 0.7)
    # alignment magnet slot surround below ring (14x5 capsule approx.)
    m.box(-4.5, 6-28-6-7, -2.0, 9, 14, 2.0)
    m.box(-2.8, 6-28-6-4.5, -2.0, 5.6, 9, 0.5)                       # slot floor (recessed)
    for x in (-15, 13): m.box(x, -35.5, FLOOR, 2, 59, 2.2)             # board rails (28mm board)
    for x in (-14, 11): m.box(x, 23.5, FLOOR, 3, 3, 4)                 # board stops / antenna keep-out edge
    # Merged USB-C + battery power: LiPo bay (left), charger bay (bottom
    # right, its USB-C aligns with the second bottom cutout), switch slot.
    m.box(-34, -44, FLOOR, BATTERY_W, BATTERY_L, 1.0)         # battery bay floor pad
    m.box(-34, -44, FLOOR+1.0, 2, BATTERY_L, 5.0); m.box(-6, -44, FLOOR+1.0, 2, BATTERY_L, 5.0)
    m.box(-34, 16, FLOOR+1.0, BATTERY_W, 2, 5.0)              # bay end stop
    m.box(16, -44, FLOOR, CHARGER_W, CHARGER_L, 2.0)          # TP4056/IP5306 charger bay
    m.box(16, -22, FLOOR+2.0, CHARGER_W, 2, 2.0)              # charger bay end stop
    m.box(W/2-3, -8, FLOOR+4, 3, SWITCH_SLOT_L, 5)            # switch slot surround
    m.box(-2, -46, FLOOR, 4, 10, 1.2)                         # wiring channel battery->charger
    m.annulus(W/2+4, -L/2+14, 7, 4, 3, 7, seg=36)                     # lanyard loop
    m.box(W/2-2, -L/2+12, 3, 4, 4, 4)                                 # loop neck
    return m

def lid(zoff=0.0, cav=CAV):
    m = Mesh(); z = FLOOR + cav + zoff
    # slatted lid: perimeter frame + slats leaving vent gaps
    m.ring_wall(rrect(W, L, R), rrect(W-7, L-7, R-3.5), z, z+LID_T)
    for i in range(7):
        m.box(-30 + i*9.6, -L/2+3.5, z, 5.6, L-7, LID_T)
    m.ring_wall(rrect(W-2*WALL-0.6, L-2*WALL-0.6, R-WALL),
                rrect(W-2*WALL-4.6, L-2*WALL-4.6, R-WALL-2), z-2.6, z)  # snap lip
    m.tube_x(0, L/2-16, z+LID_T, 5, 3.4, 34)                           # antenna bump/channel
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
