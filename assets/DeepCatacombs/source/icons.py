import bpy, math
from mathutils import Vector
bpy.ops.wm.open_mainfile(filepath="out/DeepCatacombs.blend"); D=bpy.data.objects; sc=bpy.context.scene
for o in list(D): o.hide_render=True
sc.render.engine="CYCLES"; sc.cycles.samples=48; sc.cycles.use_denoising=False; sc.render.resolution_x=sc.render.resolution_y=256; sc.render.film_transparent=True; w=bpy.data.worlds.new("w"); sc.world=w; w.use_nodes=True; w.node_tree.nodes["Background"].inputs[0].default_value=(.16,.15,.14,1)
for loc,e in (((-3,-4,3),420),((3,-2,2.5),130)):
    l=bpy.data.lights.new("a","AREA"); l.energy=e; l.size=1.2; o=bpy.data.objects.new("a",l); bpy.context.collection.objects.link(o); o.location=loc; o.rotation_euler=(-Vector(loc)).to_track_quat("-Z","Y").to_euler()
c=bpy.data.cameras.new("c"); c.type="ORTHO"; co=bpy.data.objects.new("c",c); bpy.context.collection.objects.link(co); co.location=(0,-6,0); co.rotation_euler=(math.pi/2,0,0); sc.camera=co
for n in ("Campanile","Urchin","Turret","Nummulite","Crab"):
    o=D["Fossil"+n]; o.hide_render=False; o.location=(0,0,0); o.rotation_euler=(0,math.radians(38),0) if n=="Campanile" else (math.radians(68),0,math.radians(-8)); c.ortho_scale=2.15 if n=="Campanile" else 1.5; sc.render.filepath=f"//../out/icon_{n}.png"; bpy.ops.render.render(write_still=True); o.hide_render=True
