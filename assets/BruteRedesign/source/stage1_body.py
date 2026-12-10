"""Stage 1: sculpt the Brute's body as one organic, watertight mesh.
Built from metaballs (they blend like flesh): tapered limb chains, muscle masses, a hunched back with
spine knobs, a huge skull with an upper jaw and a separate lower jaw hanging open, and negative
metaballs hollowing the mouth and the tiny eye pits. Converted, voxel-remeshed and smoothed.
Saves stage1.blend + skeleton.json (joint positions reused by the rig stage)."""
import sys, math, json
sys.path.insert(0, "/home/claude/brute")
from common import *

reset()
K = 1 / 0.574          # metaball radius that gives a surface of radius 1 (measured: stiffness 2, threshold 0.6)

mb = bpy.data.metaballs.new("BruteMeta")
mb.resolution = mb.render_resolution = 0.07
mb.threshold = 0.6
meta = link(bpy.data.objects.new("BruteMeta", mb))


def ball(c, r, neg=False):
    e = mb.elements.new(type="BALL")
    e.co, e.radius, e.stiffness, e.use_negative = Vector(c), r * K, 2.0, neg
    return e


def ell(c, semi, rot=(0, 0, 0), neg=False, stiff=2.0):
    e = mb.elements.new(type="ELLIPSOID")
    r = max(semi)
    e.co, e.radius, e.stiffness, e.use_negative = Vector(c), r * K, stiff, neg
    e.size_x, e.size_y, e.size_z = semi[0] / r, semi[1] / r, semi[2] / r
    e.rotation = rot_euler(rot).to_quaternion()
    return e


def limb(pts, radii, steps=6):
    """tapered tube through pts: overlapping balls (smooth taper, bends follow the path)"""
    for (a, b), (ra, rb) in zip(zip(pts, pts[1:]), zip(radii, radii[1:])):
        a, b = Vector(a), Vector(b)
        n = max(2, int((b - a).length / (min(ra, rb) * 0.7)))
        for i in range(n):
            k = i / n
            ball(a.lerp(b, k), ra + (rb - ra) * k)
    ball(pts[-1], radii[-1])


J = {}  # joint positions for the rig


def j(n, p):
    J[n] = Vector(p)
    return J[n]


# ---- torso: starved waist, huge ribcage, hunched back -----------------------------------------
HC = Vector((0, -2.6, 12.35))   # head centre
j("Root", (0, 0.3, 6.6)); j("Waist", (0, 0.2, 7.85)); j("Chest", (0, -0.3, 9.6)); j("Neck", (0, -1.05, 11.05))
j("NeckTop", (0, -1.9, 11.7))
limb([J["Root"], J["Waist"], J["Chest"], (0, -0.55, 10.5), J["Neck"], J["NeckTop"]], [0.95, 0.72, 1.05, 1.0, 0.62, 0.55])
ell((0, -0.3, 9.55), (1.8, 1.3, 1.7), rot=(-14, 0, 0))          # ribcage
ell((0, 0.15, 10.8), (1.85, 1.0, 0.8), rot=(-32, 0, 0))      # trapezius hunch
ell((0, 0.45, 9.4), (1.55, 0.75, 1.35))                          # lats
ell((0, -0.15, 7.45), (0.95, 0.8, 0.85))                         # gut
ell((0, 0.25, 6.55), (1.2, 0.95, 0.75))                          # pelvis
for i in range(10):                                              # spine knobs down the hunched back
    k = i / 9
    z = 10.9 - k * 3.6
    y = 1.05 + 0.35 * math.sin(k * math.pi) - 0.55 * (1 - k) ** 3
    ball((0, y, z), 0.17 - 0.04 * k)

for s, x in (("Left", 1), ("Right", -1)):
    # shoulders + long hanging arms
    j(s + "Shoulder", (2.3 * x, -0.55, 10.3)); j(s + "Elbow", (2.95 * x, -0.4, 7.25)); j(s + "Wrist", (3.05 * x, -0.95, 4.2))
    ell((2.15 * x, -0.45, 10.2), (0.98, 0.88, 1.0))                 # deltoid
    ell((1.15 * x, -0.35, 10.45), (0.9, 0.55, 0.5), rot=(0, 0, -10 * x))  # collarbone mass
    limb([J[s + "Shoulder"], (2.7 * x, -0.45, 8.8), J[s + "Elbow"], (3.05 * x, -0.65, 6.0), J[s + "Wrist"]],
         [0.55, 0.47, 0.36, 0.38, 0.25])
    ell((2.8 * x, -0.25, 8.7), (0.42, 0.45, 0.95), rot=(0, 10 * x, 0))  # biceps/triceps
    ell((3.0 * x, -0.6, 6.4), (0.4, 0.42, 0.9), rot=(-8, 0, 0))     # forearm
    palm = j(s + "Hand", (3.08 * x, -1.15, 3.55))
    ell(palm + Vector((0, -0.05, -0.1)), (0.26, 0.38, 0.5), rot=(-15, 0, 0))
    # three long fingers (index, middle, thumb), ending in claws (claws are separate meshes)
    for f, (dx, dy, l) in {"Index": (0.12, -0.32, 1.05), "Middle": (-0.16, -0.18, 1.2), "Thumb": (0.36, -0.5, 0.7)}.items():
        dx *= x
        b = palm + Vector((dx * 0.6, dy * 0.4, -0.45))
        k1 = b + Vector((dx * 0.3, -0.2, -0.55 * l))
        k2 = k1 + Vector((dx * 0.2, -0.3, -0.5 * l))
        tip = k2 + Vector((dx * 0.1, -0.25, -0.3 * l))
        j(s + "Hand" + f + "1", b); j(s + "Hand" + f + "2", k1); j(s + "Hand" + f + "Tip", k2); j(s + "Hand" + f + "End", tip)
        limb([b, k1, k2, tip], [0.13, 0.1, 0.08, 0.065], steps=4)
    # legs
    j(s + "Hip", (1.0 * x, 0.35, 6.35)); j(s + "Knee", (1.3 * x, -0.5, 3.55)); j(s + "Ankle", (1.38 * x, 0.2, 0.62))
    j(s + "Toe", (1.42 * x, -0.95, 0.2))
    limb([J[s + "Hip"], (1.2 * x, -0.15, 5.0), J[s + "Knee"], (1.35 * x, -0.1, 2.0), J[s + "Ankle"]], [0.62, 0.52, 0.4, 0.33, 0.26])
    ell((1.15 * x, 0.05, 5.3), (0.6, 0.65, 1.1), rot=(18, 0, 0))   # thigh
    ell((1.34 * x, 0.15, 2.55), (0.4, 0.45, 0.95), rot=(12, 0, 0)) # calf
    limb([J[s + "Ankle"], (1.4 * x, -0.4, 0.35), J[s + "Toe"]], [0.26, 0.24, 0.17])
    ell((1.4 * x, -0.45, 0.25), (0.33, 0.65, 0.2))                 # long flat foot

# ---- the head: big skull, small brow, and a mouth that splits the face ---------------------
j("Head", HC)
ell(HC + Vector((0, 0.4, 0.55)), (1.45, 1.7, 1.4), rot=(-12, 0, 0))     # cranium, long to the back
ell(HC + Vector((0, -0.65, 0.45)), (1.3, 1.05, 0.72))                   # forehead
for x in (1, -1):
    ell(HC + Vector((1.25 * x, -0.65, -0.15)), (0.48, 0.75, 0.45))      # cheekbones
ell(HC + Vector((0, -0.85, -0.45)), (1.5, 1.15, 0.5), rot=(4, 0, 0))   # upper jaw: the top of the grin
# lower jaw hanging open, nearly as wide as the skull, the chin down on the chest
JAW_HINGE = j("Jaw", HC + Vector((0, 0.35, -0.7)))
ell(HC + Vector((0, -0.85, -2.75)), (1.35, 1.2, 0.38), rot=(35, 0, 0))
ell(HC + Vector((0, -1.7, -3.35)), (0.7, 0.4, 0.42), rot=(30, 0, 0))    # chin
for x in (1, -1):
    limb([HC + Vector((1.3 * x, 0.35, -0.55)), HC + Vector((1.3 * x, -0.1, -1.9)), HC + Vector((1.15 * x, -0.6, -2.7))],
         [0.38, 0.33, 0.3])                                              # jaw hinges (rami)
# hollow the mouth: a deep cavity between the jaws running back into the throat
MOUTH_C = HC + Vector((0, -0.8, -1.65))
ell(MOUTH_C, (1.15, 1.25, 0.8), rot=(14, 0, 0), neg=True, stiff=3.0)
ell(HC + Vector((0, 0.2, -1.5)), (0.75, 1.0, 0.55), rot=(10, 0, 0), neg=True, stiff=2.5)  # throat
# tiny, high, uneven eye pits
EYES = [HC + Vector((0.95, -1.42, 0.3)), HC + Vector((-1.0, -1.36, 0.22))]
for e in EYES:
    ball(e, 0.14, neg=True)

# ---- convert, remesh, smooth ---------------------------------------------------------------
dg = bpy.context.evaluated_depsgraph_get()
me = bpy.data.meshes.new_from_object(meta.evaluated_get(dg))
body = link(bpy.data.objects.new("Brute", me))
bpy.data.objects.remove(meta)
rm = body.modifiers.new("Remesh", "REMESH")
rm.mode, rm.voxel_size = "VOXEL", 0.035
sm = body.modifiers.new("Smooth", "SMOOTH")
sm.factor, sm.iterations = 0.5, 4
apply_mods(body)

json.dump({"joints": {k: list(v) for k, v in J.items()}, "mouth": list(MOUTH_C), "eyes": [list(e) for e in EYES],
           "head": list(HC)}, open(OUT + "/skeleton.json", "w"), indent=1)
zs = [v.co.z for v in body.data.vertices]
print("tris", tri_count(body), "height", min(zs), max(zs))
bpy.ops.wm.save_as_mainfile(filepath=OUT + "/stage1.blend")
