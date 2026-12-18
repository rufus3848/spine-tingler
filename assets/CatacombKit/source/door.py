import sys; sys.argv=['x']; src=open('export.py').read().split("bpy.ops.wm.open_mainfile(filepath='out/skins.blend')")[0]; exec(src)
import numpy as np
bpy.ops.wm.open_mainfile(filepath='out/skins.blend')
for o in list(bpy.data.objects):
    if o.name!='WallDoor': bpy.data.objects.remove(o)
o=bpy.data.objects['WallDoor']; m=o.data
# the relief is in the normal map, measured from the flat wall: so the face's normals must be the wall's own
fn=np.array([p.normal[:] for p in m.polygons]); front=np.array([all(m.vertices[v].co.y<.6 for v in p.vertices) for p in m.polygons]); sg=np.sign(np.median(fn[front][:,1])); print('front',front.mean(),'sign',sg)
L=[None]*len(m.loops)
for i,p in enumerate(m.polygons):
    for l in p.loop_indices: L[l]=(0,float(sg),0) if front[i] else tuple(p.normal)
m.normals_split_custom_set(L); m.materials.clear(); m.materials.append(texmat('WallDoor')); m.name='WallDoor'
for x in bpy.data.objects: x.select_set(True)
bpy.ops.export_scene.gltf(filepath=O+'CatacombDoor.glb',export_format='GLB',use_selection=True,export_image_format='JPEG',export_image_quality=95,export_animations=False,export_yup=True,export_normals=True); print(os.path.getsize(O+'CatacombDoor.glb'))
