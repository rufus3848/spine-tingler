import bpy,json,glob,os,numpy as np
P='/home/claude/kit/p2/'; O='/mnt/user-data/outputs/'
KIT='Alcove CeilRib PassArch PillarDry PillarDressed PillarBroken Statue Altar WellHead WellFrame PoolRim RubbleA RubbleB Drift Mound GoldHeap MoundTiers GreatRoot Boulder1 Boulder2 Boulder3 Chest Cage Pew CaveTimber Sconce'.split()
names=sorted(os.path.basename(f)[:-5] for f in glob.glob(P+'*.json')); names=[n for n in names if n!='Plank']; info={}
groups=[[n for n in names if n not in KIT],KIT[:7],KIT[7:14],KIT[14:]]
for gi,g in enumerate(groups):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for n in g:
        with bpy.data.libraries.load(P+n+'.blend') as (a,b): b.objects=[n]
        o=b.objects[0]; bpy.context.collection.objects.link(o); j=json.load(open(P+n+'.json')); m=o.data; m.name=n
        if n in KIT and j['flip']:
            for v in m.vertices: v.co.x*=-1; v.co.y*=-1
        info[n]=dict(c=[round((a+b)/2,4) for a,b in zip(j['lo'],j['hi'])],kit=n in KIT,tris=j['tris'])
        mt=bpy.data.materials.new(n); mt.use_nodes=True; t=mt.node_tree; bs=t.nodes['Principled BSDF']; L=t.links.new
        for s,cs in(('c','sRGB'),('n','Non-Color'),('r','Non-Color')):
            i=t.nodes.new('ShaderNodeTexImage'); i.image=bpy.data.images.load(P+f'{n}_{s}.png')
            if i.image.size[0]>1024: i.image.scale(1024,1024)
            i.image.colorspace_settings.name=cs
            if s=='c': L(i.outputs[0],bs.inputs['Base Color'])
            elif s=='n': q=t.nodes.new('ShaderNodeNormalMap'); L(i.outputs[0],q.inputs['Color']); L(q.outputs[0],bs.inputs['Normal'])
            else: q=t.nodes.new('ShaderNodeSeparateColor'); L(i.outputs[0],q.inputs[0]); L(q.outputs['Green'],bs.inputs['Roughness'])
        m.materials.clear(); m.materials.append(mt)
    f=O+f'CatacombSet{gi+1}.glb'; bpy.ops.object.select_all(action='SELECT'); bpy.ops.export_scene.gltf(filepath=f,export_format='GLB',export_image_format='JPEG',export_image_quality=92,export_animations=False,export_yup=True); print('FILE',f,round(os.path.getsize(f)/1e6,1),'MB',len(g))
print('LUA {'+','.join(f"{n}={{{k['c'][0]},{k['c'][1]},{k['c'][2]},{str(k['kit']).lower()}}}" for n,k in info.items())+'}'); print('tris',sum(k['tris'] for k in info.values()))
