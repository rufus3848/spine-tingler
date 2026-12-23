"""ASPER: `python3 asper.py [draft]`. The face is measured off the owner's reference picture: a wide bald skull, two round
staring eyes with ringed irises, a short upturned nose, and a mouth that is one black V down to the chin.
The jaw is narrow and long (owner, 23 Dec 2026), with small jagged teeth, each its own mesh, standing in a ridge of gum. The body is what
holds that face up: far too thin, arms to the shins, veins under pale skin."""
from common import *
DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = np.random.default_rng(7)

# ---------------------------------------------------------------- skeleton (rest: upright, arms hanging)
PEL, S1, S2, CHE, NB = V(0, 0.1, 3.0), V(0, 0.14, 3.42), V(0, 0.12, 3.86), V(0, 0.06, 4.3), V(0, -0.04, 4.92)
N2, N3, SKU = V(0, -0.1, 5.1), V(0, -0.14, 5.28), V(0, -0.16, 5.46)
EYE = SKU + V(0, -0.2, 0.66)  # the middle of the face, level with the eyes
bones = {"Root": (None, (0, 0, 0), (0, 0, 0.8)), "Hips": ("Root", PEL, S1), "Spine1": ("Hips", S1, S2), "Spine2": ("Spine1", S2, CHE), "Chest": ("Spine2", CHE, NB),
         "Neck1": ("Chest", NB, N2), "Neck2": ("Neck1", N2, N3), "Neck3": ("Neck2", N3, SKU), "Head": ("Neck3", SKU, SKU + V(0, -0.1, 0.9)),
         "Jaw": ("Head", EYE + V(0, 0.02, -0.3), EYE + V(0, -0.3, -0.56)), "Jaw2": ("Jaw", EYE + V(0, -0.26, -0.54), EYE + V(0, -0.34, -0.78))}
SH, EL, WR, HND, HIP, KNE, ANK, TOE = {}, {}, {}, {}, {}, {}, {}, {}; FING = {}
for s, x in (("L", 1), ("R", -1)):
    bones["Corner" + s] = ("Head", EYE + V(0.05 * x, 0.12, -0.3), EYE + V(0.3 * x, -0.28, -0.3))
    bones["Eye" + s] = ("Head", EYE + V(0.196 * x, -0.3, 0), EYE + V(0.196 * x, -0.44, 0))
    SH[s], EL[s], WR[s] = V(x * 0.62, 0.0, 4.72), V(x * 0.78, 0.12, 3.2), V(x * 0.84, -0.14, 1.78); HND[s] = WR[s] + V(x * 0.02, -0.08, -0.34)
    bones["Clav" + s] = ("Chest", V(x * 0.08, -0.12, 4.78), SH[s]); bones["Upper" + s] = ("Clav" + s, SH[s], EL[s]); bones["Fore" + s] = ("Upper" + s, EL[s], WR[s]); bones["Hand" + s] = ("Fore" + s, WR[s], HND[s])
    for k in range(4):
        u = k - 1.5; a = HND[s] + V(u * 0.02 * x, u * 0.075, 0.03); m = a + V(0.02 * x, u * 0.03, -0.36 + 0.03 * abs(u)); e = m + V(-0.02 * x, 0.02, -0.4)
        bones[f"F{k}a{s}"] = ("Hand" + s, a, m); bones[f"F{k}b{s}"] = (f"F{k}a{s}", m, e); FING[k, s] = (a, m, e)
    a = WR[s] + V(-0.02 * x, -0.1, -0.12); m = a + V(-0.06 * x, -0.17, -0.2); e = m + V(-0.02 * x, -0.05, -0.28); bones["Thumb" + s] = ("Hand" + s, a, e); FING["t", s] = (a, m, e)
    HIP[s], KNE[s], ANK[s], TOE[s] = V(x * 0.26, 0.08, 2.92), V(x * 0.3, -0.06, 1.58), V(x * 0.3, 0.14, 0.24), V(x * 0.34, -0.42, 0.07)
    bones["Thigh" + s] = ("Hips", HIP[s], KNE[s]); bones["Shin" + s] = ("Thigh" + s, KNE[s], ANK[s]); bones["Foot" + s] = ("Shin" + s, ANK[s], TOE[s])
sk = Skeleton(bones); print("bones", len(bones))

# ---------------------------------------------------------------- body
VEINS = []
def snap(S, P):
    """lay points onto the sculpt's surface"""
    f = lambda q: map_coordinates(S.d, ((q - S.lo) / S.h).T, order=1, mode="nearest")
    for _ in range(12):
        g = np.stack([f(P + d) - f(P - d) for d in np.eye(3) * S.h * 1.5], 1); g /= np.maximum(np.linalg.norm(g, axis=1), 1e-6)[:, None]; P = P - g * np.clip(f(P), -0.08, 0.08)[:, None]
    return P
def vein(S, pts, r, wob=0.02, n=26):
    P = spline(pts, n); P[1:-1] += rng.normal(0, wob * 0.6, (n - 2, 3)); P = snap(S, P); VEINS.append(P); S.line(P, [r * 0.5, r, r * 0.35], k=0.018, n=n)
S = Sculpt((-1.2, -0.75, -0.06), (1.2, 0.7, 5.75), 0.027 if DRAFT else 0.0165)
for i, z in enumerate(np.linspace(3.1, 5.0, 14)):  # the spine stands out like a zip
    c = V(0, np.interp(z, [3, 3.45, 4.3, 5.0], [0.2, 0.22, 0.24, 0.06]), z); S.ell(c, (0.085, 0.09, 0.06), k=0.045); S.cap(c, c + V(0, 0.13, -0.05), 0.036, 0.014, k=0.03)
S.line([(0, 0.14, 3.0), (0, 0.16, 3.45), (0, 0.13, 4.1), (0, 0.02, 4.95)], [0.11, 0.075, 0.12, 0.09], k=0.08)
S.line([(0, 0.0, 3.05), (0, 0.06, 3.45), (0, 0.02, 3.9)], [0.15, 0.09, 0.17], k=0.12)  # a waist you could close a hand round
S.ell((0, -0.02, 4.34), (0.455, 0.325, 0.48), k=0.08); S.ell((0, 0.02, 3.92), (0.4, 0.25, 0.4), k=0.12); S.ell((0, 0.05, 3.3), (0.24, 0.15, 0.4), k=0.12)
for i in range(9):
    z = 4.82 - i * 0.14; w = [0.28, 0.38, 0.44, 0.47, 0.48, 0.46, 0.42, 0.36, 0.27][i]; d = [0.2, 0.27, 0.32, 0.34, 0.35, 0.33, 0.3, 0.24, 0.16][i]; drop = 0.16 + 0.03 * i
    for x in (1, -1):
        P = [V(x * 0.05, 0.17, z), V(x * w * 0.62, 0.22, z - 0.02), V(x * w, 0.0, z - drop * 0.5), V(x * w * 0.8, -d * 0.72, z - drop * 0.95)] + ([V(x * 0.08, -d, z - drop * 0.92)] if i < 7 else [])
        S.line(P, [0.034, 0.032, 0.03, 0.028, 0.026][:len(P)], k=0.05, n=18)
S.line([(0, -0.2, 4.7), (0, -0.32, 4.35), (0, -0.35, 3.95)], [0.05, 0.045, 0.025], k=0.05)
for s, x in (("L", 1), ("R", -1)):
    S.line([V(x * 0.05, -0.2, 4.76), V(x * 0.3, -0.22, 4.86), SH[s] + V(0, 0, 0.04)], [0.04, 0.03, 0.05], k=0.035)
    S.line([V(x * 0.24, 0.22, 4.78), V(x * 0.4, 0.26, 4.4), V(x * 0.26, 0.22, 4.1)], [0.04, 0.04, 0.02], k=0.06); S.line([V(x * 0.24, 0.22, 4.78), SH[s]], [0.036, 0.05], k=0.05)
    for a, b in ((V(x * 0.4, -0.2, 4.5), SH[s] + V(-0.02 * x, -0.04, -0.05)), (V(x * 0.1, 0.12, 4.95), SH[s] + V(-0.05 * x, 0.02, 0.04)), (V(x * 0.4, 0.2, 4.35), SH[s] + V(0, 0.06, -0.08))): S.line([a, (a + b) / 2 + V(0, 0, -0.03), b], [0.035, 0.026, 0.03], k=0.05, n=8)
    S.line([V(x * 0.04, 0.2, 3.15), V(x * 0.27, 0.16, 3.3), V(x * 0.34, -0.06, 3.2), V(x * 0.22, -0.13, 2.95), V(x * 0.03, -0.14, 2.8)], [0.06, 0.055, 0.05, 0.04, 0.04], k=0.05)
    H, K, A = HIP[s], KNE[s], ANK[s]; S.ell(H, (0.1, 0.1, 0.11), k=0.07)
    S.line([H, (H + K) / 2 + V(x * 0.03, -0.04, 0), K], [0.075, 0.05, 0.062], k=0.06)
    for o1, r in ((V(x * 0.04, -0.06, 0), 0.036), (V(-x * 0.04, 0, 0), 0.032), (V(0, 0.06, 0), 0.034)): S.line([H + o1, (H + K) / 2 + o1 + V(0, 0, 0.1), K + o1 * 0.6], [0.03, r, 0.016], k=0.035, n=14)
    S.ell(K + V(0, -0.03, 0), (0.08, 0.09, 0.1), k=0.045); S.line([K, (K + A) / 2 + V(0, -0.02, 0), A], [0.06, 0.036, 0.045], k=0.05); S.line([K + V(0, 0.05, -0.08), (K + A) / 2 + V(0, 0.07, 0.25), A + V(0, 0.05, 0)], [0.028, 0.042, 0.018], k=0.035)
    S.cap(A, A + V(0, 0.1, -0.16), 0.05, 0.042, k=0.045)
    for j in range(4):
        u = j - 1.5; t1 = A + V(u * 0.055 + x * 0.02, -0.3, -0.14); t2 = A + V(u * 0.08 + x * 0.03, -0.6 + 0.04 * abs(u), -0.2); S.line([A + V(0, -0.02, -0.05), t1, t2], [0.048, 0.034, 0.026], k=0.03, n=10); S.ell(t1, (0.034,) * 3, k=0.015)
    H, K, A = SH[s], EL[s], WR[s]; S.ell(H, (0.085, 0.085, 0.09), k=0.05); S.line([H, (H + K) / 2 + V(0.01 * x, 0, 0), K], [0.055, 0.036, 0.046], k=0.045)
    for o1 in (V(0, -0.045, 0), V(0.01 * x, 0.045, 0)): S.line([H + o1, (H + K) / 2 + o1 + V(0, 0, 0.12), K + o1 * 0.6], [0.028, 0.032, 0.014], k=0.03, n=14)
    S.ell(K, (0.058, 0.066, 0.07), k=0.04); S.cap(K, K + V(0, 0.09, 0.02), 0.034, 0.012, k=0.025)
    for o1 in (V(0.024 * x, 0.01, 0), V(-0.024 * x, -0.01, 0)): S.line([K + o1, (K + A) / 2 + o1 * 1.3, A + o1 * 0.9], [0.034, 0.028, 0.024], k=0.02, n=14)
    S.ell(A, (0.05, 0.05, 0.05), k=0.03); S.ell((A + HND[s]) / 2, (0.045, 0.1, 0.17), k=0.04)
    for k in (0, 1, 2, 3, "t"):
        a, m, e = FING[k, s]; S.cap(A, a, 0.02, 0.028, k=0.03); S.cap(a, m, 0.028, 0.021, k=0.012); S.ell(a, (0.034,) * 3, k=0.014); S.ell(m, (0.031,) * 3, k=0.012); S.line([m, m * 0.5 + e * 0.5 + V(0, -0.015, 0), e], [0.023, 0.018, 0.007], k=0.01, n=8)
    for q in range(3): o1 = V(x * 0.05 * math.cos(q * 2), 0.055 * math.sin(q * 2 + 0.6), 0); vein(S, [H + o1 + V(0, 0, -0.2), (H + K) / 2 + o1, K + o1 * 1.1, (K + A) / 2 + o1 * 0.8, A + o1 * 0.8], 0.012, 0.012, 34)
    for q in range(3): o1 = V(x * 0.075 * math.cos(q * 2 + 1), 0.075 * math.sin(q * 2 + 1), 0); H, K, A = HIP[s], KNE[s], ANK[s]; vein(S, [H + o1 + V(0, 0, -0.25), (H + K) / 2 + o1 * 0.85, K + o1, (K + A) / 2 + o1 * 0.7, A + o1 * 0.5], 0.012, 0.012, 34); H, K, A = SH[s], EL[s], WR[s]
    for q in range(5): a = 0.4 + q * 0.5; vein(S, [V(x * 0.12, -0.25 * math.cos(a * 0.4), 4.78), V(x * 0.42 * math.sin(a), -0.33 * math.cos(a), 4.4), V(x * 0.3 * math.sin(a), -0.25 * math.cos(a), 3.85), V(x * 0.12 * math.sin(a), -0.1 * math.cos(a), 3.4)], 0.011, 0.02)
S.line([V(0, 0.0, 4.85), N2, N3, SKU + V(0, 0.0, 0.06)], [0.09, 0.068, 0.064, 0.07], k=0.06)
for x in (1, -1):
    for q, r in ((0.35, 0.022), (1.3, 0.02), (2.3, 0.022)): o1 = V(x * 0.075 * math.sin(q), -0.075 * math.cos(q), 0); S.line([V(x * 0.14 * math.sin(q), -0.02 - 0.14 * math.cos(q), 4.84), N2 + o1, SKU + o1 * 1.3 + V(0, 0, 0.02)], [r * 1.3, r, r * 1.2], k=0.02, n=16)
thin = lambda p: np.where((p[:, 2] < 0.26) | ((abs(p[:, 0]) > 0.7) & (p[:, 2] < 1.8)), 0.1, 1.0)
S.rough(0.010, 0.13, 1, thin); S.rough(0.007, 0.06, 2, thin)
hi = obj("BodyHi", *S.mesh()); outward(hi)

# ---------------------------------------------------------------- the face
Q = Sculpt(EYE + V(-0.56, -0.62, -0.94), EYE + V(0.56, 0.62, 0.78), 0.013 if DRAFT else 0.0075); o = EYE
lipz = lambda x: -0.315 + 0.55 * np.asarray(x) ** 2  # the upper lip: lowest in the middle, the corners drawn up
def half(z): return 0.150 * np.clip((z + 0.775) / 0.48, 0, 1) ** 0.62  # how wide the mouth is, going down
Q.ell(o + V(0, 0.06, 0.18), (0.4, 0.47, 0.45), k=0.02); Q.ell(o + V(0, -0.1, -0.06), (0.36, 0.29, 0.38), k=0.12)
Q.ell(o + V(0, 0.0, -0.34), (0.2, 0.24, 0.3), k=0.13); Q.line([o + V(0, 0.1, -0.32), o + V(0, 0.0, -0.55), o + V(0, -0.22, -0.78)], [0.19, 0.115, 0.05], k=0.1)  # a throat, not a jowl
for x in (1, -1):
    Q.line([o + V(x * 0.262, 0.06, -0.14), o + V(x * 0.19, -0.17, -0.34), o + V(x * 0.118, -0.295, -0.61), o + V(0, -0.35, -0.815)], [0.055, 0.04, 0.033, 0.036], k=0.055, n=28)  # the jaw: narrow, long, skin on bone
    Q.line([o + V(x * 0.262, 0.06, -0.2), o + V(x * 0.165, -0.05, -0.5), o + V(x * 0.05, -0.27, -0.79)], [0.03, 0.022, 0.02], k=0.05, n=18)  # its lower edge showing through
    Q.line([o + V(x * 0.07, -0.36, -0.2), o + V(x * 0.2, -0.355, -0.2), o + V(x * 0.29, -0.18, -0.16)], [0.026, 0.032, 0.022], k=0.08, n=16)  # cheeks pushed up by the grin
Q.line([o + V(0, -0.36, 0.12), o + V(0, -0.375, -0.02), o + V(0, -0.45, -0.185)], [0.045, 0.04, 0.042], k=0.06, n=14); Q.ell(o + V(0, -0.455, -0.185), (0.05, 0.045, 0.04), k=0.03)  # short, turned up
for x in (1, -1): Q.ell(o + V(x * 0.055, -0.415, -0.21), (0.034, 0.04, 0.03), k=0.025)
Q.line([o + V(0, -0.4, -0.225), o + V(0, -0.345, -0.3)], [0.024, 0.02], k=0.05)
for x in (1, -1):
    Q.ell(o + V(x * 0.196, -0.425, 0), (0.137, 0.15, 0.135), k=0.1, cut=True); Q.ell(o + V(x * 0.196, -0.31, 0), (0.125, 0.125, 0.122), k=0.012, cut=True)
    for a in np.linspace(0, 2 * math.pi, 22, endpoint=False):  # lids: a thin ring stretched right back off the eye
        p, q = [o + V(x * 0.196 + 0.131 * math.cos(t), -0.375 + 0.05 * abs(math.cos(t)) , 0.127 * math.sin(t)) for t in (a, a + 0.29)]; Q.cap(p, q, 0.015, k=0.014)
    Q.ell(o + V(x * 0.028, -0.47, -0.222), (0.016, 0.03, 0.017), k=0.012, cut=True)
for x in (1, -1):  # cheek: skin drawn tight from the jaw back to the throat
    for t in np.linspace(0.1, 0.92, 8): Q.line([o + V(x * (0.2 - 0.135 * t), -0.16 - 0.16 * t, -0.33 - 0.42 * t), o + V(x * (0.185 - 0.1 * t), -0.02 - 0.12 * t, -0.36 - 0.36 * t), o + V(x * (0.15 - 0.06 * t), 0.1 - 0.12 * t, -0.36 - 0.28 * t)], [0.026, 0.03, 0.03], k=0.05, n=12)
for z in np.arange(-0.755, -0.27, 0.0125):  # the mouth: a black V, deep into the head
    for y in np.arange(-0.62, -0.15 - 0.16 * float(sm(-0.4, -0.7, z)), 0.03):  # (shallower towards the chin, narrower the deeper: the cheeks stay whole)
        w = half(z) * (1 - 0.62 * float(sm(-0.36, -0.12, y)))
        xs = np.linspace(-w, w, 15); xs = xs[lipz(xs) - 0.018 > z]
        if len(xs) > 1:
            if xs[0] * xs[-1] < 0 and len(xs) == 15: Q.cap(o + V(-w, y, z), o + V(w, y, z), 0.02, k=0.012, cut=True)
            else:
                for g in (xs[xs < 0], xs[xs > 0]):
                    if len(g): Q.cap(o + V(g[0], y, z), o + V(g[-1], y, z), 0.02, k=0.012, cut=True)
# gums: a thin wet ridge just inside the lips, all the way round. The teeth stand in it
def rim(x, z):
    """how far forward the lip is at x, z"""
    ys = np.linspace(-0.6, 0.0, 400); f = map_coordinates(Q.d, ((o + np.stack([np.full(400, x), ys, np.full(400, z)], 1) - Q.lo) / Q.h).T, order=1, mode="nearest"); k = np.argmax(f < 0); return ys[k] if f[k] < 0 else -0.3
GUM = {}
xs = np.linspace(-0.134, 0.134, 25); GUM["up"] = np.array([[x, rim(x, lipz(x) + 0.018) + 0.036, lipz(x) - 0.004] for x in xs])
for s, x in (("L", 1), ("R", -1)):
    zs = np.linspace(-0.34, -0.745, 30); GUM[s] = np.array([[x * half(z), rim(x * (half(z) + 0.02), z) + 0.036, z] for z in zs])
for g in GUM.values():
    g[:, 1] = np.convolve(np.pad(g[:, 1], 3, "edge"), np.ones(7) / 7, "valid"); Q.line([o + q for q in g], [0.0135] * len(g), k=0.012, n=60)
VB = len(VEINS)
for x in (1, -1):
    for q in range(0, 5, 2): vein(Q, [o + V(x * (0.05 + q * 0.06), -0.36 + q * 0.05, 0.3 + 0.02 * q), o + V(x * (0.1 + q * 0.065), -0.27 + q * 0.07, 0.48), o + V(x * (0.08 + q * 0.06), -0.02 + q * 0.05, 0.62 - 0.03 * q)], 0.0065, 0.014, 20)
    for q in range(4): vein(Q, [o + V(x * 0.3, -0.3 + q * 0.03, -0.02 - q * 0.05), o + V(x * 0.37, -0.12 + 0.05 * q, 0.06 - q * 0.09), o + V(x * 0.36, 0.1, 0.12 - q * 0.12)], 0.008, 0.012, 16)
front = lambda p: np.where(p[:, 1] < o[1] - 0.2, 0.45, 1.0); Q.rough(0.006, 0.09, 4, front); Q.rough(0.012, 0.35, 5, front)
head = obj("HeadHi", *Q.mesh()); outward(head)
import bmesh
def balls(seg):
    bm = bmesh.new()
    for x in (1, -1): bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=seg // 2, radius=0.119, matrix=Matrix.Translation(Vector(o + V(x * 0.196, -0.3, 0))) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    me = bpy.data.meshes.new("Eyes"); bm.to_mesh(me); bm.free(); e = bpy.data.objects.new("Eyes", me); bpy.context.collection.objects.link(e); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); outward(e); return e
eyesHi, eyesLo = balls(96), balls(18)

# every tooth its own: small, narrow, broken off at its own height, none quite where it should be
def teeth():
    r = np.random.default_rng(41); vs, fs, col, root = [], [], [], []
    def tooth(at, up, along, long, wide):
        up = up / np.linalg.norm(up); along = along - up * (along @ up); along /= np.linalg.norm(along); out = np.cross(along, up); n = 5; b = len(vs); lean = along * r.normal(0, 0.22) + out * r.normal(0, 0.12)
        tone = np.array([0.40, 0.33, 0.21]) * r.uniform(0.55, 1.05); chip = r.integers(0, n)
        for lv, (h, w) in enumerate(((-0.35, 0.8), (0.12, 1.0), (0.55, 0.78), (0.86, 0.4))):
            for q in range(n):
                a = 2 * math.pi * q / n + 0.3; j = 1 + r.normal(0, 0.09); hh = h - (0.2 * r.random() if lv == 3 else 0) - (0.28 if lv == 3 and q == chip else 0)
                vs.append(at + (up + lean * max(h, 0)) * long * hh + (along * math.cos(a) * wide * 0.5 + out * math.sin(a) * wide * 0.36) * w * j)
                col.append(tone * (0.22, 0.6, 0.95, 0.8)[lv] * r.uniform(0.85, 1.1)); root.append(at)
        vs.append(at + (up + lean) * long * r.uniform(0.92, 1.0) + along * wide * r.normal(0, 0.16)); col.append(tone * 0.7); root.append(at)
        for lv in range(3):
            for q in range(n): p = (q + 1) % n; fs.append((b + lv * n + q, b + lv * n + p, b + lv * n + n + p, b + lv * n + n + q))
        for q in range(n): fs.append((b + 3 * n + q, b + 3 * n + (q + 1) % n, b + 4 * n))
    def row(g, up, first, last):
        d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(g, axis=0), axis=1))]; t = first
        while t < d[-1] - last:
            wide = r.uniform(0.013, 0.023); at = np.array([np.interp(t, d, g[:, k]) for k in range(3)]); al = np.array([np.interp(min(t + 0.01, d[-1]), d, g[:, k]) - np.interp(max(t - 0.01, 0), d, g[:, k]) for k in range(3)])
            if r.random() > 0.06: tooth(o + at + V(0, r.normal(0, 0.004), 0), up(at), al, r.uniform(0.026, 0.052) * (1.25 if r.random() < 0.14 else 1), wide)  # (and here and there one is gone)
            t += wide * r.uniform(0.85, 1.25)
    row(GUM["up"], lambda p: V(-p[0] * 0.5, 0.12, -1), 0.008, 0.008)
    for s, x in (("L", 1), ("R", -1)): row(GUM[s], lambda p: V(-x * 1.0, 0.12, 0.75), 0.03, 0.02)
    me = bpy.data.meshes.new("Teeth"); me.from_pydata([tuple(v) for v in vs], [], fs); e = bpy.data.objects.new("Teeth", me); bpy.context.collection.objects.link(e); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.update()
    import bmesh as B; bm = B.new(); bm.from_mesh(me); B.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    return e, np.array(col), np.array(root)
teethHi, toothCol, ROOTS = teeth(); teethLo = teethHi.copy(); teethLo.data = teethHi.data.copy(); teethLo.name = "TeethLo"; bpy.context.collection.objects.link(teethLo); print("teeth", len(ROOTS) // 21)

# ---------------------------------------------------------------- paint
def coat(ob, veins, dark):
    p = np.array([v.co for v in ob.data.vertices]); c = np.array([0.50, 0.49, 0.47])[None] * (0.62 + 0.55 * noise(p, 0.35, 11) + 0.25 * noise(p, 0.07, 12))[:, None]
    d, _ = cKDTree(np.vstack(veins)).query(p); v = np.exp(-(d / 0.022) ** 2)[:, None]; c = c * (1 - 0.62 * v) + np.array([0.10, 0.105, 0.14]) * 0.62 * v
    return p, c * dark(p)[:, None]
p, c = coat(hi, [spline(q, 90) for q in VEINS[:VB]], lambda p: np.clip(0.5 + 0.5 * sm(2.4, 5.0, p[:, 2]), 0, 1) * np.where((abs(p[:, 0]) > 0.6) & (p[:, 2] < 2.6), 0.45 + 0.55 * sm(1.0, 2.6, p[:, 2]), 1))
paint(hi, c)
p, c = coat(head, [spline(q, 90) for q in VEINS[VB:]], lambda p: np.ones(len(p))); r = p - o
fr = r[:, 1] < -0.12; e = np.minimum(np.hypot(r[:, 0] - 0.196, r[:, 2]), np.hypot(r[:, 0] + 0.196, r[:, 2]))
ring = np.where(fr, 1 - 0.84 * np.exp(-((np.maximum(e - 0.115, 0)) / 0.05) ** 2), 1)  # the dark round the eyes
brow = np.where(fr, 1 - 0.5 * np.exp(-((r[:, 2] - 0.265 - 0.1 * abs(r[:, 0])) / 0.022) ** 2) * sm(0.06, 0.12, abs(r[:, 0])) * (1 - sm(0.24, 0.32, abs(r[:, 0]))), 1)
crease = np.where(fr, 1 - 0.45 * np.exp(-((r[:, 2] - lipz(r[:, 0]) - 0.03) / 0.03) ** 2) * sm(0.1, 0.24, abs(r[:, 0])), 1)
inside = (abs(r[:, 0]) < half(r[:, 2]) + 0.012) & (r[:, 2] < lipz(r[:, 0]) + 0.004) & (r[:, 2] > -0.785) & (r[:, 1] > -0.40 - 0.02) & (r[:, 1] < 0.2)
lit = 0.42 + 0.95 * np.exp(-((r[:, 0] / 0.17) ** 2 + ((r[:, 2] + 0.1) / 0.24) ** 2)) + 0.35 * np.exp(-((r[:, 2] - 0.32) / 0.22) ** 2 - (r[:, 0] / 0.32) ** 2)  # palest down the middle, lost at the edges, like the picture
back = 1 - 0.5 * sm(-0.1, 0.35, r[:, 1]); nd = np.minimum(np.linalg.norm((r - V(0.028, -0.47, -0.222)) / V(1, 1.6, 1), axis=1), np.linalg.norm((r - V(-0.028, -0.47, -0.222)) / V(1, 1.6, 1), axis=1))
nost = 1 - 0.95 * np.exp(-(nd / 0.02) ** 2)
depth = np.where(inside, 0.003, 1.0)
c *= (ring * brow * crease * lit * back * nost * depth)[:, None]
gd = cKDTree(np.vstack([spline([q for q in g], 160) for g in GUM.values()])).query(r)[0]; gum = np.exp(-(gd / 0.014) ** 2)[:, None] * (r[:, 1] < 0)[:, None]; c = c * (1 - gum) + np.array([0.085, 0.034, 0.03]) * (0.6 + 0.8 * noise(p, 0.05, 21))[:, None] * gum
paint(head, c, np.clip(c.mean(1) * 1.5, 0, 1) * np.where(fr, 1, 0) * np.exp(-(np.linalg.norm(r[:, [0, 2]] / V(0.42, 0.85), axis=1)) ** 4))
p = np.array([v.co for v in eyesHi.data.vertices]); s1 = np.sign(p[:, 0]); r = p - np.stack([o[0] + s1 * 0.196, np.full(len(p), o[1] - 0.3), np.full(len(p), o[2])], 1)
a = np.arctan2(np.hypot(r[:, 0], r[:, 2]), -r[:, 1]); th = np.arctan2(r[:, 2], r[:, 0]); fib = 0.8 + 0.2 * np.sin(th * 31 + 3 * np.sin(th * 7))
g = np.interp(a, [0, 0.34, 0.37, 0.44, 0.62, 0.69, 0.74, 0.84, 0.92, 1.02, 1.3], [0.004, 0.004, 0.05, 0.20, 0.17, 0.04, 0.035, 0.24, 0.27, 0.16, 0.05]) * np.where((a > 0.36) & (a < 0.72), fib, 1)
paint(eyesHi, np.stack([g, g * 0.95, g * 0.9], 1), np.clip(g * 1.7, 0, 1) * (a < 1.25))
hi.data.materials.append(skin("hBody", 0.35, 30, (0.5, 0.8))); head.data.materials.append(skin("hHead", 0.16, 42, (0.42, 0.68))); eyesHi.data.materials.append(skin("hEyes", 0.0, 10, (0.08, 0.12), False)); paint(teethHi, toothCol); teethHi.data.materials.append(skin("hTeeth", 0.12, 60, (0.3, 0.5)))
parts = {"Body": (hi, low(hi, 9500, "Body")), "Head": (head, low(head, 7600, "Head")), "Eyes": (eyesHi, eyesLo), "Teeth": (teethHi, teethLo)}
print({n: tris(x[1]) for n, x in parts.items()})

# ---------------------------------------------------------------- weights
fingers = lambda s: [f"F{k}{j}{s}" for k in range(4) for j in "ab"] + ["Thumb" + s]
def pick(i, p):
    s = "L" if p[0] > 0 else "R"; ax = abs(p[0])
    if p[2] < 2.75 and ax < 0.56: return ["Thigh" + s, "Shin" + s, "Foot" + s]
    if ax > 0.56 and p[2] < 4.72: return ["Hand" + s] + fingers(s) + (["Fore" + s] if p[2] > 1.6 else []) if p[2] < 1.85 else ["Upper" + s, "Fore" + s] + (["Clav" + s] if p[2] > 4.5 else []) + (["Hand" + s] if p[2] < 2.0 else [])
    if p[2] > 4.82 and ax < 0.2: return ["Chest", "Neck1", "Neck2", "Neck3"]
    if p[2] < 3.12: return ["Hips", "Thigh" + s] if p[2] < 3.0 else ["Hips", "Spine1"]
    return ["Hips", "Spine1", "Spine2", "Chest"] if ax < 0.42 or p[2] < 4.55 else ["Chest", "Clav" + s]
def faceW(i, p):
    r = p - o; j = float(sm(0.0, 0.1, lipz(min(abs(r[0]), 0.3)) - 0.03 - r[2]) * sm(0.16, 0.02, r[1])); j2 = j * float(sm(-0.5, -0.66, r[2])) if j else 0
    if r[2] < -0.3 and r[1] > 0.02: j *= 0.3
    w = {"Jaw": max(j - j2, 0), "Jaw2": j2}
    for s, x in (("L", 1), ("R", -1)):
        c = 0.85 * math.exp(-np.sum((r - V(0.148 * x, -0.3, -0.29)) ** 2) / 0.012); w["Corner" + s] = c; w["Jaw"] *= 1 - c
    w["Head"] = max(0, 1 - sum(w.values())); return {k: v for k, v in w.items() if v > 0.01}
weigh(parts["Body"][1], sk, pick, 3.5); weigh(parts["Head"][1], sk, faceW); weigh(teethLo, sk, lambda i, p: faceW(0, ROOTS[i])); weigh(eyesLo, sk, lambda i, p: {"EyeL" if p[0] > 0 else "EyeR": 1.0})
arm = rig("AsperRig", sk, bones)
whole = atlas(parts, {"Body": (0, 0, 0.5, 1), "Head": (0.5, 0.2, 0.5, 0.8), "Eyes": (0.5, 0, 0.2, 0.2), "Teeth": (0.72, 0, 0.28, 0.2)}, "Asper", 1024 if DRAFT else 2048, DRAFT, glow=True)
m = whole.modifiers.new("Armature", "ARMATURE"); m.object = arm; whole.parent = arm; T = tris(whole); print("TRIS", T); assert T <= 20000, T
if __name__ == "__main__":
    B = ((4, -6, 8, 2600), (-5, -3, 5, 900), (0, 6, 7, 1600)); n = 10 if DRAFT else 32
    shot(whole, "/tmp/a1.jpg", (-1.5, -12, 4.0), (0, 0, 3.2), lens=52, res=(420, 640), samples=n, lights=B, world=0.35); shot(whole, "/tmp/a2.jpg", (9, -7, 4.4), (0, 0, 3.2), lens=52, res=(420, 640), samples=n, lights=B, world=0.35)
    shot(whole, "/tmp/a3.jpg", (0, -3.6, EYE[2] - 0.08), (0, -0.3, EYE[2] - 0.08), lens=70, res=(640, 640), samples=n, lights=((0, -3.4, EYE[2] + 0.2, 45),), world=0.01)
    import cv2; cv2.imwrite("/tmp/asper.jpg", np.hstack([cv2.imread("/tmp/a1.jpg"), cv2.imread("/tmp/a2.jpg"), cv2.imread("/tmp/a3.jpg")]))
