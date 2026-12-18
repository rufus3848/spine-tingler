# Sculpt -> clean low poly -> own UVs -> colour / bump / roughness baked straight from the sculpt. Studs, y up, front -z.
import numpy as np, bpy, math, cv2, os, sys, json, time
from skimage.measure import marching_cubes
from scipy.ndimage import distance_transform_edt
from caves import noise3 as _n3, smin
OUT='/home/claude/kit/p2/'; os.makedirs(OUT,exist_ok=True)
from scipy.ndimage import map_coordinates
_G={}
def noise3(P,f,s,o=3,g=.5):                                          # value noise, smooth between lattice points, octaves turned so no grid shows
    P=np.asarray(P,np.float32); out=0; a=1.
    if s not in _G: r=np.random.default_rng(s); _G[s]=[(r.random((32,32,32),dtype=np.float32)-.5,r.uniform(0,32,3).astype(np.float32)[:,None],np.linalg.qr(r.normal(size=(3,3)))[0].astype(np.float32)) for _ in range(5)]
    for i in range(o): G,off,M=_G[s][i]; q=(M@P)*(f*2**i)+off; k=np.floor(q); t=q-k; out=out+a*map_coordinates(G,(k+t*t*t*(t*(t*6-15)+10))%32,order=1,mode='grid-wrap',prefilter=False); a*=g
    return out*1.25
v3=lambda c:np.array(c,np.float32)[:,None]
sm1=lambda x,w:np.clip(1-np.abs(x)/w,0,1)
def sm(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def rot(P,a,ax=1):
    c,s=np.cos(a),np.sin(a); Q=P.copy(); i,j=[(1,2),(2,0),(0,1)][ax]; Q[i]=c*P[i]+s*P[j]; Q[j]=-s*P[i]+c*P[j]; return Q
def T(P,c=(0,0,0),yaw=0,pitch=0,roll=0):
    Q=P-v3(c)
    if yaw: Q=rot(Q,yaw,1)
    if pitch: Q=rot(Q,pitch,0)
    if roll: Q=rot(Q,roll,2)
    return Q
def box(P,c,h,r=.06): q=np.abs(P-v3(c))-v3(h)+r; return np.sqrt((np.maximum(q,0)**2).sum(0))+np.minimum(q.max(0),0)-r
def cyl(P,c,R,h,r=.05): q=np.stack([np.hypot(P[0]-c[0],P[2]-c[2])-R+r,np.abs(P[1]-c[1])-h+r]); return np.hypot(*np.maximum(q,0))+np.minimum(q.max(0),0)-r
def cap(P,a,b,ra,rb=None):
    rb=ra if rb is None else rb; a,b=np.array(a,np.float32),np.array(b,np.float32); d=b-a; t=np.clip(((P-a[:,None])*d[:,None]).sum(0)/(d@d),0,1); return np.sqrt(((P-a[:,None]-d[:,None]*t)**2).sum(0))-(ra+(rb-ra)*t)
def ell(P,c,r): q=(P-v3(c))/v3(r); k=np.sqrt((q*q).sum(0)); return (k-1)*min(r)*(k>1)+(k-1)*min(r)*(k<=1)
def tor(P,c,R,r,ax=1): Q=P-v3(c); i,j=[(1,2),(0,2),(0,1)][ax]; return np.hypot(np.hypot(Q[i],Q[j])-R,Q[ax])-r
mn=lambda *a:np.minimum.reduce(a)
def near(P,c,R,fn,far=9.):                                           # evaluate fn only round c
    Q=P-v3(c); m=(Q*Q).sum(0)<R*R; D=np.full(P.shape[1],far,np.float32)
    if m.any(): D[m]=fn(Q[:,m])
    return D
def many(P,items,far=9.):                                            # union of (centre, radius, fn)
    D=np.full(P.shape[1],far,np.float32)
    for c,R,fn in items:
        Q=P-v3(c); m=(Q*Q).sum(0)<R*R
        if m.any(): D[m]=np.minimum(D[m],fn(Q[:,m]))
    return D
# ---- what things are made of: fine relief and colour, worked out at every texel
rgb=lambda *c:np.array(c,np.float32)[:,None]/255
def mixc(a,b,t): return a+(b-a)*np.clip(t,0,1)
def grain(P,ax,s): k=np.array([7.,7.,7.],np.float32); k[ax]=.55; q=P*k[:,None]; return _n3(q,1.,s,3).astype(np.float32)
def relief(m,P,ax):
    if m in('stone','rock','dark'): n=noise3(P,1.3,11,3); return n*.07+noise3(P,6.,12,3,.6)*.045-sm(.2,.34,noise3(P,3.3,13,2))*.05-sm1(noise3(P,.55,14,3),.012)*.05
    if m=='bone': return noise3(P,5.,21,3)*.018-sm(.22,.36,noise3(P,11.,22,2))*.012-sm1(noise3(P,2.2,23,2),.012)*.012
    if m=='wood': g=grain(P,ax,31); return g*.035-sm(.14,.26,grain(P,ax,32))*.045+noise3(P,2.,33,2)*.02
    if m=='root': g=grain(P,ax,35); return g*.09+noise3(P,2.,36,2)*.05
    if m in('iron','gold'): return noise3(P,4.,41,3)*.014-sm(.15,.3,noise3(P,9.,42,2))*.012
    if m=='wax': return noise3(P,2.5,51,2)*.015
    if m in('earth','coal'): return noise3(P,1.6,61,4,.6)*.16-sm(.1,.3,noise3(P,5,62,2))*.03
    if m=='cloth': return noise3(P,3.,71,3)*.03
    return 0
def colour(m,P,ax,cav,edge):
    a=noise3(P,.45,1,3); b=noise3(P,2.2,2,3); c=noise3(P,9.,3,2); dirt=1-cav
    if m in('stone','rock','dark'):
        col=rgb(146,134,112)*(1+a*.45+b*.3+c*.22); col=mixc(col,rgb(122,94,62),sm(.05,.45,noise3(P,.5,4,3))*.35); col=mixc(col,rgb(196,184,158),edge*.55+sm(.16,.3,b)*.12); col=mixc(col,rgb(40,33,26),dirt*1.15+sm(.12,.5,noise3(P,.5,5,4))*.28)
        if m=='dark': col=col*.62
        if m=='rock': col=mixc(col*.8,rgb(92,74,54),.4)
        return col,.9+b*.12
    if m=='bone': col=rgb(182,160,118)*(1+a*.3+b*.28+c*.14); col=mixc(col,rgb(112,78,42),sm(.02,.3,b)*.5+sm(.05,.3,a)*.35); col=mixc(col,rgb(212,196,158),edge*.5); return mixc(col,rgb(38,25,14),dirt*1.35),.78+b*.15
    if m=='tooth': return mixc(rgb(188,170,124)*(1+b*.3),rgb(52,34,18),dirt*1.1),.6
    if m in('wood','root'):
        g=grain(P,ax,34); col=rgb(92,64,40)*(1+g*.95+a*.4); col=mixc(col,rgb(128,112,90),sm(.0,.3,a+b*.5)*.45+edge*.45); col=mixc(col,rgb(26,17,11),dirt*1.2+sm(.12,.28,g)*.45); return (col*.72 if m=='root' else col),.88+b*.1
    if m=='iron': r=sm(-.06,.22,b+a*.6); col=mixc(rgb(50,47,45)*(1+c*.4),rgb(112,60,30)*(1+c*.8),r*.85); return mixc(mixc(col,rgb(112,106,98),edge*.35*(1-r)),rgb(16,12,10),dirt*1.1),.55+r*.35
    if m=='gold': return mixc(mixc(rgb(176,126,42)*(1+b*.5),rgb(232,190,96),edge*.7),rgb(44,26,10),dirt*1.2+sm(.1,.3,a)*.3),.36+b*.2
    if m=='wax': return mixc(mixc(rgb(198,176,130)*(1+b*.14),rgb(150,112,62),dirt*.9+sm(.1,.35,a)*.35),rgb(216,202,164),edge*.4),.52+b*.1
    if m=='char': return rgb(22,17,13)*(1+c*.5),.95+0*a
    if m=='coal': return mixc(rgb(30,26,24)*(1+c*.8),rgb(168,62,16),sm(.06,.26,b)*.8),.95+0*a
    if m=='earth': col=rgb(84,64,44)*(1+a*.5+b*.45+c*.35); return mixc(col,rgb(30,21,14),dirt*1.1),.97+0*a
    if m=='paper': return mixc(rgb(176,156,114)*(1+b*.25),rgb(86,58,32),sm(.05,.3,a)*.6+dirt*.6),.9+0*a
    if m=='cloth': return mixc(rgb(96,78,56)*(1+b*.4),rgb(30,22,16),dirt),.95+0*a
    raise KeyError(m)
NX=np.array([[1,-1,-1],[-1,-1,1],[-1,1,-1],[1,1,1]],np.float32)
def make(name,lo,hi,parts,tris,tex=1024,flip=False,st=None,eps=None,geo=None):
    if len(sys.argv)>1 and name not in sys.argv[1:] and 'all' not in sys.argv[1:]: return
    if len(sys.argv)>1 and sys.argv[1]=='all' and len(sys.argv)>2:
        k,n=map(int,sys.argv[2].split('/')); make.i=getattr(make,'i',-1)+1
        if make.i%n!=k: return
    t0=time.time(); lo,hi=np.array(lo,float)-.05,np.array(hi,float)+.05; parts=[(p+(1,))[:3] if len(p)<3 else p for p in parts]
    def field(P): return np.stack([fn(P) for _,fn,_ in parts])
    st=st or max(((hi-lo).prod()/1.5e6)**(1/3),.012); n=np.ceil((hi-lo)/st).astype(int)+1; ax=[lo[i]+np.arange(n[i])*st for i in range(3)]
    G=np.stack(np.meshgrid(*ax,indexing='ij')).reshape(3,-1).astype(np.float32); shell=geo or (lambda P:field(P).min(0)); D=np.concatenate([shell(G[:,i:i+400000]) for i in range(0,G.shape[1],400000)]).reshape(n); D=np.pad(D,1,constant_values=1.)
    v,f,_,_=marching_cubes(D.astype(np.float32),0.,spacing=(st,)*3); v=v+lo-st
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m=bpy.data.meshes.new(name); m.from_pydata([(a,-c,b) for a,b,c in v.tolist()],[],f.tolist()); o=bpy.data.objects.new(name,m); bpy.context.collection.objects.link(o); bpy.context.view_layer.objects.active=o; o.select_set(True)
    d=o.modifiers.new('d','DECIMATE'); d.ratio=min(1,tris/len(f)); bpy.ops.object.modifier_apply(modifier='d')
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.dissolve_degenerate(threshold=st*.12); bpy.ops.mesh.delete_loose(); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.quads_convert_to_tris(); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.smart_project(angle_limit=math.radians(58),island_margin=.004,correct_aspect=True); bpy.ops.object.mode_set(mode='OBJECT')
    m=o.data; m.shade_smooth(); m.set_sharp_from_angle(angle=math.radians(48)); m.calc_loop_triangles()
    V=np.empty(len(m.vertices)*3,np.float32); m.vertices.foreach_get('co',V); V=V.reshape(-1,3)[:,[0,2,1]]*np.array([1,1,-1],np.float32)
    nrm=np.empty(len(m.polygons)*3,np.float32); m.polygons.foreach_get('normal',nrm); nrm=nrm.reshape(-1,3)[:,[0,2,1]]*np.array([1,1,-1],np.float32); cen=np.empty(len(m.polygons)*3,np.float32); m.polygons.foreach_get('center',cen); cen=(cen.reshape(-1,3)[:,[0,2,1]]*np.array([1,1,-1],np.float32)+nrm*st*1.5).T; out_=((geo or (lambda P:field(P).min(0)))(cen.astype(np.float32))>0).mean(); assert out_>.55,(name,'inside out',out_)
    nt=len(m.loop_triangles); L=np.empty(nt*3,np.int32); m.loop_triangles.foreach_get('loops',L); L=L.reshape(-1,3); VI=np.empty(nt*3,np.int32); m.loop_triangles.foreach_get('vertices',VI); VI=VI.reshape(-1,3)
    U=np.empty(len(m.loops)*2,np.float32); m.uv_layers.active.data.foreach_get('uv',U); U=U.reshape(-1,2); CN=np.empty(len(m.loops)*3,np.float32); m.corner_normals.foreach_get('vector',CN); CN=CN.reshape(-1,3)[:,[0,2,1]]*np.array([1,1,-1],np.float32)
    N=tex; idx=np.full((N,N),-1,np.int32); B=np.zeros((N,N,2),np.float32); uvp=U[L]*N-.5
    for t in range(nt):
        a,b,c=uvp[t]; x0,y0=np.floor(np.minimum.reduce([a,b,c])-.7).astype(int); x1,y1=np.ceil(np.maximum.reduce([a,b,c])+.7).astype(int); x0,y0=max(x0,0),max(y0,0); x1,y1=min(x1,N-1),min(y1,N-1)
        den=(b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1])
        if abs(den)<1e-9 or x1<x0 or y1<y0: continue
        X,Y=np.meshgrid(np.arange(x0,x1+1),np.arange(y0,y1+1)); u=((X-a[0])*(c[1]-a[1])-(c[0]-a[0])*(Y-a[1]))/den; w=((b[0]-a[0])*(Y-a[1])-(X-a[0])*(b[1]-a[1]))/den; e=.02; k=(u>=-e)&(w>=-e)&(u+w<=1+e)
        idx[Y[k],X[k]]=t; B[Y[k],X[k],0]=u[k]; B[Y[k],X[k],1]=w[k]
    ys,xs=np.nonzero(idx>=0); t=idx[ys,xs]; u,w=B[ys,xs].T; W=np.stack([1-u-w,u,w])[...,None]
    P=(V[VI[t]].transpose(1,0,2)*W).sum(0).T.astype(np.float32); Ns=(CN[L[t]].transpose(1,0,2)*W).sum(0); Ns/=np.linalg.norm(Ns,axis=1,keepdims=True)+1e-9
    e1=V[VI[:,1]]-V[VI[:,0]]; e2=V[VI[:,2]]-V[VI[:,0]]; d1=U[L[:,1]]-U[L[:,0]]; d2=U[L[:,2]]-U[L[:,0]]; det=d1[:,0]*d2[:,1]-d2[:,0]*d1[:,1]; det=np.where(np.abs(det)<1e-12,1e-12,det)[:,None]; Tt=(e1*d2[:,1:]-e2*d1[:,1:])/det; Bt=(e2*d1[:,:1]-e1*d2[:,:1])/det
    texel=math.sqrt(np.linalg.norm(np.cross(e1,e2),axis=1).sum()/2/max(len(ys),1)); h=eps or max(texel*.9,.004); C=np.zeros((N,N,3),np.float32); NM=np.zeros((N,N,3),np.float32); RM=np.zeros((N,N),np.float32)
    for i in range(0,len(ys),250000):
        s=slice(i,i+250000); p=P[:,s]; ns=Ns[s].T
        def grad(q,g): r=sum(NX[k][:,None]*g(q+NX[k][:,None]*h) for k in range(4)); return r/(np.linalg.norm(r,axis=0)+1e-9)
        f0=lambda q:field(q).min(0)
        if geo:                                                      # flat shell, deep relief: walk in from just outside it to the first surface met
            t_=np.full(p.shape[1],.42,np.float32); go=np.ones(p.shape[1],bool)
            for k_ in range(36):
                w_=-.22+k_*.018; i_=np.nonzero(go)[0]; hit=f0(p[:,i_]-ns[:,i_]*w_)<.004; t_[i_[hit]]=w_; go[i_[hit]]=False
            p=p-ns*t_
        for _ in range(2): p=p-np.clip(f0(p),-st*3,st*3)*ns
        F=field(p); ids=F.argmin(0); mats=[(k,)+parts[k] for k in np.unique(ids)]
        def full(q):
            r=field(q).min(0)
            for k,mt,_,a in mats: M=ids==k; r[M]-=relief(mt,q[:,M],a)
            return r
        nr=grad(p,full); bad=(nr*ns).sum(0)<.05; nr[:,bad]=ns[:,bad]
        nb=grad(p,f0); S=(hi-lo).max(); hs=[min(.1,S*.05),min(.45,S*.12)]
        cav=np.ones(p.shape[1],np.float32)
        for hh,ww in zip(hs,(.55,.5)): cav*=1-np.clip(1-f0(p+nb*hh)/hh,0,1)*ww
        edge=np.clip(1+f0(p-nb*hs[0]*.6)/(hs[0]*.6),0,1)**1.5
        fine=np.zeros(p.shape[1],np.float32); col=np.zeros((3,p.shape[1]),np.float32); ro=np.zeros(p.shape[1],np.float32)
        for k,mt,_,a in mats:
            M=ids==k; rl=relief(mt,p[:,M],a); c_,r_=colour(mt,p[:,M],a,np.clip(cav[M]+np.clip(rl*(2.5 if mt=='bone' else 6),-.35,0),0,1),edge[M]*np.clip(.6+noise3(p[:,M],3.,9,2)*2.2,0,1)); col[:,M]=c_*np.clip(.62+.38*cav[M]+np.clip(rl*2.5,-.3,.12),.2,1.2); ro[M]=r_
        tt=Tt[t[s]].T; tt=tt-ns*(ns*tt).sum(0); tt/=np.linalg.norm(tt,axis=0)+1e-9; bb=np.cross(ns.T,tt.T).T; bb*=np.sign((bb*Bt[t[s]].T).sum(0)+1e-12)
        C[ys[s],xs[s]]=col.T; RM[ys[s],xs[s]]=ro; NM[ys[s],xs[s]]=np.stack([(nr*tt).sum(0),(nr*bb).sum(0),(nr*ns).sum(0)],-1)
    I=distance_transform_edt(idx<0,return_distances=False,return_indices=True); C,NM,RM=C[I[0],I[1]],NM[I[0],I[1]],RM[I[0],I[1]]
    cv2.imwrite(f'{OUT}{name}_c.png',(np.clip(C[::-1,:,::-1],0,1)*255).astype(np.uint8)); cv2.imwrite(f'{OUT}{name}_n.png',(np.clip(NM[::-1,:,::-1]*.5+.5,0,1)*255).astype(np.uint8)); cv2.imwrite(f'{OUT}{name}_r.png',cv2.resize((np.clip(RM[::-1],.2,1)*255).astype(np.uint8),(N//2,N//2),interpolation=cv2.INTER_AREA))
    mnv,mxv=V.min(0),V.max(0); json.dump({'lo':mnv.tolist(),'hi':mxv.tolist(),'flip':flip,'tris':nt},open(f'{OUT}{name}.json','w'))
    if flip:
        for q in m.vertices: q.co.x*=-1; q.co.y*=-1
    bpy.ops.wm.save_as_mainfile(filepath=f'{OUT}{name}.blend'); print(name,nt,'tris',[round(float(x),2) for x in mxv-mnv],round(texel,3),'stud/px',round(time.time()-t0),'s',flush=True)
