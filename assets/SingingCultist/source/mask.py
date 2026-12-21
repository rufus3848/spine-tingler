"""The mask: a long face of old glazed clay. The jaw is a second piece, tied on, that drops when it sings."""
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
h = 0.012 if DRAFT else 0.0085
S = Sculpt((-0.72, -0.85, -1.15), (0.72, 0.45, 1.12), h)  # (round its own middle; HEAD is added at the end)
g = np.stack(np.meshgrid(*[S.lo[i] + np.arange(S.n[i]) * S.h for i in range(3)], indexing="ij"), -1).astype(np.float32); X, Y, Z = g[..., 0], g[..., 1], g[..., 2]
# --- the outline: a long narrow shield, widest at the brow, dragged down to a weak chin. Slightly crooked
bend = 0.035 * np.sin(Z * 1.7 + 0.4); xx = X - bend
half = np.interp(Z, [-1.0, -.8, -.5, -.15, .25, .55, .8, .98], [.15, .245, .325, .39, .435, .425, .345, .17]).astype(np.float32)
deep = np.interp(Z, [-1.0, -.8, -.4, 0, .4, .8, 1.0], [.38, .45, .50, .51, .50, .42, .26]).astype(np.float32)  # how far it stands out in front
r = np.sqrt((xx / half) ** 2 + ((Y - 0.12) / deep) ** 2); body = (r - 1) * np.minimum(half, deep) * 0.8
body = np.maximum(body, np.abs(Z + 0.01) - 0.96 + 0.25 * (xx / 0.5) ** 2)  # rounded top and bottom
S.d[:] = body
Lr = lambda pts, rs, **k: S.line(pts, rs, **k)
def mir(fn):
    for s in (1, -1): fn(s)
front = lambda x, z: float(0.12 - np.interp(z, [-1.0, -.8, -.4, 0, .4, .8, 1.0], [.38, .45, .50, .51, .50, .42, .26]) * math.sqrt(max(0, 1 - ((x - 0.035 * math.sin(z * 1.7 + .4)) / np.interp(z, [-1.0, -.8, -.5, -.15, .25, .55, .8, .98], [.15, .245, .325, .39, .435, .425, .345, .17])) ** 2)))
on = lambda x, z, out=0.0: V(x, front(x, z) - out, z)
def features(s):
    a = 1.0 if s > 0 else 0.0  # (its left is a little lower and wider than its right)
    ez = 0.17 - 0.035 * a; ex = s * (0.205 + 0.012 * a)
    # brow: one long sorrowful fold, highest in the middle, dragged down past the outer corner of the eye
    Lr([on(s * 0.05, 0.43, -0.03), on(s * 0.20, 0.42 - 0.02 * a, -0.02), on(s * 0.33, 0.25 - 0.03 * a, -0.015), on(s * 0.385, 0.03, -0.02)], [0.030, 0.040, 0.034, 0.014], k=0.11)
    # hollow cheeks, the bone above them
    S.ell(on(s * 0.29, -0.27, 0.06), (0.10, 0.062, 0.24), k=0.13, cut=True)
    Lr([on(s * 0.38, 0.0, -0.045), on(s * 0.29, -0.05, -0.025), on(s * 0.18, -0.02, -0.04)], [0.04, 0.045, 0.03], k=0.09)
    # the socket: a wide shallow bowl, then the hole, long and drooping outward
    S.ell(on(ex, ez, 0.03), (0.125, 0.085, 0.092), k=0.07, rot=(s * 0.45, "Y"), cut=True)
    # the pouch under it, two folds
    for j, (dz, w) in enumerate(((-0.155, 0.018), (-0.205, 0.013))):
        Lr([on(ex - s * 0.12, ez + dz + 0.05, -0.008), on(ex, ez + dz, -0.012), on(ex + s * 0.13, ez + dz - 0.005, -0.008)], [0.004, w, 0.004], k=0.03)
mir(features)
# nose: a long thin ridge, broken once, with two slits instead of nostrils
Lr([on(0.0, 0.40, -0.03), on(0.010, 0.16, 0.012), on(-0.008, 0.0, 0.040), on(0.004, -0.115, 0.055)], [0.018, 0.024, 0.026, 0.034], k=0.06)
for s in (1, -1): S.ell(on(s * 0.036, -0.128, 0.025), (0.028, 0.04, 0.026), k=0.03)
for s in (1, -1): S.ell(on(s * 0.024, -0.158, 0.06), (0.008, 0.05, 0.024), k=0.015, rot=(s * 0.35, "Y"), cut=True)
# the mouth: a tall oval pulled far too long, its lip rolled outward like a horn, folds stretched away from it all round
MC = (0.012, -0.50); MW, MH = 0.150, 0.270
ov = lambda t, k, out=0.0, dz=0.0: on(MC[0] + math.sin(t) * MW * k * (1 + 0.10 * math.sin(t + .6)), MC[1] + math.cos(t) * MH * k + dz, out)
S.ell(on(MC[0], MC[1], -0.01), (0.27, 0.10, 0.37), k=0.14)  # the whole lower face pushes forward round it
Lr([ov(t, 1.13, 0.045) for t in np.linspace(0, TAU, 25)], [0.043] * 5, k=0.05, n=60)
Lr([ov(t, 1.42, 0.012) for t in np.linspace(0, TAU, 25)], [0.018] * 5, k=0.045, n=60)
R = np.random.default_rng(4)
for t in np.linspace(0, TAU, 22, endpoint=False):  # pleats
    t += R.uniform(-.07, .07); k2 = R.uniform(1.62, 2.0); d = R.uniform(0.012, 0.018)
    Lr([ov(t, 1.24, 0.05), ov(t + .03, 1.45, 0.045), ov(t + R.uniform(-.06, .06), k2, 0.012)], [d, d * 0.8, 0.004], k=0.018, n=10, cut=True)
# three lines cut in the brow: a stave
for j, z in enumerate((0.585, 0.655, 0.725)):
    Lr([on(-0.25 + 0.03 * j, z - 0.012, 0.004), on(-0.12, z + 0.002, 0.004), on(0.0, z + 0.012, 0.004), on(0.10, z + 0.002, 0.004), on(0.22 - 0.04 * j, z - 0.02, 0.004)], [0.009, 0.014, 0.008], k=0.012, cut=True)
# dents and knife marks: made by hand, a long time ago
S.rough(0.010, 0.25, 3); S.rough(0.003, 0.05, 5)
# hollow it out from behind, then go right through at the eyes and the mouth
inner = (np.sqrt((xx / (half - 0.13)) ** 2 + ((Y - 0.17) / np.maximum(deep - 0.125, .1)) ** 2) - 1) * np.minimum(half, deep) * 0.8
S.d = np.maximum(S.d, -np.maximum(inner, np.abs(Z) - 0.90)); S.d = np.maximum(S.d, Y - 0.10 - 0.05 * np.sin(Z * 3))
for s in (1, -1):
    a = 1.0 if s > 0 else 0.0; ex, ez = s * (0.205 + 0.012 * a), 0.17 - 0.035 * a
    S.ell(on(ex, ez, -0.1), (0.082 + 0.008 * a, 0.3, 0.040), k=0.02, rot=(s * 0.52, "Y"), cut=True); S.ell(on(ex + s * 0.052, ez - 0.042, -0.1), (0.032, 0.3, 0.042), k=0.03, cut=True)
S.cap(V(MC[0], -0.9, MC[1]), V(MC[0], 0.2, MC[1]), 0.001, 0.001, k=0.001) if False else None
q = np.sqrt(((X - MC[0]) / MW) ** 2 + ((Z - MC[1]) / MH) ** 2); hole = (1 - q) * MW * 0.8
S.d = np.where(Y < 0.05, np.maximum(S.d, hole + 0.010 * np.sin(np.arctan2(X, Z + .5) * 5)), S.d)
# a real crack: in at the hairline, through its left eye, out over the cheekbone; and a chip gone from the edge
def crack(pts, w):
    P = spline(pts, 26); r_ = np.random.default_rng(8); P[1:-1, 0] += r_.normal(0, 0.008, len(P) - 2); P[1:-1, 2] += r_.normal(0, 0.006, len(P) - 2)
    for a, b in zip(P, P[1:]): S.cap(on(a[0], a[2], 0.05), on(b[0], b[2], 0.05), w, w, k=0.006, cut=True); S.cap(on(a[0], a[2], 0.0), on(b[0], b[2], 0.0), w, w, k=0.006, cut=True)
crack([V(0.13, 0, 0.95), V(0.20, 0, 0.74), V(0.17, 0, 0.55), V(0.24, 0, 0.36), V(0.25, 0, 0.26)], 0.0095)
crack([V(0.29, 0, 0.05), V(0.27, 0, -0.08), V(0.33, 0, -0.2), V(0.31, 0, -0.30)], 0.008); crack([V(0.20, 0, 0.74), V(0.30, 0, 0.66), V(0.42, 0, 0.62)], 0.006)
S.ell(V(-0.43, -0.12, 0.70), (0.10, 0.16, 0.10), k=0.012, cut=True); S.ell(V(-0.36, -0.1, 0.80), (0.06, 0.2, 0.05), k=0.012, cut=True)
# --- the jaw comes away along a line from the corners of the mouth up to the ears
line = -0.50 + 0.52 * np.clip((np.abs(X - MC[0]) - 0.10) / 0.36, 0, 1.3) ** 1.25 + 0.008 * np.sin(X * 31) + 0.006 * np.sin(X * 67 + 1)
whole = S.d.copy(); gap = 0.010
up_d = np.maximum(whole, (line - Z) * 0.75 + gap); jaw_d = np.maximum(whole, (Z - line) * 0.75 + gap)
jaw_d = np.maximum(jaw_d, (np.abs(X) - half * 0.955) * 0.7)  # (it sits just inside the face)
S.d = up_d.astype(np.float32)
STAPLES = [(0.187, 0.66, 0.5), (0.195, 0.47, -0.4), (0.300, -0.145, 0.15)]
for x, z, a in STAPLES:  # iron staples, the way broken pots were mended
    d = V(math.cos(a), 0, math.sin(a)) * 0.062; A, B = on(x - d[0], z - d[2], 0.012), on(x + d[0], z + d[2], 0.012)
    S.cap(A, B, 0.0105, k=0.004); S.cap(A, A + V(0, 0.05, 0), 0.011, k=0.004); S.cap(B, B + V(0, 0.05, 0), 0.011, k=0.004)
def finish(name, target):
    v, f = S.mesh(); hi = obj(name + "Hi", v + HEAD, f)
    # keep only the big pieces
    solo(hi); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.separate(type="LOOSE"); bpy.ops.object.mode_set(mode="OBJECT"); ps = [o for o in bpy.context.selected_objects]; big = max(ps, key=lambda o: len(o.data.vertices))
    for o in ps:
        if o is not big: bpy.data.objects.remove(o)
    big.name = name + "Hi"; outward(big); lo = big.copy(); lo.data = big.data.copy(); lo.name = name; bpy.context.collection.objects.link(lo); decimate(lo, target); outward(lo); return big, lo
uh, ul = finish("Mask", 6500); S.d = jaw_d.astype(np.float32); jh, jl = finish("Jaw", 2800)
print("mask tris", tris(ul), tris(jl), "hi", tris(uh), tris(jh))
# --- one sheet for both
for o in (ul, jl): unwrap(o)
solo(ul); jl.select_set(True); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.average_islands_scale(); bpy.ops.uv.pack_islands(margin=0.008, rotate=True); bpy.ops.object.mode_set(mode="OBJECT")
N = 512 if DRAFT else 1024
B = [bake(o, h_, N, ao_dist=0.25, ext=0.02) for o, h_ in ((ul, uh), (jl, jh))]
def grow(a, m):  # carry colours a few texels past the islands' edges
    from scipy.ndimage import distance_transform_edt
    i = distance_transform_edt(~m, return_distances=False, return_indices=True); return a[tuple(i)]
m = B[0]["mask"] | B[1]["mask"]; pick = lambda k: grow(np.where((B[0]["mask"][..., None] if B[0][k].ndim == 3 else B[0]["mask"]), B[0][k], B[1][k]), m)
pos, nrm, ao, edge = pick("pos"), pick("normal"), pick("ao"), pick("edge"); isjaw = grow(B[1]["mask"] & ~B[0]["mask"], m)
# --- paint
P = (pos.reshape(-1, 3) - HEAD).astype(np.float32); F = lambda a: a.reshape(N, N)
n_big, n_mid, n_fine = F(noise3(P, 0.45, 1)), F(noise3(P, 0.13, 2)), F(noise3(P, 0.03, 3, 3)); px, py, pz = (F(P[:, i]) for i in range(3))
cr1, cr2 = F(cracks(P, 0.105, 5, 0.6)), F(cracks(P, 0.042, 6, 0.6)); br = F(noise3(P, 0.2, 14)); inside = sm(-0.01, 0.07, py + 0.03 * (n_mid - 0.5))
bone = np.array([0.66, 0.625, 0.55]); c = np.ones((N, N, 3)) * bone; c *= (0.80 + 0.34 * n_big)[..., None] * (0.93 + 0.14 * n_fine)[..., None]
def over(col, a): global c; a = np.clip(a, 0, 1)[..., None]; c = c * (1 - a) + np.array(col) * a
over([0.42, 0.36, 0.27], 0.55 * sm(0.5, 0.8, n_mid)); over([0.50, 0.50, 0.47], 0.4 * sm(0.55, 0.85, F(noise3(P, 0.3, 9))))
bare = sm(0.60, 0.66, F(noise3(P, 0.24, 11)) + 0.55 * sm(0.52, 0.60, edge) - 0.05 * n_fine)  # the glaze has gone here: rough clay under it
over([0.33, 0.265, 0.20], 0.75 * bare)
fine_ = np.clip(0.8 * sm(0.0024, 0.0006, cr1) * sm(0.40, 0.65, br) + 0.55 * sm(0.0018, 0.0005, cr2) * sm(0.52, 0.7, n_big), 0, 1) * (1 - 0.6 * bare)
over([0.16, 0.125, 0.09], 0.75 * fine_)
over([0.085, 0.066, 0.05], 0.92 * sm(0.80, 0.30, ao))  # dirt in every hollow
# weeping: from the eyes, thin and dark; from the mouth, a great deal more
def drip(x0, z0, w, length, seed, a):
    wob = 0.012 * np.sin(pz * 14 + seed) + 0.02 * (F(noise3(P * [0, 0, 1], 0.2, seed, 2)) - 0.5); d = np.abs(px - x0 - wob); t = np.clip((z0 - pz) / length, 0, 1); on_ = (pz < z0) & (pz > z0 - length) & (py < 0)
    return on_ * sm(w * (1 - 0.6 * t), w * 0.35 * (1 - 0.6 * t), d) * (1 - t) ** 0.6 * a
tear = np.zeros((N, N))
for x0, z0, w, l, sd, a in ((-0.235, 0.12, .020, .42, 1, .8), (-0.175, 0.13, .012, .25, 2, .6), (-0.27, .10, .010, .5, 3, .6), (0.265, 0.08, .022, .55, 4, .85), (0.215, 0.09, .013, .3, 5, .7), (0.17, .11, .008, .2, 6, .5)): tear = np.maximum(tear, drip(x0, z0, w, l, sd, a))
over([0.075, 0.055, 0.045], tear)
md = np.sqrt(((px - MC[0]) / MW) ** 2 + ((pz - MC[1]) / MH) ** 2) * (py < 0) + 9 * (py >= 0)
over([0.10, 0.060, 0.045], 0.80 * sm(1.75, 1.05, md + 0.5 * (n_mid - 0.5))); chin = np.zeros((N, N))
for k, (x0, w, l, a) in enumerate(((-0.05, .024, .34, .9), (0.03, .034, .42, .95), (0.075, .015, .25, .8), (-0.10, .014, .2, .7))): chin = np.maximum(chin, drip(x0, -0.74, w, l, 20 + k, a))
over([0.07, 0.035, 0.028], chin); over([0.035, 0.024, 0.02], sm(1.10, 0.97, md))
over([0.055, 0.045, 0.038], 0.9 * inside); wear = sm(0.53, 0.62, edge) * (1 - bare) * sm(0.6, 0.9, ao) * sm(1.1, 1.3, md); over([0.72, 0.69, 0.62], 0.35 * wear)
iron = np.zeros((N, N))
for x, z, a in STAPLES:
    u = (px - x) * math.cos(a) + (pz - z) * math.sin(a); v_ = -(px - x) * math.sin(a) + (pz - z) * math.cos(a); iron = np.maximum(iron, (np.abs(v_) < 0.013) & (np.abs(u) < 0.078) & (py < 0) & ~isjaw)
    over([0.20, 0.10, 0.055], 0.5 * sm(0.10, 0.02, np.hypot(u, v_)) * (0.3 + n_mid))
over([0.085, 0.065, 0.055], iron); c *= (0.45 + 0.55 * np.clip(ao, 0, 1) ** 1.2)[..., None]
rough = 0.50 + 0.30 * bare + 0.12 * (n_mid - 0.5) + 0.25 * sm(0.8, 0.3, ao) + 0.3 * inside; rough = np.where(iron > 0, 0.6, rough); wet = np.clip(sm(1.35, 1.0, md) + chin, 0, 1); rough = rough * (1 - wet) + 0.34 * wet
hgt = -1.0 * fine_ - 0.9 * bare + 0.8 * (n_fine - 0.5) * (0.4 + bare); k = N / 1024
save("MaskColor", c); save("MaskNormal", tbn_add(nrm, cv2.GaussianBlur(hgt.astype(np.float32), (0, 0), 0.8 * k), 0.55)); save("MaskRough", rough)
mt = skin("Mask")
for o in (ul, jl): o.data.materials.clear(); o.data.materials.append(mt); o["pivot"] = 0
for o in (uh, jh): bpy.data.objects.remove(o)
bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/source/_mask.blend")
if __name__ == "__main__":
    bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=HEAD + V(0, 0.14, -0.05)); b = bpy.context.object; b.scale = (0.36, 0.42, 0.75); bm = bpy.data.materials.new("bk"); bm.use_nodes = True; next(n for n in bm.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.004, .003, .003, 1); b.data.materials.append(bm)
    T = os.environ.get("SHOTS", OUT + "/renders"); W = 0.06; Lg = ((2.2, -4.5, 11, 260), (-3, -3, 8.5, 60), (0, 3, 11, 90))
    for i, (e, op) in enumerate((((0, -5, 9.25), 0), ((-2.9, -3.6, 9.5), 0), ((0.3, -4.6, 8.9), 22))):
        if op:  # the jaw dropped
            Rm = Matrix.Translation(Vector(HINGE)) @ Matrix.Rotation(math.radians(op), 4, "X") @ Matrix.Translation(-Vector(HINGE)); jl.matrix_world = Rm
        picture(f"{T}/m{i}.jpg", tuple(e), tuple(HEAD), lens=66, res=(440, 640), samples=24, lights=Lg, world=W)
    cv2.imwrite(f"{T}/mask.jpg", np.hstack([cv2.imread(f"{T}/m{i}.jpg") for i in range(3)]))
