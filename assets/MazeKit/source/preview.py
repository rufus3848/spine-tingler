# Renders a test stretch of corridor from the kit (MazeKit.blend) to assets/MazeKit/renders/.
#   blender.exe -b assets/MazeKit/MazeKit.blend --python assets/MazeKit/source/preview.py -- [name]
import bpy, math, os, sys
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
OUT = os.path.join(ROOT, "renders")
os.makedirs(OUT, exist_ok=True)
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
shot = argv[0] if argv else "corridor"

P = 316 / 15
T = 3.0
src = {o.name: o for o in bpy.data.objects}
for o in src.values():
    o.hide_render = True


def inst(name, loc, rot=0.0):
    o = src[name].copy()
    o.hide_render = False
    o.location = loc
    o.rotation_euler = (0, 0, rot)
    bpy.context.collection.objects.link(o)
    return o


# a corridor running along +Y, walls at x = +-P/2, three cells long, then a turn
walls = ["WallAshlar", "WallWorn", "WallCracked", "WallMossy"]
for k in range(4):
    y = k * P
    inst(walls[k % 4], (-P / 2, y, 0), math.pi / 2)
    inst(walls[(k + 2) % 4], (P / 2, y, 0), math.pi / 2)
    inst("FloorDry" if k % 2 == 0 else "FloorDamp", (0, y, 0))
    for sx in (-1, 1):
        inst("Pier" if (k + sx) % 2 else "PierB", (sx * P / 2, y - P / 2, 0))
    inst("Arch", (0, y - P / 2, 24 + 1.3))
inst("WallCracked", (0, 3.5 * P, 0), 0)  # the end wall
inst("Sconce", (-P / 2 + T / 2, 0.5 * P, 9), -math.pi / 2)
inst("Sconce", (P / 2 - T / 2, 2.4 * P, 9), math.pi / 2)
inst("RubbleHeap", (P / 2 - 4, 1.4 * P, 0))
inst("Debris", (-P / 2 + 2.5, 2.2 * P, 0), 1.2)
inst("Roots", (-P / 2 + T / 2, 1.6 * P, 30), -math.pi / 2)
inst("IronRing", (P / 2 - T / 2, 0.9 * P, 5), math.pi / 2)
inst("Tablet", (-P / 2 + T / 2, 2.9 * P, 7), -math.pi / 2)

scn = bpy.context.scene
scn.render.engine = "BLENDER_EEVEE"
scn.eevee.use_gtao = True
scn.eevee.use_soft_shadows = True
scn.eevee.use_bloom = True
scn.render.resolution_x, scn.render.resolution_y = 1280, 720
w = bpy.data.worlds.new("w")
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.012, 0.014, 0.02, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 1.0
scn.world = w
for (x, y, z, e, c) in ((-P / 2 + 3.2, 0.5 * P, 8.2, 900, (1, 0.62, 0.3)), (P / 2 - 3.2, 2.4 * P, 8.2, 900, (1, 0.62, 0.3)), (0, -6, 6, 400, (0.7, 0.8, 1.0))):
    ld = bpy.data.lights.new("l", "POINT")
    ld.energy = e
    ld.color = c
    ld.shadow_soft_size = 0.3
    lo = bpy.data.objects.new("l", ld)
    lo.location = (x, y, z)
    scn.collection.objects.link(lo)
cd = bpy.data.cameras.new("c")
cd.lens = 20
cam = bpy.data.objects.new("c", cd)
scn.collection.objects.link(cam)
scn.camera = cam
if shot == "corridor":
    cam.location = (-2.5, -P * 0.4, 5.5)
    target = Vector((1.5, 3 * P, 9))
elif shot == "close":
    cam.location = (2.0, 0.6 * P, 5)
    target = Vector((-P / 2, 0.5 * P, 7))
else:
    cam.location = (0, -P * 0.4, 16)
    target = Vector((0, 2 * P, 22))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
scn.render.filepath = os.path.join(OUT, shot + ".png")
bpy.ops.render.render(write_still=True)
print("RENDERED", scn.render.filepath)
