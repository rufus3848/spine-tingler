"""Stage 2: detail + game mesh.
- BruteHigh: stage-1 sculpt + asymmetry warp + flesh folds + wrinkled skin (bake source only)
- Brute: decimated game mesh (low poly), same shape before the fine detail
- Teeth: individually modelled, crooked, two rows, rooted in the gums by raycasting the mouth
- Claws: hooked cones on every finger, Eyes: tiny spheres at the back of the eye pits
Saves stage2.blend."""
import sys, math, json, random
sys.path.insert(0, "/home/claude/brute")
from common import *
from mathutils.bvhtree import BVHTree

LOW_TRIS = 7000         # body budget (teeth, claws and eyes come on top)
random.seed(1984)

bpy.ops.wm.open_mainfile(filepath=OUT + "/stage1.blend")
sk = json.load(open(OUT + "/skeleton.json"))
J = {k: Vector(v) for k, v in sk["joints"].items()}
HC, MC = Vector(sk["head"]), Vector(sk["mouth"])
base = bpy.data.objects["Brute"]


def tex(name, kind, size, **kw):
    t = bpy.data.textures.new(name, kind)
    t.noise_scale = size
    for k, v in kw.items():
        setattr(t, k, v)
    return t


# ---- the uneven anatomy goes on BOTH meshes (low-frequency warp: one shoulder higher, skull lumpy)
warp = base.modifiers.new("Warp", "DISPLACE")
warp.texture = tex("WarpTex", "CLOUDS", 2.2, noise_depth=1)
warp.strength, warp.mid_level = 0.16, 0.5
warp.texture_coords = "GLOBAL"
apply_mods(base)

# ---- high detail copy -----------------------------------------------------------------------
high = base.copy()
high.data = base.data.copy()
high.name = "BruteHigh"
link(high)
folds = high.modifiers.new("Folds", "DISPLACE")
folds.texture = tex("FoldTex", "VORONOI", 0.32, distance_metric="DISTANCE", color_mode="INTENSITY", noise_intensity=1.0)
folds.strength, folds.mid_level, folds.texture_coords = -0.045, 0.0, "GLOBAL"   # creases sink in
wr = high.modifiers.new("Wrinkles", "DISPLACE")
wr.texture = tex("WrinkleTex", "DISTORTED_NOISE", 0.14, distortion=2.0)
wr.strength, wr.mid_level, wr.texture_coords = 0.011, 0.5, "GLOBAL"
flesh = high.modifiers.new("Flesh", "DISPLACE")                 # broad, soft lumps under the skin
flesh.texture = tex("FleshTex", "CLOUDS", 0.28, noise_depth=2)
flesh.strength, flesh.mid_level, flesh.texture_coords = 0.035, 0.5, "GLOBAL"
pores = high.modifiers.new("Pores", "DISPLACE")
pores.texture = tex("PoreTex", "CLOUDS", 0.035, noise_depth=0)
pores.strength, pores.mid_level, pores.texture_coords = 0.005, 0.5, "GLOBAL"
apply_mods(high)

# ---- game mesh ------------------------------------------------------------------------------
dec = base.modifiers.new("Decimate", "DECIMATE")
dec.ratio = LOW_TRIS / tri_count(base)
dec.use_collapse_triangulate = True
apply_mods(base)
activate(base)
bpy.ops.object.shade_smooth()

# raycasting helper on the (pre-detail) game shape
bvh = BVHTree.FromObject(high, bpy.context.evaluated_depsgraph_get())


def cast(origin, d, dist=3.0):
    loc, nrm, idx, dd = bvh.ray_cast(origin, d.normalized(), dist)
    return loc, nrm


# ---- teeth ----------------------------------------------------------------------------------
tbm = bmesh.new()


def tooth(root, axis, length, radius, bend_dir, sides=6):
    """a crooked, slightly hooked cone with its root buried in the gum"""
    axis = axis.normalized()
    side = axis.orthogonal().normalized()
    up = axis.cross(side)
    rings = []
    segs = 3
    pts = []
    for i in range(segs + 1):
        k = i / segs
        p = root - axis * 0.12 + axis * (length + 0.12) * k + bend_dir * (k * k) * length * 0.35
        pts.append(p)
    for i, p in enumerate(pts[:-1]):
        k = i / segs
        r = radius * (1 - k) ** 0.8 * random.uniform(0.9, 1.1)
        ring = []
        for s in range(sides):
            a = 2 * math.pi * s / sides
            # flattened like a blade, not a perfect cone
            ring.append(tbm.verts.new(p + side * math.cos(a) * r * 1.25 + up * math.sin(a) * r * 0.7))
        rings.append(ring)
    tip = tbm.verts.new(pts[-1])
    for ra, rb in zip(rings, rings[1:]):
        for s in range(sides):
            tbm.faces.new((ra[s], ra[(s + 1) % sides], rb[(s + 1) % sides], rb[s]))
    for s in range(sides):
        tbm.faces.new((rings[-1][s], rings[-1][(s + 1) % sides], tip))
    tbm.faces.new(list(reversed(rings[0])))


def gum_line(upper, angles, inset):
    """for each angle round the mouth (0 = straight ahead) find the rim of the upper (or lower) jaw"""
    out = []
    vdir = Vector((0, 0, 1 if upper else -1))
    for a in angles:
        d = Vector((math.sin(a), -math.cos(a), 0))
        best = None
        r = 0.2
        while r < 2.4:
            o = MC + d * r + Vector((0, 0, 0.0 if upper else 0.1))
            loc, nrm = cast(o, vdir, 1.3)
            if loc is not None and nrm.dot(vdir) < -0.2:   # a gum surface facing into the mouth
                best = (r, loc, nrm)
            r += 0.04
        if best:
            r, loc, nrm = best
            o = MC + d * (r - inset)
            loc, nrm = cast(o, vdir, 1.5)
            if loc is not None:
                out.append((a, loc, nrm, d))
    return out


TOOTH_COUNT = 0
for upper in (True, False):
    for row, (n, inset, lmin, lmax, rmin, rmax) in enumerate(((24, 0.12, 0.5, 1.05, 0.1, 0.17), (15, 0.45, 0.28, 0.6, 0.07, 0.11))):
        span = math.radians(94 if row == 0 else 78)
        angles = [-span + 2 * span * (i + random.uniform(-0.3, 0.3)) / (n - 1) for i in range(n)]
        for a, loc, nrm, d in gum_line(upper, angles, inset):
            if random.random() < 0.06:
                continue                                    # a gap where a tooth is missing
            axis = nrm + Vector((0, 0, -0.5 if upper else 0.5)) + d * 0.2   # into the mouth, splayed a little outward
            axis += Vector((random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3), random.uniform(-0.15, 0.15)))
            length = random.uniform(lmin, lmax)
            if row == 0 and random.random() < 0.18:
                length *= 1.6                               # the odd long fang
            if row == 0 and random.random() < 0.1:
                length *= 0.45                              # the odd broken stump
            inward = (Vector((0, 0, 0)) - d) * 0.6           # tips hook back towards the throat
            tooth(loc, axis, length, random.uniform(rmin, rmax), inward)
            TOOTH_COUNT += 1
teeth = mesh_obj("Teeth", tbm)

# ---- claws on every finger ------------------------------------------------------------------
cbm = bmesh.new()
tbm = cbm
for s in ("Left", "Right"):
    for f in ("Index", "Middle", "Thumb"):
        a, b = J[s + "Hand" + f + "Tip"], J[s + "Hand" + f + "End"]
        d = (b - a).normalized()
        tooth(b - d * 0.08, d, 0.55 if f != "Thumb" else 0.4, 0.075, Vector((0, -0.6, 0.25)), sides=6)
claws = mesh_obj("Claws", cbm)

# ---- eyes: tiny spheres sunk into the back of each pit ---------------------------------------
ebm = bmesh.new()
for e in sk["eyes"]:
    e = Vector(e)
    loc, nrm = cast(e, Vector((0, 1, 0.1)), 1.0)
    c = (loc + nrm * 0.05) if loc is not None else e
    m = Matrix.Translation(c)
    bmesh.ops.create_uvsphere(ebm, u_segments=8, v_segments=6, radius=0.055, matrix=m)
eyes = mesh_obj("Eyes", ebm)

for o in (teeth, claws, eyes):
    activate(o)
    bpy.ops.object.shade_smooth()
print("teeth", TOOTH_COUNT, "tris body", tri_count(base), "teeth", tri_count(teeth), "claws", tri_count(claws),
      "eyes", tri_count(eyes), "high", tri_count(high))
bpy.ops.wm.save_as_mainfile(filepath=OUT + "/stage2.blend")
