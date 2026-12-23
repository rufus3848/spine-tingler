"""Asper's clips: `python3 asper_anim.py [draft]`. Writes Asper.blend (real actions), Asper.fbx and AsperClipData.
Poses are model space, facing -Y. The surface clips (Crawl, Climb, Ceiling) treat whatever he is on as the floor: the game turns him."""
from asper import *
C = Clips(); O = EYE
def man(root=(0, 0, 0), hips=(0, 0, 0), s1=(0, 0, 0), s2=(0, 0, 0), chest=(0, 0, 0), n1_=(0, 0, 0), n2_=(0, 0, 0), n3_=(0, 0, 0), head=(0, 0, 0), jaw=0, jaw2=0, jside=0, corner=0, pull=0, eyes=(0, 0, 0, 0), feet=None, toe=(0, 0), knee=(0.25, -0.25), kneeY=-1, kneeZ=0.1,
        armL=(0, 0, 0), foreL=0, armR=(0, 0, 0), foreR=0, hands=None, pole=((0.6, 0.8, 0.2), (-0.6, 0.8, 0.2)), palm=None, curl=12, spread=3, t=0, jit=0, clav=(0, 0), face=None):
    """one pose. arms (raise, out, twist) and fore (bend) in degrees, or `hands` = where the wrists go; `face` = where the middle of his face goes (moves the whole body)"""
    p = sk.pose(); p.root = V(*root)
    for n, a in (("Hips", hips), ("Spine1", s1), ("Spine2", s2), ("Chest", chest), ("Neck1", n1_), ("Neck2", n2_), ("Neck3", n3_), ("Head", head), ("Jaw", (jaw, jside, 0)), ("Jaw2", (jaw2, jside, 0))): p.set(n, E(*a))
    if face is not None: p.root = p.root + V(*face) - p.point("Head", O)
    for s, x, cl, a, f in (("L", 1, clav[0], armL, foreL), ("R", -1, clav[1], armR, foreR)):
        p.set("Clav" + s, E(0, 0, -x * cl)); p.set("Upper" + s, E(-a[0], x * a[2], x * a[1])); p.set("Fore" + s, E(-f)); p.set("Corner" + s, E(-corner, x * pull, 0))
        for k in range(4): j = jit * n1(t * 11, k + x); p.set(f"F{k}a{s}", E(0, 0, x * curl * 0.7 + j) @ E((k - 1.5) * spread)); p.set(f"F{k}b{s}", E(0, 0, x * curl + 1.5 * j))
        p.set("Thumb" + s, E(-curl * 0.3))
        if hands is not None and hands[0 if x > 0 else 1] is not None:
            p.ik("Upper" + s, "Fore" + s, hands[0 if x > 0 else 1], pole[0 if x > 0 else 1])
            if palm is not None: p.flat("Hand" + s, palm[0 if x > 0 else 1])
        a = ANK[s] if feet is None else V(*feet[0 if x > 0 else 1]); i = 0 if x > 0 else 1
        p.ik("Thigh" + s, "Shin" + s, a, (knee[i], kneeY, kneeZ)); p.flat("Foot" + s, E(toe[i]))
    p.set("EyeL", E(eyes[0], eyes[1])); p.set("EyeR", E(eyes[2], eyes[3])); return p
FL, FR = ANK["L"], ANK["R"]
S_ = dict(n1_=(38, 0, 0), n2_=(-6, 0, 0), n3_=(-46, 0, 0))  # his neck folded away in an S (it has more length in it than it should)
def stoop(k=1.0, b=0.0): return dict(root=(0, 0.1 * k, -0.42 * k), hips=(10 * k, 0, 0), s1=(8 * k + b, 0, 0), s2=(9 * k, 0, 0), chest=(8 * k + b, 0, 0), n1_=(26 * k, 0, 0), n2_=(-10 * k, 0, 0), n3_=(-30 * k, 0, 0))

# ------------------------------------------------------- while he is only in your head
def idle(t):  # breathing that doesn't match: the chest goes, then stops, then the throat
    b = max(0, math.sin(t * TAU / 4)) ** 2; c = max(0, math.sin(t * TAU / 4 - 1.4)) ** 3; q = stoop(1, 3 * b); q["chest"] = (8 + 5 * b, 0, 0)
    return man(**q, head=(-20 - 3 * c, 0, 6 + math.sin(t * TAU / 4)), jaw=2 + 5 * c, armL=(4 + b, 2, 0), foreL=8, armR=(2, 4 + b, 0), foreR=12, curl=14 + 5 * c, t=t, jit=0)
C.add("Idle", 4, idle, 10, True)
def walk(T, stride, st, lift, lag, k):
    def fn(t):
        u = t / T; w = TAU * u; (ya, za, a), (yb, zb, b) = step(u, stride * st, st, lift), step(u + lag, stride * st, st, lift); s = math.sin(w); c = math.cos(2 * w); q = stoop(k); q["hips"] = (10 * k, 6 * s, 5 * s); q["chest"] = (8 * k, -8 * s, -3 * s); q["root"] = (0.08 * s, 0.1, -0.44 * k - 0.05 * c)
        return man(**q, head=(-20 * k, 5 * s, 7 * math.sin(w - 0.9) + 8), jaw=3, feet=(FL + V(0, ya, za), FR + V(0, yb, zb)), toe=(30 * a, 30 * b), armL=(-7 * s, 2, 0), foreL=5, armR=(3 * s - 3, 3, 0), foreR=5 + 8 * max(0, s), curl=16, t=t)
    return fn
C.add("Walk", 1.6, walk(1.6, 4.2, 0.6, 0.28, 0.44, 1.0), 15, True)  # one leg always a little late
C.add("Slow", 2.8, walk(2.8, 2.6, 0.74, 0.5, 0.36, 1.12), 10, True)
def wrong(t):  # standing the way nothing stands: knees bowed, one shoulder by the ear, the head lying on it
    b = math.sin(t * TAU / 4); return man(root=(0.12, 0, -0.5), hips=(4, 0, -16), s1=(4, 0, 18), s2=(6, 0, 20 + b), chest=(8, 0, 14), n1_=(10, 0, -34), n2_=(0, 0, -30), n3_=(-10, 0, -34), head=(-6, 0, -22 + b), jaw=4 + b, feet=(FL + V(0.34, 0.1, 0), FR + V(0.12, -0.2, 0)), knee=(-0.7, 0.7), armL=(0, 26, 0), foreL=2, armR=(-14, 2, 0), foreR=-24, clav=(-22, 30), curl=6)
C.add("Wrong", 4, wrong, 10, True)
def tilt(t):  # the head goes over, past where a head stops, and keeps going
    a = key(t, (0, 6), (0.5, 8), (0.62, 48, "snap"), (1.1, 50), (1.22, 104, "snap"), (2.0, 110), (2.12, 6, "snap"), (2.5, 6)); q = stoop(1); q["n1_"] = (24, 0, a * 0.12); q["n2_"] = (-10, 0, a * 0.2); q["n3_"] = (-28, 0, a * 0.28); return man(**q, head=(-18, 0, a * 0.4), jaw=2 + a * 0.06, armL=(3, 2, 0), foreL=8, armR=(3, 3, 0), foreR=8, t=t)
C.add("Tilt", 2.5, tilt)
def near(t):  # within reach of you: gliding, knees hardly bending, hands coming up without being told
    T = 1.6; u = t / T; w = TAU * u; (ya, za, a), (yb, zb, b) = step(u, 1.6 * 0.7, 0.7, 0.1), step(u + 0.5, 1.6 * 0.7, 0.7, 0.1); s = math.sin(w); q = stoop(1.25); q["n1_"] = (52, 0, 0); q["n2_"] = (8, 0, 0); q["n3_"] = (-44, 0, 0)
    return man(**q, head=(-34, 0, 14 + 4 * s), jaw=12 + 4 * s, feet=(FL + V(0, ya, za), FR + V(0, yb, zb)), armL=(38 + 4 * s, 4, 0), foreL=70, armR=(30 - 4 * s, 6, 0), foreR=78, curl=30 + 10 * s, spread=8, t=t, jit=3)
C.add("Near", 1.6, near, 15, True)
def vanish(t):  # not a fade: he folds shut, straight down
    k = key(t, (0, 0), (0.1, -0.08, "out"), (0.7, 1, "in"), (0.8, 1)); m = max(0, k); return man(root=(0, 0.1, -0.42 - 1.95 * m), knee=(0.25 + m, -0.25 - m), kneeZ=0.1 + 1.4 * m, hips=(10 + 60 * m, 0, 0), s1=(8 + 40 * m, 0, 0), s2=(9 + 40 * m, 0, 0), chest=(8 + 34 * m, 0, 0), n1_=(26 + 20 * m, 0, 0), n2_=(-10 + 30 * m, 0, 0), n3_=(-30 + 40 * m, 0, 0), head=(-20 + 50 * m, 0, 30 * m), armL=(4 + 60 * m, 2 + 20 * m, 0), foreL=8 + 100 * m, armR=(2 + 70 * m, 4, 0), foreR=12 + 100 * m, curl=14 + 30 * m, feet=(FL + V(0.2 * m, 0, 0), FR + V(-0.2 * m, 0, 0)))
C.add("Vanish", 0.8, vanish, 20)

# ------------------------------------------------------- the six poses before a vision (3 s: still, then the body stops obeying)
def p_fold(t):  # he folds backwards at the waist until his face is upside down between his knees, looking at you
    k = key(t, (0, 0), (0.7, 0), (1.5, 0.55, "in"), (1.75, 0.5), (1.95, 1, "snap"), (3, 1.0)); return man(root=(0, -0.35 * k, -0.2 - 0.75 * k), hips=(6 - 58 * k, 0, 0), s1=(4 - 48 * k, 0, 0), s2=(4 - 46 * k, 0, 0), chest=(4 - 32 * k, 0, 0), n1_=(14 - 14 * k, 0, 0), n2_=(-6 + 4 * k, 0, 0), n3_=(-16 + 8 * k, 0, 0), head=(-8 + 14 * k, 0, 5), jaw=2 + 14 * k, feet=(FL + V(0.3 * k, -0.2 * k, 0), FR + V(-0.3 * k, -0.2 * k, 0)), armL=(4 - 120 * k, 4 + 14 * k, 0), foreL=8, armR=(4 - 100 * k, 4 + 22 * k, 0), foreR=8 - 20 * k, curl=14, spread=3 + 10 * k, t=t)
C.add("PoseFold", 3, p_fold)
def p_neck(t):  # the neck unfolds, joint by joint, longer than it can be, and brings the face down level with yours
    a, b, c = (key(t, (0, 0), (0.6 + d, 0), (0.95 + d, 1, "out"), (3, 1)) for d in (0, 0.35, 0.7)); w = math.sin(t * 9) * 1.5 * c
    return man(root=(0, 0.5 * a, -0.42 - 0.3 * c), hips=(10 + 16 * a, 0, 0), s1=(8 + 10 * a, 0, 0), s2=(9 + 8 * b, 0, 0), chest=(8 + 16 * b, 0, 0), n1_=(44 - 14 * a, 0, 0), n2_=(-36 + 40 * b, 0, 0), n3_=(-40 + 26 * c, 0, 0), head=(-12 - 84 * c, 0, 80 * c + w), jaw=2 + 16 * c, armL=(4 - 40 * b, 4, 0), foreL=8, armR=(4 - 34 * b, 4, 0), foreR=8, curl=14 + 20 * c, t=t, jit=2 * c)
C.add("PoseNeck", 3, p_neck)
def p_limbs(t):  # each arm belongs to a different body: elbows go the wrong way, one after another
    a = key(t, (0, 0), (0.6, 0), (0.95, 1, "out"), (3, 1)); b = key(t, (0, 0), (1.05, 0), (1.4, 1, "out"), (3, 1)); c = key(t, (0, 0), (1.55, 0), (2.1, 1, "in"), (3, 1)); q = stoop(1); q["hips"] = (10, 0, 14 * c); q["chest"] = (8, 0, -22 * b)
    return man(**q, head=(-20, 0, 6 - 56 * c), jaw=4 + 6 * b, armL=(150 * a, 28 * a, 0), foreL=8 - 122 * a, armR=(-62 * b, 58 * b, 0), foreR=8 - 96 * b, clav=(26 * a, -18 * b), curl=14 - 40 * a, spread=3 + 12 * b, feet=(FL + V(0.05, 0, 0), FR + V(-0.4 * c, -0.1 * c, 0)), knee=(0.25, -0.25 + 1.3 * c), t=t, jit=6 * (a + b) / 2)
C.add("PoseLimbs", 3, p_limbs)
def p_still(t):  # nothing at all, for far too long. Then everything, once, in a tenth of a second
    k = key(t, (0, 0), (1.9, 0), (2.02, 1, "snap"), (3, 1.0)); q = stoop(1 - 0.9 * k); return man(root=(0, 0.1 - 0.9 * k, -0.42 - 0.05 * k), hips=(10, 0, 0), s1=(8, 0, -14 * k), s2=(9 + 14 * k, 0, -14 * k), chest=(8 + 16 * k, 0, 12 * k), n1_=(26, 0, 0), n2_=(-10, 0, 20 * k), n3_=(-30, 0, 24 * k), head=(-20 - 14 * k, 0, 48 * k), jaw=2 + 22 * k, corner=10 * k, armL=(6 + 76 * k, 4 + 30 * k, 0), foreL=8 + 20 * k, armR=(4 + 60 * k, 4 + 46 * k, 0), foreR=8 + 40 * k, curl=12 + 18 * k, spread=3 + 16 * k, feet=(FL + V(0.1 * k, -0.5 * k, 0), FR + V(-0.15 * k, 0.2 * k, 0)), t=t, jit=3 * k)
C.add("PoseStill", 3, p_still)
def p_twist(t):  # the top half of him turns right round to walk away. The face stays
    k = key(t, (0, 0), (0.6, 0), (2.2, 1, "s"), (3, 1)); g = 3 * math.sin(t * 26) * (0.6 < t < 2.2); return man(root=(0, 0.1, -0.35), hips=(8, 20 * k, 0), s1=(6, 46 * k + g, 0), s2=(6, 50 * k - g, 0), chest=(6, 50 * k + g, 0), n1_=(4, -52 * k, 0), n2_=(-4, -56 * k + g, 0), n3_=(-14, -50 * k, 0), head=(-10, -8 * k - g, 10 * k), jaw=3 + 7 * k, armL=(6, 8 * k, 0), foreL=8, armR=(6, 8 * k, 0), foreR=8, curl=14, t=t, jit=3 * k)
C.add("PoseTwist", 3, p_twist)
def p_shrink(t):  # he sinks in on himself, limb by limb, until there is only a face on a heap of angles
    k = key(t, (0, 0), (0.5, 0), (2.0, 1, "s"), (3, 1)); h = key(t, (0, 0), (2.2, 0), (2.3, 1, "snap"), (3, 1)); return man(root=(0, 0.2 * k, -0.4 - 2.0 * k), hips=(10 + 24 * k, 0, 10 * k), s1=(8 + 22 * k, 0, -18 * k), s2=(9 + 26 * k, 0, 16 * k), chest=(8 + 22 * k, 0, -14 * k), n1_=(26 - 4 * k, 0, 0), n2_=(-10 - 30 * k, 0, 0), n3_=(-30 - 26 * k, 0, 0), head=(-20 - 30 * k, 0, 10 + 70 * h), jaw=2 + 12 * h, feet=(FL + V(0.55 * k, 0.1, 0), FR + V(-0.55 * k, 0, 0)), knee=(0.25 + 1.6 * k, -0.25 - 1.6 * k), kneeZ=0.1 + 1.2 * k, armL=(4 + 60 * k, 4 + 44 * k, 0), foreL=8 + 96 * k, armR=(4 + 40 * k, 4 + 58 * k, 0), foreR=8 + 104 * k, clav=(18 * k, 26 * k), curl=14 + 24 * k, t=t)
C.add("PoseShrink", 3, p_shrink)
def emerge(t):  # the first time: he was part of the dark at the end of the tunnel. He unfolds out of the floor of it
    k = key(t, (0, 1), (0.6, 1), (2.6, 0.12, "s"), (2.9, 0.14), (3.1, 0, "snap"), (4.4, 0)); h = key(t, (0, 60), (1.6, 58), (2.9, 40), (3.05, 6, "snap"), (4.4, 6)); return man(root=(0, 0.1 + 0.2 * k, -0.42 - 1.75 * k), knee=(0.25 + k, -0.25 - k), kneeZ=0.1 + 1.4 * k, hips=(10 + 44 * k, 0, 0), s1=(8 + 30 * k, 10 * k, 0), s2=(9 + 30 * k, 0, 8 * k), chest=(8 + 28 * k, -14 * k, 0), n1_=(26 + 10 * k, 0, 0), n2_=(-10 + 26 * k, 0, 0), n3_=(-30 + 30 * k, 0, 0), head=(-20 + 20 * k, 0, h), jaw=2 + 6 * (1 - k), feet=(FL + V(0.3 * k, 0, 0), FR + V(-0.3 * k, -0.2 * k, 0)), armL=(4 + 50 * k, 4 + 16 * k, 0), foreL=8 + 30 * k, armR=(4 + 64 * k, 4, 0), foreR=8 + 24 * k, curl=14 + 20 * k, t=t, jit=3)
C.add("Emerge", 4.4, emerge)

# ------------------------------------------------------- enraged: on all fours, on anything
FLAT = lambda x: np.array(rodr([math.radians(-88), 0, 0]))
PALM = (FLAT(1), FLAT(-1))
def quad(T, stride, st, lift, ph, low, wide, bob, sway, look, arch=0.0, reach=0.0, elbow=1.0, headroll=0.0, jaw=6):
    """an all-fours gait: ph = when each of (left hand, right hand, left foot, right foot) lands"""
    def fn(t):
        u = t / T; w = TAU * u; g = [step(u + q, stride * st, st, lift) for q in ph]; s, c = math.sin(w), math.cos(2 * w)
        hy = -1.95 - reach  # the hands plant well ahead of him
        hands = (V(wide, hy + g[0][0], 0.42 + g[0][1]), V(-wide, hy + g[1][0], 0.42 + g[1][1])); feet = (V(wide * 0.92, 0.75 + g[2][0], 0.24 + g[2][1]), V(-wide * 0.92, 0.75 + g[3][0], 0.24 + g[3][1]))
        return man(root=(sway * s, 0.55, -3.0 + low + bob * c), hips=(74 + arch, 9 * s, 5 * s), s1=(6 - arch, -5 * s, 0), s2=(6 - arch, -5 * s, 4 * s), chest=(4, -4 * s, 5 * s), n1_=(-22, 0, 0), n2_=(-26, 0, 0), n3_=(-28, 0, 0), head=(look, 6 * s, headroll + 6 * math.sin(w + 1)), jaw=jaw + 3 * c,
                   feet=feet, toe=(24 * g[2][2], 24 * g[3][2]), knee=(1.5, -1.5), kneeY=-0.5, kneeZ=1.6, hands=hands, pole=((1.2, 0.5, 1.5 * elbow), (-1.2, 0.5, 1.5 * elbow)), palm=PALM, curl=-4, spread=11, t=t)
    return fn
C.add("Crawl", 1.3, quad(1.3, 3.2, 0.68, 0.34, (0.0, 0.5, 0.55, 0.05), 1.28, 0.78, 0.04, 0.07, -26), 15, True)
C.add("CrawlFast", 0.5, quad(0.5, 7.4, 0.36, 0.6, (0.0, 0.14, 0.52, 0.66), 1.45, 0.72, 0.16, 0.05, -30, arch=10, reach=0.2, jaw=24), 30, True)
C.add("Climb", 1.5, quad(1.5, 3.4, 0.72, 0.5, (0.0, 0.5, 0.3, 0.8), 0.98, 0.95, 0.06, 0.16, -34, reach=0.25, elbow=1.4, headroll=18), 15, True)
C.add("Ceiling", 1.7, quad(1.7, 3.0, 0.76, 0.22, (0.0, 0.4, 0.62, 0.22), 0.9, 1.0, 0.03, 0.1, -88, arch=-6, elbow=1.7, headroll=30, jaw=10), 15, True)  # the head hangs back off it, looking down at you
def surface(t):  # from one surface to the next: the front half goes up first, the rest is poured after it
    k = math.sin(min(1, t / 0.6) * math.pi); return man(root=(0, 0.55, -1.75 + 0.35 * k), hips=(74 - 24 * k, 0, 0), s1=(6 - 26 * k, 0, 0), s2=(6 - 28 * k, 0, 0), chest=(4 - 24 * k, 0, 0), n1_=(-22 + 10 * k, 0, 0), n2_=(-26 + 14 * k, 0, 0), n3_=(-28 + 14 * k, 0, 0), head=(-26 + 10 * k, 0, 14 * k), jaw=8 + 10 * k, feet=(V(0.72, 0.75, 0.24), V(-0.72, 0.5, 0.24)), knee=(1.5, -1.5), kneeY=-0.5, kneeZ=1.6, hands=(V(0.78, -1.95 - 0.1 * k, 0.42 + 2.0 * k), V(-0.78, -1.7 - 0.2 * k, 0.42 + 1.3 * k)), pole=((1.2, 0.5, 1.5), (-1.2, 0.5, 1.5)), palm=PALM, curl=-4, spread=11)
C.add("Surface", 0.6, surface, 20)
def still(t):  # on all fours and not moving. Only the head, once
    r = key(t, (0, 14), (1.7, 14), (1.8, -30, "snap"), (3.2, -30), (3.3, 14, "snap"), (4, 14)); b = 0.02 * math.sin(t * TAU / 4); return man(root=(0, 0.55, -1.86 + b), hips=(74, 0, 4), s1=(6, 0, 0), s2=(8, 0, 0), chest=(6, 0, -5), n1_=(-22, 0, 0), n2_=(-26, 0, 0), n3_=(-28, 0, 0), head=(-26, 0, r), jaw=4, feet=(V(0.8, 0.55, 0.24), V(-0.7, 1.0, 0.24)), knee=(1.5, -1.5), kneeY=-0.5, kneeZ=1.6, hands=(V(0.85, -1.7, 0.42), V(-0.72, -2.2, 0.42)), pole=((1.2, 0.5, 1.7), (-1.2, 0.5, 1.7)), palm=PALM, curl=-4, spread=12)
C.add("Still", 4, still, 10, True)
def follow(t):  # right behind you, on the balls of his feet, bent over your shoulder, hands hung in the air either side of your head
    T = 1.4; u = t / T; w = TAU * u; (ya, za, a), (yb, zb, b) = step(u, 3.4 * 0.6, 0.6, 0.3), step(u + 0.5, 3.4 * 0.6, 0.6, 0.3); s = math.sin(w); q = stoop(1.5); q["root"] = (0.04 * s, 0.35, -0.72); q["n1_"] = (48, 0, 0); q["n2_"] = (4, 0, 0); q["n3_"] = (-46, 0, 0)
    return man(**q, head=(-32, 0, 22 + 2 * s), jaw=5, feet=(FL + V(0, ya, za + 0.06), FR + V(0, yb, zb + 0.06)), toe=(26, 26), hands=(V(0.62, -1.7 + 0.05 * s, 4.5), V(-0.62, -1.6 - 0.05 * s, 4.3)), curl=22 + 6 * s, spread=9, t=t, jit=2)
C.add("Follow", 1.4, follow, 15, True)
def corner(t):  # half of him past the edge (his left): the long fingers round it, the head laid over sideways
    b = math.sin(t * TAU / 3); return man(root=(-0.25, 0.1, -0.7), hips=(8, 0, 12), s1=(8, 0, 12), s2=(8, 0, 14), chest=(8, 0, 14), n1_=(12, 0, 16), n2_=(0, 0, 14), n3_=(-14, 0, 14), head=(-12, 0, 6 + b), jaw=3, feet=(FL + V(0.05, 0.1, 0), FR + V(-0.5, 0.2, 0)), hands=(V(0.42, -0.5, 4.3), V(-0.5, -0.1, 1.9)), pole=((-0.3, 0.9, -0.5), (-0.6, 0.8, 0.2)), curl=26, spread=9)
C.add("Corner", 3, corner, 10, True)
def reveal(t):  # the two seconds you get. He comes up off the floor to his full height, arms opening, and then drops into a crouch: he is coming
    u = key(t, (0, 0), (0.12, 0), (0.42, 1, "out"), (1.35, 1.0), (1.8, 0.1, "in"), (2, 0)); o1 = key(t, (0, 0), (0.25, 0), (0.7, 1, "out"), (1.4, 1), (1.85, 0.2, "in"), (2, 0.2)); q = float(sm(0.3, 0.6, t) * (1 - sm(1.5, 1.9, t))); f = lambda k: n1(t * 28, k) * q
    return man(root=(0, 0.35 * (1 - u), -1.75 + 1.25 * u), hips=(66 - 60 * u, 0, 0), s1=(8 - 6 * u + 3 * f(1), 4 * f(2), 0), s2=(8 - 8 * u, 0, 4 * f(3)), chest=(6 - 10 * u + 4 * f(4), 5 * f(5), 0), n1_=(-20 + 34 * u, 0, 0), n2_=(-24 + 16 * u, 0, 0), n3_=(-26 + 4 * u, 0, 0), head=(-26 + 10 * u + 6 * f(6), 8 * f(7), 30 * o1 + 14 * f(8)), jaw=6 + 24 * o1 + 4 * f(9), jaw2=8 * o1, corner=12 * o1, pull=10 * o1, feet=(FL + V(0.35, 0.1, 0), FR + V(-0.35, -0.1, 0)), knee=(0.8, -0.8), kneeZ=0.6, armL=(80 - 46 * u + 10 * o1, 20 + 62 * o1, 0), foreL=30 + 40 * o1, armR=(80 - 50 * u + 6 * o1, 20 + 70 * o1, 0), foreR=30 + 34 * o1, curl=8 + 26 * o1, spread=6 + 14 * o1, clav=(20 * o1, 20 * o1), t=t, jit=8 * q)
C.add("Reveal", 2, reveal, 20)
def lunge(t):
    k = key(t, (0, 0), (0.08, -0.15, "out"), (0.3, 1, "in"), (0.5, 1)); return man(root=(0, 0.3 - 1.1 * k, -1.5 + 0.5 * k), hips=(52, 0, 0), s1=(8, 0, 0), s2=(6, 0, 0), chest=(4 - 6 * k, 0, 0), n1_=(-8 + 10 * k, 0, 0), n2_=(-20 + 14 * k, 0, 0), n3_=(-24, 0, 0), head=(-24, 0, 20 * k), jaw=8 + 30 * k, corner=12 * k, feet=(V(0.4, 1.0 - 0.2 * k, 0.26), V(-0.4, 0.6 + 0.7 * k, 0.3 + 0.3 * k)), toe=(30, 50), knee=(0.8, -0.8), kneeZ=0.5, armL=(70 + 40 * k, 14 + 10 * k, 0), foreL=60 - 46 * k, armR=(64 + 48 * k, 14 + 10 * k, 0), foreR=70 - 56 * k, curl=6 + 6 * k, spread=16, t=t, jit=4)
C.add("Lunge", 0.5, lunge, 30)

# ------------------------------------------------------- caught. Your eyes start 3.2 studs in front of his feet, 4.9 up, and are carried (EYE_GRAB / EYE_DEAD: AsperConfig.GRAB / DEAD_END have the same numbers)
def feet_under(p_, w=0.42): return (V(w, 0.45, 0.24), V(-w, 0.15, 0.24))
def grab(t):  # any catch in the open: seized, dragged in, and the head turns all the way over before it opens (hit at 2.10)
    k = key(t, (0, 0), (0.18, 1, "out"), (3, 1)); d = key(t, (0, 0), (0.25, 0), (0.8, 1, "s"), (3, 1)); r = key(t, (0, 10), (0.9, 12), (1.7, 172, "s"), (3, 176)); o_ = key(t, (0, 0), (1.6, 0.1), (1.95, 1, "out"), (3, 1)); hit = key(t, (0, 0), (1.98, 0), (2.1, 1, "in"), (3, 1)); f = lambda q: n1(t * 30, q) * (0.3 + o_)
    ey = V(0, -3.2 + 0.5 * k * 0 + 1.1 * d, 4.9 - 0.15 * d); return man(face=(0.03 * f(1), ey[1] + 1.5 - 0.35 * d - 0.75 * hit, 4.9 - 0.1 * d + 0.02 * f(2)), hips=(26, 0, 0), s1=(12, 0, 6 * d), s2=(12, 0, 6 * d), chest=(12, 0, 0), n1_=(24, 0, r * 0.12), n2_=(0, 0, r * 0.16), n3_=(-34, 0, r * 0.2), head=(-56 * (1 - r / 180) + 24 * (r / 180), 4 * f(3), r * 0.52), jaw=4 + 40 * o_, jaw2=20 * o_, jside=6 * f(4) * o_, corner=24 * o_, pull=20 * o_, eyes=(0, 14 * o_, 0, -14 * o_), feet=feet_under(None), knee=(0.6, -0.6), hands=(V(0.42, ey[1] - 0.06, ey[2] - 0.62), V(-0.42, ey[1] - 0.06, ey[2] - 0.62)), pole=((1, 0.4, -0.6), (-1, 0.4, -0.6)), curl=34, spread=6, t=t, jit=3 * o_)
C.add("Grab", 2.4, grab, 20)
def dead_end(t):  # the slow one. He lifts you to his face and looks. He breathes. Then the face stops being one (hit at 7.60)
    lift = key(t, (0, 0), (0.5, 0), (3.2, 1, "s"), (9, 1)); b = math.sin(t * 1.9) * float(sm(1.2, 2.2, t)); a = key(t, (0, 0), (3.6, 0), (3.72, 0.35, "snap"), (4.5, 0.33), (4.62, 0.7, "snap"), (5.4, 0.68), (6.8, 1, "s"), (9, 1)); jw = key(t, (0, 0), (4.9, 0), (6.6, 0.75, "s"), (7.3, 0.6), (7.5, 0.5), (7.6, 1, "in"), (9, 1)); hit = key(t, (0, 0), (7.44, -0.12), (7.6, 1, "in"), (9, 1)); f = lambda q, r=17: n1(t * r, q) * a
    ey = V(0, -3.2 + 1.35 * lift, 4.9 + 0.42 * lift); roll = key(t, (0, 4), (2.6, 8), (3.6, 24), (3.72, -38, "snap"), (4.5, -40), (4.62, 66, "snap"), (5.6, 70), (7.2, 20, "s"), (9, 0))
    return man(face=(0.02 * f(1), ey[1] + 1.55 - 0.45 * lift - 0.72 * hit, 5.0 + 0.32 * lift + 0.03 * b), hips=(18, 0, 0), s1=(10 + b, 0, 0), s2=(10, 0, 5 * f(2)), chest=(10 + 2 * b, 0, 0), n1_=(30, 0, roll * 0.1), n2_=(-4, 0, roll * 0.16), n3_=(-34, 0, roll * 0.2), head=(-46 + 2 * b + 5 * f(3), 5 * f(4), roll * 0.54), jaw=2 + 3 * max(0, b) + 46 * jw + 6 * f(5), jaw2=-26 * a * (1 - jw) + 34 * jw, jside=(26 * math.sin(t * 2.6) * a + 8 * f(6)) * (1 - 0.7 * jw), corner=-16 * a * (1 - jw) + 34 * jw, pull=30 * a + 8 * f(7), eyes=(-20 * a + 6 * f(8), 26 * a, 14 * a + 6 * f(9), -20 * a), feet=feet_under(None), knee=(0.6, -0.6), hands=(V(0.44, ey[1] - 0.05, ey[2] - 0.66), V(-0.44, ey[1] - 0.05, ey[2] - 0.66)), pole=((1, 0.4, -0.7), (-1, 0.4, -0.7)), curl=30 + 6 * b, spread=5, t=t, jit=2)
C.add("DeadEnd", 7.9, dead_end)
C.check(sk)

if __name__ == "__main__":
    if DRAFT:
        sheet(whole, sk, C, [("Idle", 0), ("Walk", 4), ("Walk", 14), ("Slow", 10), ("Wrong", 0), ("Tilt", 28), ("Near", 5), ("Vanish", 10), ("PoseFold", 24), ("PoseFold", 40), ("PoseNeck", 40), ("PoseLimbs", 40), ("PoseStill", 40), ("PoseTwist", 40), ("PoseShrink", 40), ("Emerge", 20), ("Crawl", 0), ("Crawl", 9), ("CrawlFast", 2), ("CrawlFast", 9), ("Climb", 5), ("Ceiling", 5), ("Surface", 6), ("Still", 0), ("Follow", 4), ("Corner", 0), ("Reveal", 0), ("Reveal", 18), ("Reveal", 36), ("Lunge", 9), ("Grab", 30), ("DeadEnd", 60)], "/tmp/aa.jpg")
        import cv2; row = []
        for c, fs in (("Grab", (2, 14, 26, 36, 43)), ("DeadEnd", (4, 45, 57, 72, 113))):
            for f in fs:
                t = f / C[c]["fps"]; d = key(t, (0, 0), (0.25, 0), (0.8, 1), (3, 1)) if c == "Grab" else key(t, (0, 0), (0.5, 0), (3.2, 1), (9, 1)); e = (0, -3.2 + 1.1 * d, 4.9 - 0.15 * d) if c == "Grab" else (0, -3.2 + 1.35 * d, 4.9 + 0.42 * d)
                sheet(whole, sk, C, [(c, f)], "/tmp/q.jpg", eye=e, at=(0, e[1] + 3, e[2]), cols=1, res=(400, 270), lens=26, lights=((0.2, e[1] - 0.2, e[2] + 0.1, 22),), world=0.02, samples=8); row.append(cv2.imread("/tmp/q.jpg"))
        cv2.imwrite("/tmp/ab.jpg", np.vstack([np.hstack(row[:5]), np.hstack(row[5:])]))
    else:
        actions(arm, sk, C); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT2}/Asper.blend", compress=True); fbx(arm, whole, f"{OUT2}/export/Asper.fbx"); write_clips(sk, C, "Asper", "asper_anim.py")
