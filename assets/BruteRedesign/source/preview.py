"""Quick shape check: Workbench renders of a .blend from 4 angles + a face close-up, tiled into one PNG.
usage: python3 preview.py file.blend out.png"""
import sys, math
sys.path.insert(0, "/home/claude/brute")
import bpy
from mathutils import Vector

args = [a for a in sys.argv if not a.startswith('--')]
src, out = args[-2], args[-1]
bpy.ops.wm.open_mainfile(filepath=src)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 12
sc.cycles.use_denoising = True
sc.cycles.max_bounces = 2
GREY = "--grey" in sys.argv
if GREY:
    mat = bpy.data.materials.new("Clay")
    mat.diffuse_color = (0.5, 0.5, 0.5, 1)
    for o in sc.objects:
        if o.type == "MESH":
            o.data.materials.clear(); o.data.materials.append(mat)
for o in sc.objects:
    if o.name.endswith('High') or o.name.endswith('Cage'):
        o.hide_render = True
if not sc.world:
    sc.world = bpy.data.worlds.new("W")
sc.world.color = (0.18, 0.18, 0.2)
for n, rot, e in (("Key", (50, 0, -35), 3.0), ("Rim", (-60, 0, 160), 4.0)):
    l = bpy.data.objects.new(n, bpy.data.lights.new(n, "SUN"))
    l.data.energy = e
    l.rotation_euler = [math.radians(a) for a in rot]
    sc.collection.objects.link(l)
sc.render.resolution_x, sc.render.resolution_y = 480, 640
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
sc.collection.objects.link(cam)
sc.camera = cam
shots = [("front", Vector((0, -30, 7.5)), Vector((0, 0, 7.2)), 50),
         ("three_q", Vector((19, -22, 9)), Vector((0, 0, 7.2)), 50),
         ("side", Vector((30, 0, 7.5)), Vector((0, 0, 7.2)), 50),
         ("back", Vector((-14, 26, 9)), Vector((0, 0, 7.2)), 50),
         ("face", Vector((4.5, -12, 12.6)), Vector((0, -3.3, 11.2)), 55)]
paths = []
for name, loc, tgt, lens in shots:
    cam.location = loc
    cam.rotation_euler = (tgt - loc).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    p = f"/tmp/prev_{name}.png"
    sc.render.filepath = p
    bpy.ops.render.render(write_still=True)
    paths.append(p)
from PIL import Image
ims = [Image.open(p) for p in paths]
sheet = Image.new("RGB", (480 * len(ims), 640))
for i, im in enumerate(ims):
    sheet.paste(im, (480 * i, 0))
sheet.save(out)
