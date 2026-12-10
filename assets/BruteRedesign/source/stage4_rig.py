"""Stage 4: R15 rig, skin weights, split into the 15 Roblox body parts (watertight, capped), export.
Bones follow Roblox's R15 avatar naming (Root > HumanoidRootNode > LowerTorso > ...), plus a Jaw bone in
the head and three 3-joint claw fingers per hand named like the old BruteRig's (LeftHandIndex1..3), so
BruteAnimation's finger curl finds them. Parts are named <Part>_Geo. Writes BruteRedesign.blend/.fbx."""
import sys, math, json
sys.path.insert(0, "/home/claude/brute")
from common import *

bpy.ops.wm.open_mainfile(filepath=OUT + "/stage3.blend")
sk = json.load(open(OUT + "/skeleton.json"))
J = {k: Vector(v) for k, v in sk["joints"].items()}
HC, MC = Vector(sk["head"]), Vector(sk["mouth"])
body = bpy.data.objects["Brute"]

# ---- armature -------------------------------------------------------------------------------
arm_data = bpy.data.armatures.new("BruteArmature")
arm = link(bpy.data.objects.new("BruteRig", arm_data))
activate(arm)
bpy.ops.object.mode_set(mode="EDIT")
eb = arm_data.edit_bones
BONES = {}


def bone(name, head, tail, parent=None, roll=0.0):
    b = eb.new(name)
    b.head, b.tail, b.roll = Vector(head), Vector(tail), roll
    if parent:
        b.parent = eb[parent]
        b.use_connect = False
    BONES[name] = b
    return b


hip_mid = (J["LeftHip"] + J["RightHip"]) / 2
bone("Root", (0, 0, 0), (0, 0, 1))
bone("HumanoidRootNode", J["Root"], J["Root"] + Vector((0, 0, 1)), "Root")
bone("LowerTorso", J["Root"], J["Waist"], "HumanoidRootNode")
bone("UpperTorso", J["Waist"], J["Neck"], "LowerTorso")
bone("Head", J["Neck"], HC + Vector((0, -0.2, 1.6)), "UpperTorso")
bone("Jaw", J["Jaw"], HC + Vector((0, -1.75, -3.3)), "Head")          # hinge behind the cheeks -> chin
for s in ("Left", "Right"):
    bone(s + "UpperArm", J[s + "Shoulder"], J[s + "Elbow"], "UpperTorso")
    bone(s + "LowerArm", J[s + "Elbow"], J[s + "Wrist"], s + "UpperArm")
    bone(s + "Hand", J[s + "Wrist"], J[s + "Hand"], s + "LowerArm")
    for f in ("Index", "Middle", "Thumb"):
        p = s + "Hand" + f
        bone(p + "1", J[p + "1"], J[p + "2"], s + "Hand")
        bone(p + "2", J[p + "2"], J[p + "Tip"], p + "1")
        bone(p + "3", J[p + "Tip"], J[p + "End"] + (J[p + "End"] - J[p + "Tip"]) * 1.2, p + "2")  # runs through the claw
    bone(s + "UpperLeg", J[s + "Hip"], J[s + "Knee"], "LowerTorso")
    bone(s + "LowerLeg", J[s + "Knee"], J[s + "Ankle"], s + "UpperLeg")
    bone(s + "Foot", J[s + "Ankle"], J[s + "Toe"], s + "LowerLeg")
bpy.ops.object.mode_set(mode="OBJECT")
DEFORM_SKIP = {"Root", "HumanoidRootNode"}
for b in arm_data.bones:
    b.use_deform = b.name not in DEFORM_SKIP

# ---- skin weights: bone-heat, then fixes ----------------------------------------------------
activate(arm, [body])
bpy.context.view_layer.objects.active = arm
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
vg = {g.name: g for g in body.vertex_groups}
assert "Jaw" in vg and len(vg["Jaw"].name), "heat weighting produced no jaw"

# connected islands = teeth / claws / eyes (the body is one island)
import bmesh as _bm
bm = _bm.new()
bm.from_mesh(body.data)
bm.verts.ensure_lookup_table()
island = [-1] * len(bm.verts)
islands = []
for v in bm.verts:
    if island[v.index] >= 0:
        continue
    stack, members = [v], []
    island[v.index] = len(islands)
    while stack:
        a = stack.pop()
        members.append(a.index)
        for e in a.link_edges:
            o = e.other_vert(a)
            if island[o.index] < 0:
                island[o.index] = len(islands)
                stack.append(o)
    islands.append(members)
bm.free()
islands.sort(key=len, reverse=True)
body_island, extras = islands[0], islands[1:]
V = body.data.vertices
mouth_plane_n = rot_euler((14, 0, 0)).to_matrix() @ Vector((0, 0, 1))


def set_rigid(idx, bone_name):
    for g in body.vertex_groups:
        g.remove(idx)
    vg[bone_name].add(idx, 1.0, "REPLACE")


for members in extras:
    c = sum((V[i].co for i in members), Vector()) / len(members)
    if (c - HC).length < 3.5:                                   # teeth and eyes
        upper = (c - MC).dot(mouth_plane_n) > 0
        set_rigid(members, "Head" if upper else "Jaw")
    else:                                                       # claws ride the last finger bone
        name = min((b for b in arm_data.bones if b.name.endswith("3")),
                   key=lambda b: (arm.matrix_world @ b.head_local - c).length).name
        set_rigid(members, name)

# head vs jaw on the body itself: everything under the mouth gap and in front of the hinge follows
# the jaw rigidly (heat weighting bleeds the chin into the neck otherwise)
for i in body_island:
    co = V[i].co
    rel = co - MC
    if (co - HC).length < 3.6 and rel.dot(mouth_plane_n) < -0.05 and co.y < J["Jaw"].y - 0.15 and co.z > J["NeckTop"].z - 2.4:
        k = min(1.0, (-rel.dot(mouth_plane_n) - 0.05) / 0.25)
        for g in body.vertex_groups:
            if g.name != "Jaw":
                try:
                    w = g.weight(i)
                    g.add([i], w * (1 - k), "REPLACE")
                except RuntimeError:
                    pass
        try:
            wj = vg["Jaw"].weight(i)
        except RuntimeError:
            wj = 0
        vg["Jaw"].add([i], max(wj, k), "REPLACE")

activate(body)
bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)   # Roblox: 4 influences per vertex
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
bpy.ops.object.vertex_group_clean(group_select_mode="ALL", limit=0.01)
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)

# ---- split into the 15 R15 parts ------------------------------------------------------------
PART_OF = {b.name: b.name for b in arm_data.bones}
PART_OF["Jaw"] = "Head"
for b in arm_data.bones:
    if "Hand" in b.name and b.name[-1].isdigit():
        PART_OF[b.name] = b.name.split("Hand")[0] + "Hand"
PARTS = ["Head", "UpperTorso", "LowerTorso"] + [s + p for s in ("Left", "Right")
         for p in ("UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot")]
gname = {g.index: g.name for g in body.vertex_groups}


def part_of_vertex(v):
    score = {}
    for ge in v.groups:
        p = PART_OF.get(gname[ge.group])
        if p in PARTS:
            score[p] = score.get(p, 0) + ge.weight
    return max(score, key=score.get) if score else "LowerTorso"


# no vertex may be left without weights (it would stay behind when the rig moves): borrow a neighbour's
bm = bmesh.new(); bm.from_mesh(body.data); bm.verts.ensure_lookup_table()
for _ in range(3):
    for v in body.data.vertices:
        if sum(g.weight for g in v.groups) > 0.5:
            continue
        for e in bm.verts[v.index].link_edges:
            o = V[e.other_vert(bm.verts[v.index]).index]
            if sum(g.weight for g in o.groups) > 0.5:
                for g in list(v.groups):
                    body.vertex_groups[g.group].remove([v.index])
                for g in o.groups:
                    body.vertex_groups[g.group].add([v.index], g.weight, "REPLACE")
                break
bm.free()
activate(body)
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
vpart = [part_of_vertex(v) for v in V]
# the whole body's smooth vertex normals: reused on the parts so the cuts at the joints don't show
orig_normal = [v.normal.copy() for v in V]
oid = body.data.attributes.new("orig_id", "INT", "POINT")
oid.data.foreach_set("value", list(range(len(V))))

# each face goes to the part most of its corners belong to, then a few smoothing passes so part
# borders are clean loops instead of jagged, pinched zig-zags
bm = bmesh.new(); bm.from_mesh(body.data); bm.faces.ensure_lookup_table()
flabel = []
for f in bm.faces:
    votes = {}
    for v in f.verts:
        votes[vpart[v.index]] = votes.get(vpart[v.index], 0) + 1
    flabel.append(max(votes, key=votes.get))
for _ in range(4):
    new = flabel[:]
    for f in bm.faces:
        votes = {flabel[f.index]: 1.5}
        for e in f.edges:
            for g in e.link_faces:
                if g is not f:
                    votes[flabel[g.index]] = votes.get(flabel[g.index], 0) + 1
        new[f.index] = max(votes, key=votes.get)
    flabel = new
bm.free()

parts = {}
for p in PARTS:
    o = body.copy()
    o.data = body.data.copy()
    o.name = p + "_Geo"
    o.data.name = p + "_Geo"
    link(o)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if flabel[f.index] != p], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    capl = bm.faces.layers.int.new("is_cap")
    old = set(bm.faces)
    # cap every open seam with a fan to its centre, wound from the faces next to it. Works even where
    # a seam pinches at a vertex (the built-in hole fill skips those). The centre vertex takes the
    # seam's averaged skin weights, so it moves with the part.
    dl = bm.verts.layers.deform.active
    # walk each seam as its own closed loop (following the face winding), so a vertex where two seams
    # touch gets two separate fans instead of one tangled one
    out = {}
    for e in bm.edges:
        if e.is_boundary:
            l = e.link_loops[0]
            out.setdefault(l.vert, []).append((e, l.link_loop_next.vert))
    used = set()
    seams = []
    for start in list(out):
        for e0, nxt in out[start]:
            if e0 in used:
                continue
            loop, seen, e = [], {}, e0
            while e is not None and e not in used:
                used.add(e)
                l = e.link_loops[0]
                if l.vert in seen:                     # came back through a vertex: close that sub-loop off
                    i = seen[l.vert]
                    seams.append(loop[i:])
                    for a_, _ in loop[i:]:
                        seen.pop(a_, None)
                    loop = loop[:i]
                seen[l.vert] = len(loop)
                loop.append((l.vert, l.link_loop_next.vert))
                v = l.link_loop_next.vert
                e = next((x for x, _ in out.get(v, []) if x not in used), None)
            if loop:
                seams.append(loop)
    for loop in seams:
        verts = [a_ for a_, _ in loop]
        c = sum((v.co for v in verts), Vector()) / len(verts)
        w = {}
        for v in verts:
            for g, x in v[dl].items():
                w[g] = w.get(g, 0) + x / len(verts)
        cv = bm.verts.new(c)
        top = sorted(w.items(), key=lambda t: -t[1])[:4]
        tot = sum(x for _, x in top)
        for g, x in top:
            cv[dl][g] = x / tot
        for a_, b_ in loop:
            bm.faces.new((b_, a_, cv))
    uv = bm.loops.layers.uv.active
    for f in bm.faces:
        if f not in old:
            f[capl] = 1
            for l in f.loops:
                l[uv].uv = (0.999, 0.999)                     # hidden caps: a black corner of the atlas
    bmesh.ops.triangulate(bm, faces=list(bm.faces))          # Roblox triangulates anyway; tangents need tris
    bm.to_mesh(o.data)
    bm.free()
    me = o.data
    ids = [0] * len(me.vertices)
    me.attributes["orig_id"].data.foreach_get("value", ids)
    cap = [0] * len(me.polygons)
    me.attributes["is_cap"].data.foreach_get("value", cap)
    loop_n = [None] * len(me.loops)
    for poly in me.polygons:
        for li in poly.loop_indices:
            loop_n[li] = poly.normal.copy() if cap[poly.index] else orig_normal[ids[me.loops[li].vertex_index]]
    me.normals_split_custom_set(loop_n)
    me.attributes.remove(me.attributes["orig_id"])
    me.attributes.remove(me.attributes["is_cap"])
    o.parent = arm
    parts[p] = o
bpy.data.objects.remove(body)

# ---- the caps' UV corner must be black/flat in every map (checked: no island may sit there) ----
from PIL import Image
for name, fillc in (("Color", (0, 0, 0)), ("Normal", (128, 128, 255)), ("Roughness", (204, 204, 204)), ("Emissive", (0, 0, 0))):
    path = f"{OUT}/textures/Brute{name}.png"
    im = Image.open(path).convert("RGB")
    w, h = im.size
    box = (w - 12, 0, w, 12)                      # UV (0.999, 0.999) = top-right pixels
    if name == "Color":
        lum = max(max(p) for p in im.crop(box).getdata())
        assert lum < 40, f"an island overlaps the cap corner (max {lum})"
    im.paste(fillc, box)
    im.save(path)
for img in bpy.data.images:
    img.reload()

# ---- report + save + export -----------------------------------------------------------------
stats = {p: tri_count(o) for p, o in parts.items()}
total = sum(stats.values())
for p, o in parts.items():
    print(f"{p:14s} tris {stats[p]:5d}")
print("TOTAL tris", total, "bones", len(arm_data.bones), "objects", len(parts))
json.dump({"tris": stats, "total": total, "bones": [b.name for b in arm_data.bones]}, open(OUT + "/stats.json", "w"), indent=1)

bpy.ops.wm.save_as_mainfile(filepath=OUT + "/BruteRedesign.blend")
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
for o in parts.values():
    o.select_set(True)
bpy.ops.export_scene.fbx(filepath=OUT + "/BruteRedesign.fbx", use_selection=True, object_types={"ARMATURE", "MESH"},
                         apply_unit_scale=True, global_scale=1.0, axis_forward="-Z", axis_up="Y",
                         add_leaf_bones=False, primary_bone_axis="Y", secondary_bone_axis="X",
                         use_armature_deform_only=False, bake_anim=False, mesh_smooth_type="OFF",
                         use_tspace=True, path_mode="COPY", embed_textures=True)
