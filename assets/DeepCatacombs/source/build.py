"""Deep Catacombs kit, headless Blender (bpy). 1 unit = 1 stud. Fronts face -Y, Z up. python3 build.py"""
import bpy, bmesh, math, json, os, sys, numpy as np, cv2
from mathutils import Vector, noise as mn, Matrix
import relief as R, sculpt as S
from scipy.ndimage import gaussian_filter
OUT="./out"; T="./tex"; bpy.ops.wm.read_factory_settings(use_empty=True); info={}
def mat(name, damp=False):
    if name in bpy.data.materials: return bpy.data.materials[name]
    m=bpy.data.materials.new(name); m.use_nodes=True; nt=m.node_tree; b=nt.nodes["Principled BSDF"]
    def img(k, cs):
        i=nt.nodes.new("ShaderNodeTexImage"); i.image=bpy.data.images.load(f"{T}/{name}_{k}.png"); i.image.colorspace_settings.name=cs; return i
    nt.links.new(img("color","sRGB").outputs[0], b.inputs["Base Color"]); nt.links.new(img("rough","Non-Color").outputs[0], b.inputs["Roughness"])
    n=nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(img("normal","Non-Color").outputs[0], n.inputs["Color"]); nt.links.new(n.outputs[0], b.inputs["Normal"]); return m
def plain(name, rgb):
    if name in bpy.data.materials: return bpy.data.materials[name]
    m=bpy.data.materials.new(name); m.use_nodes=True; m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value=(*rgb,1); m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value=.9; return m
def finish(name, me, material, target=None, smooth=True):
    ob=bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob); me.materials.append(material)
    if target:
        me.calc_loop_triangles(); t=len(me.loop_triangles)
        if t>target:
            d=ob.modifiers.new("d","DECIMATE"); d.ratio=target/t; bpy.context.view_layer.objects.active=ob; ob.select_set(True); bpy.ops.object.modifier_apply(modifier="d"); ob.select_set(False)
    me=ob.data
    for p in me.polygons: p.use_smooth=smooth
    me.calc_loop_triangles(); c=np.array([v.co for v in me.vertices]); info[name]=dict(tris=len(me.loop_triangles), min=c.min(0).round(4).tolist(), max=c.max(0).round(4).tolist()); return ob
def surface(name, r, tex, nx, ny, target, how="wall", skirt=1.2, cx=True):
    """height field -> mesh. how: wall (front -Y), floor (up), ceil (down)"""
    W,H=r["W"],r["H"]; h=gaussian_filter(r["h"], 1024/nx/3.2); xs=np.linspace(0,W,nx+1); ys=np.linspace(0,H,ny+1)
    def at(x,y): return float(h[min(1023,int((1-y/H)*1023)), min(1023,int(x/W*1023))])
    V=[];F=[];UV=[]
    def P(x,y,z): X=x-W/2; return {"wall":(X,-z,y),"floor":(X,y-H/2,z),"ceil":(X,H/2-y,-z)}[how]
    for j,y in enumerate(ys):
        for i,x in enumerate(xs): V.append(P(x,y,at(x,y))); UV.append((x/W,y/H))
    I=lambda i,j:j*(nx+1)+i
    for j in range(ny):
        for i in range(nx): F.append((I(i,j),I(i+1,j),I(i+1,j+1),I(i,j+1)))
    ring=[(i,0) for i in range(nx)]+[(nx,j) for j in range(ny)]+[(i,ny) for i in range(nx,0,-1)]+[(0,j) for j in range(ny,0,-1)]; b=len(V)
    if skirt:
        for i,j in ring:
            x,y=xs[i],ys[j]; V.append(P(x,y,at(x,y)-skirt)); UV.append((x/W+(.06 if i==0 else -.06 if i==nx else 0),y/H+(.06 if j==0 else -.06 if j==ny else 0)))
        n=len(ring)
        for k in range(n): a,c=I(*ring[k]),I(*ring[(k+1)%n]); F.append((a,b+k,b+(k+1)%n,c))
    me=bpy.data.meshes.new(name); me.from_pydata(V,[],F); uv=me.uv_layers.new(name="UVMap")
    for l in me.loops: uv.data[l.index].uv=UV[l.vertex_index]
    me.update(); return finish(name, me, mat(tex), target)
def tex(name, r, m=None, size=None): R.save(name, m or R.maps(r), size)
G={}
# ---- walls, ceilings, floors, heaps
walls=dict(HagueA=R.hague(1),HagueB=R.hague(2),HagueC=R.hague(3),HagueGap=R.hague(4,hole=True),CutA=R.cut(11),CutB=R.cut(12),BrokenA=R.broken(21),BrokenB=R.broken(22),MasonA=R.masonry(31))
for k,r in walls.items(): tex(k,r); surface("Wall"+k,r,k,44,54,1500)
G["WallsA"]=["Wall"+k for k in list(walls)[:5]]; G["WallsB"]=["Wall"+k for k in list(walls)[5:]]
flats=dict(CeilA=(R.ceiling(41),"ceil",500),CeilB=(R.ceiling(42,rough=True),"ceil",1100),FloorA=(R.floor(51,.55),"floor",700),FloorB=(R.floor(52,.12),"floor",350),FloorC=(R.floor(53,1.15),"floor",1100))
for k,(r,how,t) in flats.items(): tex(k,r); surface(k,r,k,40,40,t,how,.8)
G["Flats"]=list(flats)
for k,r in S.heaps().items():
    tex(k,r); fallen=k=="Collapse"; ob=surface(k,r,k,38 if fallen else 46,64 if fallen else 46,2800 if fallen else 2200,"floor",.6)
    if fallen: # leaned back to the angle rubble lies at, from the floor up to the roof
        c=[]; q=math.radians(43.4)
        for v in ob.data.vertices: y,z=v.co.y+7.7,v.co.z; v.co.y=-4.2+y*math.cos(q)-z*math.sin(q); v.co.z=-.9+y*math.sin(q)+z*math.cos(q); c.append(tuple(v.co))
        ob.data.update(); c=np.array(c); info[k].update(min=c.min(0).round(4).tolist(),max=c.max(0).round(4).tolist())
G["Heaps"]=["Heap","Scatter","Collapse"]
for p in S.FACES:
    r=S.face(p); k="Face"+p["name"]; tex(k,r); g=cv2.resize((r["glow"]*255).clip(0,255).astype(np.uint8),(512,512),interpolation=cv2.INTER_AREA); cv2.imwrite(f"{T}/{k}_glow.png",g); surface(k,r,k,76,90,5200,"wall",1.0)
G["Faces"]=["Face"+p["name"] for p in S.FACES]
for k,(sd,d) in S.PLAQUES.items(): r=S.plaque(sd,d); tex("Plaque"+k,r,None,512); surface("Plaque"+k,r,"Plaque"+k,20,14,320,"wall",.6)
# ---- fossils (sculpted large, exported at pocket size)
FS=.14
for k,(sd,w,hh,fn) in S.FOSSILS.items():
    r=S.slab(sd,w,hh,fn); n="Fossil"+k; tex(n,r,S.fossil_maps(r),512); W,H=r["W"],r["H"]; N=54; hs=gaussian_filter(r["h"],5); ms=r["mask"]; V=[];F=[];UV=[];idx={}
    q=lambda a,x,y: float(a[min(1023,int((1-y/H)*1023)),min(1023,int(x/W*1023))])
    ins=lambda i,j: q(ms,min(W*.999,(i+.5)*W/N),min(H*.999,(j+.5)*H/N))>.42
    def vert(i,j,s):
        if (i,j,s) not in idx:
            x,y=i*W/N,j*H/N; m=q(ms,min(x,W*.999),min(y,H*.999)); z=max(q(hs,min(x,W*.999),min(y,H*.999)),-.7) if s else -.7-1.0*m**.6-.25*mn.noise(Vector((x*.7,y*.7,sd))); idx[i,j,s]=len(V); V.append(((x-W/2)*FS,(y-H/2)*FS,z*FS)); UV.append((x/W,y/H) if s else (.47+x/W*.10,.14+y/H*.06))
        return idx[i,j,s]
    for i in range(N):
        for j in range(N):
            if not ins(i,j): continue
            F.append([vert(i,j,1),vert(i+1,j,1),vert(i+1,j+1,1),vert(i,j+1,1)]); F.append([vert(i,j,0),vert(i,j+1,0),vert(i+1,j+1,0),vert(i+1,j,0)])
            for di,dj,a,b in ((-1,0,(i,j+1),(i,j)),(1,0,(i+1,j),(i+1,j+1)),(0,-1,(i,j),(i+1,j)),(0,1,(i+1,j+1),(i,j+1))):
                if not(0<=i+di<N and 0<=j+dj<N and ins(i+di,j+dj)): F.append([vert(*a,1),vert(*a,0),vert(*b,0),vert(*b,1)])
    me=bpy.data.meshes.new(n); me.from_pydata(V,[],F); uv=me.uv_layers.new(name="UVMap")
    for l in me.loops: uv.data[l.index].uv=UV[l.vertex_index]
    me.update(); finish(n,me,mat(n),2400)
r=S.campanile(); n="FossilCampanile"; tex(n,r,S.fossil_maps(r),512); hs=gaussian_filter(r["h"],4); nu,nv=36,120; V=[];F=[];UV=[]
for j in range(nv+1):
    t=j/nv; rad=.10+2.5*t**.95
    for i in range(nu+1):
        a=2*math.pi*i/nu; d=float(hs[min(1023,int(t*1023)),min(1023,int((i%nu)/nu*1023))]); q=(rad+d)*(1-.10*max(0,math.cos(a))); V.append((math.sin(a)*q*FS*.72,-math.cos(a)*q*FS*.72,(12-24*t)*FS*.62)); UV.append((i/nu,1-t))
for j in range(nv):
    for i in range(nu): a=j*(nu+1)+i; F.append((a,a+nu+1,a+nu+2,a+1))
for e,s in ((0,1),(nv,-1)):
    c=len(V); V.append((0,0,(12-24*e/nv)*FS*.62+(.02 if s>0 else .10))); UV.append((.5,.5))
    for i in range(nu): a=e*(nu+1)+i; F.append((a,a+1,c) if s>0 else (a+1,a,c))
me=bpy.data.meshes.new(n); me.from_pydata(V,[],F); uv=me.uv_layers.new(name="UVMap")
for l in me.loops: uv.data[l.index].uv=UV[l.vertex_index]
me.update(); finish(n,me,mat(n),3600)
G["Small"]=["Plaque"+k for k in S.PLAQUES]+["Fossil"+k for k in S.FOSSILS]+["FossilCampanile"]
# ---- things built of whole stones (triplanar stone in Studio, so no maps)
rng=np.random.default_rng(5); STONE=plain("Stone",(.45,.35,.24)); WOOD=plain("Wood",(.2,.13,.08)); IRON=plain("Iron",(.12,.08,.06))
def add_stone(bm, size, M, rough=.06, cuts=3):
    """a dressed or split block: bevelled box pushed about by noise, corners knocked off"""
    b=bmesh.new(); bmesh.ops.create_cube(b,size=1); bmesh.ops.subdivide_edges(b,edges=b.edges[:],cuts=cuts,use_grid_fill=True); o=Vector(rng.uniform(0,90,3))
    for v in b.verts:
        p=v.co.copy(); k=sum(abs(c)>.49 for c in p); v.co*=(1-.035*(k-1)*(1+mn.noise(p*3+o))) if k>1 else 1
        v.co=Vector((v.co.x*size[0],v.co.y*size[1],v.co.z*size[2])); v.co+=mn.noise_vector(v.co*1.1+o)*rough*1.6+mn.noise_vector(v.co*3.1+o)*rough
    b.transform(M); t=bpy.data.meshes.new("t"); b.to_mesh(t); bm.from_mesh(t); bpy.data.meshes.remove(t); b.free()
def add_rock(bm, size, M, n=22):
    b=bmesh.new(); 
    for _ in range(n): d=rng.normal(0,1,3); d/=np.linalg.norm(d); b.verts.new(Vector(d*rng.uniform(.8,1.05))*.5)
    h=bmesh.ops.convex_hull(b,input=b.verts[:]); bmesh.ops.delete(b,geom=[v for v in b.verts if not v.link_faces],context="VERTS"); bmesh.ops.bevel(b,geom=b.edges[:],offset=.03,segments=1,affect="EDGES",profile=.5); bmesh.ops.triangulate(b,faces=b.faces[:]); bmesh.ops.recalc_face_normals(b,faces=b.faces[:])
    b.transform(Matrix.Diagonal((*size,1))); b.transform(M); t=bpy.data.meshes.new("t"); b.to_mesh(t); bm.from_mesh(t); bpy.data.meshes.remove(t); b.free()
def done(name,bm,m,target=None,smooth=False):
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:]); me=bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); return finish(name,me,m,target,smooth)
TR=Matrix.Translation; RZ=lambda a:Matrix.Rotation(a,4,"Z"); RX=lambda a:Matrix.Rotation(a,4,"X"); RY=lambda a:Matrix.Rotation(a,4,"Y")
for nm,sd in (("PillarA",0),("PillarB",1)):                     # pilier a bras: big flat stones stacked by hand to the roof (10 high)
    bm=bmesh.new(); z=0
    while z<10: h=min(rng.uniform(.8,1.7),10-z+.05); w=3.3 if sd else 3.0; add_stone(bm,(w*rng.uniform(.82,1.12),w*rng.uniform(.72,1.05),h),TR((rng.uniform(-.2,.2),rng.uniform(-.2,.2),z+h/2))@RZ(rng.uniform(-.35,.35)),.09,4); z+=h*.985
    done(nm,bm,STONE,1500)
for nm,sz in (("RockA",(3.2,2.6,2.1)),("RockB",(2.2,2.7,1.5)),("RockC",(1.3,1.0,.8))): bm=bmesh.new(); add_rock(bm,sz,TR((0,0,sz[2]*.38)),26); done(nm,bm,STONE)
bm=bmesh.new()                                                    # blocks cut and never collected
for p,sz,a in (((0,0,.8),(3.6,1.9,1.6),.05),((.3,2.2,.75),(3.2,1.7,1.5),-.12),((.2,.6,2.3),(3.3,1.8,1.45),.22),((3.0,.9,.55),(1.7,1.9,1.1),.6)): add_stone(bm,sz,TR(p)@RZ(a),.045,4)
done("Blocks",bm,STONE,1300)
bm=bmesh.new(); add_stone(bm,(5.4,2.5,.5),TR((0,0,2.3)),.05,4)     # a table somebody made
for x in (-1.7,1.6): add_stone(bm,(1.0,1.9,2.1),TR((x,0,1.05))@RZ(.06*x),.05,3)
for p,a in (((0,-2.6,.6),.1),((-.4,2.7,.55),-.15)): add_stone(bm,(3.6,1.1,1.1),TR(p)@RZ(a),.06,3)
done("Table",bm,STONE,1300)
bm=bmesh.new(); N=13                                               # the wellhead
for c in range(3):
    for k in range(N):
        a=(k+.5*(c%2))/N*2*math.pi; add_stone(bm,(2.3,1.5,.86),RZ(a)@TR((0,-4.55,.40+c*.80))@RZ(rng.uniform(-.05,.05)),.05,2)
done("WellRing",bm,STONE,3000)
seam=[Vector((x,.55*mn.noise(Vector((x*.8,3,1)))+.22*math.sin(x*1.7),0)) for x in np.linspace(-4.4,4.4,17)]
for s,nm in ((1,"LidA"),(-1,"LidB")):                             # the capstone, already split
    bm=bmesh.new(); arc=[Vector((4.35*math.cos(a)*(1+.02*mn.noise(Vector((a*3,s,0)))),s*4.35*math.sin(a),0)) for a in np.linspace(.02,math.pi-.02,22)]; pts=[p for p in seam]+arc; f=bm.faces.new([bm.verts.new(p) for p in pts]); e=bmesh.ops.extrude_face_region(bm,geom=[f]); bmesh.ops.translate(bm,verts=[v for v in e["geom"] if isinstance(v,bmesh.types.BMVert)],vec=(0,0,.75)); bmesh.ops.triangulate(bm,faces=bm.faces[:]); bmesh.ops.subdivide_edges(bm,edges=[e for e in bm.edges if e.calc_length()>1.2],cuts=2); 
    for v in bm.verts: v.co+=mn.noise_vector(v.co*1.6)*.07
    done(nm,bm,STONE,900)
bm=bmesh.new()                                                    # the iron ladder, 24 long, hooked over the kerb
def rod(a,b,r,n=8):
    a,b=Vector(a),Vector(b); d=b-a; m=TR((a+b)/2)@d.to_track_quat("Z","Y").to_matrix().to_4x4(); bmesh.ops.create_cone(bm,cap_ends=True,segments=n,radius1=r,radius2=r,depth=d.length,matrix=m)
for x in (-.95,.95):
    rod((x,0,-21),(x,0,3.4),.13); rod((x,0,3.4),(x,-.5,3.9),.13); rod((x,-.5,3.9),(x,-1.1,3.6),.12)
    for z in (-19,-13,-7,-1,2.2): rod((x,0,z),(x,.75,z+.05),.08,6); bmesh.ops.create_cone(bm,cap_ends=True,segments=6,radius1=.2,radius2=.2,depth=.12,matrix=TR((x,-.14,z))@RX(math.pi/2))
z=-20.6
while z<3.3: rod((-.95,0,z+rng.uniform(-.04,.04)),(.95,rng.uniform(-.05,.05),z+rng.uniform(-.04,.04)),.09); z+=1.15
done("Ladder",bm,IRON,None,True)
bm=bmesh.new()                                                    # timber set, 7.4 wide inside, 7.6 to the cap
for x in (-3.4,3.4): add_stone(bm,(.72,.72,7.6),TR((x,0,3.8))@RY(-.03*np.sign(x))@RZ(rng.uniform(-.2,.2)),.04,5)
add_stone(bm,(8.6,.85,.8),TR((0,0,7.9))@RY(.018),.045,6); add_stone(bm,(2.2,.6,.22),TR((-2.5,0,8.4)),.02,2); add_stone(bm,(1.4,.6,.2),TR((2.8,0,8.42))@RY(.08),.02,2); done("Timber",bm,WOOD,1100)
bm=bmesh.new(); add_stone(bm,(.7,.7,6.2),TR((0,0,.42))@RY(math.pi/2)@RZ(.2),.05,5); add_stone(bm,(.66,.66,3.3),TR((1.2,1.3,.4))@RZ(.8)@RY(math.pi/2-.08),.05,4); done("TimberFallen",bm,WOOD,700)
G["Stones"]=["PillarA","PillarB","RockA","RockB","RockC","Blocks","Table","WellRing","LidA","LidB","Ladder","Timber","TimberFallen"]
# ---- the shaft under the well and the roof of a fontis (reuse wall maps, tiled)
r=walls["MasonA"]; hs=gaussian_filter(r["h"],8); V=[];F=[];UV=[]; nu,nv=60,30; D=24
for j in range(nv+1):
    for i in range(nu+1): a=2*math.pi*i/nu; u,v=(i/nu*3)%1,(j/nv*2.4)%1; d=float(hs[min(1023,int((1-v)*1023)),min(1023,int(u*1023))]); q=3.95-d*.8; V.append((q*math.sin(a),-q*math.cos(a),-j/nv*D)); UV.append((-i/nu*3,-j/nv*2.4))
for j in range(nv):
    for i in range(nu): a=j*(nu+1)+i; F.append((a,a+1,a+nu+2,a+nu+1))
me=bpy.data.meshes.new("Shaft"); me.from_pydata(V,[],F); uv=me.uv_layers.new(name="UVMap")
for l in me.loops: uv.data[l.index].uv=UV[l.vertex_index]
me.update(); finish("Shaft",me,mat("MasonA"),2600)
r=walls["BrokenA"]; hs=gaussian_filter(r["h"],7); V=[(0,0,11.)];F=[];UV=[(2,2)]; nu,nv=54,20
for j in range(1,nv+1):
    t=j/nv; rad=14.5*t; z=11*(1-t**2.4)**.62; z=round(z/1.35)*1.35*.55+z*.45
    for i in range(nu): a=2*math.pi*i/nu; x,y=rad*math.cos(a),rad*math.sin(a); d=float(hs[int((y/8%1)*1023),int((x/8%1)*1023)]); V.append((x*(1-.05*d),y*(1-.05*d),max(z-d*.9,-.4))); UV.append((x/8,-y/10))
for i in range(nu): F.append((0,1+(i+1)%nu,1+i))
for j in range(nv-1):
    for i in range(nu): a,b=1+j*nu+i,1+j*nu+(i+1)%nu; F.append((a,b,b+nu,a+nu))
me=bpy.data.meshes.new("Dome"); me.from_pydata(V,[],F); uv=me.uv_layers.new(name="UVMap")
for l in me.loops: uv.data[l.index].uv=UV[l.vertex_index]
me.update(); finish("Dome",me,mat("BrokenA"),2600)
G["Round"]=["Shaft","Dome"]
# ---- shared images: boulder stone (tileable), wet sheen, water ripples
def tile(a):
    a=a.astype(np.float32); n=a.shape[0]; w=np.abs(np.linspace(-1,1,n)); w=np.clip((w-.6)/.4,0,1); w=w*w*(3-2*w)
    for ax in (0,1): b=np.roll(a,n//2,axis=ax); k=w[:,None] if ax==0 else w[None,:]; k=k[...,None] if a.ndim==3 else k; a=a*(1-k)+b*k
    return a.astype(np.uint8)
m=R.maps(R.cut(77)); m2=R.maps(R.ceiling(78)); R.save("Stone",{k:tile(v) for k,v in m2.items()},1024)
rg=np.random.default_rng(6); w=sum(R.noise(rg,(512,512),(c,c),2)*a for c,a in ((5,1),(11,.6),(23,.3))); gx,gy=np.gradient(w,axis=1)*9,np.gradient(w,axis=0)*9; nn=np.stack([-gx,gy,np.ones_like(w)],-1); nn/=np.linalg.norm(nn,axis=-1,keepdims=True); cv2.imwrite(f"{T}/Water_normal.png",tile(((nn*.5+.5)*255).astype(np.uint8))[...,::-1])
dm=cv2.imread(f"{T}/CutB_damp.png",0).astype(np.float32)/255; cv2.imwrite(f"{T}/Damp_rough.png",(np.clip(.40+dm*.62,.42,.86)*255).astype(np.uint8))
for g,names in G.items():
    bpy.ops.object.select_all(action="DESELECT")
    for n in names: bpy.data.objects[n].select_set(True)
    p=f"{OUT}/Deep{g}.glb"; bpy.ops.export_scene.gltf(filepath=p,export_format="GLB",use_selection=True,export_image_format="JPEG",export_jpeg_quality=88,export_animations=False,export_yup=True,export_apply=True); print(g,round(os.path.getsize(p)/1e6,2),"MB",sum(info[n]["tris"] for n in names),"tris")
json.dump(info,open(f"{OUT}/kit.json","w"),indent=1); bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/DeepCatacombs.blend",compress=True)
for k,v in info.items(): print(k,v["tris"],v["min"],v["max"])
