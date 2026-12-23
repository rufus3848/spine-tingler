"""The Observers' clips: `python3 observer_anim.py [draft [clips]]`. Writes Observer.blend, Observer.fbx and ObserverClipData."""
from observer import *
C = Clips()
def man(root=(0, 0, 0), hips=(0, 0, 0), spine=(0, 0, 0), chest=(0, 0, 0), neck=(0, 0, 0), head=(0, 0, 0), feet=None, toe=(0, 0), knee=(0.3, -0.3), kneeZ=0.1, hands=None, pole=((0.6, 0.8, 0), (-0.6, 0.8, 0)), armL=(0, 0), foreL=0, armR=(0, 0), foreR=0, curl=14, spread=4, t=0, jit=0):
    p = sk.pose(); p.root = V(*root)
    for n, a in (("Hips", hips), ("Spine", spine), ("Chest", chest), ("Neck", neck), ("Head", head)): p.set(n, E(*a))
    for s, x, a, f, i in (("L", 1, armL, foreL, 0), ("R", -1, armR, foreR, 1)):
        p.set("Upper" + s, E(-a[0], 0, x * a[1])); p.set("Fore" + s, E(-f))
        for k in range(3): j = jit * n1(t * 13, k + x); p.set(f"F{k}a{s}", E(0, 0, x * curl * 0.7 + j) @ E((k - 1) * spread)); p.set(f"F{k}b{s}", E(0, 0, x * curl + j))
        if hands is not None and hands[i] is not None: p.ik("Upper" + s, "Fore" + s, hands[i], pole[i])
        p.ik("Thigh" + s, "Shin" + s, ANK[s] if feet is None else V(*feet[i]), (knee[i], -1, kneeZ)); p.flat("Foot" + s, E(toe[i]))
    return p
L, R = ANK["L"], ANK["R"]
def watch(t):  # all but still: the ribs, the weight easing over, one finger after another, and once a round the head ticks, like a clock catching
    T = 6; b = math.sin(t * TAU / 3); w = math.sin(t * TAU / T); tick = key(t, (0, 0), (4.1, 0), (4.16, 9, "snap"), (4.5, 9), (4.56, -4, "snap"), (5.2, 0), (6, 0))
    p = man(root=(0.03 * w, 0, 0.01 * b), hips=(0, 0, 1.6 * w), spine=(1.5 * b, 0, -2.4 * w), chest=(2.5 * b, 2 * w, -1), neck=(-4, 0, 3 + tick * 0.5), head=(-6 - b, 0, 5 + tick), armL=(2 * w, 2), armR=(-2 * w, 2), curl=14, t=t)
    for s, x in (("L", 1), ("R", -1)):
        for k in range(3): u = max(0, math.sin(t * TAU / 3 - k * 0.9 - (x > 0))) ** 3; p.set(f"F{k}a{s}", E(0, 0, x * (10 + 26 * u)) @ E((k - 1) * 5)); p.set(f"F{k}b{s}", E(0, 0, x * (14 + 34 * u)))
    return p
C.add("Watch", 6, watch, 12, True)
def turn(t):  # the head goes over in three clicks, further than it should; the shoulders follow it; and it's upright again before you've blinked
    a = key(t, (0, 0), (0.6, 0), (0.68, 24, "snap"), (1.15, 25), (1.23, 47, "snap"), (1.75, 48), (1.83, 78, "snap"), (2.75, 82), (2.81, 0, "snap"), (3.2, 0))
    return man(hips=(0, 0, -a * 0.05), spine=(a * 0.06, 0, a * 0.1), chest=(2, 0, a * 0.14), neck=(-4, 0, a * 0.36), head=(-6, a * 0.08, a * 0.6), armL=(a * 0.1, 3 + a * 0.06), armR=(-a * 0.08, 3), curl=14 + a * 0.3, t=t)
C.add("Tilt", 3.2, turn, 20)
def cower(t):  # down behind the edge (its left), both hands on it, half a mask showing. It shivers
    s = 1.2 * n1(t * 14, 1); return man(root=(0, 0.05, -0.34 + 0.01 * math.sin(t * TAU / 3)), hips=(16, 0, 6), spine=(14 + s, 0, 6), chest=(10, 0, 8 + s), neck=(-14, 0, 12), head=(-18, -6, 16 + s), feet=(L + V(0.02, 0.1, 0), R + V(-0.14, 0, 0)), knee=(0.5, -0.5), hands=(V(0.42, -0.36, 1.8), V(0.3, -0.4, 1.35)), pole=((0.5, 0.6, -0.8), (-0.8, 0.5, -0.4)), curl=24, spread=8, t=t, jit=3)
C.add("Cower", 3, cower, 15, True)
def retreat(t):  # seen: the head goes back first and the rest is snatched after it (the game slides it behind the wall)
    k = key(t, (0, 0), (0.06, -0.1), (0.4, 1, "out"), (0.6, 1)); return man(root=(-0.1 * k, 0.3 * k, -0.34), hips=(16 - 26 * k, 0, 6 - 24 * k), spine=(14 - 20 * k, 0, 6 - 20 * k), chest=(10 - 10 * k, 0, 8 - 24 * k), neck=(-14, 0, 12 - 40 * k), head=(-18 + 10 * k, 0, 16 - 60 * k), feet=(L + V(0.02 - 0.3 * k, 0.1, 0.25 * math.sin(k * 3.1) if k > 0 else 0), R + V(-0.14, 0.1 * k, 0)), knee=(0.5, -0.5), armL=(60 - 40 * k, 6), foreL=60 * k, armR=(50 - 30 * k, 4), foreR=60 * k, curl=24 + 20 * k, t=t)
C.add("Retreat", 0.6, retreat, 30)
def vanish(t):  # it drops as if the floor had been let go of: hips first, the arms thrown up after it, folded shut like a knife
    k = max(0, key(t, (0, 0), (0.09, -0.12), (0.42, 1, "in"), (0.5, 1))); u = key(t, (0, 0), (0.12, 0), (0.32, 1, "out"), (0.5, 1)); return man(root=(0, 0.16 * k, -1.16 * k), hips=(-26 * k, 0, 0), spine=(44 * k, 0, 8 * k), chest=(34 * k, 0, 10 * k), neck=(18 * k, 0, 0), head=(-6 - 46 * k, 0, 26 * k), knee=(0.3 + k, -0.3 - k), kneeZ=0.1 + 1.6 * k, armL=(150 * u, 24 * u), foreL=24 * u, armR=(128 * u, 30 * u), foreR=40 * u, curl=14 - 26 * u, spread=4 + 12 * u, t=t)
C.add("Vanish", 0.5, vanish, 30)
def rise(t):  # up out of the floor (the game brings it up): a hand, the other, then the back, and the head last of all, the wrong way round first
    k = key(t, (0, 0), (0.5, 0.12), (1.1, 0.62, "s"), (1.7, 1, "out"), (2.2, 1)); f = 1 - k; h = key(t, (0, 1), (1.35, 1), (1.42, -0.35, "snap"), (1.75, -0.3), (1.81, 0, "snap"), (2.2, 0)); j = f * n1(t * 15, 3)
    return man(root=(0, 0.12 * f, -0.98 * f), hips=(34 * f, 0, 8 * f + j), spine=(46 * f, 0, -10 * f), chest=(38 * f + 2 * j, 0, 14 * f), neck=(30 * f, 0, 26 * h), head=(20 * f - 6, 40 * h, 54 * h), knee=(0.3 + f, -0.3 - f), kneeZ=0.1 + 1.5 * f, armL=(118 * f * key(t, (0, 0.3), (0.35, 1.2, "out"), (2.2, 1)), 30 * f), foreL=36 * f, armR=(104 * f * key(t, (0, 0), (0.5, 0.1), (0.8, 1.2, "out"), (2.2, 1)), 34 * f), foreR=50 * f, curl=14 + 20 * f, spread=4 + 14 * f, t=t, jit=5 * f)
C.add("Rise", 2.2, rise, 20)
def sink(t):  # taken from below, and slowly: it reaches for the edge, for you, for anything
    k = key(t, (0, 0), (1.9, 1, "in"), (2, 1)); u = key(t, (0, 0), (0.5, 1, "out"), (2, 1)); s = n1(t * 17, 5) * 5 * u; return man(root=(0, 0, -0.1 * k), hips=(6 * u, 0, s), spine=(-10 * u, 0, -s * 1.4), chest=(-14 * u + s, 0, s), neck=(-10 * u, 0, s), head=(-24 * u, s, -14 * u), armL=(150 * u + 2 * s, 18 * u), foreL=20 * u - s, armR=(112 * u - 2 * s, 26 * u), foreR=26 * u + s, curl=14 - 20 * u, spread=4 + 14 * u, t=t, jit=8 * u)
C.add("Sink", 2, sink, 20)
def hang(t):  # by its feet from the roof (the game turns it over): the arms and the hair-thin neck hang down, and it turns a little, this way and that
    w = math.sin(t * TAU / 4); v = math.sin(t * TAU / 4 - 0.9); return man(root=(0.02 * w, 0, 0), hips=(3, 0, 3 * w), spine=(4, 0, 4 * v), chest=(2, 8 * v, 3 * v), neck=(-16, 0, 6 * v), head=(-26, 10 * w, 18 + 5 * v), knee=(0.1, -0.1), armL=(172 + 5 * v, 8), foreL=6 + 4 * w, armR=(166 - 6 * v, 10), foreR=12 - 4 * w, curl=26, spread=7, t=t)
C.add("Hang", 4, hang, 12, True)
def beckon(t):  # one hand comes up. The fingers fold in, one, two, three. Come here
    u = key(t, (0, 0), (0.7, 1, "s"), (3.6, 1), (4.2, 0)); p = man(root=(0.02 * u, 0, 0), spine=(5 * u, 0, 6 * u), chest=(4 * u, 6 * u, 4 * u), neck=(-2, 0, 8 * u), head=(-6, 0, 16 * u), armR=(76 * u, 12 * u), foreR=44 * u, armL=(0, 2), t=t)
    for k in range(3): c = max(0, math.sin((t - 0.8 - k * 0.13) * TAU / 0.95)) if 0.8 < t < 3.65 else 0; p.set(f"F{k}aR", E(-8 * u + 62 * c, 0, 0) @ E((k - 1) * 9)); p.set(f"F{k}bR", E(-6 * u + 78 * c, 0, 0))
    return p
C.add("Beckon", 4.2, beckon, 20)
def point(t):  # the arm goes up all at once, dead straight. It isn't pointing at you. It's pointing behind you
    u = key(t, (0, 0), (0.45, 0), (0.58, 1, "snap"), (3, 1)); s = 0.7 * n1(t * 12, 4) * u; p = man(spine=(-3 * u, 0, -4 * u), chest=(0, 12 * u, -5 * u), neck=(-4, -6 * u, 0), head=(-6 + 5 * u, -5 * u, -12 * u), armR=(96 * u + s, 4 * u), foreR=-38 * u, armL=(-8 * u, 4), t=t)
    for k in range(3): c = 0 if k == 1 else 70 * u; p.set(f"F{k}aR", E(c, 0, 0)); p.set(f"F{k}bR", E(c, 0, 0))
    return p
C.add("Point", 3, point, 20)
def knock(t):  # its forehead against the wall. Again. Again
    k = key(t, (0, 0), (0.55, -0.5), (0.66, 1, "in"), (0.8, 0.86), (1.6, 0)); return man(root=(0, -0.05 * k, 0), hips=(4 + 5 * k, 0, 0), spine=(12 + 12 * k, 0, 0), chest=(10 + 12 * k, 0, 0), neck=(6 + 10 * k, 0, 0), head=(4 + 12 * k, 0, 6), armL=(-4 - 4 * k, 3), armR=(-2 - 4 * k, 3), curl=20 + 8 * k, t=t)
C.add("Knock", 1.6, knock, 24, True)
def rock(t, look=0):  # sat on the floor with its arms round its knees, to and fro
    w = math.sin(t * TAU / 1.8) * (1 - look); return man(root=(0, 0.12 + 0.05 * w, -0.95), hips=(8 + 7 * w, 0, 0), spine=(30, 0, 0), chest=(26 + 2 * w, 0, 0), neck=(20 * (1 - look), 62 * look, 0), head=(24 * (1 - look) - 8 * look, 88 * look, 10 * look), feet=(L + V(0.02, -0.38, 0), R + V(-0.02, -0.38, 0)), knee=(0.15, -0.15), kneeZ=1.6, hands=(V(-0.1, -0.62, 0.78), V(0.1, -0.62, 0.72)), pole=((0.9, 0.2, 0.1), (-0.9, 0.2, 0.1)), curl=30, t=t)
C.add("Rock", 1.8, rock, 15, True)
C.add("Snap", 1.6, lambda t: rock(0.45 * (1 - min(1, t * 4)), key(t, (0, 0), (0.3, 0), (0.4, 1, "snap"), (1.6, 1))), 30)  # and the head comes right round to you. The rest of it doesn't
def creep(t):  # not a movement: five ways to be standing there the next time you look (a frame each), every one nearer to having hold of you
    i = int(round(t)); return [
        man(neck=(-4, 0, 6), head=(-6, 0, 12), curl=16),
        man(root=(0.05, -0.05, -0.05), hips=(6, 6, 0), spine=(10, 0, -6), chest=(6, 8, -4), neck=(-8, 0, 10), head=(-8, 0, 22), feet=(L + V(0, -0.24, 0), R + V(0, 0.2, 0.05)), armR=(38, 8), foreR=30, armL=(-14, 6), curl=4, spread=10),
        man(root=(0, -0.08, -0.12), hips=(12, -4, 0), spine=(14, 0, 8), chest=(8, -8, 6), neck=(-14, 0, -10), head=(-10, 0, -30), feet=(L + V(0, 0.2, 0.05), R + V(0, -0.28, 0)), armL=(82, 6), foreL=10, armR=(20, 10), foreR=40, curl=-6, spread=14),
        man(root=(0, -0.05, -0.42), hips=(34, 0, 6), spine=(22, 0, -4), chest=(8, 0, -6), neck=(-26, 0, 8), head=(-34, 0, 18), feet=(L + V(0.1, -0.16, 0), R + V(-0.1, 0.18, 0)), knee=(0.9, -0.9), kneeZ=0.6, armL=(60, 34), foreL=36, armR=(74, 30), foreR=30, curl=6, spread=16),
        man(root=(0, -0.14, -0.06), hips=(10, 0, 0), spine=(16, 0, 0), chest=(12, 0, 0), neck=(-16, 0, 0), head=(-18, 0, 4), feet=(L + V(0.04, -0.2, 0), R + V(-0.04, 0.16, 0.04)), armL=(96, 26), foreL=26, armR=(100, 24), foreR=22, curl=10, spread=18)][min(i, 4)]
C.add("Creep", 5, creep, 1, True)
def dance(t):  # somebody has it on strings, and has never seen anyone dance
    T = 2.4; u = (t / T * 6) % 1; i = int(t / T * 6) % 6; g = min(1, u * 5) ** 0.5
    K = [(-14, 100, 10, 20, 70, -20, 16, 0), (10, 30, 95, 80, 10, 24, -12, 0.12), (-6, 150, 40, 30, 90, -34, 20, 0.02), (16, 20, 140, 90, 20, 30, -22, 0.16), (-18, 90, 90, 85, 85, -10, 6, 0), (6, 10, 20, 10, 10, 40, 14, 0.1)]
    a, b = K[i - 1], K[i]; q = [x + (y - x) * g for x, y in zip(a, b)]; d = 0.04 * math.sin(u * 20) * (1 - u)
    return man(root=(q[0] * 0.006, 0, -0.12 - q[7] + d), hips=(0, 0, q[0]), spine=(0, 0, -q[0] * 1.3), chest=(0, q[6], q[0] * 0.5), neck=(12 * (1 - u), 0, q[5] * 0.5), head=(8, 0, q[5]), feet=(L + V(0, 0, 0.3 * max(0, q[6]) / 22), R + V(0, 0, 0.3 * max(0, -q[6]) / 22)), knee=(0.8, -0.8), kneeZ=0.4, armL=(q[1], 34), foreL=q[3], armR=(q[2], 34), foreR=q[4], curl=26, spread=6, t=t)
C.add("Dance", 2.4, dance, 24, True)
def wrong(t):  # stood like something that has only ever had standing described to it
    b = math.sin(t * TAU / 4); return man(root=(0.05, -0.05, 0.02), hips=(-14, 0, 10), spine=(-16, 0, -12), chest=(-10 + b, 0, -10), neck=(26, 0, -24), head=(14, 0, -40 + b), feet=(L + V(-0.12, -0.05, 0.05), R + V(0.1, 0.1, 0.05)), toe=(34, 34), knee=(-0.9, 0.9), armL=(-24, 34), foreL=-30, armR=(118, 8), foreR=-50, curl=-10, spread=12)
C.add("Wrong", 4, wrong, 10, True)
def shift(t):  # the weight goes from one foot to the other. That's all. It was never that near before
    k = key(t, (0, 0), (0.6, 0), (1.3, 1, "s"), (2.5, 1)); return man(root=(0.1 * k, -0.02 * k, -0.04 * math.sin(k * 3.14)), hips=(0, 0, 5 * k), spine=(3 * k, 0, -8 * k), chest=(2, 6 * k, -4 * k), neck=(-4, 0, 6 * k), head=(-6, -4 * k, 10 * k), armL=(6 * k, 2), foreL=6 * k, curl=14 + 6 * k, t=t)
C.add("Shift", 2.5, shift)
def wedge(t):  # jammed across the top of a passage, hands and feet on the two walls, the mask hanging straight down out of the dark (the game puts its root under the roof)
    s = 0.6 * n1(t * 9, 2); return man(root=(0, 0, 0.55), hips=(66, 0, 0), spine=(20, 0, 0), chest=(16 + s, 0, 0), neck=(-14, 0, 0), head=(-40 + s, 0, 26), feet=(V(0.85, 0.5, 1.9), V(-0.85, 0.75, 1.75)), toe=(70, 70), knee=(1.2, -1.2), kneeZ=-0.6, hands=(V(0.95, -0.35, 2.2), V(-0.95, -0.2, 2.35)), pole=((0.3, 0.3, -1), (-0.3, 0.3, -1)), curl=-14, spread=14, t=t, jit=2)
C.add("Wedge", 3, wedge, 10, True)
def scurry(t):  # gone across the end of the passage on its hands and feet
    T = 0.4; u = t / T; st, reach = 0.35, 2.2; g = [step(u + q, reach * st, st, 0.24) for q in (0, 0.45, 0.5, 0.95)]; c = math.cos(TAU * 2 * u); return man(root=(0, 0.35, -0.5 + 0.05 * c), hips=(52, 0, 6 * math.sin(TAU * u)), spine=(8, 0, 0), chest=(6, 0, 0), neck=(-26, 0, 0), head=(-44, 0, 8), feet=(V(0.26, 0.55 + g[2][0], 0.13 + g[2][1]), V(-0.26, 0.55 + g[3][0], 0.13 + g[3][1])), knee=(0.9, -0.9), kneeZ=0.9, hands=(V(0.34, -0.75 + g[0][0], 0.2 + g[0][1]), V(-0.34, -0.75 + g[1][0], 0.2 + g[1][1])), pole=((0.9, 0.3, 0.9), (-0.9, 0.3, 0.9)), curl=0, spread=10, t=t)
C.add("Scurry", 0.4, scurry, 30, True)
def crawl(t):  # the same, with all the time in the world: over the roof, or along it. One limb at a time, and the mask hanging round to look
    T = 2.0; u = t / T; st, reach = 0.72, 0.62; g = [step(u + q, reach, st, 0.2) for q in (0, 0.5, 0.75, 0.25)]; w = math.sin(TAU * u); return man(root=(0.04 * w, 0.3, -0.62), hips=(56, 0, 7 * w), spine=(10, 0, -8 * w), chest=(4, 0, -4 * w), neck=(-24, 14 * w, 0), head=(-46, 10 * w, 24), feet=(V(0.36, 0.62 + g[2][0], 0.13 + g[2][1]), V(-0.36, 0.62 + g[3][0], 0.13 + g[3][1])), knee=(1.1, -1.1), kneeZ=0.8, hands=(V(0.42, -0.7 + g[0][0], 0.2 + g[0][1]), V(-0.42, -0.7 + g[1][0], 0.2 + g[1][1])), pole=((1, 0.2, 0.8), (-1, 0.2, 0.8)), curl=0, spread=12, t=t)
C.add("Crawl", 2.0, crawl, 15, True)
def leap(t):  # off the floor at your face, everything open
    k = key(t, (0, 0), (0.12, 0.35, "in"), (0.34, 1, "out"), (0.5, 1)); return man(root=(0, -0.1 * k, -0.5 + 0.55 * k), hips=(52 - 40 * k, 0, 0), spine=(8 - 16 * k, 0, 0), chest=(6 - 16 * k, 0, 0), neck=(-26 + 10 * k, 0, 0), head=(-44 + 30 * k, 0, 8), feet=(V(0.26, 0.55 + 0.35 * k, 0.13 + 0.45 * k), V(-0.26, 0.6 + 0.2 * k, 0.13 + 0.3 * k)), knee=(0.9, -0.9), kneeZ=0.6, armL=(60 + 62 * k, 20 + 22 * k), foreL=40 - 22 * k, armR=(60 + 58 * k, 20 + 24 * k), foreR=40 - 20 * k, curl=-4 - 10 * k, spread=10 + 10 * k, t=t)
C.add("Leap", 0.5, leap, 30)
C.check(sk, 3.1)
if __name__ == "__main__":
    if "clips" in sys.argv: write_clips(sk, C, "Observer", "observer_anim.py")  # (only the clips, quickly, with `draft` too: same body, same skeleton)
    elif DRAFT: sheet(whole, sk, C, [("Watch", 5), ("Tilt", 45), ("Vanish", 6), ("Vanish", 12), ("Rise", 0), ("Rise", 14), ("Rise", 24), ("Sink", 14), ("Hang", 0), ("Beckon", 22), ("Beckon", 28), ("Point", 30), ("Knock", 14), ("Knock", 17), ("Rock", 0), ("Snap", 20), ("Creep", 1), ("Creep", 2), ("Creep", 3), ("Creep", 4), ("Dance", 7), ("Dance", 14), ("Dance", 22), ("Crawl", 4), ("Crawl", 16), ("Leap", 6), ("Leap", 13), ("Cower", 0), ("Wedge", 0), ("Scurry", 0)], "/tmp/oa.jpg", eye=(3.6, -5.5, 2.4), at=(0, -0.1, 1.5), cols=6, lights=((4, -6, 8, 1500), (-5, -3, 5, 500)), world=0.4)
    else:
        actions(arm, sk, C); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT2}/Observer.blend", compress=True); fbx(arm, whole, f"{OUT2}/export/Observer.fbx"); write_clips(sk, C, "Observer", "observer_anim.py")
