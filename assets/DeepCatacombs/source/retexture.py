"""New stone on the sculpts that aren't tiles (walls, floors and roofs: tiles.py): `python3 retexture.py` in a folder with tex/ and out/ beside it. Works out only the maps (same seeds, same height
fields as build.py, so every unwrap still fits) and packs them on little cards, StoneMaps1-4.glb: the upload makes every image, and
Studio only has to copy the finished SurfaceAppearances across (retexture steps: ../README.md)."""
import bpy, cv2, sys, os, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import relief as R, sculpt as S
def everything():
    for k, f in dict(BrokenA=lambda: R.broken(21), MasonA=lambda: R.masonry(31)).items(): yield k, f(), False  # (the dome of a fontis, the well's shaft)
    for k, r in S.heaps().items(): yield k, r, False
    for p in S.FACES: yield "Face"+p["name"], S.face(p), False
    for k, (sd, d) in S.PLAQUES.items(): yield "Plaque"+k, S.plaque(sd, d), False
def plain():
    """dressed limestone with nothing on it that could be cut off (no beds, no cracks), 8 x 8 studs, and it really does repeat: the DeepStone material"""
    R.WRAP = True; W = H = 8; rng = np.random.default_rng(77); X, Y = R.grid(W, H); s = X.shape; o = np.zeros(s, np.float32)
    h = .05*R.noise(rng, s, (5, 5), 5)+.05*R.noise(rng, s, (22, 22), 5)-.05*R.smooth(.35, .8, R.noise(rng, s, (14, 14), 4))
    m = R.maps(dict(h=h.astype(np.float32), id=np.zeros(s, int), n=1, joint=o, W=W, H=H, rng=rng, kind="masonry")); R.WRAP = False; return m
def write(n, m, size=1024):
    for k, a in m.items():
        a = a[..., ::-1] if a.ndim == 3 else a; z = size if k in ("color", "normal", "dampcolor") else 512
        cv2.imwrite(f"./tex/{n}_{k}.jpg", cv2.resize(a, (z, z), interpolation=cv2.INTER_AREA) if a.shape[0] != z else a, [1, 93])
def card(name, c, n, r, i):
    me = bpy.data.meshes.new(name); me.from_pydata([(i*2, 0, 0), (i*2+1, 0, 0), (i*2+1, 0, 1), (i*2, 0, 1), (i*2, .2, 0)], [], [(0, 1, 2, 3), (0, 4, 1)]); u = me.uv_layers.new(name="UVMap")
    for l, q in zip(u.data, ((0, 0), (1, 0), (1, 1), (0, 1), (0, 0), (0, 0), (0, 0))): l.uv = q
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; me.materials.append(m)
    def img(f, cs): t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.abspath(f"./tex/{f}.jpg"), check_existing=True); t.image.colorspace_settings.name = cs; return t.outputs[0]
    nt.links.new(img(c, "sRGB"), b.inputs["Base Color"]); nt.links.new(img(r, "Non-Color"), b.inputs["Roughness"]); q = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(img(n, "Non-Color"), q.inputs["Color"]); nt.links.new(q.outputs[0], b.inputs["Normal"]); return o
if __name__ == "__main__":
    names = []
    for n, r, damp in everything():
        if "pack" not in sys.argv: write(n, R.maps(r), 512 if n.startswith("Plaque") else 1024)
        names.append((n, damp)); print(n, flush=True)
    write("Stone", plain()); names.append(("Stone", False))
    bpy.ops.wm.read_factory_settings(use_empty=True); cards = [(n+t, n+c, n+"_normal", n+q) for n, d in names for t, c, q in ([("", "_color", "_rough")]+([("_Damp", "_dampcolor", "_damp")] if d else []))]
    # (more than about 15 pictures in one file and Roblox's importer gives up)
    packs, group, pics = [], [], set()
    for c in cards:
        if len(pics | set(c[1:])) > 15: packs.append(group); group, pics = [], set()
        group.append(c); pics |= set(c[1:])
    packs.append(group)
    for k, group in enumerate(packs):
        bpy.ops.object.select_all(action="DESELECT"); [card(*c, i).select_set(True) for i, c in enumerate(group)]
        bpy.ops.export_scene.gltf(filepath=os.path.abspath(f"./out/StoneMaps{k+1}.glb"), export_format="GLB", use_selection=True, export_image_format="JPEG", export_image_quality=92)
