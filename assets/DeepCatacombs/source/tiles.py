"""The seamless stone of the Deep Catacombs: `python3 tiles.py` (bpy) in a folder with tex/ and out/ beside it.
Every wall is a strip 16 studs long that repeats for ever, cut in two pieces (1, then 2, then 1...): each piece's edge IS the next one's, in shape and
in colour. Floors and roofs repeat both ways, 12 studs. Nothing has to be pushed through anything to hide a gap. DeepDress lays them in order."""
import bpy, cv2, os, sys, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import relief as R
R.WRAP = True
WALLS = dict(Hague=lambda: R.hague(1, 16), Cut=lambda: R.cut(11, 16), Broken=lambda: R.broken(21, 16), Mason=lambda: R.masonry(31, 16))
FLATS = dict(Floor=(lambda: R.floor(51, .45), "floor", 1000), Rubble=(lambda: R.floor(53, 1.1), "floor", 1300), Roof=(lambda: R.ceiling(41), "ceil", 700), RoofBroken=(lambda: R.ceiling(42, rough=True), "ceil", 1200))
def save(n, m, x0=0, x1=None):
    for k, a in m.items():
        a = a[:, x0:x1]; a = a[..., ::-1] if a.ndim == 3 else a; z = 512 if k == "rough" else 1024
        cv2.imwrite(f"./tex/{n}_{k}.jpg", cv2.resize(a, (z, z), interpolation=cv2.INTER_AREA) if a.shape[0] != z else a, [1, 93])
def material(n):
    if "meshes" in sys.argv: return bpy.data.materials.new(n)
    m = bpy.data.materials.new(n); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    def img(k, cs): t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.abspath(f"./tex/{n}_{k}.jpg")); t.image.colorspace_settings.name = cs; return t.outputs[0]
    nt.links.new(img("color", "sRGB"), b.inputs["Base Color"]); nt.links.new(img("rough", "Non-Color"), b.inputs["Roughness"]); q = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(img("normal", "Non-Color"), q.inputs["Color"]); nt.links.new(q.outputs[0], b.inputs["Normal"]); return m
def piece(name, r, how, target, x0=0., w=None, nx=40, ny=48, skirt=1.):
    """a height field's stretch x0..x0+w -> mesh, the rim left untouched when it's thinned out"""
    W, H = r["W"], r["H"]; w = w or W; f = r["h"]; h = R.gaussian_filter(f, f.shape[0]/ny/3.2); rows, cols = f.shape
    at = lambda x, y: float(h[int((1-y/H)*rows) % rows, int(x/W*cols) % cols])
    P = {"wall": lambda x, y, z: (x-w/2, -z, y), "floor": lambda x, y, z: (x-w/2, y-H/2, z), "ceil": lambda x, y, z: (x-w/2, H/2-y, -z)}[how]
    V = [P(i/nx*w, j/ny*H, at(x0+i/nx*w, j/ny*H)) for j in range(ny+1) for i in range(nx+1)]; I = lambda i, j: j*(nx+1)+i
    e = .5/1024; U = [(e+i/nx*(1-2*e), e+j/ny*(1-2*e)) for j in range(ny+1) for i in range(nx+1)]
    F = [(I(i, j), I(i+1, j), I(i+1, j+1), I(i, j+1)) for j in range(ny) for i in range(nx)]
    me = bpy.data.meshes.new(name); me.from_pydata(V, [], F); u = me.uv_layers.new(name="UVMap")
    for l in me.loops: u.data[l.index].uv = U[l.vertex_index]
    ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob); me.materials.append(material(name)); bpy.context.view_layer.objects.active = ob
    g = ob.vertex_groups.new(name="inside"); g.add([I(i, j) for j in range(1, ny) for i in range(1, nx)], 1., "REPLACE")
    d = ob.modifiers.new("d", "DECIMATE"); d.vertex_group = "inside"; d.vertex_group_factor = 1000; d.ratio = target/(2*nx*ny); ob.select_set(True); bpy.ops.object.modifier_apply(modifier="d"); ob.select_set(False)
    # the rim must be exactly what it was: put any that was moved back on it, then turn it back into the rock
    me = ob.data; rim = {}; edges = {}
    for p in me.polygons:
        for a, b in p.edge_keys: edges[(a, b)] = edges.get((a, b), 0)+1
    border = [k for k, c in edges.items() if c == 1]; vs = {v for k in border for v in k}; lo = [min(me.vertices[v].co[a] for v in vs) for a in range(3)]
    print(name, "tris", sum(len(p.vertices)-2 for p in me.polygons), "rim", len(vs), "of", 2*(nx+ny), flush=True)
    import bmesh; bm = bmesh.new(); bm.from_mesh(me); uvl = bm.loops.layers.uv.active; back = {"wall": (0, 1, 0), "floor": (0, 0, -1), "ceil": (0, 0, 1)}[how]
    be = [x for x in bm.edges if x.is_boundary]; rimuv = {(l.vert.index, round(l.vert.co.x > 0)): l[uvl].uv.copy() for f in bm.faces for l in f.loops}
    new = bmesh.ops.extrude_edge_only(bm, edges=be)
    for v in [x for x in new["geom"] if isinstance(x, bmesh.types.BMVert)]: v.co += type(v.co)([c*skirt for c in back])
    # what's turned back shows at corners: it wears the stone next to it, folded round (not one line of it, smeared)
    fresh = {x for x in new["geom"] if isinstance(x, bmesh.types.BMVert)}; up = {"wall": 2, "floor": 1, "ceil": 1}[how]; flip = -1 if how == "ceil" else 1
    for f in {x for x in new["geom"] if isinstance(x, bmesh.types.BMFace)}:
        rim = [l.vert.co for l in f.loops if l.vert not in fresh]; du = dv = 0
        if abs(rim[0].x-rim[1].x) < 1e-4: du = -skirt/w*(1 if rim[0].x > 0 else -1)
        else: mid_ = H/2 if how == "wall" else 0; dv = -skirt/H*(1 if (rim[0][up]-mid_)*flip > 0 else -1)
        for l in f.loops:
            near = min((k for k in f.loops if k.vert not in fresh), key=lambda k: (k.vert.co-l.vert.co).length); base = near[uvl].uv.copy() if l.vert not in fresh else rimuv[near.vert.index, round(near.vert.co.x > 0)]
            l[uvl].uv = (base[0]+du, base[1]+dv) if l.vert in fresh else base
    for f in bm.faces: f.material_index = 1 if any(v in fresh for v in f.verts) else 0   # (only to tell them apart, just below)
    bm.to_mesh(me); bm.free()
    # the light must not bend at an edge either: every point of the front leans exactly as the stone does there, the same on both sides of a join
    wrap = lambda g, x, y: float(g[int((1-y/H)*rows) % rows, int(x/W*cols) % cols])
    gy, gx = (np.roll(h, -4, 0)-np.roll(h, 4, 0))/(8*H/rows), (np.roll(h, -4, 1)-np.roll(h, 4, 1))/(8*W/cols); N = []
    for p in me.polygons:
        p.use_smooth = True
        for v in p.vertices:
            c = me.vertices[v].co; x = x0+c.x+w/2; y = {"wall": c.z, "floor": c.y+H/2, "ceil": H/2-c.y}[how]; dx, dy = wrap(gx, x, y), -wrap(gy, x, y)
            N.append(p.normal if p.material_index else {"wall": (-dx, -1, -dy), "floor": (-dx, -dy, 1), "ceil": (-dx, dy, -1)}[how])
    for p in me.polygons: p.material_index = 0
    me.normals_split_custom_set([np.array(n)/np.linalg.norm(n) for n in N])
    return ob
if __name__ == "__main__":
    if "meshes" in sys.argv: save = lambda *a: None  # (new shapes on the pictures that are already uploaded)
    bpy.ops.wm.read_factory_settings(use_empty=True); packs = {"A": [], "B": [], "C": []}
    for (k, f), g in zip(WALLS.items(), "AABB"):
        r = f(); m = "meshes" in sys.argv or R.maps(r); n = r["h"].shape[1]//2
        for q in (0, 1): save(f"Wall{k}{q+1}", m, q*n, (q+1)*n); packs[g].append(piece(f"Wall{k}{q+1}", r, "wall", 1700, q*8., 8.))
    for k, (f, how, t) in FLATS.items(): r = f(); save(k, "meshes" in sys.argv or R.maps(r)); packs["C"].append(piece(k, r, how, t, nx=36, ny=36, skirt=.6))
    for g, obs in packs.items():
        bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in obs]
        bpy.ops.export_scene.gltf(filepath=os.path.abspath(f"./out/Tiles{g}.glb"), export_format="GLB", use_selection=True, export_image_format="JPEG", export_image_quality=90, export_yup=True); print(g, os.path.getsize(f"./out/Tiles{g}.glb")/1e6)
