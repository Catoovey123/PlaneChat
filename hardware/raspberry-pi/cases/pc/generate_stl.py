#!/usr/bin/env python3
"""Generate STLs (no OpenSCAD needed). Mirrors the .scad parameters. Units: mm.
Pattern follows ../esp32/cases/magsafe/generate_stl.py: overlapping closed solids
(floor, two-band perimeter wall with port gaps in the lower band, rails/bosses,
slatted vent lid with snap lip). Most slicers union these automatically.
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
    def tube_x(self, cx, cy, cz, r_out, r_in, length, seg=28):
        """Hollow half-pipe antenna bump along X (open underside sits on lid)."""
        for i in range(seg):
            a0, a1 = math.pi*i/seg, math.pi*(i+1)/seg
            def P(r, a, x): return (x, cy + r*math.cos(a), cz + r*math.sin(a))
            x0, x1 = cx-length/2, cx+length/2
            self.quad(P(r_out,a0,x0),P(r_out,a1,x0),P(r_out,a1,x1),P(r_out,a0,x1))
            self.quad(P(r_in,a1,x0),P(r_in,a0,x0),P(r_in,a0,x1),P(r_in,a1,x1))
        for sgn in (1, -1):
            self.quad((cx-length/2,cy+sgn*r_out,cz),(cx+length/2,cy+sgn*r_out,cz),
                      (cx+length/2,cy+sgn*r_in,cz),(cx-length/2,cy+sgn*r_in,cz))
        for x in (cx-length/2, cx+length/2):
            for i in range(seg):
                a0, a1 = math.pi*i/seg, math.pi*(i+1)/seg
                def P(r, a, x=x): return (x, cy + r*math.cos(a), cz + r*math.sin(a))
                if x < cx: self.quad(P(r_out,a1),P(r_out,a0),P(r_in,a0),P(r_in,a1))
                else:      self.quad(P(r_out,a0),P(r_out,a1),P(r_in,a1),P(r_in,a0))

def slatted_lid(w, l, r, wall, z, lid_t, antenna_y=None, slat_pitch=9.6):
    """Vent lid: perimeter frame + slats (gaps = vents) + snap lip below."""
    m = Mesh()
    nx, ny = max(8, int(w/3)), max(8, int(l/3))
    m.ring_wall(rrect(w, l, r, nx=nx, ny=ny), rrect(w-7, l-7, max(r-3.5, 1), nx=nx, ny=ny),
                z, z+lid_t)
    x = -w/2 + 7
    while x < w/2 - 9:
        m.box(x, -l/2+3.5, z, 5.2, l-7, lid_t); x += slat_pitch
    m.ring_wall(rrect(w-2*wall-0.6, l-2*wall-0.6, max(r-wall, 1), nx=nx, ny=ny),
                rrect(w-2*wall-4.6, l-2*wall-4.6, max(r-wall-2, 1), nx=nx, ny=ny),
                z-2.6, z)  # snap lip
    if antenna_y is not None:
        m.tube_x(0, antenna_y, z+lid_t, 5, 3.4, min(34, w-10))  # antenna bump/channel
    return m

def magsafe_pad(m, cy):
    """Recessed pocket for standard 56/46mm MagSafe ring on the -Z face,
    glue channels, retention lips, alignment-magnet slot below the ring.
    Same geometry as ../../esp32/cases/magsafe."""
    m.annulus(0, cy, 31.5, 28.3, -2.0, 0)          # pad outer wall (pocket OD 56.6)
    m.annulus(0, cy, 22.7, 20.0, -2.0, -0.5)       # pocket inner wall (ID 45.4)
    m.annulus(0, cy, 28.3, 22.7, -0.5, -0.4)       # pocket floor
    for i in range(8):                             # glue channels
        a = math.radians(i*45+22.5); cx, cyy = 25.5*math.cos(a), cy+25.5*math.sin(a)
        m.box(cx-0.8, cyy-0.8, -0.4, 1.6, 1.6, 0.25)
    for i in range(4):                             # retention lips
        a = math.radians(45+i*90); cx, cyy = 27.8*math.cos(a), cy+27.8*math.sin(a)
        m.box(cx-1.6, cyy-2.5, -2.0, 3.2, 5.0, 0.7)
    m.box(-4.5, cy-41, -2.0, 9, 14, 2.0)           # alignment slot surround
    m.box(-2.8, cy-38.5, -2.0, 5.6, 9, 0.5)        # slot floor (recessed)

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
FAN_CX, FAN_CY = 8.0, 0.0   # 40mm fan centre on lid, over the SoC area approx.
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
    vents = [gap_left(y, 3, W) for y in (-24, -12, 0, 12, 24)] + \
            [gap_right(y, 3, W) for y in (-24, 24)] + \
            [gap_top(x, 3, L) for x in (-36, -24, -12, 0, 12, 24, 36)]
    m.wall(W, L, R, WALL, FLOOR+28, FLOOR+36, gaps=vents)    # vent band: side slots
    m.wall(W, L, R, WALL, FLOOR+36, FLOOR+CAV)               # top rim (lid seat)
    battery_bay(m)
    for hx in (-39, 19):                                     # Pi 4/5 holes: 58 x 49mm
        for hy in (-24.5, 24.5):
            m.boss(hx, hy, FLOOR, SHELF, r_out=3.6, r_in=1.4)
    for sx in (-W/2+7, W/2-7):                               # lid screw posts (corners)
        for sy in (-L/2+7, L/2-7):
            m.boss(sx, sy, FLOOR, CAV-2, r_out=4.2, r_in=1.5)
    m.box(-44, 30, FLOOR, 88, 2, 18)                         # GPIO-side cable guide wall
    for sx in (-W/2+12, W/2-12):                             # feet
        for sy in (-L/2+12, L/2-12):
            m.prism(circle(sx, sy, 6, seg=28), -3.0, 0)
    return m

def lid(zoff=0.0):
    z = FLOOR + CAV + zoff
    m = slatted_lid(W, L, R, WALL, z, LID_T, antenna_y=None, slat_pitch=10.4)
    m.annulus(FAN_CX, FAN_CY, 23, 19.5, z+LID_T, z+LID_T+3)  # 40mm fan mount ring
    for dx in (-16, 16):                                     # fan screw bosses (32mm spacing)
        for dy in (-16, 16):
            m.boss(FAN_CX+dx, FAN_CY+dy, z+LID_T, 3.0, r_out=3.0, r_in=1.4)
    for sx in (-W/2+7, W/2-7):                               # lid screw pads w/ holes
        for sy in (-L/2+7, L/2-7):
            m.annulus(sx, sy, 4.2, 1.6, z, z+LID_T, seg=28)
    return m

if __name__ == '__main__':
    s, l = shell(), lid()
    both = Mesh(); both.tris = s.tris + l.tris
    exp = Mesh(); exp.tris = s.tris + lid(zoff=22).tris
    emit(TITLE, [('shell.stl', s), ('lid.stl', l),
                 ('assembly.stl', both), ('exploded.stl', exp)])
