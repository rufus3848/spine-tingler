# ABANDONED MANSION KIT (Blender 4.0, headless):
#   "C:\Program Files\Blender Foundation\Blender 4.0\blender.exe" -b --factory-startup --python assets/MansionKit/source/build_kit.py
#
# What MansionBuilder (room 202) is dressed with. The house keeps its plan, its colours and its solid parts
# (the Sakasama crawls and raycasts on those); this kit adds:
#   * seven tileable PBR materials, exported as 1 x 1 swatches (Swatch_<name>) so Studio's importer uploads
#     their maps: in the place they become MaterialVariants (MansionPlaster, MansionShoji, MansionTatami,
#     MansionBoards, MansionTimber, MansionCeiling, MansionStone). They are painted LIGHT and nearly neutral:
#     each part's Color tints them, so the house's colour work stays exactly as it was.
#   * meshes: Andon (floor lantern frame), ChochinFrame (ribs + caps over the hanging lantern's paper ball),
#     Toro (stone garden lantern), Ranma (the open lattice transom over a doorway).
# The texture helpers come from the Stone Maze kit (assets/MazeKit/source/tex.py).
#
# Units: 1 Blender unit = 1 stud. Blender (x, y, z) arrives in Studio as part (-x, z, y): Blender Z is up.
import bpy, bmesh, json, math, os, sys
import numpy as np
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.normpath(os.path.join(HERE, "..", "..", "MazeKit", "source")))
from tex import fbm, box_blur, normal_map, mix, srgb, stamp_line, crack_path

ROOT = os.path.normpath(os.path.join(HERE, ".."))
TEX = os.path.join(ROOT, "textures")
OUT = os.path.join(ROOT, "export")
os.makedirs(TEX, exist_ok=True)
os.makedirs(OUT, exist_ok=True)

# studs one repeat of each texture covers (MaterialVariant.StudsPerTile must match)
TILES = {"Plaster": 10.0, "Shoji": 4.2, "Tatami": 3.0, "Boards": 12.0, "Timber": 6.0, "Ceiling": 6.0, "Stone": 8.0}


# ---------------------------------------------------------------- images / materials
def save_image(name, arr, colour=True):
    h, w = arr.shape[:2]
    if arr.ndim == 2:
        arr = np.dstack([arr, arr, arr])
    rgba = np.ones((h, w, 4), np.float32)
    rgba[..., :3] = np.clip(arr, 0, 1)
    img = bpy.data.images.new(name, w, h, alpha=False, float_buffer=False)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = os.path.join(TEX, name + ".png")
    img.file_format = "PNG"
    img.save()
    img.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    return img


def make_material(name, col, nrm, rough):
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


def grey(v, warm=(1.0, 0.975, 0.94)):
    """A value field -> a light, slightly warm colour (the part's Color does the real colouring)."""
    return np.clip(v, 0, 1)[..., None] * np.array(warm, np.float32)


def wrap_dist(a, period):
    """Distance to the nearest multiple of period, on a wrapping axis."""
    d = np.mod(a, period)
    return np.minimum(d, period - d)


# ---------------------------------------------------------------- the seven materials
def tex_plaster(seed=101):
    """Earthen wall plaster (tsuchikabe): trowel waves, chopped straw in the mix, hairline cracks, damp blooms."""
    n = 1024
    t = TILES["Plaster"]
    r = np.random.default_rng(seed)
    big = fbm(n, n, 2, seed, 6, tile=True)
    trowel = fbm(n, n, 3, seed + 1, 4, tile=True, aspect=0.35)
    fine = fbm(n, n, 60, seed + 2, 3, tile=True)
    straw = np.zeros((n, n), np.float32)
    lite = np.zeros((n, n), np.float32)
    for _ in range(520):
        x, y = r.uniform(20, n - 20), r.uniform(20, n - 20)
        a = r.uniform(0, math.pi)
        ln = r.uniform(8, 26)
        pts = [(x, y), (x + math.cos(a) * ln, y + math.sin(a) * ln)]
        stamp_line(lite if r.random() < 0.45 else straw, pts, r.uniform(0.8, 1.6), 1.0, mode="max")
    cracks = np.full((n, n), 10.0, np.float32)
    for _ in range(5):
        stamp_line(cracks, crack_path(r, r.uniform(150, n - 150), r.uniform(150, n - 150), r.uniform(120, 300), 9, 0.45), 1.3, 0.0)
    crack = np.clip(1 - cracks, 0, 1)
    damp = np.clip(fbm(n, n, 2, seed + 4, 5, tile=True) * 2.2, 0, 1)
    v = 0.86 + big * 0.18 + trowel * 0.08 + fine * 0.06
    v = v * (1 - straw * 0.28) + lite * 0.08
    v = v * (1 - damp * 0.22) * (1 - crack * 0.55)
    h = big * 0.06 + trowel * 0.035 + fine * 0.006 + straw * 0.004 - crack * 0.025
    rough = np.clip(0.9 + fine * 0.15 - damp * 0.12, 0, 1)
    return make_material("MM_Plaster", grey(v), normal_map(h, n / t, n / t, 1.4, wrap=True), rough)


def tex_shoji(seed=111):
    """Shoji paper on a kumiko lattice: 3 x 3 panes per repeat, yellowed fibrous paper, dark wooden bars."""
    n = 1024
    t = TILES["Shoji"]
    px = n / t
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    cell = n / 3
    bw = 0.1 * px  # bar width
    dx = wrap_dist(x, cell)
    dy = wrap_dist(y, cell)
    bar = np.clip((bw / 2 + 1.5 - np.minimum(dx, dy)) / 3, 0, 1)
    prof = np.clip(1 - np.minimum(dx, dy) / (bw / 2 + 1e-3), 0, 1)  # rounded top on each bar
    fib = fbm(n, n, 3, seed, 6, tile=True, aspect=0.25)
    fine = fbm(n, n, 80, seed + 1, 3, tile=True)
    yellow = np.clip(fbm(n, n, 2, seed + 2, 5, tile=True) * 2 + 0.3, 0, 1)
    grain = fbm(n, n, 2, seed + 3, 6, tile=True, aspect=0.05)
    paper = 0.96 + fib * 0.08 + fine * 0.05 - yellow * 0.1
    wood = 0.24 + grain * 0.08
    v = paper * (1 - bar) + wood * bar
    col = grey(v)
    col = mix(col, col * np.array([1.0, 0.93, 0.8], np.float32), yellow * (1 - bar) * 0.5)
    h = bar * (0.03 + prof * 0.015) + fib * 0.002
    rough = np.clip(0.94 * (1 - bar) + 0.62 * bar, 0, 1)
    return make_material("MM_Shoji", col, normal_map(h, px, px, 1.6, wrap=True), rough)


def tex_tatami(seed=121):
    """Woven rush (igusa): tight ridges of rush across the mat, the hemp warp showing every so often,
    worn shiny where people walked."""
    n = 1024
    t = TILES["Tatami"]
    px = n / t
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    wob = fbm(n, n, 4, seed, 4, tile=True) * 6
    period = n / 60  # 60 rush ridges per repeat (0.05 studs each)
    ridge = 0.5 + 0.5 * np.cos((y + wob) / period * 2 * np.pi)
    warp = np.clip(1 - wrap_dist(x, n / 5) / 3.0, 0, 1)  # hemp warp lines
    stitch = (np.floor((y + wob) / period) % 2) * warp
    straw = fbm(n, n, 30, seed + 1, 3, tile=True, aspect=4.0)
    wear = np.clip(fbm(n, n, 2, seed + 2, 5, tile=True) * 2.5, 0, 1)
    v = 0.78 + ridge * 0.16 + straw * 0.12 - warp * 0.18 + stitch * 0.06 + wear * 0.06
    col = grey(v, (1.0, 1.0, 0.92))
    h = ridge * 0.012 - warp * 0.006 + straw * 0.002
    rough = np.clip(0.82 - wear * 0.22 + straw * 0.1, 0, 1)
    return make_material("MM_Tatami", col, normal_map(h, px, px, 1.8, wrap=True), rough)


def tex_boards(seed=131):
    """Old floorboards: 12 boards across the repeat, staggered joints, open grain, worn paths."""
    n = 1024
    t = TILES["Boards"]
    px = n / t
    r = np.random.default_rng(seed)
    v = np.zeros((n, n), np.float32)
    h = np.zeros((n, n), np.float32)
    rough = np.zeros((n, n), np.float32)
    nb = 12
    W = n // nb
    grainN = fbm(n, n, 2, seed, 6, tile=True, aspect=0.25)  # slow wander of the figure along the board
    knots = fbm(n, n, 10, seed + 1, 3, tile=True)
    fibre = fbm(n, n, 2, seed + 4, 4, tile=True, aspect=24)  # fine streaks running along the boards
    for i in range(nb):
        xs = slice(i * W, (i + 1) * W)
        cuts = np.sort(r.uniform(0, n, r.integers(1, 3)))
        seg = np.searchsorted(cuts, np.arange(n)) % len(cuts)
        tones = r.uniform(0.72, 0.98, len(cuts))
        phase = r.uniform(0, 10, len(cuts))
        xx = np.arange(W)[None, :].astype(np.float32)
        yy = np.arange(n)[:, None]
        tone = tones[seg][:, None]
        g = np.sin((xx / W * 2.2 + grainN[:, xs] * 2.5 + phase[seg][:, None]) * np.pi) * 0.6 + fibre[:, xs] * 2
        board = tone * (0.92 + g * 0.06 + knots[:, xs] * 0.1)
        edge = np.minimum(xx, W - 1 - xx)
        gap = np.clip(1 - edge / 2.5, 0, 1)
        joint = np.zeros((n, 1), np.float32)
        for c in cuts:
            d = np.minimum(np.abs(yy - c), n - np.abs(yy - c))
            joint = np.maximum(joint, np.clip(1 - d / 2.0, 0, 1))
        dark = np.maximum(gap, joint)
        v[:, xs] = board * (1 - dark * 0.75)
        h[:, xs] = -dark * 0.03 + g * 0.002 + 0.004 * np.clip(edge / 6, 0, 1)
        rough[:, xs] = 0.72 + (1 - tone) * 0.4
    wear = np.clip(fbm(n, n, 2, seed + 3, 5, tile=True) * 2.4, 0, 1)
    v = v * (1 + wear * 0.08)
    rough = np.clip(rough - wear * 0.18, 0, 1)
    return make_material("MM_Boards", grey(v), normal_map(h, px, px, 1.2, wrap=True), rough)


def tex_timber(seed=141):
    """Dark-stained cedar for posts, rails and frames: grain running along V, a few checks (splits)."""
    n = 512
    t = TILES["Timber"]
    px = n / t
    r = np.random.default_rng(seed)
    x = np.arange(n)[None, :] / n
    gN = fbm(n, n, 2, seed, 6, tile=True, aspect=0.25)
    fibre = fbm(n, n, 2, seed + 2, 4, tile=True, aspect=20)
    streak = np.clip(np.sin((x * 14 + gN * 1.5) * np.pi) * 0.3 + 0.5 + fibre * 1.2, 0, 1)
    fine = fbm(n, n, 40, seed + 1, 3, tile=True, aspect=0.1)
    checks = np.full((n, n), 10.0, np.float32)
    for _ in range(4):
        cx = r.uniform(40, n - 40)
        cy = r.uniform(60, n - 160)
        stamp_line(checks, [(cx, cy), (cx + r.normal(0, 3), cy + r.uniform(50, 130))], 1.0, 0.0)
    chk = np.clip(1 - checks, 0, 1)
    v = (0.8 + streak * 0.14 + fine * 0.08) * (1 - chk * 0.6)
    h = streak * 0.01 + fine * 0.004 - chk * 0.02
    rough = np.clip(0.66 + fine * 0.2 + streak * 0.08, 0, 1)
    return make_material("MM_Timber", grey(v), normal_map(h, px, px, 1.3, wrap=True), rough)


def tex_ceiling(seed=151):
    """Sao-buchi ceiling: wide boards with thin battens across them every 1.5 studs."""
    n = 1024
    t = TILES["Ceiling"]
    px = n / t
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    gN = fbm(n, n, 2, seed, 6, tile=True, aspect=0.25)
    fibre = fbm(n, n, 2, seed + 2, 4, tile=True, aspect=20)
    boardW = n / 4
    streak = np.clip(np.sin((x / boardW * 2.5 + gN * 1.5) * np.pi) * 0.3 + 0.5 + fibre * 1.2, 0, 1)
    seam = np.clip(1 - wrap_dist(x, boardW) / 2.0, 0, 1)
    batW = 0.16 * px
    bd = wrap_dist(y, n / 4)
    bat = np.clip((batW / 2 + 1 - bd) / 2, 0, 1)
    side = np.clip(1 - np.abs(bd - batW / 2 - 3) / 4, 0, 1)  # shadow line beside each batten
    stainF = np.clip(fbm(n, n, 2, seed + 1, 5, tile=True) * 2, 0, 1)
    v = (0.82 + streak * 0.1) * (1 - seam * 0.5)
    v = v * (1 - bat) + bat * 0.62
    v = v * (1 - side * 0.35) * (1 - stainF * 0.25)
    h = bat * 0.04 - seam * 0.01 + streak * 0.003
    rough = np.clip(0.8 - bat * 0.1 + stainF * 0.1, 0, 1)
    return make_material("MM_Ceiling", grey(v), normal_map(h, px, px, 1.3, wrap=True), rough)


def tex_stone(seed=161):
    """Rough-split stone setts (bath house floor, the garden lantern): 4 x 4 per repeat, mortar between."""
    n = 1024
    t = TILES["Stone"]
    px = n / t
    r = np.random.default_rng(seed)
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    cell = n / 4
    rowOff = (np.floor(y / cell) % 2) * cell / 2
    jx = wrap_dist(x + rowOff, cell)
    jy = wrap_dist(y, cell)
    big = fbm(n, n, 4, seed, 6, tile=True)
    j = np.minimum(jx, jy) + big * 10
    mortar = np.clip(1 - (j - 2) / 6, 0, 1)
    face = fbm(n, n, 16, seed + 1, 5, tile=True)
    moss = np.clip(fbm(n, n, 3, seed + 2, 5, tile=True) * 3 - 0.2, 0, 1) * mortar
    tone = 0.82 + fbm(n, n, 4, seed + 3, 2, tile=True) * 0.25
    v = tone * (0.9 + face * 0.2) * (1 - mortar * 0.55)
    col = grey(v, (0.97, 0.98, 1.0))
    col = mix(col, col * np.array([0.7, 0.82, 0.6], np.float32), moss * 0.7)
    h = (1 - mortar) * 0.05 + face * 0.03 + big * 0.02
    rough = np.clip(0.86 + face * 0.15, 0, 1)
    return make_material("MM_Stone", col, normal_map(h, px, px, 1.5, wrap=True), rough)


# ---------------------------------------------------------------- mesh helpers
class MeshBuilder:
    def __init__(self):
        self.verts, self.faces, self.uvs = [], [], []

    def add_bm(self, bm, uvfn):
        base = len(self.verts)
        bm.verts.index_update()
        bm.normal_update()
        for v in bm.verts:
            self.verts.append(tuple(v.co))
        for f in bm.faces:
            self.faces.append([base + v.index for v in f.verts])
            self.uvs.append([uvfn(Vector(v.co), f.normal) for v in f.verts])

    def build(self, name, mat):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        uvl = me.uv_layers.new(name="UVMap")
        for poly, fuv in zip(me.polygons, self.uvs):
            for li, uv in zip(poly.loop_indices, fuv):
                uvl.data[li].uv = uv
        me.validate()
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        bpy.context.collection.objects.link(ob)
        return ob


def box_uv(scale):
    def fn(co, n):
        ax = max(range(3), key=lambda i: abs(n[i]))
        if ax == 0:
            u, v = co.y, co.z
        elif ax == 1:
            u, v = co.x, co.z
        else:
            u, v = co.x, co.y
        return (u / scale, v / scale)
    return fn


def bbox(size, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    b = min(bevel, min(size) * 0.3)
    if b > 0.004:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=1, affect="EDGES", profile=0.5)
    return bm


def place(bm, m):
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    return bm


def T(x, y, z):
    return Matrix.Translation((x, y, z))


def cone(r1, r2, depth, segs, m, caps=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, segments=segs, radius1=r1, radius2=r2, depth=depth)
    return place(bm, m)


def torus(R0, r0, m, segs=16, sides=4):
    bm = bmesh.new()
    rows = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        row = []
        for j in range(sides):
            b = 2 * math.pi * j / sides
            p = Vector(((R0 + r0 * math.cos(b)) * math.cos(a), (R0 + r0 * math.cos(b)) * math.sin(a), r0 * math.sin(b)))
            row.append(bm.verts.new(m @ p))
        rows.append(row)
    for i in range(segs):
        for j in range(sides):
            bm.faces.new((rows[i][j], rows[(i + 1) % segs][j], rows[(i + 1) % segs][(j + 1) % sides], rows[i][(j + 1) % sides]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


# ---------------------------------------------------------------- meshes
def build_andon(name):
    """Paper floor lantern frame (the paper box itself stays a part, lit or not): 4 legs, a shelf, a lattice
    of thin bars round the paper (paper 1.3 wide, y 0.6 - 2.6), a top frame and a carrying handle."""
    mb = MeshBuilder()
    uv = box_uv(TILES["Timber"])
    for sx in (-1, 1):
        for sy in (-1, 1):
            mb.add_bm(place(bbox((0.15, 0.15, 2.8), 0.02), T(sx * 0.72, sy * 0.72, 1.4)), uv)
    for z, th in ((0.5, 0.08), (0.62, 0.06), (1.6, 0.05), (2.6, 0.06), (2.72, 0.1)):
        for s in (-1, 1):
            mb.add_bm(place(bbox((1.6, 0.08, th), 0.01), T(0, s * 0.7, z)), uv)
            mb.add_bm(place(bbox((0.08, 1.6, th), 0.01), T(s * 0.7, 0, z)), uv)
    # the shelf (where the oil dish sits) and thin vertical mullions on each face
    mb.add_bm(place(bbox((1.4, 1.4, 0.06), 0.01), T(0, 0, 0.5)), uv)
    for s in (-1, 1):
        for k in (-1, 0, 1):
            mb.add_bm(place(bbox((0.035, 0.04, 2.0), 0), T(k * 0.33, s * 0.69, 1.61)), uv)
            mb.add_bm(place(bbox((0.04, 0.035, 2.0), 0), T(s * 0.69, k * 0.33, 1.61)), uv)
    # the handle: two uprights and a bar over the top
    for s in (-1, 1):
        mb.add_bm(place(bbox((0.06, 0.06, 0.55), 0.01), T(s * 0.55, 0, 3.0)), uv)
    mb.add_bm(place(bbox((1.2, 0.07, 0.07), 0.01), T(0, 0, 3.27)), uv)
    return mb.build(name, MAT["Timber"])


def build_chochin(name):
    """Hanging paper lantern (chochin): the paper ball (1.7 x 2.2 x 1.7) stays a part; this is its bamboo
    ribs, lacquered top and bottom caps and the hanging loop. Origin = the ball's centre."""
    mb = MeshBuilder()
    uv = box_uv(2.0)
    a, b = 0.85, 1.1  # the ball's radii (across, up)
    for k in range(1, 10):
        z = -b + 2 * b * k / 10
        rr = a * math.sqrt(max(0.0, 1 - (z / b) ** 2)) + 0.012
        mb.add_bm(torus(rr, 0.018, T(0, 0, z), 18, 3), uv)
    for s in (-1, 1):
        mb.add_bm(cone(0.56, 0.5, 0.22, 16, T(0, 0, s * (b - 0.02))), uv)
        mb.add_bm(cone(0.6, 0.6, 0.05, 16, T(0, 0, s * (b - 0.12))), uv)
    mb.add_bm(torus(0.14, 0.03, T(0, 0, b + 0.3) @ Matrix.Rotation(math.pi / 2, 4, "X"), 10, 3), uv)
    return mb.build(name, MAT["Timber"])


def build_toro(name):
    """Stone garden lantern (kasuga style, 6.2 tall): base, post with a band, platform, an open firebox with
    four windows, a hipped roof with curled corners, a jewel finial. The flame sits at kit.json 'flame'."""
    r = np.random.default_rng(171)
    mb = MeshBuilder()
    uv = box_uv(TILES["Stone"] / 3)
    def jit(bm, s=0.015):
        for v in bm.verts:
            v.co += Vector(r.normal(0, s, 3))
        return bm
    mb.add_bm(jit(cone(1.25, 1.15, 0.5, 6, T(0, 0, 0.25))), uv)
    mb.add_bm(jit(cone(0.9, 0.85, 0.25, 6, T(0, 0, 0.62))), uv)
    mb.add_bm(jit(cone(0.42, 0.38, 2.6, 12, T(0, 0, 2.05))), uv)
    mb.add_bm(jit(cone(0.5, 0.5, 0.18, 12, T(0, 0, 2.2))), uv)
    mb.add_bm(jit(cone(1.15, 0.95, 0.45, 6, T(0, 0, 3.55))), uv)
    # the firebox: a floor, a lid and four corner posts (open windows between them)
    mb.add_bm(jit(place(bbox((1.5, 1.5, 0.15), 0.03), T(0, 0, 3.85))), uv)
    mb.add_bm(jit(place(bbox((1.6, 1.6, 0.18), 0.03), T(0, 0, 5.0))), uv)
    for sx in (-1, 1):
        for sy in (-1, 1):
            mb.add_bm(jit(place(bbox((0.32, 0.32, 1.05), 0.04), T(sx * 0.6, sy * 0.6, 4.42))), uv)
    # the roof: a low four-sided pyramid with the corners turned up
    bm = bmesh.new()
    s, low, top = 1.65, 5.12, 5.85
    ring = [bm.verts.new((x * s, y * s, low)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    ring2 = [bm.verts.new((x * s * 0.95, y * s * 0.95, low + 0.22)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    apex = bm.verts.new((0, 0, top))
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((ring[i], ring[j], ring2[j], ring2[i]))
        bm.faces.new((ring2[i], ring2[j], apex))
    bm.faces.new(list(reversed(ring)))
    for v in ring + ring2:
        v.co.z += 0.18  # turned-up corners
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mb.add_bm(jit(bm, 0.01), uv)
    for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        mb.add_bm(jit(cone(0.12, 0.05, 0.3, 6, T(x * s * 0.98, y * s * 0.98, low + 0.42))), uv)
    mb.add_bm(jit(cone(0.25, 0.2, 0.25, 8, T(0, 0, top + 0.05))), uv)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=0.28)
    for v in bm.verts:
        if v.co.z > 0:
            v.co.z *= 1.5  # the jewel's point
    mb.add_bm(place(bm, T(0, 0, top + 0.42)), uv)
    return mb.build(name, MAT["Stone"]), {"flame": [0, 0, 4.42]}


REF_W, REF_H, REF_T = 8.0, 3.8, 0.3  # the Ranma is built at this size; MansionBuilder scales it per doorway


def build_ranma(name):
    """The open transom over a doorway: a frame, close vertical slats (tategoshi), two rails and a ring
    in the middle. Built REF_W x REF_H (X x Z), REF_T thick (Y), centred on the origin."""
    mb = MeshBuilder()
    uv = box_uv(TILES["Timber"])
    w, h, t = REF_W, REF_H, REF_T
    f = 0.26
    mb.add_bm(place(bbox((w, t, f), 0.03), T(0, 0, h / 2 - f / 2)), uv)
    mb.add_bm(place(bbox((w, t, f), 0.03), T(0, 0, -h / 2 + f / 2)), uv)
    for s in (-1, 1):
        mb.add_bm(place(bbox((f, t, h - 2 * f), 0.03), T(s * (w / 2 - f / 2), 0, 0)), uv)
    inner_w, inner_h = w - 2 * f, h - 2 * f
    n = int(inner_w / 0.34)
    for i in range(1, n):
        x = -inner_w / 2 + inner_w * i / n
        mb.add_bm(place(bbox((0.07, 0.14, inner_h), 0), T(x, 0, 0)), uv)
    for z in (-inner_h / 6, inner_h / 6):
        mb.add_bm(place(bbox((inner_w, 0.16, 0.08), 0), T(0, 0, z)), uv)
    mb.add_bm(torus(1.05, 0.08, Matrix.Rotation(math.pi / 2, 4, "X"), 28, 4), uv)
    mb.add_bm(torus(0.78, 0.05, Matrix.Rotation(math.pi / 2, 4, "X"), 24, 4), uv)
    return mb.build(name, MAT["Timber"])


def build_swatch(key):
    """A 1 x 1 quad wearing one material: only there so the importer uploads that material's maps."""
    bm = bmesh.new()
    vs = [bm.verts.new(c) for c in ((-0.5, 0, -0.5), (0.5, 0, -0.5), (0.5, 0, 0.5), (-0.5, 0, 0.5))]
    bm.faces.new(vs)
    mb = MeshBuilder()
    mb.add_bm(bm, lambda co, n: (co.x + 0.5, co.z + 0.5))
    ob = mb.build("Swatch_" + key, MAT[key])
    ob.location.x = list(MAT).index(key) * 1.5
    return ob


# ---------------------------------------------------------------- run
bpy.ops.wm.read_factory_settings(use_empty=True)
MAT = {"Plaster": tex_plaster(), "Shoji": tex_shoji(), "Tatami": tex_tatami(), "Boards": tex_boards(),
       "Timber": tex_timber(), "Ceiling": tex_ceiling(), "Stone": tex_stone()}
toro, toroInfo = build_toro("Toro")
groups = {
    "MansionProps": [build_andon("Andon"), build_chochin("ChochinFrame"), toro, build_ranma("Ranma")],
    "MansionSwatches": [build_swatch(k) for k in MAT],
}
info = {}
tris = 0
for g, objs in groups.items():
    for ob in objs:
        me = ob.data
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        tris += nt
        bb = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
        info[ob.name] = {"group": g, "tris": nt, "min": [round(min(v[i] for v in bb), 4) for i in range(3)],
                         "max": [round(max(v[i] for v in bb), 4) for i in range(3)]}
    info["Toro"].update(toroInfo)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    path = os.path.join(OUT, g + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_image_format="JPEG",
                              export_jpeg_quality=90, export_animations=False, export_yup=True, export_apply=True)
    print("FILE", path, round(os.path.getsize(path) / 1e6, 2), "MB", [o.name for o in objs])
json.dump({"tiles": TILES, "ranma": [REF_W, REF_H, REF_T], "meshes": info}, open(os.path.join(OUT, "kit.json"), "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "MansionKit.blend"))
for k, v in info.items():
    print("MESH", k, v["tris"], v["min"], v["max"])
print("TOTAL TRIS", tris)
