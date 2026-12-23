import bpy, math, sys
from mathutils import Vector
bpy.ops.wm.open_mainfile(filepath="out/DeepCatacombs.blend"); D=bpy.data.objects; sc=bpy.context.scene
for o in list(D): o.hide_render=True
def put(n,loc,rz=0,sc_=(1,1,1),rx=0):
    o=D[n].copy(); bpy.context.collection.objects.link(o); o.hide_render=False; o.location=loc; o.rotation_euler=(rx,0,rz); o.scale=sc_; return o
def cam(loc,to,f=22,p=2600):
    c=bpy.data.cameras.new("c"); c.lens=f; o=bpy.data.objects.new("c",c); bpy.context.collection.objects.link(o); o.location=loc; o.rotation_euler=(Vector(to)-Vector(loc)).to_track_quat("-Z","Y").to_euler(); sc.camera=o
    l=bpy.data.lights.new("s","SPOT"); l.energy=p; l.spot_size=math.radians(80); l.spot_blend=.8; l.shadow_soft_size=.1; l.color=(1,.95,.85); s=bpy.data.objects.new("s",l); bpy.context.collection.objects.link(s); s.location=Vector(loc)+Vector((.7,0,-.6)); s.rotation_euler=o.rotation_euler
sc.render.engine="CYCLES"; sc.cycles.samples=40; sc.cycles.use_denoising=False; sc.render.resolution_x,sc.render.resolution_y=640,480; w=bpy.data.worlds.new("w"); sc.world=w; w.use_nodes=True; w.node_tree.nodes["Background"].inputs[0].default_value=(0,0,0,1)
which=sys.argv[1]
if which=="tunnel":
    L=["WallHagueA","WallHagueB","WallHagueC","WallHagueGap"]; Rr=["WallCutA","WallBrokenA","WallCutB","WallMasonA"]
    for i in range(4):
        put(L[i],(-2.7,4+i*7.8,-1),math.pi/2); put(Rr[i],(2.7,4+i*7.8,-1),-math.pi/2)
    for i in range(3): put("CeilA" if i!=1 else "CeilB",(0,5+i*11.6,7.2),0,(.6,1,1)); put(["FloorA","FloorC","FloorB"][i],(0,5+i*11.6,0),0,(.6,1,1))
    put("Collapse",(0,27,0),0,(.95,1,1)); cam((.3,8,5),(-.5,27,4.6))
elif which=="face":
    put("FaceB",(0,0,0)); put("WallBrokenA",(-7.2,0,-1)); put("WallHagueA",(7.2,0,-1)); cam((1.6,-9,5),(0,0,4.4),30,1500)
elif which=="props":
    put("FloorA",(0,0,0)); put("FloorB",(12,0,0)); put("WellRing",(-1,2,0)); put("LidA",(-1,2,2.45)); put("LidB",(-1,2,2.45)); put("Ladder",(-1,-1.7,0)); put("PillarA",(6.5,3,0)); put("Table",(11,3,0)); put("Blocks",(12,-3,0)); put("RockA",(6,-3,0)); put("Timber",(14,5.5,0)); put("Heap",(4,-4.5,0),0,(.5,.5,.5)); cam((6,-15,8),(5,1,3),24,5000)
elif which=="fossils":
    for i,n in enumerate(["FossilCampanile","FossilUrchin","FossilTurret","FossilNummulite","FossilCrab"]): put(n,((i-2)*1.45,0,0),0,(1,1,1),0 if i==0 else math.radians(65))
    cam((0,-7,1.5),(0,0,0),45,500)
sc.render.filepath=f"//../r_{which}.png"; bpy.ops.render.render(write_still=True)
