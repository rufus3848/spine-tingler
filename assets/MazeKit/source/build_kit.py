# STONE MAZE KIT (Blender 4.0, headless):
#   "C:\Program Files\Blender Foundation\Blender 4.0\blender.exe" -b --factory-startup --python assets/MazeKit/source/build_kit.py
#
# Builds the modular kit the Stone Maze (TombGenerator.buildMaze) is dressed with, paints every texture from
# the same layouts the geometry is built from (so joints, chips and cracks line up), and exports GLBs to
# assets/MazeKit/export plus kit.json (each mesh's bounding box, for placing them in code).
#
# Units: 1 Blender unit = 1 stud (a GLB arrives in Studio at 1 m = 1 stud). Design axes: X = along the
# wall, Y = through the wall (+Y = the front face), Z = up. In Studio a part's axes come out as
# (-X, Z, Y): the length runs along the part's X, up is the part's Y, the front face is the part's +Z.
#
# Sizes match TombGenerator's maze constants (keep them in step):
#   PITCH = one corridor cell (pier centre to pier centre), WALL_T = wall thickness, H = wall height,
#   PIER = square pier width, IMPOST = height the arches spring from.
import bpy, bmesh, json, math, os, sys
import numpy as np
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import tex
from tex import fbm, box_blur, normal_map, mix, srgb, stamp_line, crack_path

ROOT = os.path.normpath(os.path.join(HERE, ".."))
TEX = os.path.join(ROOT, "textures")
OUT = os.path.join(ROOT, "export")
os.makedirs(TEX, exist_ok=True)
os.makedirs(OUT, exist_ok=True)

PITCH = 316 / 15  # 21.0667: (MAZE_SIZE 3.6 x 90 - 2 x 4) / 15 cells
WALL_T = 3.0
H = 36.0
PIER = 4.4
IMPOST = 24.0
RES = 1024
STONE_TILE = 8.0  # studs one repeat of the tileable stone covers

# ---------------------------------------------------------------- materials / images
def save_image(name, arr, colour=True):
    h, w = arr.shape[:2]
    if arr.ndim == 2:
        arr = np.dstack([arr, arr, arr])
    rgba = np.ones((h, w, 4), np.float32)
    rgba[..., :3] = np.clip(arr, 0, 1)
    img = bpy.data.images.new(name, w, h, alpha=False, float_buffer=False)
    img.pixels.foreach_set(rgba.ravel())
    path = os.path.join(TEX, name + ".png")
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    img.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    return img


def make_material(name, col, nrm, rough):
    """Principled material with colour / normal / roughness maps (exports as glTF PBR)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    L = nt.links.new
    ci = nt.nodes.new("ShaderNodeTexImage"); ci.image = save_image(name + "_c", col, True)
    L(ci.outputs["Color"], bsdf.inputs["Base Color"])
    ni = nt.nodes.new("ShaderNodeTexImage"); ni.image = save_image(name + "_n", nrm, False)
    nm = nt.nodes.new("ShaderNodeNormalMap")
    L(ni.outputs["Color"], nm.inputs["Color"]); L(nm.outputs["Normal"], bsdf.inputs["Normal"])
    ri = nt.nodes.new("ShaderNodeTexImage"); ri.image = save_image(name + "_r", np.dstack([rough] * 3), False)
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    L(ri.outputs["Color"], sep.inputs["Color"]); L(sep.outputs["Green"], bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = 0.0
    return m


# ---------------------------------------------------------------- mesh helpers
class MeshBuilder:
    """Collects verts/faces/uvs from many small bmesh pieces into one mesh."""
    def __init__(self):
        self.verts, self.faces, self.uvs = [], [], []

    def add_bm(self, bm, uvfn):
        base = len(self.verts)
        bm.verts.index_update()
        for v in bm.verts:
            self.verts.append(tuple(v.co))
        for f in bm.faces:
            idx = [base + v.index for v in f.verts]
            self.faces.append(idx)
            self.uvs.append([uvfn(Vector(v.co), f.normal) for v in f.verts])

    def build(self, name, mat):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        uvl = me.uv_layers.new(name="UVMap")
        k = 0
        for poly, fuv in zip(me.polygons, self.uvs):
            for li, uv in zip(poly.loop_indices, fuv):
                uvl.data[li].uv = uv
        me.validate()
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        bpy.context.collection.objects.link(ob)
        return ob


def bevel_box(size, bevel, r=None, chip=0.0, jitter=0.0, drop_dirs=()):
    """A chamfered box (centred on the origin) as a fresh bmesh. chip = chance each corner is knocked
    off; jitter = random vertex noise; drop_dirs = normals of faces to delete (hidden sides)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    b = min(bevel, min(size) * 0.3)
    if b > 0.005:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=1, affect="EDGES", profile=0.5)
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    if r is not None and chip > 0:
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    if r.random() < chip:
                        c = r.uniform(0.15, 0.45) * min(size)
                        for v in bm.verts:
                            if v.co.x * sx > hx - c and v.co.y * sy > hy - c and v.co.z * sz > hz - c:
                                v.co.x -= sx * c * r.uniform(0.3, 0.7)
                                v.co.y -= sy * c * r.uniform(0.3, 0.7)
                                v.co.z -= sz * c * r.uniform(0.3, 0.7)
    if r is not None and jitter > 0:
        for v in bm.verts:
            v.co += Vector(r.normal(0, jitter, 3))
    bm.normal_update()
    if drop_dirs:
        dead = [f for f in bm.faces if any(f.normal.dot(Vector(d)) > 0.7 for d in drop_dirs)]
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    return bm


def box_uv(scale, offset=(0.0, 0.0)):
    """World-scale box projection onto a tileable texture."""
    def fn(co, n):
        ax = max(range(3), key=lambda i: abs(n[i]))
        if ax == 0:
            u, v = co.y, co.z
        elif ax == 1:
            u, v = co.x, co.z
        else:
            u, v = co.x, co.y
        return (u / scale + offset[0], v / scale + offset[1])
    return fn


def place(bm, mat):
    bmesh.ops.transform(bm, matrix=mat, verts=bm.verts)
    bm.normal_update()
    return bm


# ---------------------------------------------------------------- tileable materials
def tile_stone(seed=11):
    """Dressed limestone, seamless over STONE_TILE studs: piers, arches and the loose stone props."""
    n = RES
    big = fbm(n, n, 3, seed, 6, tile=True)
    mid = fbm(n, n, 12, seed + 1, 5, tile=True)
    fine = fbm(n, n, 48, seed + 2, 3, tile=True)
    pits = np.clip(-fbm(n, n, 30, seed + 3, 3, tile=True) - 0.18, 0, 1) * 4
    h = big * 0.12 + mid * 0.05 + fine * 0.015 - pits * 0.04
    base = srgb(80, 77, 72)
    col = np.ones((n, n, 3), np.float32) * base
    col = mix(col, srgb(70, 68, 66), np.clip(big * 2 + 0.5, 0, 1))
    col = mix(col, srgb(104, 99, 90), np.clip(mid * 3, 0, 1) * 0.45)
    col = mix(col, srgb(30, 27, 24), np.clip(fbm(n, n, 5, seed + 4, 5, tile=True) * 2.5, 0, 1) * 0.5)  # grime
    col = mix(col, srgb(40, 38, 36), np.clip(pits, 0, 1))
    col *= (1 + fine[..., None] * 0.6)
    rough = np.clip(0.82 + fine * 0.3 + pits * 0.1, 0, 1)
    px = n / STONE_TILE
    return make_material("MK_Stone", col, normal_map(h, px, px, 1.4, wrap=True), rough)


def tile_iron(seed=21):
    n = 512
    rust = fbm(n, n, 4, seed, 6, tile=True)
    pit = fbm(n, n, 40, seed + 1, 3, tile=True)
    col = np.ones((n, n, 3), np.float32) * srgb(34, 33, 34)
    r = np.clip(rust * 2.4 + 0.3, 0, 1)
    col = mix(col, srgb(86, 46, 24), r * 0.8)
    col = mix(col, srgb(52, 30, 18), np.clip(pit * 3, 0, 1) * r)
    h = rust * 0.05 + pit * 0.02
    m = make_material("MK_Iron", col, normal_map(h, n / 4, n / 4, 1.5, wrap=True), np.clip(0.55 + r * 0.4, 0, 1))
    next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED").inputs["Metallic"].default_value = 0.6
    return m


def tile_wood(seed=31):
    n = 512
    y = np.arange(n)[:, None] / n
    grain = fbm(n, n, 2, seed, 6, tile=True, aspect=0.06)
    streak = np.sin((y * 40 + grain * 8) * np.pi) * 0.5 + 0.5
    rot = fbm(n, n, 6, seed + 1, 5, tile=True)
    col = np.ones((n, n, 3), np.float32) * srgb(58, 42, 28)
    col = mix(col, srgb(36, 26, 18), streak * 0.6)
    col = mix(col, srgb(22, 20, 18), np.clip(rot * 3, 0, 1))
    h = streak * 0.02 + rot * 0.03
    return make_material("MK_Wood", col, normal_map(h, n / 4, n / 4, 1.2, wrap=True), np.clip(0.8 + rot * 0.2, 0, 1))


def tile_root(seed=41):
    n = 512
    g = fbm(n, n, 2, seed, 6, tile=True, aspect=0.15)
    col = np.ones((n, n, 3), np.float32) * srgb(48, 38, 28)
    col = mix(col, srgb(80, 66, 50), np.clip(g * 3 + 0.4, 0, 1) * 0.6)
    col = mix(col, srgb(20, 18, 14), np.clip(-g * 3, 0, 1) * 0.6)
    return make_material("MK_Root", col, normal_map(g * 0.04, n / 3, n / 3, 1.0, wrap=True), np.clip(0.85 + g * 0.2, 0, 1))


# ---------------------------------------------------------------- the walls
WALL_VARIANTS = {
    # bevel, chip chance, recess (how far blocks sit back, random), missing blocks, cracks, moss, tone
    "Ashlar": dict(bevel=0.10, chip=0.10, recess=0.05, missing=0, cracks=3, moss=0.0, tone=(98, 94, 88), seed=101),
    "Worn": dict(bevel=0.22, chip=0.30, recess=0.12, missing=0, cracks=6, moss=0.15, tone=(88, 84, 78), seed=202),
    "Cracked": dict(bevel=0.16, chip=0.35, recess=0.18, missing=2, cracks=16, moss=0.05, tone=(84, 80, 76), seed=303),
    "Mossy": dict(bevel=0.20, chip=0.25, recess=0.12, missing=1, cracks=8, moss=1.0, tone=(70, 74, 68), seed=404),
}
JOINT = 0.08  # half the mortar gap between blocks
BLOCK_D = 0.55  # how deep the dressed blocks are
BED = 0.3  # how far back the mortar bed sits behind the face (shallow pointing, not deep slots)


def wall_layout(r, L, Hh):
    """Courses of large dressed blocks: list of (u0, u1, v0, v1). Joints stagger course to course."""
    blocks, v = [], 0.0
    while v < Hh - 0.01:
        ch = r.uniform(2.6, 3.8)
        if v + ch > Hh - 1.6:
            ch = Hh - v
        u = -r.uniform(0.5, 3.0)
        row = []
        while u < L:
            ln = r.uniform(4.0, 8.0)
            a, b = max(0.0, u), min(L, u + ln)
            if b - a > 0.01:
                row.append([a, b])
            u += ln
        if len(row) > 1 and row[-1][1] - row[-1][0] < 1.6:
            row[-2][1] = row.pop()[1]
        if len(row) > 1 and row[0][1] - row[0][0] < 1.6:
            row[1][0] = row.pop(0)[0]
        for a, b in row:
            blocks.append((a, b, v, v + ch))
        v += ch
    return blocks


def build_wall(name, P):
    r = np.random.default_rng(P["seed"])
    L = PITCH
    blocks = wall_layout(r, L, H)
    n = RES
    pu, pv = n / L, n / H  # pixels per stud
    # which blocks are gone (a hole down to the rubble core), which are pushed out of line
    order = r.permutation(len(blocks))
    missing = set()
    for i in order:
        if len(missing) >= P["missing"]:
            break
        u0, u1, v0, v1 = blocks[i]
        if 3 < v0 < H - 6 and 2 < u0 and u1 < L - 2:
            missing.add(int(i))
    recess = [r.uniform(0, P["recess"]) for _ in blocks]
    gaps = [r.uniform(0.04, 0.13) for _ in blocks]  # joint width varies block to block
    odd = [r.random() < 0.12 for _ in blocks]  # the odd block cut from a different bed of stone
    tilt = [r.normal(0, 0.012 * (1 + P["chip"] * 3)) for _ in blocks]

    # ---- texture: height, colour, roughness painted over the same layout
    h = np.full((n, n), -BED, np.float32)  # mortar bed
    col = np.zeros((n, n, 3), np.float32)
    tone = srgb(*P["tone"])
    mott = fbm(n, n, 8, P["seed"], 6, aspect=H / L)
    fine = fbm(n, n, 70, P["seed"] + 1, 3, aspect=H / L)
    pitsn = np.clip(-fbm(n, n, 40, P["seed"] + 2, 3, aspect=H / L) - 0.15, 0, 1) * 3
    mortar = srgb(46, 44, 40) * (1 + fine[..., None])
    col[:] = mortar
    edge = np.zeros((n, n), np.float32)  # 1 at a block's edge, 0 in its middle
    core = np.zeros((n, n), np.float32)
    for i, (u0, u1, v0, v1) in enumerate(blocks):
        g = gaps[i]
        x0, x1 = int((u0 + g) * pu), int(math.ceil((u1 - g) * pu))
        y0, y1 = int((v0 + g) * pv), int(math.ceil((v1 - g) * pv))
        if x1 <= x0 or y1 <= y0:
            continue
        if i in missing:
            core[y0:y1, x0:x1] = 1
            continue
        yy, xx = np.mgrid[y0:y1, x0:x1]
        d = np.minimum(np.minimum((xx - x0) / pu, (x1 - xx) / pu), np.minimum((yy - y0) / pv, (y1 - yy) / pv))
        bev = P["bevel"] * 1.3
        ch = np.clip(d / bev, 0, 1)
        h[y0:y1, x0:x1] = -recess[i] - (1 - np.sqrt(ch)) * 0.18
        edge[y0:y1, x0:x1] = 1 - ch
        shade = r.uniform(-0.2, 0.16)
        warm = r.uniform(-1, 1) * 0.012 + (0.02 if odd[i] else 0.0)  # a hair warmer or cooler, never a colour
        hue = np.array([warm, warm * 0.5, -warm * 0.6], np.float32)
        col[y0:y1, x0:x1] = tone * (1 + shade) + hue
    # rubble core where blocks have fallen out
    if core.any():
        peb = fbm(n, n, 60, P["seed"] + 9, 3, aspect=H / L)
        h = np.where(core > 0, -BED - 0.25 + peb * 0.25, h)
        col = mix(col, srgb(36, 33, 30) * (1 + peb[..., None] * 1.5), core)
    # mottling, pits, surface grain on the stone
    stone = (edge < 1).astype(np.float32) * (1 - core)
    h += (mott * 0.06 + fine * 0.02 - pitsn * 0.05) * stone
    col *= 1 + (mott[..., None] * 0.35 + fine[..., None] * 0.25) * stone[..., None]
    col = mix(col, srgb(30, 28, 26), np.clip(pitsn, 0, 1) * stone * 0.8)
    # grime in the joints and round the block edges (soot and dirt collect there)
    jointy = box_blur(1 - stone, 3)
    col *= (1 - np.clip(jointy * 0.9 + edge * 0.25, 0, 0.75))[..., None]
    # cracks (dark, cut into the stone)
    crack = np.full((n, n), 10.0, np.float32)
    for _ in range(P["cracks"]):
        pts = crack_path(r, r.uniform(0, n), r.uniform(0, n), r.uniform(60, 260), 4, 0.5)
        stamp_line(crack, pts, r.uniform(0.8, 1.8), 0.0)
        if r.random() < 0.5:
            stamp_line(crack, pts[: len(pts) // 2], 3.5, 0.6)
    cmask = np.clip(1 - crack, 0, 1)
    h -= cmask * 0.12
    col = mix(col, srgb(14, 13, 12), cmask * 0.85)
    # water streaks running down from the joints, soot higher up, dirt splashed up the foot
    vrow = (np.arange(n)[:, None] + 0.5) / n * H
    streak = np.clip(fbm(n, n, 3, P["seed"] + 4, 4, aspect=12 * H / L) * 3, 0, 1)
    col = mix(col, srgb(22, 22, 20), streak * 0.35)
    foot = np.clip(1 - vrow / 5.0, 0, 1) ** 1.5 * (0.6 + 0.4 * (fbm(n, n, 6, P["seed"] + 5, 4, aspect=H / L) + 0.5))
    col = mix(col, srgb(28, 24, 20), foot * 0.75)
    soot = np.clip((vrow - 26) / 10, 0, 1) * (0.5 + mott * 1.5)
    col = mix(col, srgb(18, 17, 16), np.clip(soot, 0, 1) * 0.5)
    # moss and green-black algae creeping up from the floor and along the joints
    moss = np.zeros((n, n), np.float32)
    if P["moss"] > 0:
        mn = fbm(n, n, 10, P["seed"] + 6, 5, aspect=H / L)
        reach = np.clip(1 - vrow / (8 + 14 * P["moss"]), 0, 1)
        moss = np.clip((mn + 0.15) * 4 * P["moss"] * (reach + jointy * 0.8 + streak * 0.5), 0, 1)
        col = mix(col, srgb(34, 44, 26) * (1 + fine[..., None] * 0.8), moss * 0.85)
        h += moss * 0.03
    rough = np.clip(0.86 + fine * 0.2 - streak * 0.25 - moss * 0.1 + cmask * 0.1, 0.35, 1)
    mat = make_material("MK_Wall" + name, col, normal_map(h, pu, pv, 1.3), rough)

    # ---- geometry, both faces (the back face mirrors the front so the same texture fits)
    mb = MeshBuilder()
    half_t = WALL_T / 2

    def uv_face(side):
        def fn(co, nrm):
            u = (co.x + L / 2) if side > 0 else (L / 2 - co.x)
            return (u / L, co.z / H)
        return fn

    for side in (1, -1):
        for i, (u0, u1, v0, v1) in enumerate(blocks):
            if i in missing:
                # a few lumps of rubble left in the hole
                for _ in range(r.integers(2, 5)):
                    s = r.uniform(0.3, 0.7)
                    bm = bevel_box((s * 1.3, s, s * 0.8), 0.08, r, 0.5, 0.03, drop_dirs=[(0, -side, 0)])
                    cu, cv = r.uniform(u0 + 0.4, u1 - 0.4), r.uniform(v0 + 0.3, v1 - 0.4)
                    x = (cu - L / 2) * side
                    place(bm, Matrix.Translation((x, side * (half_t - BED - 0.2 + s * 0.4), cv)) @ Matrix.Rotation(r.uniform(0, 6.28), 4, "Y"))
                    mb.add_bm(bm, uv_face(side)); bm.free()
                continue
            w, hh = (u1 - u0) - 2 * gaps[i], (v1 - v0) - 2 * gaps[i]
            bm = bevel_box((w, BLOCK_D, hh), P["bevel"] * r.uniform(0.8, 1.3), r, P["chip"], 0.028, drop_dirs=[(0, -side, 0)])
            cu = (u0 + u1) / 2
            x = (cu - L / 2) * side
            y = side * (half_t - BLOCK_D / 2 - recess[i])
            m = Matrix.Translation((x, y, (v0 + v1) / 2)) @ Matrix.Rotation(tilt[i], 4, "Y")
            place(bm, m)
            mb.add_bm(bm, uv_face(side)); bm.free()
        # the mortar bed behind the blocks
        bm = bmesh.new()
        yb = side * (half_t - BED)
        vs = [bm.verts.new(c) for c in [(-L / 2, yb, 0), (L / 2, yb, 0), (L / 2, yb, H), (-L / 2, yb, H)]]
        f = bm.faces.new(vs if side < 0 else vs[::-1])
        bm.normal_update()
        if f.normal.y * side < 0:
            f.normal_flip()
        mb.add_bm(bm, uv_face(side)); bm.free()
    # end caps (normally hidden inside the piers)
    for sx in (-1, 1):
        bm = bmesh.new()
        x = sx * L / 2
        vs = [bm.verts.new(c) for c in [(x, -half_t, 0), (x, half_t, 0), (x, half_t, H), (x, -half_t, H)]]
        f = bm.faces.new(vs)
        bm.normal_update()
        if f.normal.x * sx < 0:
            f.normal_flip()
        mb.add_bm(bm, lambda co, nrm: ((co.y + half_t) / L, co.z / H)); bm.free()
    return mb.build("Wall" + name, mat)


# ---------------------------------------------------------------- piers, arches, hall pillars
def pier_bm(r, height, impost=True):
    """A square pier of stacked dressed courses on a stepped plinth, with an impost the arches spring from."""
    parts = []
    def add(bm):
        parts.append(bm)
    # plinth: two stepped courses
    add(place(bevel_box((PIER + 1.2, PIER + 1.2, 0.9), 0.12, r, 0.25, 0.01), Matrix.Translation((0, 0, 0.45))))
    add(place(bevel_box((PIER + 0.6, PIER + 0.6, 0.8), 0.1, r, 0.25, 0.01), Matrix.Translation((0, 0, 1.3))))
    z = 1.7
    k = 0
    while z < height - 0.05:
        if impost and abs(z - IMPOST) < 0.01:
            add(place(bevel_box((PIER + 0.5, PIER + 0.5, 0.7), 0.08, r, 0.2, 0.01), Matrix.Translation((0, 0, z + 0.35))))
            add(place(bevel_box((PIER + 1.0, PIER + 1.0, 0.6), 0.1, r, 0.25, 0.01), Matrix.Translation((0, 0, z + 1.0))))
            z += 1.3
            continue
        ch = r.uniform(1.8, 2.4)
        if impost and z < IMPOST and z + ch > IMPOST - 1.2:
            ch = IMPOST - z
        if z + ch > height - 1.0:
            ch = height - z
        # each course is two blocks with the joint turning 90 degrees course to course
        s = PIER - 0.02
        split = r.uniform(0.35, 0.65)
        for half in (0, 1):
            a = split if half == 0 else 1 - split
            if k % 2 == 0:
                size = (s * a - 0.08, s, ch - 0.1)
                cx = -s / 2 + s * split / 2 if half == 0 else s / 2 - s * (1 - split) / 2
                m = Matrix.Translation((cx, 0, z + ch / 2))
            else:
                size = (s, s * a - 0.08, ch - 0.1)
                cy = -s / 2 + s * split / 2 if half == 0 else s / 2 - s * (1 - split) / 2
                m = Matrix.Translation((0, cy, z + ch / 2))
            add(place(bevel_box(size, r.uniform(0.1, 0.2), r, 0.3, 0.012, drop_dirs=[(0, 0, -1), (0, 0, 1)]), m))
        z += ch
        k += 1
    return parts


def build_pier(name, seed, height=H):
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    for bm in pier_bm(r, height):
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    return mb.build(name, MAT["stone"])


def build_arch(name, seed, span):
    """Voussoir arch across a corridor, springing from the imposts of the two piers. Origin at the
    middle of the span on the springing line (z = 0 there); the kit.json box says where it sits."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    rad = span / 2
    ring, depth = 1.7, 3.0
    nseg = 13
    for i in range(nseg):
        a0 = math.pi * i / nseg + 0.006
        a1 = math.pi * (i + 1) / nseg - 0.006
        key = i == nseg // 2
        ro = rad + ring + (0.35 if key else 0)
        dd = depth + (0.3 if key else 0)
        bm = bmesh.new()
        pts = []
        for a in (a0, a1):
            for rr in (rad, ro):
                pts.append((math.cos(a) * rr, math.sin(a) * rr))
        vs = []
        for y in (-dd / 2, dd / 2):
            for (x, z) in pts:
                vs.append(bm.verts.new((x, y, z)))
        # pts order: a0-in, a0-out, a1-in, a1-out ; front y-, back y+
        F = lambda *ids: bm.faces.new([vs[j] for j in ids])
        F(0, 1, 3, 2); F(4, 6, 7, 5); F(0, 4, 5, 1); F(2, 3, 7, 6); F(1, 5, 7, 3); F(0, 2, 6, 4)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.1, segments=1, affect="EDGES", profile=0.5)
        for v in bm.verts:
            v.co += Vector(r.normal(0, 0.015, 3))
        bm.normal_update()
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    # springer blocks sitting on the imposts
    for sx in (-1, 1):
        bm = bevel_box((ring + 0.2, depth, 0.9), 0.12, r, 0.3, 0.01)
        place(bm, Matrix.Translation((sx * (rad + ring / 2), 0, -0.45)))
        mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    return mb.build(name, MAT["stone"])


# ---------------------------------------------------------------- floor flags
def build_floor(name, seed, damp):
    r = np.random.default_rng(seed)
    L = PITCH
    n = RES
    pu = n / L
    # rows of flagstones of random length; rows of random width
    flags, y = [], 0.0
    while y < L - 0.01:
        rw = r.uniform(2.4, 4.2)
        if y + rw > L - 1.4:
            rw = L - y
        x = -r.uniform(0, 2.5)
        while x < L:
            ln = r.uniform(2.8, 5.5)
            a, b = max(0.0, x), min(L, x + ln)
            if b - a > 0.8:
                flags.append((a, b, y, y + rw))
            elif flags and b - a > 0:
                f = flags[-1]; flags[-1] = (f[0], b, f[2], f[3])
            x += ln
        y += rw
    G = 0.07
    hgt = [r.uniform(0.0, 0.08) for _ in flags]
    hmap = np.full((n, n), -0.12, np.float32)
    col = np.zeros((n, n, 3), np.float32)
    fine = fbm(n, n, 60, seed + 1, 3)
    mott = fbm(n, n, 7, seed + 2, 6)
    wear = fbm(n, n, 4, seed + 3, 5)
    col[:] = srgb(26, 24, 22) * (1 + fine[..., None])
    edge = np.ones((n, n), np.float32)
    for i, (x0, x1, y0, y1) in enumerate(flags):
        a, b = int((x0 + G) * pu), int(math.ceil((x1 - G) * pu))
        c, d = int((y0 + G) * pu), int(math.ceil((y1 - G) * pu))
        if b <= a or d <= c:
            continue
        yy, xx = np.mgrid[c:d, a:b]
        dist = np.minimum(np.minimum(xx - a, b - xx), np.minimum(yy - c, d - yy)) / pu
        e = np.clip(dist / 0.25, 0, 1)
        hmap[c:d, a:b] = hgt[i] - (1 - np.sqrt(e)) * 0.08
        edge[c:d, a:b] = 1 - e
        t = r.uniform(-0.15, 0.15)
        col[c:d, a:b] = srgb(74, 72, 68) * (1 + t) + srgb(*r.uniform(-5, 5, 3))
    stone = (edge < 1).astype(np.float32)
    hmap += (mott * 0.04 + fine * 0.015) * stone
    col *= 1 + (mott[..., None] * 0.4 + fine[..., None] * 0.3) * stone[..., None]
    # worn smooth and paler down the middle where feet went, dirt packed into the joints and edges
    xs = (np.arange(n)[None, :] + 0.5) / n
    ys = (np.arange(n)[:, None] + 0.5) / n
    path = np.clip(1 - np.minimum(np.abs(xs - 0.5), np.abs(ys - 0.5)) / 0.32, 0, 1) * (0.6 + wear)
    col = mix(col, col * 1.15, np.clip(path, 0, 1) * stone * 0.5)
    joint = box_blur(1 - stone, 3)
    col *= (1 - np.clip(joint * 0.9 + edge * 0.3, 0, 0.8))[..., None]
    dirt = np.clip(fbm(n, n, 5, seed + 4, 5) * 3 + 0.1, 0, 1)
    col = mix(col, srgb(30, 26, 22), dirt * 0.6)
    crack = np.full((n, n), 10.0, np.float32)
    for _ in range(10):
        stamp_line(crack, crack_path(r, r.uniform(0, n), r.uniform(0, n), r.uniform(40, 160), 4, 0.6), r.uniform(0.7, 1.4), 0.0)
    cm = np.clip(1 - crack, 0, 1)
    hmap -= cm * 0.06
    col = mix(col, srgb(12, 11, 10), cm * 0.8)
    rough = np.clip(0.88 + fine * 0.2 - path * 0.12, 0.3, 1)
    if damp:
        wet = np.clip(fbm(n, n, 4, seed + 5, 5) * 3 + 0.2, 0, 1)
        col = mix(col, col * 0.55, wet)
        rough = np.clip(rough - wet * 0.55, 0.15, 1)
        moss = np.clip(joint * 2.5 * (fbm(n, n, 9, seed + 6, 4) + 0.4), 0, 1)
        col = mix(col, srgb(30, 40, 24), moss * 0.7)
    mat = make_material("MK_" + name, col, normal_map(hmap, pu, pu, 1.3), rough)
    mb = MeshBuilder()
    uv = lambda co, nrm: ((co.x + L / 2) / L, (co.y + L / 2) / L)
    for i, (x0, x1, y0, y1) in enumerate(flags):
        bm = bevel_box(((x1 - x0) - 2 * G, (y1 - y0) - 2 * G, 0.3), 0.12, r, 0.15, 0.006, drop_dirs=[(0, 0, -1)])
        place(bm, Matrix.Translation(((x0 + x1) / 2 - L / 2, (y0 + y1) / 2 - L / 2, 0.15 - 0.15 + hgt[i] - 0.0)) @ Matrix.Rotation(r.normal(0, 0.004), 4, "X"))
        # (flag tops at 0.15 + hgt; bodies go down into the bed)
        bmesh.ops.translate(bm, vec=(0, 0, 0.0), verts=bm.verts)
        mb.add_bm(bm, uv); bm.free()
    bm = bmesh.new()
    vs = [bm.verts.new(c) for c in [(-L / 2, -L / 2, -0.03), (L / 2, -L / 2, -0.03), (L / 2, L / 2, -0.03), (-L / 2, L / 2, -0.03)]]
    bm.faces.new(vs)
    mb.add_bm(bm, uv); bm.free()
    return mb.build(name, mat)


# ---------------------------------------------------------------- props
def build_sconce(name):
    """An old iron wall lamp: back plate, a bracket arm, and a caged oil lamp hanging from it.
    The flame sits at kit.json's 'flame' point."""
    r = np.random.default_rng(7)
    mb = MeshBuilder()
    uv = box_uv(2.0)
    def cyl(rad, depth, m, verts=10):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=verts, radius1=rad, radius2=rad, depth=depth)
        place(bm, m)
        mb.add_bm(bm, uv); bm.free()
    def bar(a, b, rad=0.07):
        a, b = Vector(a), Vector(b)
        d = b - a
        m = Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        cyl(rad, d.length, m, 6)
    # back plate on the wall (wall face is y = 0, the lamp stands out toward +y)
    bm = bevel_box((1.1, 0.16, 1.8), 0.05, r, 0.0, 0.0); place(bm, Matrix.Translation((0, 0.08, 0))); mb.add_bm(bm, uv); bm.free()
    for zz in (-0.6, 0.6):
        cyl(0.07, 0.12, Matrix.Translation((0, 0.2, zz)) @ Matrix.Rotation(math.pi / 2, 4, "X"), 6)
    # bracket: out, then curling down
    bar((0, 0.15, 0.3), (0, 1.3, 0.55), 0.08)
    bar((0, 1.3, 0.55), (0, 1.75, 0.35), 0.08)
    bar((0, 0.15, -0.5), (0, 1.0, 0.45), 0.06)
    # hook and chain stub
    bar((0, 1.75, 0.35), (0, 1.75, 0.0), 0.04)
    # the cage: top cap, bottom dish, six bars
    cz = -0.9
    cyl(0.32, 0.12, Matrix.Translation((0, 1.75, cz + 0.85)), 12)
    cyl(0.12, 0.25, Matrix.Translation((0, 1.75, cz + 1.0)), 8)
    cyl(0.38, 0.14, Matrix.Translation((0, 1.75, cz - 0.45)), 12)
    for k in range(6):
        a = k * math.pi / 3
        x, y = math.cos(a) * 0.33, 1.75 + math.sin(a) * 0.33
        bar((x, y, cz - 0.4), (x, y, cz + 0.8), 0.03)
    # the oil reservoir inside
    cyl(0.18, 0.3, Matrix.Translation((0, 1.75, cz - 0.25)), 10)
    return mb.build(name, MAT["iron"]), {"flame": [0, 1.75, cz + 0.05]}


def rock_bm(r, s):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
    sx, sy, sz = s * r.uniform(0.8, 1.4), s * r.uniform(0.7, 1.2), s * r.uniform(0.4, 0.8)
    for v in bm.verts:
        v.co = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz)) + Vector(r.normal(0, s * 0.12, 3))
    bm.normal_update()
    return bm


def build_rubble(name, seed, size=4.0, blocks=9, rocks=16):
    """A heap of fallen dressed blocks and broken stone (it came down from somewhere above)."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    for _ in range(blocks):
        w = r.uniform(1.2, 2.6)
        bm = bevel_box((w, w * r.uniform(0.5, 0.9), w * r.uniform(0.4, 0.7)), 0.12, r, 0.5, 0.03)
        ang = r.uniform(0, 6.28); dist = r.uniform(0, size * 0.45)
        z = max(0.2, w * 0.3 + r.uniform(0, 1.0) * (1 - dist / size))
        place(bm, Matrix.Translation((math.cos(ang) * dist, math.sin(ang) * dist, z)) @ Matrix.Rotation(r.uniform(-0.6, 0.6), 4, "X") @ Matrix.Rotation(r.uniform(0, 6.28), 4, "Z"))
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    for _ in range(rocks):
        s = r.uniform(0.15, 0.55)
        bm = rock_bm(r, s)
        ang = r.uniform(0, 6.28); dist = r.uniform(0, size * 0.65)
        place(bm, Matrix.Translation((math.cos(ang) * dist, math.sin(ang) * dist, s * 0.25)))
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    return mb.build(name, MAT["stone"])


def build_debris(name, seed):
    """Loose stones and chips spread along the foot of a wall."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    for _ in range(22):
        s = r.uniform(0.08, 0.4)
        bm = rock_bm(r, s)
        place(bm, Matrix.Translation((r.normal(0, 1.4), r.normal(0, 0.6), s * 0.2)))
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    return mb.build(name, MAT["stone"])


def build_roots(name, seed):
    """Roots forced through a crack high in a wall, hanging down its face (wall face at y = 0)."""
    r = np.random.default_rng(seed)
    objs = []
    for k in range(7):
        cu = bpy.data.curves.new(f"{name}_c{k}", "CURVE")
        cu.dimensions = "3D"
        sp = cu.splines.new("NURBS")
        n = 7
        sp.points.add(n - 1)
        x, y, z = r.normal(0, 0.6), 0.1, r.normal(0, 0.3)
        length = r.uniform(4, 10)
        for i in range(n):
            t = i / (n - 1)
            sp.points[i].co = (x + r.normal(0, 0.35) * t, y + 0.25 * math.sin(t * 3) + r.uniform(0, 0.25) * t, z - length * t, 1)
            sp.points[i].radius = 1 - 0.85 * t
        sp.use_endpoint_u = True
        cu.bevel_depth = r.uniform(0.07, 0.18)
        cu.bevel_resolution = 1
        cu.resolution_u = 4
        ob = bpy.data.objects.new(f"{name}_c{k}", cu)
        bpy.context.collection.objects.link(ob)
        objs.append(ob)
    # a knot of root where they come out of the wall
    bm = rock_bm(r, 0.6)
    me = bpy.data.meshes.new(name + "_knot"); bm.to_mesh(me); bm.free()
    kn = bpy.data.objects.new(name + "_knot", me); bpy.context.collection.objects.link(kn)
    objs.append(kn)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    ob.data.materials.clear()
    ob.data.materials.append(MAT["root"])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def build_ring(name):
    """An iron tethering ring set into the stone on a plate, a few links of chain still on it."""
    mb = MeshBuilder()
    uv = box_uv(2.0)
    r = np.random.default_rng(5)
    bm = bevel_box((0.9, 0.12, 0.9), 0.04, r); place(bm, Matrix.Translation((0, 0.06, 0))); mb.add_bm(bm, uv); bm.free()
    def torus(R0, r0, m):
        bm = bmesh.new()
        segs, sides = 16, 6
        rows = []
        for i in range(segs):
            a = 2 * math.pi * i / segs
            row = []
            for j in range(sides):
                b = 2 * math.pi * j / sides
                p = Vector(((R0 + r0 * math.cos(b)) * math.cos(a), r0 * math.sin(b), (R0 + r0 * math.cos(b)) * math.sin(a)))
                row.append(bm.verts.new(m @ p))
            rows.append(row)
        for i in range(segs):
            for j in range(sides):
                a, b = rows[i][j], rows[(i + 1) % segs][j]
                c, d = rows[(i + 1) % segs][(j + 1) % sides], rows[i][(j + 1) % sides]
                bm.faces.new((a, b, c, d))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mb.add_bm(bm, uv); bm.free()
    torus(0.1, 0.05, Matrix.Translation((0, 0.2, 0.15)))
    torus(0.42, 0.06, Matrix.Translation((0, 0.2, -0.3)) @ Matrix.Rotation(0.25, 4, "X"))
    for k in range(4):
        torus(0.16, 0.04, Matrix.Translation((0.05 * k, 0.25 + 0.02 * k, -0.75 - k * 0.27)) @ Matrix.Rotation(k * math.pi / 2, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    return mb.build(name, MAT["iron"])


def build_well(name, seed):
    """A dry well: a ring of dressed stones two courses high, a timber frame and a rotten winch."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    RAD, n = 3.0, 14
    for course in range(3):
        off = (course % 2) * math.pi / n
        for i in range(n):
            a = 2 * math.pi * i / n + off
            w = 2 * math.pi * RAD / n - 0.1
            bm = bevel_box((w, 1.0, 0.95), 0.1, r, 0.3, 0.012)
            place(bm, Matrix.Translation((math.cos(a) * RAD, math.sin(a) * RAD, 0.5 + course * 1.0)) @ Matrix.Rotation(a + math.pi / 2, 4, "Z"))
            mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    # coping stones on top
    for i in range(n):
        a = 2 * math.pi * (i + 0.5) / n
        bm = bevel_box((2 * math.pi * (RAD + 0.1) / n - 0.08, 1.4, 0.45), 0.12, r, 0.35, 0.01)
        place(bm, Matrix.Translation((math.cos(a) * (RAD + 0.1), math.sin(a) * (RAD + 0.1), 3.2)) @ Matrix.Rotation(a + math.pi / 2, 4, "Z"))
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    # black inside (the shaft): a cylinder wall going down
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=16, radius1=RAD - 0.5, radius2=RAD - 0.5, depth=3.0)
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    place(bm, Matrix.Translation((0, 0, 1.6)))
    mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    bm = bmesh.new()
    vs = [bm.verts.new((math.cos(2 * math.pi * i / 16) * (RAD - 0.5), math.sin(2 * math.pi * i / 16) * (RAD - 0.5), 0.6)) for i in range(16)]
    bm.faces.new(vs)
    bm.normal_update()
    mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    stone = mb.build(name + "Stone", MAT["stone"])
    # timber frame + winch (a second object; joined below so it's one mesh with two materials)
    wb = MeshBuilder()
    uvw = box_uv(4.0)
    for sx in (-1, 1):
        bm = bevel_box((0.55, 0.55, 7.2), 0.06, r, 0.3, 0.02)
        place(bm, Matrix.Translation((sx * (RAD + 0.4), 0, 3.6)) @ Matrix.Rotation(sx * 0.03, 4, "Y"))
        wb.add_bm(bm, uvw); bm.free()
    bm = bevel_box((2 * RAD + 1.6, 0.5, 0.5), 0.06, r, 0.3, 0.02)
    place(bm, Matrix.Translation((0, 0, 7.0)) @ Matrix.Rotation(0.04, 4, "Y"))
    wb.add_bm(bm, uvw); bm.free()
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=0.35, radius2=0.35, depth=2 * RAD + 0.4)
    place(bm, Matrix.Translation((0, 0, 5.6)) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    wb.add_bm(bm, uvw); bm.free()
    wood = wb.build(name + "Wood", MAT["wood"])
    return join([stone, wood], name)


def build_column(name, seed):
    """A fallen column: the stump on its base, two drums where they rolled, the capital face down."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    def drum(length, m, rad=1.9):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=20, radius1=rad, radius2=rad * 0.97, depth=length)
        for v in bm.verts:
            ang = math.atan2(v.co.y, v.co.x)
            flute = 1 - 0.035 * (0.5 + 0.5 * math.cos(ang * 10))
            v.co.x *= flute; v.co.y *= flute
            v.co += Vector(r.normal(0, 0.03, 3))
        bm.normal_update()
        rim = [e for e in bm.edges if len(e.link_faces) == 2 and any(abs(f.normal.z) > 0.9 for f in e.link_faces)]
        bmesh.ops.bevel(bm, geom=rim, offset=0.12, segments=1, affect="EDGES")
        place(bm, m)
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    bm = bevel_box((5.4, 5.4, 1.1), 0.15, r, 0.4, 0.02); place(bm, Matrix.Translation((0, 0, 0.55))); mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    drum(3.4, Matrix.Translation((0, 0, 2.8)))
    drum(3.6, Matrix.Translation((4.6, 1.0, 1.8)) @ Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Rotation(0.3, 4, "X"))
    drum(3.2, Matrix.Translation((8.2, -1.0, 1.75)) @ Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(0.6, 4, "Y"))
    bm = bevel_box((4.6, 4.6, 1.5), 0.2, r, 0.5, 0.03)
    place(bm, Matrix.Translation((-3.2, 3.4, 1.2)) @ Matrix.Rotation(0.5, 4, "X") @ Matrix.Rotation(0.4, 4, "Z"))
    mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    for _ in range(10):
        s = r.uniform(0.2, 0.6)
        bm = rock_bm(r, s); place(bm, Matrix.Translation((r.uniform(-2, 9), r.uniform(-3, 3), s * 0.25))); mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    return mb.build(name, MAT["stone"])


def build_plinth(name, seed):
    """A plinth for an urn or an idol: base, die and cornice."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    for (w, hgt, z) in ((4.8, 0.7, 0.35), (3.8, 2.2, 1.8), (4.4, 0.6, 3.2)):
        bm = bevel_box((w, w, hgt), 0.12, r, 0.3, 0.01)
        place(bm, Matrix.Translation((0, 0, z)))
        mb.add_bm(bm, box_uv(STONE_TILE, (r.random(), r.random()))); bm.free()
    return mb.build(name, MAT["stone"])


def build_tablet(name, seed):
    """A carved stone tablet set into the wall: a border and rows of worn, unreadable marks
    (somebody's warning, or a count). Front face toward +y, back on the wall at y = 0."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    bm = bevel_box((3.4, 0.35, 4.6), 0.12, r, 0.3, 0.01); place(bm, Matrix.Translation((0, 0.175, 0))); mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    for row in range(6):
        for col in range(5):
            if r.random() < 0.82:
                w, hh = r.uniform(0.15, 0.35), r.uniform(0.3, 0.55)
                bm = bevel_box((w, 0.1, hh), 0.03, r, 0.0, 0.01)
                place(bm, Matrix.Translation((-1.1 + col * 0.55, 0.36, 1.6 - row * 0.62)) @ Matrix.Rotation(r.normal(0, 0.3), 4, "Y"))
                mb.add_bm(bm, box_uv(STONE_TILE)); bm.free()
    return mb.build(name, MAT["stone"])


def build_shoring(name, seed, span):
    """Timber props someone wedged under a failing stretch of ceiling: two posts and a head beam,
    braced with planks. Posts stand against the walls (x = +-span/2)."""
    r = np.random.default_rng(seed)
    mb = MeshBuilder()
    uv = box_uv(4.0)
    tall = 20.0
    for sx in (-1, 1):
        bm = bevel_box((0.9, 0.9, tall), 0.08, r, 0.2, 0.02); place(bm, Matrix.Translation((sx * (span / 2 - 0.5), 0, tall / 2)) @ Matrix.Rotation(sx * 0.02, 4, "Y")); mb.add_bm(bm, uv); bm.free()
        bm = bevel_box((0.3, 0.6, 5.0), 0.04, r, 0.2, 0.01); place(bm, Matrix.Translation((sx * (span / 2 - 2.2), 0, tall - 2.2)) @ Matrix.Rotation(sx * 0.75, 4, "Y")); mb.add_bm(bm, uv); bm.free()
    bm = bevel_box((span, 1.0, 1.0), 0.08, r, 0.2, 0.02); place(bm, Matrix.Translation((0, 0, tall + 0.5))); mb.add_bm(bm, uv); bm.free()
    return mb.build(name, MAT["wood"])


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


# ---------------------------------------------------------------- run
bpy.ops.wm.read_factory_settings(use_empty=True)
MAT = {"stone": tile_stone(), "iron": tile_iron(), "wood": tile_wood(), "root": tile_root()}
info = {}
groups = {"MazeWalls": [], "MazeStructure": [], "MazeProps": []}
for vname, P in WALL_VARIANTS.items():
    groups["MazeWalls"].append(build_wall(vname, P))
groups["MazeStructure"].append(build_pier("Pier", 501))
groups["MazeStructure"].append(build_pier("PierB", 502))
groups["MazeStructure"].append(build_arch("Arch", 601, PITCH - PIER))
groups["MazeStructure"].append(build_floor("FloorDry", 701, False))
groups["MazeStructure"].append(build_floor("FloorDamp", 702, True))
sconce, sinfo = build_sconce("Sconce")
groups["MazeProps"] += [sconce, build_rubble("RubbleHeap", 801), build_rubble("RubbleSmall", 802, 2.2, 4, 10),
    build_debris("Debris", 803), build_roots("Roots", 804), build_ring("IronRing"), build_well("Well", 805),
    build_column("FallenColumn", 806), build_plinth("Plinth", 807), build_tablet("Tablet", 808),
    build_shoring("Shoring", 809, PITCH - WALL_T)]

tris = 0
for g, objs in groups.items():
    for ob in objs:
        me = ob.data
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        tris += nt
        bb = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
        lo = [min(v[i] for v in bb) for i in range(3)]
        hi = [max(v[i] for v in bb) for i in range(3)]
        info[ob.name] = {"group": g, "tris": nt, "min": [round(x, 4) for x in lo], "max": [round(x, 4) for x in hi]}
        if ob.name == "Sconce":
            info[ob.name].update(sinfo)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    path = os.path.join(OUT, g + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_image_format="JPEG",
        export_jpeg_quality=90, export_animations=False, export_yup=True, export_apply=True)
    print("FILE", path, round(os.path.getsize(path) / 1e6, 2), "MB", [o.name for o in objs])
json.dump({"pitch": PITCH, "wallT": WALL_T, "height": H, "pier": PIER, "impost": IMPOST, "meshes": info}, open(os.path.join(OUT, "kit.json"), "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "MazeKit.blend"))
for k, v in info.items():
    print("MESH", k, v["tris"], v["min"], v["max"])
print("TOTAL TRIS", tris)
