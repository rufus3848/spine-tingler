"""The redesigned Brute's animation clips, authored for its rig (see anim_rig.py for conventions).

Every clip is a function of time returning a pose. Loops use only periodic motion (sines with whole
numbers of cycles per loop), so they repeat without a seam. Gaits are worked out from the stride:
a planted foot moves backward at exactly body speed, so with the game advancing the cycle by the
distance travelled, the feet stay planted.
"""
import math, random
from mathutils import Vector, Quaternion
from anim_rig import R, rx, ry, rz, smooth, keys, SIDES, FINGERS

TAU = math.tau


def per(t, L, seed, terms=3):
    """smooth periodic pseudo-noise, -1..1, repeats every L seconds"""
    rnd = random.Random(seed)
    s, norm = 0.0, 0.0
    for k in range(1, terms + 1):
        a = 1.0 / k
        s += a * math.sin(TAU * k * t / L + rnd.uniform(0, TAU))
        norm += a
    return s / norm


def V(x=0.0, y=0.0, z=0.0):
    return Vector((x, y, z))


def base():
    return {"fk": {}, "loc": {}, "feet": {}, "hands": {}, "curl": {}}


def addfk(p, bone, q):
    p["fk"][bone] = q @ p["fk"].get(bone, Quaternion())


def curl_all(p, deg, spread=0.0, t=0.0, L=1.0, seed=0):
    for si, (side, _) in enumerate(SIDES):
        for fi, f in enumerate(FINGERS):
            p["curl"][side + "Hand" + f] = deg + spread * (fi - 1) + 6 * per(t, L, seed + si * 3 + fi)


def foot(p, side, off, pitch=0.0):
    p["feet"][side + "Foot"] = (off, rx(pitch), 1.0)


def hand_ik(p, side, pos_abs, rot, w, rig_hand_rest):
    p["hands"][side + "Hand"] = (pos_abs - rig_hand_rest[side], rot, w)


# rest positions the clips aim at (Blender space)
HAND_REST = {"Left": V(3.05, -0.95, 4.2), "Right": V(-3.05, -0.95, 4.2)}


# ---- gait ----------------------------------------------------------------------------------
def gait(u, D, S, lift, kick=0.0):
    """one foot over a cycle u in [0,1): stance (front -> back) then swing (back -> front).
    Returns (y offset, z offset, toe pitch). D = distance per full cycle, S = stance fraction."""
    u %= 1.0
    L = D * S                      # distance the body covers while this foot is down
    if u < S:
        k = u / S
        y = -L / 2 + L * k         # -Y is forward: the planted foot slides back at body speed
        return y, 0.0, 28 * smooth(0.6, 1.0, k)          # heel peels off at the end
    k = (u - S) / (1 - S)
    y = L / 2 - L * smooth(0.0, 1.0, k) + kick * math.sin(math.pi * k) * (1 - k)
    z = lift * math.sin(math.pi * k) ** 0.9
    return y, z, 28 * (1 - smooth(0.0, 0.35, k)) - 14 * math.sin(math.pi * k) * smooth(0.3, 0.6, k)


# ---- clips ---------------------------------------------------------------------------------
def idle(t):
    L = 4.0
    p = base()
    b = abs(math.sin(math.pi * t / 2.0)) ** 3                 # ragged, wet heaves
    p["loc"]["LowerTorso"] = V(0.05 * per(t, L, 1), 0, -0.15 - 0.06 * b)
    addfk(p, "LowerTorso", R(yaw=3 * per(t, L, 2), roll=2 * per(t, L, 3)))
    addfk(p, "UpperTorso", R(pitch=4 + 6 * b, roll=3 * per(t, L, 4), yaw=4 * per(t, L, 5)))
    # head hanging at a broken angle, drifting
    addfk(p, "Head", R(pitch=-14 + 5 * per(t, L, 6), yaw=12 * per(t, L, 7), roll=-20 + 7 * per(t, L, 8)))
    p["jaw"] = 5 + 7 * b + 2 * per(t, L / 4, 9)
    for side, x in SIDES:
        addfk(p, side + "UpperArm", R(pitch=3 * per(t, L, 10 + x), roll=-4 * x))
        addfk(p, side + "LowerArm", R(pitch=-14 - 6 * per(t, L, 12 + x)))
        addfk(p, side + "Hand", R(pitch=-8 + 5 * per(t, L, 14 + x)))
    curl_all(p, 28, spread=8, t=t, L=L, seed=20)
    return p


def walk(t, D=4.8, S=0.62, T=1.4):
    """stalking walk: hunched low, heavy, head craned up, arms dragging"""
    u = t / T
    p = base()
    p["loc"]["LowerTorso"] = V(0.18 * math.cos(TAU * u), 0, -0.4 - 0.14 * math.cos(2 * TAU * u))
    addfk(p, "LowerTorso", R(yaw=7 * math.cos(TAU * u), roll=-3 * math.cos(TAU * u)))
    addfk(p, "UpperTorso", R(pitch=16 + 3 * math.cos(2 * TAU * u), yaw=-9 * math.cos(TAU * u)))
    addfk(p, "Head", R(pitch=-20 - 3 * math.cos(2 * TAU * u), yaw=5 * math.cos(TAU * u + 1), roll=-10))
    p["jaw"] = 8 + 4 * math.sin(2 * TAU * u)
    for side, x in SIDES:
        ph = 0.0 if side == "Left" else 0.5
        y, z, pitch = gait(u + ph, D, S, 0.75)
        foot(p, side, V(0, y, z), pitch)
        swing = 20 * math.cos(TAU * (u + ph) - 0.6)              # arm opposite its leg, lagging: heavy
        addfk(p, side + "UpperArm", R(pitch=swing, roll=-5 * x))
        addfk(p, side + "LowerArm", R(pitch=-22 - 10 * math.sin(TAU * (u + ph))))
        addfk(p, side + "Hand", R(pitch=-10))
    curl_all(p, 32, spread=6)
    return p


def run(t, D=11.0, S=0.36, T=0.5):
    """the chase: a low, lunging sprint, head thrust forward, arms flailing, jaw chattering"""
    u = t / T
    p = base()
    p["loc"]["LowerTorso"] = V(0.12 * math.cos(TAU * u), -0.3, -1.0 - 0.28 * math.cos(2 * TAU * (u - 0.18)))
    addfk(p, "LowerTorso", R(pitch=14, yaw=11 * math.cos(TAU * u)))
    addfk(p, "UpperTorso", R(pitch=26 + 4 * math.cos(2 * TAU * u), yaw=-16 * math.cos(TAU * u), roll=3 * math.sin(TAU * u)))
    addfk(p, "Head", R(pitch=-42 + 4 * math.cos(2 * TAU * u), yaw=6 * math.cos(TAU * u + 2)))
    p["jaw"] = 12 + 12 * abs(math.sin(3 * TAU * u))
    for side, x in SIDES:
        ph = 0.0 if side == "Left" else 0.5
        y, z, pitch = gait(u + ph, D, S, 2.0, kick=1.6)
        foot(p, side, V(0, y + 0.3, z), pitch)
        c = math.cos(TAU * (u + ph) - 0.35)
        addfk(p, side + "UpperArm", R(pitch=-25 + 48 * c, roll=-14 * x))
        addfk(p, side + "LowerArm", R(pitch=-40 - 22 * math.sin(TAU * (u + ph))))
        addfk(p, side + "Hand", R(pitch=-20 + 15 * c))
    curl_all(p, 8, spread=14)                                      # claws spread wide
    return p


def stare(t):
    """frozen in a crouch, head cocked hard over, jaw stretched, claws splayed toward you"""
    L = 2.4
    p = base()
    p["loc"]["LowerTorso"] = V(0, 0, -1.15)
    addfk(p, "LowerTorso", R(pitch=8))
    addfk(p, "UpperTorso", R(pitch=20 + 2 * per(t, L, 30), roll=4 * per(t, L, 31)))
    addfk(p, "Head", R(pitch=-34 + 3 * per(t, L, 32), roll=34 + 6 * per(t, L, 33), yaw=6 * per(t, L, 34)))
    p["jaw"] = 24 + 2.5 * per(t, L / 6, 35)
    for side, x in SIDES:
        addfk(p, side + "UpperArm", R(pitch=-32 + 4 * per(t, L, 36 + x), roll=-14 * x))
        addfk(p, side + "LowerArm", R(pitch=-28))
        addfk(p, side + "Hand", R(pitch=-25))
    curl_all(p, -12, spread=16, t=t, L=L, seed=40)
    return p


def break_stance(t):
    """braced at the planks, claws raised"""
    L = 2.0
    p = base()
    p["loc"]["LowerTorso"] = V(0, -0.2, -0.85)
    addfk(p, "UpperTorso", R(pitch=26 + 3 * per(t, L, 50), yaw=4 * per(t, L, 51)))
    addfk(p, "Head", R(pitch=-18, roll=-8 + 4 * per(t, L, 52)))
    p["jaw"] = 18 + 4 * per(t, L / 2, 53)
    for side, x in SIDES:
        addfk(p, side + "UpperArm", R(pitch=-78 + 6 * per(t, L, 54 + x), roll=-12 * x))
        addfk(p, side + "LowerArm", R(pitch=-48))
        addfk(p, side + "Hand", R(pitch=-20))
    curl_all(p, 30, spread=10)
    return p


def swipe(t, side):
    """one plank torn away: the arm goes up, rips down and across, then back to the brace"""
    x = 1 if side == "Left" else -1
    p = break_stance(0.0)
    up = smooth(0.0, 0.12, t) * (1 - smooth(0.12, 0.22, t))
    hit = smooth(0.12, 0.2, t) * (1 - smooth(0.32, 0.6, t))
    addfk(p, side + "UpperArm", R(pitch=-75 * up + 70 * hit, roll=(18 * up - 30 * hit) * -x))
    addfk(p, side + "LowerArm", R(pitch=-30 * up + 35 * hit))
    addfk(p, "UpperTorso", R(pitch=-6 * up + 16 * hit, yaw=(-14 * up + 24 * hit) * -x))
    addfk(p, "Head", R(yaw=(10 * hit) * -x))
    p["jaw"] += 18 * hit
    for f in FINGERS:
        p["curl"][side + "Hand" + f] = 30 - 40 * up + 50 * hit
    return p


def blinded(t):
    """claws clamped over its face, head thrashing, staggering, screaming"""
    L = 1.6
    p = base()
    p["loc"]["LowerTorso"] = V(0.3 * math.sin(TAU * t / L), 0.15, -0.5 + 0.1 * math.sin(2 * TAU * t / L))
    addfk(p, "LowerTorso", R(roll=5 * math.sin(TAU * t / L)))
    addfk(p, "UpperTorso", R(pitch=-10 + 6 * math.sin(2 * TAU * t / L), roll=-8 * math.sin(TAU * t / L + 0.5)))
    addfk(p, "Head", R(pitch=-12, yaw=28 * math.sin(2 * TAU * t / L), roll=10 * math.sin(TAU * t / L)))
    p["jaw"] = 32 + 4 * per(t, L / 4, 60)
    for side, x in SIDES:
        face = V(0.75 * x + 0.1 * per(t, L, 61 + x), -4.25 + 0.1 * per(t, L, 63 + x), 12.3 + 0.15 * per(t, L, 65 + x))
        hand_ik(p, side, face, R(pitch=-165, roll=-20 * x), 1.0, HAND_REST)
        # stagger: each foot steps out and back once per loop
        k = (t / L + (0 if side == "Left" else 0.5)) % 1
        step = math.sin(math.pi * smooth(0.1, 0.35, k)) if k < 0.35 else 0.0
        back = smooth(0.1, 0.35, k) * (1 - smooth(0.6, 0.85, k))
        foot(p, side, V(0.25 * x * back, 0.7 * back, 0.45 * step + 0.35 * math.sin(math.pi * smooth(0.6, 0.85, k)) * (0.6 < k < 0.85)))
    curl_all(p, 55, spread=10, t=t, L=L, seed=67)
    return p


def flinch(t):
    """recoils from the light: head wrenched away, forearms thrown up across its face"""
    a = smooth(0.0, 0.07, t) * (1 - smooth(0.25, 0.7, t))
    p = base()
    p["loc"]["LowerTorso"] = V(0, 0.35 * a, -0.25 * a)
    addfk(p, "UpperTorso", R(pitch=-18 * a, yaw=16 * a, roll=8 * a))
    addfk(p, "Head", R(pitch=-26 * a, yaw=34 * a, roll=-14 * a))
    p["jaw"] = 5 + 34 * a
    for side, x in SIDES:
        addfk(p, side + "UpperArm", R(pitch=-100 * a, roll=26 * x * a))
        addfk(p, side + "LowerArm", R(pitch=-105 * a))
        addfk(p, side + "Hand", R(pitch=-35 * a))
    curl_all(p, 28 + 32 * a, spread=8)
    return p


WINDUP = 0.34   # BruteAI: the blow lands this long after the swing starts


def attack(t, kind):
    w = smooth(0.0, WINDUP * 0.8, t) * (1 - smooth(WINDUP * 0.8, WINDUP, t))   # wind up
    s = smooth(WINDUP - 0.08, WINDUP, t) * (1 - smooth(WINDUP + 0.14, 0.9, t))  # the blow, then recover
    p = base()
    p["jaw"] = 8 + 14 * w + 38 * s
    if kind == 1:
        # right arm hauled up behind its head, body coiled... then down like an axe
        addfk(p, "RightUpperArm", R(pitch=-172 * w - 72 * s, roll=10 * w))
        addfk(p, "RightLowerArm", R(pitch=-70 * w - 5 * s))
        addfk(p, "UpperTorso", R(pitch=-14 * w + 20 * s, yaw=-22 * w + 16 * s))
        addfk(p, "Head", R(pitch=-16 * w - 8 * s))
        addfk(p, "LeftUpperArm", R(pitch=-30 * w - 20 * s, roll=-10 * w))
        addfk(p, "LeftLowerArm", R(pitch=-30 * (w + s)))
        rc = 60 * s - 20 * w
        for f in FINGERS:
            p["curl"]["RightHand" + f] = 20 + rc
    elif kind == 2:
        # left arm wound across its chest, then a backhand that rips outward, torso unwinding
        addfk(p, "LeftUpperArm", R(pitch=-75 * w - 85 * s, roll=65 * w - 70 * s))
        addfk(p, "LeftLowerArm", R(pitch=-85 * w - 10 * s))
        addfk(p, "UpperTorso", R(pitch=6 * w + 18 * s, yaw=-26 * w + 34 * s))
        addfk(p, "Head", R(yaw=-12 * w + 22 * s, roll=8 * s))
        addfk(p, "RightUpperArm", R(pitch=-20 * s, roll=20 * s))
        for f in FINGERS:
            p["curl"]["LeftHand" + f] = 10 + 50 * s
    else:
        # both arms thrown up high, then slammed down together, all its weight behind them
        for side, x in SIDES:
            addfk(p, side + "UpperArm", R(pitch=-175 * w - 68 * s, roll=-12 * x * w))
            addfk(p, side + "LowerArm", R(pitch=-45 * w - 5 * s))
            for f in FINGERS:
                p["curl"][side + "Hand" + f] = 10 + 55 * s
        addfk(p, "UpperTorso", R(pitch=-16 * w + 26 * s))
        addfk(p, "Head", R(pitch=-22 * w - 6 * s))
    for side, x in SIDES:
        for f in FINGERS:
            p["curl"].setdefault(side + "Hand" + f, 28)
    return p


CRAWL_DROP = 3.0   # its root is this much lower while crawling (BruteAI's CrawlHipHeight)


def crawl(t, D=6.5, S=0.6, T=0.8):
    """on all fours through the low passages: spider-quick, elbows out, head craned forward"""
    u = t / T
    p = base()
    p["loc"]["LowerTorso"] = V(0.12 * math.cos(TAU * u), 0.4, -CRAWL_DROP - 0.12 * math.cos(2 * TAU * u))
    addfk(p, "LowerTorso", R(pitch=48, yaw=8 * math.cos(TAU * u), roll=4 * math.cos(TAU * u)))
    addfk(p, "UpperTorso", R(pitch=30, yaw=-10 * math.cos(TAU * u)))
    addfk(p, "Head", R(pitch=-78 + 4 * math.cos(2 * TAU * u), yaw=6 * math.cos(TAU * u)))
    p["jaw"] = 16 + 6 * abs(math.sin(2 * TAU * u))
    floor = V(0, 0, 0.32)
    for side, x in SIDES:
        # diagonal pairs: left hand with the right foot
        hp = 0.0 if side == "Left" else 0.5
        fp = 0.5 if side == "Left" else 0.0
        y, z, _ = gait(u + hp, D, S, 0.9)
        hand = V(2.7 * x, -5.6 + y, 0) + floor + V(0, 0, z)
        hand_ik(p, side, hand, R(pitch=-78, roll=-10 * x), 1.0, HAND_REST)
        y, z, pitch = gait(u + fp, D, S, 0.8)
        foot(p, side, V(0.25 * x, 1.6 + y, z), pitch * 0.6)
    curl_all(p, 40, spread=10)
    return p


def emerge(t):
    """dragging itself up out of the floor: folded low, claws hauling at the air above it"""
    L = 1.2
    p = base()
    p["loc"]["LowerTorso"] = V(0, 0.1, -2.3 + 0.15 * math.sin(2 * TAU * t / L))
    addfk(p, "LowerTorso", R(pitch=18))
    addfk(p, "UpperTorso", R(pitch=24 + 6 * math.sin(TAU * t / L), roll=6 * math.sin(TAU * t / L)))
    addfk(p, "Head", R(pitch=-36, yaw=18 * math.sin(TAU * t / L + 1), roll=10 * math.sin(2 * TAU * t / L)))
    p["jaw"] = 30 + 6 * math.sin(2 * TAU * t / L)
    for side, x in SIDES:
        k = (t / L + (0 if side == "Left" else 0.5)) % 1
        reach = math.sin(math.pi * k) ** 2                       # up high, then hauling down
        hand = V(2.3 * x, -2.8 - 0.6 * reach, 7.0 + 5.8 * reach)
        hand_ik(p, side, hand, R(pitch=-150 * reach - 40, roll=-15 * x), 1.0, HAND_REST)
        for f in FINGERS:
            p["curl"][side + "Hand" + f] = 70 - 70 * reach
    return p


def despawn(t):
    """sinking back into the floor, arched back, clawing at the air, screaming"""
    L = 1.4
    p = base()
    addfk(p, "LowerTorso", R(roll=6 * math.sin(TAU * t / L)))
    addfk(p, "UpperTorso", R(pitch=-18 + 6 * math.sin(2 * TAU * t / L), roll=-8 * math.sin(TAU * t / L)))
    addfk(p, "Head", R(pitch=-42, yaw=14 * math.sin(TAU * t / L + 0.7)))
    p["jaw"] = 34 + 4 * math.sin(3 * TAU * t / L)
    for side, x in SIDES:
        k = TAU * t / L + (0 if side == "Left" else math.pi)
        addfk(p, side + "UpperArm", R(pitch=-140 + 18 * math.sin(k), roll=(-30 - 10 * math.cos(k)) * x))
        addfk(p, side + "LowerArm", R(pitch=-18 + 10 * math.sin(k)))
        for f in FINGERS:
            p["curl"][side + "Hand" + f] = 35 + 30 * math.sin(k)
    return p


def scare(t):
    """the death-screen face: leaning in over you, arms wide, jaw at its widest, shaking"""
    L = 0.8
    p = base()
    p["loc"]["LowerTorso"] = V(0, -0.3, -0.35)
    addfk(p, "UpperTorso", R(pitch=16 + 2 * per(t, L, 70), roll=2 * per(t, L, 71)))
    addfk(p, "Head", R(pitch=-46 + 3 * per(t, L / 2, 72), yaw=4 * per(t, L / 2, 73)))
    p["jaw"] = 46 + 3 * per(t, L / 4, 74)
    for side, x in SIDES:
        addfk(p, side + "UpperArm", R(pitch=-72, roll=-48 * x))
        addfk(p, side + "LowerArm", R(pitch=-40))
    curl_all(p, -15, spread=18, t=t, L=L, seed=75)
    return p


def scare_wind(t):
    p = scare(0.0)
    p["fk"]["RightUpperArm"] = R(pitch=35, roll=35)
    p["fk"]["RightLowerArm"] = R(pitch=-70)
    addfk(p, "UpperTorso", R(yaw=-28))
    return p


def scare_strike(t):
    p = scare(0.0)
    p["fk"]["RightUpperArm"] = R(pitch=-98, roll=-10)
    p["fk"]["RightLowerArm"] = R(pitch=-4)
    addfk(p, "UpperTorso", R(pitch=12, yaw=22))
    p["jaw"] = 52
    for f in FINGERS:
        p["curl"]["RightHand" + f] = -20
    return p


# name: (function, seconds, loop, mask, extra)
UPPER = "upper"
FULL = "full"
CLIPS = {
    "Idle": (idle, 4.0, True, FULL, {}),
    "Walk": (walk, 1.4, True, FULL, {"stride": 4.8}),
    "Run": (run, 0.5, True, FULL, {"stride": 11.0}),
    "Stare": (stare, 2.4, True, FULL, {}),
    "BreakStance": (break_stance, 2.0, True, FULL, {}),
    "SwipeR": (lambda t: swipe(t, "Right"), 0.6, False, UPPER, {}),
    "SwipeL": (lambda t: swipe(t, "Left"), 0.6, False, UPPER, {}),
    "Blinded": (blinded, 1.6, True, FULL, {}),
    "Flinch": (flinch, 0.7, False, UPPER, {}),
    "Attack1": (lambda t: attack(t, 1), 0.9, False, UPPER, {}),
    "Attack2": (lambda t: attack(t, 2), 0.9, False, UPPER, {}),
    "Attack3": (lambda t: attack(t, 3), 0.9, False, UPPER, {}),
    "Crawl": (crawl, 0.8, True, FULL, {"stride": 6.5, "drop": CRAWL_DROP}),
    "Emerge": (emerge, 1.2, True, FULL, {}),
    "Despawn": (despawn, 1.4, True, FULL, {}),
    "Scare": (scare, 0.8, True, FULL, {}),
    "ScareWind": (scare_wind, 0.0, False, UPPER, {}),
    "ScareStrike": (scare_strike, 0.0, False, UPPER, {}),
}
