"""Shared by mask.py, body.py, cloth.py: sculpt tools come from ../WatcherDemon/source/kit.py; this adds baking and painting.
Run with Blender 4.0: blender -b --factory-startup -P mask.py   (CULTIST_PKGS = a folder with scipy, scikit-image, opencv, numba)
1 unit = 1 stud, feet on the origin, facing -Y. Its own left is +X. Textures are painted from each texel's 3D position, so no seams."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.dirname(HERE)
if os.environ.get("CULTIST_PKGS"): sys.path.insert(0, os.environ["CULTIST_PKGS"])
sys.path[:0] = [HERE, os.path.join(OUT, "..", "WatcherDemon", "source")]
from kit import *
import cv2
from scipy.ndimage import map_coordinates
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.dirname(HERE)  # (kit has its own)
TAU = 2 * math.pi
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - a) / (b - a), 0, 1))
HEAD = V(0, -0.72, 9.28)  # the middle of the mask
HINGE = HEAD + V(0, 0.02, -0.10)  # the mask's jaw turns about this line

def noise3(P, size, seed, octv=4, rough=0.55):
    """smooth 3D value noise, 0..1, at points P (n,3); `size` = studs per lump (a number, or one per axis)"""
    out = np.zeros(len(P), np.float32); amp = 1.0; tot = 0.0; size = np.broadcast_to(np.asarray(size, float), 3)
    for o in range(octv):
        r = np.random.default_rng(seed * 31 + o).random((64, 64, 64), np.float32)
        c = (P / size * 2 ** o + 17.3 * (o + 1)).T
        out += amp * map_coordinates(r, c, order=1, mode="grid-wrap") if o > 1 else amp * map_coordinates(r, c, order=3, mode="grid-wrap", prefilter=False)
        tot += amp; amp *= rough
    return np.clip((out / tot - 0.5) * 1.5 + 0.5, 0, 1)

def cracks(P, size, seed, warp=0.35):
    """distance to the nearest cell wall of a 3D Voronoi pattern, in studs: a crackle glaze"""
    Q = P + warp * size * np.stack([noise3(P, size * 1.3, seed + k, 2) - 0.5 for k in range(3)], 1) * 2
    lo, hi = Q.min(0) - size, Q.max(0) + size; n = int(np.prod((hi - lo) / size)) + 8
    t = cKDTree(np.random.default_rng(seed).uniform(lo, hi, (n, 3))); d, i = t.query(Q, k=2)
    sep = np.linalg.norm(t.data[i[:, 0]] - t.data[i[:, 1]], axis=1)
    return (d[:, 1] ** 2 - d[:, 0] ** 2) / (2 * np.maximum(sep, 1e-6))

def emitter(kind, lo=None, size=None, dist=0.4):
    m = bpy.data.materials.new("bake_" + kind); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    o = nt.nodes.new("ShaderNodeOutputMaterial"); e = nt.nodes.new("ShaderNodeEmission"); nt.links.new(e.outputs[0], o.inputs[0])
    if kind == "pos":
        g = nt.nodes.new("ShaderNodeNewGeometry"); s = nt.nodes.new("ShaderNodeVectorMath"); s.operation = "SUBTRACT"; s.inputs[1].default_value = lo
        d = nt.nodes.new("ShaderNodeVectorMath"); d.operation = "DIVIDE"; d.inputs[1].default_value = size
        nt.links.new(g.outputs["Position"], s.inputs[0]); nt.links.new(s.outputs[0], d.inputs[0]); nt.links.new(d.outputs[0], e.inputs[0])
    elif kind == "ao":
        a = nt.nodes.new("ShaderNodeAmbientOcclusion"); a.samples = 16; a.inputs["Distance"].default_value = dist; nt.links.new(a.outputs["AO"], e.inputs[0])
    elif kind == "edge":
        g = nt.nodes.new("ShaderNodeNewGeometry"); nt.links.new(g.outputs["Pointiness"], e.inputs[0])
    return m

def bake(low, hi, N, ao_dist=0.4, ext=0.03, ao_from_low=False, samples=6):
    """texel maps of `low`: pos (n,n,3), normal (tangent, 0..1), ao, edge, mask. hi = the sculpt it came from"""
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.use_denoising = False; sc.cycles.max_bounces = 0; sc.render.bake.margin = 0
    me = low.data; c = np.array([v.co for v in me.vertices]); lo = c.min(0) - 0.2; size = c.max(0) + 0.2 - lo
    keep_l, keep_h = list(me.materials), list(hi.data.materials) if hi else None; res = {}
    def one(kind, src):
        img = bpy.data.images.new("bk", N, N, float_buffer=True, alpha=True); img.colorspace_settings.name = "Non-Color"; img.generated_color = (0, 0, 0, 0)
        tm = emitter(kind, lo, size, ao_dist) if (src is low and kind != "normal") else bpy.data.materials.new("t")
        tm.use_nodes = True; t = tm.node_tree.nodes.new("ShaderNodeTexImage"); t.image = img; tm.node_tree.nodes.active = t
        me.materials.clear(); me.materials.append(tm)
        if src is not low:
            src.data.materials.clear(); src.data.materials.append(emitter(kind if kind != "normal" else "edge", lo, size, ao_dist))
        solo(low)
        if src is not low: src.select_set(True); src.hide_render = False
        sc.cycles.samples = {"ao": samples, "normal": 8, "edge": 4}.get(kind, 1); sc.render.bake.use_clear = True
        bpy.ops.object.bake(type="NORMAL" if kind == "normal" else "EMIT", use_selected_to_active=src is not low, cage_extrusion=ext, max_ray_distance=0, normal_space="TANGENT")
        a = np.empty(N * N * 4, np.float32); img.pixels.foreach_get(a); return a.reshape(N, N, 4)[::-1]
    src = hi or low; p = one("pos", src); res["mask"] = p[..., :3].sum(2) > 1e-4; res["pos"] = p[..., :3] * size + lo
    res["normal"] = one("normal", src)[..., :3] if hi else None
    res["edge"] = one("edge", src)[..., 0]
    res["ao"] = one("ao", low if ao_from_low else src)[..., 0]
    me.materials.clear(); [me.materials.append(m) for m in keep_l]
    if hi: hi.data.materials.clear(); [hi.data.materials.append(m) for m in keep_h]
    return res

def tbn_add(nrm, h, strength):
    """adds a height map (in texels) to a tangent normal map stored 0..1"""
    n = nrm * 2 - 1; gx, gy = np.gradient(h, axis=1), np.gradient(h, axis=0)
    n = np.dstack([n[..., 0] - gx * strength, n[..., 1] + gy * strength, np.maximum(n[..., 2], 0.1)]); n /= np.linalg.norm(n, axis=2, keepdims=True); return n * 0.5 + 0.5

def save(name, a):
    a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8); cv2.imwrite(f"{OUT}/textures/{name}.png", a[..., ::-1] if a.ndim == 3 else a)

def unwrap(o, angle=1.35, margin=0.012):
    solo(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=angle, island_margin=margin); bpy.ops.object.mode_set(mode="OBJECT")

def skin(name, prefix=None):
    """a material from textures/<prefix>Color|Normal|Rough.png"""
    prefix = prefix or name; mat = bpy.data.materials.new(name); mat.use_nodes = True; nt = mat.node_tree; bs = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    def tex(n, cs):
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{OUT}/textures/{prefix}{n}.png", check_existing=False); t.image.colorspace_settings.name = cs; return t.outputs[0]
    nt.links.new(tex("Color", "sRGB"), bs.inputs["Base Color"]); nt.links.new(tex("Rough", "Non-Color"), bs.inputs["Roughness"])
    nn = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex("Normal", "Non-Color"), nn.inputs["Color"]); nt.links.new(nn.outputs[0], bs.inputs["Normal"]); return mat

def picture(path, eye, at, objs=None, lens=50, res=(500, 700), samples=24, lights=((4, -7, 12, 900), (-6, -4, 9, 260), (0, 7, 11, 700)), world=0.05):
    """a render of the scene (only `objs` if given)"""
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 3
    sc.render.resolution_x, sc.render.resolution_y = res; sc.render.image_settings.file_format = "JPEG"; sc.view_settings.view_transform = "Standard"
    sc.world = sc.world or bpy.data.worlds.new("w"); sc.world.use_nodes = True; bg = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.5, 0.55, 0.65, 1); bg.inputs[1].default_value = world; tmp = []
    for x, y, z, e in lights:
        l = bpy.data.lights.new("l", "POINT"); l.energy = e; l.shadow_soft_size = 0.4; o = bpy.data.objects.new("l", l); o.location = (x, y, z); bpy.context.collection.objects.link(o); tmp.append(o)
    c = bpy.data.cameras.new("c"); c.lens = lens; o = bpy.data.objects.new("c", c); o.location = eye; o.rotation_euler = (Vector(at) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(o); tmp.append(o); sc.camera = o; hid = [x for x in sc.objects if x.type == "MESH" and (x.hide_render or (objs and x not in objs))]; was = [x.hide_render for x in hid]
    for x in hid: x.hide_render = True
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)
    for x, w in zip(hid, was): x.hide_render = w
    for x in tmp: bpy.data.objects.remove(x)
