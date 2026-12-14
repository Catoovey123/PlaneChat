#!/usr/bin/env python3
"""SIMPLE DESIGN: plain case, battery bay, board bay, USB power/charging hole(s) + minimal battery switch slot only. No vents/lanyard/antenna bump/LED/reset/extra indents. MagSafe ring pocket only on MagSafe versions.
Generate STLs (no OpenSCAD needed). Mirrors the .scad parameters. Units: mm.
Pattern follows ../esp32/cases/magsafe/generate_stl.py: overlapping closed solids
(floor, two-band perimeter wall with port gaps in the lower band, rails/bosses,
plain solid lid with snap lip). Most slicers union these automatically.
Straight wall edges are subdivided so port gaps actually cut the wall.
"""
import math, struct, pathlib
OUT = pathlib.Path(__file__).parent

def rrect(w, l, r, seg=8, nx=16, ny=20):
    """Rounded-rect perimeter, CCW. Fixed nx/ny subdivisions per straight edge
    so outer/inner rings pair up index-for-index in ring_wall()."""
    corners = [(w/2-r, l/2-r, 0), (-w/2+r, l/2-r, 90),
               (-w/2+r, -l/2+r, 180), (w/2-r, -l/2+r, 270)]
    arcs = []
    for cx, cy, a0 in corners:
        arcs.append([(cx + r*math.cos(math.radians(a0 + 90*i/seg)),
                      cy + r*math.sin(math.radians(a0 + 90*i/seg)))
                     for i in range(seg + 1)])
    pts = []
    for i, arc in enumerate(arcs):
        pts.extend(arc)
        nxt = arcs[(i + 1) % 4][0]
        n = nx if i % 2 == 0 else ny          # top/bottom vs side straights
        for k in range(1, n):
            t = k / n
            pts.append((arc[-1][0] + (nxt[0]-arc[-1][0])*t,
                        arc[-1][1] + (nxt[1]-arc[-1][1])*t))
    return pts

def circle(cx, cy, r, seg=36):
    return [(cx + r*math.cos(2*math.pi*i/seg), cy + r*math.sin(2*math.pi*i/seg))
            for i in range(seg)]

# Port-gap predicates on a wall segment midpoint (x, y).
def gap_bottom(cx, half, l): return lambda x, y: y < -l/2 + 1 and abs(x - cx) < half
def gap_top(cx, half, l):    return lambda x, y: y >  l/2 - 1 and abs(x - cx) < half
def gap_right(cy, half, w):  return lambda x, y: x >  w/2 - 1 and abs(y - cy) < half
def gap_left(cy, half, w):   return lambda x, y: x < -w/2 + 1 and abs(y - cy) < half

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
        n = len(outer); skipped = set()
        for i in range(n):
            j = (i+1) % n
            mx, my = (outer[i][0]+outer[j][0])/2, (outer[i][1]+outer[j][1])/2
            if any(g(mx, my) for g in gaps):
                skipped.add(i); continue
            o0, o1, i0, i1 = outer[i], outer[j], inner[i], inner[j]
            self.quad((o0[0],o0[1],z0),(o1[0],o1[1],z0),(o1[0],o1[1],z1),(o0[0],o0[1],z1))
            self.quad((i1[0],i1[1],z0),(i0[0],i0[1],z0),(i0[0],i0[1],z1),(i1[0],i1[1],z1))
            self.quad((o0[0],o0[1],z1),(o1[0],o1[1],z1),(i1[0],i1[1],z1),(i0[0],i0[1],z1))
            self.quad((o1[0],o1[1],z0),(o0[0],o0[1],z0),(i0[0],i0[1],z0),(i1[0],i1[1],z0))
        for i in skipped:  # cap gap ends
            for j in (i, (i+1) % n):
                if (j-1) % n not in skipped or j not in skipped:
                    o, inn = outer[j], inner[j]
                    self.quad((o[0],o[1],z0),(inn[0],inn[1],z0),
                              (inn[0],inn[1],z1),(o[0],o[1],z1))
    def wall(self, w, l, r, t, z0, z1, gaps=()):
        nx, ny = max(8, int(w/3)), max(8, int(l/3))
        self.ring_wall(rrect(w, l, r, nx=nx, ny=ny),
                       rrect(w-2*t, l-2*t, max(r-t, 1), nx=nx, ny=ny), z0, z1, gaps)
    def box(self, x, y, z, dx, dy, dz):
        self.prism([(x,y),(x+dx,y),(x+dx,y+dy),(x,y+dy)], z, z+dz)
    def annulus(self, cx, cy, r_out, r_in, z0, z1, seg=48):
        self.ring_wall(circle(cx, cy, r_out, seg), circle(cx, cy, r_in, seg), z0, z1)
    def boss(self, cx, cy, z0, h, r_out=3.2, r_in=1.4):
        """Screw boss / standoff with pilot hole (M2.5 self-tap approx.)."""
        self.annulus(cx, cy, r_out, r_in, z0, z0+h, seg=28)

def solid_lid(w, l, r, wall, z, lid_t):
    """Plain solid lid + snap lip. No vents, no antenna bump."""
    m = Mesh()
    nx, ny = max(8, int(w/3)), max(8, int(l/3))
    m.prism(rrect(w, l, r, nx=nx, ny=ny), z, z+lid_t)
    m.ring_wall(rrect(w-2*wall-0.6, l-2*wall-0.6, max(r-wall, 1), nx=nx, ny=ny),
                rrect(w-2*wall-4.6, l-2*wall-4.6, max(r-wall-2, 1), nx=nx, ny=ny),
                z-2.6, z)  # snap lip
    return m

def write_stl(mesh, name, title):
    path = OUT / name
    with open(path, 'wb') as f:
        f.write(title.encode()[:80].ljust(80, b' '))
        f.write(struct.pack('<I', len(mesh.tris)))
        for a, b, c in mesh.tris:
            u = [b[i]-a[i] for i in range(3)]; v = [c[i]-a[i] for i in range(3)]
            n = [u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]]
            ln = math.sqrt(sum(x*x for x in n)) or 1.0
            f.write(struct.pack('<3f', *[x/ln for x in n]))
            for p in (a, b, c): f.write(struct.pack('<3f', *p))
            f.write(struct.pack('<H', 0))
    pts = [p for t in mesh.tris for p in t]
    bb = [(min(p[i] for p in pts), max(p[i] for p in pts)) for i in range(3)]
    print(name, len(mesh.tris), 'tris bbox mm', [round(b[1]-b[0], 1) for b in bb])
    return path

def emit(title, parts):
    for name, mesh in parts:
        write_stl(mesh, name, title)


TITLE = 'PlaneChat Pi PC case (USB-C mains + battery/UPS bay)'
W, L, R, WALL, FLOOR, CAV, LID_T = 104.0, 74.0, 6.0, 2.8, 2.5, 38.0, 2.4
# Pi 4 / Pi 5: 85 x 56mm. USB-A + Ethernet on +X edge; USB-C + HDMI(s) on -Y
# (front) edge; GPIO along +Y edge; microSD under board (slot in -X edge).
# Merged design: USB-C mains power AND an optional battery/UPS bay under the
# raised board (shelf 12mm), slide-switch slot in the -X wall. Pi 4/5 fit and
# port positions are unchanged apart from the raised shelf / deeper cavity.
SHELF = 12.0  # board shelf height above floor; battery/UPS bay below board

def battery_bay(m):
    for y in (-27, 25):                        # bay side walls under board edges
        m.box(-40, y, FLOOR, 78, 2, 10)
    m.box(36, -25, FLOOR, 2, 50, 10)           # +X end stop (USB/Ethernet end)
    m.box(-40, -25, FLOOR, 2, 50, 10)          # -X end stop (charger/UPS pocket)
    for y in (-25, 10):                        # charger/cell divider stubs (wiring gap)
        m.box(-27, y, FLOOR, 2, 15, 6)
    for y in (13, 23):                         # switch pocket rails inside -X wall
        m.box(-W/2+WALL, y, FLOOR, 6, 2, 7)

def shell():
    m = Mesh()
    m.prism(rrect(W, L, R, nx=35, ny=25), 0, FLOOR)
    m.wall(W, L, R, WALL, FLOOR, FLOOR+11,
           gaps=[gap_left(18, 4, W)])                       # battery band: switch slot
    ports = [gap_right(0, 26, W),                 # USB-A x2 + Ethernet bank
             gap_bottom(-30, 9, L),               # USB-C power (mains / charging)
             gap_bottom(-8, 13, L),               # HDMI port(s) (micro on 4/5)
             gap_bottom(16, 8, L),                # audio (Pi 4) / spare (Pi 5)
             gap_left(-14, 9, W)]                 # microSD access
    m.wall(W, L, R, WALL, FLOOR+11, FLOOR+28, gaps=ports)    # port band (raised board)
    m.wall(W, L, R, WALL, FLOOR+28, FLOOR+36)  # solid band, no vents
    m.wall(W, L, R, WALL, FLOOR+36, FLOOR+CAV)               # top rim (lid seat)
    battery_bay(m)
    return m

def lid(zoff=0.0):
    z = FLOOR + CAV + zoff
    return solid_lid(W, L, R, WALL, z, LID_T)

if __name__ == '__main__':
    s, l = shell(), lid()
    both = Mesh(); both.tris = s.tris + l.tris
    exp = Mesh(); exp.tris = s.tris + lid(zoff=22).tris
    emit(TITLE, [('shell.stl', s), ('lid.stl', l),
                 ('assembly.stl', both), ('exploded.stl', exp)])
