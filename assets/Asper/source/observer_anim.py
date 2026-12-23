"""The Observers' clips: `python3 observer_anim.py [draft]`. Writes Observer.blend, Observer.fbx and ObserverClipData."""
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
def watch(t): b = math.sin(t * TAU / 4); return man(root=(0, 0, 0.01 * b), chest=(2 * b, 0, 0), neck=(-4, 0, 0), head=(-6 - b, 0, 0), curl=14 + 4 * b, t=t)
C.add("Watch", 4, watch, 10, True)  # perfectly still: only the ribs
def turn(t): a = key(t, (0, 0), (0.7, 0), (0.8, 34, "snap"), (1.9, 36), (2.0, 0, "snap"), (2.4, 0)); return man(neck=(-4, 0, a * 0.4), head=(-6, 0, a * 0.8), t=t)
C.add("Tilt", 2.4, turn)
def cower(t):  # down behind the edge (its left), both hands on it, half a mask showing. It shivers
    s = 1.2 * n1(t * 14, 1); return man(root=(0, 0.05, -0.34 + 0.01 * math.sin(t * TAU / 3)), hips=(16, 0, 6), spine=(14 + s, 0, 6), chest=(10, 0, 8 + s), neck=(-14, 0, 12), head=(-18, -6, 16 + s), feet=(L + V(0.02, 0.1, 0), R + V(-0.14, 0, 0)), knee=(0.5, -0.5), hands=(V(0.42, -0.36, 1.8), V(0.3, -0.4, 1.35)), pole=((0.5, 0.6, -0.8), (-0.8, 0.5, -0.4)), curl=24, spread=8, t=t, jit=3)
C.add("Cower", 3, cower, 15, True)
def retreat(t):  # seen: the head goes back first and the rest is snatched after it (the game slides it behind the wall)
    k = key(t, (0, 0), (0.06, -0.1), (0.4, 1, "out"), (0.6, 1)); return man(root=(-0.1 * k, 0.3 * k, -0.34), hips=(16 - 26 * k, 0, 6 - 24 * k), spine=(14 - 20 * k, 0, 6 - 20 * k), chest=(10 - 10 * k, 0, 8 - 24 * k), neck=(-14, 0, 12 - 40 * k), head=(-18 + 10 * k, 0, 16 - 60 * k), feet=(L + V(0.02 - 0.3 * k, 0.1, 0.25 * math.sin(k * 3.1) if k > 0 else 0), R + V(-0.14, 0.1 * k, 0)), knee=(0.5, -0.5), armL=(60 - 40 * k, 6), foreL=60 * k, armR=(50 - 30 * k, 4), foreR=60 * k, curl=24 + 20 * k, t=t)
C.add("Retreat", 0.6, retreat, 30)
def vanish(t):  # it drops: straight down onto its hands and out of sight, too quick to be sure of
    k = max(0, key(t, (0, 0), (0.05, -0.15), (0.32, 1, "in"), (0.4, 1))); return man(root=(0, 0.1 * k, -1.02 * k), hips=(20 * k, 0, 0), spine=(30 * k, 0, 0), chest=(26 * k, 0, 0), neck=(10 * k, 0, 0), head=(-6 + 30 * k, 0, 20 * k), knee=(0.3 + k, -0.3 - k), kneeZ=0.1 + 1.4 * k, armL=(50 * k, 40 * k), foreL=60 * k, armR=(60 * k, 30 * k), foreR=60 * k, curl=14 + 30 * k)
C.add("Vanish", 0.4, vanish, 30)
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
C.check(sk)
if __name__ == "__main__":
    if DRAFT: sheet(whole, sk, C, [("Watch", 0), ("Tilt", 20), ("Cower", 0), ("Retreat", 8), ("Vanish", 6), ("Wrong", 0), ("Shift", 30), ("Wedge", 0), ("Scurry", 0), ("Scurry", 5)], "/tmp/oa.jpg", eye=(3.6, -5.5, 2.4), at=(0, -0.1, 1.5), cols=5, lights=((4, -6, 8, 1500), (-5, -3, 5, 500)), world=0.4)
    else:
        actions(arm, sk, C); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT2}/Observer.blend", compress=True); fbx(arm, whole, f"{OUT2}/export/Observer.fbx"); write_clips(sk, C, "Observer", "observer_anim.py")
