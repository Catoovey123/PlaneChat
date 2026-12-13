#!/usr/bin/env python3
"""Generate PlaneChat MacBook Pro 13" (2020) lid-back shell STLs (no OpenSCAD
needed). Mirrors planechat_macbook_pro_2020_shell.scad. Units: mm.

Coordinate system (lid back facing you, laptop open, hinge at bottom):
  X: left(-) to right(+),  Y: hinge(-) to top edge(+),  Z: out of lid back(+)
Meshes are overlapping closed solids (plate with real logo window, raised
ESP32/battery housing with USB-C gaps in its hinge-side wall, vented cover,
edge clips, underside tape-pad frames); slicers union them. For clean CSG
export from OpenSCAD.
"""
import math, struct, pathlib
OUT = pathlib.Path(__file__).parent

# --- MacBook Pro 13-inch 2020 (A2338 M1 / A2251 / A2289 Intel) -------------
LID_W, LID_D = 304.1, 212.4      # Apple spec footprint, all three models
INSET = 6.0                      # plate inset from each lid edge
PLATE_W, PLATE_D = LID_W - 2*INSET, LID_D - 2*INSET   # 292.1 x 200.4
CORNER_R = 12.0                  # approx lid corner radius -- MEASURE yours
PLATE_T = 1.4                    # thin skin; keep lid weight down
LOGO_WINDOW = True
LOGO_R = 27.0                    # approx logo window radius, centred (0,0)
KEEPOUT_D = 30.0                 # antenna keep-out strip along top edge
# Raised housing along hinge-side third (below logo, away from keep-out)
HOUSING = (-128.0, -90.0, 128.0, -26.0)   # x0,y0,x1,y1
WALL = 2.2
BAY_H = {"battery": 12.5, "usb": 9.5}     # housing wall height above plate
COVER_T = 1.8
BOARD_W, BOARD_L = 28.0, 55.0    # typical ESP32 DevKit, antenna end up (+Y)
BATTERY_W, BATTERY_L = 92.0, 50.0  # max flat LiPo pouch, e.g. ~5000mAh class

def rrect(w, d, r, seg=8, cx=0.0, cy=0.0):
    pts = []
    for ccx, ccy, a0 in [(w/2-r, d/2-r, 0), (-w/2+r, d/2-r, 90),
                         (-w/2+r, -d/2+r, 180), (w/2-r, -d/2+r, 270)]:
        for i in range(seg + 1):
            a = math.radians(a0 + 90 * i / seg)
            pts.append((cx + ccx + r*math.cos(a), cy + ccy + r*math.sin(a)))
    out = []
    for q in pts:
        if not out or abs(q[0]-out[-1][0]) > 1e-9 or abs(q[1]-out[-1][1]) > 1e-9:
            out.append(q)
    return out

class Mesh:
    def __init__(self): self.tris = []
    def tri(self, a, b, c): self.tris.append((a, b, c))
    def quad(self, a, b, c, d): self.tri(a, b, c); self.tri(a, c, d)
    def prism(self, pts, z0, z1):
        n = len(pts); c = (sum(p[0] for p in pts)/n, sum(p[1] for p in pts)/n)
        for i in range(n):
            a, b = pts[i], pts[(i+1) % n]
            self.quad((a[0],a[1],z0),(b[0],b[1],z0),(b[0],b[1],z1),(a[0],a[1],z1))
            self.tri((c[0],c[1],z0),(b[0],b[1],z0),(a[0],a[1],z0))
            self.tri((c[0],c[1],z1),(a[0],a[1],z1),(b[0],b[1],z1))
    def box(self, x, y, z, dx, dy, dz):
        self.prism([(x,y),(x+dx,y),(x+dx,y+dy),(x,y+dy)], z, z+dz)
    def ring_wall(self, outer, inner, z0, z1):
        n = len(outer)
        for i in range(n):
            j = (i+1) % n
            o0,o1,i0,i1 = outer[i],outer[j],inner[i],inner[j]
            self.quad((o0[0],o0[1],z0),(o1[0],o1[1],z0),(o1[0],o1[1],z1),(o0[0],o0[1],z1))
            self.quad((i1[0],i1[1],z0),(i0[0],i0[1],z0),(i0[0],i0[1],z1),(i1[0],i1[1],z1))
            self.quad((o0[0],o0[1],z1),(o1[0],o1[1],z1),(i1[0],i1[1],z1),(i0[0],i0[1],z1))
            self.quad((o1[0],o1[1],z0),(o0[0],o0[1],z0),(i0[0],i0[1],z0),(i1[0],i1[1],z0))
    def annulus(self, cx, cy, r_out, r_in, z0, z1, seg=56):
        o = [(cx+r_out*math.cos(2*math.pi*i/seg), cy+r_out*math.sin(2*math.pi*i/seg)) for i in range(seg)]
        i_ = [(cx+r_in*math.cos(2*math.pi*i/seg), cy+r_in*math.sin(2*math.pi*i/seg)) for i in range(seg)]
        self.ring_wall(o, i_, z0, z1)
    def wall_x(self, x0, x1, y, z0, z1, gaps=()):
        """Wall along X at y (thickness WALL in +Y), gaps=[(gx0,gx1),...] cutouts."""
        segs, cur = [], x0
        for gx0, gx1 in sorted(gaps):
            if gx0 > cur: segs.append((cur, gx0))
            cur = max(cur, gx1)
        if cur < x1: segs.append((cur, x1))
        for a, b in segs: self.box(a, y, z0, b-a, WALL, z1-z0)

def plate(m):
    """Thin lid cover plate. With LOGO_WINDOW the skin is built as panels
    around a real circular window at the logo position."""
    if not LOGO_WINDOW:
        m.prism(rrect(PLATE_W, PLATE_D, CORNER_R), 0, PLATE_T); return
    r = LOGO_R
    # panels left/right/top/bottom of the window square, corners rounded
    hw, hd, cr = PLATE_W/2, PLATE_D/2, CORNER_R
    def arc(cx, cy, a0, a1, seg=6):
        return [(cx+cr*math.cos(math.radians(a0+(a1-a0)*i/seg)),
                 cy+cr*math.sin(math.radians(a0+(a1-a0)*i/seg)))
                for i in range(seg+1)]
    left = ([(-r,-hd), (-hw+cr,-hd)] + arc(-hw+cr,-hd+cr,-90,-180)
            + [(-hw,hd-cr)] + arc(-hw+cr,hd-cr,180,90) + [(-r,hd)])
    right = ([(r,hd), (hw-cr,hd)] + arc(hw-cr,hd-cr,90,0)
             + [(hw,-hd+cr)] + arc(hw-cr,-hd+cr,0,-90) + [(r,-hd)])
    m.prism(left, 0, PLATE_T); m.prism(right, 0, PLATE_T)
    m.box(-r, r, 0, 2*r, hd-r, PLATE_T)                 # top panel
    m.box(-r, -hd, 0, 2*r, hd-r, PLATE_T)               # bottom panel
    m.annulus(0, 0, r+6, r, 0, PLATE_T)                 # window rim
    # corner rounding illusion: perimeter frame proud of skin edges
    m.ring_wall(rrect(PLATE_W, PLATE_D, CORNER_R),
                rrect(PLATE_W-5, PLATE_D-5, max(CORNER_R-2.5, 2)), 0, PLATE_T+0.6)

def shell(variant="battery"):
    m = Mesh(); plate(m)
    x0, y0, x1, y1 = HOUSING; h = BAY_H[variant]; zt = PLATE_T + h
    # --- stiffening ribs (outer face, clear of logo + keep-out) ---
    for x in (-128, -64, 64, 128):
        m.box(x-1, -18, PLATE_T, 2, 78, 1.1)
    m.box(-140, 58, PLATE_T, 280, 2, 1.1)
    # --- antenna keep-out strip at top: marked, plastic only, no bays ---
    ky = PLATE_D/2 - KEEPOUT_D
    m.box(-PLATE_W/2+8, ky, PLATE_T, PLATE_W-16, 1.6, 0.9)      # boundary rib
    for i in range(12):                                          # vent/marking ribs
        m.box(-132 + i*24, ky+6, PLATE_T, 12, 2, 0.8)
    # --- raised housing walls; USB-C cutouts = gaps in hinge-side wall ---
    usb_board = (-103, -91)              # ESP32 USB-C, board centre x=-97
    gaps = [usb_board]
    if variant == "battery":
        gaps.append((62, 74))            # charger USB-C (charge in), x=68
        gaps.append((92, 104))           # power switch slot, x=98
    m.wall_x(x0, x1, y0, PLATE_T, zt, gaps=gaps)                 # front (hinge side)
    # back wall with vent gaps
    m.wall_x(x0, x1, y1-WALL, PLATE_T, zt,
             gaps=[(-80,-56), (-24,0), (32,56), (88,112)])
    m.box(x0, y0, PLATE_T, WALL, y1-y0, h)                       # side walls
    m.box(x1-WALL, y0, PLATE_T, WALL, y1-y0, h)
    # --- ESP32 bay (left): board vertical, antenna end toward keep-out ---
    bx = -97 - BOARD_W/2
    for dx in (-2.4, BOARD_W+0.4):                               # slide rails
        m.box(bx+dx, y0+4, PLATE_T, 2, BOARD_L+4, 2.4)
    m.box(bx-2.4, y0+4+BOARD_L+2, PLATE_T, BOARD_W+4.8, 2, 4)    # antenna-end stop
    m.box(bx, y0+2, PLATE_T, BOARD_W, 2, 1.2)                    # USB-end rest
    # divider between ESP32 bay and the rest
    m.box(-78, y0+WALL, PLATE_T, 2, y1-y0-2*WALL, h-2)
    if variant == "battery":
        # --- battery bay (centre): flat pouch <=92x50, foam pad, walls ---
        m.box(-66, -84, PLATE_T, BATTERY_W+4, BATTERY_L+4, 0.8)  # foam-pad recess floor
        m.box(-66, -84, PLATE_T+0.8, 2, BATTERY_L+4, 5)
        m.box(-66+BATTERY_W+2, -84, PLATE_T+0.8, 2, BATTERY_L+4, 5)
        m.box(-66, -84+BATTERY_L+2, PLATE_T+0.8, BATTERY_W+4, 2, 5)
        m.box(-66, -86, PLATE_T+0.8, BATTERY_W+4, 2, 3)          # retaining lip
        # --- charger/boost bay (right): TP4056 / IP5306 class board ---
        m.box(44, -86, PLATE_T, 52, 30, 1.0)
        m.box(44, -58, PLATE_T+1, 52, 2, 3); m.box(94, -86, PLATE_T+1, 2, 30, 3)
        m.box(38, -70, PLATE_T, 6, 4, 1.2)                       # wiring channel batt->charger
        m.box(-76, -70, PLATE_T, 10, 4, 1.2)                     # wiring channel esp32->charger
    else:
        # --- USB-C powered: no battery; cable channel + strain relief ---
        m.box(-66, -84, PLATE_T, 150, 34, 0.8)                   # shallow tray
        for i in range(5):                                       # cable guide posts
            m.box(-40 + i*30, -52, PLATE_T, 3, 3, 6)
        m.box(84, -86, PLATE_T, 40, 26, 1.0)                     # spare/regulator pad
        # cable exit notch guide toward right-bottom corner (to Mac ports)
        m.box(112, -98, PLATE_T, 3, 10, 3); m.box(124, -98, PLATE_T, 3, 10, 3)
    # --- edge clips (optional, trim off for tape-only): tabs to lid edge,
    #     hook down past lid back plane; sides + top only, never hinge edge.
    #     WARNING: hooks can stop the lid closing fully -- see README.
    for cx in (-95, 0, 95):                                      # top clips
        m.box(cx-11, PLATE_D/2-2, 0, 22, INSET+1.5, PLATE_T)
        m.box(cx-11, PLATE_D/2+INSET-0.5, -4.5, 22, 2, 4.5+PLATE_T)
        m.box(cx-11, PLATE_D/2+INSET-2.5, -4.5, 22, 2, 1.6)     # inward lip
    for cy in (-45, 35):                                         # side clips
        for sgn in (-1, 1):
            ex = sgn*PLATE_W/2
            m.box(min(ex, ex+sgn*(INSET+1.5)), cy-11, 0, INSET+1.5, 22, PLATE_T)
            hx = ex + sgn*(INSET-0.5)
            m.box(min(hx, hx+sgn*2), cy-11, -4.5, 2, 22, 4.5+PLATE_T)
            lx = ex + sgn*(INSET-2.5)
            m.box(min(lx, lx+sgn*2), cy-11, -4.5, 2, 22, 1.6)
    # --- underside tape-pad frames (removable pads sit inside, -Z) ---
    for px, py in [(-125, 72), (95, 72), (-125, -8), (95, -8),
                   (-125, -78), (95, -78)]:
        m.ring_wall([(px,py),(px+30,py),(px+30,py+18),(px,py+18)],
                    [(px+2,py+2),(px+28,py+2),(px+28,py+16),(px+2,py+16)],
                    -0.9, 0)
    return m

def cover(variant="battery", zoff=0.0):
    """Vented cover over the raised housing (the shell's 'lid')."""
    m = Mesh(); x0, y0, x1, y1 = HOUSING
    z = PLATE_T + BAY_H[variant] + zoff
    # perimeter frame
    m.ring_wall([(x0-1,y0-1),(x1+1,y0-1),(x1+1,y1+1),(x0-1,y1+1)],
                [(x0+5,y0+5),(x1-5,y0+5),(x1-5,y1-5),(x0+5,y1-5)], z, z+COVER_T)
    # slats leaving vent gaps over ESP32 + battery/charger
    x = x0 + 5
    while x < x1 - 12:
        m.box(x, y0+5, z, 7, (y1-y0)-10, COVER_T); x += 14
    # snap lip dropping inside housing walls
    m.ring_wall([(x0+WALL+0.4,y0+WALL+0.4),(x1-WALL-0.4,y0+WALL+0.4),
                 (x1-WALL-0.4,y1-WALL-0.4),(x0+WALL+0.4,y1-WALL-0.4)],
                [(x0+WALL+2.4,y0+WALL+2.4),(x1-WALL-2.4,y0+WALL+2.4),
                 (x1-WALL-2.4,y1-WALL-2.4),(x0+WALL+2.4,y1-WALL-2.4)],
                z-3, z)
    # screw bosses (M2 self-tap / heat-set; holes in OpenSCAD version)
    for cx, cy in [(x0+9,y0+9),(x1-9,y0+9),(x0+9,y1-9),(x1-9,y1-9)]:
        m.annulus(cx, cy, 4.5, 1.6, z-3, z+COVER_T, seg=24)
    return m

def write_stl(mesh, name):
    path = OUT / name
    with open(path, 'wb') as f:
        f.write(b'PlaneChat MacBook Pro 2020 lid shell'.ljust(80, b' '))
        f.write(struct.pack('<I', len(mesh.tris)))
        for a, b, c in mesh.tris:
            u = [b[i]-a[i] for i in range(3)]; v = [c[i]-a[i] for i in range(3)]
            n = [u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]]
            ln = math.sqrt(sum(t*t for t in n)) or 1.0
            f.write(struct.pack('<3f', *[t/ln for t in n]))
            for p in (a, b, c): f.write(struct.pack('<3f', *p))
            f.write(struct.pack('<H', 0))
    pts = [p for t in mesh.tris for p in t]
    bb = [max(p[i] for p in pts)-min(p[i] for p in pts) for i in range(3)]
    print(name, len(mesh.tris), 'tris bbox mm', [round(v,1) for v in bb])
    return path

if __name__ == '__main__':
    for variant in ("battery", "usb"):
        write_stl(shell(variant), f'shell_{variant}.stl')
        write_stl(cover(variant), f'cover_{variant}.stl')
        both = Mesh(); both.tris = shell(variant).tris + cover(variant).tris
        write_stl(both, f'assembly_{variant}.stl')
    # unsuffixed = battery version (full build); exploded for viewing
    write_stl(shell("battery"), 'shell.stl')
    write_stl(cover("battery"), 'cover.stl')
    both = Mesh(); both.tris = shell("battery").tris + cover("battery").tris
    write_stl(both, 'assembly.stl')
    exp = Mesh(); exp.tris = shell("battery").tris + cover("battery", zoff=26).tris
    write_stl(exp, 'exploded.stl')
