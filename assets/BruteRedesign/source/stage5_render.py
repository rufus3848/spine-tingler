"""Stage 5: presentation renders of the finished, textured, rigged model.
Shots: front, three-quarter, side, back, face close-up (studio rim lighting so the black silhouette
reads), a flashlight-in-the-dark shot (how it looks in the catacombs), and a pose test (crouched
lunge, jaw wrenched open, fingers curled) that checks the skin weights and joint seams.
usage: python3 stage5_render.py [samples]"""
import sys, math
sys.path.insert(0, "/home/claude/brute")
from common import *

SAMPLES = int(sys.argv[-1]) if sys.argv[-1].isdigit() else 48
W, H = 720, 900
bpy.ops.wm.open_mainfile(filepath=OUT + "/BruteRedesign.blend")
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = SAMPLES
sc.cycles.use_denoising = True
sc.render.resolution_x, sc.render.resolution_y = W, H
sc.view_settings.view_transform = "AgX"
sc.view_settings.look = "AgX - Medium High Contrast"
arm = bpy.data.objects["BruteRig"]

# floor + backdrop: dark concrete-grey so the black body has something to stand against
bm = bmesh.new()
bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=60)
floor = mesh_obj("Floor", bm)
fm = bpy.data.materials.new("FloorMat")
fm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.05, 0.05, 0.055, 1)
fm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9
floor.data.materials.append(fm)
sc.world = bpy.data.worlds.new("World")
sc.world.color = (0.0, 0.0, 0.0)
if sc.world.node_tree:
    sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.004, 0.004, 0.005, 1)


def light(name, kind, loc, target, energy, size=1.0, color=(1, 1, 1), spot=None):
    l = bpy.data.objects.new(name, bpy.data.lights.new(name, kind))
    l.data.energy, l.data.color = energy, color
    if kind == "AREA":
        l.data.size = size
    if kind == "SPOT":
        l.data.spot_size = math.radians(spot or 40)
        l.data.spot_blend = 0.6
        l.data.shadow_soft_size = 0.05
    l.location = loc
    l.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(l)
    return l


studio = [light("Key", "AREA", (-9, -14, 17), (0, -1, 9), 1400, 6, (1.0, 0.96, 0.92)),
          light("RimL", "AREA", (11, 9, 14), (0, -1, 9), 2600, 4, (0.75, 0.85, 1.0)),
          light("RimR", "AREA", (-11, 8, 12), (0, -1, 9), 2200, 4, (0.75, 0.85, 1.0)),
          light("Under", "AREA", (0, -9, 4), (0, -2.5, 11), 260, 3, (1.0, 0.85, 0.75))]
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
sc.collection.objects.link(cam)
sc.camera = cam


def shoot(name, loc, tgt, lens):
    cam.location = loc
    cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    sc.render.filepath = f"{OUT}/renders/{name}.png"
    bpy.ops.render.render(write_still=True)
    print("rendered", name)


shoot("1_front", (0, -30, 7.6), (0, 0, 7.4), 50)
shoot("2_three_quarter", (18, -24, 9.5), (0, 0, 7.4), 50)
shoot("3_side", (30, -1, 7.6), (0, -0.5, 7.4), 50)
shoot("4_back", (-15, 26, 9.5), (0, 0, 7.4), 50)
shoot("5_face", (3.2, -13.5, 12.4), (0, -3.2, 11.0), 60)

# in the dark: only a flashlight from the player's eye height
for l in studio:
    l.hide_render = True
fl = light("Flashlight", "SPOT", (2.5, -16, 5.0), (0, -2.5, 10.5), 9000, spot=26, color=(1.0, 0.93, 0.8))
shoot("6_flashlight", (2.0, -16.5, 5.2), (0, -2.5, 9.6), 32)
fl.hide_render = True
for l in studio:
    l.hide_render = False

# pose test: crouched lunge, head up, jaw wrenched open, one arm reaching, claws curled
activate(arm)
bpy.ops.object.mode_set(mode="POSE")
pb = arm.pose.bones
def rot(b, x=0, y=0, z=0):
    pb[b].rotation_mode = "XYZ"
    pb[b].rotation_euler = (math.radians(x), math.radians(y), math.radians(z))
rot("UpperTorso", 28)
rot("Head", -30)
rot("Jaw", 22)
rot("RightUpperArm", -70, 0, -15)
rot("RightLowerArm", 25)
rot("LeftUpperArm", 10, 0, 20)
for s in ("Left", "Right"):
    rot(s + "UpperLeg", -45)
    rot(s + "LowerLeg", 70)
    rot(s + "Foot", -25)
    for f in ("Index", "Middle", "Thumb"):
        for i in (1, 2, 3):
            rot(s + "Hand" + f + str(i), 25)
pb["HumanoidRootNode"].location = (0, -2.0, 0)  # bone-local: drops the hips (bone points up)
bpy.ops.object.mode_set(mode="OBJECT")
shoot("7_pose_test", (14, -20, 8.5), (0, -1.5, 6.0), 45)

from PIL import Image
names = ["1_front", "2_three_quarter", "3_side", "4_back", "5_face", "6_flashlight", "7_pose_test"]
ims = [Image.open(f"{OUT}/renders/{n}.png").convert("RGB") for n in names]
cols = 4
sheet = Image.new("RGB", (W * cols, H * 2), (0, 0, 0))
for i, im in enumerate(ims):
    sheet.paste(im, ((i % cols) * W, (i // cols) * H))
sheet.save(f"{OUT}/renders/BruteRedesign_sheet.png")
