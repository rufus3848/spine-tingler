"""The expedition headquarters. Origin = middle of the descent shaft, on the floor. Hall: x -34..34, z -34..62, 22 high.
Run: blender --background --python build_hq.py [-- render]. Also writes layout.json (colliders, lights, station anchors)."""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
reset(); R.seed(7); PARTS = []; COL = []; LIGHT = []; ANCH = {}
X, Z0, Z1, H, HOLE = 34, -34, 62, 22, 6
def part(n): p = K(n); PARTS.append(p); return p
def col(s, p, ry=0): COL.append([round(v, 2) for v in (*s, *p, ry)])
def anch(n, p, ry=0): ANCH[n] = [round(v, 2) for v in (*p, ry)]
def light(kind, p): LIGHT.append([kind, *[round(v, 2) for v in p]])
def u(a, b): return R.uniform(a, b)

# ------------------------------------------------------------- shell
fl = part("Floor")
for ix in range(-34, 34, 4):  # worn slabs, 4 studs each, cut round the shaft
    for iz in range(-34, 62, 4):
        x0, x1, z0, z1 = ix, ix + 4, iz, iz + 4
        if x1 > -HOLE and x0 < HOLE and z1 > -HOLE and z0 < HOLE:
            if x0 >= -HOLE and x1 <= HOLE and z0 >= -HOLE and z1 <= HOLE: continue
            for a, b in ((x0, min(x1, -HOLE)), (max(x0, HOLE), x1)):
                if b - a > .05: fl.b("Concrete", (b - a, 1, z1 - z0), ((a + b) / 2, -.5, (z0 + z1) / 2), bevel=.03)
            a, b = max(x0, -HOLE), min(x1, HOLE)
            for c, d in ((z0, min(z1, -HOLE)), (max(z0, HOLE), z1)):
                if b - a > .05 and d - c > .05: fl.b("Concrete", (b - a, 1, d - c), ((a + b) / 2, -.5, (c + d) / 2), bevel=.03)
            continue
        fl.b("Concrete", (3.95, 1, 3.95), (ix + 2, -.5 + u(-.015, .015), iz + 2), bevel=0)
for a, b, c, d in ((-X, -HOLE, Z0, Z1), (HOLE, X, Z0, Z1), (-HOLE, HOLE, Z0, -HOLE), (-HOLE, HOLE, HOLE, Z1)): col((b - a, 2, d - c), ((a + b) / 2, -1, (c + d) / 2))
for s in (-1, 1):  # a steel lip and hazard plates round the shaft
    fl.b("RustIron", (14, .16, 1), (0, .06, s * 6.5)); fl.b("RustIron", (1, .16, 12), (s * 6.5, .06, 0))
    for k in range(3): fl.sign("hazard", 4.4, .7, (-4.6 + k * 4.6, .16, s * 7.5), 0, 90); fl.sign("hazard", 4.4, .7, (s * 7.5, .17, -4.6 + k * 4.6), 90, 90)
for x in (-14, 14):  # drains down the hall
    for z in range(12, 60, 6): fl.b("DarkSteel", (1.1, .06, 5.6), (x, .02, z + 2.8), bevel=.02); [fl.b("Steel", (1, .05, .1), (x, .07, z + .4 + k * .55), bevel=0) for k in range(10)]

wl = part("Walls"); tr = part("Trim")
def wall(x, z, along, length, face):  # panels 6 wide with grooves; along "x"/"z"
    n = int(length / 6); w = length / n
    for k in range(n):
        o = -length / 2 + (k + .5) * w
        for y, h in ((4, 8), (12, 8), (19, 6)):
            s = (w - .12, h - .12, 1.4) if along == "x" else (1.4, h - .12, w - .12)
            p = (x + o, y, z) if along == "x" else (x, y, z + o)
            wl.b("Concrete", s, p, bevel=.1)
    back = (length, H, .5) if along == "x" else (.5, H, length)
    wl.b("DarkSteel", back, (x - face[0] * .75, H / 2, z - face[1] * .75), bevel=0)
wall(-X - .7, 14, "z", 96, (1, 0)); wall(X + .7, 14, "z", 96, (-1, 0)); wall(0, Z0 - .7, "x", 68, (0, 1)); wall(0, Z1 + .7, "x", 68, (0, -1))
for s in (-1, 1): col((2, H, 98), (s * (X + 1), H / 2, 14))
col((70, H, 2), (0, H / 2, Z0 - 1)); col((70, H, 2), (0, H / 2, Z1 + 1)); col((70, 2, 98), (0, H + 1, 14))
for s in (-1, 1):  # skirting, a painted band, cable trays and pipes along both long walls
    x = s * X
    tr.b("RustPaint", (.3, 1.2, 95), (x - s * .1, .6, 14), bevel=.05); tr.b("PaintRed", (.12, .35, 95), (x - s * .03, 11.4, 14), bevel=.02)
    tr.b("Steel", (1.6, .12, 94), (x - s * 1, 16, 14), bevel=.02); tr.b("Steel", (.1, .5, 94), (x - s * 1.8, 16.25, 14), bevel=.02)
    for k in range(5): tr.t("Rubber", [(x - s * (.4 + k * .28), 16.2 + .1 * math.sin(z * .4 + k), z) for z in range(-32, 61, 6)], .1, 5)
    for k, (y, r) in enumerate(((18, .55), (19.4, .32), (20.3, .32))):
        tr.t("RustIron", [(x - s * .9, y, Z0), (x - s * .9, y, Z1)], r, 10)
        for z in range(-30, 60, 12): tr.c("RustIron", r * 1.35, .5, (x - s * .9, y, z + k * 2), "z", 10); tr.b("DarkSteel", (1.4, .16, .3), (x - s * .5, y - r, z + 5), bevel=.02)

ce = part("Ceiling")
for ix in range(-34, 34, 17):
    for iz in range(-34, 62, 12): ce.b("Concrete", (16.8, 1, 11.8), (ix + 8.5, H + .5, iz + 6), bevel=.08)
for z in range(-28, 62, 12): ce.i("RustIron", (-X, H - .9, z), (X, H - .9, z), 1.2, 1.7, .22)
for x in (-17, 17): ce.i("RustIron", (x, H - 2.3, Z0), (x, H - 2.3, Z1), .9, 1.1, .18)
for a, b in ((-26, .0), (24, 0)):  # square ducts with ribs and grilles
    for z in range(-32, 60, 8): ce.b("Steel", (3.2, 2.2, 7.9), (a, H - 3.6, z + 4), bevel=.08); ce.b("DarkSteel", (3.5, 2.5, .3), (a, H - 3.6, z), bevel=.03)
    for z in (-16, 16, 40): ce.b("Black", (2.2, .12, 3), (a, H - 4.72, z + 4), bevel=0); [ce.b("Steel", (2.2, .1, .12), (a, H - 4.8, z + 2.8 + k * .5), rx=30, bevel=0) for k in range(6)]
for x in (-9, -7.8, 8.4): ce.t("RustIron", [(x, H - 1.9, Z0), (x, H - 1.9, 18), (x + .8, H - 2.4, 20), (x + .8, H - 2.4, Z1)], .28, 8)
for k in range(9): z = u(-30, 58); x = u(-30, 30); ce.t("Rubber", [(x, H - 1, z), (x + u(-2, 2), H - u(2, 4), z + u(2, 4)), (x + u(-1, 1), H - 1.2, z + u(6, 9))], .09, 5)

co = part("Columns")
for x in (-17, 17):
    for z in (-7, 10, 54):
        co.i("RustIron", (x, 0, z), (x, H - 2.6, z), 1.3, 1.3, .22); co.b("Concrete", (2.6, 1.6, 2.6), (x, .8, z), bevel=.15); co.sign("hazard", 1.3, .7, (x, 4.6, z - .74), 0); co.b("RustIron", (2, .3, 2), (x, H - 2.7, z))
        co.bolts("DarkSteel", [V(x + a, 1.65, z + b) for a in (-.8, .8) for b in (-.8, .8)], .14, (0, 0, 0)); col((1.8, H, 1.8), (x, H / 2, z))

# ------------------------------------------------------------- the shaft: gantry, winch, hook, and a fence that sinks into the floor
ga = part("Gantry")
ga.i("RustPaint", (-17, 18.4, 0), (17, 18.4, 0), 1.3, 1.9, .24)
for x in (-17, 17): ga.i("RustIron", (x, 18, -10), (x, 18, 10), 1, 1.4, .2)
ga.b("RustPaint", (4.4, 1.9, 3), (0, 16.6, 0), bevel=.2); ga.c("RustIron", .95, 3.6, (0, 15.6, 0), "x", 16)
for k in range(11): ga.c("Steel", 1.04, .14, (-1.5 + k * .3, 15.6, 0), "x", 14)
for x in (-.5, .5): ga.r("DarkSteel", (x, 15, .5), (x * .4, 12.4, .3), .07, 6)
ga.b("Yellow", (1.3, 1.3, .7), (0, 12, .3), bevel=.15); ga.t("DarkSteel", [(0, 11.4, .3), (0, 10.8, .3), (.45, 10.3, .3), (.35, 9.8, .3), (-.1, 9.65, .3), (-.42, 9.95, .3)], .13, 8)
fe = part("Fence")
for s in (-1, 1):
    for k in range(5): q = -8.4 + k * 4.2; fe.b("RustPaint", (.35, 3.8, .35), (q, 1.9, s * 8.4)); fe.b("RustPaint", (.35, 3.8, .35), (s * 8.4, 1.9, q))
    for y in (.8, 2.2, 3.6): fe.r("Yellow" if y > 3 else "RustIron", (-8.4, y, s * 8.4), (8.4, y, s * 8.4), .13, 7); fe.r("Yellow" if y > 3 else "RustIron", (s * 8.4, y, -8.4), (s * 8.4, y, 8.4), .13, 7)
fe.sign("danger", 3, 1.5, (0, 2.6, 8.62), 180); fe.sign("danger", 3, 1.5, (0, 2.6, -8.62), 0)

# ------------------------------------------------------------- A. class bays, left wall
cb = part("ClassBays")
for i in range(5):
    z = 15 + i * 8; x = -X
    cb.b("DarkSteel", (.3, 11, 7), (x + .4, 5.5, z)); cb.b("RustPaint", (6, .7, 7.2), (x + 3, .35, z), bevel=.1)
    for s in (-1, 1): cb.b("RustPaint", (5.4, 11, .3), (x + 2.8, 5.5, z + s * 3.6), bevel=.05); cb.i("RustIron", (x + 5.6, 0, z + s * 3.6), (x + 5.6, 11.4, z + s * 3.6), .5, .5, .1)
    cb.b("RustPaint", (5.8, .4, 7.4), (x + 2.9, 11.2, z)); cb.b("DarkSteel", (.5, 2, 7.2), (x + 5.7, 11.7, z), bevel=.08)
    cb.b("Glow", (.3, .14, 5.6), (x + 5, 10.9, z), bevel=.03); cb.r("Steel", (x + .9, 8.7, z - 3.3), (x + .9, 8.7, z + 3.3), .08, 6)
    for k in range(3): kz = z - 2.8 + k * .5; cb.r("DarkSteel", (x + .9, 8.7, kz), (x + .9, 8.4, kz), .03, 4)
    cb.b("DarkSteel", (.3, 3.4, 2.7), (x + 6.05, 5.1, z + 3.05 + .85), bevel=.05)  # the info screen's frame, on the post between two bays
    col((6, .7, 7.4), (x + 3, .35, z)); col((5.8, 11, .5), (x + 2.9, 5.5, z + 3.6)); 
    anch(f"Class{i + 1}", (x + 2.7, .7, z), 90); anch(f"ClassPlate{i + 1}", (x + 5.98, 11.7, z), 90); anch(f"ClassScreen{i + 1}", (x + 6.24, 5.1, z + 3.9), 90); light("bay", (x + 4.6, 10.2, z))
col((5.8, 11, .5), (-X + 2.9, 5.5, 11.4))

# ------------------------------------------------------------- B. equipment cabinets, right wall
eq = part("Cabinets")
for i in range(6):
    z = 12.5 + i * 7; x = X
    eq.b("RustPaint", (4.6, 3, 6.4), (x - 2.3, 1.5, z), bevel=.12); eq.b("DarkSteel", (4.8, .25, 6.6), (x - 2.4, 3.1, z)); eq.b("DarkSteel", (.3, 6, 6.4), (x - .3, 6.2, z))
    for s in (-1, 1): eq.b("RustIron", (.35, 6, .35), (x - 4.5, 6.2, z + s * 3.05)); eq.b("DarkSteel", (4.4, 6, .14), (x - 2.3, 6.2, z + s * 3.1), bevel=.02)
    eq.b("RustPaint", (4.8, 1.5, 6.6), (x - 2.4, 9.8, z), bevel=.1); eq.b("Glow", (.3, .12, 5), (x - 3.6, 9, z), bevel=.02); eq.b("Cork", (.1, 5, 5.6), (x - .5, 6.2, z), bevel=0)
    for s in (-1, 1): eq.b("Steel", (.1, 2.2, 2.9), (x - 4.64, 1.6, z + s * 1.55), bevel=.03); eq.b("DarkSteel", (.2, .7, .16), (x - 4.74, 1.7, z + s * .35), bevel=.03)
    for k in range(3): eq.b("Paper", (.04, u(.7, 1.1), u(.6, .9)), (x - .58, u(5.4, 8), z - 2.2 + k * 2.1), rx=u(-6, 6), bevel=0)
    col((4.8, 10.4, 6.6), (x - 2.4, 5.2, z))
    anch(f"Gear{i + 1}", (x - 2.6, 3.24, z), -90); anch(f"GearPlate{i + 1}", (x - 4.84, 9.8, z), -90); anch(f"GearScreen{i + 1}", (x - .62, 6.9, z), -90); light("cabinet", (x - 3.4, 8.6, z))

# ------------------------------------------------------------- C. the quartermaster's shop, far right corner
sh = part("Shop")
sh.b("RottenWood", (19, .4, 3), (23.5, 3.7, -15), bevel=.08); col((19, 4, 3), (23.5, 2, -15))
for k in range(9): sh.b("RustPaint", (2.05, 3.5, .3), (15 + k * 2.12, 1.75, -13.8), bevel=.05)
for x in (14.2, 20, 26, 33): sh.i("RustIron", (x, 0, -15), (x, 12, -15), .5, .5, .1)
sh.b("RustPaint", (19.6, 1.8, .5), (23.7, 11.6, -14.9), bevel=.1); sh.b("DarkSteel", (19, .3, .3), (23.5, 7.8, -15))
for k in range(20): sh.r("Steel", (14.6 + k * .97, 7.8, -15), (14.6 + k * .97, 10.7, -15), .05, 5)
for k in range(4): sh.r("Steel", (14.2, 8.2 + k * .75, -15), (33, 8.2 + k * .75, -15), .05, 5)
for s in (0, 1): sh.b("DarkSteel", (.3, 3.4, 3), (14.2, 6 + 0, -15 - s * .1), bevel=.04)
for r in range(3):  # stock: shelves behind the counter
    y = 2.4 + r * 3.1; sh.b("Steel", (18.5, .2, 3), (23.6, y, -31.6), bevel=.03)
    for k in range(12):
        w, h = u(.8, 1.3), u(.7, 1.8); m = R.choice(["Cork", "PaintGreen", "DarkSteel", "Canvas", "RottenWood", "PaintRed", "Steel"]); x = 15.3 + k * 1.5
        if R.random() < .72: sh.b(m, (w, h, u(1, 2)), (x, y + .1 + h / 2, -31.6 + u(-.3, .3)), ry=u(-9, 9), bevel=.05)
        else: sh.c(m, w * .4, h, (x, y + .1 + h / 2, -31.4), seg=10)
for x in (14.4, 20.5, 26.6, 32.8): sh.b("RustIron", (.25, 10, .25), (x, 5, -30.2)); sh.b("RustIron", (.25, 10, .25), (x, 5, -33.2))
col((19.4, 10, 3.6), (23.7, 5, -32)); col((.6, 11, 18), (14, 5.5, -24.6))
for k in range(8): sh.r("Steel", (14, .2, -16.6 - k * 2.2), (14, 10.8, -16.6 - k * 2.2), .06, 5)
for y in (.3, 3.4, 7, 10.7): sh.r("RustIron", (14, y, -15), (14, y, -34), .11, 6)
sh.b("DarkSteel", (2.4, 1.3, 1.8), (18, 4.5, -15.3), bevel=.12); sh.b("Steel", (2.2, .5, 1.1), (18, 5.3, -15.6), rx=20, bevel=.05); [sh.c("Ivory", .09, .1, (17.3 + a * .35, 5.3 - b * .12, -14.95 + b * .22), seg=7) for a in range(5) for b in range(3)]
sh.b("DarkSteel", (4.2, 2.8, .3), (26.8, 5.7, -15.2), bevel=.06); sh.b("DarkSteel", (.5, .6, .5), (26.8, 4.2, -15.2)); sh.b("DarkSteel", (2, .12, 1.2), (26.8, 3.98, -15.2))
sh.c("Brass", .3, .12, (21, 3.98, -14.2)); sh.o("Brass", .24, (21, 4.08, -14.2), 2, (1, .8, 1)); sh.b("Paper", (1.6, .05, 1.1), (23, 3.94, -14.6), ry=12, bevel=0); sh.b("Cork", (1.5, 1, 1.2), (31, 4.4, -15.2), ry=-14)
anch("Shop", (23.5, 4, -13.4), 180); anch("ShopSign", (23.7, 11.6, -14.6), 180); anch("ShopScreen", (26.8, 5.7, -15.02), 180); light("work", (19, 10.5, -13)); light("work", (28, 10.5, -13)); light("dim", (23.5, 9, -25))

# ------------------------------------------------------------- D. briefing table and the ready terminal; E. the objective board
br = part("Briefing")
br.b("RottenWood", (13, .45, 6.4), (-20, 3.1, -14), bevel=.1); col((13, 3.4, 6.4), (-20, 1.7, -14))
for a in (-5.8, 5.8):
    for b in (-2.6, 2.6): br.b("RustIron", (.5, 3, .5), (-20 + a, 1.5, -14 + b))
br.b("RustIron", (12, .3, .3), (-20, .7, -14)); br.b("Paper", (7.6, .05, 4.6), (-21.6, 3.36, -14), ry=3, bevel=0)
for k in range(26):  # a survey of the tunnels, drawn on the map
    a, b = u(-24.6, -18.6), u(-15.8, -12.2); br.b("Black" if k % 5 else "PaintRed", (u(.3, 1.6), .02, .06), (a, 3.4, b), ry=R.choice([0, 90, 0, 90, 45]), bevel=0)
br.c("PaintRed", .1, .5, (-22.4, 3.6, -13.4), seg=6); br.c("PaintRed", .1, .5, (-20.4, 3.6, -14.9), seg=6)
br.b("PaintGreen", (3.4, 2.6, 1.8), (-15.6, 4.65, -14.6), bevel=.14); br.b("DarkSteel", (2.4, 1.6, .1), (-15.6, 4.9, -13.68), bevel=.04); br.b("DarkSteel", (3.2, .3, 1.4), (-15.6, 3.5, -12.9), rx=8)
[br.b("Ivory", (.2, .1, .2), (-16.9 + a * .29, 3.7 - b * .05, -13.4 + b * .3), bevel=.02) for a in range(10) for b in range(4)]
br.b("ButtonRed", (.7, .35, .7), (-13.9, 3.55, -12.6), bevel=.12); br.t("Rubber", [(-15, 3.6, -15.6), (-14, 3, -17.2), (-13, .3, -18), (-9, .15, -21), (-8, .15, -33)], .1, 6)
for x, z, a in ((-26, -9.4, 20), (-19, -9, -12), (-12, -18.6, 160)):  # chairs
    c = math.cos(math.radians(a)); s_ = math.sin(math.radians(a))
    def q(lx, y, lz): return (x + lx * c + lz * s_, y, z - lx * s_ + lz * c)
    br.b("Leather", (1.9, .25, 1.8), q(0, 1.9, 0), a); br.b("Leather", (1.9, 1.6, .2), q(0, 3.4, .9), a, rx=6)
    for lx in (-.8, .8):
        for lz in (-.75, .85): br.r("Steel", q(lx, 0, lz), q(lx, 1.9 if lz < 0 else 4.1, lz), .08, 6)
bd = part("Board")
bd.b("DarkSteel", (24, 12.4, .5), (-20, 8.2, Z0 + .4), bevel=.1); bd.b("Cork", (23, 11.4, .1), (-20, 8.2, Z0 + .7), bevel=0)
for s in (-1, 1): bd.b("RustPaint", (.7, 13, .9), (-20 + s * 12.1, 8.2, Z0 + .5)); bd.b("RustPaint", (25, .7, .9), (-20, 8.2 + s * 6.3, Z0 + .5))
for x in (-28, -20, -12): bd.r("DarkSteel", (x, 15.2, Z0 + .5), (x, 16, Z0 + 2.6), .1, 6); bd.l("RustPaint", [(.15, .5), (.4, .3), (.9, -.4), (.8, -.4), (.35, .2)], (x, 15.8, Z0 + 2.8), seg=14); bd.o("Glow", .3, (x, 15.5, Z0 + 2.8)); light("board", (x, 15.2, Z0 + 3.2))
anch("Board", (-20, 8.2, Z0 + .82), 180); anch("Ready", (-15.6, 4.2, -12.6), 180); anch("ReadyScreen", (-15.6, 4.9, -13.6), 180); light("work", (-20, 11, -13))
br.r("DarkSteel", (-20, H - 2, -14), (-20, 12.4, -14), .07, 5); br.l("RustPaint", [(.2, .9), (.5, .6), (1.9, -.4), (1.8, -.5), (.4, .4)], (-20, 11.8, -14), seg=18); br.o("Glow", .42, (-20, 11.4, -14))
# the team's roster screen, beside the board
bd.b("DarkSteel", (9.4, 7.4, .5), (0, 7, Z0 + .4), bevel=.1); bd.b("RustPaint", (10, .5, .8), (0, 11, Z0 + .5)); anch("Roster", (0, 7, Z0 + .72), 180); light("board", (0, 12, Z0 + 4))

# ------------------------------------------------------------- the way in: a blast door that never opens, coffin racks both sides
dr = part("Entrance")
dr.b("RustIron", (18, 15, .8), (0, 7.5, Z1 - .2), bevel=.12); dr.b("RustPaint", (15, 13, 1.2), (0, 6.6, Z1 - .7), bevel=.2)
for s in (-1, 1):
    for k in range(3): dr.b("RustIron", (6.4, .8, .5), (s * 3.6, 2.4 + k * 4.2, Z1 - 1.5), bevel=.1)
    dr.b("RustIron", (1.4, 15, 1.8), (s * 8.7, 7.5, Z1 - .9), bevel=.12); dr.sign("hazard", 12, .8, (s * 8.7, 7, Z1 - 1.86), 0, 0) if False else None
dr.l("Steel", [(1.9, .2), (2.1, 0), (1.9, -.2), (1.7, 0)], (0, 6.6, Z1 - 1.7), "z", 22); [dr.r("Steel", (0, 6.6, Z1 - 1.7), (1.9 * math.cos(k * pi / 3), 6.6 + 1.9 * math.sin(k * pi / 3), Z1 - 1.7), .12, 6) for k in range(6)]
dr.sign("hazard", 14, .9, (0, 13.6, Z1 - 1.4), 0); dr.sign("grim", 6, 2.2, (0, 15.8, Z1 - .5), 0); col((19, 15, 2.6), (0, 7.5, Z1 - .8))
for i, (x, z, a) in enumerate(((-28, 57, 90), (-20.6, 57, 90), (28, 57, 90), (20.6, 57, 90), (-11.4, 57.6, 0), (11.4, 57.6, 0))): anch(f"Coffin{i + 1}", (x, 0, z), a)
light("lamp", (0, 17, 56)); light("red", (0, 16.8, 58))

# ------------------------------------------------------------- clutter
cl = part("Clutter")
def crate(x, z, s, a=0, y=0):
    cl.b("RottenWood", (s, s * .8, s), (x, y + s * .4, z), a, bevel=.05)
    for k in (.06, .74): cl.b("RustIron", (s + .06, .1, s + .06), (x, y + s * k, z), a, bevel=.01)
    if y == 0: col((s, s * .8, s), (x, s * .4, z), a)
def barrel(x, z, m="RustPaint"): cl.c(m, 1.1, 3.2, (x, 1.6, z), seg=14, bevel=.08); [cl.c("RustIron", 1.16, .12, (x, y, z), seg=14) for y in (.5, 1.6, 2.7)]; col((2, 3.2, 2), (x, 1.6, z))
def cabinet(x, z, a, n=1):
    c = math.cos(math.radians(a)); s_ = math.sin(math.radians(a))
    for k in range(n):
        ox = k * 2.1; px, pz = x + ox * c, z - ox * s_; cl.b("PaintGreen", (2, 5.4, 2.2), (px, 2.7, pz), a, bevel=.05); col((2, 5.4, 2.2), (px, 2.7, pz), a)
        for d in range(4): cl.b("Steel" if (k + d) % 5 else "RustPaint", (1.8, 1.16, .1), (px - 1.13 * s_, .75 + d * 1.28, pz - 1.13 * c), a, bevel=.02); cl.b("DarkSteel", (.6, .12, .14), (px - 1.22 * s_, 1 + d * 1.28, pz - 1.22 * c), a, bevel=0)
crate(-31, 5, 3, 8); crate(-31.4, 5, 2, -14, 2.4); crate(-28, 7.4, 2.2, 30); crate(31, 5, 3.2, -6); crate(28.4, 3.6, 2.1, 22); crate(11, -30, 3, 12); crate(8.4, -31.4, 2.2, -20); barrel(31.5, 1.6); barrel(31.6, -1.2, "PaintRed"); barrel(29.4, -.4, "PaintGreen"); barrel(-32, .8, "PaintRed"); barrel(-32.2, -1.8)
cabinet(-32.4, -6, -90, 3); cabinet(32.6, -8.4, 90, 2); cabinet(-8.6, -32.4, 180, 1)
# a radio and monitor desk against the left wall by the briefing
cl.b("DarkSteel", (3, .3, 10), (-32.2, 3.2, -22), bevel=.05); col((3, 7, 10), (-32.4, 3.5, -22)); [cl.b("RustIron", (.3, 3.1, .3), (-31, 1.55, -22 + s * 4.7)) for s in (-1, 1)]
for k in range(3): z = -25 + k * 3; cl.b("PaintGreen", (2, 2.2, 2.4), (-32.6, 4.45, z), ry=u(-6, 6), bevel=.12); cl.b("Screen", (.08, 1.4, 1.7), (-31.55, 4.6, z), bevel=.03); cl.b("PaintGreen", (1.8, 1.7, 2.3), (-32.8, 6.4, z + .2), bevel=.12); [cl.c("Ivory", .13, .14, (-31.86, 6.1 + a * .45, z - .5 + b * .5), "x", 8) for a in range(2) for b in range(4)]
cl.b("RottenWood", (.3, 6, 9), (-33.8, 10.5, -6), bevel=.05); cl.b("Cork", (.1, 5.4, 8.4), (-33.62, 10.5, -6), bevel=0); [cl.b(R.choice(["Paper", "Paper", "White", "Yellow"]), (.03, u(.9, 1.5), u(.7, 1.2)), (-33.54, u(8.7, 12.2), -9.4 + k * .75), rx=u(-9, 9), bevel=0) for k in range(10)]
cl.t("PaintRed", [(-33.5, 12, -8.8), (-33.5, 9.6, -6.4), (-33.5, 11.6, -4), (-33.5, 9.2, -2.8)], .025, 4)
cl.b("PaintRed", (1, 2.6, 1.6), (33.3, 5, 4.4), bevel=.08); cl.c("PaintRed", .42, 2.2, (32.8, 4.9, 7.2), seg=12); cl.c("Black", .16, .5, (32.8, 6.2, 7.2), seg=8)
for z in (-24, 0, 24, 48):  # the hanging lamps down the middle
    for x in (-9, 9):
        cl.r("DarkSteel", (x, H - 1.5, z), (x, 17.4, z), .06, 5); cl.l("RustPaint", [(.2, .9), (.5, .6), (1.7, -.2), (1.6, -.3), (.4, .4)], (x, 16.8, z), seg=18); cl.o("Glow", .4, (x, 16.5, z)); light("lamp", (x, 16, z))
for x, z in ((-33, 8), (33, 52), (-33, 54), (13, -33.2), (-33, -30), (33, -10)): cl.c("DarkSteel", .5, .4, (x, 14, z), seg=12); cl.o("RedGlow", .42, (x, 14.4, z), 2, (1, 1.2, 1)); [cl.r("DarkSteel", (x + .5 * math.cos(k * pi / 3), 14, z + .5 * math.sin(k * pi / 3)), (x, 15.1, z), .04, 4) for k in range(6)]; light("red", (x * .97, 14.4, z * .985))
for k in range(26): cl.b("Paper", (.9, .02, 1.2), (u(-30, -8), .03, u(-30, -8)), ry=u(0, 180), bevel=0) if k < 16 else cl.o("Concrete", u(.12, .4), (u(-32, 32), .08, u(-32, 60)), 1, rough=.4, smooth=False)

objs = [o for p in PARTS for o in p.finish("HQ", Vector((0, 0, 0)))]
json.dump({"colliders": COL, "lights": LIGHT, "anchors": ANCH}, open(os.path.join(OUT, "layout.json"), "w"))
if RENDER:
    L = [((-l[1], l[3], l[2]), {"lamp": 2600, "work": 1500, "bay": 500, "cabinet": 380, "board": 700, "dim": 500, "red": 260}[l[0]], (1, .1, .06) if l[0] == "red" else (1, .84, .64), .4) for l in LIGHT]
    VIEWS = {"hall": (V(4, 9, 58), V(-2, 6, -10), 20), "stations": (V(6, 13, -4), V(-24, 5, 34), 20), "briefing": (V(-4, 9, 8), V(-14, 6, -34), 20), "shop": (V(4, 8, 8), V(26, 5, -18), 22)}
    for n, (c, l, lens) in VIEWS.items():  # (name one after "render" to draw just that one)
        if n in sys.argv or not any(v in sys.argv for v in VIEWS): render(OUT + f"/renders/{n}.png", c, l, L, (900, 520), 10, lens)
else:
    bake_ao(objs, 8, 4); finish_all("hq")
