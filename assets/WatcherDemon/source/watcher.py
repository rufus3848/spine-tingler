"""THE WATCHER: `python3 watcher.py [draft]`. A hunched thing under an ancient, rotting grey cloak: no face, two white eyes."""
import sys
from kit import *
import cv2

DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = np.random.default_rng(7)
TAU = 2 * math.pi
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - a) / (b - a), 0, 1))

# ---------------------------------------------------------------- skeleton (matched to the owner's drawing: 7 studs tall, half as wide)
EYES = [V(0.205, -0.755, 6.16), V(-0.205, -0.755, 6.16)]
bones = {
    "Root": (None, (0, 0, 0), (0, 0, 1)),
    "Hips": ("Root", (0, 0.1, 3.0), (0, 0.16, 3.9)),
    "Spine": ("Hips", (0, 0.16, 3.9), (0, 0.16, 4.8)),
    "Chest": ("Spine", (0, 0.16, 4.8), (0, -0.02, 5.55)),
    "Neck": ("Chest", (0, -0.02, 5.55), (0, -0.2, 5.85)),
    "Head": ("Neck", (0, -0.2, 5.85), (0, -0.36, 6.8)),
}
ARM = {}
for s, x in (("L", 1), ("R", -1)):  # the arms are there, folded away inside the cloak, until it wants them
    sh, el, wr = V(x * 0.78, 0.05, 5.05), V(x * 0.98, 0.25, 3.62), V(x * 0.5, -0.64, 3.02)
    ARM[s] = (sh, el, wr)
    bones["Upper" + s] = ("Chest", sh, el); bones["Fore" + s] = ("Upper" + s, el, wr)
    hd = wr + V(-x * 0.14, -0.1, -0.42); bones["Hand" + s] = ("Fore" + s, wr, hd)
    for k in range(4):
        u = k - 1.5
        a = hd + V(u * 0.09, -0.02 - 0.03 * abs(u), 0.02); m = a + V(u * 0.05, -0.08, -0.36); e = m + V(u * 0.02, 0.06, -0.42)
        bones[f"F{k}a{s}"] = ("Hand" + s, a, m); bones[f"F{k}b{s}"] = (f"F{k}a{s}", m, e)
    bones["Leg" + s] = ("Hips", (x * 0.42, 0.1, 2.9), (x * 0.52, 0.08, 0.22))

# ---------------------------------------------------------------- the cloth, as surfaces of (angle, height)
NR, NC = 10, 10  # chains in the black rags underneath, and in the cloak. angle 0 = its back, pi = its front (it faces -Y)
def ring(a, rx, ry):
    return np.stack([np.sin(a) * rx, np.cos(a) * ry, np.zeros_like(a)], -1)
def bell(t):  # the cloak's outline: sloping shoulders, then wide, like a tent with someone in it
    return np.interp(t, [0, .06, .16, .32, .6, 1], [0.42, 0.74, 1.06, 1.3, 1.6, 1.8]), np.interp(t, [0, .06, .16, .32, .6, 1], [0.42, 0.66, 0.86, 1.02, 1.24, 1.42])
def cloak(a, t, out=0.0):
    """t 0 at the neck, 1 at the hem (lowest in front, hitched up at the sides)"""
    low_ = 1.78 + 0.46 * np.sin(a) ** 2 + 0.12 * np.sin(a * 3 + 1); z = 5.72 - (5.72 - low_) * t
    rx, ry = bell(t); big = 0.02 + 0.13 * t ** 1.2
    fold = big * (np.sin(a * 6 + 0.8 * np.sin(a * 2 + 1) + t * 0.9) * 0.62 + np.sin(a * 10 + 2.2 + t * 1.4) * 0.34) + 0.035 * np.sin(a * 3 + 5 * t) * t
    p = ring(a, rx + fold + out, ry + fold + out); p[..., 1] += 0.05 + 0.1 * sm(0, 0.3, t); p[..., 2] = z
    p[..., 2] += 0.16 * np.exp(-((t - 0.1) / 0.08) ** 2) * (0.5 + 0.5 * np.cos(a)); return p  # its back is a little too high
def rags(a, t):
    """what it wears under that: black, and in shreds"""
    z = 3.1 - 2.25 * t; f = 0.06 * np.sin(a * 9 + 2 * t) + 0.04 * np.sin(a * 16 + 1); p = ring(a, 1.12 + 0.28 * t + f, 0.86 + 0.24 * t + f); p[..., 1] += 0.1; p[..., 2] = z; return p
def hood(a, t):
    """t 0 at the face opening, 1 down inside the cowl behind. angle 0 = top of the head"""
    c = np.stack([np.interp(t, [0, .3, .65, 1], x) for x in ([0, 0, 0, 0], [-0.72, -0.42, -0.08, 0.02], [6.17, 6.22, 6.05, 5.5])], -1)
    rx = np.interp(t, [0, .1, .4, .7, 1], [0.45, 0.58, 0.72, 0.76, 0.74]); rz = np.interp(t, [0, .1, .4, .7, 1], [0.66, 0.77, 0.80, 0.78, 0.66])
    w = 0.02 * np.sin(a * 4 + t * 6) + (0.028 * np.sin(a * 7 - t * 9 + 2) + 0.022 * np.sin(t * 17 + 2 * np.cos(a))) * sm(0.05, 0.3, t)
    ti = 1.45 * sm(0.35, 1.0, t); p = c + np.stack([np.sin(a) * (rx + w), np.cos(a) * (rz + w) * np.sin(ti), np.cos(a) * (rz + w) * np.cos(ti)], -1)  # (the ring tips over backwards till it lies round the neck)
    p[..., 1] += -0.12 * np.cos(a) * (1 - t) ** 2 + 0.1 * np.maximum(0, -np.cos(a)) * (1 - t); p[..., 0] += 0.04 * np.maximum(0, np.cos(a)) * (1 - t); return p
def cowl(a, t):
    """the cloth wound round its neck, under the chin: three heavy turns"""
    z = np.interp(t, [0, .15, .42, .72, 1], [5.66, 5.84, 5.66, 5.38, 5.08]) + 0.14 * np.cos(a) - 0.05 * np.sin(a + 0.7); r = np.interp(t, [0, .15, .42, .72, 1], [0.42, 0.58, 0.76, 0.98, 1.14])
    turn = 0.045 * np.sin(t * 15 + a * 1.0 + 1.2) + 0.02 * np.sin(a * 7 + t * 8); p = ring(a, (r + turn) * 1.06, (r + turn) * (0.98 - 0.12 * t)); p[..., 1] += -0.1 * (1 - t); p[..., 2] = z + turn * 0.5; return p

for k in range(NR):
    a = np.array((k + 0.5) / NR * TAU); P = [rags(a, np.array(t)) for t in (0.1, 0.5, 1.0)]
    for j in range(2):
        bones[f"Robe{k}_{j}"] = ("Hips" if j == 0 else f"Robe{k}_0", P[j], P[j + 1])
CSTOP = (0.24, 0.48, 0.74, 1.0)
for k in range(NC):
    a = np.array((k + 0.5) / NC * TAU); P = [cloak(a, np.array(t)) for t in CSTOP]
    for j in range(3):
        bones[f"Cape{k}_{j}"] = ("Chest" if j == 0 else f"Cape{k}_{j-1}", P[j], P[j + 1])
# the threads: black, hanging off the hem all round, ten bundles on chains of their own
THREADS = []
for k in range(10):
    a = (k + 0.5) / 10 * TAU + [0.1, -0.12, 0.05, 0.16, -0.06, 0.1, -0.14, 0.0, 0.12, -0.1][k]; top = cloak(np.array(a), np.array(0.97)); dz = min(top[2] - 0.1, [1.5, 1.2, 1.7, 1.3, 1.1, 1.45, 1.25, 1.75, 1.4, 1.2][k])
    P = [top - V(0, 0, dz * j / 3) for j in range(4)]; par = f"Cape{int(a / TAU * NC) % NC}_2"; THREADS.append((par, P))
    for j in range(3):
        bones[f"Str{k}_{j}"] = (par if j == 0 else f"Str{k}_{j-1}", P[j], P[j + 1])
sk = Skeleton(bones)
print("bones", len(bones))

# ---------------------------------------------------------------- geometry (with uv and who holds each vertex)
verts, faces, uvs, holds = [], [], [], []  # uvs per face corner
REG = {"cloak": (0, 0.62, 1, 0.38), "shawl": (0, 0.24, 1, 0.38), "hood": (0, 0, 0.28, 0.24), "cowl": (0.28, 0, 0.3, 0.24), "dark": (0.58, 0, 0.3, 0.24), "rags": (0.88, 0.1, 0.12, 0.14), "strip": (0.88, 0, 0.12, 0.1)}
def uv(reg, u, v):
    x, y, w, h = REG[reg]; m = 0.004
    return (x + m + u * (w - 2 * m), y + m + v * (h - 2 * m))
def near_chain(prefix, n, stops, a, t, base):
    """weights for a vertex at angle a, height t: two neighbouring chains, the joint by height"""
    joints = len(stops) - 1; f = a / TAU * n - 0.5; k0 = math.floor(f); w1 = float(sm(0.0, 1.0, f - k0)); g = float(sm(stops[0] - 0.12, stops[0] + 0.08, t)); out = {base: 1 - g}
    j = np.interp(t, [(stops[i] + stops[i + 1]) / 2 for i in range(joints)], range(joints)); j0 = int(min(j, joints - 1)); j1 = min(j0 + 1, joints - 1)
    for k, wk in ((k0 % n, 1 - w1), ((k0 + 1) % n, w1)):
        for jj, wjj in ((j0, 1 - (j - j0)), (j1, j - j0)):
            b = f"{prefix}{k}_{jj}"; out[b] = out.get(b, 0) + g * wk * wjj
    return {b: w for b, w in out.items() if w > 0.01}
# ---------------------------------------------------------------- draping. Every sheet starts as its surface above, cut on a fine grid
# and a size too big, and falls over a stand-in body under real cloth physics. The game mesh takes every nth point of it;
# the folds in between are baked into the normal and shadow maps
import ctypes, subprocess
FINE = 4
so = "/tmp/drape.so"; subprocess.run(["gcc", "-O3", "-march=native", "-ffast-math", "-shared", "-fPIC", "-o", so, os.path.join(HERE, "drape.c"), "-lm"], check=True); LIB = ctypes.CDLL(so)
M = Sculpt((-2.4, -2.2, 0.3), (2.4, 2.2, 7.4), 0.05); M.d[:] = 3.0
M.ell((0, -0.16, 6.16), (0.62, 0.58, 0.76), k=0.1); M.cap((0, 0, 5.75), (0, 0.14, 4.9), 0.40, 0.6, k=0.3); M.ell((0, 0.32, 4.95), (0.8, 0.62, 0.62), k=0.3); M.cap((0, 0.14, 4.9), (0, 0.1, 2.6), 0.72, 0.95, k=0.4)
for x in (1, -1):
    M.ell((x * 0.82, 0.08, 5.06), (0.34, 0.38, 0.28), k=0.2); M.cap((x * 0.86, 0.08, 5.0), (x * 1.34, 0.22, 3.6), 0.26, 0.2, k=0.2); M.cap((x * 1.34, 0.22, 3.6), (x * 0.5, -1.02, 3.1), 0.2, 0.2, k=0.2)
    M.cap((x * 1.42, 0.3, 2.35), (x * 0.85, -1.0, 2.2), 0.22, 0.2, k=0.3)
M.cap((-0.75, 1.15, 2.4), (0.75, 1.15, 2.4), 0.25, 0.25, k=0.3)
g_ = np.stack(np.meshgrid(*[M.lo[i] + np.arange(M.n[i]) * M.h for i in range(3)], indexing="ij"), -1)  # (far from everything the field only needs to be positive)
def drape(name, fn, A, ts, hem, pin, gu=1.1, gv=1.03, steps=260, bend=0.25, closed=True, grav=9.0, thick=0.04, body=True):
    """returns the draped points [row][column] on a grid FINE times finer than (ts, A)"""
    AA = np.interp(np.linspace(0, len(A) - 1, (len(A) - 1) * FINE + 1), range(len(A)), A); TT = np.interp(np.linspace(0, len(ts) - 1, (len(ts) - 1) * FINE + 1), range(len(ts)), ts); nc = len(AA) - (1 if closed else 0); nr = len(TT)
    P = np.array([[fn(np.array(a), np.array(t * (hem(a) if hem else 1.0))) for a in AA[:nc]] for t in TT], np.float32); P0 = P.copy(); P += np.random.default_rng(2).normal(0, 0.004, P.shape).astype(np.float32)
    w = np.array([[1 - pin(a, t) for a in AA[:nc]] for t in TT], np.float32); d = np.ascontiguousarray(M.d if body else np.full_like(M.d, 9), np.float32); ptr = lambda x, t: x.ctypes.data_as(ctypes.POINTER(t)); fl = ctypes.c_float; P = np.ascontiguousarray(P); dn = np.array(M.d.shape, np.int32); lo_ = M.lo.astype(np.float32)
    LIB.drape(ptr(P, fl), ptr(w, fl), nr, nc, int(closed), fl(gu), fl(gv), fl(bend), ptr(d, fl), ptr(dn, ctypes.c_int), ptr(lo_, fl), fl(M.h), fl(thick), fl(grav), fl(0.985), steps, 14)
    co = P.astype(float); assert np.isfinite(co).all() and np.abs(co).max() < 9, name; print("draped", name, co.shape[:2], "moved %.2f" % np.linalg.norm(co - P0, axis=2).mean())
    F = [[i * nc + c, (i + 1) * nc + c, (i + 1) * nc + (c + 1) % nc, i * nc + (c + 1) % nc] for i in range(nr - 1) for c in range(nc if closed else nc - 1)]
    return (np.concatenate([co, co[:, :1]], 1) if closed else co), obj(name, co.reshape(-1, 3), F)
DR = {}  # (the fine drapes, for the maps)
TEAR = rng.random((97, 31))
def sheet(reg, fn, hold, A, ts, hem=None, inside=0.05, closed=True, uvt=1.0, bites=0.0, split=2.0, gap=0.0, D=None):
    """a sheet of cloth over the angles A. hem(a) = how far down it reaches (share of t). Past `split` it is torn into strips"""
    n = len(A) - 1
    for side in ((0, 1) if inside else (0,)):
        idx = {}
        for i, t in enumerate(ts):
            for c, a in enumerate(A):
                L = hem(a) if hem else 1.0; tt = t * L; aa = a
                if t > split:  # the strip a column belongs to narrows toward its end
                    g = c // 3; mid = A[min(g * 3 + 1, n)]; aa = mid + (a - mid) * (1 - gap * ((t - split) / (1 - split)) ** 1.3 * (0.6 + 0.8 * TEAR[g % 97, 3]))
                p = D[i * FINE, c * FINE].copy() if D is not None else fn(np.array(aa), np.array(tt))
                if side and D is not None:
                    e1 = D[min(i * FINE + 2, len(D) - 1), c * FINE] - D[max(i * FINE - 2, 0), c * FINE]; e2 = D[i * FINE, min(c * FINE + 2, n * FINE)] - D[i * FINE, max(c * FINE - 2, 0)]; nn = np.cross(e2, e1); p = p - nn / max(np.linalg.norm(nn), 1e-9) * inside
                elif side:
                    ctr = (fn(np.array(aa + math.pi), np.array(tt)) + p) / 2; d = ctr - p; d[2] *= 0.15 if reg != "hood" else 1.0; p = p + d / max(np.linalg.norm(d), 1e-6) * inside
                idx[i, c] = len(verts); verts.append(p); holds.append(hold(a % TAU, tt))
        for i in range(len(ts) - 1):
            for c in range(n):
                if ts[i] >= split and c % 3 == 2 and gap: continue
                r = TEAR[(c * 7 + (3 if reg == "cloak" else 50)) % 97, i % 31]
                if bites and ((i == len(ts) - 2 and r < bites) or (i == len(ts) - 3 and r < bites * 0.28)): continue
                q = [(i, c), (i + 1, c), (i + 1, c + 1), (i, c + 1)]
                if side: q = q[::-1]
                faces.append([idx[x] for x in q]); uvs.append([uv(reg, ((A[x[1]]) / TAU) % 1.0001 if closed else (A[x[1]] / TAU), 1 - ts[x[0]] * (hem(A[x[1]]) if hem else 1.0) * uvt) for x in q])
jag = lambda a, s: 0.5 * math.sin(a * 13 + s) + 0.3 * math.sin(a * 23 + 2 * s) + 0.35 * math.sin(a * 41 + 3 * s)  # a torn edge
hc = lambda a, t: near_chain("Cape", NC, CSTOP, a, t, "Chest")
around = lambda n: np.linspace(0, TAU, n + 1)
ease_ = lambda a, t: 1.0 if t < 0.1 else 0.0
TC, HC = np.concatenate([np.linspace(0.12, 0.82, 11), [0.89, 0.95, 1.0]]), lambda a: 0.93 + 0.075 * jag(a, 1)
D, hi_ = drape("cCloak", lambda a, t: cloak(a, t, 0.03), around(84), TC, HC, lambda a, t: 1.0 if t < 0.16 else 0.0, gu=1.07, bend=0.4); DR["cloak"] = D
sheet("cloak", cloak, hc, around(84), TC, hem=HC, inside=0.05, D=D)
# the shawl: the same cloth thrown over the shoulders and across. Its edge shows halfway down at the sides; in front one
# side of it hangs the full length and crosses over the other
FLAP = math.pi - 0.27  # (the crossing edge, a little to its left of centre)
def shawl_hem(a):
    side = 0.46 + 0.032 * jag(a, 5) + 0.05 * math.sin(a * 2 + 0.6); front = 0.95 + 0.06 * jag(a, 7); return side + (front - side) * float(sm(FLAP + 1.55, FLAP + 0.85, a)) if a >= FLAP else side
over = lambda a, t: cloak(a, t, 0.10 + 0.05 * np.minimum(1, t * 3))
AS, TS, HS = np.linspace(FLAP, FLAP + TAU, 85), np.linspace(0.06, 1, 13), lambda a: shawl_hem(a if a <= TAU else a - TAU)
D, hi_ = drape("cShawl", over, AS, TS, HS, lambda a, t: 1.0 if t < 0.1 else (0.35 if t < 0.3 and (a - FLAP < 0.12 or FLAP + TAU - a < 0.12) else 0.0), closed=False, thick=0.13, gu=1.06, bend=0.4); DR["shawl"] = D
sheet("shawl", over, hc, AS, TS, hem=HS, inside=0.045, D=D)
sheet("rags", rags, lambda a, t: near_chain("Robe", NR, (0.1, 0.5, 1.0), a, t, "Hips"), around(60), np.array([0, 0.2, 0.4, 0.55, 0.7, 0.85, 1.0]), hem=lambda a: 0.78 + 0.22 * TEAR[int(a / TAU * 20) % 20, 9] + 0.05 * jag(a, 2), inside=0.04, bites=0.35, split=0.5, gap=0.55)
hw = lambda a, t: {"Head": 1 - float(sm(0.6, 0.9, t)), "Neck": float(sm(0.6, 0.9, t))}
TH_, TW = np.concatenate([[0, 0.035], np.linspace(0.1, 1, 10)]), np.linspace(0, 1, 11)
D, hi_ = drape("cHood", hood, around(40), TH_, None, lambda a, t: 1.0 if t > 0.92 else (0.9 if t < 0.05 else 0.04), gu=1.07, gv=1.10, steps=160, bend=0.12, grav=5, thick=0.03); DR["hood"] = D
sheet("hood", hood, hw, around(40), TH_, inside=0.06, D=D)
D, hi_ = drape("cCowl", cowl, around(44), TW, None, lambda a, t: 0.9 if t < 0.05 else 0.0, gu=1.12, gv=1.12, steps=160, bend=0.12, thick=0.12); DR["cowl"] = D
sheet("cowl", cowl, lambda a, t: {"Neck": 1 - float(sm(0.1, 0.7, t)), "Chest": float(sm(0.1, 0.7, t))}, around(44), TW, inside=None, D=D)

def strip(p0, length, width, hold, seg=5, out=V(0, 0, 0), sway=0.11, knots=True):
    ph = rng.uniform(0, 9); side = np.cross(out if np.linalg.norm(out) > 0.1 else V(0, -1, 0), V(0, 0, 1)); side = side / max(np.linalg.norm(side), 1e-6)
    tw = rng.uniform(-0.9, 0.9); u0 = rng.uniform(0, 0.8); L = []; kn = rng.integers(1, seg + 1)
    for i in range(seg + 1):
        s = i / seg; w = width * (1 - 0.35 * s) * (2.1 if knots and i in (kn, seg) else 1.0); c = p0 + V(0, 0, -length * s) + side * sway * (math.sin(ph + s * 6) + 0.6 * math.sin(ph * 2 + s * 11)) * (0.2 + s) + out * rng.uniform(0.02, 0.1) * s
        c[2] = max(c[2], 0.03); ang = tw * s * 2.4; d = side * math.cos(ang) + np.cross(side, V(0, 0, 1)) * math.sin(ang)
        a = len(verts); verts.extend([c - d * w / 2, c + d * w / 2]); h = hold(s, c); holds.extend([h, h]); L.append((a, a + 1, 1 - s))
    for (a, b, v0), (c, d, v1) in zip(L, L[1:]):
        for q, k in (((a, c, d, b), 0), ((b, d, c, a), 1)):
            faces.append(list(q)); t = [(u0, v0), (u0, v1), (u0 + 0.1, v1), (u0 + 0.1, v0)]; uvs.append([uv("strip", *x) for x in (t if k == 0 else [t[3], t[2], t[1], t[0]])])
def bundle(k):
    par, P = THREADS[k]; Z = [p[2] for p in P]
    def hold(s, c):
        j = float(np.interp(-c[2], [-Z[0] - 0.02, -(Z[0] + Z[1]) / 2, -(Z[1] + Z[2]) / 2, -(Z[2] + Z[3]) / 2], [-1, 0, 1, 2]))
        if j < 0: return {par: -j, f"Str{k}_0": 1 + j} if j > -1 else {par: 1.0}
        j0 = int(min(j, 2)); o = {f"Str{k}_{j0}": 1 - (j - j0)}
        if j0 < 2 and j > j0: o[f"Str{k}_{j0+1}"] = j - j0
        return o
    return hold
for k, (par, P) in enumerate(THREADS):
    a0 = (k + 0.5) / 10 * TAU
    for q in range(4):
        a = a0 + rng.uniform(-0.31, 0.31); top = cloak(np.array(a), np.array(rng.uniform(0.9, 0.96))) - V(math.sin(a), math.cos(a), 0) * rng.uniform(0.0, 0.12)
        strip(top, (top[2] - P[3][2]) * rng.uniform(0.45, 1.12), rng.choice([0.028, 0.036, 0.05]), bundle(k), seg=8, out=V(math.sin(a), math.cos(a), 0))
for k in range(150):  # fluff: single threads worked loose along both torn edges
    sh = k % 3 == 0; G, H_, A_ = (DR['shawl'], HS, AS) if sh else (DR['cloak'], HC, around(84)); c = int(rng.integers(2, G.shape[1] - 2)); r_ = G.shape[0] - 1 - int(rng.integers(0, 3)); a = A_[0] + (A_[-1] - A_[0]) * c / (G.shape[1] - 1); h = hc(a % TAU, (HS if sh else HC)(a)); strip(G[r_, c], rng.uniform(0.06, 0.3), 0.016, lambda s, c, h=h: h, seg=1, out=V(math.sin(a), math.cos(a), 0), sway=0.2, knots=False)
for k in range(26):  # and odd ones off the rags
    a = rng.uniform(0, TAU); t = rng.uniform(0.6, 0.8); h = near_chain("Robe", NR, (0.1, 0.5, 1.0), a, t, "Hips"); strip(rags(np.array(a), np.array(t)), rng.uniform(0.4, 1.0), rng.choice([0.03, 0.045, 0.07]), lambda s, c, h=h: h, seg=3, out=V(math.sin(a), math.cos(a), 0), knots=False)
cloth = obj("Cloth", verts, faces)
ul = cloth.data.uv_layers.new(name="UV")
for p, q in zip(cloth.data.polygons, uvs):
    assert len(p.vertices) == len(q)
    for li, c in zip(p.loop_indices, q):
        ul.data[li].uv = c

# ---------------------------------------------------------------- what is under it: black, smooth, hardly there
S = Sculpt((-1.3, -1.3, -0.06), (1.3, 0.9, 7), 0.03)
S.ell((0, -0.32, 6.16), (0.47, 0.5, 0.66), k=0.02)  # the face: nothing on it
S.cap((0, -0.2, 5.7), (0, 0.1, 5.2), 0.32, 0.4, k=0.2); S.cap((0, 0.1, 5.2), (0, 0.14, 3.1), 0.5, 0.42, k=0.3)
for s, x in (("L", 1), ("R", -1)):
    sh, el, wr = ARM[s]
    S.line([sh, (sh + el) / 2 + V(x * 0.03, 0.02, 0), el], [0.17, 0.12, 0.095], k=0.08); S.ell(el, (0.11, 0.12, 0.12), k=0.08); S.line([el, (el + wr) / 2 + V(x * 0.03, 0.03, 0), wr], [0.095, 0.1, 0.062], k=0.06)
    hd = V(*bones["Hand" + s][2]); S.cap(wr, hd, 0.07, 0.095, k=0.05)
    for k in range(4):
        _, a, m = bones[f"F{k}a{s}"]; _, _, e = bones[f"F{k}b{s}"]
        S.cap(hd + V(0, 0, 0.1), a, 0.05, 0.043, k=0.03); S.cap(a, m, 0.042, 0.037, k=0.012); S.ell(m, (0.05,) * 3, k=0.02); S.cap(m, e, 0.036, 0.011, k=0.01)
    # bare legs, knotted and thin, standing a little too far apart; the feet turned out
    S.line([(x * 0.42, 0.1, 2.9), (x * 0.5, -0.02, 1.95), (x * 0.5, 0.12, 1.1), (x * 0.52, 0.1, 0.3)], [0.24, 0.17, 0.15, 0.1], k=0.1); S.ell((x * 0.49, -0.08, 1.85), (0.15, 0.13, 0.17), k=0.08)
    S.line([(x * 0.46, 0.2, 1.7), (x * 0.56, 0.24, 1.3), (x * 0.54, 0.18, 0.6)], [0.05, 0.1, 0.04], k=0.07); S.ell((x * 0.44, 0.06, 0.28), (0.06,) * 3, k=0.05); S.ell((x * 0.6, 0.08, 0.26), (0.055,) * 3, k=0.05)
    S.line([(x * 0.52, 0.2, 0.12), (x * 0.56, -0.1, 0.17), (x * 0.64, -0.4, 0.08)], [0.085, 0.09, 0.075], k=0.06)
    for k in range(5):
        u = (k - 2) * 0.052; q = V(x * 0.64 + u, -0.42 - 0.03 * abs(k - 2), 0.07); S.cap(q, q + V(x * 0.03 + u * 0.35, -0.16 + 0.015 * k * x, -0.02), 0.034, 0.024, k=0.02)
S.rough(0.012, 0.16, 3, lambda p: np.where((p[:, 2] > 5.4) | (p[:, 2] < 0.2), 0.15, 1.0))
v, f = S.mesh(); dark = obj("Dark", v, f); decimate(dark, 5000); outward(dark)
solo(dark); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=1.1, island_margin=0.01); bpy.ops.object.mode_set(mode="OBJECT")
dl = dark.data.uv_layers.active; dl.name = "UV"
for d in dl.data:
    d.uv = uv("dark", *d.uv)
print("tris: cloth", tris(cloth), "dark", tris(dark))

# ---------------------------------------------------------------- weights
weigh(cloth, sk, lambda i, p: holds[i])
def dark_pick(i, p):
    s = "L" if p[0] > 0 else "R"; hand = ["Hand" + s] + [f"F{k}{j}{s}" for k in range(4) for j in "ab"]
    sg = lambda a, b: np.linalg.norm(p - (a + np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1) * (b - a)))
    arm_ = min(sg(ARM[s][0], ARM[s][1]), sg(ARM[s][1], ARM[s][2])); hd = min(sg(sk.head[sk.i[n]], sk.tail[sk.i[n]]) for n in hand)
    if hd < 0.16 and hd <= arm_ + 0.02: return hand + ["Fore" + s]
    if arm_ < 0.2 and (abs(p[0]) > 0.55 or p[1] < -0.36) and p[2] > 2.6: return ["Upper" + s, "Fore" + s, "Hand" + s] + (["Chest"] if p[2] > 4.9 else [])
    return ["Leg" + s] if p[2] < 2.65 else ["Hips", "Spine", "Chest"] if p[2] < 5.4 else ["Neck", "Head", "Chest"] if p[2] < 5.75 else ["Head"]
weigh(dark, sk, dark_pick)
arm = rig("WatcherRig", sk, bones)

# ---------------------------------------------------------------- the textures, painted straight into the atlas
N = 1024
def noise(h, w, cy, cx, seed, octv=5):
    r = np.random.default_rng(seed); o = np.zeros((h, w), np.float32); a = 1.0; tot = 0
    for k in range(octv):
        gy, gx = int(cy * 2 ** k) + 2, int(cx * 2 ** k) + 2
        if gy > h or gx > w: break
        o += a * cv2.resize(r.random((gy, gx), np.float32), (w, h), interpolation=cv2.INTER_CUBIC); tot += a; a *= 0.55
    return o / tot
def shaped(h, w, aspect, wrap):
    def nz(cy, stretch, sd, octv=5):
        n = noise(h, w, cy, max(1, cy * aspect * stretch), sd, octv)
        if wrap:  # (the two ends meet at its back: no seam)
            f = sm(0.8, 1.0, np.abs(np.linspace(-1, 1, w))).astype(np.float32) * 0.5; n = n * (1 - f) + n[:, ::-1] * f
        return n
    return nz
def fabric(h, w, seed, aspect, base=0.5, wrap=True, dirt=1.0):
    """old undyed wool, filthy: colour (sRGB) and height (the weave, slubs, matted patches)"""
    nz = shaped(h, w, aspect, wrap); y = np.linspace(0, 1, h, dtype=np.float32)[:, None]; yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); wx, wy = nz(9, 1, seed + 9) * 10, nz(9, 1, seed + 10) * 10
    thr = 0.5 + 0.5 * nz(70, 1, seed + 11, 2); wv = np.sin((xx + wx) * TAU / 4.3) * np.sin((yy + wy) * TAU / 4.3) * thr + 0.5 * (nz(110, 0.15, seed + 12, 1) + nz(14, 7, seed + 13, 2) - 1)  # threads of uneven thickness
    big, st, fine = nz(2, 1, seed), nz(2, 3.5, seed + 1), nz(45, 1, seed + 2, 3); g = base + 0.16 * (big - 0.5) + 0.20 * (st - 0.5) + 0.16 * (fine - 0.5) + 0.07 * wv
    grime = np.clip(sm(0.45, 1.0, y) * 0.75 * dirt + (nz(3, 1.6, seed + 3) - 0.45) * 1.5, 0, 1); blot = nz(3, 1, seed + 4, 6); tide = np.exp(-((blot - 0.60) / 0.011) ** 2) + 0.7 * np.exp(-((blot - 0.66) / 0.008) ** 2); wet = sm(0.60, 0.63, blot)  # old water stains with their dark edges
    soot = sm(0.62, 0.80, nz(6, 1.3, seed + 5)) * (0.4 + 0.6 * fine * 1.6); pale = sm(0.6, 0.8, nz(7, 1, seed + 6))
    g = g * (1 - 0.5 * grime) * (1 - 0.24 * wet) * (1 - 0.34 * tide) * (1 - 0.5 * soot) * (1 + 0.16 * pale)
    c = g[..., None] * np.array([1.0, 0.985, 0.95]) * (1 - grime[..., None] * np.array([0.0, 0.05, 0.13])); return np.clip(c, 0, 1).astype(np.float32), (1.0 * wv + 0.7 * fine + 0.8 * st - 0.3 * pale).astype(np.float32)
def folds(D, hem, A, H, W, closed):
    """the fine drape, in texture space: its normal as seen from the game mesh, and how deep in a fold each point is"""
    def nrm(G):
        G_ = np.concatenate([G[:, -3:-1], G, G[:, 1:3]], 1) if closed else np.pad(G, ((0, 0), (2, 2), (0, 0)), "edge"); du = np.gradient(G_, axis=1)[:, 2:-2]; dv = np.gradient(G, axis=0); n = np.cross(du, dv); return n / np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-9), du, dv
    nh, _, _ = nrm(D); R, K = D.shape[:2]; Lo = D[::FINE, ::FINE]; up = lambda G: np.stack([cv2.warpAffine(G[..., q].astype(np.float32), np.float32([[1 / FINE, 0, 0], [0, 1 / FINE, 0]]), (K, R), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE) for q in range(3)], -1)
    nl, du, dv = nrm(Lo); nl, du, dv = up(nl), up(du), up(dv); nl /= np.linalg.norm(nl, axis=2, keepdims=True); T = du - nl * (du * nl).sum(2, keepdims=True); T /= np.maximum(np.linalg.norm(T, axis=2, keepdims=True), 1e-9); B = np.cross(nl, T); B *= np.sign((B * -dv).sum(2, keepdims=True) + 1e-12)
    n = np.stack([(nh * T).sum(2), (nh * B).sum(2), np.maximum((nh * nl).sum(2), 0.15)], -1); cav = np.zeros((R, K), np.float32); P = np.concatenate([D[:, -25:-1], D, D[:, 1:25]], 1) if closed else np.pad(D, ((0, 0), (24, 24), (0, 0)), "edge")
    for sg, wt in ((2, 5.0), (5, 3.2), (11, 1.6)): cav += wt * ((np.stack([cv2.GaussianBlur(P[..., q].astype(np.float32), (0, 0), sg) for q in range(3)], -1)[:, 24:-24] - D) * nh).sum(2)
    u = (np.arange(W) + 0.5) / W; v = 1 - (np.arange(H)[::-1] + 0.5) / H  # (row 0 = the top of the region = t 0)
    aa = u * TAU; aa = np.where(aa < A[0], aa + TAU, aa) if not closed else aa; hm = np.array([hem(a) if hem else 1.0 for a in aa]); mx = np.repeat(((aa - A[0]) / (A[-1] - A[0]) * (K - 1))[None], H, 0).astype(np.float32); my = np.clip(np.arange(H)[:, None] / H / hm[None], 0, None)
    return n, cav, mx, my
def on_sheet(reg, D, A, ts, hem, closed, seed, aspect, base, dirt=1.0):
    x, y, w, hh = [int(round(q * N)) for q in REG[reg]]; n, cav, mx, my = folds(D, hem, A, hh, w, closed); tf = np.interp(np.linspace(0, len(ts) - 1, D.shape[0]), range(len(ts)), ts); my = np.interp(my, tf, np.arange(D.shape[0])).astype(np.float32)
    rm = lambda g: cv2.remap(g.astype(np.float32), mx, my, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE); c, hg = fabric(hh, w, seed, aspect, base, closed or reg == "shawl", dirt); cv = rm(cav); lit = np.clip(1 - np.maximum(cv, 0) * 1.7, 0.25, 1) * (1 + np.clip(-cv, 0, 0.5) * 0.45)  # dark in the folds, rubbed pale along their ridges
    hem_ = np.array([hem(a) if hem else 1.0 for a in np.where(np.arange(w) / w * TAU < A[0], np.arange(w) / w * TAU + TAU, np.arange(w) / w * TAU)]) if hem else np.ones(w); edge = sm(0.10, 0.0, hem_[None] - np.arange(hh)[:, None] / hh) if hem else 0; lit = lit * (1 - 0.45 * edge)
    paste(reg, np.clip(c * lit[..., None], 0, 1).astype(np.float32), hg); fold_n[N - y - hh:N - y, x:x + w] = np.stack([rm(n[..., q]) for q in range(3)], -1)
def black(h, w, seed, aspect, base=0.05):
    """dead black, scored all over"""
    nz = shaped(h, w, aspect, False); sc = np.abs(nz(5, 7, seed, 4) - 0.5) < 0.012; s2 = np.abs(nz(7, 5, seed + 1, 4) - 0.5) < 0.010; g = base * (0.6 + 0.8 * nz(8, 1, seed + 2)) + 0.035 * (sc | s2)
    return np.repeat(cv2.GaussianBlur(g.astype(np.float32), (0, 0), 0.7)[..., None], 3, 2), 2.0 * nz(5, 7, seed, 4) + 1.0 * nz(7, 5, seed + 1, 4)
col = np.zeros((N, N, 3), np.float32); hgt = np.zeros((N, N), np.float32); rough = np.full((N, N), 0.95, np.float32)
def paste(reg, c, h):
    x, y, w, hh = [int(round(q * N)) for q in REG[reg]]; H, W = col[N - y - hh:N - y, x:x + w].shape[:2]; col[N - y - hh:N - y, x:x + w] = cv2.resize(c, (W, H)); hgt[N - y - hh:N - y, x:x + w] = cv2.resize(h, (W, H))
fold_n = np.zeros((N, N, 3), np.float32); fold_n[..., 2] = 1
on_sheet("cloak", DR["cloak"], around(84), TC, HC, True, 1, 4.4, 0.60); on_sheet("shawl", DR["shawl"], AS, TS, HS, False, 2, 4.4, 0.64, 0.7)
on_sheet("hood", DR["hood"], around(40), TH_, None, True, 3, 1.7, 0.62, 0.0); on_sheet("cowl", DR["cowl"], around(44), TW, None, True, 4, 3.0, 0.61, 0.2)
x, y, w, hh = [int(round(q * N)) for q in REG["hood"]]; col[N - y - hh:N - y, x:x + w] *= (0.12 + 0.88 * sm(0.0, 0.07, np.linspace(0, 1, hh)))[:, None, None].astype(np.float32)  # the light doesn't reach inside the opening
paste("rags", *black(143, 154, 6, 1.5, 0.085)); paste("strip", *black(102, 154, 7, 1, 0.05)); c, h = black(246, 307, 8, 1.0, 0.03); paste("dark", c, h)
gx, gy = cv2.Sobel(hgt, cv2.CV_32F, 1, 0, ksize=3) / 8, cv2.Sobel(hgt, cv2.CV_32F, 0, 1, ksize=3) / 8
nm = np.dstack([fold_n[..., 0] - gx * 1.5, fold_n[..., 1] + gy * 1.5, fold_n[..., 2]]); nm /= np.linalg.norm(nm, axis=2, keepdims=True); nm = nm * 0.5 + 0.5
save = lambda n, a: cv2.imwrite(f"{OUT}/textures/{n}.png", (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)[..., ::-1] if a.ndim == 3 else (np.clip(a, 0, 1) * 255).astype(np.uint8))
save("WatcherColor", np.clip(col, 0, 1)); save("WatcherNormal", nm); save("WatcherRough", rough + (hgt - hgt.mean()) * 0.02)

mat = bpy.data.materials.new("WatcherSkin"); mat.use_nodes = True; nt = mat.node_tree; bs = nt.nodes["Principled BSDF"]
def tex(n, cs):
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{OUT}/textures/{n}.png"); t.image.colorspace_settings.name = cs; return t
nt.links.new(tex("WatcherColor", "sRGB").outputs[0], bs.inputs["Base Color"]); nt.links.new(tex("WatcherRough", "Non-Color").outputs[0], bs.inputs["Roughness"])
nn = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex("WatcherNormal", "Non-Color").outputs[0], nn.inputs["Color"]); nt.links.new(nn.outputs[0], bs.inputs["Normal"])
for o in (cloth, dark):
    o.data.materials.clear(); o.data.materials.append(mat)
solo(cloth); dark.select_set(True); bpy.ops.object.join(); whole = cloth; whole.name = whole.data.name = "WatcherBody"
# weld the cloth's panels where they are still one skin, so it shades smoothly across them
solo(whole); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=0.0006); bpy.ops.object.mode_set(mode="OBJECT")
m = whole.modifiers.new("Armature", "ARMATURE"); m.object = arm; whole.parent = arm
T = tris(whole); print("TRIS", T); assert T <= 20000, T
em = bpy.data.materials.new("eye"); em.use_nodes = True; b = em.node_tree.nodes["Principled BSDF"]; b.inputs["Emission Color"].default_value = (1, 1, 1, 1); b.inputs["Emission Strength"].default_value = 30
def eyes(at):
    for o in [o for o in bpy.data.objects if o.name.startswith("eye")]:
        bpy.data.objects.remove(o)
    for p in at:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.068, location=p); bpy.context.object.name = "eye"; bpy.context.object.data.materials.append(em)

if __name__ == "__main__":
    eyes(EYES)
    for n, e in (("front", (0, -13, 3.9)), ("side", (12.5, -4, 4.5)), ("back", (-5, 12, 5))):
        shot(whole, f"{OUT}/renders/watcher_{n}.jpg", e, (0, 0, 3.5), lens=52, samples=12 if DRAFT else 48, world=0.12 if DRAFT else 0.03)
    if not DRAFT:
        bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/Watcher.blend", compress=True)
