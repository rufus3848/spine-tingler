"""THE DEMON: `python3 demon.py [draft]`. The old one's bones (long smooth skull, cage of ribs, thin legs, a blade for a right
arm) with dead black flesh dried onto them. Sculpted as distance fields, decimated, the detail baked into its maps."""
import sys
from kit import *
import cv2

DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
SZ = 1024

# ---------------------------------------------------------------- skeleton: 6.6 studs tall, stooped
PEL, WAI, CHE, NEC, SKU = V(0, 0.12, 3.25), V(0, 0.16, 3.75), V(0, 0.02, 4.6), V(0, -0.22, 5.42), V(0, -0.52, 5.85)
bones = {
    "Root": (None, (0, 0, 0), (0, 0, 0.8)), "Hips": ("Root", PEL, WAI), "Spine": ("Hips", WAI, CHE), "Chest": ("Spine", CHE, NEC),
    "Neck": ("Chest", NEC, SKU), "Head": ("Neck", SKU, SKU + V(0, -0.1, 0.75)), "Jaw": ("Head", SKU + V(0, -0.16, 0.02), SKU + V(0, -0.5, -0.62)),
}
SH = {"L": V(0.82, -0.06, 5.16), "R": V(-0.82, -0.06, 5.16)}
EL, WR = V(1.22, 0.16, 3.85), V(1.34, -0.42, 2.72)  # the left arm: long, hanging
BEL, BWR, BTIP = V(-1.25, 0.2, 3.95), V(-1.34, -0.28, 3.1), V(-1.5, -1.0, 0.35)  # the right: a stump, and the blade growing out of it
bones["ClavL"] = ("Chest", (0.12, -0.3, 5.2), SH["L"]); bones["UpperL"] = ("ClavL", SH["L"], EL); bones["ForeL"] = ("UpperL", EL, WR)
HND = WR + V(0.02, -0.16, -0.42); bones["HandL"] = ("ForeL", WR, HND); FING = []
for k in range(4):
    u = k - 1.5; a = HND + V(u * 0.085, -0.02 * abs(u), 0.04); m = a + V(u * 0.06, -0.14, -0.38); e = m + V(u * 0.02, 0.06, -0.46)
    bones[f"F{k}a"] = ("HandL", a, m); bones[f"F{k}b"] = (f"F{k}a", m, e); FING.append((a, m, e))
TH = (WR + V(-0.1, -0.06, -0.12), WR + V(-0.26, -0.26, -0.34), WR + V(-0.28, -0.36, -0.66)); bones["Ta"] = ("HandL", TH[0], TH[1]); bones["Tb"] = ("Ta", TH[1], TH[2])
bones["ClavR"] = ("Chest", (-0.12, -0.3, 5.2), SH["R"]); bones["UpperR"] = ("ClavR", SH["R"], BEL); bones["ForeR"] = ("UpperR", BEL, BWR); bones["Blade"] = ("ForeR", BWR, BTIP)
HIP, KNE, ANK, TOE = {}, {}, {}, {}
for s, x in (("L", 1), ("R", -1)):
    HIP[s], KNE[s], ANK[s], TOE[s] = V(x * 0.34, 0.1, 3.1), V(x * 0.4, -0.1, 1.72), V(x * 0.4, 0.2, 0.3), V(x * 0.44, -0.5, 0.07)
    bones["Thigh" + s] = ("Hips", HIP[s], KNE[s]); bones["Shin" + s] = ("Thigh" + s, KNE[s], ANK[s]); bones["Foot" + s] = ("Shin" + s, ANK[s], TOE[s])
sk = Skeleton(bones); print("bones", len(bones))
EYES = [SKU + V(0.165, -0.445, 0.32), SKU + V(-0.165, -0.445, 0.32)]

# ---------------------------------------------------------------- the body
h = 0.026 if DRAFT else 0.018
S = Sculpt((-1.75, -1.0, -0.06), (1.8, 0.95, 5.9), h)
rng = np.random.default_rng(3)
mir = lambda p, x: V(p[0] * x, p[1], p[2])
for i, z in enumerate(np.linspace(3.5, 5.35, 13)):  # the spine stands out of its back, vertebra by vertebra
    c = V(0, np.interp(z, [3.2, 3.75, 4.6, 5.42], [0.24, 0.26, 0.24, 0.0]), z); S.ell(c, (0.11, 0.11, 0.075), k=0.05)
    S.cap(c, c + V(0, 0.2 - 0.004 * i, -0.06), 0.045, 0.016, k=0.03)
    if z < 4.1:
        for x in (1, -1): S.cap(c, c + V(0.17 * x, 0.02, -0.03), 0.03, 0.02, k=0.03)
S.line([(0, 0.2, 3.3), (0, 0.22, 3.8), (0, 0.17, 4.6), (0, -0.02, 5.35)], [0.12, 0.09, 0.13, 0.12], k=0.08)
S.line([(0, -0.02, 3.45), (0, 0.02, 3.8), (0, 0.0, 4.2)], [0.16, 0.13, 0.2], k=0.12)  # the belly, sucked in to nothing
for i in range(8):  # ribs: round from the spine, down and forward to the breastbone (the lowest float free)
    z = 5.2 - i * 0.165; w = [0.36, 0.48, 0.56, 0.6, 0.61, 0.58, 0.52, 0.42][i]; d = [0.28, 0.36, 0.42, 0.46, 0.47, 0.46, 0.42, 0.3][i]; drop = 0.2 + 0.035 * i
    for x in (1, -1):
        P = [V(x * 0.06, 0.2, z), V(x * w * 0.62, 0.27, z - 0.02), V(x * w, 0.02, z - drop * 0.5), V(x * w * 0.8, -d * 0.72, z - drop * 0.95)]
        P += [V(x * 0.1, -d, z - drop * 0.92)] if i < 6 else []
        S.line(P, [0.05, 0.045, 0.04, 0.038, 0.036][:len(P)], k=0.025, n=18)
S.line([(0, -0.3, 5.05), (0, -0.44, 4.7), (0, -0.48, 4.25)], [0.065, 0.06, 0.035], k=0.05)
S.ell((0, -0.05, 4.62), (0.42, 0.28, 0.56), k=0.06)  # dried skin, sunk between the ribs
for x in (1, -1):
    S.line([V(x * 0.06, -0.31, 5.18), V(x * 0.4, -0.33, 5.3), V(x * 0.78, -0.1, 5.24)], [0.055, 0.04, 0.065], k=0.04)  # collarbones
    S.line([V(x * 0.3, 0.3, 5.2), V(x * 0.5, 0.33, 4.75), V(x * 0.34, 0.29, 4.5)], [0.05, 0.05, 0.03], k=0.07); S.line([V(x * 0.3, 0.3, 5.2), V(x * 0.8, 0.06, 5.24)], [0.045, 0.06], k=0.05)
    for a, b in ((V(x * 0.5, -0.3, 4.95), V(x * 0.8, -0.1, 5.1)), (V(x * 0.3, -0.36, 4.8), V(x * 0.78, -0.12, 5.02)), (V(x * 0.52, 0.28, 4.8), V(x * 0.8, 0.0, 5.05)), (V(x * 0.1, -0.25, 5.25), V(x * 0.06, -0.38, 5.75)), (V(x * 0.3, 0.2, 5.25), V(x * 0.12, -0.2, 5.7))):
        S.line([a, (a + b) / 2 + V(0, 0, -0.05), b], [0.05, 0.03, 0.04], k=0.05, n=8)  # cords of muscle
    S.line([V(x * 0.05, 0.27, 3.45), V(x * 0.36, 0.2, 3.62), V(x * 0.44, -0.1, 3.5), V(x * 0.3, -0.18, 3.2), V(x * 0.04, -0.2, 3.0)], [0.08, 0.07, 0.06, 0.05, 0.05], k=0.06)  # the pelvis
    S.ell((x * 0.28, 0.12, 3.42), (0.18, 0.06, 0.22), k=0.07); s = "L" if x > 0 else "R"
    S.ell(HIP[s], (0.12, 0.13, 0.13), k=0.08)
    H, K, A, T = HIP[s], KNE[s], ANK[s], TOE[s]
    S.line([H, (H + K) / 2 + V(x * 0.05, -0.06, 0), K], [0.1, 0.075, 0.085], k=0.07)
    for o1, r in ((V(x * 0.06, -0.09, 0), 0.06), (V(-x * 0.06, -0.02, 0), 0.05), (V(x * 0.02, 0.09, 0), 0.055)):  # thigh sinews
        S.line([H + o1 * 0.8, (H + K) / 2 + o1 * 1.15 + V(0, 0, 0.15), K + o1 * 0.6 + V(0, 0, 0.06)], [0.04, r, 0.022], k=0.04, n=14)
    S.ell(K + V(0, -0.03, 0), (0.105, 0.12, 0.13), k=0.05); S.ell(K + V(0, -0.11, 0.02), (0.06, 0.05, 0.075), k=0.03)
    S.line([K, (K + A) / 2 + V(0, -0.03, 0), A], [0.085, 0.055, 0.06], k=0.06); S.line([K + V(0, 0.08, -0.08), (K + A) / 2 + V(0, 0.1, 0.25), A + V(0, 0.07, 0.0)], [0.04, 0.07, 0.025], k=0.04)
    S.cap(A, A + V(0, 0.12, -0.2), 0.065, 0.055, k=0.05)
    for j in range(3):  # long splayed toes
        u = j - 1; t1 = A + V(u * 0.1 + x * 0.02, -0.36, -0.18); t2 = A + V(u * 0.17 + x * 0.03, -0.72 + 0.05 * abs(u), -0.255)
        S.line([A + V(0, -0.02, -0.06), t1, t2], [0.065, 0.048, 0.04], k=0.04, n=10); S.cap(t2, t2 + V(u * 0.03, -0.16, -0.0), 0.028, 0.006, k=0.01)
# the left arm
S.ell(SH["L"], (0.13, 0.13, 0.13), k=0.06); S.line([SH["L"], (SH["L"] + EL) / 2 + V(0.03, 0.0, 0), EL], [0.085, 0.055, 0.07], k=0.06)
S.line([SH["L"] + V(0, -0.08, -0.1), (SH["L"] + EL) / 2 + V(0.0, -0.08, 0.05), EL + V(0, -0.05, 0.1)], [0.045, 0.06, 0.02], k=0.04); S.line([SH["L"] + V(0.02, 0.08, -0.1), (SH["L"] + EL) / 2 + V(0.02, 0.08, 0), EL + V(0, 0.06, 0.05)], [0.04, 0.05, 0.025], k=0.04)
S.ell(EL, (0.085, 0.09, 0.095), k=0.05); S.cap(EL, EL + V(0.02, 0.13, 0.03), 0.05, 0.015, k=0.03)
for o1 in (V(0.045, 0, 0), V(-0.045, 0.0, 0)):
    S.line([EL + o1 * 0.6, (EL + WR) / 2 + o1 * 1.2, WR + o1 * 0.6], [0.05, 0.042, 0.035], k=0.025, n=14)
S.line([EL + V(0, -0.05, -0.1), EL * 0.6 + WR * 0.4 + V(0, -0.06, 0), WR], [0.035, 0.05, 0.02], k=0.04)
S.ell(WR, (0.07, 0.06, 0.07), k=0.04); S.ell((WR + HND) / 2, (0.14, 0.05, 0.2), k=0.05)
for a, m, e in FING:
    S.cap(WR, a, 0.03, 0.036, k=0.03); S.cap(a, m, 0.038, 0.03, k=0.012); S.ell(a, (0.046,) * 3, k=0.015); S.ell(m, (0.042,) * 3, k=0.012); S.line([m, m * 0.45 + e * 0.55 + V(0, -0.04, 0), e], [0.032, 0.024, 0.005], k=0.01, n=8)
S.cap(TH[0], TH[1], 0.045, 0.032, k=0.04); S.ell(TH[1], (0.042,) * 3, k=0.012); S.cap(TH[1], TH[2], 0.03, 0.006, k=0.01)
# the right arm: swollen at the elbow, bone breaking out of it
S.ell(SH["R"], (0.15, 0.15, 0.14), k=0.06); S.line([SH["R"], (SH["R"] + BEL) / 2 + V(-0.04, 0, 0), BEL], [0.1, 0.08, 0.1], k=0.06)
S.line([SH["R"] + V(0, -0.1, -0.08), (SH["R"] + BEL) / 2 + V(-0.02, -0.11, 0), BEL + V(0, -0.08, 0.08)], [0.05, 0.075, 0.03], k=0.04); S.line([SH["R"] + V(0, 0.1, -0.08), (SH["R"] + BEL) / 2 + V(-0.02, 0.11, 0), BEL + V(0, 0.08, 0.05)], [0.05, 0.065, 0.03], k=0.04)
S.ell(BEL, (0.12, 0.13, 0.13), k=0.06); S.line([BEL, (BEL + BWR) / 2, BWR + V(0, -0.06, -0.15)], [0.11, 0.12, 0.085], k=0.06)
for k in range(5):
    a = k / 5 * 6.28; o1 = V(math.cos(a) * 0.1, math.sin(a) * 0.13, 0); S.line([BEL + o1 * 0.9, (BEL + BWR) / 2 + o1 * 1.15, BWR + o1 * 0.75 + V(0, -0.1, -0.28)], [0.03, 0.035, 0.012], k=0.03, n=10)  # flesh clinging to the blade's root
for k in range(3):
    S.cap(BEL + V(-0.04, 0.08, 0.06 - k * 0.2), BEL + V(-0.1, 0.34 - k * 0.07, 0.2 - k * 0.22), 0.045, 0.006, k=0.03)  # spurs
thin = lambda p: np.where((p[:, 2] < 0.32) | ((p[:, 0] > 0.9) & (p[:, 2] < 2.85)), 0.12, 1.0)  # (not the fingers and toes: it would eat them)
S.rough(0.017, 0.16, 1, thin); S.rough(0.012, 0.07, 2, thin); S.rough(0.018, 0.5, 3, thin)
v, f = S.mesh(); hi = obj("BodyHi", v, f); print("body hi", len(f))

# ---------------------------------------------------------------- the head: long, smooth, wrong. No eye sockets, and far too much mouth
h2 = 0.013 if DRAFT else 0.009; o = SKU
def head_sdf(jaw):
    Q = Sculpt(o + V(-0.55, -0.85, -0.85), o + V(0.55, 0.65, 0.95), h2)
    if not jaw:
        Q.ell(o + V(0, 0.02, 0.42), (0.37, 0.46, 0.42), k=0.02); Q.ell(o + V(0, 0.24, 0.5), (0.3, 0.36, 0.33), k=0.12, rot=(0.35, "X"))  # the long cranium
        Q.line([o + V(0, -0.22, 0.4), o + V(0, -0.36, 0.12), o + V(0, -0.46, -0.14)], [0.3, 0.19, 0.075], k=0.1)  # it narrows straight down into the muzzle
        for x in (1, -1):
            Q.line([o + V(x * 0.26, -0.12, 0.2), o + V(x * 0.25, -0.3, 0.14), o + V(x * 0.13, -0.46, -0.02)], [0.05, 0.055, 0.04], k=0.06)  # cheekbones
            Q.line([o + V(x * 0.1, -0.44, 0.45), o + V(x * 0.2, -0.43, 0.43), o + V(x * 0.3, -0.28, 0.4)], [0.035, 0.045, 0.03], k=0.07)  # a heavy brow
            Q.ell(o + V(x * 0.185, -0.53, 0.31), (0.115, 0.1, 0.085), k=0.1, cut=True)  # a shallow pit round each eye
            Q.ell(o + V(x * 0.045, -0.55, 0.03), (0.018, 0.05, 0.04), k=0.02, cut=True)
            Q.ell(o + V(x * 0.3, -0.06, 0.05), (0.09, 0.14, 0.12), k=0.06, cut=True)  # hollow temples
            for k in range(3):
                Q.line([o + V(x * 0.1, 0.05 + k * 0.15, 0.83 - k * 0.05), o + V(x * 0.25, 0.02 + k * 0.16, 0.7 - k * 0.04), o + V(x * 0.34, -0.02 + k * 0.17, 0.46 - k * 0.04)], [0.004, 0.012, 0.004], k=0.02, n=10)  # veins
        Q.ell(o + V(0, -0.2, -0.16), (0.17, 0.26, 0.12), k=0.04, cut=True)  # the roof of its mouth
        Q.cap(o + V(0, 0.05, 0.1), o + V(0, 0.1, -0.1), 0.16, 0.12, k=0.08)
        Q.rough(0.006, 0.09, 4); Q.rough(0.012, 0.3, 5)
        for k in range(15):  # needles
            a = (k - 7) / 7 * 1.25; p = o + V(math.sin(a) * 0.165, -0.2 - math.cos(a) * 0.335, -0.135 + 0.10 * abs(math.sin(a)) ** 2); L = 0.22 * (0.6 + 0.5 * ((k * 7) % 5) / 4)
            Q.cap(p + V(0, 0, 0.04), p + V(-math.sin(a) * 0.02, 0.02, -L), 0.02, 0.003, k=0.012)
    else:
        for x in (1, -1):
            Q.line([o + V(x * 0.24, -0.04, 0.06), o + V(x * 0.235, -0.14, -0.16), o + V(x * 0.14, -0.4, -0.4), o + V(0, -0.5, -0.47)], [0.03, 0.042, 0.032, 0.042], k=0.03, n=20)
            Q.line([o + V(x * 0.22, -0.16, -0.22), o + V(x * 0.1, -0.4, -0.47), o + V(0, -0.47, -0.56)], [0.02, 0.028, 0.035], k=0.05, n=14)
            Q.line([o + V(x * 0.24, -0.04, 0.04), o + V(x * 0.25, -0.02, -0.12), o + V(x * 0.21, -0.2, -0.26)], [0.03, 0.05, 0.02], k=0.05, n=10)
        Q.ell(o + V(0, -0.26, -0.33), (0.14, 0.19, 0.035), k=0.04, rot=(0.7, "X"))
        Q.line([o + V(0, -0.1, -0.16), o + V(0, -0.28, -0.27), o + V(0, -0.38, -0.33)], [0.06, 0.05, 0.015], k=0.03)  # tongue
        Q.rough(0.006, 0.09, 4); Q.rough(0.012, 0.3, 5)
        for k in range(13):
            a = (k - 6) / 6 * 1.15; p = o + V(math.sin(a) * 0.17, -0.17 - math.cos(a) * 0.31, -0.42 + 0.22 * abs(math.sin(a)) ** 1.5); L = 0.17 * (0.6 + 0.5 * ((k * 5) % 4) / 3)
            Q.cap(p, p + V(-math.sin(a) * 0.015, 0.03, L), 0.019, 0.003, k=0.012)
    return Q.mesh()
v, f = head_sdf(False); skull = obj("SkullHi", v, f); v, f = head_sdf(True); jaw = obj("JawHi", v, f)

# ---------------------------------------------------------------- the blade: a long hooked edge of black bone, chipped
def blade(n, seg):
    ax = BTIP - BWR; L = np.linalg.norm(ax); d = ax / L; fw = V(0, -1, 0) - d * (-d[1]); fw /= np.linalg.norm(fw); sd = np.cross(d, fw); vv, ff = [], []
    r = np.random.default_rng(5); chip = r.random(n + 1)
    for i in range(n + 1):
        t = i / n; c = BWR - d * 0.22 + d * (L + 0.22) * t + fw * (0.34 * math.sin(t * math.pi * 0.85) - 0.30 * t ** 3)  # it curves
        w = (0.17 + 0.17 * math.sin(min(1, t * 1.6) * math.pi * 0.62)) * (1 - t ** 3.2) + 0.004; th = 0.075 * (1 - t) ** 0.6 + 0.004
        bite = 0.05 * max(0, chip[i] - 0.72) / 0.28 * (0.1 < t < 0.95); rid = 0.02 * math.sin(i * 1.7) * (1 - t)
        for a, b in ((1.0 - bite / w, 0), (0.35, 0.62), (-0.35, 1.0), (-0.85 - rid, 0.45), (-1.0 - rid * 2, 0), (-0.85 - rid, -0.45), (-0.35, -1.0), (0.35, -0.62)):
            vv.append(c + fw * w * a + sd * th * b)
    for i in range(n):
        for k in range(8):
            ff.append([i * 8 + k, i * 8 + (k + 1) % 8, (i + 1) * 8 + (k + 1) % 8, (i + 1) * 8 + k])
    ff += [list(range(8)), [n * 8 + k for k in reversed(range(8))]]
    return vv, ff
bl = obj("Blade", *blade(46, 8), smooth=False); outward(bl)

# strings of flesh across the corners of its mouth (they stretch when it opens), and dried skin hanging off it in strips
def tubes(items):
    vv, ff, w = [], [], []
    for pts, r, ends in items:
        P = spline(pts, 6)
        for i, c in enumerate(P):
            t = i / 5; d = P[min(i + 1, 5)] - P[max(i - 1, 0)]; d /= np.linalg.norm(d); u = np.cross(d, V(0.3, 0.9, 0.1)); u /= np.linalg.norm(u); q = np.cross(d, u); rr = r * (1 - 0.6 * math.sin(t * math.pi))
            for k in range(4):
                a = k * math.pi / 2; vv.append(c + (u * math.cos(a) + q * math.sin(a)) * rr); w.append({ends[0]: 1 - t, ends[1]: t} if 0 < t < 1 else {ends[int(t)]: 1.0})
        b = len(vv) - 24
        ff += [[b + i * 4 + k, b + i * 4 + (k + 1) % 4, b + i * 4 + 4 + (k + 1) % 4, b + i * 4 + 4 + k] for i in range(5) for k in range(4)] + [[b + 3, b + 2, b + 1, b], [b + 20, b + 21, b + 22, b + 23]]
    return vv, ff, w
o = SKU; cords = []
for x in (1, -1):
    for a, b, r in ((V(0.2, -0.26, -0.02), V(0.2, -0.22, -0.25), 0.026), (V(0.19, -0.33, -0.06), V(0.18, -0.3, -0.3), 0.018), (V(0.16, -0.4, -0.1), V(0.14, -0.38, -0.36), 0.012)):
        A, B = o + V(a[0] * x, a[1], a[2]), o + V(b[0] * x, b[1], b[2]); cords.append(([A, (A + B) / 2 + V(0.012 * x, 0.02, 0), B], r, ("Head", "Jaw")))
vv, ff, cw = tubes(cords); cord = obj("Cord", vv, ff)
tv, tf, tw = [], [], []
def tatter(p, L, w, bone, out):
    ph = rng.uniform(0, 6); side = np.cross(out, V(0, 0, 1)); side /= max(np.linalg.norm(side), 1e-3); a0 = len(tv)
    for i in range(4):
        t = i / 3; c = p + V(0, 0, -L * t) + out * 0.05 * math.sin(t * 3) + side * 0.05 * math.sin(ph + t * 4); ww = w * (1 - 0.85 * t ** 1.4) * (1 + 0.4 * math.sin(ph * 3 + t * 8))
        for q, sg in ((0.012, 1), (-0.0, 1)):
            for e in (-1, 1): tv.append(c + side * e * ww / 2 + out * q); tw.append({bone: 1.0})
    for i in range(3):
        b = a0 + i * 4; tf.extend([[b, b + 1, b + 5, b + 4], [b + 3, b + 2, b + 6, b + 7]])
for k in range(13):
    i = rng.integers(0, 8); x = 1 if k % 2 else -1; z = 5.2 - i * 0.165; a = rng.uniform(0.5, 2.6); tatter(V(x * 0.56 * math.sin(a), -0.05 - 0.4 * math.cos(a), z - 0.15), rng.uniform(0.2, 0.55), rng.uniform(0.05, 0.14), "Chest" if z > 4.6 else "Spine", V(x * math.sin(a), -math.cos(a), 0))
for p, L, w, b in ((BEL + V(0, 0.1, -0.1), 0.5, 0.12, "ForeR"), (BEL + V(-0.1, -0.05, -0.2), 0.62, 0.1, "ForeR"), ((SH["R"] + BEL) / 2 + V(0, 0.08, 0), 0.45, 0.12, "UpperR"), (EL + V(0, 0.08, -0.05), 0.5, 0.09, "ForeL"), ((SH["L"] + EL) / 2 + V(0, 0.07, 0), 0.55, 0.1, "UpperL"), (PEL + V(0.2, -0.2, -0.1), 0.6, 0.14, "Hips"), (PEL + V(-0.15, -0.22, -0.1), 0.75, 0.16, "Hips"), (PEL + V(0.1, 0.25, 0.0), 0.7, 0.18, "Hips"), (PEL + V(-0.25, 0.2, 0.0), 0.55, 0.14, "Hips")):
    tatter(p, L, w, b, V(0, 1 if p[1] > 0 else -1, 0))
tat = obj("Tatter", tv, tf)

# ---------------------------------------------------------------- light copies for the game
def low(src, n, name):
    o = src.copy(); o.data = src.data.copy(); o.name = name; bpy.context.collection.objects.link(o); decimate(o, n); outward(o); return o
for x in (hi, skull, jaw):
    outward(x)
lo = {"Body": low(hi, 10600, "Body"), "Skull": low(skull, 4400, "Skull"), "Jaw": low(jaw, 2100, "JawLo"), "Blade": low(bl, 900, "BladeLo")}
for n, src in (("Cord", cord), ("Tatter", tat)):
    o2 = src.copy(); o2.data = src.data.copy(); bpy.context.collection.objects.link(o2); lo[n] = o2
R = {"Body": (0, 0, 0.66, 1), "Skull": (0.66, 0.5, 0.34, 0.5), "Jaw": (0.66, 0.22, 0.34, 0.28), "Blade": (0.66, 0, 0.22, 0.22), "Cord": (0.88, 0, 0.12, 0.08), "Tatter": (0.88, 0.08, 0.12, 0.14)}
for n, o2 in lo.items():
    solo(o2); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.006); bpy.ops.object.mode_set(mode="OBJECT")
    ul = o2.data.uv_layers.active; ul.name = "UV"; x, y, w, hh = R[n]
    for q in ul.data:
        q.uv = (x + 0.004 + q.uv[0] * (w - 0.008), y + 0.004 + q.uv[1] * (hh - 0.008))
print({n: tris(o2) for n, o2 in lo.items()})

# ---------------------------------------------------------------- weights
arms = {"L": ["ClavL", "UpperL", "ForeL", "HandL", "Ta", "Tb"] + [f"F{k}{j}" for k in range(4) for j in "ab"], "R": ["ClavR", "UpperR", "ForeR"]}
def pick(i, p):
    s = "L" if p[0] > 0 else "R"
    if p[2] < 3.0 and abs(p[0]) < 0.82:
        return ["Thigh" + s, "Shin" + s, "Foot" + s] if p[2] < 2.75 else ["Hips", "Thigh" + s]
    if s == "L" and p[0] > 0.72 and p[2] < 5.4:
        return ["HandL", "Ta", "Tb"] + [f"F{k}{j}" for k in range(4) for j in "ab"] + ["ForeL"] if p[2] < 2.72 else ["ClavL", "UpperL", "ForeL", "HandL"]
    if s == "R" and p[0] < -0.72:
        return ["ClavR", "UpperR", "ForeR"] if p[2] > 3.1 else {"ForeR": 1.0}
    if p[2] > 5.3 and abs(p[0]) < 0.3:
        return ["Chest", "Neck"]
    if p[2] < 3.6:
        return ["Hips", "Spine"] + (["Thigh" + s] if p[2] < 3.3 else [])
    return ["Spine", "Chest", "Hips"] if abs(p[0]) < 0.6 or p[2] < 4.9 else ["Chest", "Clav" + s]
weigh(lo["Body"], sk, pick, 3.5)
weigh(lo["Skull"], sk, lambda i, p: {"Head": 1.0}); weigh(lo["Jaw"], sk, lambda i, p: {"Jaw": 1.0})
weigh(lo["Blade"], sk, lambda i, p: {"Blade": 1.0}); weigh(lo["Cord"], sk, lambda i, p: cw[i]); weigh(lo["Tatter"], sk, lambda i, p: tw[i])
arm = rig("DemonRig", sk, bones)

# ---------------------------------------------------------------- materials on the sculpt, baked down
def flesh(name, kind):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; N = nt.nodes.new; Lk = nt.links.new
    co = N("ShaderNodeTexCoord"); mp = N("ShaderNodeMapping"); Lk(co.outputs["Object"], mp.inputs[0]); mp.inputs["Scale"].default_value = (1, 1, 0.35) if kind != "skull" else (1, 1, 0.6)
    n1, n2, vo = N("ShaderNodeTexNoise"), N("ShaderNodeTexNoise"), N("ShaderNodeTexVoronoi")
    n1.inputs["Scale"].default_value = 7; n1.inputs["Detail"].default_value = 8; n2.inputs["Scale"].default_value = 34; n2.inputs["Detail"].default_value = 6; vo.feature = "DISTANCE_TO_EDGE"; vo.inputs["Scale"].default_value = 11 if kind == "body" else 5
    for n in (n1, n2, vo): Lk(mp.outputs[0], n.inputs["Vector"])
    ao = N("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 0.35; ao.samples = 8
    ramp = N("ShaderNodeValToRGB"); cr = ramp.color_ramp; hi_c = {"body": (0.060, 0.056, 0.058, 1), "skull": (0.075, 0.070, 0.072, 1), "blade": (0.10, 0.098, 0.105, 1)}[kind]
    cr.elements[0].position = 0.32; cr.elements[0].color = (0.006, 0.005, 0.006, 1); cr.elements[1].position = 0.75; cr.elements[1].color = hi_c; Lk(n1.outputs["Fac"], ramp.inputs[0])
    mul = N("ShaderNodeMix"); mul.data_type = "RGBA"; mul.blend_type = "MULTIPLY"; mul.inputs[0].default_value = 1.0; Lk(ramp.outputs[0], mul.inputs[6]); Lk(ao.outputs["Color"], mul.inputs[7]); Lk(mul.outputs[2], b.inputs["Base Color"])
    crk = N("ShaderNodeMapRange"); crk.inputs[1].default_value = 0.0; crk.inputs[2].default_value = 0.045; Lk(vo.outputs["Distance"], crk.inputs[0])  # dried, cracked
    add = N("ShaderNodeMath"); add.operation = "MULTIPLY_ADD"; Lk(n2.outputs["Fac"], add.inputs[0]); add.inputs[1].default_value = 0.8; Lk(crk.outputs[0], add.inputs[2])
    bp = N("ShaderNodeBump"); bp.inputs["Strength"].default_value = {"body": 0.5, "skull": 0.16, "blade": 0.35}[kind]; bp.inputs["Distance"].default_value = 0.03; Lk(add.outputs[0], bp.inputs["Height"]); Lk(bp.outputs[0], b.inputs["Normal"])
    rr = N("ShaderNodeMapRange"); rr.inputs[3].default_value = {"body": 0.42, "skull": 0.3, "blade": 0.22}[kind]; rr.inputs[4].default_value = {"body": 0.8, "skull": 0.6, "blade": 0.55}[kind]; Lk(n2.outputs["Fac"], rr.inputs[0]); Lk(rr.outputs[0], b.inputs["Roughness"])
    return m
hi.data.materials.append(flesh("hBody", "body")); skull.data.materials.append(flesh("hSkull", "skull")); jaw.data.materials.append(flesh("hJaw", "skull")); bl.data.materials.append(flesh("hBlade", "blade")); cord.data.materials.append(flesh("hCord", "body")); tat.data.materials.append(flesh("hTat", "body"))
mat = bpy.data.materials.new("DemonSkin"); mat.use_nodes = True; nt = mat.node_tree; target = nt.nodes.new("ShaderNodeTexImage")
for o2 in lo.values():
    o2.data.materials.clear(); o2.data.materials.append(mat)
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 4 if DRAFT else 16
imgs = {}
for kind, cs in (("DIFFUSE", "sRGB"), ("NORMAL", "Non-Color"), ("ROUGHNESS", "Non-Color")):
    im = bpy.data.images.new("Demon" + {"DIFFUSE": "Color", "NORMAL": "Normal", "ROUGHNESS": "Rough"}[kind], SZ, SZ); im.colorspace_settings.name = cs; imgs[kind] = im
    target.image = im; nt.nodes.active = target
    for i, (src, n) in enumerate(((hi, "Body"), (skull, "Skull"), (jaw, "Jaw"), (bl, "Blade"), (cord, "Cord"), (tat, "Tatter"))):
        solo(lo[n]); src.select_set(True); kw = dict(pass_filter={"COLOR"}) if kind == "DIFFUSE" else {}
        bpy.ops.object.bake(type=kind, use_selected_to_active=True, cage_extrusion=0.03, max_ray_distance=0.08, margin=6, use_clear=i == 0, **kw)
    im.filepath_raw = f"{OUT}/textures/{im.name}.png"; im.file_format = "PNG"; im.save()
b = nt.nodes["Principled BSDF"]
def tx(k): t = nt.nodes.new("ShaderNodeTexImage"); t.image = imgs[k]; return t.outputs[0]
nt.links.new(tx("DIFFUSE"), b.inputs["Base Color"]); nt.links.new(tx("ROUGHNESS"), b.inputs["Roughness"]); nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tx("NORMAL"), nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"]); nt.nodes.remove(target)
for x in (hi, skull, jaw, bl, cord, tat):
    bpy.data.objects.remove(x)
solo(lo["Body"]); [o2.select_set(True) for o2 in lo.values()]; bpy.ops.object.join(); whole = lo["Body"]; whole.name = whole.data.name = "DemonBody"
m = whole.modifiers.new("Armature", "ARMATURE"); m.object = arm; whole.parent = arm
T = tris(whole); print("TRIS", T); assert T <= 20000, T
em = bpy.data.materials.new("eye"); em.use_nodes = True; e = em.node_tree.nodes["Principled BSDF"]; e.inputs["Emission Color"].default_value = (1, 1, 1, 1); e.inputs["Emission Strength"].default_value = 7
def eyes(at):
    for q in [q for q in bpy.data.objects if q.name.startswith("eye")]: bpy.data.objects.remove(q)
    for p in at:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.035, location=p); bpy.context.object.name = "eye"; bpy.context.object.data.materials.append(em)
if __name__ == "__main__":
    eyes(EYES); B = ((4, -6, 8, 2600), (-5, -3, 5, 900), (0, 6, 7, 1600)) 
    for n, ey, at, l in (("front", (-1.5, -12, 4.2), (0, 0, 3.2), 52), ("side", (11.5, -4.5, 4.4), (0, 0, 3.2), 52), ("face", (-1.2, -3.0, 5.9), (0, -0.5, 5.75), 60)):
        shot(whole, f"{OUT}/renders/demon_{n}.jpg", ey, at, lens=l, samples=14 if DRAFT else 48, lights=B, world=0.35)
