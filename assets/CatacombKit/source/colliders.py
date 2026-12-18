# Cave wall collision: small convex blocks lying just behind the visible earth, grouped per 24-stud tile
import bpy,bmesh,numpy as np,os
from scipy.spatial import ConvexHull
bpy.ops.wm.open_mainfile(filepath='out/caves.blend'); src={}
for o in bpy.data.objects:
    n,k=o.name.split('_')
    if k.startswith('Earth'):
        m=o.data; src.setdefault(n,[]).append((np.array([v.co[:] for v in m.vertices]),np.array([p.vertices[:] for p in m.polygons])))
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
import json
D=json.load(open('out/caves.json')); G=3.6
def lane(n):
    Q=[]
    for pa in D[n]['points']:
        q=np.array(pa)[:,:3]; q=np.concatenate([q[:-1]+(q[1:]-q[:-1])*t for t in(0,.5)]); Q.append(q)
    q=np.concatenate(Q); o=[]
    for y in np.arange(.45,6.7,.4):
        for a in np.arange(0,6.28,.52): o.append(np.c_[q[:,0]+2.15*np.cos(a),-(q[:,2]+2.15*np.sin(a)),np.full(len(q),y)])
    return np.concatenate(o)
def intrude(h,P): return (P@h.equations[:,:3].T+h.equations[:,3]).max(1)<-.02
for n,L in src.items():
    out={}; cnt=0; worst=0
    T=np.concatenate([V[F] for V,F in L]); N=np.cross(T[:,1]-T[:,0],T[:,2]-T[:,0]); A=np.linalg.norm(N,axis=1); ok=A>1e-6; T,N=T[ok],(N[ok]/A[ok,None]); C=T.mean(1)
    # (normals point into the tunnel)
    ax=np.abs(N).argmax(1); sg=N[np.arange(len(N)),ax]>0; key=np.floor((C+90)/G).astype(int); keys=np.c_[key,ax,sg]; u,inv=np.unique(keys,axis=0,return_inverse=True); inv=inv.ravel()
    LP=lane(n); bad=0; cut=0
    for i in range(len(u)):
        todo=[(T[inv==i],N[inv==i],0)]
        while todo:
            tt,n_,lv=todo.pop(); nn=n_.mean(0); nn/=np.linalg.norm(nn); t=np.unique(tt.reshape(-1,3).round(3),axis=0); dd=np.ptp(t@nn); p=np.r_[t-nn*.05,t-nn*1.1]
            try: h=ConvexHull(p,qhull_options='QJ')
            except Exception: continue
            near=LP[(np.abs(LP-p.mean(0))<4).all(1)]; hit=len(near)>0 and intrude(h,near).any()
            if (hit or dd>1.1) and lv<5 and len(tt)>1:
                ce=tt.mean(1); k=np.ptp(ce,axis=0).argmax(); md=np.median(ce[:,k]); a=ce[:,k]<=md
                if 0<a.sum()<len(a): todo+=[(tt[a],n_[a],lv+1),(tt[~a],n_[~a],lv+1)]; cut+=1; continue
            if hit: bad+=1; continue
            worst=max(worst,dd); c=p[h.vertices].mean(0); tile=tuple(np.clip((c[:2]+45)//23,0,3).astype(int)); out.setdefault(tile,[]).append((p,h)); cnt+=1
    for j,(tile,H) in enumerate(sorted(out.items())):
        for b in range(0,len(H),60):
            v=[];f=[]
            for p,h in H[b:b+60]:
                s=h.simplices.copy(); c=p[h.vertices].mean(0); q=np.cross(p[s[:,1]]-p[s[:,0]],p[s[:,2]]-p[s[:,0]]); flip=((p[s[:,0]]-c)*q).sum(1)<0; s[flip]=s[flip][:,::-1]
                used,iv=np.unique(s,return_inverse=True); f+=(iv.reshape(-1,3)+len(v)).tolist(); v+=p[used].tolist()
            nm=f'{n}_Wall{j}x{b//60}'; m=bpy.data.meshes.new(nm); m.from_pydata(v,[],f); 
            o=bpy.data.objects.new(nm,m); bpy.context.collection.objects.link(o)
            if len(m.polygons)>3000: bm=bmesh.new(); bm.from_mesh(m); bmesh.ops.dissolve_limit(bm,angle_limit=.12,verts=bm.verts,edges=bm.edges); bmesh.ops.triangulate(bm,faces=bm.faces); bm.to_mesh(m)
    print(n,'hulls',cnt,'meshes',sum(o.name.startswith(n+'_') for o in bpy.data.objects),'depth %.2f'%worst,'splits',cut,'dropped',bad)
for o in bpy.data.objects: o.select_set(True)
o=bpy.data.objects['CaveStraightKnot_Wall0x0']; v=np.array([x.co[:] for x in o.data.vertices]); a=(v.min(0)+v.max(0))/2; print('REF',o.name,round(a[0],3),round(a[2],3),round(-a[1],3))
print('max tris',max(len(o.data.polygons) for o in bpy.data.objects),'objects',len(bpy.data.objects))
p='/mnt/user-data/outputs/CaveColliders2.glb'; bpy.ops.export_scene.gltf(filepath=p,export_format='GLB',use_selection=True,export_yup=True,export_normals=False,export_materials='NONE'); print(os.path.getsize(p)/1e6)
