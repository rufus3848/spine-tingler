"""Coffins (3 designs, pre-fractured lids) and the coffin loot (10 pieces) + their inventory icons."""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
reset(); T = math.tau; OBJ = {}
def asset(name, off, parts):
    for p in parts: OBJ.setdefault(name, []).extend(p.finish(name, Vector(off)))

# ---------------------------------------------------------------- coffins: long along Y, foot to -Y, floor at z 0
W, L, HH = 3.4, 7.6, 2.5
def lid(mat, thick, wide, long, seedcuts, extra=None):
    out = []
    for i, c in enumerate(split_solid((wide, long, thick), seedcuts)):
        o = Vector((R.random() * 99, 0, 0))
        for v in c.verts:
            v.co += noise.noise_vector(v.co * 1.1 + o * 0) * .05
            if v.co.z > thick * .3:  # slightly domed top
                v.co.z += (1 - (2 * v.co.x / wide) ** 2) * .28
        p = Part(f"Lid{i+1}"); p.add(mat, c, Matrix.Translation((0, 0, HH + thick / 2)), grain=1 if mat == "RottenWood" else None); out.append(p)
    return out
CUTS = [((0, 1.35, 0), (.35, 1, .1)), ((0, -1.1, 0), (-.28, 1, -.12)), ((.1, 0, 0), (1, .22, .05)), ((0, 3, 0), (.9, 1, 0)), ((0, -3, 0), (-.7, 1, 0))]
def chain(p, pts, r=.1):
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        a, b = Vector(a), Vector(b); m = (a + b) / 2; d = (b - a).normalized(); s = d.cross(Vector((0, 0, 1)) if abs(d.z) < .9 else Vector((1, 0, 0))).normalized()
        if i % 2: s = d.cross(s)
        ln = (b - a).length * .72
        p.tube("RustIron", [m + d * math.cos(k * T / 10) * ln + s * math.sin(k * T / 10) * r * 1.9 for k in range(10)], r * .62, seg=5, closed=True, ref=(0, 1, 0))
def padlock(p, at):
    x, y, z = at
    p.box("RustIron", (.34, .85, .75), (x, y, z), bevel=.1); p.tube("RustIron", [(x, y + .28 * math.cos(a), z + .35 + .42 * math.sin(a)) for a in [k * math.pi / 8 for k in range(9)]], .08, seg=6)
    p.cyl("RustIron", .12, .1, (x - .2, y, z - .05), (0, math.pi / 2, 0), seg=8)
def wrap(y):  # a chain over the lid, side to side
    top = HH + .95; pts = []
    for t in [i / 22 for i in range(23)]:
        a = math.pi * t; x = -math.cos(a) * (W / 2 + .16); z = .25 + min(1, math.sin(a) * 2.2) * (top - .25 + .12 * math.sin(a)); pts.append((x, y + .08 * math.sin(t * 9), z))
    return pts

def base_stone():
    b = Part("Body"); m = "TombStone"
    for sx in (-1, 1): b.box(m, (.45, L, HH - .4), (sx * (W / 2 - .22), 0, HH / 2 + .2), rough=.05, cuts=3)
    for sy in (-1, 1): b.box(m, (W, .45, HH - .4), (0, sy * (L / 2 - .22), HH / 2 + .2), rough=.05, cuts=3)
    b.box(m, (W + .5, L + .5, .45), (0, 0, .22), bevel=.12); b.box(m, (W + .25, L + .25, .22), (0, 0, .55), bevel=.08); b.box(m, (W - .6, L - .6, .2), (0, 0, .62), bevel=0)
    for sx in (-1, 1):  # blind arches, roundels and worn script along both sides
        for k in range(4):
            y = -2.7 + k * 1.8; x = sx * (W / 2 + .03)
            for s2 in (-1, 1): b.box(m, (.16, .16, 1.25), (x, y + s2 * .62, 1.3), bevel=.04)
            b.tube(m, [(x, y + .62 * math.cos(a), 1.92 + .34 * math.sin(a)) for a in [j * math.pi / 8 for j in range(9)]], .1, seg=5)
            b.lathe(m, [(.3, 0), (.3, .06), (.2, .1), (.12, .05), (0, .12)], (x, y, 1.35), (0, sx * math.pi / 2, 0), seg=10)
        for k in range(26): b.box("RustIron", (.03, R.uniform(.06, .16), R.uniform(.04, .16)), (sx * (W / 2 + .13), -3.3 + k * .26, .86), bevel=0)
    for c in ((1, 1), (1, -1), (-1, 1), (-1, -1)): b.box(m, (.6, .6, HH + .02), (c[0] * W / 2, c[1] * L / 2, HH / 2 + .02), bevel=.14)
    return b
def base_wood(metal=False):
    b = Part("Body"); m = "RottenWood"; w2, n = W / 2, 5
    for sx in (-1, 1):
        for k in range(3): b.box(m, (.24, L - R.uniform(0, .25), .66), (sx * (w2 - .12 - .04 * R.random()), R.uniform(-.06, .06), .72 + k * .68), (R.uniform(-.008, .008), R.uniform(-.03, .03), 0), bevel=.05)
    for sy in (-1, 1):
        for k in range(3): b.box(m, (W - .3, .24, .66), (0, sy * (L / 2 - .14), .72 + k * .68), (0, R.uniform(-.02, .02), 0), bevel=.05)
    b.box(m, (W - .4, L - .4, .2), (0, 0, .42), bevel=0)
    for y in (-2.7, 0, 2.7): b.box(m, (W + .3, .5, .34), (0, y, .17), bevel=.07)
    for y in ((-2.9, -1, 1, 2.9) if metal else (-2.7, 2.7)):  # iron bands, studs
        for sx in (-1, 1):
            b.box("RustIron", (.1, .42, HH - .15), (sx * (w2 + .04), y, HH / 2 + .1), bevel=.03); b.bolts("RustIron", [(sx * (w2 + .11), y + o, z) for o in (-.12, .12) for z in (.5, 1.2, 1.9)], .06, (0, math.pi / 2, 0))
    for sx in (-1, 1):
        for y in (-1.8, 1.8): b.tube("RustIron", [(sx * (w2 + .18 + .22 * math.sin(a)), y + .42 * math.cos(a), 1.5 - .3 * math.sin(a)) for a in [j * math.pi / 8 for j in range(9)]], .06, seg=6)
    for c in ((1, 1), (1, -1), (-1, 1), (-1, -1)): b.box("RustIron", (.34, .34, HH - .1), (c[0] * (w2 - .02), c[1] * (L / 2 - .05), HH / 2 + .08), bevel=.06)
    if metal:
        for sy in (-1, 1): b.lathe("RustIron", [(.55, 0), (.55, .08), (.4, .16), (.34, .08), (0, .2)], (0, sy * (L / 2 + .0), 1.35), (-sy * math.pi / 2, 0, 0), seg=14)
    return b
def deco_lid(parts, kind):
    """carving / ironwork that rides on the big middle chunks"""
    big = sorted(parts, key=lambda p: -sum(f.calc_area() for b in p.bms.values() for f in b.faces))[:2]
    for p in big:
        b = next(iter(p.bms.values())); c = sum((v.co for v in b.verts), Vector()) / len(b.verts)
        if kind == "stone":
            p.box("TombStone", (.34, 1.5, .16), (c.x, c.y, HH + .84), bevel=.05); p.box("TombStone", (.95, .32, .16), (c.x, c.y + .3, HH + .84), bevel=.05)
        else: p.box("RustIron", (1.0, .34, .1), (c.x, c.y, HH + .74), bevel=.03); p.bolts("RustIron", [(c.x + o, c.y, HH + .81) for o in (-.35, .35)], .07, (0, 0, 0))
def rubble_in(p, mat):
    for _ in range(9): p.ico("Concrete", R.uniform(.12, .3), (R.uniform(-1, 1), R.uniform(-3, 3), .78), 1, (1, 1, .5), .3, False)
    return p
for i, (nm, bfn, mat, th) in enumerate((("CoffinStone", base_stone, "TombStone", .55), ("CoffinWood", base_wood, "RottenWood", .4), ("CoffinIron", lambda: base_wood(True), "RottenWood", .46))):
    R.seed(20 + i); cuts = [((c[0] + R.uniform(-.2, .2), c[1] + R.uniform(-.3, .3), 0), n) for c, n in CUTS]
    ls = lid(mat, th, W + .35, L + .35, cuts); deco_lid(ls, "stone" if i == 0 else "wood")
    ch = Part("Chain"); [chain(ch, wrap(y)) for y in ((-1.9, 1.9) if i != 1 else (0.2,))]
    lk = Part("Lock"); padlock(lk, (-W / 2 - .38, -1.9 if i != 1 else .2, 1.5))
    asset(nm, (i * 10, 0, 0), [rubble_in(bfn(), mat), ch, lk] + ls)

# ---------------------------------------------------------------- loot (about 1-1.5 studs: readable in the hand and on the floor)
def ring(p, r, t, at=(0, 0, 0), mat="OldGold", up=False, seg=28, squash=1):
    f = (lambda a: (at[0] + r * math.cos(a), at[1], at[2] + r * math.sin(a))) if up else (lambda a: (at[0] + r * math.cos(a), at[1] + r * math.sin(a), at[2]))
    p.tube(mat, [f(k * T / seg) for k in range(seg)], t, seg=8, closed=True, squash=squash, ref=(0, 1, 0) if up else (0, 0, 1))
def gem(p, mat, r, at, rot=(0, 0, 0), sc=1): p.lathe(mat, [(0, -r * .9), (r * .95, -r * .12), (r, 0), (r * .62, r * .42), (0, r * .42)], at, rot, seg=8, smooth=False)
def claws(p, r, at, n=4):
    for k in range(n): a = k * T / n + .4; p.rod("OldGold", (at[0] + r * .5 * math.cos(a), at[1] + r * .5 * math.sin(a), at[2] - r * .7), (at[0] + r * .98 * math.cos(a), at[1] + r * .98 * math.sin(a), at[2] + r * .2), r * .1, 5)
LOOT = {}
def loot(name):
    def deco(f): p = Part("Item"); f(p); LOOT[name] = p
    return deco
@loot("Ring")
def _(p):
    ring(p, .42, .085, (0, 0, .5), up=True, squash=1.5); p.box("OldGold", (.42, .36, .1), (0, 0, .97), bevel=.04); gem(p, "Gem_red", .2, (0, 0, 1.12)); claws(p, .2, (0, 0, 1.12))
    for s in (-1, 1): p.ico("OldGold", .07, (s * .26, 0, .93), 1)
@loot("SignetRing")
def _(p):
    ring(p, .42, .1, (0, 0, .5), up=True, squash=1.6); p.cyl("OldGold", .3, .14, (0, 0, .98), seg=16, bevel=.03); p.cyl("OldGold", .2, .05, (0, 0, 1.06), seg=12)
    p.box("RustIron", (.06, .26, .03), (0, 0, 1.09), bevel=0); p.box("RustIron", (.2, .06, .03), (0, .03, 1.09), bevel=0)
@loot("Necklace")
def _(p):
    n = 34
    for k in range(n):
        a = k * T / n; e = (.72 * math.cos(a), .9 * math.sin(a) + (.12 if math.sin(a) < -.8 else 0), .1 + .03 * math.sin(a * 5)); p.ico("OldGold", .075 if k % 4 else .1, e, 1, rough=.05)
    p.lathe("OldGold", [(.0, 0), (.34, 0), (.36, .06), (.26, .1)], (0, -1.12, .06), seg=16); gem(p, "Gem_green", .23, (0, -1.12, .2)); claws(p, .25, (0, -1.12, .2), 6)
    for s in (-1, 1): gem(p, "Gem_green", .1, (s * .38, -.93, .16)); p.ico("OldGold", .09, (s * .2, -1.45, .1), 1)
@loot("Bracelet")
def _(p):
    for k in range(12):
        a = k * T / 12; p.box("OldGold", (.12, .3, .42), (.62 * math.cos(a), .62 * math.sin(a), .25), (0, 0, a), bevel=.04)
        if k % 2: p.ico("Gem_blue", .08, (.7 * math.cos(a), .7 * math.sin(a), .25), 1, smooth=False)
        else: p.cyl("OldGold", .07, .05, (.69 * math.cos(a), .69 * math.sin(a), .25), (0, math.pi / 2, a), seg=8)
    ring(p, .62, .05, (0, 0, .07)); ring(p, .62, .05, (0, 0, .43))
@loot("GemPendant")
def _(p):
    p.lathe("OldGold", [(0, -.06), (.6, -.06), (.66, 0), (.6, .08), (.46, .12), (0, .1)], (0, 0, .12), seg=24)
    for k in range(14): a = k * T / 14; p.ico("OldGold", .06, (.57 * math.cos(a), .57 * math.sin(a), .2), 1)
    gem(p, "Gem_blue", .36, (0, 0, .34)); claws(p, .37, (0, 0, .34), 8)
    for k in range(4): a = k * T / 4 + T / 8; gem(p, "Gem_red", .09, (.47 * math.cos(a), .47 * math.sin(a), .24))
    ring(p, .13, .045, (0, .76, .12))
@loot("FossilBone")
def _(p):
    n = 16; p.tube("Fossil", [(-.75 + 1.5 * k / n, .1 * math.sin(k / n * 3), .25) for k in range(n + 1)], .15, seg=10, radii=[.17 + .1 * abs(k / n * 2 - 1) ** 3 + .01 * math.sin(k * 2.7) for k in range(n + 1)])
    for s in (-1, 1):
        for o in (-1, 1): p.ico("Fossil", .24, (s * .83, o * .15 + (.04 if s > 0 else 0), .26), 2, (1, .95, .9), .12)
@loot("FossilTooth")
def _(p):
    n = 12; p.tube("Fossil", [(.5 * math.sin(k / n * 1.2) - .2, 0, .12 + 1.15 * k / n) for k in range(n + 1)], .3, seg=10, radii=[(.3 if k < 3 else .33) * (1 - (k / n) ** 1.6) + .012 for k in range(n + 1)], squash=.62, ref=(0, 1, 0))
    p.ico("Concrete", .34, (-.16, 0, .16), 2, (1.15, .9, .6), .25, False)
    for k in range(5): p.ico("Fossil", .07, (-.42 + .1 * k, -.26, .12), 1)
@loot("Ammonite")
def _(p):
    n = 74; pts, rad = [], []
    for k in range(n): a = k * .27; r = .06 * math.exp(.125 * a); pts.append((r * math.cos(a), r * math.sin(a), .2)); rad.append(r * .36 * (1 + .16 * (k % 2)) + .01)
    p.tube("Fossil", pts, .1, seg=9, radii=rad); p.ico("Concrete", .72, (0, 0, .03), 2, (1.05, 1, .26), .22, False)
@loot("Trilobite")
def _(p):
    p.ico("Fossil", .5, (0, .52, .14), 3, (1.05, .62, .34)); p.ico("Fossil", .2, (0, .6, .28), 2, (1, 1.2, .6))
    for s in (-1, 1): p.ico("Fossil", .09, (s * .26, .58, .3), 2); p.tube("Fossil", [(s * (.48 + .05 * k), .42 - .17 * k, .1) for k in range(5)], .05, seg=6, radii=[.07, .06, .05, .035, .01])
    for k in range(10):
        y = .28 - k * .12; w = .5 * (1 - (k / 11) ** 2 * .75); p.tube("Fossil", [(w * math.cos(a), y - .07 * abs(math.cos(a)), .06 + .2 * math.sin(a) + (.07 if .33 < a / math.pi < .67 else 0)) for a in [j * math.pi / 12 for j in range(13)]], .06, seg=6)
    p.ico("Fossil", .2, (0, -.92, .1), 2, (1, .8, .4)); p.box("Concrete", (1.5, 2.2, .16), (0, -.12, .02), rough=.12, cuts=4)
@loot("RaptorSkull")
def _(p):
    n = 12; p.tube("Fossil", [(0, .55 - 1.5 * k / n, .5 - .16 * (k / n)) for k in range(n + 1)], .3, seg=12, radii=[.12, .3, .36, .37, .34, .3, .27, .24, .22, .2, .18, .15, .07], squash=1.05)
    for s in (-1, 1):
        p.ico("RustIron", .13, (s * .29, .12, .6), 2, (.5, 1, 1)); p.ico("RustIron", .08, (s * .2, -.45, .5), 2, (.5, 1.2, .8)); ring_pts = [(s * .33, .12 + .16 * math.cos(k * T / 14), .6 + .16 * math.sin(k * T / 14)) for k in range(14)]; p.tube("Fossil", ring_pts, .045, seg=6, closed=True)
        p.tube("Fossil", [(s * (.3 - .14 * k / 8), .42 - 1.2 * k / 8, .16 + .03 * math.sin(k)) for k in range(9)], .07, seg=7, radii=[.1, .1, .09, .08, .08, .07, .07, .06, .05])
        for k in range(8): y = -.05 - k * .11; p.cyl("Fossil", .032, .16, (s * (.23 - .015 * k), y, .25), (math.pi, 0, 0), seg=5, r2=.004); p.cyl("Fossil", .028, .12, (s * (.2 - .012 * k), y - .05, .25), seg=5, r2=.004)
for i, (nm, p) in enumerate(LOOT.items()): asset("Loot" + nm, (i * 3, 14, 0), [p])

rep = {}
ARG = sys.argv[1:] 
allo = [o for v in OBJ.values() for o in v]; bake_ao(allo, 12)
out = os.path.join(HERE, ".."); rep = export("/tmp/loot.glb"); json.dump(rep, open("/tmp/loot.json", "w")); print("tris", sum(r["tris"] for r in rep.values()), max((r["tris"], k) for k, r in rep.items()), len(rep))
if "render" in ARG:
    render(out + "/renders/coffins.png", (10, -19, 11), (10, 0, 1), [((2, -9, 9), 7000, (1, .8, .6), 1), ((22, -6, 8), 6000, (.7, .8, 1), 1)], (1200, 600), 24, 30)
    for i, nm in enumerate(LOOT):
        c = Vector((i * 3, 14, 0)); objs = OBJ["Loot" + nm]; pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
        ctr = (Vector(map(min, zip(*pts))) + Vector(map(max, zip(*pts)))) / 2; rad = max((q - ctr).length for q in pts)
        for o in bpy.data.objects: o.hide_render = o not in objs
        v = Vector((.45, -1, .75) if nm in ("Ring", "SignetRing", "FossilTooth", "Bracelet", "RaptorSkull") else (.2, -.65, 1.3)).normalized()
        render(f"{out}/icons/{nm}.png", ctr + v * rad * 4.6, ctr, [(ctr + Vector((-2, -2, 3)), 150, (1, .85, .65), .4), (ctr + Vector((2.5, 1, 2)), 110, (.65, .8, 1), .4)], (256, 256), 32, 70, True, .25)
