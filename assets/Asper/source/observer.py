"""THE OBSERVERS: `python3 observer.py [draft]`. Three studs of something folded out of a person, behind a mask broken off
the same stone as the five faces (it IS the same carving: DeepCatacombs/source/sculpt.py `face`, cracked and snapped)."""
from common import *
sys.path.insert(0, os.path.join(OUT2, "..", "DeepCatacombs", "source"))
import sculpt as stone
DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True); rng = np.random.default_rng(21)

PEL, SPI, CHE, NEC, HEA = V(0, 0.2, 1.36), V(0, 0.3, 1.68), V(0, 0.18, 2.04), V(0, -0.06, 2.3), V(0, -0.26, 2.42)
bones = {"Root": (None, (0, 0, 0), (0, 0, 0.5)), "Hips": ("Root", PEL, SPI), "Spine": ("Hips", SPI, CHE), "Chest": ("Spine", CHE, NEC), "Neck": ("Chest", NEC, HEA), "Head": ("Neck", HEA, HEA + V(0, -0.1, 0.5))}
SH, EL, WR, HND, HIP, KNE, ANK, TOE, FING = {}, {}, {}, {}, {}, {}, {}, {}, {}
for s, x in (("L", 1), ("R", -1)):
    SH[s], EL[s], WR[s] = V(x * 0.36, 0.0, 2.2), V(x * 0.5, 0.2, 1.36), V(x * 0.48, -0.12, 0.66); HND[s] = WR[s] + V(0, -0.06, -0.16)
    bones["Upper" + s] = ("Chest", SH[s], EL[s]); bones["Fore" + s] = ("Upper" + s, EL[s], WR[s]); bones["Hand" + s] = ("Fore" + s, WR[s], HND[s])
    for k in range(3):
        u = k - 1; a = HND[s] + V(u * 0.015 * x, u * 0.05, 0.02); m = a + V(0.015 * x, u * 0.04 - 0.02, -0.19); e = m + V(-0.01 * x, 0.0, -0.2)
        bones[f"F{k}a{s}"] = ("Hand" + s, a, m); bones[f"F{k}b{s}"] = (f"F{k}a{s}", m, e); FING[k, s] = (a, m, e)
    HIP[s], KNE[s], ANK[s], TOE[s] = V(x * 0.15, 0.18, 1.3), V(x * 0.24, -0.16, 0.72), V(x * 0.2, 0.14, 0.13), V(x * 0.25, -0.2, 0.04)
    bones["Thigh" + s] = ("Hips", HIP[s], KNE[s]); bones["Shin" + s] = ("Thigh" + s, KNE[s], ANK[s]); bones["Foot" + s] = ("Shin" + s, ANK[s], TOE[s])
sk = Skeleton(bones); MC = HEA + V(0, -0.2, 0.2)  # the mask's middle

S = Sculpt((-0.75, -0.75, -0.05), (0.75, 0.62, 2.95), 0.016 if DRAFT else 0.0105)
for z, y in zip(np.linspace(0, 1, 11), spline([PEL + V(0, 0.08, 0), SPI + V(0, 0.09, 0), CHE + V(0, 0.12, 0), NEC + V(0, 0.08, 0)], 11)): S.ell(y, (0.05, 0.055, 0.04), k=0.03); S.cap(y, y + V(0, 0.09, 0.0), 0.024, 0.008, k=0.02)
S.line([PEL, SPI, CHE, NEC], [0.1, 0.065, 0.12, 0.06], k=0.05); S.ell(CHE + V(0, -0.02, 0.02), (0.22, 0.17, 0.27), k=0.05, rot=(0.5, "X")); S.ell(SPI + V(0, -0.06, -0.06), (0.13, 0.1, 0.2), k=0.07)
for i in range(6):
    c = CHE + V(0, 0.1 - 0.02 * i, 0.2 - i * 0.075); w = [0.15, 0.2, 0.23, 0.235, 0.21, 0.16][i]
    for x in (1, -1): S.line([c + V(x * 0.03, 0.03, 0), c + V(x * w, -0.05, -0.02), c + V(x * w * 0.85, -0.2, -0.07), c + V(x * 0.04, -0.27, -0.09)], [0.02, 0.018, 0.016, 0.014], k=0.022, n=14)
S.line([NEC, HEA + V(0, 0, 0.05)], [0.05, 0.06], k=0.04, n=8); S.ell(HEA + V(0, -0.02, 0.2), (0.21, 0.2, 0.26), k=0.04)
for s, x in (("L", 1), ("R", -1)):
    H, K, A = SH[s], EL[s], WR[s]; S.line([NEC + V(x * 0.05, 0.02, -0.02), H], [0.03, 0.036], k=0.04, n=8); S.ell(H, (0.05,) * 3, k=0.03); S.line([H, (H + K) / 2, K], [0.036, 0.024, 0.03], k=0.03); S.ell(K, (0.038, 0.044, 0.046), k=0.02); S.cap(K, K + V(0, 0.06, 0.01), 0.022, 0.008, k=0.015); S.line([K, (K + A) / 2, A], [0.032, 0.023, 0.026], k=0.02); S.ell((A + HND[s]) / 2, (0.026, 0.062, 0.085), k=0.025)
    for k in range(3): a, m, e = FING[k, s]; S.cap(a, m, 0.018, 0.014, k=0.01); S.ell(m, (0.02,) * 3, k=0.008); S.cap(m, e, 0.014, 0.004, k=0.008)
    H, K, A, T = HIP[s], KNE[s], ANK[s], TOE[s]; S.ell(H, (0.07, 0.07, 0.08), k=0.05); S.line([H, (H + K) / 2, K], [0.05, 0.034, 0.04], k=0.04); S.ell(K + V(0, -0.01, 0), (0.048, 0.052, 0.055), k=0.025); S.line([K, (K + A) / 2, A], [0.036, 0.024, 0.028], k=0.03); S.cap(A, A + V(0, 0.05, -0.08), 0.03, 0.026, k=0.025)
    for j in range(3): u = j - 1; S.line([A + V(0, -0.01, -0.03), A + V(u * 0.05, -0.17, -0.08), T + V(u * 0.075, -0.06, -0.01)], [0.028, 0.02, 0.01], k=0.018, n=8)
thin = lambda p: np.where((p[:, 2] < 0.6), 0.15, 1.0); S.rough(0.007, 0.08, 1, thin); S.rough(0.005, 0.035, 2, thin)
hi = obj("BodyHi", *S.mesh()); outward(hi); p = np.array([v.co for v in hi.data.vertices])
c = np.array([0.155, 0.132, 0.108])[None] * (0.55 + 0.7 * noise(p, 0.2, 3) + 0.3 * noise(p, 0.04, 4))[:, None]; c *= np.where((p[:, 2] > 2.3) & (p[:, 1] < -0.1), 0.02, 1)[:, None]; paint(hi, c)  # (behind the mask: nothing)

# the mask: one of the five faces, small, cracked through, its edge snapped off, the stone gone round the eyes
P_ = dict(stone.FACES[2], sad=0.12, open=0.22, age=1.0); rf = stone.face(P_); hh = rf["h"]; ny, nx = hh.shape; every = max(1, ny // (190 if DRAFT else 420)); hh = hh[::every, ::every]; ny, nx = hh.shape
vv, uu = np.mgrid[1:-1:ny * 1j, -1:1:nx * 1j]; uu = uu * 3.5 / 2.55; vv = vv * 4.2 / 3.05  # the same coordinates face() uses (top row = up)
if hh[:ny // 6].mean() > 9: hh = hh[::-1]
pts = np.stack([uu, vv, 0 * uu], -1).reshape(-1, 3)
sites = rng.uniform([-1.1, -1.2], [1.1, 1.2], (15, 2)); q = pts[:, :2] + 0.07 * np.stack([noise(pts, 0.35, 5), noise(pts, 0.35, 6)], 1); dd = np.sort(np.linalg.norm(q[:, None] - sites[None], axis=2), axis=1); own = np.argmin(np.linalg.norm(q[:, None] - sites[None], axis=2), axis=1)
crack = np.exp(-((dd[:, 1] - dd[:, 0]) / 0.022) ** 2); slip = rng.uniform(-0.09, 0.09, 15)[own]; tilt = rng.normal(0, 0.05, (15, 2)); lean = np.sum((pts[:, :2] - sites[own]) * tilt[own], 1)  # every piece has shifted a little
r2 = (pts[:, 0] / 0.84) ** 2 + (pts[:, 1] / 0.97) ** 2; edge = 1 - 0.2 * noise(pts, 0.25, 8) - 0.09 * noise(pts, 0.08, 9)
gone = (r2 > edge) | (np.hypot(pts[:, 0] + 0.7, pts[:, 1] + 0.62) < 0.3 + 0.1 * noise(pts, 0.12, 10)) | (np.hypot(pts[:, 0] - 0.5, pts[:, 1] - 0.88) < 0.2 + 0.1 * noise(pts, 0.1, 12))
ex, ey = 0.335 * P_["wide"] / 0.8, 0.17
eyeL = np.hypot((pts[:, 0] - ex) / 1.15, pts[:, 1] - ey) < 0.13 + 0.09 * noise(pts, 0.09, 13); eyeR = np.hypot((pts[:, 0] + ex) / 1.5, (pts[:, 1] - ey + 0.03) / 0.7) < 0.105 + 0.05 * noise(pts, 0.07, 14); gone |= eyeL | eyeR
W, Hh = 0.36, 0.47; y = -0.15 * hh.reshape(-1) - 0.03 * slip * 3 - 0.04 * lean + 0.05 * crack + 0.16 * (pts[:, 0] ** 2) - 0.02
co = np.stack([-pts[:, 0] * W, y, pts[:, 1] * Hh], 1) + MC; keep = ~gone; idx = np.arange(ny * nx).reshape(ny, nx); f = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], -1).reshape(-1, 4); f = f[keep[f].all(1)]
used = np.unique(f); re = -np.ones(ny * nx, int); re[used] = np.arange(len(used)); mask = obj("MaskHi", co[used], re[f])
bm_n = np.array([p_.normal for p_ in mask.data.polygons])[:, 1].mean()
if bm_n > 0: mask.data.flip_normals()
solid = mask.modifiers.new("t", "SOLIDIFY"); solid.thickness = 0.055; solid.offset = -1; solo(mask); bpy.ops.object.modifier_apply(modifier="t"); outward(mask)
p = np.array([v.co for v in mask.data.vertices]); n0 = len(used); k = np.concatenate([crack[used], crack[used]])[:len(p)]; back = np.arange(len(p)) >= n0
tone = 0.6 + 0.6 * noise(p, 0.16, 15) + 0.35 * noise(p, 0.03, 16); c = np.array([0.40, 0.345, 0.265])[None] * tone[:, None] * (1 - 0.8 * k)[:, None]; rel = np.concatenate([pts[used], pts[used]])[:len(p)]
damp = 1 - 0.6 * np.exp(-((np.minimum(np.hypot(rel[:, 0] - ex, rel[:, 1] - ey), np.hypot(rel[:, 0] + ex, rel[:, 1] - ey)) - 0.12) / 0.1) ** 2) * sm(0.35, 0.0, rel[:, 1] - ey + 0.1); c *= (damp * np.where(back, 0.12, 1))[:, None]; paint(mask, c)
import bmesh
bm = bmesh.new()
for x in (ex, -ex): bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=8, radius=0.034, matrix=Matrix.Translation(Vector(MC + V(-x * W, -0.035, ey * Hh))))
me = bpy.data.meshes.new("Wet"); bm.to_mesh(me); bm.free(); wet = bpy.data.objects.new("Wet", me); bpy.context.collection.objects.link(wet); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); outward(wet); wetLo = wet.copy(); wetLo.data = wet.data.copy(); bpy.context.collection.objects.link(wetLo); paint(wet, np.full((len(me.vertices), 3), 0.03))
hi.data.materials.append(skin("oBody", 0.5, 60, (0.6, 0.95))); mask.data.materials.append(skin("oMask", 0.55, 70, (0.72, 1.0))); wet.data.materials.append(skin("oWet", 0, 10, (0.05, 0.08), False))
parts = {"Body": (hi, low(hi, 5600, "Body")), "Mask": (mask, low(mask, 3600, "Mask")), "Wet": (wet, wetLo)}; print({n: tris(x[1]) for n, x in parts.items()})
def pick(i, p):
    s = "L" if p[0] > 0 else "R"; ax = abs(p[0])
    if p[2] > 2.26 and p[1] < 0.0 and ax < 0.3: return ["Neck", "Head"] if p[2] < 2.42 else {"Head": 1.0}
    if ax > 0.3 and p[2] < 2.2 and not (p[2] < 1.0 and ax < 0.36): return ["Upper" + s, "Fore" + s] if p[2] > 0.75 else ["Fore" + s, "Hand" + s] + [f"F{k}{j}{s}" for k in range(3) for j in "ab"]
    if p[2] < 1.28: return ["Thigh" + s, "Shin" + s, "Foot" + s]
    return ["Hips", "Spine", "Chest"] + (["Thigh" + s] if p[2] < 1.4 else []) if ax < 0.27 or p[2] < 2.0 else ["Chest", "Upper" + s]
weigh(parts["Body"][1], sk, pick, 3.5); weigh(parts["Mask"][1], sk, lambda i, p: {"Head": 1.0}); weigh(wetLo, sk, lambda i, p: {"Head": 1.0}); arm = rig("ObserverRig", sk, bones)
whole = atlas(parts, {"Body": (0, 0, 0.5, 1), "Mask": (0.5, 0.15, 0.5, 0.85), "Wet": (0.5, 0, 0.1, 0.1)}, "Observer", 1024, DRAFT)
m = whole.modifiers.new("Armature", "ARMATURE"); m.object = arm; whole.parent = arm; print("TRIS", tris(whole))
if __name__ == "__main__":
    import cv2; B = ((4, -6, 8, 1500), (-5, -3, 5, 500), (0, 6, 7, 1000)); n = 10 if DRAFT else 32
    for i, (e, a, l, r, li) in enumerate((((-1.2, -7, 2.4), (0, 0, 1.5), 58, (420, 640), B), ((5.4, -4, 2.4), (0, 0, 1.5), 58, (420, 640), B), ((-0.25, -2.6, 2.75), (0, -0.4, 2.6), 75, (640, 640), ((0.5, -2.4, 3.1, 32),)))): shot(whole, f"/tmp/o{i}.jpg", e, a, lens=l, res=r, samples=n, lights=li, world=0.35 if i < 2 else 0.01)
    cv2.imwrite("/tmp/observer.jpg", np.hstack([cv2.imread(f"/tmp/o{i}.jpg") for i in range(3)]))
