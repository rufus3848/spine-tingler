"""The extraction lift, its room, the recovery chute and the ore machine's add-ons.
Lift: origin = middle of the cab floor. Room: origin = middle of the 90 x 90 cell. Chutes: origin = floor, front faces -Y."""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
reset(); R.seed(5); OBJ = {}; pi = math.pi
OFF = {"Lift": (0, 30, 0), "Room": (0, 0, 0), "Chute": (80, 0, 0), "OreKit": (100, 0, 0), "Tile": (130, 0, 0)}
def asset(name, parts):
    for p in parts: OBJ.setdefault(name, []).extend(p.finish(name, Vector(OFF[name])))
def dented(p, w, h, at, rot=(0, 0, 0), t=.14, mat="RustPaint", cut=5, amp=.16):
    """a sheet panel with real dents; face along -Y before rot"""
    q = bmesh.new(); bmesh.ops.create_cube(q, size=1); bmesh.ops.scale(q, vec=(w, t, h), verts=q.verts)
    bmesh.ops.subdivide_edges(q, edges=[e for e in q.edges if abs(e.verts[0].co.y - e.verts[1].co.y) < .01], cuts=cut, use_grid_fill=True); o = Vector((R.random() * 99, 0, 0))
    for v in q.verts:
        k = (1 - (2 * v.co.x / w) ** 4) * (1 - (2 * v.co.z / h) ** 4); n = noise.noise(v.co * .7 + o); v.co.y += (abs(n) ** .7 * (1 if n > 0 else -.35)) * amp * 2 * k
    p.add(mat, q, Matrix.Translation(at) @ Euler(rot).to_matrix().to_4x4()); return p
def rivets(p, a, b, n, axis=(pi / 2, 0, 0), r=.08): return p.bolts("RustIron", [Vector(a).lerp(Vector(b), k / (n - 1)) for k in range(n)], r, axis)

# ================================================================= THE LIFT
CW, CD, CH = 16, 16, 12
f = Part("Frame")
for x in (-1, 1):
    for y in (-1, 1): f.ibeam("RustIron", (x * 7.8, y * 7.8, -.6), (x * 7.8, y * 7.8, CH + .4), .7, .7, .14)
for z in (-.45, CH + .2):
    for s in (-1, 1): f.ibeam("RustIron", (-8, s * 7.8, z), (8, s * 7.8, z), .6, .9); f.ibeam("RustIron", (s * 7.8, -8, z), (s * 7.8, 8, z), .6, .9)
f.ibeam("RustIron", (-8, 0, CH + 1), (8, 0, CH + 1), 1, 1.4, .2); f.ibeam("RustIron", (0, -8, CH + .7), (0, 8, CH + .7), .7, .9)
f.box("RustIron", (2.6, 2.2, .5), (0, 0, CH + 1.9)); f.rod("RustIron", (-1, 0, CH + 2.4), (1, 0, CH + 2.4), .3, 10)
for x in (-1, 1):  # sides: dented kick panels below, bars above, a broken handrail
    for k in range(4): dented(f, 3.75, 3.9, (x * 7.75, -5.85 + k * 3.9, 2.05), (0, 0, pi / 2), amp=.2)
    f.box("RustIron", (.3, 15.2, .3), (x * 7.75, 0, 4.15)); f.box("RustIron", (.24, 15.2, .24), (x * 7.75, 0, 8)); rivets(f, (x * 7.62, -7.2, 4.15), (x * 7.62, 7.2, 4.15), 16, (0, pi / 2, 0))
    for k in range(19):
        y = -7.2 + k * .8; bent = R.uniform(-.35, .35) if R.random() < .22 else 0
        if k in ((11,) if x > 0 else (4, 5)): f.rod("RustIron", (x * 7.75, y, 4.2), (x * 7.5, y + .3, 6.4), .08, 5); continue  # snapped bars
        f.tube("RustIron", [(x * 7.75, y, 4.2), (x * (7.75 - abs(bent)), y + bent, 6.3), (x * 7.75, y, 8), (x * 7.75, y, CH)], .08, seg=5)
    f.rod("RustIron", (x * 7.2, -6.5, 3.5), (x * 7.2, 5 if x > 0 else 6.5, 3.5 if x > 0 else 2.4), .11, 7)
    for y in (-6, 0, 5): f.rod("RustIron", (x * 7.7, y, 3.6), (x * 7.2, y, 3.45), .08, 6)
for y in (-1, 1):  # front and rear: jambs beside the 12-wide openings, a deep header
    for x in (-1, 1): dented(f, 1.8, CH, (x * 6.95, y * 7.75, CH / 2), t=.2, amp=.08); f.plate("hazard", 11.2, .5, (x * 6.15, y * 7.75 - y * .16, 5.8), (0, pi / 2, 0), .06)
    f.box("RustIron", (12.4, .35, 1.3), (0, y * 7.75, CH - .55)); f.plate("hazard", 12, .6, (0, -7.96 if y < 0 else 7.56, CH - .55)); f.box("RustIron", (15.8, .5, .22), (0, y * 8.3, CH - 1.25)); f.box("RustIron", (12.4, .7, .12), (0, y * 8.1, .02))
f.plate("load", 3, 1.5, (-7.5, -3, 5.8), (0, .05, pi / 2)); f.plate("noquota", 2.6, 1, (-7.48, 1.8, 5.5), (0, -.09, pi / 2)); f.plate("danger", 2.4, 1.2, (7.5, 4.6, 5.7), (0, -.04, -pi / 2))
asset("Lift", [f])

fl = Part("Floor")
for k in range(13):
    if k == 4: fl.box("RottenWood", (1.15, 9, .28), (-7.4 + k * 1.235, -3.2, -.16), (0, .02, .02)); fl.box("RottenWood", (1.15, 5.2, .28), (-7.4 + k * 1.235, 5, -.2), (0, -.05, -.03)); continue
    fl.box("RottenWood", (1.18, 15.4, .3), (-7.4 + k * 1.235, R.uniform(-.1, .1), -.16 + R.uniform(-.03, .02)), (0, R.uniform(-.02, .02), R.uniform(-.004, .004)))
for y in (-5, 0, 5): fl.ibeam("RustIron", (-7.6, y, -.75), (7.6, y, -.75), .6, .7)
for x in (-1, 1): fl.box("RustIron", (.5, 15.4, .1), (x * 4, 0, .03), bevel=.02); rivets(fl, (x * 4, -7, .1), (x * 4, 7, .1), 11, (0, 0, 0), .1)
asset("Lift", [fl])

rf = Part("Roof"); 
for sx in (-1, 1):
    for sy in (-1, 1): dented(rf, 7.4, 7.4, (sx * 3.8, sy * 3.8, CH + .1), (pi / 2, 0, 0), mat="RustIron", amp=.22)
rf.box("RustPaint", (3.2, 3.2, .2), (4.2, -3.6, CH - .12)); rivets(rf, (2.8, -2.2, CH - .24), (5.6, -2.2, CH - .24), 5, (0, 0, 0))  # the hatch
for a, b in (((-7, 6, CH - .3), (6, 6.4, CH - .3)), ((-6.8, -7, CH - .3), (-6.6, 6, CH - .3))): rf.rod("RustIron", a, b, .14, 7)
rf.tube("Rubber", [(1, 0, CH - .1), (2.2, 1, CH - .9), (3.4, 1.3, CH - .5), (5, 2.6, CH - 2.2)], .06, seg=5); rf.tube("Rubber", [(-2, 4, CH), (-2.4, 4.4, CH - 2.6), (-2.1, 4.6, CH - 3.1)], .05, seg=5)
rf.lathe("RustIron", [(.2, .5), (.25, .2), (1.0, -.1), (1.05, -.2), (.9, -.2)], (0, 0, CH - .55), seg=14)
for k in range(6): a = k * pi / 3; rf.tube("RustIron", [(.85 * math.cos(a), .85 * math.sin(a), CH - .75), (.75 * math.cos(a), .75 * math.sin(a), CH - 1.5), (0, 0, CH - 1.9)], .045, seg=5)
b = Part("Bulb"); b.ico("Glow", .38, (0, 0, CH - 1.15), 2, (1, 1, 1.3)); asset("Lift", [rf, b])

g = Part("Gate")  # one leaf, 6 wide, centred on its own origin column (x 0); the scripts mirror and slide it
for x in (-2.9, 2.9): g.box("RustIron", (.28, .34, 10.6), (x, 0, 5.4))
for z in (.2, 4.2, 10.6): g.box("RustIron", (5.9, .34, .32), (0, 0, z))
dented(g, 5.5, 3.8, (0, 0, 2.2), amp=.22, t=.16); g.plate("hazard", 5.4, .55, (0, -.2, 3.6), thick=.04)
for k in range(9): g.rod("RustIron", (-2.4 + k * .6, 0, 4.3), (-2.4 + k * .6 + R.uniform(-.06, .06), 0, 10.5), .075, 5)
for k in range(3): g.rod("RustIron", (-2.8, .1, 4.4 + k * 2.05), (2.8, .1, 6.4 + k * 2.05), .07, 5); g.rod("RustIron", (2.8, -.1, 4.4 + k * 2.05), (-2.8, -.1, 6.4 + k * 2.05), .07, 5)
g.box("RustIron", (.2, .5, 1.4), (2.5, -.25, 5), bevel=.05)
for x in (-2, 2): g.cyl("RustIron", .3, .2, (x, 0, 10.95), (pi / 2, 0, 0), 10)
asset("Lift", [g])

pn = Part("Panel")  # the operator's pedestal, right of the front opening
pn.box("RustPaint", (1.5, 1.1, 3.4), (6.3, -5.6, 1.7), bevel=.1); pn.box("RustPaint", (1.7, 1.4, .5), (6.3, -5.6, 3.5), (.35, 0, 0), bevel=.08); dented(pn, 1.6, 3.2, (6.3, -6.2, 6.3), t=.5, amp=.05)
pn.plate("gauge", 1.15, 1.15, (6.3, -5.88, 7), (0, 0, pi), .1); pn.plate("updown", 1.2, .72, (6.3, -5.9, 5.6), (0, 0, pi), .08); pn.plate("grim", 2.0, .75, (7.5, -2.6, 9.2), (0, .12, -pi / 2))
for k in range(3): pn.cyl("RustIron", .15, .14, (5.95 + k * .35, -5.3, 3.85), (.35, 0, 0), 10)
for k in range(4): pn.tube("Rubber", [(5.7 + k * .3, -6.1, 4.7), (5.6 + k * .33, -6.3, 4.2), (5.8 + k * .25, -6, 3.5)], .05, seg=5)
pn.rod("RustIron", (6.9, -6.2, 7.9), (6.9, -6.2, CH), .12, 7)
lv = Part("Lever"); lv.rod("RustIron", (6.3, -5.4, 3.5), (6.3, -5.4, 5.0), .09, 7); lv.ico("ButtonRed", .22, (6.3, -5.4, 5.1), 2); lv.cyl("RustIron", .3, .3, (6.3, -5.4, 3.5), (0, pi / 2, 0), 12)
nd = Part("Needle"); nd.box("ButtonRed", (.06, .04, .5), (6.3, -5.8, 7.2), bevel=0); nd.cyl("RustIron", .07, .08, (6.3, -5.8, 7), (pi / 2, 0, 0), 8)
asset("Lift", [pn, lv, nd])

# ---- over the cab: winch house (static frame) + turning parts
w = Part("Winch"); zt = 22.6
for y in (-6.5, 6.5): w.ibeam("RustIron", (-11.5, y, zt - 2.4), (11.5, y, zt - 2.4), 1, 1.5, .2)
for x in (-4.5, 4.5): w.ibeam("RustIron", (x, -8, zt - 1.3), (x, 8, zt - 1.3), .8, 1, .16)
for x in (-4.5, 4.5):
    for y in (-3.4, 3.4): w.beam("RustIron", (x, y, zt - .9), (x, 0, zt + 1), .5, .5)
    w.box("RustIron", (.9, 1.6, 1.2), (x, 0, zt + .9), bevel=.1)
w.box("RustPaint", (2.6, 3.2, 2.4), (8, 0, zt), bevel=.2); w.cyl("RustPaint", 1.1, 3, (8.6, 3, zt), (pi / 2, 0, 0), 16, bevel=.12)
for k in range(9): w.box("RustIron", (2.4, .1, 2.4), (8.6, 1.7 + k * .3, zt), bevel=.02)
w.rod("RustIron", (4.5, 0, zt + .9), (7, 0, zt + .4), .28, 10); w.tube("Rubber", [(9, 4.4, zt), (10.4, 5, zt - 1.6), (10.9, 5.2, zt - 6), (10.7, 5, zt - 12)], .12, seg=6)
for x in (-1, 1):  # guide rails for the cab
    for y in (-4, 4): w.box("RustIron", (.35, .5, 38), (x * 10.2, y, 7), bevel=.04)
sh = Part("Sheave"); ax = (0, pi / 2, 0)
for x in (-1.1, 1.1): sh.cyl("RustIron", 2.3, .22, (x, 0, zt + .9), ax, 24)
sh.cyl("RustIron", 1.7, 2.2, (0, 0, zt + .9), ax, 20); sh.rod("RustIron", (-4.7, 0, zt + .9), (4.7, 0, zt + .9), .3, 10)
for k in range(6):
    a = k * pi / 3
    for x in (-1.28, 1.28): sh.box("RustPaint", (.12, .42, 1.8), (x, 1.2 * math.sin(a), zt + .9 + 1.2 * math.cos(a)), (-a, 0, 0), bevel=.04)
for k in range(9): sh.tube("RustIron", [(-.95 + k * .235, 1.78 * math.cos(j * pi / 9), zt + .9 + 1.78 * math.sin(j * pi / 9)) for j in range(18)], .09, seg=5, closed=True, ref=(1, 0, 0))
gr = Part("Cog")
gr.cyl("RustIron", 1.3, .4, (-5.6, 0, zt + .9), ax, 20)
for k in range(16): a = k * pi / 8; gr.box("RustIron", (.4, .3, .4), (-5.6, 1.42 * math.sin(a), zt + .9 + 1.42 * math.cos(a)), (-a, 0, 0), bevel=.04)
for k in range(4): a = k * pi / 2; gr.box("RustPaint", (.46, .3, 1.6), (-5.6, .6 * math.sin(a), zt + .9 + .6 * math.cos(a)), (-a, 0, 0), bevel=.03)
cb = Part("Cables")
for x, y in ((-.5, 1.75), (0, 1.75), (.5, 1.75), (-.25, -1.75), (.35, -1.75)): cb.rod("RustIron", (x, y * .35, CH + 2.2), (x, y, zt + .9), .1, 6)
cw = Part("Weight"); cw.box("RustIron", (.8, 5, 1), (-10.9, 0, 12)); cw.box("RustIron", (.8, 5, 1), (-10.9, 0, 18))
for k in range(5): cw.box("Concrete", (.7, 4.6, .85), (-10.9, 0, 13 + k * 1), bevel=.08)
for y in (-2.1, 2.1): cw.rod("RustIron", (-10.9, y, 12), (-10.9, y, 18), .12, 6)
for y in (-1, 1): cw.rod("RustIron", (-10.9, y, 18), (-10.9, y, 25.5), .09, 6)
asset("Lift", [w, sh, gr, cb, cw])

# ---- shaft lining tile 23 wide x 13 tall, face along -Y: repeats up and down, rolls past while travelling
t = Part("Wall"); q = bmesh.new(); bmesh.ops.create_grid(q, x_segments=12, y_segments=8, size=.5); bmesh.ops.scale(q, vec=(23, 13, 1), verts=q.verts)
for v in q.verts:
    e = 0 if abs(v.co.y) > 6.4 else 1; v.co.z = noise.noise(v.co * .35) * .5 * e
bmesh.ops.rotate(q, matrix=Matrix.Rotation(pi / 2, 3, "X"), verts=q.verts); t.add("StoneBlock", q, Matrix.Translation((0, 0, 6.5)))
t.ibeam("RustIron", (-11.5, -.35, .7), (11.5, -.35, .7), .7, 1, .16); t.ibeam("RustIron", (-11.5, -.3, 7.2), (11.5, -.3, 7.2), .4, .6, .12)
for x in (-9.5, 9.5): t.box("RustIron", (.5, .4, 13), (x, -.45, 6.5), bevel=.03)
t.tube("Rubber", [(6, -.4, 0), (6.3, -.5, 4), (5.8, -.4, 9), (6, -.4, 13)], .16, seg=6); t.tube("RustIron", [(-6.6, -.5, 0), (-6.6, -.5, 13)], .25, seg=8); t.box("RustIron", (.9, .5, .3), (-6.6, -.5, 3.4)); t.box("RustIron", (.9, .5, .3), (-6.6, -.5, 10))
t.box("RustIron", (1, .6, .5), (2, -.6, 4.4), bevel=.08); l2 = Part("Lamp"); l2.ico("RedGlow", .28, (2, -.75, 3.95), 1, (1.2, 1, 1)); asset("Tile", [t, l2])

# ================================================================= THE ROOM (cell 90 x 90; hall x +-23, y -41..19; lift behind a facade)
X0, Y0, Y1, Z1 = 23, -41, 19, 26
def wall(p, w, h, at, rz, mat="StoneBlock", hole=None):
    q = bmesh.new(); nx, nz = max(2, int(w / 1.9)), max(2, int(h / 1.9)); bmesh.ops.create_grid(q, x_segments=nx, y_segments=nz, size=.5); bmesh.ops.scale(q, vec=(w, h, 1), verts=q.verts); o = Vector((R.random() * 50, 0, 0))
    for v in q.verts:
        n = noise.noise(v.co * .13 + o); edge = abs(v.co.x) > w / 2 - .05 or abs(v.co.y) > h / 2 - .05; v.co.z = 0 if edge else noise.noise(v.co * .45 + o) * .45 - max(0, n - .28) * 4.5
    bmesh.ops.rotate(q, matrix=Matrix.Rotation(pi / 2, 3, "X"), verts=q.verts); p.add(mat, q, Matrix.Translation(at) @ Matrix.Rotation(rz, 4, "Z"))
wl = Part("Walls")
for s in (-1, 1): wall(wl, Y1 - Y0, Z1, (s * X0, (Y0 + Y1) / 2, Z1 / 2), -s * pi / 2)
for s in (-1, 1): wall(wl, X0 - 6, Z1, (s * (X0 + 6) / 2, Y0, Z1 / 2), pi)
wall(wl, 12, Z1 - 14, (0, Y0, 14 + (Z1 - 14) / 2), pi)
for s in (-1, 1): wall(wl, X0 - 8, Z1, (s * (X0 + 8) / 2, Y1, Z1 / 2), 0)
for y, d in ((Y0 - 2, 4), (43, 4)):  # both doorways: reveals, lintel, sill
    for s in (-1, 1): wl.box("StoneBlock", (.8, d, 14), (s * 6.35, y, 7), rough=.08, cuts=3)
    wl.box("StoneBlock", (13.4, d, .8), (0, y, 14.35), rough=.06, cuts=3); wl.box("Concrete", (12, d + .4, .3), (0, y, -.12))
wall(wl, 10.5, 26, (-11.3, 40.9, 13), 0); wall(wl, 10.5, 26, (11.3, 40.9, 13), 0); wall(wl, 12.2, 12, (0, 40.9, 20), 0)
ps = Part("Piers")
for s in (-1, 1):
    for y in (-35, -21, -7, 7):
        ps.box("StoneBlock", (2.2, 3, 20), (s * (X0 - .9), y, 10), rough=.16, cuts=4); ps.box("TombStone", (2.9, 3.7, 1.3), (s * (X0 - 1), y, .6), bevel=.2); ps.box("TombStone", (2.8, 3.6, 1), (s * (X0 - 1), y, 20.2), bevel=.2)
        ps.beam("RustIron", (s * (X0 - 1.5), y, 20.6), (s * (X0 - 7), y, 25.2), .9, .9)
for y in (-35, -21, -7, 7): ps.ibeam("RustIron", (-X0, y, 25.1), (X0, y, 25.1), 1.1, 1.5, .2)
ps.ibeam("RustIron", (13, -14, .5), (20, -19, 23), 1, 1.4, .2)  # a ceiling beam that came down
asset("Room", [wl, ps])
fr = Part("Floor")
for i in range(9):
    for j in range(12):
        x, y = -20.5 + i * 5.12, -38.4 + j * 5.04
        if R.random() < .07 and abs(x) > 5: continue
        fr.box("Concrete", (5.05, 4.97, .7), (x + R.uniform(-.03, .03), y, -.33 + R.uniform(-.05, .05)), (R.uniform(-.012, .012), R.uniform(-.012, .012), R.uniform(-.006, .006)), bevel=.1)
fr.box("RustIron", (46, 62, .2), (0, -11, -.75), bevel=0)
for k in range(21): fr.box("RottenWood", (7.4, .9, .26), (R.uniform(-.15, .15), -42 + k * 3 + R.uniform(-.1, .1), .1), (0, 0, R.uniform(-.04, .04)))
for s in (-1, 1): fr.ibeam("RustIron", (s * 2.5, -44, .42), (s * 2.5, 21.6, .42), .34, .42, .12)
cl = Part("Ceiling")
for s in (0,):
    q = bmesh.new(); bmesh.ops.create_grid(q, x_segments=24, y_segments=30, size=.5); bmesh.ops.scale(q, vec=(46, 60, 1), verts=q.verts)
    for v in q.verts: v.co.z = noise.noise(v.co * .2) * .7 - .1
    bmesh.ops.delete(q, geom=[x for x in q.faces if (x.calc_center_median() - Vector((9, -3, 0))).length < 3.6], context="FACES"); bmesh.ops.reverse_faces(q, faces=q.faces); cl.add("Concrete", q, Matrix.Translation((0, -11, 26)))
cl.box("RustIron", (12, 12, .3), (9, -14, 29.5), bevel=0)
for k in range(9): a = k * .7; cl.rod("RustIron", (9 + 3.4 * math.cos(a), -14 + 3.4 * math.sin(a), 26), (9 + R.uniform(1, 2.6) * math.cos(a), -14 + R.uniform(1, 2.6) * math.sin(a), R.uniform(23.5, 25.2)), .07, 5)
asset("Room", [fr, cl])

fc = Part("Facade")  # the lift's front: a steel portal bolted over the old shaft mouth
for s in (-1, 1):
    fc.ibeam("RustIron", (s * 7, Y1 - .6, 0), (s * 7, Y1 - .6, 25.5), 1.4, 1.4, .2); dented(fc, 4.8, 8, (s * 10.5, Y1 - .5, 4.2), amp=.35, cut=7); dented(fc, 4.8, 6, (s * 10.5, Y1 - .5, 11.4), amp=.3, cut=7)
    rivets(fc, (s * 8.3, Y1 - .72, .6), (s * 8.3, Y1 - .72, 14), 14); rivets(fc, (s * 12.7, Y1 - .72, .6), (s * 12.7, Y1 - .72, 14), 14)
fc.ibeam("RustIron", (-14, Y1 - .6, 12.6), (14, Y1 - .6, 12.6), 1.2, 1.4, .2); fc.ibeam("RustIron", (-14, Y1 - .6, 24.8), (14, Y1 - .6, 24.8), 1.2, 1.4, .2)
for k in range(5):
    for s in (-1, 1): fc.beam("RustIron", (-6.4 + k * 2.56, Y1 - .5, 13.4 if s > 0 else 24), (-3.84 + k * 2.56, Y1 - .5, 24 if s > 0 else 13.4), .28, .28)
fc.plate("hazard", 13.4, 1.1, (0, Y1 - 1.25, 12.6), repeat=1); fc.plate("lift", 6, 3, (0, Y1 - 1.1, 16.2), (0, .035, 0), .16); fc.plate("danger", 4, 2, (-10.5, Y1 - .85, 6.4), (0, -.03, 0)); fc.plate("load", 4, 2, (10.5, Y1 - .85, 6.4), (0, .05, 0)); fc.plate("grim", 3.8, 1.4, (10.4, Y1 - .85, 4.2), (0, -.04, 0))
fc.box("RustIron", (12.4, 3, .16), (0, 20.6, .0), bevel=.03)
for s in (-1, 1): fc.box("RustIron", (.4, 3, 13), (s * 6.3, 20.4, 6.5)); fc.box("RustIron", (.4, 3, 12.6), (s * 6.3, 39.6, 6.3))
fc.box("RustIron", (13, 3, .4), (0, 20.4, 12.2)); fc.box("RustIron", (13, 3, .4), (0, 39.6, 12.4)); fc.box("RustIron", (12.4, 3, .16), (0, 39.6, 0), bevel=.03)
asset("Room", [fc])

pr = Part("Props")  # the pipework, the abandoned camp, the dead lamps
for s, zs in ((-1, (16, 17.2)), (1, (17,))):
    for z in zs:
        pr.tube("RustIron", [(s * (X0 - 1.1 - .9 * (z == 17.2)), -40, z), (s * (X0 - 1.1 - .9 * (z == 17.2)), 17, z)], .38, seg=9)
        for y in (-28, -14, 0, 13): pr.cyl("RustIron", .55, .3, (s * (X0 - 1.1 - .9 * (z == 17.2)), y, z), (pi / 2, 0, 0), 10)
pr.tube("RustIron", [(21.9, 12, 17), (21.9, 12, 9), (21.4, 11.4, 8.2), (19.8, 10.2, 7.8)], .3, seg=8)
for x, y, ln, sw in ((-9, -20, 9, 1), (6, -30, 6, -1), (11, -12, 12, .6), (-14, 4, 7, -1), (3, 6, 5, 1.2)): pr.tube("Rubber", [(x, y, 26), (x + sw * .4, y + .3, 26 - ln * .4), (x - sw * .2, y, 26 - ln * .8), (x + sw * .5, y - .4, 26 - ln)], .1, seg=6)
for s in (-1, 1): pr.tube("Rubber", [(s * 21, -35 + k * 3.5, 19 - 1.5 * abs(math.sin(k * pi / 4))) for k in range(13)], .13, seg=6)
def locker(x, y, rz, lean=0):
    M = lambda v: Matrix.Rotation(rz, 3, "Z") @ Vector(v) + Vector((x, y, 0)); pr.box("RustPaint", (2, 1.6, 6.4), M((0, 0, 3.2)), (lean, 0, rz), bevel=.07); pr.box("RustPaint", (1.8, .12, 6), M((.5, -1.2, 3.15)), (lean, 0, rz + R.choice((-1.1, -.3, 0))), bevel=.03)
for k in range(4): locker(21.0, -31.5 + k * 2.15, -pi / 2, 0)
pr.box("RustPaint", (2, 1.6, 6.4), (16.5, -27, .85), (pi / 2, .02, 1.1), bevel=.07)
pr.box("RottenWood", (6.5, 2.4, .25), (-19.4, -27, 2.9), (0, 0, pi / 2 + .04))
for a in (-1, 1):
    for c in (-1, 1): pr.box("RottenWood", (.3, .3, 2.9), (-19.4 + a * .95, -27 + c * 2.9, 1.45))
for k in range(5): pr.lathe("ButtonRed" if k == 2 else "OldGold", [(.78, 0), (.56, .06), (.55, .28), (.4, .5), (0, .58)], ((-19.4, -19.0, -18.4, -20, 14.5)[k], (-28.8, -24.8, -22.2, -26.4, -22)[k], (3.03, 3.03, .05, 3.03, .05)[k]), (0, 0, k), 14)
pr.lathe("RustIron", [(.5, 0), (.5, .3), (.32, .4), (.32, 1.1), (.46, 1.2), (.2, 1.5), (0, 1.5)], (-18.8, -27.6, 3.03), seg=12); pr.box("Concrete", (1.1, .8, .05), (-19.6, -27.4, 3.06), (0, 0, .5), bevel=0); pr.box("Concrete", (1, .75, .05), (-19.2, -25.6, 3.06), (0, 0, -.3), bevel=0)
pr.box("RottenWood", (1.8, 1.8, .2), (-15.8, -26, 1), (1.35, .2, .6)); pr.box("RottenWood", (1.8, .2, 2.2), (-15.2, -25, .5), (1.35, .2, .6))
for x, y, z, s, rz in ((-18.5, -14.5, 1.4, 2.8, .2), (-18.2, -14.4, 4, 2.4, .5), (-15.4, -13.6, 1.1, 2.2, -.3), (17.8, 12, 1.3, 2.6, .1), (17.6, 9, 1, 2, .7)):
    pr.box("RottenWood", (s, s, s), (x, y, z), (0, 0, rz), bevel=.05)
    for e in (-1, 1): pr.box("RustIron", (s + .08, .25, s + .08), (x - e * s * .3 * math.sin(rz), y + e * s * .3 * math.cos(rz), z), (0, 0, rz), bevel=.02)
gx, gy = 10.2, -32; pr.box("RustIron", (2.6, 7, .16), (gx, gy, 2.5), (0, .05, .35)); pr.box("Concrete", (2.3, 6.2, .5), (gx, gy, 2.8), (0, .05, .35), rough=.12, cuts=4)  # the gurney, its sheet still on it
for a in (-1, 1):
    for c in (-1, 1): d = Matrix.Rotation(.35, 3, "Z") @ Vector((a * 1.05, c * 3, 0)); pr.rod("RustIron", (gx + d.x, gy + d.y, .4), (gx + d.x, gy + d.y, 2.5), .08, 6); pr.cyl("Rubber", .36, .16, (gx + d.x, gy + d.y, .4), (0, pi / 2, .35), 12)
pr.plate("grim", 5, 1.9, (-21.5, -14, 11), (0, .03, pi / 2)); pr.plate("danger", 5, 2.5, (21.5, -14, 11.2), (0, -.05, -pi / 2)); pr.plate("noquota", 5.4, 2, (0, Y0 + .5, 17.6), (0, -.02, pi))
for k in range(31): y = 10.2 + (k // 5) * 1.5 + (k % 5) * .2; pr.box("TombStone", (.06, .06 if k % 5 < 4 else 1.1, 1.1 if k % 5 < 4 else .06), (-22.6, y if k % 5 < 4 else y - .5, 5.4 + .1 * math.sin(k)), (.4 if k % 5 == 4 else R.uniform(-.1, .1), 0, 0), bevel=0)  # somebody counted the days
rb = Part("Rubble")
for cx, cy, n, sp in ((18.6, -15.5, 26, 2.2), (9, -13, 22, 2.8), (-21, -2, 20, 1.9), (-20.5, -38, 18, 2), (20.5, 2, 16, 1.8), (14, 16.4, 12, 1.6)):
    for _ in range(n): d = abs(R.gauss(0, .5)); a = R.random() * math.tau; s = R.uniform(.2, .95) * (1.25 - min(1, d)); rb.ico("Concrete" if R.random() < .6 else "StoneBlock", s, (cx + sp * d * math.cos(a), cy + sp * d * math.sin(a), s * .3 + max(0, .8 - d) * .5), 1, (1, R.uniform(.7, 1.1), R.uniform(.5, .8)), .35, False, (0, 0, a))
lm = Part("Lamps"); lg = Part("LampGlow")
LAMPS = [(-14, -32, 1), (14, -24, 0), (-14, -10, 1), (14, 0, 1), (-9, 14, 1), (9, 14, 1)]
for x, y, on in LAMPS:
    z = 20; lm.rod("Rubber", (x, y, 26), (x, y, z + .9), .06, 5); lm.lathe("RustPaint", [(.18, .9), (.22, .6), (1.25, 0), (1.3, -.1), (1.1, -.05)], (x, y, z), (R.uniform(-.1, .1), R.uniform(-.1, .1), 0), 16)
    if on: lg.ico("Glow", .34, (x, y, z - .05), 1, (1, 1, 1.2))
asset("Room", [pr, rb, lm, lg])

# ================================================================= RECOVERY CHUTE (jewellery and fossils)
c = Part("Body")
for s in (-1, 1): dented(c, 5, 8.6, (s * 3, 0, 4.6), (0, 0, pi / 2), t=.2, amp=.2); c.box("RustIron", (.45, .45, 9), (s * 3, -2.4, 4.5)); c.box("RustIron", (.45, .45, 9), (s * 3, 2.4, 4.5))
dented(c, 5.8, 8.6, (0, 2.4, 4.6), t=.2); dented(c, 5.8, 2.3, (0, -2.4, 1.5), t=.2, amp=.15); dented(c, 5.8, 2.4, (0, -2.4, 7.6), t=.2, amp=.12)
for s in (-1, 1): c.box("RustPaint", (.9, .2, 3.8), (s * 2.5, -2.4, 4.5), bevel=.03)
c.box("RustIron", (6.5, 5.5, .5), (0, 0, .25), bevel=.1); c.box("RustIron", (6.5, 5.5, .45), (0, 0, 8.95), bevel=.1)
c.box("RustIron", (4.1, .5, .3), (0, -2.6, 6.35)); c.box("RustIron", (4.1, .5, .3), (0, -2.6, 2.7)); [c.box("RustIron", (.3, .5, 3.9), (s * 2.0, -2.6, 4.5)) for s in (-1, 1)]
c.box("RustIron", (4, 4.4, .15), (0, -.2, 2.75), bevel=0); c.box("Rubber", (3.8, .1, 3.6), (0, 1.6, 4.6), bevel=0); [c.box("RustIron", (.1, 4, 3.6), (s * 1.9, -.4, 4.6), bevel=0) for s in (-1, 1)]; c.box("RustIron", (3.8, 4, .1), (0, -.4, 6.3), bevel=0)
for s in (-1, 1): c.box("RustIron", (.25, 2.6, .7), (s * 2.05, -3.9, 2.8), bevel=.06); c.beam("RustIron", (s * 2, -4.9, 2.6), (s * 2, -2.6, .7), .25, .25)  # the loading tray
for k in range(7): c.cyl("RustIron", .16, 3.9, (0, -5 + k * .38, 2.72), (0, pi / 2, 0), 9)
c.lathe("RustIron", [(2.0, 9), (2.0, 9.4), (1.45, 10.4), (1.45, 26)], seg=18)
for k in range(6): c.lathe("RustIron", [(1.45, 0), (1.75, .05), (1.75, .4), (1.45, .45)], (0, 0, 11 + k * 2.6), seg=18); c.bolts("RustIron", [(1.62 * math.cos(a), 1.62 * math.sin(a), 11.5 + k * 2.6) for a in [j * math.tau / 8 for j in range(8)]], .09, (0, 0, 0))
c.plate("chute", 4.6, 1.75, (0, -2.62, 7.7), (0, .015, 0)); c.plate("hazard", 4, .34, (0, -5.28, 2.75)); c.plate("hazard", 5.8, .5, (0, -2.6, .85)); c.plate("danger", 2.4, 1.2, (-3.2, .6, 5.6), (0, .04, -pi / 2))
c.tube("RustIron", [(3.1, 1.5, 7.5), (4.2, 1.5, 7.5), (4.4, 1.5, 7), (4.4, 1.5, .2)], .22, seg=8); c.tube("Rubber", [(3.2, -1, 6.4), (3.9, -1.6, 5.4), (4.3, -2.6, 4.6), (4.5, -3.2, 4)], .13, seg=6)
c.box("RustPaint", (1.5, 1.3, 3.6), (4.5, -3.3, 1.8), bevel=.1); c.box("RustPaint", (1.7, 1.6, .4), (4.5, -3.35, 3.7), (.3, 0, 0), bevel=.08); c.cyl("RustIron", .62, .16, (4.5, -3.42, 3.92), (.3, 0, 0), 16); c.plate("hazard", 1.4, .3, (4.5, -3.98, 2.9))
bt = Part("Button"); bt.cyl("ButtonRed", .48, .36, (4.5, -3.49, 4.12), (.3, 0, 0), 18, r2=.42, bevel=.05)
fp = Part("Flap"); dented(fp, 3.7, 3.45, (0, -2.45, 4.6), t=.14, amp=.1); fp.box("RustIron", (3.7, .22, .25), (0, -2.45, 6.28)); fp.box("RustIron", (1.2, .2, .22), (0, -2.65, 3.2))
for nm, x, z, r, n in (("CogA", -3.35, 6.2, 1.15, 14), ("CogB", -3.35, 4.05, .8, 10)):
    p = Part(nm); p.cyl("RustIron", r, .26, (x, .4, z), ax, 18)
    for k in range(n): a = k * math.tau / n; p.box("RustIron", (.26, .24, .34), (x, .4 + (r + .12) * math.sin(a), z + (r + .12) * math.cos(a)), (-a, 0, 0), bevel=.03)
    for k in range(3): a = k * math.tau / 3; p.box("RustPaint", (.32, .22, r * 1.5), (x - .02, .4 + r * .42 * math.sin(a), z + r * .42 * math.cos(a)), (-a, 0, 0), bevel=.03)
    asset("Chute", [p])
bc = Part("Beacon"); bc.lathe("RedGlow", [(.3, 0), (.3, .35), (.18, .55), (0, .6)], (2.3, -2, 9.2), seg=12); asset("Chute", [c, bt, fp, bc])

# ================================================================= ORE MACHINE ADD-ONS (bolted to ServerStorage.OreAssets.DropStation, 6.4 x 8.4 x 4.4)
k1 = Part("Body"); k1.lathe("RustIron", [(1.25, 8), (1.25, 8.5), (.95, 9.1), (.95, 11)], (0, 1.2, 0), seg=16); k1.tube("RustIron", [(0, 1.2, 10.8), (0, 1.3, 11.7), (0, 1.9, 12.4), (0, 3, 12.7), (0, 5.5, 12.8)], .95, seg=14)
for p0, r0 in (((0, 1.2, 9.6), (0, 0, 0)), ((0, 4, 12.75), (pi / 2, 0, 0))): k1.lathe("RustIron", [(.95, -.2), (1.2, -.18), (1.2, .18), (.95, .2)], p0, r0, 16)
for s in (-1, 1): k1.beam("RustIron", (s * 2.6, -1.9, 8.2), (s * 2.6, -1.9, 10.9), .24, .24); k1.beam("RustIron", (s * 2.6, -1.9, 10), (s * 2.6, 1.6, 8.3), .18, .18)
k1.plate("ore", 5.6, 2.2, (0, -2.02, 10), (0, .02, 0), .16); k1.box("RustIron", (5.9, .2, 2.5), (0, -1.88, 10), bevel=.04)
k1.box("RustPaint", (1.5, 1.3, 3.5), (4.7, -1.6, 1.75), bevel=.1); k1.box("RustPaint", (1.7, 1.6, .4), (4.7, -1.65, 3.6), (.3, 0, 0), bevel=.08); k1.cyl("RustIron", .62, .16, (4.7, -1.72, 3.82), (.3, 0, 0), 16); k1.plate("hazard", 1.4, .3, (4.7, -2.28, 2.8)); k1.tube("Rubber", [(4.2, -1, 3), (3.8, -.6, 3.6), (3.3, -.4, 3.4)], .13, seg=6)
k2 = Part("Button"); k2.cyl("ButtonRed", .48, .36, (4.7, -1.79, 4.02), (.3, 0, 0), 18, r2=.42, bevel=.05); asset("OreKit", [k1, k2])

allo = [o for v in OBJ.values() for o in v]; 
if "fast" not in sys.argv: bake_ao(allo, 10, 5)
rep = export("/tmp/station.glb"); json.dump({"objs": rep, "off": OFF}, open("/tmp/station.json", "w"))
print("tris", sum(r["tris"] for r in rep.values()), sorted(((r["tris"], k) for k, r in rep.items()), reverse=True)[:8], len(rep))
if "render" in sys.argv:
    out = os.path.join(HERE, "..", "renders"); warm = (1, .62, .3)
    for o in OBJ["Lift"]:  # two leaves half open for the picture
        if "__Gate" in o.name:
            for x in (-6.6, 6.6): d = o.copy(); d.location = Vector((x, 22.2, 0)); bpy.context.scene.collection.objects.link(d)
            o.hide_render = True
    L = [((x, y, 18.6), 2600 if y < 10 else 3600, warm, .3) for x, y, on in LAMPS if on] + [((0, 30, 9.6), 1500, warm, .3)]
    render(out + "/room_wide.png", (0, -39, 7), (0, 19, 9), L, (1100, 720), 24, 22)
    render(out + "/lift_inside.png", (-5, 36.6, 6), (5, 20, 5), L, (1000, 680), 24, 18)
    render(out + "/lift_front.png", (-7, 4, 6), (1, 24, 9), L, (1000, 720), 24, 24)
    render(out + "/chutes.png", (87, -19, 8), (90.5, 0, 6), [((82, -9, 11), 5000, warm, .5), ((106, -9, 10), 4500, (.7, .8, 1), .5)], (1200, 680), 24, 30)
