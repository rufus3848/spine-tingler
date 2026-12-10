"""Contact sheets for the Brute's clips + IK reach check (feet/hands must hit their targets).
usage: python3 anim_preview.py Clip1,Clip2 [frames_per_clip]"""
import sys, math
sys.path.insert(0, "/home/claude/brute")
import bpy, bmesh
from mathutils import Vector
from anim_rig import Rig
from anim_clips import CLIPS

names = sys.argv[1].split(",") if len(sys.argv) > 1 and sys.argv[1] != "all" else list(CLIPS)
N = int(sys.argv[2]) if len(sys.argv) > 2 else 6
W, H = 300, 360

rig = Rig()
sc = rig.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 6
sc.cycles.use_denoising = True
sc.render.resolution_x, sc.render.resolution_y = W, H
clay = bpy.data.materials.new("Clay")
clay.diffuse_color = (0.55, 0.55, 0.55, 1)
clay.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.5, 0.5, 0.5, 1)
for o in sc.objects:
    if o.type == "MESH":
        o.data.materials.clear()
        o.data.materials.append(clay)
bm = bmesh.new()
bmesh.ops.create_grid(bm, x_segments=12, y_segments=12, size=30)
fm = bpy.data.meshes.new("Floor")
bm.to_mesh(fm)
floor = bpy.data.objects.new("Floor", fm)
sc.collection.objects.link(floor)
fmat = bpy.data.materials.new("FloorMat")
fmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.14, 0.18, 1)
fm.materials.append(fmat)
sc.world = bpy.data.worlds.new("W")
sc.world.color = (0.25, 0.27, 0.3)
if sc.world.node_tree:
    sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.25, 0.27, 0.3, 1)
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (math.radians(40), 0, math.radians(-30))
sc.collection.objects.link(sun)
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.lens = 40

from PIL import Image, ImageDraw
rows = []
for name in names:
    fn, length, loop, mask, extra = CLIPS[name]
    drop = extra.get("drop", 0.0)
    floor.location.z = 0.0
    tgt = Vector((0, -1.0, 6.0 - drop * 0.6))
    loc = Vector((15, -21, 9.0 - drop * 0.5))
    cam.location = loc
    cam.rotation_euler = (tgt - loc).to_track_quat("-Z", "Y").to_euler()
    worst = 0.0
    ims = []
    for i in range(N):
        t = length * i / N if length > 0 else 0.0
        rig.apply(fn(t))
        for key, (ik, cr) in rig.cons.items():
            if ik.influence > 0.5:
                lower = ("" if True else "") + key.replace("Foot", "LowerLeg").replace("Hand", "LowerArm")
                end = rig.arm.pose.bones[lower].tail
                err = (end - rig.targets[key].location).length
                worst = max(worst, err)
        p = f"/tmp/cl_{name}_{i}.png"
        sc.render.filepath = p
        bpy.ops.render.render(write_still=True)
        im = Image.open(p).convert("RGB")
        ImageDraw.Draw(im).text((6, 6), f"{name} t={t:.2f}", fill=(255, 255, 0))
        ims.append(im)
    # tallest point while crawling must clear a 10-stud ceiling
    top = None
    if drop:
        dg = bpy.context.evaluated_depsgraph_get()
        top = max(max((o.evaluated_get(dg).matrix_world @ v.co).z for v in o.evaluated_get(dg).to_mesh().vertices)
                  for o in sc.objects if o.type == "MESH" and o.name.endswith("_Geo"))
    print(f"CLIP {name}: worst IK miss {worst:.3f} studs" + (f", top {top:.2f}" if top else ""))
    row = Image.new("RGB", (W * N, H))
    for i, im in enumerate(ims):
        row.paste(im, (i * W, 0))
    rows.append(row)
sheet = Image.new("RGB", (W * N, H * len(rows)))
for i, r in enumerate(rows):
    sheet.paste(r, (0, i * H))
out = f"/home/claude/brute/anim_{'_'.join(names) if len(names) < 4 else 'sheet'}.png"
sheet.save(out)
print("SHEET", out)
