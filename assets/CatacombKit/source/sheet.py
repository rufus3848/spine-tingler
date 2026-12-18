# contact sheet: python3 sheet.py out.jpg Name Name ...
import bpy,sys,math,json,numpy as np,cv2
from mathutils import Vector
P='/home/claude/kit/p2/'; names=sys.argv[2:]; tiles=[]
for n in names:
    bpy.ops.wm.open_mainfile(filepath=P+n+'.blend'); o=bpy.data.objects[n]; m=bpy.data.materials.new('m'); m.use_nodes=True; t=m.node_tree; b=t.nodes['Principled BSDF']; L=t.links.new
    def im(s,cs): i=t.nodes.new('ShaderNodeTexImage'); i.image=bpy.data.images.load(P+f'{n}_{s}.png'); i.image.colorspace_settings.name=cs; return i
    L(im('c','sRGB').outputs[0],b.inputs['Base Color']); L(im('r','Non-Color').outputs[0],b.inputs['Roughness']); q=t.nodes.new('ShaderNodeNormalMap'); L(im('n','Non-Color').outputs[0],q.inputs['Color']); L(q.outputs[0],b.inputs['Normal']); o.data.materials.clear(); o.data.materials.append(m)
    j=json.load(open(P+n+'.json')); lo,hi=np.array(j['lo']),np.array(j['hi']); c=(lo+hi)/2; s=-1 if j['flip'] else 1; C=Vector((c[0]*s,-c[2]*s,c[1])); R=float(np.linalg.norm(hi-lo))/2
    S=bpy.context.scene; S.render.engine='CYCLES'; S.cycles.samples=12; S.cycles.use_denoising=True; S.cycles.max_bounces=2; S.render.resolution_x=S.render.resolution_y=360; S.view_settings.view_transform='Standard'
    d=Vector((.75*s,1.*s,.55)).normalized()
    if n in('BoneWallEnds','MemorialFrame','Alcove','Drift'): d=Vector((.45*s,-1.*s,.3)).normalized()
    cam=bpy.data.objects.new('c',bpy.data.cameras.new('c')); cam.data.lens=60; cam.data.clip_end=500; e=C+d*R*3.5; cam.location=e; cam.rotation_euler=(C-e).to_track_quat('-Z','Y').to_euler(); S.collection.objects.link(cam); S.camera=cam
    for off,p in((Vector((1.2*s*d.y*1.3,-d.x*1.3,1.)),150),(Vector((-d.y*1.5,d.x*1.5,.3)),35),(d,18)): l=bpy.data.lights.new('l','POINT'); l.energy=p*R*R*4; l.shadow_soft_size=R*.15; x=bpy.data.objects.new('l',l); x.location=C+(off if off!=d else d*1.6)*R*2; S.collection.objects.link(x)
    S.world=bpy.data.worlds.new('w'); S.render.image_settings.file_format='JPEG'; S.render.filepath='/tmp/t.jpg'; bpy.ops.render.render(write_still=True); g=cv2.imread('/tmp/t.jpg'); cv2.putText(g,f'{n} {j["tris"]}',(6,16),0,.5,(255,255,255),1); tiles.append(g)
w=6 if len(tiles)>8 else 4
while len(tiles)%w: tiles.append(np.zeros((360,360,3),np.uint8))
cv2.imwrite(sys.argv[1],np.vstack([np.hstack(tiles[i:i+w]) for i in range(0,len(tiles),w)]))
