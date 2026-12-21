"""What is inside the clothes: arms, hands, feet, a black head with a ribbed throat behind the mask, and the bell at its waist."""
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
from skeleton import *
DRAFT = "draft" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
def sculpt_arm(s, h):
    x = 1 if s == "L" else -1; sh, el, wr = ARM[s]; S = Sculpt(np.minimum(np.minimum(el, wr), HANDTIP[s]) - 0.75, np.maximum(el, HANDTIP[s]) + V(0.6, 0.6, 0.4), h)
    u = (wr - el) / np.linalg.norm(wr - el)
    # a forearm that is mostly bone: two rods and a tendon, the wrist too thick for it
    out = np.cross(u, V(0, 1, 0)); out /= np.linalg.norm(out)
    S.line([el, el + u * 1.0 + out * 0.05, wr], [0.115, 0.125, 0.072], k=0.08); S.line([el - out * 0.03, el + u * 1.2 - out * 0.06, wr - out * 0.045], [0.08, 0.055, 0.05], k=0.05)
    S.ell(wr + out * 0.055 - u * 0.05, (0.055, 0.055, 0.06), k=0.04); S.ell(el, (0.13,) * 3, k=0.08)
    H = HANDF[s]; hx, hy, hz = H  # across the palm toward the thumb, out of the back of the hand, down the fingers
    pt = lambda a, b, c: wr + hx * a + hy * b + hz * c
    S.line([pt(0, 0, -0.05), pt(0, 0.0, 0.16), pt(0.005, 0.0, 0.40)], [0.066, 0.088, 0.082], k=0.05)
    for k in range(4):
        a, m, n, e = FING[s][k]
        S.line([pt((1.5 - k) * 0.035, 0.03, 0.04), (pt((1.5 - k) * 0.06, 0.055, 0.26)), a + hy * 0.02], [0.030, 0.034, 0.044], k=0.035)  # the bones of the back of the hand
        S.line([pt((1.5 - k) * 0.028, 0.062, 0.02), pt((1.5 - k) * 0.055, 0.082, 0.24), a + hy * 0.052], [0.008, 0.012, 0.010], k=0.016)  # tendons
        S.ell(a + hy * 0.012, (0.052, 0.052, 0.052), k=0.03); S.cap(a, m, 0.040, 0.031, k=0.015); S.ell(m + hy * 0.006, (0.043, 0.041, 0.043), k=0.02)
        S.cap(m, n, 0.031, 0.025, k=0.012); S.ell(n + hy * 0.005, (0.034, 0.032, 0.034), k=0.016); S.cap(n, e, 0.026, 0.020, k=0.010); S.ell(e, (0.024, 0.022, 0.028), k=0.012)
        d = (e - n) / np.linalg.norm(e - n); S.ell(e - d * 0.005 - hy * 0.012, (0.024,) * 3, k=0.012)
        S.cap(e + hy * 0.017 - d * 0.035, e + hy * 0.013 + d * 0.050, 0.0125, 0.0095, k=0.004)  # the nail: thick, long, split
        for q in (0.35, 0.62): S.cap(a + (m - a) * q + hy * 0.034 - hx * 0.03, a + (m - a) * q + hy * 0.034 + hx * 0.03, 0.004, k=0.006, cut=True)
        for q in (-0.012, 0.006, 0.02): S.cap(m + d * q + hy * 0.046 - hx * 0.03, m + d * q + hy * 0.046 + hx * 0.03, 0.0045, k=0.008, cut=True)
    a, m, e = THUMB[s]; S.line([pt(0.03, 0, 0.02), (a + pt(0.05, 0, 0.1)) / 2, a], [0.06, 0.058, 0.047], k=0.04); S.cap(a, m, 0.040, 0.032, k=0.02); S.ell(m, (0.043,) * 3, k=0.02); S.cap(m, e, 0.032, 0.022, k=0.012)
    d = (e - m) / np.linalg.norm(e - m); S.cap(e + hy * 0.02 - d * 0.03, e + hy * 0.014 + d * 0.05, 0.014, 0.010, k=0.004)
    S.rough(0.010, 0.09, 5 + (x > 0)); S.rough(0.0035, 0.03, 7); return S
def sculpt_foot(x, h):
    S = Sculpt((x * 0.62 - 0.55, -1.35, -0.06), (x * 0.62 + 0.55, 0.75, 2.3), h); a = V(x * 0.56, 0.10, 0.36)
    S.line([(x * 0.52, 0.02, 2.4), (x * 0.55, 0.14, 1.3), a], [0.24, 0.17, 0.105], k=0.1); S.ell(a + V(x * 0.09, 0, 0.03), (0.06, 0.065, 0.07), k=0.05); S.ell(a - V(x * 0.09, 0, -0.06), (0.06, 0.065, 0.07), k=0.05)
    S.ell((x * 0.56, 0.27, 0.13), (0.125, 0.16, 0.13), k=0.08); S.line([a, (x * 0.60, -0.28, 0.23), (x * 0.66, -0.70, 0.10)], [0.11, 0.125, 0.10], k=0.09); S.line([(x * 0.66, 0.15, 0.09), (x * 0.74, -0.30, 0.09), (x * 0.76, -0.62, 0.075)], [0.09, 0.075, 0.075], k=0.08)
    for k in range(5):
        u = (k - 2) * 0.083 * x; L = (0.30, 0.36, 0.33, 0.28, 0.22)[k]; w = (0.056, 0.040, 0.038, 0.036, 0.034)[k]; b = V(x * 0.68 + u, -0.68 + 0.045 * k, 0.075); m = b + V(u * 0.25, -L * 0.5, 0.045); e = b + V(u * 0.45, -L, -0.025)
        S.cap(b + V(0, 0.25, 0.05), b + V(0, 0, 0.03), 0.03, 0.045, k=0.04); S.cap(b, m, w, w * .9, k=0.02); S.ell(m, (w * 1.15,) * 3, k=0.02); S.cap(m, e, w * .9, w * .75, k=0.014); S.cap(e + V(0, 0.03, w * .75), e + V(0, -0.05, w * .45), w * .5, w * .35, k=0.004)
    S.rough(0.010, 0.09, 11); S.rough(0.0035, 0.03, 12); return S
def sculpt_head(h):
    c = HEAD + V(0, 0.16, -0.03); S = Sculpt(c - V(0.6, 0.75, 1.05), c + V(0.6, 1.35, 1.0), h)
    S.ell(c + V(0, 0.10, 0.06), (0.36, 0.42, 0.76), k=0.05); S.line([c + V(0, 0.20, -0.45), c + V(0, 0.45, -0.9), c + V(0, 0.9, -1.35)], [0.22, 0.20, 0.26], k=0.12)
    # the throat: a ribbed pipe going back much too far
    mo = HEAD + V(0.012, -0.24, -0.50); T = [mo + V(0, 0.0, 0), mo + V(0, 0.34, 0.05), mo + V(0, 0.68, -0.10)]
    S.ell(mo + V(0, 0.10, -0.05), (0.20, 0.32, 0.33), k=0.1)
    S.line(T, [0.175, 0.125, 0.07], k=0.03, cut=True); S.ell(mo + V(0, -0.02, 0), (0.17, 0.20, 0.29), k=0.05, cut=True)
    for j in range(5):
        y = 0.10 + j * 0.10; rr = 0.150 - 0.018 * j; q = mo + V(0, y, 0.035 * math.sin(j)); S.line([q + V(math.sin(t) * rr * 0.8, 0.02 * math.sin(3 * t), math.cos(t) * rr * 1.45) for t in np.linspace(0, TAU, 17)], [0.020, 0.026, 0.020], k=0.03, n=34)
    for x in (1, -1):  # the eyes: small, wet, set too deep, not quite level
        e = eye(x); S.ell(e + V(0, 0.03, 0), (0.10, 0.09, 0.08), k=0.03, cut=True); S.ell(e + V(0, 0.055, 0), (0.052,) * 3, k=0.006)
    S.rough(0.012, 0.10, 21); return S
def sculpt_bell(h):
    c = BELL; S = Sculpt(c - V(0.3, 0.3, 0.42), c + V(0.3, 0.3, 0.42), h); z = lambda t: c + V(0, 0, t)
    S.line([z(0.16), z(0.08), z(-0.08), z(-0.20), z(-0.27)], [0.075, 0.125, 0.145, 0.185, 0.225], k=0.02, n=30); S.d = np.maximum(S.d, -(np.arange(S.n[2]) * S.h + S.lo[2] - (c[2] - 0.27))[None, None, :].astype(np.float32))
    S.line([z(0.08), z(-0.08), z(-0.20), z(-0.42)], [0.09, 0.115, 0.155, 0.20], k=0.005, cut=True); S.line([z(0.14) + V(-0.05, 0, 0), z(0.29), z(0.14) + V(0.05, 0, 0)], [0.02, 0.022, 0.02], k=0.015)
    for t, r_ in ((-0.03, .143), (-0.17, .185)): S.line([z(t) + V(math.sin(a) * r_, math.cos(a) * r_, 0) for a in np.linspace(0, TAU, 17)], [0.008] * 3, k=0.01, n=40)
    S.line([z(-0.32) + V(0.04, -0.2, 0), z(-0.12) + V(0.0, -0.17, 0), z(-0.02) + V(0.03, -0.16, 0)], [0.013, 0.010, 0.004], k=0.004, cut=True); S.ell(z(-0.27) + V(0.08, -0.2, 0), (0.05, 0.06, 0.035), k=0.01, cut=True); S.rough(0.004, 0.06, 31); return S
h = 0.02 if DRAFT else 0.0115
JOBS = [("Arm_L", lambda: sculpt_arm("L", h), 4300), ("Arm_R", lambda: sculpt_arm("R", h), 4300), ("Foot_L", lambda: sculpt_foot(1, h * 1.3), 1900), ("Foot_R", lambda: sculpt_foot(-1, h * 1.3), 1900), ("Skull", lambda: sculpt_head(h * 1.2), 3600), ("Bell", lambda: sculpt_bell(h * .8), 1100)]
HI, LO = [], []
for name, fn, target in JOBS:
    v, f = fn().mesh(); hi = obj(name + "Hi", v, f); outward(hi); lo = hi.copy(); lo.data = hi.data.copy(); lo.name = name; bpy.context.collection.objects.link(lo); decimate(lo, target); outward(lo); unwrap(lo); HI.append(hi); LO.append(lo)
# hands get twice the texels of the rest
for o in LO:
    k = 1.0 if o.name.startswith("Arm") else 0.62 if o.name.startswith("Foot") else 0.75 if o.name == "Skull" else 0.8; a = sum(p.area for p in o.data.polygons)
    solo(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.average_islands_scale(); bpy.ops.object.mode_set(mode="OBJECT"); L = o.data.uv_layers.active.data; o.data.calc_loop_triangles(); U = np.array([d.uv for d in L]); ua = sum(abs(np.cross(U[t.loops[1]] - U[t.loops[0]], U[t.loops[2]] - U[t.loops[0]])) / 2 for t in o.data.loop_triangles); f = k * math.sqrt(a / ua) * 0.1
    for d in L: d.uv = d.uv * f
bpy.ops.object.select_all(action="DESELECT")
for o in LO: o.select_set(True)
bpy.context.view_layer.objects.active = LO[0]; bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.pack_islands(margin=0.005, rotate=True); bpy.ops.object.mode_set(mode="OBJECT")
N = 512 if DRAFT else 1024
from scipy.ndimage import distance_transform_edt
A = {k: np.zeros((N, N, 3) if k in ("pos", "normal") else (N, N), np.float32) for k in ("pos", "normal", "ao", "edge")}; who = np.full((N, N), -1)
for i, (lo, hi) in enumerate(zip(LO, HI)):
    b = bake(lo, hi, N, ao_dist=0.12, ext=0.02, samples=4); m = b["mask"] & (who < 0); who[m] = i
    for k in A: A[k][m] = b[k][m]
idx = distance_transform_edt(who < 0, return_distances=False, return_indices=True); A = {k: a[tuple(idx)] for k, a in A.items()}; who = who[tuple(idx)]; pos, ao, edge = A["pos"], A["ao"], A["edge"]
P = pos.reshape(-1, 3).astype(np.float32); F = lambda a: a.reshape(N, N); n1_, n2_, n3_ = F(noise3(P, 0.5, 41)), F(noise3(P, 0.09, 42)), F(noise3(P, 0.022, 43, 3)); arm_, foot, skull, bell = who < 2, (who == 2) | (who == 3), who == 4, who == 5
c = np.ones((N, N, 3)) * np.array([0.40, 0.365, 0.325]) * (0.72 + 0.5 * n1_)[..., None] * (0.88 + 0.24 * n3_)[..., None]
def over(col, a): global c; a = np.clip(a, 0, 1)[..., None]; c = c * (1 - a) + np.array(col) * a
over([0.25, 0.165, 0.15], 0.55 * sm(0.5, 0.8, n2_)); over([0.27, 0.27, 0.25], 0.5 * sm(0.55, 0.85, F(noise3(P, 0.2, 44))))
vein = np.abs(F(noise3(P, 0.16, 45, 2)) - 0.5); over([0.17, 0.17, 0.19], 0.5 * sm(0.03, 0.008, vein))
tips = np.full((N, N), 9.0)
def seg(a, b): t = np.clip(((pos - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)[..., None]; return np.linalg.norm(pos - a - t * (b - a), axis=2)
nail = np.zeros((N, N))
for s in "LR":
    hy = HANDF[s][1]
    for ch in list(FING[s]) + [THUMB[s]]:
        n_, e = ch[-2], ch[-1]; d = (e - n_) / np.linalg.norm(e - n_); tips = np.minimum(tips, np.linalg.norm(pos - e, axis=2)); nail = np.maximum(nail, sm(0.021, 0.013, seg(e + hy * 0.024 - d * 0.03, e + hy * 0.022 + d * 0.07)))
        for j in ch[:-1]: over([0.235, 0.12, 0.10], 0.45 * sm(0.075, 0.03, np.linalg.norm(pos - j - hy * 0.03, axis=2)) * arm_)
over([0.075, 0.062, 0.055], 0.85 * sm(0.40, 0.03, tips + 0.10 * (n2_ - 0.5)) * arm_); over([0.10, 0.088, 0.078], foot * (0.35 + 0.6 * sm(0.5, 0.05, pos[..., 2]) * n1_ * 1.4))
over([0.235, 0.20, 0.145], nail * 0.9); over([0.05, 0.04, 0.034], nail * sm(0.045, 0.075, 0.09 - tips) * 0.9)
over([0.03, 0.024, 0.022], 0.88 * sm(0.72, 0.25, ao)); wear = sm(0.53, 0.60, edge); over([0.47, 0.42, 0.36], 0.35 * wear * arm_)
rough = 0.66 + 0.16 * (n2_ - 0.5) + 0.15 * sm(0.7, 0.3, ao) - 0.12 * nail
mo = HEAD + V(0.012, -0.24, -0.50); throat = skull * sm(0.42, 0.25, np.linalg.norm((pos - mo - V(0, 0.2, 0)) * V(1.2, 0.6, 1.0), axis=2)); ey = skull * np.maximum(*[sm(0.062, 0.054, np.linalg.norm(pos - eye(x) - V(0, 0.055, 0), axis=2)) for x in (1, -1)])
c = np.where(skull[..., None], np.array([0.022, 0.018, 0.017]) * (0.6 + n2_)[..., None], c); over([0.075, 0.022, 0.020], throat * (0.25 + 0.75 * sm(0.45, 0.7, edge)) * 0.8); over([0.012, 0.010, 0.010], ey); rough = np.where(skull, 0.8 - 0.42 * throat - 0.7 * ey, rough)
brz = np.array([0.135, 0.105, 0.062]) * (0.6 + 0.8 * n2_)[..., None]; brz = brz * (1 - 0.7 * sm(0.5, 0.75, n1_)[..., None]) + np.array([0.075, 0.115, 0.095]) * 0.7 * sm(0.5, 0.75, n1_)[..., None] + np.array([0.20, 0.15, 0.08]) * 0.4 * wear[..., None]; c = np.where(bell[..., None], brz * (0.3 + 0.7 * ao)[..., None], c); rough = np.where(bell, 0.52 + 0.3 * n2_, rough)
c *= (0.45 + 0.55 * np.clip(ao, 0, 1))[..., None]; hgt = (0.9 * (n3_ - 0.5) + 0.5 * (n2_ - 0.5) - 0.5 * sm(0.0035, 0.001, F(cracks(P, 0.045, 46)))).astype(np.float32)
save("BodyColor", c); save("BodyNormal", tbn_add(A["normal"], hgt * (N / 1024), 0.6)); save("BodyRough", np.clip(rough, 0.05, 1))
mt = skin("Body")
for o in LO: o.data.materials.clear(); o.data.materials.append(mt)
for o in HI: bpy.data.objects.remove(o)
bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/source/_body.blend"); print("body tris", {o.name: tris(o) for o in LO})
T = os.environ.get("SHOTS", OUT + "/renders"); hc = (ARM["L"][2] + HANDTIP["L"]) / 2; Lg = ((3, -5, 8, 260), (-4, -2, 5, 90), (2, 4, 8, 120))
picture(f"{T}/b0.jpg", tuple(hc + V(1.0, -3.3, 0.5)), tuple(hc), lens=70, res=(440, 560), lights=Lg, world=.07); picture(f"{T}/b1.jpg", tuple(hc + V(3.2, 0.9, 0.3)), tuple(hc), lens=70, res=(440, 560), lights=Lg, world=.07)
picture(f"{T}/b2.jpg", (1.5, -4.2, 1.4), (0, -0.2, 0.5), lens=60, res=(440, 560), lights=Lg, world=.07); picture(f"{T}/b3.jpg", tuple(HEAD + V(0.2, -3.6, -0.1)), tuple(HEAD), lens=60, res=(440, 560), lights=((1, -5, 9.6, 260),), world=.07)
cv2.imwrite(f"{T}/body.jpg", np.hstack([cv2.imread(f"{T}/b{i}.jpg") for i in range(4)]))
