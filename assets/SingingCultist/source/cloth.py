"""The clothes. Each sheet is cut too big on a fine grid and falls over what is under it; the game mesh takes every nth point and the
folds between go into the normal map. Two meshes: Cloak (cloak, mantle, hood, wraps) and Gown (gown, sleeves, stole, cords)."""
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
from skeleton import *
from drape import solve
from scipy.ndimage import distance_transform_edt
DRAFT = "draft" in sys.argv; FINE = 3; rng = np.random.default_rng(7); N = 1024
bpy.ops.wm.read_factory_settings(use_empty=True)

# ---------------------------------------------------------------- the stand-in bodies the cloth falls on
def field():
    S = Sculpt((-2.9, -2.4, -0.3), (2.9, 3.4, 10.9), 0.06); S.d[:] = 3.0; return S
M = field(); M.cap((0, .24, 7.2), (0, .20, 5.0), .60, .62, k=.3); M.ell((0, .14, 7.5), (.92, .58, .52), k=.3)
for x in (1, -1):
    M.cap((x * .40, .12, 5.0), (x * .54, .1, 2.4), .36, .26, k=.2); M.cap((x * .54, .1, 2.4), (x * .56, .12, .3), .26, .2, k=.2); M.ell((x * .66, -.45, .1), (.24, .55, .16), k=.1)
AF = field()
for s in "LR":
    sh, el, wr = ARM[s]; AF.cap(sh, el, .2, .16, k=.05); AF.cap(el, wr, .16, .11, k=.05); AF.cap(wr, HANDTIP[s], .16, .10, k=.05)
M2 = field(); M2.d = M.d.copy() - 0.10  # what the cloak falls over: the gown and the sleeves
for s in "LR":
    sh, el, wr = ARM[s]; M2.ell(sh + V(0, 0, -.05), (.36, .38, .30), k=.2); M2.cap(sh, el, .36, .37, k=.2); M2.cap(el, wr, .37, .52, k=.2)
M2.cap((0, .02, 8.0), (0, -.3, 8.7), .34, .30, k=.2)
M2.ell((-.10, .62, 7.72), (.62, .52, .62), k=.35)  # its back is not right
M3 = field(); M3.d = M2.d - 0.13
MH = field(); MH.ell(HEAD + V(0, .20, .02), (.55, .66, 1.05), k=.1); MH.ell(HEAD + V(0, -.05, -.75), (.40, .42, .60), k=.1); MH.cap((0, -.36, 8.6), (0, .02, 8.0), .46, .74, k=.3)

def drape(name, fn, A, ts, hem, pin, body, closed=True, **k):
    AA = np.interp(np.linspace(0, len(A) - 1, (len(A) - 1) * FINE + 1), range(len(A)), A); TT = np.interp(np.linspace(0, len(ts) - 1, (len(ts) - 1) * FINE + 1), range(len(ts)), ts); nc = len(AA) - (1 if closed else 0)
    P = np.array([fn(AA[:nc], np.array([t * (hem(a) if hem else 1.0) for a in AA[:nc]])) for t in TT]); P0 = P.copy(); P = P + np.random.default_rng(2).normal(0, .004, P.shape)
    w = np.array([[1 - pin(a, t) for a in AA[:nc]] for t in TT])
    co = solve(P, w, closed, body=body, **{**dict(gu=1.07, gv=1.03, bend=.35, thick=.04), **k, **({"steps": 90} if DRAFT else {})})
    assert np.isfinite(co).all() and np.abs(co).max() < 12, name
    print("draped", name, co.shape[:2], "moved %.2f" % np.linalg.norm(co - P0, axis=2).mean()); return np.concatenate([co, co[:, :1]], 1) if closed else co

# ---------------------------------------------------------------- building the game meshes
REG = {"cloak": (0, .26, .62, .74), "mantle": (0, 0, 1, .26), "hood": (.62, .66, .38, .34), "cowl": (.62, .50, .38, .16), "hoodin": (.62, .38, .38, .12), "in": (.62, .30, .25, .08), "strip": (.88, .30, .12, .08),
       "gown": (0, .42, 1, .58), "slvL": (0, 0, .36, .42), "slvR": (.36, 0, .36, .42), "stole0": (.72, 0, .10, .42), "stole1": (.82, 0, .10, .42), "rope": (.92, .2, .08, .22), "in2": (.92, .1, .08, .1), "strip2": (.92, 0, .08, .1)}
def uv(reg, u, v):
    x, y, w, h = REG[reg]; m = .003; return (x + m + min(max(u, 0), 1) * (w - 2 * m), y + m + min(max(v, 0), 1) * (h - 2 * m))
class Bag:
    def __init__(s, name): s.name, s.v, s.f, s.uv, s.h = name, [], [], [], []
    def add(s, p, hold): s.v.append(np.asarray(p, float)); s.h.append(hold); return len(s.v) - 1
    def face(s, idx, uvs): s.f.append(list(idx)); s.uv.append(list(uvs))
    def make(s):
        o = obj(s.name, s.v, s.f); L = o.data.uv_layers.new(name="UV"); assert len(o.data.polygons) == len(s.uv)
        for p, q in zip(o.data.polygons, s.uv):
            for li, c in zip(p.loop_indices, q): L.data[li].uv = c
        return o
CLK, GWN = Bag("Cloak"), Bag("Gown"); TEAR = rng.random((211, 61))
def sheet(bag, reg, inreg, D, A, hold, inside=.05, bites=0.0):
    """the game mesh of a draped sheet: every FINE-th point, with an inner skin `inside` behind it. bites = holes torn at the hem"""
    G = D[::FINE, ::FINE]; R, C = G.shape[:2]; e1 = np.gradient(G, axis=0); e2 = np.gradient(G, axis=1); closed = np.linalg.norm(D[:, 0] - D[:, -1]) < 1e-6
    if closed: e2[:, 0] = e2[:, -1] = (G[:, 1] - G[:, -2]) / 2
    nn = np.cross(e1, e2); nn /= np.maximum(np.linalg.norm(nn, axis=2, keepdims=True), 1e-9); sgn = np.sign(np.sum(nn * (G - G.mean(1, keepdims=True)) * V(1, 1, 0))) or 1; nn *= sgn
    gone = {(i, c) for i in range(R - 1) for c in range(C - 1) if bites and ((i == R - 2 and TEAR[c, i] < bites) or (i == R - 3 and TEAR[c, i + 1] < bites and TEAR[c, i] < bites * .7))}
    for side in ((0, 1) if inside else (0,)):
        idx = {(i, c): bag.add(G[i, c] - nn[i, c] * (inside or 0) * side * (1 if i < R - 1 else .4), hold(A[c], i / (R - 1))) for i in range(R) for c in range(C)}
        for i in range(R - 1):
            for c in range(C - 1):
                if (i, c) in gone: continue
                q = [(i, c), (i + 1, c), (i + 1, c + 1), (i, c + 1)]; q = q if (sgn > 0) != bool(side) else q[::-1]
                bag.face([idx[x] for x in q], [uv(inreg if side else reg, x[1] / (C - 1), 1 - x[0] / (R - 1)) for x in q])
def near(prefix, f, t, base, closed=True):
    """who holds a point f chains round and t down: two neighbouring chains, the joint by height; `base` above them"""
    n, stops = CH[prefix]; J = len(stops) - 1; f = f - .5 if closed else min(max(f, 0), n - 1 - 1e-6); k0 = math.floor(f); w1 = float(sm(0, 1, f - k0)); g = float(sm(stops[0] - .10, stops[0] + .06, t))
    out = {b: w * (1 - g) for b, w in base.items()}; j = float(np.interp(t, [(stops[i] + stops[i + 1]) / 2 for i in range(J)], range(J))); j0 = int(min(j, J - 1)); j1 = min(j0 + 1, J - 1)
    for k, wk in ((k0, 1 - w1), (k0 + 1, w1)):
        for jj, wj in ((j0, 1 - (j - j0)), (j1, j - j0)):
            if wk * wj > 0:
                b = f"{prefix}{k % n if closed else min(k, n - 1)}_{jj}"; out[b] = out.get(b, 0) + g * wk * wj
    return {b: w for b, w in out.items() if w > .01}
def trunk(z):
    k = float(np.interp(z, [5.2, 6.0, 6.9, 7.8], [0, 1, 1.4, 2])); n = ("Hips", "Spine", "Chest"); j = int(min(k, 1)); return {n[j]: 1 - (k - j), n[j + 1]: k - j}
def shoulder(a, t, most):  # cloth lying on a shoulder goes partly with that arm
    w = most * float(sm(.05, .22, t)) * abs(math.sin(a)) ** 3 * (1 if math.cos(a) < .7 else .5); return {"Chest": 1 - w, "UpperL" if math.sin(a) > 0 else "UpperR": w}
jag = lambda a, s: .5 * math.sin(a * 13 + s) + .3 * math.sin(a * 23 + 2 * s) + .35 * math.sin(a * 41 + 3 * s)
around = lambda n: np.linspace(0, TAU, n + 1)
SH = {}  # every draped sheet, for the textures
def make(bag, reg, inreg, fn, A, ts, hem, pin, body, hold, inside=.05, bites=0.0, closed=True, **k):
    D = drape(reg, fn, A, ts, hem, pin, body, closed, **k); SH[reg] = D
    sheet(bag, reg, inreg, D, A, lambda a, r: hold(a, float(np.interp(r * (len(ts) - 1), range(len(ts)), ts)) * (hem(a) if hem else 1)), inside, bites); return D
top = lambda k: lambda a, t: 1.0 if t < k else 0.0

# the gown: plain, dragging on the floor
TG = np.concatenate([np.linspace(0, .85, 15), [.90, .95, 1.0]]); HG = lambda a: .985 + .03 * jag(a, 2)
DG = make(GWN, "gown", "in2", gown, around(66), TG, HG, lambda a, t: 1.0 if t < .02 else (.4 if .28 < t < .33 else 0), M, lambda a, t: near("Robe", a / TAU * 10, t, trunk(7.35 - 7.25 * t)), inside=None, bites=.18, gu=1.05, bend=.4)
for s in "LR":
    def hs(a, t, s=s):
        k = float(sm(.34, .56, t)); return near("Slv" + s, (a % TAU) / TAU * 4, t, {"Upper" + s: 1 - k, "Fore" + s: k} if t > .08 else {"Upper" + s: .6, "Chest": .4})
    make(GWN, "slv" + s, "in2", SLEEVE[s], around(26), np.linspace(0, 1, 15), lambda a, s=s: .93 + .06 * jag(a, 3 if s == "L" else 5), lambda a, t: 1.0 if t < .05 else (.3 if .5 < t < .56 else 0), AF, hs, inside=.04, bites=.12, gu=1.10, gv=1.10, bend=.25, thick=.03)
# the great cloak, over all that
TC = np.concatenate([[0, .03, .065], np.linspace(.11, .86, 15), [.91, .955, 1.0]]); HC = lambda u: .97 + .032 * jag(u * 2.1, 1) - .05 * float(sm(.80, 1, abs(u)))
amid = lambda u, t: u * float(np.interp(t, [0, .08, .3, .6, 1], [2.55, 2.45, 2.02, 1.92, 2.10])); AC = np.linspace(-1, 1, 73)
make(CLK, "cloak", "in", cloak, AC, TC, HC, top(.05), M2, lambda u, t: near("Cape", (u + 1) * 4, t, shoulder(amid(u, t), t, .30), closed=False), inside=.055, bites=.22, closed=False, gu=1.06, bend=.45)
# the mantle: heavy, stiff with dirt, torn deepest at its left
HM = lambda a: .80 + .055 * jag(a, 5) + .17 * float(sm(.2, 1, math.sin(a + .5)))
make(CLK, "mantle", "in", mantle, around(84), np.concatenate([[0, .06], np.linspace(.12, .9, 8), [1.0]]), HM, top(.08), M3, lambda a, t: near("Mant", (a % TAU) / TAU * 9, t, shoulder(a, t * .5, .42)), inside=.055, bites=.28, gu=1.05, bend=.5)
# the wraps at its neck
def cowl(a, t):
    z = np.interp(t, [0, .2, .5, .75, 1], [8.42, 8.62, 8.48, 8.24, 7.98]) + .20 * np.cos(a) - .04 * np.sin(a + .7); r = np.interp(t, [0, .2, .5, .75, 1], [.40, .56, .72, .88, 1.02]); turn = .05 * np.sin(t * 15 + a + 1.2) + .02 * np.sin(a * 7 + t * 8)
    p = ring(a, (r + turn) * 1.04, (r + turn) * (1 - .08 * t)); p[..., 1] += np.interp(t, [0, 1], [-.22, .0]); p[..., 2] = z + turn * .5; return p
make(CLK, "cowl", "in", cowl, around(44), np.linspace(0, 1, 11), None, lambda a, t: .9 if t < .05 else 0, M3, lambda a, t: {"Neck": 1 - float(sm(.1, .75, t)), "Chest": float(sm(.1, .75, t))}, inside=None, gu=1.12, gv=1.14, bend=.12, thick=.03, steps=130)
# the hood: too big, its mouth hanging forward over the mask, a dead weight of cloth at the back
def hood(a, t):
    c = np.stack([np.interp(t, [0, .3, .65, 1], q) for q in ([0, 0, 0, 0], HEAD[1] + V(-.34, .10, .72, .84), HEAD[2] + V(.06, .08, -.10, -1.0))], -1)
    rx = np.interp(t, [0, .06, .35, .7, 1], [.565, .66, .80, .88, .90]); rz = np.interp(t, [0, .06, .35, .7, 1], [1.02, 1.10, 1.14, 1.05, .80]); lowr = np.where(np.cos(a) < 0, 1 + .30 * (1 - t), 1.0)
    w = .02 * np.sin(a * 4 + t * 6) + (.035 * np.sin(a * 7 - t * 9 + 2) + .028 * np.sin(t * 17 + 2 * np.cos(a))) * sm(.05, .3, t); ti = 1.45 * sm(.35, 1, t)
    p = c + np.stack([np.sin(a) * (rx + w), np.cos(a) * (rz + w) * lowr * np.sin(ti), np.cos(a) * (rz + w) * lowr * np.cos(ti)], -1)
    p[..., 1] += (-.16 * np.cos(a) + .34 * np.maximum(0, -np.cos(a)) + .10 * np.sin(a) ** 2) * (1 - t) ** 2 + .22 * np.maximum(0, np.cos(a)) ** 3 * np.exp(-((t - .5) / .2) ** 2); p[..., 0] += .05 * np.maximum(0, np.cos(a)) * (1 - t); return p
make(CLK, "hood", "hoodin", hood, around(66), np.concatenate([[0, .03, .08], np.linspace(.15, 1, 11)]), None, lambda a, t: 1.0 if t > .93 else (.93 if t < .05 else .08), MH, lambda a, t: {"Head": 1 - float(sm(.62, .95, t)), "Neck": float(sm(.62, .95, t))}, inside=.07, gu=1.09, gv=1.12, steps=140, bend=.12, grav=6, thick=.05)

# ---------------------------------------------------------------- the small things
DQ = DG.reshape(-1, 3)
def front_y(x, z, w=.13):  # where the front of the draped gown is
    m = (np.abs(DQ[:, 0] - x) < w) & (np.abs(DQ[:, 2] - z) < .12) & (DQ[:, 1] < .2); return DQ[m, 1].min() if m.any() else -0.9
gown_hold = lambda p: near("Robe", (math.atan2(p[0], p[1] - .15) % TAU) / TAU * 10, (7.35 - p[2]) / 7.25, trunk(p[2])) if p[2] < 7.6 else {"Chest": 1.0}
for k, (x0, zb, wd) in enumerate(((.33, 1.75, .19), (-.31, 1.35, .19))):  # the stole: two bands, the chant sewn down them
    zs = np.linspace(8.05, zb, 33); ys = np.array([front_y(x0, min(z, 7.2)) for z in zs]); ys = cv2.GaussianBlur(ys[:, None].astype(np.float32), (1, 5), 1.0)[:, 0] - .045; ys[:5] = np.interp(zs[:5][::-1], [zs[4], zs[0]], [ys[4], -.62])[::-1]; R = []
    for i, z in enumerate(zs):
        c = V(x0 * (1 + .10 * (8 - z) / 6) - math.copysign(.06, x0) * float(sm(7.2, 8, z)) + .02 * math.sin(z * 2 + k), ys[i], z); tw = .05 * math.sin(z * 1.7 + 2 * k)
        R.append(([c + V(q * wd, tw * q + (.035 * q * q if i < 30 else -.02), .05 * jag(q + k, 3) * (i == 32)) for q in (-1, -.5, 0, .5, 1)], gown_hold(c)))
    for side in (0, 1):
        I = [[GWN.add(p + V(0, .03 * side, 0), h) for p in row] for row, h in R]
        for i in range(32):
            for c in range(4):
                q = [(i, c), (i + 1, c), (i + 1, c + 1), (i, c + 1)]; q = q[::-1] if side else q
                GWN.face([I[a][b] for a, b in q], [uv("in2" if side else f"stole{k}", b / 4, 1 - a / 32) for a, b in q])
def rope(bag, pts, r, hold, n=5, reg="rope"):
    P = np.asarray(pts, float); T = np.gradient(P, axis=0); T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9); I = []; L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]); m = len(P) - 1
    for i, (p, t) in enumerate(zip(P, T)):
        a = np.cross(t, V(.3, .2, 1) if abs(T[0][2]) < .8 else V(1, .2, 0)); a /= np.linalg.norm(a); b = np.cross(t, a); rr = r(i / m) if callable(r) else r
        I.append([bag.add(p + (a * math.cos(q) + b * math.sin(q)) * rr, hold(i / m, p)) for q in np.linspace(0, TAU, n, endpoint=False)])
    for i in range(m):
        for c in range(n):
            q = [(i, c), (i, c + 1), (i + 1, c + 1), (i + 1, c)]; bag.face([I[a][b % n] for a, b in q], [uv(reg, b / n, L[a] / max(L[-1], .01) * min(1, L[-1] * .4)) for a, b in q])
W_ = []
for a in np.linspace(0, TAU, 41):  # the cord round its waist: twice round, sagging in front
    d = V(math.sin(a), math.cos(a), 0); z = 5.36 - .20 * max(0, -math.cos(a)); m = np.abs(DQ[:, 2] - z) < .12; e = DQ[m] - V(0, .16, 0); rr = np.linalg.norm(e[:, :2], axis=1); sel = (e[:, :2] @ d[:2]) / np.maximum(rr, 1e-6) > .985
    W_.append(V(0, .16, z) + d * (rr[sel].max() if sel.any() else .8))
W_ = np.array(W_); fat = lambda k: W_ + (W_ - V(0, .16, 0)) * V(1, 1, 0) * k; gh = lambda t, p: gown_hold(p)
rope(GWN, fat(.05), .036, gh); rope(GWN, fat(.045) + np.stack([0 * W_[:, 0], 0 * W_[:, 0], .075 + .02 * np.sin(np.linspace(0, 19, 41))], 1), .034, gh)
kn = V(.34, front_y(.34, 5.16) - .08, 5.20); kh = gown_hold(kn)
rope(GWN, [kn + V(.05, .02, .03), kn + V(-.03, -.04, .0), kn + V(.03, -.05, -.07), kn + V(0, 0, -.03)], .045, lambda t, p: kh)
rope(GWN, spline([kn, (kn + BELL) / 2 + V(.02, -.02, .12), BELL + V(0, 0, .27)], 8), .021, lambda t, p: {"Bell": 1.0} if t > .12 else kh)
rope(GWN, spline([kn, kn + V(-.10, -.05, -.4), kn + V(-.08, .0, -1.0), kn + V(-.14, -.02, -1.55)], 12), lambda t: .026 if t < .9 else .045, gh)
for x in (1, -1):  # what ties the jaw on
    a, b = HEAD + V(x * .385, -.17, .06), HEAD + V(x * .30, -.22, -.44); j = lambda t, p: {"Head": 1 - float(sm(.25, .8, t)), "Jaw": float(sm(.25, .8, t))}
    rope(GWN, spline([a + V(-x * .03, .05, .02), a + V(x * .03, -.03, 0), (a + b) / 2 + V(x * .055, -.05, 0), b + V(x * .035, -.03, 0), b + V(-x * .02, .05, 0)], 11), .0135, j, n=4)
    rope(GWN, spline([b + V(x * .035, -.03, 0), b + V(x * .05, -.05, -.10), b + V(x * .03, -.03, -.24)], 5), .010, lambda t, p: {"Jaw": 1.0}, n=4)
def strip(bag, p0, length, width, hold, seg=4, out=V(0, -1, 0), sway=.10, reg="strip"):
    ph = rng.uniform(0, 9); side = np.cross(out, V(0, 0, 1)); side /= max(np.linalg.norm(side), 1e-6); tw = rng.uniform(-.9, .9); u0 = rng.uniform(0, .8); L = []
    for i in range(seg + 1):
        s = i / seg; w = width * (1 - .5 * s); c = p0 + V(0, 0, -length * s) + side * sway * length * (math.sin(ph + s * 6) + .6 * math.sin(ph * 2 + s * 11)) * s + out * rng.uniform(.02, .08) * s; c[2] = max(c[2], .03)
        an = tw * s * 2.4; d = side * math.cos(an) + np.cross(side, V(0, 0, 1)) * math.sin(an); L.append([bag.add(c + e * d * w / 2, hold) for e in (-1, 1, -1, 1)] + [1 - s])
    for (a, b, a2, b2, v0), (c, d, c2, d2, v1) in zip(L, L[1:]):
        t = [(u0, v0), (u0, v1), (u0 + .1, v1), (u0 + .1, v0)]; bag.face((a, c, d, b), [uv(reg, *y) for y in t]); bag.face((b2, d2, c2, a2), [uv(reg, *y) for y in t[::-1]])
def fray(bag, reg, A, hold, n, ln, reg2, wd=.018):  # threads worked loose all along a torn edge
    D = SH[reg]
    for _ in range(n):
        c = int(rng.integers(1, D.shape[1] - 1)); p = D[D.shape[0] - 1 - int(rng.integers(0, 4)), c]; a = A[0] + (A[-1] - A[0]) * c / (D.shape[1] - 1); o = V(p[0], p[1] - .15, 0); o /= max(np.linalg.norm(o), 1e-6)
        strip(bag, p, rng.uniform(*ln), wd * rng.uniform(.8, 1.9), hold(a), seg=int(rng.integers(1, 4)), out=o, sway=.14, reg=reg2)
fray(CLK, "mantle", around(84), lambda a: near("Mant", (a % TAU) / TAU * 9, HM(a), {"Chest": 1.0}), 150, (.10, .62), "strip"); fray(CLK, "cloak", AC, lambda u: near("Cape", (u + 1) * 4, HC(u), {"Chest": 1.0}, closed=False), 60, (.05, .2), "strip")
for s in "LR": fray(GWN, "slv" + s, around(26), lambda a, s=s: near("Slv" + s, (a % TAU) / TAU * 4, 1.0, {"Fore" + s: 1.0}), 34, (.08, .5), "strip2")
for k in range(2):  # and off the ends of the stole
    for _ in range(9):
        x, z = (.36, -.36)[k] + rng.uniform(-.18, .18), (1.75, 1.35)[k]; p = V(x, front_y(x, z) - .05, z + .03); strip(GWN, p, rng.uniform(.2, .45), .022, gown_hold(p), seg=2, reg="strip2")
for x, y, z, l in ((-.62, -.30, 8.75, 1.5), (-.70, -.1, 8.6, 1.1), (.66, -.22, 8.65, 1.25)):  # strips of older cloth, tied on at the neck
    strip(CLK, V(x, y, z), l, .085, {"Chest": .5, "Neck": .5}, seg=7, out=V(math.copysign(.6, x), -.8, 0), sway=.05)

# ---------------------------------------------------------------- the textures
def nrm_of(G, closed):
    H = np.concatenate([G[:, -3:-1], G, G[:, 1:3]], 1) if closed else np.pad(G, ((0, 0), (2, 2), (0, 0)), "edge"); du = np.gradient(H, axis=1)[:, 2:-2]; dv = np.gradient(G, axis=0); n = np.cross(du, dv); return n / np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-9), du, dv
def folds(D):
    """in grid space: the fine drape's normal as seen from the game mesh, how deep in a fold each point lies, and its outward normal"""
    closed = np.linalg.norm(D[:, 0] - D[:, -1]) < 1e-6; nh, _, _ = nrm_of(D, closed); R, K = D.shape[:2]
    up = lambda G: np.stack([cv2.warpAffine(G[..., q].astype(np.float32), np.float32([[1 / FINE, 0, 0], [0, 1 / FINE, 0]]), (K, R), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE) for q in range(3)], -1)
    nl, du, dv = nrm_of(D[::FINE, ::FINE], closed); nl, du, dv = up(nl), up(du), up(dv); nl /= np.linalg.norm(nl, axis=2, keepdims=True); T = du - nl * (du * nl).sum(2, keepdims=True); T /= np.maximum(np.linalg.norm(T, axis=2, keepdims=True), 1e-9)
    B = np.cross(nl, T); B *= np.sign((B * -dv).sum(2, keepdims=True) + 1e-12); out = np.sign((nh * (D - D.mean(1, keepdims=True)) * V(1, 1, 0)).sum()); n = np.stack([(nh * T).sum(2), (nh * B).sum(2), np.maximum((nh * nl).sum(2), .15)], -1)
    P = np.concatenate([D[:, -25:-1], D, D[:, 1:25]], 1) if closed else np.pad(D, ((0, 0), (24, 24), (0, 0)), "edge"); cav = np.zeros((R, K), np.float32)
    for sg, wt in ((1.5, 5.0), (4, 3.2), (9, 1.6)): cav += wt * ((np.stack([cv2.GaussianBlur(P[..., q].astype(np.float32), (0, 0), sg) for q in range(3)], -1)[:, 24:-24] - D) * nh * out).sum(2)
    return n, cav, nh * out
class Sheet:
    def __init__(s): s.c = np.zeros((N, N, 3), np.float32); s.h = np.zeros((N, N), np.float32); s.r = np.full((N, N), .94, np.float32); s.n = np.zeros((N, N, 3), np.float32); s.n[..., 2] = 1
    def slot(s, reg): x, y, w, h = [int(round(q * N)) for q in REG[reg]]; return slice(N - y - h, N - y), slice(x, x + w)
def weave(h, w, seed, period=4.4):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); r = np.random.default_rng(seed); nz = lambda gy, gx: cv2.resize(r.random((max(int(gy), 2), max(int(gx), 2)), np.float32), (w, h), interpolation=cv2.INTER_CUBIC) - .5
    wx, wy = nz(h / 40, w / 40) * 5, nz(h / 40, w / 40) * 5; return np.sin((xx + wx) * TAU / period) * np.sin((yy + wy) * TAU / period) * (.6 + nz(h / 8, w / 8)) + .8 * nz(h / 2, w / 26) + .8 * nz(h / 26, w / 2)
def cloth_tex(S, reg, base, seed, dust=1.0, mud=1.0):
    """old heavy wool, never plain black: dirt from the floor up, dust where things settle, pale where it rubs, dark in the folds"""
    D = SH[reg]; sl = S.slot(reg); H, W = S.h[sl].shape; n, cav, nw = folds(D); rs = lambda a: cv2.resize(a.astype(np.float32), (W, H), interpolation=cv2.INTER_CUBIC); pos, nw, n, cav = rs(D), rs(nw), rs(n), rs(cav); P = pos.reshape(-1, 3); F = lambda a: a.reshape(H, W)
    a, b, f = F(noise3(P, 1.3, seed)), F(noise3(P, .30, seed + 1)), F(noise3(P, .05, seed + 2, 3)); st = F(noise3(P, (.10, .10, 1.6), seed + 3)); wv = weave(H, W, seed)
    c = np.ones((H, W, 3), np.float32) * np.array(base) * (.62 + .50 * a + .30 * (b - .5) + .34 * (st - .5) + .30 * (f - .5) + .055 * wv)[..., None]
    def over(col, k):
        nonlocal c; k = np.clip(k, 0, 1)[..., None]; c = c * (1 - k) + np.array(col) * k
    over([.175, .135, .10], .60 * sm(.55, .85, F(noise3(P, .7, seed + 4))))  # brown rot
    blot = F(noise3(P, .8, seed + 5, 5)); over([.07, .06, .055], .7 * np.exp(-((blot - .60) / .010) ** 2) + .35 * sm(.60, .64, blot))  # water, dried, with its dark tide line
    over(np.array(base) * 1.75 + .02, .50 * sm(.02, .10, -cav) * (.4 + b))  # rubbed pale along the ridges
    over([.36, .345, .315], dust * .55 * sm(.35, .95, nw[..., 2]) * sm(.30, .7, a * .5 + b * .5))
    over([.21, .165, .12], mud * .80 * sm(1.7, .15, pos[..., 2] - 1.1 * (b - .5) - .5 * (st - .5))); over([.085, .065, .05], mud * .65 * sm(.45, .05, pos[..., 2] - .3 * (f - .5)))
    c *= np.clip(1 - np.maximum(cav, 0) * 2.0, .28, 1)[..., None]; S.c[sl] = c; S.n[sl] = n; S.h[sl] = 1.0 * wv + .9 * (f - .5) + .8 * (st - .5); S.r[sl] = np.clip(.93 + .06 * (b - .5) - .10 * sm(.60, .64, blot), 0, 1)
A_, B_ = Sheet(), Sheet()
cloth_tex(A_, "cloak", (.255, .248, .246), 60); cloth_tex(A_, "mantle", (.285, .268, .250), 70, 1.3, .0); cloth_tex(A_, "hood", (.250, .242, .236), 80, 1.4, 0); cloth_tex(A_, "cowl", (.27, .245, .22), 90, .7, 0); cloth_tex(B_, "gown", (.20, .18, .168), 100, .5, 1.1)
for s in "LR": cloth_tex(B_, "slv" + s, (.225, .208, .195), 110 + ord(s), .5, 0)
def plain(S, reg, base, seed):
    sl = S.slot(reg); H, W = S.h[sl].shape; wv = weave(H, W, seed); g = cv2.resize(np.random.default_rng(seed).random((6, 9), np.float32), (W, H), interpolation=cv2.INTER_CUBIC); S.c[sl] = np.clip(np.array(base) * (.6 + .6 * g + .12 * wv)[..., None], 0, 1); S.h[sl] = wv
plain(A_, "in", (.115, .105, .098), 1); plain(A_, "strip", (.17, .155, .14), 2); plain(B_, "in2", (.10, .09, .085), 3); plain(B_, "strip2", (.16, .145, .13), 4); plain(A_, "hoodin", (.085, .078, .074), 5)
sl = B_.slot("rope"); H, W = B_.h[sl].shape; yy, xx = np.mgrid[0:H, 0:W]; tw = np.sin((xx / W * 2 + yy / 9.0) * TAU); B_.c[sl] = (np.array([.29, .235, .165]) * (.62 + .30 * tw)[..., None]).astype(np.float32); B_.h[sl] = 2.4 * tw
# the stole: grey linen, and down it a chant in square notes on four lines, sewn in thread the colour of old blood. The words are gone
for k in range(2):
    sl = B_.slot(f"stole{k}"); H, W = B_.h[sl].shape; r = np.random.default_rng(50 + k); wv = weave(H, W, 40 + k, 3.6); up_ = lambda s: cv2.resize(r.random(s, np.float32), (W, H), interpolation=cv2.INTER_CUBIC); g, g2 = up_((30, 5)), up_((90, 16)); Z = 4; I = np.zeros((H * Z, W * Z), np.float32)
    x = lambda q: int((.24 + .13 * q) * W * Z)
    for q in range(4): cv2.line(I, (x(q), int(.03 * H * Z)), (x(q) + int(r.integers(-6, 6)), int(.965 * H * Z)), .45, Z)
    y, q, w = .05, 1.5, int(.050 * W * Z)
    while y < .95:
        q = float(np.clip(q + r.choice([-1, -.5, .5, 1, 0]), -.5, 3.5)); X, Y = x(q), int(y * H * Z); m_ = r.random(); j = lambda: int(r.integers(-4, 5))
        cv2.fillPoly(I, [np.int32([[X - w, Y - w], [X + w, Y - w + j()], [X + w, Y + w], [X - w, Y + w + j()]])], 1.0)
        if m_ < .3: cv2.line(I, (X + w - Z, Y), (X + w - Z, Y + int(.030 * H * Z)), 1.0, Z + 2)
        if m_ > .72: X = x(float(np.clip(q + 1, 0, 3.5))); cv2.fillPoly(I, [np.int32([[X - w, Y + w], [X + w, Y + w], [X + w, Y + 3 * w], [X - w, Y + 3 * w]])], 1.0)
        y += r.choice([.024, .030, .045, .075])
    ink = cv2.resize(I, (W, H), interpolation=cv2.INTER_AREA); u = np.arange(W) / W; ed = np.minimum(u, 1 - u)[None]; hemst = ((np.abs(ed - .075) < .018) & ((np.arange(H)[:, None] // 5) % 2 == 0)).astype(np.float32)
    c = np.array([.345, .315, .265]) * (.62 + .5 * g + .25 * (g2 - .5) + .06 * wv)[..., None] * (1 - .75 * sm(.05, 0, ed)[..., None]); worn = np.clip(1.25 - 1.1 * sm(.5, .8, g2) - .5 * sm(.55, .9, g), 0, 1); k_ = (ink * worn * .88)[..., None]
    c = (c * (1 - k_) + np.array([.125, .040, .034]) * k_) * (1 - .5 * hemst[..., None]); low = .62 * sm(.55, 1.0, np.arange(H)[:, None] / H + .25 * (g - .5))[..., None]; B_.c[sl] = c * (1 - low) + np.array([.10, .075, .055]) * low; B_.h[sl] = wv + 1.8 * ink + 1.5 * hemst; B_.r[sl] = .92
OBJ = {"Cloak": CLK.make(), "Gown": GWN.make()}; print("cloth tris", {k: tris(o) for k, o in OBJ.items()})
for o, b in zip(OBJ.values(), (CLK, GWN)): weigh(o, sk, lambda i, p, h=b.h: h[i])
# light reaches less and less in between the layers: baked with everything in place
for f, names in (("_body", ("Arm_L", "Arm_R", "Skull", "Foot_L", "Foot_R", "Bell")), ("_mask", ("Mask", "Jaw"))):
    with bpy.data.libraries.load(f"{OUT}/source/{f}.blend") as (a, b): b.objects = [n for n in a.objects if n in names]
    for o in b.objects: bpy.context.collection.objects.link(o)
for S, name in ((A_, "Cloak"), (B_, "Gown")):
    q = bake(OBJ[name], None, N // 2, ao_dist=.9, samples=4 if DRAFT else 12); ao = q["ao"][tuple(distance_transform_edt(~q["mask"], return_distances=False, return_indices=True))]
    ao = cv2.resize(cv2.GaussianBlur(ao.astype(np.float32), (0, 0), 1.2), (N, N), interpolation=cv2.INTER_CUBIC); S.c *= (.30 + .70 * np.clip(ao * 1.25, 0, 1))[..., None]; n = S.n / np.linalg.norm(S.n, axis=2, keepdims=True) * .5 + .5
    save(name + "Color", S.c); save(name + "Normal", tbn_add(n, S.h, .30)); save(name + "Rough", S.r); mt = skin(name); OBJ[name].data.materials.clear(); OBJ[name].data.materials.append(mt)
bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/source/_cloth.blend")
T = os.environ.get("SHOTS", OUT + "/renders"); Lg = ((5, -9, 12, 1500), (-7, -5, 7, 420), (0, 8, 11, 900))
for i, (e, at) in enumerate((((0, -19, 5.6), (0, 0, 5.2)), ((13, -13, 6.5), (0, .2, 5.2)), ((-6, 17.5, 7), (0, .3, 5.2)), ((.8, -6.5, 8.9), (0, -.4, 8.6)))):
    picture(f"{T}/c{i}.jpg", e, at, lens=50, res=(460, 760), samples=12 if DRAFT else 24, lights=Lg if i < 3 else ((2, -6, 11, 420), (-4, -4, 8, 110), (0, 4, 11, 200)), world=.10)
cv2.imwrite(f"{T}/cloth.jpg", np.hstack([cv2.imread(f"{T}/c{i}.jpg") for i in range(4)]))
