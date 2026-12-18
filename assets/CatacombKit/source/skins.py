import bpy,numpy as np,cv2,math
from skimage.measure import marching_cubes
bpy.ops.wm.read_factory_settings(use_empty=True)
SK={'WallAshlar':(20.5,26,3200),'WallHague':(20.5,26,4200),'WallBones':(20.5,26,6500),'WallCross':(20.5,26,6500),'WallHeart':(20.5,26,6500),'WallNiche':(20.5,26,4800),'WallBroken':(20.5,26,4800),'WallAlcove':(20.5,26,3000),'WallDoor':(41,26,5200),'PassBones':(18.5,10,4200),'PassStone':(18.5,10,2600),'CeilTile':(41,41,4200)}
def skin(name,W,H,tris):
    h=np.load(f'out/{name}.npy'); st=.2 if W<30 else .26; nx,ny=round(W/st),round(H/st); g=cv2.resize(cv2.GaussianBlur(h,(0,0),48*st*.45),(nx+1,ny+1),interpolation=cv2.INTER_AREA)
    xs=np.linspace(0,W,nx+1); ys=np.linspace(H,0,ny+1); X,Y=np.meshgrid(xs,ys); cut=np.zeros_like(X,bool)
    if name=='WallDoor': X=np.where(np.abs(np.abs(X-W/2)-6.05)<st/2,W/2+np.sign(X-W/2)*6.05,X); Y=np.where(np.abs(Y-14)<st/2,14,Y); cut=(np.abs(X-W/2)<6.04)&(Y<13.99)
    if name=='WallAlcove': u=np.abs(X-W/2); cut=np.where(Y>6.2,np.hypot(u,(Y-6.2)*1.2)<6.3,u<6.3)
    v=np.stack([X-W/2,-g*1.0,Y],-1).reshape(-1,3); f=[]; id=lambda i,j:i*(nx+1)+j
    for i in range(ny):
        for j in range(nx):
            if not(cut[i,j] or cut[i+1,j] or cut[i,j+1] or cut[i+1,j+1]): a,b,c,d=id(i,j),id(i+1,j),id(i+1,j+1),id(i,j+1); f+=[(a,b,c),(a,c,d)] if (i+j)%2 else [(a,b,d),(b,c,d)]
    m=bpy.data.meshes.new(name); m.from_pydata(v.tolist(),[],f); o=bpy.data.objects.new(name,m); bpy.context.collection.objects.link(o); bpy.context.view_layer.objects.active=o
    d=o.modifiers.new('d','DECIMATE'); d.ratio=min(1,tris/len(f)); bpy.ops.object.modifier_apply(modifier='d')
    if name=='WallDoor':                                             # the stone turns into the doorway
        import bmesh; bm=bmesh.new(); bm.from_mesh(m); e=[e for e in bm.edges if e.is_boundary and all(abs(v.co.x)<6.3 and v.co.z<14.3 for v in e.verts) and not all(v.co.z<.1 for v in e.verts)]
        r=bmesh.ops.extrude_edge_only(bm,edges=e); [setattr(v.co,'y',2.1) for v in r['geom'] if isinstance(v,bmesh.types.BMVert)]; bm.to_mesh(m)
    uv=m.uv_layers.new(name='UVMap'); co=np.array([m.vertices[l.vertex_index].co[:] for l in m.loops]); s=np.where(co[:,1]>.5,.5,0) if name=='WallDoor' else 0
    uv.data.foreach_set('uv',np.stack([(co[:,0]+np.sign(co[:,0])*s*2)/W+.5,(co[:,2]+(s*2 if name=='WallDoor' else 0)*(co[:,2]>13.8))/H],-1).ravel())
    m.shade_smooth(); print(name,len(m.polygons)); return o
for n,a in SK.items(): skin(n,*a)
bpy.ops.wm.save_as_mainfile(filepath='/home/claude/kit/out/skins.blend')
