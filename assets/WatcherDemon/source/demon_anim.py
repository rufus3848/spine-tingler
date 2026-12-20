"""The Demon's clips: `python3 demon_anim.py [draft]`. Writes Demon.blend (real actions), the FBX and DemonClipData.luau."""
from demon import *
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
TAU = 2 * math.pi
def n1(t, s): return math.sin(t * 1.7 + s * 5.1) * 0.5 + math.sin(t * 2.9 + s * 9.7) * 0.3 + math.sin(t * 5.3 + s * 3.3) * 0.2
def key(t, *ks):
    T = [k[0] for k in ks]; i = int(np.clip(np.searchsorted(T, t) - 1, 0, len(ks) - 2)); a, b = ks[i], ks[i + 1]
    u = float(np.clip((t - a[0]) / (b[0] - a[0]), 0, 1)); e = b[2] if len(b) > 2 else "s"
    u = {"s": u * u * (3 - 2 * u), "in": u ** 3, "out": 1 - (1 - u) ** 3, "l": u, "snap": min(1, u * 3) ** 0.5}[e]
    return a[1] + (b[1] - a[1]) * u

def man(root=(0, 0, 0), hips=(0, 0, 0), spine=(0, 0, 0), chest=(0, 0, 0), neck=(0, 0, 0), head=(0, 0, 0), jaw=0, feet=None, toe=(0, 0), armL=(0, 0, 0), foreL=0, armR=(0, 0, 0), foreR=0, blade=(0, 0, 0), hand=(0, 0, 0), curl=12, spread=3, t=0, jit=0, clav=(0, 0)):
    """one pose. arms: (raise forward, out sideways, twist) in degrees; fore = elbow bend; feet = where both ankles go"""
    p = sk.pose(); p.root = V(*root)
    for n, a in (("Hips", hips), ("Spine", spine), ("Chest", chest), ("Neck", neck), ("Head", head)): p.set(n, E(*a))
    p.set("Jaw", E(jaw))
    p.set("ClavL", E(0, 0, -clav[0])); p.set("ClavR", E(0, 0, clav[1]))
    p.set("UpperL", E(-armL[0], armL[2], armL[1])); p.set("ForeL", E(-foreL)); p.set("HandL", E(*hand))
    p.set("UpperR", E(-armR[0], -armR[2], -armR[1])); p.set("ForeR", E(-foreR)); p.set("Blade", E(*blade))
    for k in range(4):
        j = jit * n1(t * 11, k); p.set(f"F{k}a", E(-curl * 0.6 + j, 0, (k - 1.5) * spread)); p.set(f"F{k}b", E(-curl + 1.5 * j))
    p.set("Ta", E(-curl * 0.4, -curl * 0.3)); p.set("Tb", E(-curl * 0.6))
    for i, s in enumerate("LR"):
        a = ANK[s] if feet is None else V(*feet[i]); p.ik("Thigh" + s, "Shin" + s, a, (0.25 if s == "L" else -0.25, -1, 0.1)); p.flat("Foot" + s, E(toe[i]))
    return p
clips = {}
def clip(name, n, fn, loop=False): clips[name] = dict(poses=[fn(i / FPS) for i in range(n)], loop=loop)
FL, FR = ANK["L"], ANK["R"]
def tick(t, *at): return sum(math.exp(-((t - a) / 0.035) ** 2) * (1 if i % 2 == 0 else -1) for i, a in enumerate(at))

def idle(t):  # breathing like something that has been running for a hundred years
    w = TAU / 3; b, c = math.sin(t * w), math.sin(t * w - 0.8); k = tick(t, 0.9, 0.98, 2.2)
    return man(root=(0.03 * math.sin(t * w + 1), 0.05, -0.32 + 0.04 * b), hips=(14, 0, 2), spine=(13 + 2 * b, 4, 0), chest=(12 + 4 * c, 0, 0), neck=(-14 - 3 * c, 0, 0), head=(-20 + 5 * k, 5 * k, 9 + 10 * k), jaw=8 + 6 * c,
               feet=(FL + V(0.05, 0.1, 0), FR + V(-0.1, -0.35, 0)), armL=(14 + 3 * c, 5, 0), foreL=26 + 4 * b, armR=(2 + 2 * c, 8, 0), foreR=8, blade=(6 * k, 0, 0), curl=18 + 8 * c, t=t, jit=2)
clip("Idle", 90, idle, True)

def watch(t):  # dead still, too upright, the head hanging over on one side. Then it isn't
    w = TAU / 3; b = math.sin(t * w); tilt = key(t, (0, 22), (1.0, 23), (1.07, -16, "snap"), (2.1, -15), (2.18, 22, "snap"), (3.0, 22)); k = tick(t, 1.02, 2.13)
    return man(root=(0, 0, -0.05), hips=(2, 0, 0), spine=(3 + b, 0, 0), chest=(5 + 1.5 * b, 0, 0), neck=(6, 0, tilt * 0.4), head=(2, 3 * k, tilt), jaw=2 + 3 * abs(k), armL=(2, 2 + b, 0), foreL=6, armR=(2, 3, 0), foreR=4, curl=8 + 22 * max(0, math.sin(t * w * 2)) ** 4, t=t, jit=1)
clip("Watch", 90, watch, True)

def scream(t):  # the five seconds. It looks at them; it fills its lungs; and then it does not stop, harder and harder, until it goes
    inh = key(t, (0, 0), (0.35, 0), (0.95, 1, "out"), (1.12, 0, "in"), (5, 0)); sc = float(sm(0.98, 1.12, t) * (1 - sm(4.62, 4.75, t))); hard = 0.55 + 0.45 * float(sm(1.2, 4.2, t))
    coil = float(sm(4.6, 4.82, t)); s = sc * hard; f = lambda k, r=26: n1(t * r, k) * s; wave = math.sin(t * 5.2) * s
    return man(root=(0.07 * f(1), 0.12 * inh - 0.15 * sc + 0.05 * f(2) + 0.25 * coil, -0.12 - 0.22 * inh - 0.42 * sc * hard - 0.75 * coil + 0.05 * f(3)),
               hips=(6 + 10 * inh + 20 * s + 26 * coil, 5 * wave, 0), spine=(5 + 12 * inh + 6 * s + 14 * coil + 4 * f(4), 8 * wave, 5 * f(5)), chest=(6 + 14 * inh - 14 * s + 10 * coil + 5 * f(6), 6 * wave, 6 * f(7)),
               neck=(8 + 16 * inh - 24 * s - 22 * coil + 8 * f(8), 8 * f(9), 8 * f(10)), head=(4 + 16 * inh - 20 * s - 26 * coil + 10 * f(11, 33), 13 * f(12, 30), key(t, (0, 22), (0.4, 24), (0.48, -10, "snap"), (5, 0)) + 16 * f(13, 34)),
               jaw=3 + 8 * inh + 52 * sc * (0.8 + 0.2 * hard) + 5 * f(14, 40) + 14 * coil, feet=(FL + V(0.22 * sc, 0.15 + 0.25 * coil, 0), FR + V(-0.2 * sc, -0.35 - 0.2 * coil, 0)),
               armL=(8 - 20 * inh + 26 * s + 8 * f(15) - 20 * coil, 6 + 40 * s, 0), foreL=10 + 34 * s + 20 * inh + 20 * coil, armR=(6 - 26 * inh + 12 * s + 6 * f(16) - 34 * coil, 6 + 44 * s * (0.6 + 0.4 * hard), 0), foreR=6 + 18 * s, blade=(-10 * s + 7 * f(17, 38), 0, -10 * s),
               hand=(-25 * s, 0, 0), curl=10 + 26 * inh + 18 * s, spread=3 + 15 * s, t=t, jit=10 * s, clav=(8 * s, 8 * s))
clip("Scream", 150, scream)

def gait(u, reach, stance, lift, width, push=0.0):
    """where one ankle is at phase u: planted and carried back under it, then swung through. reach = studs of travel while planted"""
    u %= 1.0
    if u < stance:
        k = u / stance; return V(0, -reach * 0.48 + reach * k, 0.30 + push * k ** 6), 0 + 34 * k ** 4
    k = (u - stance) / (1 - stance); e = k * k * (3 - 2 * k); return V(0, reach * 0.52 - reach * e * 1.0 - 0.35 * math.sin(k * math.pi), 0.30 + push * (1 - k) ** 2 + lift * math.sin(k * math.pi) ** 0.8), 34 * (1 - k) ** 2 + 46 * math.sin(k * math.pi) - 14 * k ** 3
RUN_STRIDE, STALK_STRIDE = 15.0, 5.2  # studs covered by one whole cycle (two steps): CreatureRig plays them by distance
def run(press):
    def fn(t):
        N = 18 / FPS; u = t / N; w = TAU * u; st = 0.21; (a, ta), (b, tb) = gait(u, RUN_STRIDE * st, st, 1.05, 0), gait(u + 0.5, RUN_STRIDE * st, st, 1.05, 0)
        a = a + V(0.28, 0.1, 0); b = b + V(-0.28, 0.1, 0); sw = math.sin(w); bob = math.cos(2 * w + 0.5); sn = math.sin(w * 3 + 1)
        if press:  # within reach: the claw out at them, the blade up and ready
            arms = dict(armL=(92 + 10 * sw, 8 + 5 * bob, 0), foreL=16 + 14 * max(0, sw), armR=(-30 + 8 * sw, 34 + 4 * bob, 0), foreR=58 + 6 * bob, blade=(-18 + 6 * sn, 0, -10), curl=6 + 16 * max(0, -sw), spread=15, hand=(-30, 0, 0))
        else:
            arms = dict(armL=(-34 * sw + 20, 14, 0), foreL=44 - 16 * sw, armR=(-34 + 12 * sw, 22 + 5 * bob, 0), foreR=10 + 4 * bob, blade=(-16 + 6 * sn, 0, -6), curl=22, spread=8)
        return man(root=(0.07 * sw, 0, -0.62 + 0.16 * bob), hips=(30 + 3 * bob, 9 * sw, 4 * sw), spine=(17 + 5 * bob, -8 * sw, 0), chest=(13 + 4 * bob, -10 * sw, -4 * sw), neck=(-27 - 4 * bob, 4 * sw, 0), head=(-31 - 3 * bob + 3 * sn, 3 * sw, 7 * sw + 5 * sn),
                   jaw=(34 if press else 20) + 8 * bob, feet=(a, b), toe=(ta, tb), t=t, jit=3, **arms)
    return fn
clip("Run", 18, run(False), True); clip("Press", 18, run(True), True)

def stalk(t):  # slow, low, each foot set down like it doesn't want to be heard, the blade trailing
    N = 48 / FPS; u = t / N; w = TAU * u; st = 0.62; (a, ta), (b, tb) = gait(u, STALK_STRIDE * st * 0.9, st, 0.42, 0), gait(u + 0.5, STALK_STRIDE * st * 0.9, st, 0.42, 0)
    a = a + V(0.34, 0.1, 0); b = b + V(-0.34, 0.1, 0); sw = math.sin(w); c = math.cos(2 * w)
    return man(root=(0.12 * sw, 0, -0.62 + 0.06 * c), hips=(20, 7 * sw, 4 * sw), spine=(17, -5 * sw, 0), chest=(16 + 2 * c, -6 * sw, 0), neck=(-22, 0, 0), head=(-26 + 2 * c, 14 * math.sin(w + 0.6), 14 * math.sin(w * 1 + 2)), jaw=10 + 5 * c, feet=(a, b), toe=(ta * 0.5, tb * 0.5),
               armL=(34 - 12 * sw, 8, 0), foreL=52 + 8 * sw, armR=(-14 + 8 * sw, 12, 0), foreR=6, blade=(4 * c, 0, 0), curl=30 + 14 * sw, spread=7, t=t, jit=3)
clip("Stalk", 48, stalk, True)

def turn(t):  # it whips round: the head first, the shoulders after it, the feet last (the game turns the root with it)
    k = key(t, (0, 0), (0.1, 1, "out"), (0.5, 0)); d = key(t, (0, 0), (0.16, 1, "out"), (0.5, 0)); s = math.sin(min(1, t / 0.45) * math.pi)
    return man(root=(0, 0, -0.3 - 0.35 * s), hips=(16, -22 * d, 0), spine=(14, 22 * d, 0), chest=(12, 30 * k, 8 * k), neck=(-12, 26 * k, 0), head=(-20, 34 * k, 18 * k), jaw=12 + 24 * s, feet=(FL + V(0.15, -0.4 * s, 0.3 * s), FR + V(-0.15, 0.35 * s, 0)), armL=(20 + 26 * s, 12 + 24 * s, 0), foreL=40, armR=(-16 * s, 10 + 48 * s, 0), foreR=12, curl=24, spread=8)
clip("Turn", 16, turn)

def attack(t):  # what everyone else sees when it catches someone: wound up, then straight down through them
    w = key(t, (0, 0), (0.26, 1, "out"), (0.34, 1), (0.43, 0, "in"), (1, 0)); s = key(t, (0, 0), (0.34, 0), (0.43, 1, "in"), (0.6, 0.94), (0.97, 0.25))
    return man(root=(0, -0.2 - 0.9 * s + 0.2 * w, -0.3 - 0.5 * s), hips=(10 + 24 * s - 8 * w, 18 * w - 16 * s, 0), spine=(8 + 24 * s - 10 * w, 12 * w - 12 * s, 0), chest=(6 + 22 * s - 12 * w, 16 * w - 20 * s, 6 * w), neck=(-12 - 14 * s, 0, 0), head=(-12 - 22 * s, 0, 14 * w), jaw=26 + 26 * w + 12 * s,
               feet=(FL + V(0.12, -0.75 * s, 0), FR + V(-0.2, 0.5, 0)), armL=(58 * w + 46 * s, 18, 0), foreL=40 - 20 * s, armR=(152 * w + 62 * s, 14 * w - 8 * s, 0), foreR=44 * w + 6 * s, blade=(-34 * w + 16 * s, 0, 0), curl=10, spread=14)
clip("Attack", 30, attack)

def appear(t):  # it was folded up on the floor behind them the whole time
    k = key(t, (0, 1), (0.22, 0.96), (0.5, -0.06, "out"), (0.8, 0)); h = key(t, (0, 1), (0.44, 1), (0.54, -0.35, "snap"), (0.8, 0)); m = max(k, 0)
    return man(root=(0, 0.1 * m, -0.05 - 2.1 * m), hips=(2 + 46 * m, 0, 0), spine=(3 + 34 * m, 10 * m, 0), chest=(5 + 30 * m, 0, -8 * m), neck=(6 + 24 * h, 0, 9), head=(2 + 30 * h, 0, 22 * (1 - m) + 40 * h), jaw=2 + 30 * max(0, -h * 2), feet=(FL + V(0.25 * m, 0.1 * m, 0), FR + V(-0.25 * m, -0.5 * m, 0)), armL=(2 + 40 * m, 2 + 20 * m, 0), foreL=6 + 70 * m, armR=(2 + 30 * m, 3 + 34 * m, 0), foreR=4 + 40 * m, curl=8 + 30 * m, t=t, jit=4 * m)
clip("Appear", 24, appear)

def vanish(t):  # something drags it back down into the dark
    k = key(t, (0, 0), (0.18, -0.12, "out"), (1.25, 1, "in")); m = max(k, 0); s = float(sm(0.05, 0.2, t)); f = lambda q: n1(t * 24, q) * s * (1 - 0.5 * m)
    return man(root=(0.05 * f(1), 1.5 * m, -0.3 - 2.5 * m), hips=(8 - 22 * m, 0, 0), spine=(8 - 20 * m + 6 * f(2), 10 * f(3), 0), chest=(6 - 24 * m + 6 * f(4), 10 * f(5), 8 * f(6)), neck=(-10 - 16 * m, 10 * f(7), 0), head=(-14 - 18 * m + 12 * f(8), 16 * f(9), 20 * f(10)), jaw=20 + 36 * s, feet=(FL + V(0.2, -0.6 * m, 0), FR + V(-0.2, -0.9 * m, 0)),
               armL=(24 + 84 * m, 12 + 10 * f(11), 0), foreL=26 - 10 * m, armR=(-10 + 70 * m, 30, 0), foreR=20, curl=10 + 34 * m, spread=14, t=t, jit=9 * s)
clip("Vanish", 40, vanish)

# the jumpscare. Your eyes are 6 studs in front of where it stands, 4.9 up. It drops out of sight, comes up from under you
# into your face, screams there, rears back with the blade up, and brings it down. The strike lands at 1.10 s
def scare(t):
    up = key(t, (0, 0), (0.12, 0), (0.25, 1, "in"), (2, 1)); low = key(t, (0, 0.5), (0.09, 1, "out"), (0.14, 1), (0.27, 0, "out"), (2, 0)); near = up * (1 - key(t, (0, 0), (0.78, 0), (0.94, 1, "out"), (1.02, 1), (1.12, 0.12, "in"), (1.24, -0.05, "in"), (2, -0.05)))
    scr = float(sm(0.2, 0.27, t)); back = key(t, (0, 0), (0.76, 0), (0.94, 1, "out"), (1.03, 1), (1.10, 0, "in"), (2, 0)); cut = key(t, (0, 0), (1.03, 0), (1.10, 1, "in"), (2, 1)); bite = float(sm(1.16, 1.3, t)); g = scr * (1 - 0.6 * back) * (1 - 0.8 * bite); f = lambda q, r=25: n1(t * r, q) * g
    p = man(hips=(24 * up + 34 * low - 10 * back + 14 * cut, 14 * back - 18 * cut, 0), spine=(14 * up + 26 * low - 14 * back + 14 * cut + 6 * f(1), 10 * back - 14 * cut + 7 * f(2), 6 * f(3)), chest=(6 + 20 * low - 12 * back + 10 * cut + 7 * f(4), 12 * back - 16 * cut + 9 * f(5), 7 * f(6)),
            neck=(-20 * up - 10 * low + 8 * f(7), 11 * f(8), -14 * low), head=(-20 * up - 30 * low + 11 * f(9, 33) + 4 * back - 30 * scr * (1 - back) * (1 - 0.6 * cut) - 34 * bite, 19 * f(10, 31), -30 * low + 26 * f(11, 35) + 14 * back), jaw=10 + 56 * scr + 8 * f(12, 41) - 30 * back * (1 - cut) + 6 * cut + 12 * bite,
            armL=(30 + 66 * up - 20 * back, 24 + 12 * up + 8 * f(13), 0), foreL=60 - 34 * up + 24 * back, hand=(-40 * up, 0, -20 * up), armR=(-20 + 30 * up + 138 * back + 62 * cut, 40 - 16 * back - 46 * cut, 0), foreR=30 + 34 * back - 14 * cut, blade=(-30 * back - 30 * cut, 0, -14 * cut), curl=14 + 22 * float(sm(0.26, 0.4, t)), spread=16, t=t, jit=10 * g)
    face0 = SKU + V(0, -0.5, -0.08); face = V(0.09 * f(14), -0.72 - 4.3 * near + 0.08 * f(15) - 0.35 * bite, 5.75 - 2.6 * low - 0.78 * up * (1 - 0.9 * low) + 0.5 * back + 0.07 * f(16) + 0.1 * bite)
    p.root = face - p.point("Head", face0); d = p.root
    for i, s in enumerate("LR"):
        x = 1 if s == "L" else -1; h = p.point("Thigh" + s, HIP[s]); a = V(x * 0.55, h[1] * 0.55 + 0.35 + 0.5 * x, 0.3); a = h + (a - h) * min(1, 2.75 / np.linalg.norm(a - h)); p.ik("Thigh" + s, "Shin" + s, a, (x * 0.3, -1, 0.1)); p.flat("Foot" + s, E(12))
    return p
clip("Scare", 48, scare)

for n, c in clips.items():
    J = np.array([p.L for p in c["poses"]]); assert np.isfinite(J).all(), n; Q = c["poses"] + (c["poses"][:1] if c.get("loop") else [])
    st, b = max((np.linalg.norm(rvec(a.L[b].T @ q.L[b])), sk.names[b]) for a, q in zip(Q, Q[1:]) for b in range(len(sk.names))); print(n, len(c["poses"]), "biggest step %.2f rad (%s)" % (st, b)); assert st < 1.9, (n, st, b)
    if c.get("loop"):  # feet never under the floor, and the loop closes
        assert min(p.point("Foot" + s, TOE[s])[2] for p in c["poses"] for s in "LR") > -0.35, n

def still(clip, f, path, eye, at, **kw):
    p = clips[clip]["poses"][f]; o = whole.copy(); o.data = whole.data.copy(); o.modifiers.clear(); o.parent = None; bpy.context.collection.objects.link(o)
    o.data.vertices.foreach_set("co", deform(whole, sk, p).ravel()); o.data.update(); eyes([p.point("Head", e) for e in EYES]); shot(o, path, eye, at, **kw); bpy.data.objects.remove(o)
if __name__ == "__main__":
    if DRAFT:
        L3 = ((4, -6, 8, 2600), (-5, -3, 5, 900), (0, 6, 7, 1600)); G = []
        for c, fs in (("Idle", (0,)), ("Watch", (0, 40)), ("Scream", (27, 45, 120, 145)), ("Run", (0, 4, 9, 13)), ("Press", (2,)), ("Stalk", (0, 24)), ("Turn", (5,)), ("Attack", (9, 13)), ("Appear", (3, 12)), ("Vanish", (14, 30)), ("Scare", (4, 10, 28, 34))):
            for f in fs:
                still(c, f, "/tmp/s.jpg", (8, -10, 4.6), (0, -0.4, 3.0), lens=42, res=(300, 330), samples=5, lights=L3, world=0.45); im = cv2.imread("/tmp/s.jpg"); cv2.putText(im, f"{c} {f}", (6, 18), 0, 0.5, (255, 255, 255), 1); G.append(im)
        while len(G) % 9: G.append(np.zeros_like(G[0]))
        cv2.imwrite("/tmp/da.jpg", np.vstack([np.hstack(G[i:i + 9]) for i in range(0, len(G), 9)])); row = []
        for f in (3, 7, 10, 18, 22, 29, 31, 32, 33, 38):
            still("Scare", f, "/tmp/s.jpg", (0, -6, 4.9), (0, 0, 4.9), lens=24, res=(400, 280), samples=8, world=0.12, lights=((0.3, -5.6, 4.3, 45), (3, 3, 7, 500))); row.append(cv2.imread("/tmp/s.jpg"))
        cv2.imwrite("/tmp/db.jpg", np.vstack([np.hstack(row[:5]), np.hstack(row[5:])]))
    else:
        actions(arm, sk, clips); eyes(EYES); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/Demon.blend", compress=True); eyes([]); fbx(arm, whole, f"{OUT}/export/Demon.fbx")
        clip_data(sk, clips, f"{OUT}/../../src/ReplicatedStorage/DemonClipData.luau", "demon_anim.py")
