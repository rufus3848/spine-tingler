"""Headless preview renders: blender -b -P preview.py -- <out_prefix>"""
import bpy, math, sys
from mathutils import Vector
OUT = "C:/Users/Tjcol/spine-tingler/assets/SakasamaRedesign/"
bpy.ops.wm.open_mainfile(filepath=OUT + "Sakasama.blend")
sc = bpy.context.scene
for o in bpy.data.objects:
    if o.type == "ARMATURE":
        o.hide_render = True
w = sc.world or bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (0.03, 0.03, 0.035, 1)
def light(name, loc, rot, energy, size, col):
    ld = bpy.data.lights.new(name, "AREA"); ld.energy = energy; ld.size = size; ld.color = col
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo); lo.location = loc; lo.rotation_euler = rot
light("Key", (3.5, -7, 9), (0.9, 0, 0.45), 1400, 4, (0.85, 0.9, 1.0))
light("Fill", (-6, 3, 6), (1.0, 0, -2.2), 400, 6, (1.0, 0.85, 0.7))
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
sc.render.resolution_x = 640; sc.render.resolution_y = 900
shots = {
    "front": ((0, -17, 5.2), (0, 0, 5.0), 40),
    "three_quarter": ((9, -13, 6.5), (0, 0, 5.0), 40),
    "side": ((17, 0, 5.2), (0, 0, 5.0), 40),
    "face": ((0.6, -3.2, 9.3), (0, -0.3, 9.3), 40),
    "face_bare": ((0.5, -2.6, 9.35), (0, -0.3, 9.35), 45),
    "face_reveal": ((0.5, -3.0, 9.3), (0, -0.3, 9.2), 42),
}
for name, (loc, tgt, lens) in shots.items():
    cam.location = loc
    d = Vector(tgt) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    if name == "face":
        sc.render.resolution_x = 700; sc.render.resolution_y = 700
    if name == "face_bare":
        bpy.data.objects["Hair"].hide_render = True
    if name == "face_reveal":
        bpy.data.objects["Hair"].hide_render = False
        rig = bpy.data.objects["SakasamaRig"]
        for bn, ang in (("HairFL1", -55), ("HairFR1", 55), ("HairFL2", -20), ("HairFR2", 20)):
            pb = rig.pose.bones[bn]; pb.rotation_mode = "XYZ"; pb.rotation_euler = (0, 0, math.radians(ang))
        pb = rig.pose.bones["Jaw"]; pb.rotation_mode = "XYZ"; pb.rotation_euler = (math.radians(35), 0, 0)
        bpy.context.view_layer.update()
    sc.render.filepath = OUT + "renders/" + name + ".png"
    bpy.ops.render.render(write_still=True)
print("PREVIEWS DONE")
