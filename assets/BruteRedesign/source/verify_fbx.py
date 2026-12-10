"""Re-import the exported FBX and check what Roblox will get: parts, bones, weights, watertightness."""
import bpy, bmesh
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath="/home/claude/brute/BruteRedesign.fbx")
arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
problems, tot = [], 0
for o in meshes:
    me = o.data
    tot += sum(len(p.vertices) - 2 for p in me.polygons)
    unweighted = sum(1 for v in me.vertices if abs(sum(g.weight for g in v.groups) - 1) > 0.01)
    over4 = sum(1 for v in me.vertices if len([g for g in v.groups if g.weight > 0]) > 4)
    bm = bmesh.new(); bm.from_mesh(me)
    openе = sum(1 for e in bm.edges if not e.is_manifold); bm.free()
    if unweighted or over4 or openе or not any(m.type == "ARMATURE" for m in o.modifiers):
        problems.append((o.name, unweighted, over4, openе))
print("RESULT armatures", len(arms), "bones", len(arms[0].data.bones), "meshes", len(meshes), "tris", tot, "problems", problems)
