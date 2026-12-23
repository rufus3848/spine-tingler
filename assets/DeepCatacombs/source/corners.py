"""The dressed stone at every corner of the Deep Catacombs: `python3 corners.py` -> Corners.glb. Quoin (a corner), Pier (a stretch of wall too
short for a tile) and Lintel (over a way through). No maps: they wear the DeepStone material, which lies the same way on all of them."""
import bpy, bmesh, math, numpy as np, mathutils.noise as mn
from mathutils import Matrix, Vector
bpy.ops.wm.read_factory_settings(use_empty=True); rng = np.random.default_rng(11); MAT = bpy.data.materials.new("Stone")
def stone(bm, size, at, turn=0., rough=.045, cut=.3):
    """a dressed block: about `cut` studs between points, edges worn, faces never quite flat"""
    b = bmesh.new(); bmesh.ops.create_cube(b, size=1); o = Vector(rng.uniform(0, 90, 3))
    for ax in range(3):
        for i in range(1, max(2, round(size[ax]/cut))):
            n = Vector([k == ax for k in range(3)]); bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=n*(i/max(2, round(size[ax]/cut))-.5), plane_no=n)
    for v in b.verts:
        k = sum(abs(c) > .49 for c in v.co); out = v.co.copy(); v.co = Vector(v.co[i]*size[i] for i in range(3)); worn = .5+.5*mn.noise(v.co*.9+o)
        if k > 1: v.co -= Vector(math.copysign(1, out[i]) if abs(out[i]) > .49 else 0 for i in range(3))*(.04+.10*worn)
        v.co += mn.noise_vector(v.co*.8+o)*rough*1.5+mn.noise_vector(v.co*2.6+o)*rough
    b.transform(Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z")); t = bpy.data.meshes.new("t"); b.to_mesh(t); bm.from_mesh(t); b.free()
def done(name, bm, tris):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:]); me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.materials.append(MAT); ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob; n = sum(len(p.vertices)-2 for p in me.polygons); d = ob.modifiers.new("d", "DECIMATE"); d.ratio = min(1, tris/n); bpy.ops.object.modifier_apply(modifier="d")
    for p in ob.data.polygons: p.use_smooth = True
    ob.data.set_sharp_from_angle(angle=math.radians(38)); c = np.array([v.co for v in ob.data.vertices]); print(name, "tris", sum(len(p.vertices)-2 for p in ob.data.polygons), c.min(0).round(2), c.max(0).round(2))
def courses(lo, hi): v = rng.uniform(lo, hi, round(20/(lo+hi))); return v/v.sum()*10
bm = bmesh.new(); z = 0                                   # Quoin: long and short work, 2.2 square, 10 high
for i, h in enumerate(courses(.95, 1.5)):
    stone(bm, (2.2+rng.uniform(-.12, .06), 2.2+rng.uniform(-.12, .06), h+.03), (rng.uniform(-.04, .04), rng.uniform(-.04, .04), z+h/2), rng.uniform(-.035, .035)); z += h
done("Quoin", bm, 1100)
bm = bmesh.new(); z = 0                                   # Pier: 4 wide, 1.7 deep, front = -Y, joints broken from course to course
for i, h in enumerate(courses(.95, 1.5)):
    at = -2.; cut = (rng.uniform(1.3, 1.7), 0) if i % 2 else (rng.uniform(2.3, 2.7), 0)
    for w in (cut[0], 4-cut[0]): stone(bm, (w+.03, 1.7, h+.03), (at+w/2, rng.uniform(-.09, .03), z+h/2), rng.uniform(-.012, .012)); at += w
    z += h
done("Pier", bm, 1500)
bm = bmesh.new(); stone(bm, (8, 1.9, 1.2), (0, 0, .6), 0, .06, .4); done("Lintel", bm, 420)
bpy.ops.export_scene.gltf(filepath="./Corners.glb", export_format="GLB", export_yup=True)
