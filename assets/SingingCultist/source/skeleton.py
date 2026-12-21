"""The Singing Cultist's bones, shared by every script. 10.5 studs from hem to the peak of the hood; stooped; arms to its knees."""
from common import *
HIP = V(0, 0.16, 5.0)
bones = {
    "Root": (None, (0, 0, 0), (0, 0, 1)),
    "Hips": ("Root", HIP, (0, 0.22, 5.9)),
    "Spine": ("Hips", (0, 0.22, 5.9), (0, 0.24, 7.0)),
    "Chest": ("Spine", (0, 0.24, 7.0), (0, 0.02, 8.05)),
    "Neck": ("Chest", (0, 0.02, 8.05), (0, -0.36, 8.72)),
    "Head": ("Neck", (0, -0.36, 8.72), (0, -0.5, 10.2)),
    "Jaw": ("Head", HINGE, HINGE + V(0, -0.35, -0.85)),
}
eye = lambda x: HEAD + V(x * 0.205 + (0.012 if x > 0 else 0), -0.20, 0.155 if x < 0 else 0.13)
BELL = V(0.34, -0.93, 4.42)
ARM, HANDF, FING, THUMB, HANDTIP = {}, {}, {}, {}, {}
for s, x in (("L", 1), ("R", -1)):
    d = 0.0 if s == "L" else 0.12  # (one shoulder hangs lower)
    sh, el, wr = V(x * 0.86, 0.12, 7.72 - d), V(x * 1.16, 0.34, 5.72 - d), V(x * 1.02, -0.42, 3.92 - d); ARM[s] = (sh, el, wr)
    bones["Upper" + s] = ("Chest", sh, el); bones["Fore" + s] = ("Upper" + s, el, wr)
    hz = V(-x * 0.06, -0.22, -1.0); hz /= np.linalg.norm(hz); hy = V(x * 0.88, 0.05, 0) + V(0, -0.40, 0); hy -= hz * (hy @ hz); hy /= np.linalg.norm(hy); hx = np.cross(hy, hz) * x; hx = hx if hx[1] < 0 else -hx  # thumbs forward
    HANDF[s] = (hx, hy, hz); p = lambda a, b, c: wr + hx * a + hy * b + hz * c
    bones["Hand" + s] = ("Fore" + s, wr, p(0, 0, 0.44)); FING[s] = []
    for k in range(4):  # 0 = beside the thumb. The fingers are half as long again as they ought to be
        u = 1.5 - k; L = (1.12, 1.27, 1.20, 0.98)[k]; a = p(u * 0.078, 0, 0.44 - 0.022 * abs(u - 0.4)); m = a + (hz * 0.42 + hx * u * 0.045 - hy * 0.03) * L; n = m + (hz * 0.30 + hx * u * 0.012 - hy * 0.075) * L; e = n + (hz * 0.21 - hy * 0.09) * L
        FING[s].append((a, m, n, e)); bones[f"F{k}a{s}"] = ("Hand" + s, a, m); bones[f"F{k}b{s}"] = (f"F{k}a{s}", m, n); bones[f"F{k}c{s}"] = (f"F{k}b{s}", n, e)
    a = p(0.10, -0.02, 0.17); m = a + hx * 0.12 + hz * 0.24 - hy * 0.06; e = m + hx * 0.02 + hz * 0.27 - hy * 0.04; THUMB[s] = (a, m, e); bones["T0" + s] = ("Hand" + s, a, m); bones["T1" + s] = ("T0" + s, m, e)
    HANDTIP[s] = FING[s][1][3]; bones["Leg" + s] = ("Hips", (x * 0.45, 0.1, 4.9), (x * 0.54, 0.10, 2.4)); bones["Shin" + s] = ("Leg" + s, (x * 0.54, 0.10, 2.4), (x * 0.56, 0.12, 0.3))

# ---------------------------------------------------------------- the surfaces the cloth is cut from (cloth.py), and the chains of bones in it
def ring(a, rx, ry):
    a = np.asarray(a, float); return np.stack([np.sin(a) * rx, np.cos(a) * ry, np.zeros_like(a)], -1)  # angle 0 = its back, pi = its front
def gown(a, t):
    """t 0 under the arms, 1 on the floor"""
    z = 7.35 - 7.25 * t; rx = np.interp(t, [0, .15, .30, .55, 1], [.74, .72, .80, .98, 1.34]); ry = np.interp(t, [0, .15, .30, .55, 1], [.62, .62, .72, .88, 1.22]); f = (0.02 + 0.085 * t) * (np.sin(a * 7 + .7 * np.sin(a * 2 + 1) + t) * .6 + np.sin(a * 12 + 2) * .35)
    p = ring(a, rx + f, ry + f); p[..., 1] += np.interp(t, [0, .15, .4, 1], [.14, .2, .16, .05]); p[..., 2] = z; return p
def cloak(u, t):
    """the great cloak. u -1..1 from its right front edge, round the back, to its left; t 0 at the neck, 1 at the hem (it trails behind)"""
    a = u * np.interp(t, [0, .08, .3, .6, 1], [2.55, 2.45, 2.02, 1.92, 2.10]); rx = np.interp(t, [0, .035, .08, .2, .45, 1], [.42, .78, 1.08, 1.32, 1.52, 1.82]); ry = np.interp(t, [0, .035, .08, .2, .45, 1], [.40, .60, .74, .92, 1.14, 1.55])
    f = (0.01 + 0.13 * t) * (np.sin(a * 6.5 + .8 * np.sin(a * 2 + 1) + t * .9) * .62 + np.sin(a * 11 + 2.2 + t * 1.4) * .34); p = ring(a, rx + f, ry + f); p[..., 1] += np.interp(t, [0, .06, .2, 1], [.02, .16, .22, .15]) + 1.0 * sm(.72, 1, t) * np.clip(np.cos(a), 0, 1) ** 1.5
    p[..., 2] = np.interp(t, [0, .035, .08, 1], [8.42, 8.22, 7.86, 0.02]) - 0.13 * np.sin(a) * (1 - t); return p
def mantle(a, t):
    """the short heavy cape over it: torn, longer on one side"""
    rx = np.interp(t, [0, .12, .3, .6, 1], [.44, .86, 1.24, 1.50, 1.62]); ry = np.interp(t, [0, .12, .3, .6, 1], [.44, .72, .92, 1.10, 1.22]); f = 0.075 * t * (np.sin(a * 8 + 1) * .6 + np.sin(a * 13) * .4)
    p = ring(a, rx + f, ry + f); p[..., 1] += np.interp(t, [0, .2, 1], [-.10, .10, .16]); p[..., 2] = np.interp(t, [0, .12, .3, 1], [8.50, 8.30, 7.88, 5.75]) - 0.13 * np.sin(a) * (1 - .5 * t) - 0.22 * np.clip(-np.cos(a), 0, 1) * np.clip(1 - t * 2.5, 0, 1); return p
def sleeve(s):
    x = 1 if s == "L" else -1; sh, el, wr = ARM[s]; path = spline([sh + V(-x * .04, 0, .05), (sh + el) / 2 + V(x * .05, .06, 0), el + V(0, .03, 0), (el + wr) / 2, wr, wr + HANDF[s][2] * 0.14], 61)
    def fn(a, t):
        a = np.asarray(a, float); t = np.asarray(t, float); i = np.asarray(np.clip(t * 60, 0, 59.999)); k = i.astype(int); c = path[k] + (path[k + 1] - path[k]) * np.asarray(i - k)[..., None]; T = path[np.minimum(k + 2, 60)] - path[np.maximum(k - 2, 0)]; T = T / np.linalg.norm(T, axis=-1, keepdims=True)
        e1 = V(0, 1, 0) - T * T[..., 1:2]; e1 = e1 / np.linalg.norm(e1, axis=-1, keepdims=True); e2 = np.cross(T, e1); r = np.interp(t, [0, .2, .5, .75, 1], [.30, .33, .33, .44, .62]) + 0.05 * t * np.sin(a * 5 + 1 + x) + 0.03 * t * np.sin(a * 9)
        back = 1 + 0.50 * sm(.55, 1, t) * np.maximum(0, np.cos(a)); return c + e1 * np.asarray(np.cos(a) * r * back)[..., None] + e2 * np.asarray(np.sin(a) * r)[..., None]
    return fn
SLEEVE = {s: sleeve(s) for s in "LR"}
CH = {}  # prefix -> (how many chains, where along the cloth their joints are)
def chains(prefix, n, stops, parent, at):
    CH[prefix] = (n, stops)
    for k in range(n):
        P = [at(k, np.array(t)) for t in stops]
        for j in range(len(stops) - 1): bones[f"{prefix}{k}_{j}"] = (parent if j == 0 else f"{prefix}{k}_{j-1}", P[j], P[j + 1])
mid = lambda k, n: np.array((k + .5) / n * TAU)
chains("Robe", 10, (.32, .55, .78, 1.0), "Hips", lambda k, t: gown(mid(k, 10), t))
chains("Cape", 9, (.16, .36, .57, .78, 1.0), "Chest", lambda k, t: cloak(np.array(-1 + 2 * k / 8), t))
chains("Mant", 9, (.36, .68, 1.0), "Chest", lambda k, t: mantle(mid(k, 9), t))
for s in "LR": chains("Slv" + s, 4, (.62, .82, 1.0), "Fore" + s, lambda k, t, s=s: SLEEVE[s](mid(k, 4), t))
bones["Bell"] = ("Hips", V(0.34, -0.86, 5.16), BELL)
sk = Skeleton(bones)
