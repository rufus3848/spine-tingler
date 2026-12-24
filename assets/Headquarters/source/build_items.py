"""Everything carried or found: equipment (Gear*), novelty collectibles (Loot*), expedition props (Prop*).
Each stands on its own origin, front facing -z. Moving pieces are parts of their own (Spin, Key, Hand...).
Run: blender --background --python build_items.py [-- render [name...]]"""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
reset(); R.seed(3); ITEMS = {}; PIV = {}
def item(name):
    def deco(fn):
        parts = {}
        def P(n="Item"):
            if n not in parts: parts[n] = K(n)
            return parts[n]
        fn(P); ITEMS[name] = list(parts.values()); return fn
    return deco
cs, sn = math.cos, math.sin
def u(a, b): return R.uniform(a, b)
def ring(r, n, y=0, a0=0): return [(r * cs(a0 + k * math.tau / n), y, r * sn(a0 + k * math.tau / n)) for k in range(n)]
def screws(p, pts, r=.03, axis="z"): [p.c("DarkSteel", r, .03, q, axis, 6) for q in pts]

# =================================================================== EQUIPMENT
@item("GearFlask")
def _(P):
    p = P(); p.l("Canvas", [(.05, .0), (.36, .02), (.42, .12), (.42, .86), (.34, 1.02), (.2, 1.1)], (0, 0, 0), seg=18)
    for y in (.28, .72): p.l("Leather", [(.425, y - .05), (.45, y - .04), (.45, y + .04), (.425, y + .05)], (0, 0, 0), seg=18)
    p.c("Steel", .17, .16, (0, 1.16, 0), seg=14); q = P("Cap"); q.c("DarkSteel", .21, .2, (0, 1.32, 0), seg=12, bevel=.02); q.t("Steel", [(.2, 1.3, 0), (.4, 1.24, .06), (.4, 1.06, .05), (.3, .96, 0)], .02, 5)
    p.t("Leather", [(-.42, .5, 0), (-.62, .8, 0), (-.55, 1.3, .05), (-.2, 1.62, .1), (.2, 1.62, .1), (.55, 1.3, .05), (.62, .8, 0), (.42, .5, 0)], .035, 5); p.b("Steel", (.22, .26, .04), (0, .5, -.43))
@item("GearTeddy")
def _(P):
    p = P(); p.o("Fur", .52, (0, .55, 0), 3, (1, 1.08, .86), .12); p.o("Fur", .42, (0, 1.32, -.02), 3, (1.06, .96, .95), .1); p.o("Pink", .3, (0, .55, -.27), 2, (1, 1.1, .6), .06)
    for s in (-1, 1):
        p.o("Fur", .17, (s * .33, 1.66, 0), 2, (1, 1, .6), .08); p.o("Pink", .1, (s * .33, 1.66, -.07), 2, (1, 1, .5)); p.o("Fur", .22, (s * .54, .78, -.1), 2, (.8, 1.55, .8), .1); p.o("Fur", .25, (s * .34, .16, -.36), 2, (.85, .8, 1.5), .1); p.o("Pink", .15, (s * .34, .18, -.7), 2, (1, 1, .3))
    p.o("Pink", .19, (0, 1.22, -.36), 2, (1.1, .8, .8)); p.o("Black", .07, (0, 1.3, -.51), 2, (1.3, .8, .7)); p.o("Black", .065, (.17, 1.43, -.36), 2)
    for a in (45, -45): p.b("Black", (.16, .03, .03), (-.17, 1.43, -.385), rz=a, bevel=0)  # one button eye, one stitched cross
    for k in range(6): p.b("Black", (.09, .02, .03), (.02, .32 + k * .1, -.45 - .02 * sn(k)), rz=u(-20, 20), bevel=0)
    p.b("Cloth", (.5, .16, .1), (0, 1.0, -.36), bevel=.04)
    for s in (-1, 1): p.b("Cloth", (.26, .24, .08), (s * .2, 1.0, -.42), rz=s * 18, bevel=.04)
    p.o("Canvas", .13, (.38, 1.02, -.3), 1, (1, .8, .4)); p.o("White", .09, (-.4, .28, -.02), 1, (1, 1, 1), .4)
@item("GearCamera")
def _(P):
    p = P(); p.b("Black", (1.25, .78, .48), (0, .4, 0), bevel=.06); p.b("Steel", (1.27, .16, .5), (0, .82, 0), bevel=.03); p.b("Steel", (.44, .26, .42), (0, .98, 0), bevel=.05)
    p.l("DarkSteel", [(.3, 0), (.33, .06), (.33, .22), (.29, .24), (.29, .4), (.25, .42)], (0, .42, -.24), "z", 20); p.c("Glass", .22, .06, (0, .42, -.64), "z", 18); p.l("Brass", [(.335, .13), (.345, .15), (.345, .18), (.335, .2)], (0, .42, -.24), "z", 20)
    p.c("Steel", .13, .12, (.42, .95, 0), seg=14); p.c("Steel", .1, .1, (-.44, .94, 0), seg=12); P("Button").c("ButtonRed", .06, .08, (.2, .95, -.12), seg=10); p.b("Black", (.2, .13, .04), (0, 1.0, .22))
    p.c("Steel", .3, .1, (-.62, 1.02, -.12), "z", 18); p.l("Steel", [(.08, 0), (.34, -.2), (.36, -.2), (.1, .04)], (-.62, 1.02, -.16), "z", 18); P("Flash").o("White", .12, (-.62, 1.02, -.26), 2); p.r("Steel", (-.62, .5, -.05), (-.62, 1.0, -.08), .05, 7)
    p.t("Leather", [(-.64, .72, .05), (-.8, .2, .2), (-.3, -.02, .42), (.4, -.02, .42), (.8, .2, .2), (.64, .72, .05)], .03, 5)
def pack(P, t):
    p = P(); w, h, d = (1.7, 1.9, .8) if t == 1 else (1.9, 2.3, 1.0) if t == 2 else (2.1, 2.7, 1.15); m = ("Canvas", "PaintGreen", "Black")[t - 1]
    p.b(m, (w, h, d), (0, h / 2, 0), bevel=.2); p.b(m, (w + .06, .55, d + .1), (0, h - .18, -.02), bevel=.16); p.b("Leather", (.2, .9, .05), (-w * .25, h - .6, -d / 2 - .08), bevel=.01); p.b("Leather", (.2, .9, .05), (w * .25, h - .6, -d / 2 - .08), bevel=.01)
    for s in (-1, 1): p.b("Brass", (.26, .16, .05), (s * w * .25, h - .95, -d / 2 - .11), bevel=.01); p.t("Leather", [(s * .45, h - .1, d / 2), (s * .6, h - .3, d / 2 + .35), (s * .62, h * .5, d / 2 + .4), (s * .6, .25, d / 2 + .06)], .08, 6, squash=.5)
    p.b(m, (w * .7, h * .36, .3), (0, h * .27, -d / 2 - .1), bevel=.1)
    if t >= 2:
        for s in (-1, 1): p.b(m, (.34, h * .42, d * .7), (s * (w / 2 + .12), h * .3, 0), bevel=.1)
        p.c("Cork", .26, w + .1, (0, h + .22, 0), "x", 12); [p.b("Leather", (.1, .56, .56), (s * .5, h + .22, 0), bevel=.05) for s in (-1, 1)]
    if t == 3:
        for s in (-1, 1): p.r("Steel", (s * .75, .05, d / 2 + .1), (s * .75, h + .5, d / 2 + .1), .06, 7)
        for y in (.3, 1.4, h + .4): p.r("Steel", (-.75, y, d / 2 + .1), (.75, y, d / 2 + .1), .05, 7)
        p.t("Orange", [(.95 + .03 * k, 1.5 + .22 * sn(k * 1.05), -.1 + .22 * cs(k * 1.05)) for k in range(13)], .04, 5); p.b("Yellow", (w * .5, .08, .03), (0, h * .38, -d / 2 - .26), bevel=0)
for t in (1, 2, 3): item(f"GearBackpack{t}")(lambda P, t=t: pack(P, t))
def torch(P, t):
    p = P(); r = (.13, .16, .2)[t - 1]; L = (1.2, 1.5, 1.75)[t - 1]; m = ("DarkSteel", "Black", "Black")[t - 1]; y = r * 1.9
    p.c(m, r, L, (0, y, .2), "z", 14, bevel=.02); p.l(m, [(r, 0), (r * 1.75, .26), (r * 1.85, .5), (r * 1.6, .5), (r * 1.2, .34)], (0, y, .2 - L / 2), "z", 18); P("Lens").c("White", r * 1.55, .04, (0, y, .2 - L / 2 - .42), "z", 18)
    for k in range(7 if t > 1 else 4): p.c("Rubber" if t > 1 else "Steel", r * 1.06, .04, (0, y, .1 + k * .12), "z", 14)
    p.b("ButtonRed", (.09, .06, .16), (0, y + r, -.1), bevel=.02)
    if t >= 2: p.b("Steel", (.05, .06, .8), (0, y - r - .05, .4), bevel=.02); p.c("Brass", r * 1.88, .06, (0, y, .2 - L / 2 - .3), "z", 18)
    if t == 3:
        for a in range(8): p.b("Yellow", (.05, .1, .26), (r * 1.85 * cs(a * pi / 4), y + r * 1.85 * sn(a * pi / 4), .2 - L / 2 - .34), rz=a * 45 - 90, bevel=.01)
        p.t("DarkSteel", [(0, y + r, .7), (0, y + r + .32, .55), (0, y + r + .32, -.2), (0, y + r, -.35)], .05, 7); p.b("Black", (.42, .3, .5), (0, y - r - .1, .75), bevel=.05)
for t in (1, 2, 3): item(f"GearFlashlight{t}")(lambda P, t=t: torch(P, t))
def med(P, t):
    p = P(); w = 1.3 + t * .18; h = .8 + t * .1; m = ("White", "White", "PaintRed")[t - 1]; x = ("ToyRed", "ToyRed", "White")[t - 1]
    p.b(m, (w, h, .55), (0, h / 2, 0), bevel=.08); p.b("DarkSteel", (w + .03, .05, .58), (0, h * .62, 0), bevel=0); p.b(x, (.5, .16, .04), (0, h / 2, -.29), bevel=0); p.b(x, (.16, .5, .04), (0, h / 2, -.292), bevel=0)
    p.t("Black", [(-.28, h, 0), (-.24, h + .2, 0), (.24, h + .2, 0), (.28, h, 0)], .05, 7)
    for s in (-1, 1): p.b("Steel", (.13, .2, .05), (s * w * .36, h * .62, -.29), bevel=.01)
    if t > 1: [p.c("Porcelain", .15, .3, (w / 2 + .1, .2 + k * .32, 0), "x", 12) for k in range(2)]; p.c("Glass", .08, .5, (-w / 2 - .06, .3, 0), seg=8)
    if t > 2: p.b("Yellow", (.5, .34, .5), (-.35, h + .16, .02), bevel=.05); p.t("Rubber", [(-.2, h + .2, -.2), (.3, h + .3, -.3), (.6, h * .7, -.34), (.4, .2, -.33)], .035, 5)
for t in (1, 2, 3): item(f"GearMedkit{t}")(lambda P, t=t: med(P, t))

# =================================================================== NOVELTY COLLECTIBLES
@item("LootViolin")
def _(P):
    p = P()  # stands on its end pin, belly to -z
    t = bmesh.new(); prof = [(.0, .52), (.12, .56), (.3, .58), (.48, .52), (.62, .37), (.78, .34), (.92, .42), (1.08, .46), (1.22, .38), (1.32, .2), (1.36, .0)]
    outl = [(-w, y) for y, w in prof] + [(w, y) for y, w in reversed(prof[:-1])]
    lo = [t.verts.new(V(x, y + .12, .13)) for x, y in outl]; hi = [t.verts.new(V(x, y + .12, -.13)) for x, y in outl]; t.faces.new(lo); t.faces.new(hi[::-1]); n = len(lo)
    for k in range(n): t.faces.new([lo[k], hi[k], hi[(k + 1) % n], lo[(k + 1) % n]])
    bmesh.ops.recalc_face_normals(t, faces=t.faces); bmesh.ops.bevel(t, geom=t.edges[:], offset=.03, segments=1, affect="EDGES"); p.add("Varnish", t, Matrix())
    p.b("Black", (.16, 1.5, .08), (0, 1.75, -.2), rx=-2, bevel=.02); p.b("Varnish", (.13, 1.1, .12), (0, 1.95, -.1), bevel=.03); p.o("Varnish", .13, (0, 2.6, -.04), 2, (.7, 1, 1)); p.b("Varnish", (.1, .3, .12), (0, 2.42, -.06), bevel=.02)
    for k in range(4): p.r("Black", ((-1) ** k * .05, 2.32 + k * .06, -.06), ((-1) ** k * .24, 2.32 + k * .06, -.06), .03, 6); p.r("Steel", (-.05 + k * .034, .4, -.17), (-.045 + k * .03, 2.4, -.17), .007, 3)
    p.b("Ivory", (.32, .14, .03), (0, .66, -.18), bevel=0); p.b("Black", (.15, .42, .05), (0, .34, -.17), bevel=.01)
    for s in (-1, 1): p.t("Black", [(s * .19, .62, -.145), (s * .23, .72, -.147), (s * .17, .84, -.147), (s * .2, .94, -.145)], .013, 4)
    q = P("Bow"); q.r("Varnish", (.62, .1, -.1), (.7, 2.3, -.1), .03, 6); q.b("Ivory", (.02, 2.1, .05), (.6, 1.2, -.1), rz=-2, bevel=0); q.b("Black", (.12, .2, .07), (.62, .2, -.1), bevel=.02)
@item("LootGramophone")
def _(P):
    p = P(); p.b("Varnish", (1.7, .7, 1.7), (0, .4, 0), bevel=.06); p.b("Varnish", (1.86, .12, 1.86), (0, .06, 0), bevel=.03); p.b("Varnish", (1.82, .1, 1.82), (0, .78, 0), bevel=.03); p.b("Brass", (.5, .22, .03), (0, .42, -.86), bevel=0)
    q = P("Spin"); q.c("Black", .7, .06, (0, .9, 0), seg=28); q.c("ToyRed", .22, .07, (0, .905, 0), seg=16); q.c("Brass", .04, .16, (0, .95, 0), seg=8); q.b("Ivory", (.16, .01, .04), (.12, .945, 0), bevel=0); [q.l("DarkSteel", [(r, .931), (r + .01, .936), (r + .02, .931)], (0, 0, 0), seg=28) for r in (.32, .44, .56)]
    p.t("Brass", [(.72, .8, .72), (.74, 1.3, .74), (.62, 1.7, .72), (.4, 1.9, .62)], .07, 8); p.t("Brass", [(.72, 1.05, .7), (.6, 1.12, .4), (.42, 1.1, .1), (.38, .99, .02)], .045, 7); p.c("Steel", .13, .06, (.38, 1.02, 0), "z", 12)
    t = bmesh.new(); n = 16; prof = [(.08, 0), (.14, .35), (.26, .7), (.5, 1.05), (.92, 1.3), (1.0, 1.32)]; rings = []
    for r, h in prof: rings.append([t.verts.new((r * (1 + (.07 * (k % 2)) * (h / 1.3)) * cs(k * math.tau / n), r * (1 + (.07 * (k % 2)) * (h / 1.3)) * sn(k * math.tau / n), h)) for k in range(n)])
    for A, B in zip(rings, rings[1:]):
        for k in range(n): t.faces.new([A[k], A[(k + 1) % n], B[(k + 1) % n], B[k]])
    bmesh.ops.solidify(t, geom=t.faces[:], thickness=.03); bmesh.ops.recalc_face_normals(t, faces=t.faces)
    d = V(-.45, .55, -.8).normalized(); p.add("OldGold", t, Matrix.Translation(V(.42, 1.88, .64)) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    c = P("Key"); c.r("Steel", (.85, .45, .1), (1.15, .45, .1), .04, 6); c.r("Steel", (1.15, .45, .1), (1.15, .12, .1), .04, 6); c.c("Black", .06, .24, (1.26, .12, .1), "x", 8)
@item("LootDuck")
def _(P):
    p = P(); p.o("Yellow", .5, (0, .4, .05), 3, (1, .78, 1.25), .04); p.o("Yellow", .34, (0, .98, -.24), 3, (1, 1, 1), .03); p.o("Orange", .16, (0, .94, -.58), 2, (1.25, .42, 1)); p.o("Yellow", .2, (0, .62, .62), 2, (.9, 1, 1), 0)
    for s in (-1, 1): p.o("Black", .055, (s * .15, 1.08, -.52), 2); p.o("Yellow", .26, (s * .42, .46, .12), 2, (.4, .7, 1.25))
    p.o("Black", .1, (.2, .5, -.38), 1, (1, .7, .5), .5); p.o("RustPaint", .12, (-.3, .25, -.34), 1, (1, .8, .5), .4)
@item("LootClownHorn")
def _(P):
    p = P(); p.t("Brass", [(0, .3, .5), (0, .3, .1), (0, .62, .02), (0, .62, .4), (0, .3, .34), (0, .3, -.3)], .07, 8); p.l("OldGold", [(.07, 0), (.1, .2), (.2, .45), (.42, .62), (.45, .62), (.4, .6), (.17, .42)], (0, .3, -.28), "z", 20)
    q = P("Squeeze"); q.o("ToyRed", .33, (0, .33, .86), 3, (1, 1, 1.2), .03); q.c("Black", .12, .14, (0, .31, .52), "z", 10)
@item("LootMouse")
def _(P):
    p = P(); p.o("Steel", .42, (0, .36, 0), 3, (.8, .72, 1.4)); p.o("Steel", .22, (0, .32, -.56), 2, (.8, .8, 1.2)); p.o("ToyRed", .06, (0, .32, -.83), 2)
    for s in (-1, 1): p.c("Pink", .16, .04, (s * .2, .66, -.38), "z", 14); p.o("Black", .045, (s * .13, .42, -.66), 2); p.c("Black", .13, .08, (s * .32, .13, -.3), "x", 12); p.c("Black", .13, .08, (s * .32, .13, .34), "x", 12)
    p.t("Leather", [(0, .3, .55), (.08, .28, .85), (-.06, .34, 1.1), (.1, .3, 1.35)], .025, 5); [p.r("Black", (0, .3, -.78), (s * .32, .3 + k * .07, -.86), .008, 3) for s in (-1, 1) for k in (-1, 0, 1)]
    q = P("Key"); q.c("Brass", .04, .3, (0, .74, .1), seg=8); q.t("Brass", [(-.02, .9, .1), (-.17, .96, .1), (-.2, 1.08, .1), (-.1, 1.14, .1), (0, 1.0, .1), (.1, 1.14, .1), (.2, 1.08, .1), (.17, .96, .1), (.02, .9, .1)], .035, 6)
@item("LootAlarmClock")
def _(P):
    p = P(); p.c("PaintRed", .56, .42, (0, .72, 0), "z", 24, bevel=.04); p.c("Paper", .47, .04, (0, .72, -.215), "z", 24); p.l("Brass", [(.47, .2), (.53, .25), (.57, .2), (.55, .16)], (0, .72, 0), "z", 24)
    for k in range(12): a = k * pi / 6; p.b("Black", (.03, .1 if k % 3 == 0 else .05, .02), (.39 * sn(a), .72 + .39 * cs(a), -.24), rz=-k * 30, bevel=0)
    p.b("Black", (.04, .24, .02), (.07, .8, -.25), rz=-50, bevel=0); q = P("Hand"); q.b("Black", (.03, .34, .02), (0, .88, -.265), bevel=0); q.c("Brass", .04, .03, (0, .72, -.27), "z", 8)
    for s in (-1, 1): p.l("Brass", [(.0, .2), (.12, .17), (.24, .04), (.25, 0), (.22, 0)], (s * .32, 1.32, 0), seg=14); p.r("Steel", (s * .28, 1.2, 0), (s * .32, 1.4, 0), .03, 6); p.r("Steel", (s * .26, .3, 0), (s * .42, 0, 0), .045, 7)
    P("Hammer").r("Steel", (0, 1.2, 0), (0, 1.48, 0), .025, 6).c("Steel", .07, .16, (0, 1.5, 0), "x", 8); [p.b("Glass", (.02, u(.3, .6), .015), (u(-.1, .2), .72 + u(-.1, .1), -.262), rz=a, bevel=0) for a in (30, 75, -20)]
@item("LootMusicBox")
def _(P):
    p = P(); p.b("Varnish", (1.3, .5, .95), (0, .25, 0), bevel=.04); p.b("Brass", (1.34, .05, .99), (0, .08, 0), bevel=.01); p.b("Cloth", (1.14, .04, .79), (0, .5, 0), bevel=0); p.b("Varnish", (1.3, .1, .95), (0, .93, .52), rx=-78, bevel=.03); p.b("Screen", (.95, .02, .62), (0, .92, .45), rx=-78, bevel=0)
    q = P("Spin"); q.c("Brass", .15, .05, (0, .55, 0), seg=14); q.l("Pink", [(.26, .72), (.22, .78), (.08, .9), (.06, 1.02), (.075, 1.12), (.03, 1.17)], (0, 0, 0), seg=14); q.o("Porcelain", .075, (0, 1.24, 0), 2); q.o("Black", .05, (0, 1.32, .02), 2); q.r("Porcelain", (0, .56, 0), (0, .76, 0), .022, 6); q.t("Porcelain", [(.06, 1.1, 0), (.2, 1.24, 0), (.03, 1.42, 0)], .018, 5); q.t("Porcelain", [(-.06, 1.1, 0), (-.2, 1.24, 0), (-.03, 1.42, 0)], .018, 5)
    c = P("Key"); c.r("Steel", (.65, .28, 0), (.86, .28, 0), .03, 6); c.r("Steel", (.86, .28, 0), (.86, .06, 0), .03, 6); c.o("Ivory", .05, (.9, .06, 0), 2)
@item("LootToyPhone")
def _(P):
    p = P(); p.b("ToyBlue", (1.25, .45, .95), (0, .36, 0), bevel=.14); p.b("ToyBlue", (.9, .3, .6), (0, .66, .08), bevel=.12); [p.c("ToyRed", .15, .08, (s * .45, .14, z), "x", 12) for s in (-1, 1) for z in (-.34, .34)]
    q = P("Spin"); q.c("White", .32, .05, (0, .5, -.42), "z", 20); [q.c("Black", .05, .02, (.2 * cs(k * pi / 5), .5 + .2 * sn(k * pi / 5), -.45), "z", 8) for k in range(10)]
    [p.o("White", .09, (s * .26, .62, -.42), 2) for s in (-1, 1)]; [p.o("Black", .045, (s * .26 + .02, .62, -.5), 2) for s in (-1, 1)]
    h = P("Hand"); h.t("ToyRed", [(-.52, .96, .06), (-.3, 1.04, .06), (.3, 1.04, .06), (.52, .96, .06)], .09, 8); [h.c("ToyRed", .19, .16, (s * .54, .88, .06), seg=14, bevel=.03) for s in (-1, 1)]; p.t("Yellow", [(-.6 - .04 * (k % 2), .8 - k * .06, .1 + .05 * (k % 3)) for k in range(9)], .02, 4)
@item("LootDoll")
def _(P):
    p = P(); p.l("Cloth", [(.5, 0), (.48, .1), (.3, .6), (.18, .86), (.22, 1.08), (.12, 1.2)], (0, 0, 0), seg=16); p.l("White", [(.52, .0), (.54, .05), (.5, .1)], (0, 0, 0), seg=16); p.l("White", [(.13, 1.16), (.26, 1.2), (.24, 1.24), (.1, 1.24)], (0, 0, 0), seg=14); p.c("Porcelain", .06, .12, (0, 1.26, 0), seg=8)
    h = P("Head"); h.o("Porcelain", .27, (0, 1.52, -.02), 3, (.94, 1.08, .96)); h.o("Leather", .3, (0, 1.6, .06), 3, (1, 1, .92), .14)
    for s in (-1, 1): h.o("Black", .05, (s * .1, 1.54, -.255), 2, (1, 1.15, .5)); h.o("Leather", .13, (s * .28, 1.36, .02), 2, (.8, 1.9, .8), .2); h.o("Pink", .05, (s * .15, 1.43, -.235), 2, (1.2, .8, .4)); p.t("Cloth", [(s * .2, 1.06, 0), (s * .36, .86, -.08), (s * .32, .66, -.2)], .075, 7); p.o("Porcelain", .065, (s * .3, .6, -.23), 2)
    h.o("ToyRed", .035, (0, 1.4, -.255), 2, (1.4, .7, .5)); h.t("Black", [(-.05, 1.72, -.24), (-.09, 1.62, -.268), (-.04, 1.56, -.27), (-.1, 1.48, -.25)], .009, 3)
@item("LootBell")
def _(P):
    p = P(); p.l("OldGold", [(.42, 0), (.44, .05), (.36, .16), (.27, .42), (.22, .62), (.08, .72)], (0, 0, 0), seg=22); p.c("Brass", .06, .16, (0, .78, 0), seg=10); p.l("Varnish", [(.06, .84), (.1, .95), (.075, 1.15), (.11, 1.4), (.07, 1.5), (0.0, 1.52)], (0, 0, 0), seg=12); P("Hand").o("DarkSteel", .09, (0, .06, 0), 2)
@item("LootCone")
def _(P):
    p = P(); p.b("Orange", (1.05, .1, 1.05), (0, .05, 0), bevel=.03); p.l("Orange", [(.4, .1), (.1, 1.3), (.07, 1.34)], (0, 0, 0), seg=18); p.l("White", [(.312, .48), (.318, .47), (.248, .76), (.24, .76)], (0, 0, 0), seg=18); p.l("White", [(.2, .95), (.206, .94), (.158, 1.12), (.15, 1.12)], (0, 0, 0), seg=18); p.o("Black", .16, (.2, .3, -.24), 1, (.6, 1, .5), .5)
@item("LootHammer")
def _(P):
    p = P(); p.c("Yellow", .1, 1.7, (0, .85, 0), seg=12, bevel=.02); p.c("Black", .115, .5, (0, .3, 0), seg=12); q = P("Squeeze"); q.c("ToyRed", .3, .5, (0, 1.8, 0), "z", 18); [q.l("ToyRed" if k % 2 else "Yellow", [(.26, k * .07), (.34, k * .07 + .035), (.26, k * .07 + .07)], (0, 1.8, -.25 - .0), "z", 16) for k in range(5)]
    [q.l("Yellow", [(.26, -k * .07), (.34, -k * .07 - .035), (.26, -k * .07 - .07)], (0, 1.8, .25), "z", 16) for k in range(5)]; [q.c("ToyRed", .34, .07, (0, 1.8, s * .63), "z", 18, bevel=.02) for s in (-1, 1)]
@item("LootFigurine")
def _(P):
    p = P(); p.c("Varnish", .42, .22, (0, .11, 0), seg=18, bevel=.03); p.c("Brass", .3, .05, (0, .24, 0), seg=18)
    q = P("Spin"); q.l("ToyGreen", [(.1, .5), (.34, .56), (.3, .6), (.14, .72), (.1, .78)], (0, 0, 0), seg=14); q.b("Yellow", (.3, .42, .2), (0, .96, 0), bevel=.06); q.o("Flesh", .17, (0, 1.32, 0), 2); q.l("ToyRed", [(.24, 1.42), (.24, 1.45), (.13, 1.46), (.1, 1.66), (.0, 1.68)], (0, 0, 0), seg=14); q.b("Black", (.2, .035, .03), (0, 1.29, -.165), bevel=0)
    for a in ((.12, .54, 0, .16, .26, 0), (-.08, .54, 0, -.3, .42, -.1)): q.r("Flesh", a[:3], a[3:], .05, 7)
    q.t("Yellow", [(.15, 1.1, 0), (.42, 1.22, 0), (.46, 1.5, 0)], .05, 7); q.t("Yellow", [(-.15, 1.1, 0), (-.42, 1.04, 0), (-.34, .82, -.05)], .05, 7); q.o("ToyRed", .1, (.46, 1.6, 0), 2); q.o("ToyRed", .1, (-.34, .76, -.05), 2)
@item("LootPocketWatch")
def _(P):
    p = P(); p.l("OldGold", [(.0, 0), (.38, .02), (.48, .1), (.48, .16), (.42, .2)], (0, 0, 0), seg=26); p.c("Paper", .41, .02, (0, .19, 0), seg=26); p.c("OldGold", .08, .2, (0, .11, -.56), "z", 10); p.t("OldGold", [(q[0], .11, q[2] - .78) for q in ring(.13, 12)], .025, 5, closed=True)
    for k in range(12): a = k * pi / 6; p.b("Black", (.025, .012, .08), (.34 * sn(a), .205, -.34 * cs(a)), ry=-k * 30, bevel=0)
    P("Hand").b("Black", (.025, .012, .3), (0, .215, -.13), bevel=0); p.b("Black", (.035, .012, .2), (.08, .21, .05), ry=60, bevel=0)
    for k in range(13): a = k * .42; c = (.2 + .7 * sn(a * .55), .04 + .02 * (k % 2), -.92 + .13 * k); p.t("OldGold", [(c[0] + .07 * cs(j * pi / 4), c[1] + (.03 * sn(j * pi / 4) if k % 2 else 0), c[2] + .05 * sn(j * pi / 4)) for j in range(8)], .016, 4, closed=True)
@item("LootGnome")
def _(P):
    p = P(); p.o("ToyBlue", .42, (0, .5, 0), 3, (1, 1.1, .9)); [p.o("Leather", .19, (s * .2, .12, -.16), 2, (.9, .65, 1.5)) for s in (-1, 1)]; p.b("Black", (.84, .11, .78), (0, .48, 0), bevel=.04); p.b("Brass", (.18, .16, .04), (0, .48, -.4), bevel=.01)
    h = P("Head"); h.o("Flesh", .28, (0, 1.06, -.04), 3); h.o("White", .3, (0, .84, -.16), 3, (.95, 1.25, .7), .16); h.l("ToyRed", [(.33, 1.18), (.3, 1.22), (.17, 1.62), (.05, 1.98), (0, 2.02)], (0, 0, 0), seg=16); h.o("Flesh", .09, (0, 1.05, -.32), 2)
    [h.o("Black", .035, (s * .11, 1.13, -.28), 2) for s in (-1, 1)]; [h.b("White", (.15, .04, .05), (s * .12, 1.2, -.28), rz=s * -22, bevel=.01) for s in (-1, 1)]; [p.t("ToyBlue", [(s * .36, .76, 0), (s * .52, .56, -.16), (s * .24, .56, -.38)], .09, 7) for s in (-1, 1)]
@item("LootWhoopee")
def _(P):
    q = P("Squeeze"); q.o("Pink", .55, (0, .2, .1), 3, (1, .34, 1), .05); q.t("Pink", [(0, .2, -.35), (0, .2, -.62), (0, .2, -.86)], .1, 8, radii=[.17, .11, .16]); q.l("Pink", [(.54, -.02), (.57, 0), (.54, .02)], (0, .2, .1), seg=22)

# =================================================================== EXPEDITION PROPS
@item("PropRuby")
def _(P):
    p = P("Gem"); t = bmesh.new(); n = 8; rs = [[(.24, .62)], [(.44, .46)], [(.02, 0)]]; rings = [[t.verts.new((r * cs(k * math.tau / n + o), r * sn(k * math.tau / n + o), h)) for k in range(n)] for (r, h), o in ((rs[0][0], 0), (rs[1][0], pi / 8), (rs[2][0], 0))]
    t.faces.new(rings[0]); t.faces.new(rings[2][::-1])
    for k in range(n): a, b, c = rings[0], rings[1], rings[2]; t.faces.new([a[k], b[k], a[(k + 1) % n]]); t.faces.new([a[(k + 1) % n], b[k], b[(k + 1) % n]]); t.faces.new([b[k], c[k], c[(k + 1) % n], b[(k + 1) % n]])
    bmesh.ops.recalc_face_normals(t, faces=t.faces); p.add("Gem_red", t, Matrix.Translation(V(0, .2, 0))); q = P(); q.l("OldGold", [(.3, 0), (.32, .05), (.16, .14), (.12, .3), (.2, .4)], (0, 0, 0), seg=14); [q.t("OldGold", [(.18 * cs(a), .34, .18 * sn(a)), (.42 * cs(a), .5, .42 * sn(a)), (.42 * cs(a), .7, .42 * sn(a))], .03, 5) for a in [k * pi / 2 + .4 for k in range(4)]]
@item("PropRelic")
def _(P):
    p = P(); p.b("OldGold", (1.2, .7, .8), (0, .5, 0), bevel=.05); [p.o("OldGold", .1, (sx * .5, .08, sz * .3), 2) for sx in (-1, 1) for sz in (-1, 1)]
    t = bmesh.new(); vs = [t.verts.new(V(*q)) for q in ((-.65, .85, -.45), (.65, .85, -.45), (.65, .85, .45), (-.65, .85, .45), (-.5, 1.25, 0), (.5, 1.25, 0))]; [t.faces.new([vs[i] for i in f]) for f in ((0, 1, 5, 4), (2, 3, 4, 5), (1, 2, 5), (3, 0, 4), (3, 2, 1, 0))]; bmesh.ops.recalc_face_normals(t, faces=t.faces); p.add("OldGold", t, Matrix())
    p.b("Glass", (.5, .36, .04), (0, .52, -.41), bevel=0); p.o("Fossil", .13, (0, .5, -.36), 2); p.b("OldGold", (.07, .44, .07), (0, 1.46, 0), bevel=.01); p.b("OldGold", (.28, .07, .07), (0, 1.52, 0), bevel=.01); [p.o("Gem_red" if k % 2 else "Gem_blue", .055, (-.45 + k * .3, .78, -.42), 2) for k in range(4)]
@item("PropDocuments")
def _(P):
    p = P(); p.b("Cork", (1.2, .05, .9), (0, .04, 0), ry=4, bevel=0); [p.b("Paper", (1.02, .015, .76), (u(-.05, .05), .08 + k * .02, u(-.05, .05)), ry=u(-12, 12), bevel=0) for k in range(6)]; p.b("PaintRed", (.34, .012, .12), (.24, .205, -.2), ry=-14, bevel=0); [p.b("Black", (u(.4, .75), .008, .025), (-.06, .204, -.05 + k * .08), ry=2, bevel=0) for k in range(5)]; p.b("Steel", (.08, .03, .22), (-.4, .21, -.3), bevel=.01); p.b("Black", (.34, .012, .26), (-.26, .206, -.22), ry=8, bevel=0)
@item("PropCase")
def _(P):
    p = P(); p.b("PaintGreen", (1.9, .62, 1.2), (0, .34, 0), bevel=.08); p.b("Steel", (1.94, .06, 1.24), (0, .42, 0), bevel=.01); p.t("Black", [(-.3, .5, -.62), (-.28, .56, -.8), (.28, .56, -.8), (.3, .5, -.62)], .05, 7); [p.b("Steel", (.2, .24, .06), (s * .62, .42, -.62), bevel=.02) for s in (-1, 1)]; p.b("Yellow", (.9, .012, .4), (0, .655, .1), bevel=0); p.b("Black", (.7, .014, .05), (0, .66, .02), bevel=0); p.b("Black", (.5, .014, .05), (-.1, .66, .16), bevel=0)
@item("PropWell")
def _(P):
    p = P()
    for r in range(4):
        n = 14
        for k in range(n): a = (k + (r % 2) * .5) * math.tau / n; p.b("StoneBlock", (1.28 + u(-.05, .02), .68, .85 + u(-.08, .08)), (2.45 * cs(a), .35 + r * .7, 2.45 * sn(a)), ry=-math.degrees(a) + 90, bevel=.1)
    p.l("TombStone", [(2.0, 2.8), (2.0, 3.06), (3.05, 3.06), (3.05, 2.8)], (0, 0, 0), seg=18); P("Water").c("Water", 2.05, .1, (0, 1.7, 0), seg=22)
    for s in (-1, 1): p.b("RottenWood", (.42, 6.4, .42), (s * 2.75, 4.6, 0), bevel=.05); p.beam("RottenWood", V(s * 2.75, 6.2, 0), V(s * 1.7, 7.4, 0), .26)
    p.b("RottenWood", (6.8, .45, .5), (0, 7.7, 0), bevel=.05); w = P("Spin"); w.c("RottenWood", .3, 5.1, (0, 6, 0), "x", 12); [w.c("Canvas", .36, .1, (-.6 + k * .1, 6, 0), "x", 12) for k in range(12)]; w.r("RustIron", (2.9, 6, 0), (3.5, 6, 0), .08, 7); w.r("RustIron", (3.5, 6, 0), (3.5, 5.1, 0), .08, 7); w.r("RustIron", (3.5, 5.1, 0), (4, 5.1, 0), .08, 7)
    p.r("Canvas", (0, 5.7, .3), (0, 4.5, .3), .05, 6); p.l("RottenWood", [(.36, 3.3), (.48, 4.1), (.42, 4.1), (.32, 3.4)], (0, 0, .3), seg=12); [p.l("RustIron", [(.0 + r, y), (.05 + r, y + .03), (r, y + .08)], (0, 0, .3), seg=12) for r, y in ((.38, 3.45), (.46, 3.9))]; p.t("RustIron", [(-.45, 4.05, .3), (0, 4.55, .3), (.45, 4.05, .3)], .035, 5)
@item("PropGenerator")
def _(P):
    p = P(); p.b("RustIron", (6, .5, 3.2), (0, .25, 0), bevel=.08); p.b("RustPaint", (2.8, 2.7, 2.2), (-1.3, 1.9, 0), bevel=.16); p.c("RustPaint", 1.15, 2.2, (1.5, 1.8, 0), "x", 18, bevel=.1); [p.c("RustIron", 1.24, .12, (.7 + k * .32, 1.8, 0), "x", 18) for k in range(6)]; p.b("RustPaint", (2.4, 1.3, 1.5), (-1.3, 3.8, 0), bevel=.2)
    p.t("RustIron", [(-2.4, 3, .8), (-2.4, 4.4, .8), (-2.4, 5.6, .8), (-2, 6, .8)], .2, 9); p.b("DarkSteel", (1.8, 1.4, .3), (1.5, 3.7, -.7), bevel=.05); [p.c("Ivory", .26, .08, (1.0 + k * .9, 3.9, -.88), "z", 14) for k in range(2)]; p.sign("danger", 1.5, .75, (-1.3, 1.7, -1.16)); p.t("Rubber", [(2.6, 1.6, .4), (3.4, .4, .8), (4.2, .1, .4), (5, .08, 1)], .11, 6)
    q = P("Spin"); q.c("RustIron", 1.0, .24, (2.95, 1.8, 0), "x", 18); [q.b("RustIron", (.2, 1.7, .22), (3.05, 1.8, 0), rx=k * 60, bevel=.02) for k in range(3)]; P("Lamp").o("RedGlow", .18, (2.2, 4.1, -.9), 2); l = P("Lever"); l.r("Steel", (.6, 3.2, -.9), (.6, 4.1, -1.2), .07, 7); l.o("ButtonRed", .16, (.6, 4.2, -1.24), 2)
@item("PropCrate")
def _(P):
    p = P(); p.b("RottenWood", (2.9, 2.9, 2.9), (0, 1.5, 0), bevel=.03)
    for y in (.3, 1.5, 2.7): p.b("RottenWood", (3.1, .5, 3.1), (0, y, 0), ry=u(-2, 2), bevel=.05)
    for s in (-1, 1): p.r("RustIron", (s * 1.62, .1, -1.6), (s * -1.62, 2.9, -1.62), .11, 6); p.r("RustIron", (s * 1.62, .1, 1.6), (s * -1.62, 2.9, 1.62), .11, 6)
    p.b("RustIron", (.7, .8, .25), (0, 1.5, -1.72), bevel=.08); [p.b("Paper", (.9, .7, .02), (.8, 2.3, -1.58), rz=8, bevel=0)]
@item("PropRitual")
def _(P):
    p = P(); p.l("Black", [(2.3, .0), (2.3, .03), (2.5, .03), (2.5, 0)], (0, 0, 0), seg=30); ps = ring(2.3, 5, .02, .3); [p.beam("Black", V(*ps[k]), V(*ps[(k + 2) % 5]), .12, .03, 0) for k in range(5)]
    for q in ps: h = u(.4, .9); p.c("Ivory", .17, h, (q[0], h / 2, q[2]), seg=9); p.o("Ivory", .24, (q[0], .06, q[2]), 1, (1, .3, 1), .3); P("Flame").o("Glow", .09, (q[0], h + .12, q[2]), 2, (1, 1.9, 1))
    p.o("Fossil", .42, (0, .42, 0), 3, (.9, 1, 1.1), .05); [p.o("Black", .1, (s * .15, .46, -.4), 2) for s in (-1, 1)]; p.o("Black", .05, (0, .33, -.45), 1); [p.r("Fossil", (u(-1, 1), .08, u(-1, 1)), (u(-1.3, 1.3), .1, u(-1.3, 1.3)), .07, 6) for _ in range(6)]
@item("PropHoist")
def _(P):  # the evacuation hoist: a mast on the wall side, a platform that comes down inside it
    m = P("Mast")
    for x in (-4.4, 4.4): m.i("RustIron", (x, 0, 3.6), (x, 18, 3.6), .9, .9, .16); m.b("Concrete", (1.8, .8, 1.8), (x, .4, 3.6), bevel=.1); [m.r("RustIron", (x, 1 + k * 3, 3.6), (-x, 4 + k * 3, 3.6), .09, 6) for k in range(5)]
    m.i("RustPaint", (-5, 18, 3.6), (5, 18, 3.6), 1, 1.4, .2); m.i("RustPaint", (0, 18.4, 4), (0, 18.4, -1.5), .8, 1.1, .16); m.c("RustIron", .8, .5, (0, 17.7, 0), "x", 16)
    m.b("RustPaint", (1.5, 3.6, 1.1), (6.2, 1.8, 2.8), bevel=.1); m.b("DarkSteel", (1.2, 1, .1), (6.2, 2.9, 2.2), bevel=.03); m.b("ButtonRed", (.5, .5, .2), (6.2, 1.8, 2.2), bevel=.08); m.sign("lift", 3.4, 1.7, (0, 9.5, 3.1)); m.c("DarkSteel", .35, .3, (6.2, 3.75, 2.8), seg=10); P("Lamp").o("RedGlow", .32, (6.2, 4.1, 2.8), 2)
    f = P("Platform"); f.b("RustIron", (8, .35, 6.4), (0, .3, 0), bevel=.05); [f.b("Steel", (7.6, .06, .16), (0, .5, -2.9 + k * .42), bevel=0) for k in range(15)]; f.sign("hazard", 8, .35, (0, .3, -3.24)); 
    for x in (-3.8, 3.8):
        for z in (-3, 3): f.r("RustIron", (x, .4, z), (x, 4, z), .11, 7)
        f.r("Yellow", (x, 4, -3), (x, 4, 3), .11, 7); f.r("RustIron", (x, 2.2, -3), (x, 2.2, 3), .08, 7); f.r("DarkSteel", (x, 4, 0), (0, 9, 0), .06, 6)
    f.r("Yellow", (-3.8, 4, 3), (3.8, 4, 3), .11, 7); f.r("DarkSteel", (0, 9, 0), (0, 17, 0), .08, 6); f.o("Yellow", .4, (0, 9, 0), 2)

objs = []; report = []
for i, (n, ps) in enumerate(ITEMS.items()):
    for p in ps: objs += p.finish(n, Vector((i * 12, 0, 0)))
if RENDER:
    want = [a for a in sys.argv if a in ITEMS]; every = want or [n for n in ITEMS if not n.startswith("Prop") or n in ("PropRuby", "PropRelic", "PropDocuments", "PropCase")]
    shard = next((a for a in sys.argv if "/" in a and a.replace("/", "").isdigit()), None)
    if shard: a, b = map(int, shard.split("/")); every = every[a::b]
    for n in every:
        c = [o for o in objs if o.name.startswith(n + "__")]
        for o in bpy.data.objects: o.hide_render = o not in c
        bpy.context.view_layer.update(); pts = [o.matrix_world @ v.co for o in c for v in o.data.vertices]; lo = Vector(map(min, zip(*pts))); hi = Vector(map(max, zip(*pts))); ctr = (lo + hi) / 2; rad = max((q - ctr).length for q in pts)
        v = Vector((.5, -1, .5)).normalized(); s = rad ** 2
        render(f"{OUT}/icons/{n}.png", ctr + v * rad * 4.5, ctr, [(ctr + Vector((-1.5, -2, 2)) * rad, 330 * s, (1, .86, .68), .3 * rad), (ctr + Vector((2, 1, 1.5)) * rad, 260 * s, (.62, .76, 1), .3 * rad)], (192, 192), 16, 70, True, .35)
else:
    bake_ao(objs, 8, 1.2); [finish_all("items_" + n.lower(), n) for n in ("Gear", "Loot", "Prop")]
