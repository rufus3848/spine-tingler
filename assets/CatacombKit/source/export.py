import bpy,sys,os,math; sys.path.insert(0,'.')
O='/mnt/user-data/outputs/'
def texmat(n):
    m=bpy.data.materials.new(n); m.use_nodes=True; t=m.node_tree; b=t.nodes['Principled BSDF']
    for s,k,cs in(('c','Base Color','sRGB'),('n','Normal','Non-Color'),('r','Roughness','Non-Color')):
        i=t.nodes.new('ShaderNodeTexImage'); i.image=bpy.data.images.load(f'/home/claude/kit/out/{n}_{s}.png'); i.image.colorspace_settings.name=cs
        if s=='n': q=t.nodes.new('ShaderNodeNormalMap'); t.links.new(i.outputs[0],q.inputs['Color']); t.links.new(q.outputs[0],b.inputs[k])
        elif s=='r': q=t.nodes.new('ShaderNodeSeparateColor'); t.links.new(i.outputs[0],q.inputs[0]); t.links.new(q.outputs['Green'],b.inputs[k])
        else: t.links.new(i.outputs[0],b.inputs[k])
    return m
def out(f,names=None):
    for o in bpy.data.objects: o.select_set(names is None or o.name in names)
    bpy.ops.export_scene.gltf(filepath=O+f,export_format='GLB',use_selection=True,export_image_format='JPEG',export_image_quality=90,export_animations=False,export_yup=True); print(f,round(os.path.getsize(O+f)/1e6,1),'MB',sum(o.select_get() for o in bpy.data.objects))
bpy.ops.wm.open_mainfile(filepath='out/skins.blend'); N=[o.name for o in bpy.data.objects]
for n in N: d=bpy.data.objects[n].data; d.materials.clear(); d.materials.append(texmat(n))
out('CatacombWallsA.glb',N[:6]); out('CatacombWallsB.glb',N[6:])
bpy.ops.wm.open_mainfile(filepath='out/props.blend'); out('CatacombProps.glb')
bpy.ops.wm.open_mainfile(filepath='out/caves.blend')
L=sorted({o.name.split('_')[0] for o in bpy.data.objects})
for o in bpy.data.objects: o.data.name=o.name
out('CaveTunnels.glb')
bpy.ops.wm.read_factory_settings(use_empty=True)
for i,n in enumerate(('CaveEarth','CaveFloor','CaveStone','TombStone','TombFlags')): bpy.ops.mesh.primitive_plane_add(size=4,location=(i*5,0,0)); o=bpy.context.object; o.name=o.data.name=n; o.data.materials.append(texmat(n))
out('CatacombMaterials.glb')
