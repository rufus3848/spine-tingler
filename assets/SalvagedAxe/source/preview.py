"""Renders preview shots of out/SalvagedAxe.blend:  python3 preview.py <out_dir>"""
import math
import os
import sys

import bpy
from mathutils import Vector

OUT = sys.argv[-1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, "SalvagedAxe.blend"))
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = 48
scene.cycles.use_denoising = True
scene.render.resolution_x = 640
scene.render.resolution_y = 640
scene.render.film_transparent = False
world = bpy.data.worlds.new("W")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.035, 0.035, 0.04, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1
scene.world = world

# glow material: make it emit in the preview
for m in bpy.data.materials:
    if m.name == "Glow":
        b = m.node_tree.nodes.get("Principled BSDF")
        b.inputs["Emission Strength"].default_value = 6


def light(name, loc, energy, color=(1, 1, 1), size=0.3):
    d = bpy.data.lights.new(name, "AREA")
    d.energy = energy
    d.color = color
    d.size = size
    o = bpy.data.objects.new(name, d)
    o.location = loc
    o.rotation_euler = (Vector((0, 0, 0.6)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)


light("Key", (0.6, 0.8, 1.3), 60, (1, 0.92, 0.82))
light("Rim", (-0.8, -0.6, 1.0), 40, (0.6, 0.75, 1.0))
light("Fill", (0.4, -0.9, 0.3), 12)

cam_d = bpy.data.cameras.new("Cam")
cam = bpy.data.objects.new("Cam", cam_d)
scene.collection.objects.link(cam)
scene.camera = cam

hand = bpy.data.objects.get("ViewHand")


def shot(name, loc, target, lens=50, show_hand=False):
    if hand:
        hand.hide_render = not show_hand
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam_d.lens = lens
    scene.render.filepath = os.path.join(OUT, f"preview_{name}.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", name)


shot("full", (0.55, 1.6, 0.62), (0.03, 0, 0.5), 45)
shot("head", (0.32, 0.42, 0.92), (0.07, 0, 0.85), 50)
shot("back", (-0.4, -0.45, 0.9), (0.0, 0, 0.8), 50)
shot("hand", (-0.35, 0.35, 0.35), (-0.02, 0, 0.3), 40, True)
