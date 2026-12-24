"""Shared by build_hq.py and build_items.py: the ExtractionOverhaul modelling helpers, but exported WITHOUT textures.
The place already holds those textures (StationKit's SurfaceAppearances): the importer puts them back by material name.
Coordinates here are Roblox studs, (x, y up, z); V() turns them into Blender's (-x, z, y)."""
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "ExtractionOverhaul", "source"))
import lib
from lib import *
pi = math.pi
OUT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))  # (lib has a HERE of its own)
# plain (untextured) materials: colour, roughness, metal
lib.PLAIN.update({k: (tuple((c / 255) ** 2.2 for c in rgb), r, m) for k, (rgb, r, m) in {
    "Steel": ((92, 96, 98), .45, .9), "DarkSteel": ((40, 42, 44), .5, .8), "PaintGreen": ((58, 66, 54), .7, 0), "PaintRed": ((112, 24, 20), .6, 0),
    "Paper": ((196, 186, 160), .9, 0), "Cork": ((112, 82, 52), .95, 0), "Leather": ((74, 46, 30), .8, 0), "Canvas": ((86, 82, 60), .95, 0),
    "Brass": ((150, 112, 50), .35, .9), "Varnish": ((104, 48, 22), .3, 0), "Ivory": ((206, 194, 168), .6, 0), "Porcelain": ((222, 214, 204), .2, 0),
    "Yellow": ((206, 164, 34), .55, 0), "Orange": ((196, 84, 26), .6, 0), "ToyBlue": ((46, 82, 120), .5, 0), "ToyRed": ((156, 32, 28), .45, 0),
    "ToyGreen": ((52, 96, 58), .5, 0), "Fur": ((122, 84, 50), 1, 0), "Black": ((16, 16, 17), .6, 0), "Screen": ((12, 18, 18), .15, 0),
    "White": ((214, 210, 200), .6, 0), "Water": ((34, 62, 66), .05, 0), "Cloth": ((120, 26, 30), .95, 0), "Pink": ((176, 104, 104), .7, 0),
    "Flesh": ((206, 160, 136), .5, 0)}.items()})
TEXTURED = ["StoneBlock", "Concrete", "RustPaint", "RustIron", "RottenWood", "TombStone", "OldGold", "Fossil", "Signs"]
RENDER = "render" in sys.argv

def V(x, y, z): return Vector((-x, z, y))
class K(Part):
    """Part, in Roblox axes: s = (x, y, z) size, p = position, ry = degrees about up, rx / rz = degrees about the piece's own x / z"""
    def rot(s, ry=0, rx=0, rz=0): return (math.radians(-rx), math.radians(rz), math.radians(ry))
    def b(s, mat, sz, p, ry=0, rx=0, rz=0, bevel=.06, rough=0, cuts=0): return s.box(mat, (sz[0], sz[2], sz[1]), V(*p), s.rot(ry, rx, rz), bevel, rough, cuts)
    def c(s, mat, r, h, p, axis="y", seg=12, r2=None, smooth=True, bevel=0): return s.cyl(mat, r, h, V(*p), {"y": (0, 0, 0), "x": (0, pi / 2, 0), "z": (pi / 2, 0, 0)}[axis], seg, r2, smooth, bevel)
    def r(s, mat, a, b, r, seg=8): return s.rod(mat, V(*a), V(*b), r, seg)
    def i(s, mat, a, b, w=.8, h=1.1, t=.16): return s.ibeam(mat, V(*a), V(*b), w, h, t)
    def t(s, mat, pts, r, seg=8, **k): return s.tube(mat, [V(*p) for p in pts], r, seg, **k)
    def o(s, mat, r, p, sub=2, sc=(1, 1, 1), rough=0, smooth=True): return s.ico(mat, r, V(*p), sub, (sc[0], sc[2], sc[1]), rough, smooth)
    def l(s, mat, prof, p, axis="y", seg=20): return s.lathe(mat, prof, V(*p), {"y": (0, 0, 0), "x": (0, pi / 2, 0), "z": (pi / 2, 0, 0)}[axis], seg)
    def sign(s, cell, w, h, p, ry=0, rx=0): return s.plate(cell, w, h, V(*p), s.rot(ry, rx))
def finish_all(name, prefix=""):  # prefix: export only the objects whose name starts with it
    rep = {}; dg = bpy.context.evaluated_depsgraph_get()
    if not RENDER:  # untextured: every textured material becomes a bare one of the same name
        for m in bpy.data.materials:
            if m.name in TEXTURED:
                nt = m.node_tree; nt.nodes.clear(); o = nt.nodes.new("ShaderNodeOutputMaterial"); q = nt.nodes.new("ShaderNodeBsdfPrincipled"); nt.links.new(q.outputs[0], o.inputs[0])
    for o in bpy.data.objects:
        o.select_set(o.type == "MESH" and o.name.startswith(prefix))
        if not o.select_get(): continue
        co = [o.matrix_world @ v.co for v in o.data.vertices]
        lo = [min(c[i] for c in co) for i in range(3)]; hi = [max(c[i] for c in co) for i in range(3)]
        rep[o.name] = {"c": [round((a + b) / 2, 3) for a, b in zip(lo, hi)], "s": [round(b - a, 3) for a, b in zip(lo, hi)], "tris": sum(len(p.vertices) - 2 for p in o.data.polygons)}
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", use_selection=True, export_apply=True, export_colors=True, export_yup=True)
    json.dump(rep, open(os.path.join(OUT, name + ".json"), "w"))
    print("EXPORTED", name, "meshes", len(rep), "tris", sum(r["tris"] for r in rep.values()), "max", max((r["tris"], k) for k, r in rep.items()))
