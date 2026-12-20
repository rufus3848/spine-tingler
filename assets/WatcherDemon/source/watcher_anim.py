"""The Watcher's clips: `python3 watcher_anim.py [draft]`. Writes Watcher.blend (real actions), the FBX and WatcherClipData.luau."""
from watcher import *

def n1(t, s):  # smooth noise, about -1..1
    return math.sin(t * 1.7 + s * 5.1) * 0.5 + math.sin(t * 2.9 + s * 9.7) * 0.3 + math.sin(t * 5.3 + s * 3.3) * 0.2
def key(t, *ks):
    """eased between (time, value) keys"""
    T = [k[0] for k in ks]; i = int(np.clip(np.searchsorted(T, t) - 1, 0, len(ks) - 2)); a, b = ks[i], ks[i + 1]
    u = float(np.clip((t - a[0]) / (b[0] - a[0]), 0, 1)); e = b[2] if len(b) > 2 else "s"
    u = {"s": u * u * (3 - 2 * u), "in": u ** 3, "out": 1 - (1 - u) ** 3, "l": u, "snap": min(1, u * 3) ** 0.5}[e]
    return np.asarray(a[1], float) + (np.asarray(b[1], float) - np.asarray(a[1], float)) * u
def keep(x, pose):
    """cloth stays out of the body"""
    q = x - pose.root; q[:, 1] -= 0.1; z = q[:, 2]; r = np.interp(z, [0, 1.6, 2.4, 3.6, 5, 5.8], [0.3, 0.5, 1.0, 1.1, 0.85, 0.4])
    l = np.sqrt((q[:, 0] / 1.1) ** 2 + q[:, 1] ** 2); f = np.where((l < r) & (z < 6.2), r / np.maximum(l, 1e-3), 1.0)
    q[:, 0] *= f; q[:, 1] *= f; q[:, 1] += 0.1; return q + pose.root
CHAINS = [[f"Robe{k}_{j}" for j in range(2)] for k in range(NR)] + [[f"Cape{k}_{j}" for j in range(3)] for k in range(NC)]
LATE = [[f"Str{k}_{j}" for j in range(3)] for k in range(10)]  # (these hang off the cape: simulated once it is)
def cloth_on(poses, loop, wind=None, gravity=26, stiff=60, drag=2.6):
    simulate(sk, poses, CHAINS, loop=loop, warm=45, keep=keep, wind=wind, gravity=gravity, stiff=stiff, drag=drag)
    simulate(sk, poses, LATE, loop=loop, warm=45, wind=wind, gravity=gravity * 1.5, stiff=stiff * 0.35, drag=drag * 0.8)
    for b in [sk.i[n] for ch in CHAINS + LATE for n in ch]:  # rags crushed against the floor can flip over: never faster than this
        for a, q in zip(poses, poses[1:]):
            w = rvec(a.L[b].T @ q.L[b]); l = np.linalg.norm(w)
            if l > 0.8:
                q.L[b] = a.L[b] @ rodr(w * 0.8 / l)
def fingers(p, s, curl, spread=0.0, t=0.0, jitter=0.0):
    x = 1 if s == "L" else -1
    for k in range(4):
        j = jitter * n1(t * 9, k + (4 if x > 0 else 0))
        p.set(f"F{k}a{s}", E(-curl * 0.6 + j, 0, (k - 1.5) * spread * 1.0)); p.set(f"F{k}b{s}", E(-curl + j * 1.5))
def hands(p, s, at, pole=(0, 1, -0.4)):
    p.ik("Upper" + s, "Fore" + s, at, pole)
wrist = {s: ARM[s][2] for s in "LR"}

def standing(t, breath=1.0):
    """all but still. It breathes, and something under there isn't quite right"""
    p = sk.pose(); b = math.sin(t * TAU / 4) * breath; b2 = math.sin(t * TAU / 4 - 0.7) * breath
    p.set("Spine", E(1.1 * b, 0, 0.6 * math.sin(t * TAU / 4 + 1))); p.set("Chest", E(1.6 * b2)); p.set("Neck", E(-1.2 * b, 0, 0))
    tick = math.exp(-((t - 1.35) / 0.035) ** 2) * 1.0 + math.exp(-((t - 1.47) / 0.03) ** 2) * -0.7 + math.exp(-((t - 3.1) / 0.04) ** 2) * 0.8
    lean = float(key(t, (0, 4), (1.3, 4), (1.42, 11, "snap"), (3.0, 11), (3.12, 4, "snap"), (4.0, 4)))
    p.set("Head", E(-1.5 * b2 + 3 * tick, 2 * tick, lean + 5 * tick))
    for s, x in (("L", 1), ("R", -1)):
        hands(p, s, wrist[s] + V(0.02 * math.sin(t * TAU / 4 + x), 0.02 * b, 0.04 * b2)); fingers(p, s, 8 + 6 * b2, 2, t, 2 + 7 * abs(tick))
    for s in "LR": p.set("Leg" + s, E(-0.6 * b))
    return p
clips = {}

idle = [standing(i / FPS) for i in range(120)]
cloth_on(idle, True, wind=lambda t, ph, x: np.stack([np.sin(t * TAU / 4 * 1 + ph + x[:, 2]) * 0.9, np.cos(t * TAU / 4 * 2 + ph * 1.3 + x[:, 2] * 1.4) * 0.8, np.sin(t * TAU / 4 * 3 + ph + 0 * x[:, 0]) * 0.35], -1))
clips["Watch"] = dict(poses=idle, loop=True)

ap = []  # it unfolds out of the dark: a heap of rags, then suddenly all of it, and the head comes up last
for i in range(21):
    t = i / FPS; p = standing(0)
    k = float(key(t, (0, 1), (0.10, 0.9), (0.30, -0.08, "out"), (0.45, 0.02), (0.70, 0)))
    p.root = V(0, 0.5 * k, -0.9 * max(k, 0)); p.set("Hips", E(26 * k, 12 * k)); p.set("Spine", E(34 * k)); p.set("Chest", E(30 * k, 0, -14 * k))
    h = float(key(t, (0, 1), (0.36, 1.0), (0.44, -0.22, "snap"), (0.52, 0.06), (0.70, 0)))
    p.set("Neck", E(26 * h)); p.set("Head", E(34 * h, 0, 4 - 28 * h))
    for s, x in (("L", 1), ("R", -1)):
        hands(p, s, wrist[s] + V(-0.35 * x * k, -0.2 * k, 0.5 * max(k, 0) - 0.9 * max(k, 0))); fingers(p, s, 8 + 40 * max(k, 0), 2)
    ap.append(p)
cloth_on(ap, False, stiff=110, drag=5, gravity=34)
clips["Appear"] = dict(poses=ap)

# the jumpscare. It stands 6.5 studs from your eyes. The head breaks sideways, then it is simply there: the hands come
# round both sides of your view, the head thrashes, and it goes over you
sc = []
for i in range(40):
    t = i / FPS; p = standing(0)
    crack = float(key(t, (0, 0), (0.07, 1, "snap"), (0.17, 1), (0.24, -0.6, "snap"), (0.33, 0.35), (1.0, 0.2), (1.34, 0)))
    go = float(key(t, (0, 0), (0.10, -0.06, "out"), (0.17, -0.07), (0.265, 0.93, "in"), (0.36, 1.0, "out"), (0.80, 1.01), (0.97, 1.1, "in"), (1.34, 1.12)))
    hold = float(sm(0.25, 0.32, t)); over = float(sm(0.80, 1.0, t)); shake = hold * (1 - 0.6 * over)
    f = lambda s, r=23: n1(t * r, s) * shake
    p.set("Hips", E(16 * go - 8 * hold, 0, 5 * crack)); p.set("Spine", E(10 * go + 4 * f(3) + 14 * over, 7 * f(4), 7 * f(5))); p.set("Chest", E(-6 * hold + 6 * f(6) + 10 * over, 9 * f(7), -8 * crack))
    p.set("Neck", E(-16 * hold + 9 * f(8) + 10 * over, 12 * f(9), 20 * crack)); p.set("Head", E(-10 * hold + 13 * f(10, 31) + 8 * over, 17 * f(11, 29), 46 * crack + 24 * f(12, 33)))
    # the root goes wherever puts the face on its path: from where it stood to a hand's breadth from your eyes (6.5 away, 4.9 up)
    face = V(0.12 * f(1), -0.82 - 4.42 * go + 0.10 * f(2), 6.1 - 0.95 * hold - 0.5 * math.exp(-((t - 0.16) / 0.06) ** 2) + 0.25 * over + 0.06 * f(20))
    p.root = face - p.point("Head", V(0, -0.82, 6.1))
    for s, x in (("L", 1), ("R", -1)): p.set("Leg" + s, E(34 * go + 4 * f(21 + x), 0, 0))
    R, T = p.world(); c = R[sk.i["Chest"]] @ V(0, -0.1, 5.2) + T[sk.i["Chest"]]
    for s, x in (("L", 1), ("R", -1)):
        rest = wrist[s] + p.root
        up = c + V(x * (1.5 - 0.35 * hold - 0.2 * over), -1.9 - 1.1 * hold, 0.35 - 0.35 * hold + 0.5 * math.sin(min(t, 0.3) / 0.3 * math.pi)) + V(0.12 * f(13 + x), 0.12 * f(15 + x), 0.14 * f(17 + x))
        w = float(sm(0.13, 0.25, t)); hands(p, s, rest * (1 - w) + up * w, (x * 0.8, 0.6, -0.5 - 0.6 * w))
        p.set("Hand" + s, E(-70 * w + 10 * f(19 + x), 0, -16 * x * w)); fingers(p, s, 8 + w * (34 * float(key(t, (0, -0.6), (0.26, -0.6), (0.42, 1, "out"), (1.34, 1.4))) - 6), 2 + 15 * w, t, 9 * shake)
    sc.append(p)
cloth_on(sc, False, stiff=85, drag=3.6, gravity=44)
clips["Scare"] = dict(poses=sc)

va = []  # it lets you go: it folds away backwards into the dark
for i in range(30):
    t = i / FPS; p = standing(0); k = float(key(t, (0, 0), (0.12, -0.05), (0.95, 1, "in"))); h = float(key(t, (0, 0), (0.22, 1, "out"), (1.0, 1)))
    p.root = V(0, 2.4 * k, -1.7 * max(k, 0)); p.set("Hips", E(20 * k)); p.set("Spine", E(26 * k)); p.set("Chest", E(22 * k, 0, 10 * k)); p.set("Neck", E(-6 * h + 18 * k)); p.set("Head", E(-8 * h + 20 * k, 0, 4 + 16 * h))
    for s, x in (("L", 1), ("R", -1)):
        hands(p, s, wrist[s] + p.root * V(1, 1, 0.55) + V(-0.4 * x * max(k, 0), 0, 0.3 * k)); fingers(p, s, 8 + 50 * max(k, 0), 2)
    va.append(p)
cloth_on(va, False, stiff=40)
clips["Vanish"] = dict(poses=va)

for n, c in clips.items():  # nothing may fly apart: every joint is finite and turns less than about 1.9 rad a frame
    J = np.array([[rvec(L) for L in p.L] for p in c["poses"]]); assert np.isfinite(J).all(), n
    st = max(np.linalg.norm(rvec(a.L[b].T @ q.L[b])) for a, q in zip(c["poses"], c["poses"][1:]) for b in range(len(sk.names))); print(n, sk.names[int(max(range(len(sk.names)), key=lambda b: max(np.linalg.norm(rvec(a.L[b].T @ q.L[b])) for a, q in zip(c['poses'], c['poses'][1:]))))], len(c["poses"]), "biggest step %.2f rad" % st); assert st < 2.2, (n, st)

def still(clip, f, path, eye, at, **kw):
    p = clips[clip]["poses"][f]; o = whole.copy(); o.data = whole.data.copy(); o.modifiers.clear(); o.parent = None; bpy.context.collection.objects.link(o)
    o.data.vertices.foreach_set("co", deform(whole, sk, p).ravel()); o.data.update()
    eyes([p.point("Head", e) for e in EYES]); shot(o, path, eye, at, **kw); bpy.data.objects.remove(o)
if __name__ == "__main__":
    if "sheet" in sys.argv or DRAFT:
        R = []
        for c, fs in (("Appear", (2, 7, 10, 14)), ("Scare", (4, 6, 8, 10)), ("Scare", (14, 22, 28, 36)), ("Vanish", (4, 12, 19, 26))):
            row = []
            for f in fs:
                still(c, f, "/tmp/s.jpg", (6.5, -11, 4.6), (0, -0.8, 3.4), lens=40, res=(330, 380), samples=6, world=0.14); row.append(cv2.imread("/tmp/s.jpg"))
            R.append(np.hstack(row))
        cv2.imwrite("/tmp/wa.jpg", np.vstack([np.hstack(R[:2]), np.hstack(R[2:])]))
        row = []
        for f in (0, 5, 7, 9, 14, 24, 30):  # what the player sees
            still("Scare", f, "/tmp/s.jpg", (0, -6.5, 4.9), (0, 0, 5.2), lens=26, res=(400, 300), samples=8, world=0.05, lights=((0.4, -6.6, 5.6, 60), (3, 3, 7, 300))); row.append(cv2.imread("/tmp/s.jpg"))
        cv2.imwrite("/tmp/wb.jpg", np.vstack([np.hstack(row[:4]), np.hstack(row[4:] + [np.zeros_like(row[0])])]))
    if not DRAFT:
        actions(arm, sk, clips); eyes(EYES); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/Watcher.blend", compress=True)
        eyes([]); fbx(arm, whole, f"{OUT}/export/Watcher.fbx")
        clip_data(sk, clips, f"{OUT}/../../src/ReplicatedStorage/WatcherClipData.luau", "watcher_anim.py")
