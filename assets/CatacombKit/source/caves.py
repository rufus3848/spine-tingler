# Dirt tunnels as signed distance fields (Roblox axes, studs, floor centre = 0): Blender decimates, splits and exports.
import numpy as np, json, sys, bpy
from skimage.measure import marching_cubes
from scipy.ndimage import map_coordinates, gaussian_filter
ST=.45
def noise3(P,f,seed,o=3,g=.5):
    r=np.random.default_rng(seed); out=0; a=1
    for i in range(o):
        G=r.random((32,32,32),dtype=np.float32)-.5; q=(P*f*2**i+r.uniform(0,32,3)[:,None])
        out=out+a*map_coordinates(G,q%32,order=1,mode='grid-wrap',prefilter=False); a*=g
    return out
def smin(a,b,k): h=np.clip(.5+.5*(b-a)/k,0,1); return b+(a-b)*h-k*h*(1-h)
def path(end,seed):                                                 # mouth on the cell edge -> middle, wandering
    r=np.random.default_rng(seed); d=np.array(end,float); perp=np.array([d[2],0,-d[0]]); w=r.uniform(3.5,6.5)*r.choice([-1,1]); p1,p2,p3=r.uniform(0,6,3); out=[]
    for k in range(31):
        a=k/30; b=np.sin(np.pi*np.clip((a-.06)/.94,0,1)); off=b*w+b*np.sin(a*9+p1)*1.1
        rx=4.5+min(a*6,1)*(-.55+.75*np.sin(a*11+p2)); ry=4.1+min(a*6,1)*(-.15+.55*np.sin(a*8+p3)); out.append((d*45*(1-a)+perp*off,rx,max(ry,3.75)))
    return out
KINDS={'Knot':(7.2,4.6),'Hollow':(10.8,6.9),'Collapsed':(10.4,6.1),'Mud':(11,5.2),'Buried':(11.6,5.6),'Station':(10,7)}
def build(shape,kind,seed):
    r=np.random.default_rng(seed); ends=[(0,0,1),(0,0,-1) if shape=='Straight' else (1,0,0)]; pts=[path(e,seed+i*7) for i,e in enumerate(ends)]; R,Ry=KINDS[kind]
    xs=np.arange(-45,45+1e-6,90/200); ys=np.arange(-2.2,19,ST); X,Y,Z=np.meshgrid(xs,ys,xs,indexing='ij'); P=np.stack([X,Y,Z]).reshape(3,-1).astype(np.float32)
    edge=np.clip((45-np.maximum(np.abs(P[0]),np.abs(P[2])))/5,0,1); D=np.full(P.shape[1],50,np.float32); holes=[]
    def blob(c,rx,ry,k,rz=None):
        nonlocal D; rz=rz or rx; c=np.array(c,float); m=(np.abs(P[0]-c[0])<rx+5)&(np.abs(P[2]-c[2])<rz+5); q=(P[:,m]-c[:,None])/np.array([rx,ry,rz])[:,None]
        d=(np.sqrt((q*q).sum(0))-1)*min(rx,ry,rz); D[m]=smin(D[m],d,k); holes.append((*c,rx,ry,rz))
    for pa in pts:
        for p,rx,ry in pa: blob((p[0],ry-1.05,p[2]),rx,ry+.7,.5)
    blob((0,Ry-1.1,0),R,Ry,2.)
    for _ in range(2 if kind=='Knot' else 4):
        a=r.uniform(0,6.28); blob((np.cos(a)*R*.55,Ry*.75-.4,np.sin(a)*R*.55),R*r.uniform(.5,.68),Ry*r.uniform(.6,.85),1.8)
    info={'burrows':[]}
    if kind=='Buried':
        free=[a for a in np.arange(0,6.28,.35) if all(np.cos(a)*e[0]+np.sin(a)*e[2]<.45 for e in ends)]
        for a in (free[1],free[len(free)//2],free[-2])[:3]:
            for k in range(7): blob((np.cos(a)*(R-2+k*2.3),3.3-.6+k*.07,np.sin(a)*(R-2+k*2.3)),3.7-k*.09,3.35-k*.05,.6)
            info['burrows'].append([float(np.cos(a)*(R+9)),0,float(np.sin(a)*(R+9))])
    if kind=='Station':
        s=np.array([1,0,0]) if shape=='Straight' else np.array([0,0,-1]); c=s*10+np.array([0,7.2,0]); h=np.array([8,8.,10]) if s[0] else np.array([10,8.,8])
        q=np.abs(P-c[:,None])-(h-2.5)[:,None]; d=np.sqrt((np.maximum(q,0)**2).sum(0))+np.minimum(q.max(0),0)-2.5; D=smin(D,d.astype(np.float32),1.); info['station']=[float(v) for v in s]
        for i in(-1,0,1):
            t=np.array([0,0,1]) if s[0] else np.array([1,0,0]); cc=s*10+t*i*5; holes.append((cc[0],7.2,cc[2],9,9.5,9))
    # sculpt: lumps, layered beds the soil has slumped off, gouges and cracks; all fade out at the mouths so cells meet
    wall=np.clip((P[1]-.6)/2,0,1); n=noise3(P,.16,seed+50,4,.55)*2.3+np.abs(noise3(P,.34,seed+51,3))*-1.5+.35
    lay=np.sin(P[1]*2.3+noise3(P,.09,seed+52,2)*9); n+=np.sign(lay)*np.abs(lay)**.5*.26*(noise3(P,.12,seed+53,2)>-.15)
    n+=np.clip(.05-np.abs(noise3(P,.11,seed+54,3)),0,.05)*-14; D+=n*(.25+.75*wall)*edge*.8
    if kind=='Hollow': D+=np.clip(noise3(P,.22,seed+55,2)-.12,0,1)*np.clip((P[1]-6)/3,0,1)*11*(np.hypot(P[0],P[2])<R+2)   # lobes of earth sagging from the roof
    rad=np.hypot(P[0],P[2]); fl=noise3(np.stack([P[0],P[1]*0,P[2]]),.2,seed+56,3)*.75*edge
    if kind=='Collapsed':
        a=[a for a in np.arange(0,6.28,.2) if all(np.cos(a)*e[0]+np.sin(a)*e[2]<.2 for e in ends)]; a=a[len(a)//2]; c=np.array([np.cos(a),np.sin(a)])*7.6; hd=np.hypot(P[0]-c[0],P[2]-c[1]); fl+=np.clip(1-hd/7.2,0,1)**1.2*(6+noise3(P,.4,seed+57,2)*3); info['heap']=[float(c[0]),0,float(c[1])]
    if kind=='Mud': fl-=np.clip(1-(rad/10)**2,0,1)*.55
    if kind=='Station': fl*=np.where(rad<19,.15,1)
    lane=np.full(P.shape[1],50,np.float32)                          # never pinched: a clear way along every route
    for pa in pts:
        for p,rx,ry in pa:
            m=(np.abs(P[0]-p[0])<5)&(np.abs(P[2]-p[2])<5); q=(P[:,m]-np.array([p[0],2.9,p[2]])[:,None])/np.array([3.55,5.0,3.55])[:,None]; lane[m]=np.minimum(lane[m],(np.sqrt((q*q).sum(0))-1)*3.55)
    D=smin(D,lane,.25); near=np.clip(lane/3,0,1); fl=np.where(fl>0,fl*near,fl*.6)
    D=np.maximum(D,fl-P[1]); F=D.reshape(X.shape); F=gaussian_filter(F,.45)
    F[0]=F[0]; v,f,_,_=marching_cubes(F,0.,spacing=(xs[1]-xs[0],ST,xs[1]-xs[0])); v+=np.array([-45,ys[0],-45])
    # only the surface the player can reach
    import scipy.sparse as sp; from scipy.sparse.csgraph import connected_components as cc
    A=sp.coo_matrix((np.ones(len(f)*2),(np.r_[f[:,0],f[:,1]],np.r_[f[:,1],f[:,2]])),(len(v),)*2); _,l=cc(A,False); k=np.bincount(l).argmax(); f=f[l[f[:,0]]==k]
    def clear(p):                                                   # headroom and width at a path point, straight from the field
        g=lambda q:map_coordinates(F,[[(q[0]+45)/(xs[1]-xs[0])],[(q[1]-ys[0])/ST],[(q[2]+45)/(xs[1]-xs[0])]],order=1,mode='nearest')[0]
        return g
    chk=[]
    for pa,e in zip(pts,ends):
        pr=np.array([e[2],0,-e[0]],float)
        for p,rx,ry in pa:
            g=clear(p); b=p+np.array([0,2.5,0]); up=next((t for t in np.arange(0,20,.1) if g(b+[0,t,0])>0),20); dn=next((t for t in np.arange(0,4,.1) if g(b-[0,t,0])>0),4); L=next((t for t in np.arange(0,30,.1) if g(b+pr*t)>0),30); Q=next((t for t in np.arange(0,30,.1) if g(b-pr*t)>0),30); chk.append((up+dn,L+Q))
    info.update(points=[[[round(float(c),2) for c in (*p,rx,ry)] for p,rx,ry in pa] for pa in pts],holes=[[round(float(c),2) for c in h] for h in holes],R=R,Ry=Ry,H=min(c[0] for c in chk),W=min(c[1] for c in chk))
    return v,f,info
def mesh(name,v,f):
    m=bpy.data.meshes.new(name); m.from_pydata([(a,-c,b) for a,b,c in v.tolist()],[],f.tolist()); m.validate(); o=bpy.data.objects.new(name,m); bpy.context.collection.objects.link(o); return o
def run(only=None):
    bpy.ops.wm.read_factory_settings(use_empty=True); data={}; i=0
    for shape in('Straight','Corner'):
        for kind in KINDS:
            i+=1; name=f'Cave{shape}{kind}'
            if only and name not in only: continue
            for tr in range(2):
                v,f,info=build(shape,kind,1000+i*37+tr*501)
                if info['H']>=7.2 and info['W']>=6: break
            o=mesh(name,v,f); bpy.context.view_layer.objects.active=o; n0=len(o.data.polygons)
            md=o.modifiers.new('d','DECIMATE'); md.ratio=min(1,15000/n0); bpy.ops.object.modifier_apply(modifier='d')
            me=o.data; V=np.array([x.co[:] for x in me.vertices]); Fc=np.array([p.vertices[:] for p in me.polygons]); Nn=np.array([p.normal[:] for p in me.polygons]); C=V[Fc].mean(1)
            # open side must face into the tunnel
            ray=np.mean(Nn[np.abs(C[:,2])<.6][:,2]); flip=ray<0
            floor=(np.abs(Nn[:,2])>.75)&(C[:,2]<1.6); tile=(np.clip((C[:,0]+45)//30,0,2)*3+np.clip((C[:,1]+45)//30,0,2)).astype(int)
            bpy.data.objects.remove(o)
            for t in range(9):
                for fl in(0,1):
                    s=Fc[(tile==t)&(floor==bool(fl))]
                    if len(s)<4: continue
                    if flip: s=s[:,::-1]
                    u,inv=np.unique(s,return_inverse=True); m=bpy.data.meshes.new(f'{name}_{"Floor" if fl else "Earth"}{t}'); m.from_pydata(V[u].tolist(),[],inv.reshape(-1,3).tolist()); m.shade_smooth(); ob=bpy.data.objects.new(m.name,m); bpy.context.collection.objects.link(ob)
            data[name]=info; print(name,n0,'->',len(Fc),'headroom %.1f width %.1f flip %s'%(info['H'],info['W'],flip),flush=True)
    return data
if __name__=='__main__':
    d=run(sys.argv[1:] or None); json.dump(d,open('out/caves.json','w')); bpy.ops.wm.save_as_mainfile(filepath='/home/claude/kit/out/caves.blend')
