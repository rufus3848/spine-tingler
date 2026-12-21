"""Rig, poses and clips. Args: `poses` (a sheet of every pose), `scare` (what the victim sees), `export` (SingingCultist.blend, the FBX files
and CultistClipData.luau). Works on what mask.py, body.py and cloth.py saved."""
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
from skeleton import *
bpy.ops.wm.read_factory_settings(use_empty=True)
O = {}
for f in ("_cloth", "_body", "_mask"):
    with bpy.data.libraries.load(f"{OUT}/source/{f}.blend") as (a, b): b.objects = [n for n in a.objects if n in ("Cloak", "Gown", "Arm_L", "Arm_R", "Skull", "Foot_L", "Foot_R", "Bell", "Mask", "Jaw") and n not in O]
    for o in b.objects:
        if o.name not in O: bpy.context.collection.objects.link(o); O[o.name] = o
O["Jaw"].matrix_world = Matrix.Identity(4)
# ---------------------------------------------------------------- who holds the body
seg = lambda p, a, b: np.linalg.norm(p - (a + np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1) * (b - a)))
def arm_pick(s):
    hand = ["Hand" + s] + [f"F{k}{j}{s}" for k in range(4) for j in "abc"] + ["T0" + s, "T1" + s]; H = [(n, sk.head[sk.i[n]], sk.tail[sk.i[n]]) for n in hand]; wr = ARM[s][2]; hz = HANDF[s][2]
    def pick(i, p):
        d = (p - wr) @ hz
        if d < .10: return ["Fore" + s, "Hand" + s]
        fam = min(H, key=lambda h: seg(p, h[1], h[2]))[0]
        if fam.startswith("Hand") or d < .40 and not fam.startswith("T"): return ["Hand" + s, "Fore" + s] + ([fam] if fam[0] == "F" else [])
        return [n for n in hand if n[:2] == fam[:2]] + ["Hand" + s]
    return pick
for s in "LR":
    weigh(O["Arm_" + s], sk, arm_pick(s)); weigh(O["Foot_" + s], sk, lambda i, p, s=s: {"Shin" + s: 1.0})
weigh(O["Skull"], sk, lambda i, p: {"Head": float(sm(8.35, 8.75, p[2])), "Neck": 1 - float(sm(8.35, 8.75, p[2]))} if p[1] > -.45 and p[2] < 8.75 else {"Head": 1.0}); weigh(O["Bell"], sk, lambda i, p: {"Bell": 1.0})
weigh(O["Mask"], sk, lambda i, p: {"Head": 1.0}); weigh(O["Jaw"], sk, lambda i, p: {"Jaw": 1.0})
solo(O["Arm_L"]); [O[n].select_set(True) for n in ("Arm_R", "Skull", "Foot_L", "Foot_R", "Bell")]; bpy.ops.object.join(); body = O["Arm_L"]; body.name = body.data.name = "Body"
SKINNED = {"Cloak": O["Cloak"], "Gown": O["Gown"], "Body": body}; ALL = {**SKINNED, "Mask": O["Mask"], "Jaw": O["Jaw"]}
for o in ALL.values(): assert all(v.groups for v in o.data.vertices), o.name
print("tris", {n: tris(o) for n, o in ALL.items()}, "bones", len(sk.names))
# ---------------------------------------------------------------- cloth on the moving body: posed capsules it may not enter
TRUNK = [("Hips", (0, .16, 5.0), (0, .2, 5.9), .60), ("Spine", (0, .2, 5.9), (0, .22, 7.0), .62), ("Chest", (0, .22, 7.0), (0, .12, 7.8), .72)]
LEGS = [(f"Leg{s}", bones["Leg" + s][1], bones["Leg" + s][2], .34) for s in "LR"] + [(f"Shin{s}", bones["Shin" + s][1], bones["Shin" + s][2], .24) for s in "LR"]
def limbs(r): return [c for s in "LR" for c in (("Upper" + s, ARM[s][0], ARM[s][1], r), ("Fore" + s, ARM[s][1], ARM[s][2], r))]
def keeper(caps, grow):
    cache = {}
    def keep(x, pose):
        k = id(pose)
        if k not in cache:
            R, T = pose.world(); L = []
            for n, a, b, r in caps: i = sk.i[n]; a, b = R[i] @ np.asarray(a, float) + T[i], R[i] @ np.asarray(b, float) + T[i]; L.append((a, b - a, (b - a) @ (b - a), r + grow))
            cache[k] = L
        for a, ab, l2, r in cache[k]:
            c = a + np.clip((x - a) @ ab / l2, 0, 1)[:, None] * ab; d = x - c; l = np.linalg.norm(d, axis=1); m = l < r
            if m.any(): x[m] = c[m] + d[m] * (r / np.maximum(l[m], 1e-4))[:, None]
        return x
    return keep
def simulate(sk, poses, chains, *, loop=False, gravity=26.0, drag=2.6, stiff=60.0, floor=0.03, keep=None, sub=4, warm=0, wind=None):
    """kit.simulate, for chains of one length off one parent, all at once"""
    n = len(poses); dt = 1 / FPS / sub; order = [i % n for i in range(-warm, n)] if loop else [0] * warm + list(range(n)); W = [p.world() for p in poses]
    ids = np.array([[sk.i[b] for b in ch] for ch in chains]); par = sk.parent[ids[0][0]]; K, J = ids.shape; rest = np.concatenate([sk.head[ids], sk.tail[ids[:, -1]][:, None]], 1); ln = np.linalg.norm(np.diff(rest, axis=1), axis=2)
    ph = np.array([sum(map(ord, ch[0])) * .37 for ch in chains])[:, None]; soft = np.linspace(1.0, .35, J)[None, :, None] * stiff; low = np.minimum(floor, rest[:, 1:, 2]); x = None
    for step, fr in enumerate(order):
        nx = order[min(step + 1, len(order) - 1)]; g0 = rest @ W[fr][0][par].T + W[fr][1][par]; g1 = rest @ W[nx][0][par].T + W[nx][1][par]
        if x is None: x = g0.copy(); v = np.zeros_like(x)
        for q in range(sub):
            a = (q + 1) / sub; g = g0 + (g1 - g0) * a; acc = np.zeros_like(x); acc[..., 2] -= gravity * .25; acc[:, 1:] += (g[:, 1:] - x[:, 1:]) * soft
            if wind is not None: acc[:, 1:] += wind((step + a) / FPS, np.repeat(ph, J, 1).ravel(), x[:, 1:].reshape(-1, 3)).reshape(K, J, 3)
            v = (v + acc * dt) * math.exp(-drag * dt); old = x.copy(); x = x + v * dt; x[:, 0] = g[:, 0]
            for _ in range(3):
                for j in range(J): d = x[:, j + 1] - x[:, j]; x[:, j + 1] = x[:, j] + d * (ln[:, j] / np.maximum(np.linalg.norm(d, axis=1), 1e-6))[:, None]
                if keep is not None: x[:, 1:] = keep(x[:, 1:].reshape(-1, 3), poses[fr]).reshape(K, J, 3)
                x[:, 1:, 2] = np.maximum(x[:, 1:, 2], low)
            v = (x - old) / dt; v *= np.minimum(1, 60 / np.maximum(np.linalg.norm(v, axis=2), 1e-6))[..., None]
        if step >= len(order) - n:
            for k in range(K):
                Rp = W[fr][0][par]
                for j in range(J): Rw = between(Rp @ (rest[k, j + 1] - rest[k, j]), x[k, j + 1] - x[k, j]) @ Rp; poses[fr].L[ids[k, j]] = Rp.T @ Rw; Rp = Rw
    if loop:  # the last frames ease into the first, so the loop has no pop
        m = min(8, n // 3)
        for j in range(m):
            w = (j + 1) / (m + 1)
            for b in ids.ravel(): a = poses[n - m + j].L[b]; poses[n - m + j].L[b] = a @ rodr(rvec(a.T @ poses[0].L[b]) * w ** 2)
grp = lambda p: [[f"{p}{k}_{j}" for j in range(len(CH[p][1]) - 1)] for k in range(CH[p][0])]
def cloth_on(poses, loop=False, warm=45, wind=None, stiff=1.0, drag=2.8, slv=(30, 55), mant=34):
    kw = dict(loop=loop, warm=warm, wind=wind)
    calm = {**kw, "wind": None} if stiff > 2 else kw  # running: only the cape streams
    simulate(sk, poses, grp("Robe"), keep=keeper(TRUNK + LEGS, .05), gravity=34, stiff=36 * stiff, drag=drag, **calm)
    for s in "LR": simulate(sk, poses, grp("Slv" + s), keep=keeper(limbs(.13), .02), gravity=slv[0], stiff=slv[1] * stiff, drag=drag, **calm)
    simulate(sk, poses, grp("Cape"), keep=keeper(TRUNK + LEGS + limbs(.30), .22), gravity=40, stiff=22 * stiff, drag=drag, **kw)
    simulate(sk, poses, grp("Mant"), keep=keeper(TRUNK + limbs(.36), .28), gravity=30, stiff=mant * stiff, drag=drag, **calm)
    simulate(sk, poses, [["Bell"]], gravity=60, stiff=6, drag=1.6, **kw)
    for b in [sk.i[n] for p in CH for ch in grp(p) for n in ch]:  # cloth crushed on the floor can flip over: never faster than this
        for a, q in zip(poses, poses[1:]):
            w = rvec(a.L[b].T @ q.L[b]); l = np.linalg.norm(w)
            if l > .8: q.L[b] = a.L[b] @ rodr(w * .8 / l)
# ---------------------------------------------------------------- posing
def n1(t, s): return math.sin(t * 1.7 + s * 5.1) * .5 + math.sin(t * 2.9 + s * 9.7) * .3 + math.sin(t * 5.3 + s * 3.3) * .2
def key(t, *ks):
    """eased between (time, value[, how]) keys"""
    T = [k[0] for k in ks]; i = int(np.clip(np.searchsorted(T, t) - 1, 0, len(ks) - 2)); a, b = ks[i], ks[i + 1]; u = float(np.clip((t - a[0]) / (b[0] - a[0]), 0, 1)); e = b[2] if len(b) > 2 else "s"
    u = {"s": u * u * (3 - 2 * u), "in": u ** 3, "out": 1 - (1 - u) ** 3, "l": u}[e]; return np.asarray(a[1], float) + (np.asarray(b[1], float) - np.asarray(a[1], float)) * u
def fingers(p, s, curl, spread=4.0, each=(0, 0, 0, 0), thumb=10.0):
    """curl in degrees a joint (0 = as modelled, hanging); each = extra for one finger"""
    hx, hy, hz = HANDF[s]; ax = np.cross(hz, -hy); f = lambda d: rodr(ax * math.radians(d))
    for k in range(4):
        c = curl + each[k]; p.set(f"F{k}a{s}", f(c * .8) @ rodr(hy * math.radians((1.5 - k) * spread) * (1 if np.cross(hy, hz) @ hx > 0 else -1))); p.set(f"F{k}b{s}", f(c * 1.1)); p.set(f"F{k}c{s}", f(c * .8))
    p.set("T0" + s, f(thumb * .5)); p.set("T1" + s, f(thumb))
def hand(p, s, at, pole=(0, 1, -.35), bend=(0, 0, 0)): p.ik("Upper" + s, "Fore" + s, at, V(*pole) + V(.25 if s == "L" else -.25, 0, 0)); p.set("Hand" + s, E(*bend))
def make(root=(0, 0, 0), hips=0, spine=0, chest=0, neck=0, head=0, jaw=0, L=None, R=None, legs=((0, 0), (0, 0))):
    e = lambda a: E(*a) if isinstance(a, tuple) else E(a); p = sk.pose(); p.root = V(*root)
    for n, a in (("Hips", hips), ("Spine", spine), ("Chest", chest), ("Neck", neck), ("Head", head)): p.set(n, e(a))
    p.set("Jaw", E(jaw))
    for s, (a, b) in zip("LR", legs): p.set("Leg" + s, E(a)); p.set("Shin" + s, E(b))
    for s, h in (("L", L), ("R", R)):
        h = h or {}; at = h.get("at", None)
        if at is None: at = ARM[s][2] + p.root
        hand(p, s, np.asarray(at, float), h.get("pole", (0, 1, -.35)), h.get("bend", (0, 0, 0))); fingers(p, s, h.get("curl", 6), h.get("spread", 3), h.get("each", (0, 0, 0, 0)), h.get("thumb", 8))
    return p
up = lambda s, x, y, z: dict(at=V(x, y, z))
POSE = {
    # the stone statue: head bowed, hands hanging before it
    "Statue": make(hips=1, spine=(6, 0, 1), chest=8, neck=(12, 0, 0), head=(17, 0, 3), jaw=-3, L=dict(at=(.66, -.98, 4.05), curl=9), R=dict(at=(-.60, -1.02, 4.15), curl=13, spread=2)),
    # frozen mid-stride, bent low and leaning into it, one arm thrown forward
    "Sprint": make(root=(0, 0, -.45), hips=(27, 6, 0), spine=(13, 6, 0), chest=(7, 6, -3), neck=(-20, -8, 0), head=(-19, -8, 6), jaw=9, L=dict(at=(.75, -4.3, 5.9), curl=16, spread=9, bend=(-34, 0, 0), pole=(1, .4, -.6)), R=dict(at=(-1.25, 1.35, 4.6), curl=22, pole=(-.4, 1, .3)), legs=((-15, 16), (6, 26))),
    # both arms straight out for you
    "Reach": make(root=(0, .2, -.1), hips=8, spine=7, chest=(8, 0, 2), neck=(-9, 0, 6), head=(-7, 0, 13), jaw=12, L=dict(at=(.52, -3.75, 6.75), curl=12, spread=10, bend=(-62, 0, 0), pole=(1, .2, -.8)), R=dict(at=(-.62, -3.55, 6.35), curl=17, spread=9, bend=(-55, 0, 0), pole=(-1, .2, -.8)), legs=((-3, 6), (3, 3))),
    # its neck gone sideways, the arms limp
    "Broken": make(hips=(2, 0, 3), spine=(8, 0, 5), chest=(9, 0, 7), neck=(6, 8, -34), head=(4, 10, -46), jaw=17, L=dict(at=(1.05, -.45, 3.65), curl=3), R=dict(at=(-.86, -.70, 4.15), curl=16)),
    # arms flung up and wide, head thrown back, mouth as far as it goes: in the middle of the hymn
    "Hymn": make(hips=-2, spine=-6, chest=(-8, 0, 0), neck=(-4, 0, 0), head=(-3, 0, 6), jaw=27, L=dict(at=(2.15, -1.15, 10.35), curl=9, spread=11, bend=(-24, 0, 14), pole=(1, .7, -.5)), R=dict(at=(-2.35, -.75, 9.95), curl=13, spread=11, bend=(-18, 0, -18), pole=(-1, .7, -.5))),
    # hunched over, trying to get its nails under the edge of the mask
    "Clawing": make(root=(0, .3, -.25), hips=(15, 0, 0), spine=(14, 0, -3), chest=(12, 0, -4), neck=(8, 0, 4), head=(9, 0, 10), jaw=20, legs=((-6, 12), (-2, 8))),
    # one long arm straight at you, the head on one side
    "Pointing": make(hips=(3, -5, 0), spine=(5, -7, 0), chest=(6, -9, 2), neck=(-2, 9, 8), head=(3, 10, 22), jaw=3, L=dict(at=(.98, -.42, 3.85), curl=8), R=dict(at=(-.30, -4.0, 7.45), curl=6, each=(-10, 58, 62, 66), spread=1, bend=(-8, 0, 0), thumb=40, pole=(-1, .3, -.6))),
    # folded down almost to the floor, about to come at you
    "Crouch": make(root=(0, .9, -2.35), hips=(44, 0, 0), spine=(17, 0, 3), chest=(10, 0, 4), neck=(-31, 0, 0), head=(-37, 0, -9), jaw=11, L=dict(at=(1.25, -2.65, 1.75), curl=14, spread=12, bend=(-58, 0, 0), pole=(1, .6, .4)), R=dict(at=(-1.15, -2.2, 1.65), curl=18, spread=12, bend=(-58, 0, 0), pole=(-1, .6, .4)), legs=((-92, 118), (-84, 112))),
}
c = POSE["Clawing"]
for s, x in (("L", 1), ("R", -1)): hand(c, s, c.point("Head", HEAD + V(x * .72, -.62, -.62)), (x, .3, -.6), (-10, 0, -x * 26)); fingers(c, s, 27, 7, thumb=24)
clips = {}
if not ({"scare", "loops"} & set(sys.argv)) or "export" in sys.argv:
    for n, p in POSE.items():
        q = [p] * 1; cloth_on(q, warm=75, slv=(46, 9) if n == 'Hymn' else (30, 55)); clips[n] = dict(poses=q)
# ---------------------------------------------------------------- the two layers that go over any of those: breath, and the hymn
def stand(b=0.0, sway=0.0, lift=0.0, jaw=0.0, nod=(0, 0, 0), hands=0.0, tw=0.0):
    p = make(hips=(1, 0, .5 * sway), spine=(6 + 1.0 * b, 0, .7 * sway), chest=(8 - 2.2 * b - 3.0 * lift, 0, .6 * sway), neck=(4 + 1.0 * b - 2.0 * lift, 0, 0), head=(3 + nod[0] - 3.0 * lift, nod[1], nod[2]), jaw=jaw,
             L=dict(at=V(.80, -.85, 4.0) + V(.02 * b, -.03 * hands, .05 * b + .10 * hands), curl=8 + 5 * hands, each=(9 * tw, 0, 0, -6 * tw)), R=dict(at=V(-.78, -.88, 4.05) + V(-.02 * b, -.02 * hands, .05 * b + .07 * hands), curl=10 + 4 * hands, each=(0, 5 * tw, 12 * tw, 0))); return p
soft = lambda T, k: (lambda t, ph, x: np.stack([np.sin(t * TAU / T + ph + x[:, 2]) * k, np.cos(t * TAU / T * 2 + ph * 1.3 + x[:, 2] * 1.4) * k * .8, 0 * x[:, 0]], -1))
if not ({"poses", "scare"} & set(sys.argv)) or "export" in sys.argv:
    q = []
    for i in range(150):  # one breath in five seconds: in slowly, held a little too long, let go. Once, a finger moves
        t = i / FPS; b = float(key(t, (0, 0), (1.9, 1), (2.6, 1), (4.2, 0), (5, 0))); q.append(stand(b=b, sway=.5 * math.sin(t * TAU / 5), tw=math.exp(-((t - 3.3) / .10) ** 2) + .6 * math.exp(-((t - 3.62) / .07) ** 2)))
    cloth_on(q, True, wind=soft(5, .55)); clips["Breathe"] = dict(poses=q, loop=True, every=3)
    q = []; SYL = [(.10, .5, .7), (.62, .30, .5), (1.0, .95, 1.0), (2.05, .32, .55), (2.42, .32, .65), (2.8, .72, .85)]  # (when, how long, how wide): six sung vowels, then it takes a breath
    for i in range(120):
        t = i / FPS; j = max([w * float(sm(a, a + .13, t) * sm(a + l + .16, a + l - .04, t)) for a, l, w in SYL]); phrase = float(key(t, (0, .1), (.35, 1, "out"), (2.9, .55), (3.45, 0), (3.8, .1), (4.0, .1)))
        breath = float(key(t, (0, .9), (.2, 1), (3.35, 0, "l"), (3.85, .9, "out"), (4, .9))); q.append(stand(b=breath, sway=1.5 * math.sin(t * TAU / 4), lift=phrase * (.55 + .45 * j), jaw=1 + 20 * j, nod=(1.6 * math.sin(t * TAU / 4 * 3), 1.4 * math.sin(t * TAU / 4 + 1), 3.0 * math.sin(t * TAU / 4 * 2 + .6)), hands=phrase))
    cloth_on(q, True, wind=soft(4, .7)); clips["Sing"] = dict(poses=q, loop=True, every=2)
    q = []  # it runs bent over with its head held perfectly level, in long flat slaps, arms out behind and before it
    for i in range(20):
        u = i / 20; a = u * TAU; leg = lambda h: (float(-10 + 20 * -math.cos(h)), float(14 + 34 * max(0, math.sin(h)) + 8)); lg = lambda h: (leg(h)[0], leg(h)[1]); bob = .12 * math.cos(2 * a)
        p = make(root=(0, 0, -.50 + bob), hips=(26 + 2 * math.cos(2 * a), 9 * math.cos(a), 3 * math.sin(a)), spine=(13, -7 * math.cos(a), 0), chest=(9, -9 * math.cos(a), 3 * math.sin(a)), neck=(-20, 5 * math.cos(a), 0), head=(-20 - 2 * math.cos(2 * a), 4 * math.cos(a), 5 * math.sin(a)), jaw=8, legs=(lg(a), lg(a + math.pi)),
                 L=dict(at=(.95, -1.9 - 1.5 * -math.cos(a + math.pi), 4.9 + .5 * math.cos(a)), curl=17, spread=8, bend=(-20, 0, 0), pole=(.8, 1, -.2)), R=dict(at=(-.95, -1.9 - 1.5 * -math.cos(a), 4.9 - .5 * math.cos(a)), curl=17, spread=8, bend=(-20, 0, 0), pole=(-.8, 1, -.2))); q.append(p)
    cloth_on(q, True, warm=60, wind=lambda t, ph, x: np.stack([np.sin(t * TAU * 3 + ph) * 2 + 0 * x[:, 0], 6 + 2 * np.sin(t * TAU * 3 + ph * 2) + 0 * x[:, 0], 0 * x[:, 0]], -1), stiff=2.6, drag=5); clips["Run"] = dict(poses=q, loop=True, every=2)
# ---------------------------------------------------------------- the jumpscare (CultistModel.SCARE: rise .12-.32, lunge .55, strike .68, gone 1.15). It stands 2.4 studs from you, your eyes 4.9 up
EYE = V(0, -2.4, 4.9)
if not ({"poses", "loops"} & set(sys.argv)) or "export" in sys.argv:
    q = []
    for i in range(38):
        t = i / FPS; rise = float(key(t, (0, 0), (.10, 0), (.30, 1, "out"), (.38, 1), (.53, 0, "in"), (2, 0))); go = float(key(t, (0, 0), (.36, 0), (.54, 1, "in"), (2, 1))); st = float(key(t, (0, 0), (.62, 0), (.68, 1, "in"), (2, 1))); sh = go * (.55 + .45 * st); f = lambda s, r=21: n1(t * r, s) * sh
        crack = float(key(t, (0, 0), (.06, 1, "out"), (.16, 1), (.24, -.5, "out"), (.36, .2), (2, .2)))
        p = make(hips=(6 - 8 * rise + 38 * go, 0, 3 * f(3)), spine=(6 - 10 * rise + 24 * go + 3 * f(4), 5 * f(5), 0), chest=(6 - 14 * rise + 14 * go, 7 * f(6), 5 * f(7)), neck=(4 + 2 * rise - 26 * go + 5 * f(8), 6 * f(9), 14 * crack + 6 * f(10)), head=(10 + 9 * rise - 40 * go + 8 * f(11, 29), 10 * f(12, 27), 26 * crack + 17 * f(13, 31)), jaw=float(key(t, (0, 2), (.12, 2), (.30, 19, "out"), (.42, 7), (.56, 20, "out"), (.68, 24), (2, 25))) + 2.5 * f(14, 40), legs=((-14 * go, 26 * go), (-10 * go, 22 * go)))
        m = lambda a, b, k: a * (1 - k) + b * k; bow = float(key(t, (0, 0), (.09, 1), (2, 1)))
        want = m(m(V(0, -.95, 8.6), V(0, .55, 9.55), rise), EYE + V(.10 * f(1), 1.42 - .34 * st + .06 * f(2), .10 + .10 * f(15)), go); p.root = want - p.point("Head", HEAD + V(0, -.38, -.12))
        for s, x in (("L", 1), ("R", -1)):
            rest = V(x * .80, -.9, 4.1); high = V(x * 2.5, -.6, 9.9 + .25 * x); grab = EYE + V(x * (1.22 - .20 * st), .52 - .50 * st, -.55 + .12 * x) + V(.06 * f(16 + x), .05 * f(18 + x), .10 * f(20 + x)); at = m(m(rest, high, rise), grab, go) + V(x * 1.5 * math.sin(math.pi * go), 0, 0); hand(p, s, at, (x * (1 + 1.5 * go), .5, -.3 - .5 * go), (-30 * rise - 74 * go + 6 * f(22 + x), 0, -x * 26 * go)); fingers(p, s, 6 + 8 * rise + 14 * go + 26 * st * go, 3 + 10 * max(rise, go), thumb=10 + 20 * go)
        q.append(p)
    cloth_on(q, warm=30, stiff=1.2, drag=3.6, mant=170); clips["Scare"] = dict(poses=q)
for n, c in clips.items():  # nothing may fly apart
    J = np.array([[rvec(L) for L in p.L] for p in c["poses"]]); assert np.isfinite(J).all(), n
    st = [(max(np.linalg.norm(rvec(a.L[b].T @ q.L[b])) for a, q in zip(c["poses"], c["poses"][1:])), sk.names[b]) for b in range(len(sk.names))] if len(c["poses"]) > 1 else [(0, "-")]; print(n, len(c["poses"]), "biggest step %.2f rad (%s)" % max(st)); assert max(st)[0] < 2.2, n
# ---------------------------------------------------------------- pictures
GI = {}
def fast_deform(o, pose):
    if o.name not in GI:
        W = np.zeros((len(o.data.vertices), len(sk.names))); g = {g.index: sk.i[g.name] for g in o.vertex_groups if g.name in sk.i}
        for v in o.data.vertices:
            for e in v.groups: W[v.index, g[e.group]] += e.weight
        GI[o.name] = (W, np.array([v.co for v in o.data.vertices]))
    W, co = GI[o.name]; R, T = pose.world(); A = np.einsum("vb,bij->vij", W, R); return np.einsum("vij,vj->vi", A, co) + W @ T
def still(pose, path, eye, at, **kw):
    tmp = []
    for o in ALL.values():
        d = o.copy(); d.data = o.data.copy(); d.modifiers.clear(); d.parent = None; bpy.context.collection.objects.link(d); d.data.vertices.foreach_set("co", fast_deform(o, pose).ravel()); d.data.update(); tmp.append(d)
    picture(path, eye, at, objs=tmp, **kw)
    for d in tmp: bpy.data.meshes.remove(d.data)
T_ = os.environ.get("SHOTS", OUT + "/renders"); Lg = ((5, -9, 12, 1500), (-7, -5, 7, 420), (0, 8, 11, 900))
def strip_(name, shots, cols):
    im = []
    for i, (p, e, a, kw) in enumerate(shots): still(p, f"{T_}/_{name}.jpg", e, a, **kw); im.append(cv2.imread(f"{T_}/_{name}.jpg"))
    im += [np.zeros_like(im[0])] * (-len(im) % cols); cv2.imwrite(f"{T_}/{name}.jpg", np.vstack([np.hstack(im[i:i + cols]) for i in range(0, len(im), cols)]))
if "poses" in sys.argv: strip_("poses", [(clips[n]["poses"][0], (8.5, -15, 6.2), (0, -.8, 5.2), dict(lens=44, res=(400, 480), samples=8, lights=Lg, world=.14)) for n in POSE], 4)
if "loops" in sys.argv: strip_("loops", [(clips[n]["poses"][f], (8.5, -15, 6.2), (0, -.5, 5.4), dict(lens=46, res=(400, 480), samples=8, lights=Lg, world=.14)) for n, f in (("Breathe", 0), ("Breathe", 70), ("Sing", 5), ("Sing", 45), ("Run", 0), ("Run", 5), ("Run", 10), ("Run", 15))], 4)
if "scare" in sys.argv:
    strip_("scare", [(clips["Scare"]["poses"][f], tuple(EYE), tuple(np.array(clips["Scare"]["poses"][f].point("Head", HEAD + V(0, -.3, -.1)))), dict(lens=30, res=(420, 260), samples=8, lights=((.4, -2.7, 5.6, 28), (3, 3, 8, 200)), world=.08)) for f in (0, 5, 9, 12, 14, 16, 20, 30)], 4)
    strip_("scare2", [(clips["Scare"]["poses"][f], (11, -6, 6.5), (0, -.8, 5.2), dict(lens=40, res=(400, 420), samples=6, lights=Lg, world=.14)) for f in (0, 9, 16, 22)], 4)
# ---------------------------------------------------------------- out to the game
if "export" in sys.argv:
    arm = rig("CultistRig", sk, bones)
    for o in ALL.values(): m = o.modifiers.new("Armature", "ARMATURE"); m.object = arm; o.parent = arm
    actions(arm, sk, clips); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/SingingCultist.blend", compress=True)
    for n, o in SKINNED.items():  # one file for each skinned mesh, with only the bones that move it
        used = {g.index for g in o.vertex_groups}; have = {o.vertex_groups[g.group].name for v in o.data.vertices for g in v.groups if g.weight > 0}; need = set(have)
        for b in have:
            i = sk.parent[sk.i[b]]
            while i >= 0: need.add(sk.names[i]); i = sk.parent[i]
        sub = {k: v for k, v in bones.items() if k in need}; a = rig("Rig" + n, Skeleton(sub), sub); o.modifiers["Armature"].object = a; o.parent = a
        for g in [g for g in o.vertex_groups if g.name not in have]: o.vertex_groups.remove(g)
        print(n, "bones", len(sub)); fbx(a, o, f"{OUT}/export/Cultist{n}.fbx")
    solo(O["Mask"]); O["Jaw"].select_set(True)
    for n in ("Mask", "Jaw"): O[n].modifiers.clear(); O[n].parent = None
    bpy.ops.export_scene.fbx(filepath=f"{OUT}/export/CultistMask.fbx", use_selection=True, object_types={"MESH"}, apply_unit_scale=True, axis_forward="-Z", axis_up="Y", bake_anim=False, mesh_smooth_type="FACE", use_tspace=True, path_mode="COPY", embed_textures=True)
    small = {n: {**c, "poses": c["poses"][::c.get("every", 1)], "fps": FPS / c.get("every", 1)} for n, c in clips.items()}; path = f"{OUT}/../../src/ReplicatedStorage/CultistClipData.luau"; clip_data(sk, small, path, "SingingCultist/source/anim.py")
    s = open(path).read().replace("assets/WatcherDemon/source (SingingCultist", "assets/(SingingCultist")
    for n, c in small.items(): s = s.replace(f"\t\t{n} = {{ frames", f"\t\t{n} = {{ fps = {c['fps']:g}, frames")
    open(path, "w", newline="\n").write(s); print("clip data", len(s)); assert len(s) < 199000
