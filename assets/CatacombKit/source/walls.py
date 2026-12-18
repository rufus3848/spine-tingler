# Height-field sculpts of every flat tomb surface -> height (.npy) + colour / normal / roughness
import numpy as np, cv2
from lib import *
S=48
LIME=rgb(134,125,106); DARK=rgb(84,74,60); BONE=rgb(176,158,122)
def grid(W,H): 
    w,h=int(W*S),int(H*S); x,y=np.meshgrid((np.arange(w)+.5)/S,H-(np.arange(h)+.5)/S); return x.astype(np.float32),y.astype(np.float32)
def ashlar(W,H,seed,course=(1.5,2.5),length=(2.6,5.4),rough=.10,missing=.03,stagger=.12,warp=.16):
    r=np.random.default_rng(seed); x,y=grid(W,H); h,w=x.shape
    wx=x+fbm(h,w,H/1.6,4,seed+1)*warp*2; wy=y+fbm(h,w,H/1.8,4,seed+2)*warp*2
    en=fbm(h,w,H*1.3,5,seed+8,gain=.65)*.34
    ht=np.zeros_like(x); idt=np.zeros_like(x); tone=np.zeros_like(x); y0=0.
    while y0<H:
        ch=r.uniform(*course); ch=H-y0 if H-y0-ch<course[0]*.7 else ch
        x0=-r.uniform(0,length[0])
        while x0<W:
            L=r.uniform(*length); a,b=max(x0,0),min(x0+L,W)
            if b-a<.9: x0+=L; continue
            X0,X1=int(max(0,(a-.6)*S)),int(min(w,(b+.6)*S)); Y0,Y1=int(max(0,(H-y0-ch-.6)*S)),int(min(h,(H-y0+.6)*S))
            px,py=wx[Y0:Y1,X0:X1],wy[Y0:Y1,X0:X1]
            t=r.normal(0,.02); cx,cy=(a+b)/2,y0+ch/2; qx=px-cx-(py-cy)*t; qy=py-cy+(px-cx)*t
            rr=r.uniform(.1,.3); dx=np.abs(qx)-(b-a)/2+rr+.05; dy=np.abs(qy)-ch/2+rr+.05
            d=np.hypot(np.maximum(dx,0),np.maximum(dy,0))+np.minimum(np.maximum(dx,dy),0)-rr
            top=.42+r.normal(0,stagger)+qx*r.normal(0,.02)+qy*r.normal(0,.03)
            if r.random()<missing: top=r.uniform(-.25,.05)
            v=top*sm(.03,-.10,d+en[Y0:Y1,X0:X1])+.06; m=(v>ht[Y0:Y1,X0:X1])&(d<.03)
            ht[Y0:Y1,X0:X1][m]=v[m]; tone[Y0:Y1,X0:X1][m]=r.normal(0,1)
            x0+=L
        y0+=ch
    chips=sm(.13,.24,fbm(h,w,H/2.2,5,seed+3)); ht-=chips*.22
    ht+=fbm(h,w,H/1.1,6,seed+4,gain=.62)*rough*2.4
    pits=sm(.12,.26,fbm(h,w,H*2.6,3,seed+5)); ht-=pits*.07; ht+=fbm(h,w,H*5,3,seed+9,gain=.8)*.07
    cr=np.abs(fbm(h,w,H/7,5,seed+6)); crack=sm(.012,.002,cr)*sm(.0,.12,fbm(h,w,H/9,3,seed+7)); ht-=crack*.2
    return np.maximum(ht,.04),tone,crack
def stonecol(ht,tone,W,H,seed,damp=1.,runs=1.):
    x,y=grid(W,H); h,w=x.shape; c=np.broadcast_to(LIME,(h,w,3)).copy()
    c*=(1+tone*.085+fbm(h,w,H/3,6,seed+20)*.55+fbm(h,w,H*3,4,seed+21)*.22)[...,None]
    c=mix(c,rgb(138,106,68),sm(.02,.34,fbm(h,w,H/7,6,seed+22))*.34)         # ochre bleed
    streak=fbm(h,w,(2,int(W*1.6)),4,seed+23); mk=sm(-.02,.2,fbm(h,w,(2,int(W/4)),3,seed+29)); c=mix(c,rgb(40,35,28),sm(.0,.32,streak+fbm(h,w,H/2,5,seed+28)*.3)*mk*.75*damp*runs) # water runs
    c=mix(c,rgb(50,46,34),sm(3.8+0,.0,y+fbm(h,w,H/3,4,seed+24)*4)*.62)      # rising damp
    c=mix(c,rgb(58,64,40),sm(.12,.3,fbm(h,w,H/4,5,seed+25))*sm(9,0,y)*.4)   # algae
    c=mix(c,rgb(186,178,160),sm(.2,.32,fbm(h,w,H/3.4,6,seed+26))*.4)        # salts
    cav=cavity(ht,S); c*=(.28+.72*cav)[...,None]
    r=.86-.22*sm(.04,.3,streak)*damp-.1*sm(4,0,y); return c,r
# ---- bones
def skull(sz,r):
    n=int(sz*1.7*S); u,v=np.meshgrid(np.linspace(-.85,.85,n),np.linspace(.85,-.85,n)); u=u.astype(np.float32); v=v.astype(np.float32)
    a=r.uniform(-.22,.22); u,v=u*np.cos(a)-v*np.sin(a),u*np.sin(a)+v*np.cos(a); yaw=r.uniform(-.1,.1)
    el=lambda cx,cy,rx,ry,z:z*np.sqrt(np.clip(1-((u-cx)/rx)**2-((v-cy)/ry)**2,0,1))
    z=np.maximum(el(0,.2,.56,.56,.82),el(yaw*.4,-.2,.40,.46,.74)); z=np.maximum(z,np.maximum(el(-.33+yaw,-.17,.17,.13,.70),el(.33+yaw,-.17,.17,.13,.70)))
    z=np.maximum(z,el(yaw,-.5,.27,.2,.70)); brow=np.exp(-((v-.13-.25*np.abs(u-yaw)**1.5)/.05)**2)*np.exp(-((u-yaw)/.33)**4); z+=brow*.07*(z>.1)
    z=blur(z,max(1,n*.012)); hole=np.zeros_like(z)
    for s in(-1,1): hole=np.maximum(hole,sm(1.12,.72,np.hypot((u-yaw-s*.205)/.165,(v+.01+s*(u-yaw)*.12)/.145)))
    nose=sm(1.15,.6,np.maximum(np.abs(u-yaw)/(.1*np.clip((.0-v-.12)/.2,.12,1)),np.abs(v+.25)/.13)); hole=np.maximum(hole,nose*.8)
    teeth=(np.abs(v+.62)<.06)&(np.abs(u-yaw)<.22); z-=teeth*(np.abs(np.sin((u-yaw)*52))<.35)*.06
    if r.random()<.2: hole=np.maximum(hole,sm(1.2,.8,np.hypot((u-r.uniform(-.2,.2))/.14,(v-r.uniform(.3,.5))/.11)))
    su=np.abs(v-.42-.03*np.sin(u*60))<.008; z-=su*(z>.3)*.02
    return np.where(z>.02,z-hole*.45,-1)*sz*.95,hole
def knob(r):
    sz=r.uniform(.5,.68); n=int(sz*1.5*S); u,v=np.meshgrid(np.linspace(-.75,.75,n),np.linspace(.75,-.75,n)); a=r.normal(0,.5) if r.random()<.8 else r.uniform(0,3.1)
    u,v=u*np.cos(a)-v*np.sin(a),u*np.sin(a)+v*np.cos(a); g=r.uniform(.2,.28)
    z=np.maximum(*[np.sqrt(np.clip(1-((u-s*g)/.37)**2-((v-.05*s)/.42)**2,0,1)) for s in(-1,1)]); z-=np.exp(-(u/.07)**2)*.22*(z>0)
    if r.random()<.25: z-=sm(.2,.05,np.hypot(u-g,v))*.35                     # broken open
    return np.where(z>.05,z*.36,-1).astype(np.float32),np.zeros_like(z)
def stamp(ht,col,bone,x,y,H,base,p,tint,r,hole):
    n=p.shape[0]; cx,cy=int(x*S-n/2),int((H-y)*S-n/2); a,b=max(0,-cx),max(0,-cy); c,d=min(n,ht.shape[1]-cx),min(n,ht.shape[0]-cy)
    if c<=a or d<=b: return
    q=p[b:d,a:c]; t=ht[cy+b:cy+d,cx+a:cx+c]; m=(q>-.5)&(q+base>t); t[m]=(q+base)[m]
    k=tint*(1-.82*hole[b:d,a:c])[...,None]; col[cy+b:cy+d,cx+a:cx+c][m]=k[m]; bone[cy+b:cy+d,cx+a:cx+c][m]=1
def ossuary(ht,col,W,H,y0,y1,seed,bands=(),motif=None,x0=0,x1=None,base=.35):
    r=np.random.default_rng(seed); x1=x1 or W; x,y=grid(W,H); bone=np.zeros_like(ht)
    m=(y>y0)&(y<y1)&(x>x0)&(x<x1); ht[m]=base-.25; col[m]=rgb(22,17,12)
    tint=lambda:BONE*r.uniform(.62,1.06)*np.array([1,r.uniform(.95,1.01),r.uniform(.82,1)],np.float32)
    row=0; yy=y0+.3
    while yy<y1-.1:
        xx=x0+.3+(row%2)*.28
        while xx<x1-.15:
            if not any(abs(yy-b)<.62 for b in bands) and r.random()>.015:
                p,h=knob(r); stamp(ht,col,bone,xx+r.normal(0,.035),yy+r.normal(0,.04),H,base+r.normal(0,.09),p,tint(),r,h)
            xx+=r.uniform(.5,.6)
        yy+=.47; row+=1
    pts=[(xx+r.normal(0,.04),b+r.normal(0,.05)) for b in bands for xx in np.arange(x0+.66,x1-.5,1.16)]
    if motif: pts+=motif
    for px,py in pts:
        if r.random()>.03: p,h=skull(r.uniform(1.1,1.26),r); stamp(ht,col,bone,px,py,H,base+.12+r.normal(0,.05),p,tint()*1.06,r,h)
    return bone
def finish(name,ht,col,rough,W,H,bone=None,seed=0,size=1024,hole=None):
    h,w=ht.shape
    if bone is not None:
        b=bone>0; g=fbm(h,w,H*1.5,5,seed+60); col2=col*(1+g*.6+fbm(h,w,H*6,3,seed+61)*.25)[...,None]
        col2=mix(col2,rgb(66,48,28),sm(.0,.3,fbm(h,w,H/3,5,seed+62))*.55); col2*=(.16+.84*cavity(ht,S)**1.25)[...,None]
        col=np.where(b[...,None],col2,col); ht=ht+np.where(b,g*.02,0); rough=np.where(b,.78+g*.2,rough)
    dust=sm(.1,.45,cv2.Sobel(blur(ht,3),cv2.CV_32F,0,1,ksize=3)/8*S*-1)*.35; col=mix(col,rgb(128,116,94),dust)
    res=ht-blur(ht,.16*S); save(name,col,normal(res,S,1.15),rough,size); np.save(f'out/{name}.npy',ht.astype(np.float32))
    cv2.imwrite(f'out/{name}_view.jpg',(np.clip(cv2.resize(col,(w//2,h//2),interpolation=cv2.INTER_AREA)*(.55+.45*np.clip(normal(ht,S)[...,0:1]*.9+normal(ht,S)[...,1:2]*.9-.25,0,1.3))[::2,::2][:h//2,:w//2]*1.5,0,1)*255)[...,::-1].astype(np.uint8))
def piers(ht,W,H,y):                                              # half a quoined pier at each edge: bays join in a full pier
    x,yy=grid(W,H); e=np.minimum(x,W-x); ht+=sm(1.15,.95,e)*.5*sm(H-1.2,H-1.3,yy)
    for yb,hh,d in((0.,1.1,.75),(H-2.6,1.1,.8),(H-1.3,1.3,1.15)): ht+=sm(0,.06,yy-yb)*sm(hh,hh-.06,yy-yb)*d*(1 if yb else sm(1.7,1.6,e)*.4+.6)
    return ht
def bay(name,seed,kind):
    W,H=20.5,26.
    k=dict(course=(.7,1.5),length=(1.1,3.),rough=.16,stagger=.17,warp=.34,missing=.05) if kind in('hague','broken') else {}
    ht,tone,cr=ashlar(W,H,seed,**k); x,y=grid(W,H); bone=None
    if kind=='broken':
        n=fbm(*x.shape,H/5,5,seed+40); hole=sm(.0,.1,1-np.hypot((x-10.2)/7.6,(y-8)/9.5)+n*1.6-.12); q=fbm(*x.shape,H/1.5,5,seed+41,gain=.6); rock=np.abs(q)*2.6-.1+sm(.0,.05,np.abs(fbm(*x.shape,H/1.9,4,seed+42)))*.45
        ht=ht*(1-hole)+np.maximum(rock*.9-.1,.04)*hole*.6
    piers(ht,W,H,y); col,rough=stonecol(ht,tone,W,H,seed)
    if kind=='broken': col=mix(col,rgb(62,47,33),hole*.8)*(1-hole*.6*(1-cavity(ht,S)))[...,None]
    if kind in('bones','cross','heart'):
        bands=(3.1,6.5,10.1); mot=None
        if kind=='cross': bands=(1.95,10.1); mot=[(10.25,2.9+i*1.1) for i in range(6)]+[(10.25+s*1.15*j,6.75) for s in(-1,1) for j in(1,2)]+[(s,3.3+i*1.15) for s in(3.4,17.1) for i in range(5)]
        if kind=='heart':
            bands=(10.1,); t=np.linspace(0,2*np.pi,23)[:-1]; mot=[(10.25+3.0*np.sin(a)**3*1.15,5.6+.2*(13*np.cos(a)-5*np.cos(2*a)-2*np.cos(3*a)-np.cos(4*a))*1.05) for a in t]+[(x_,1.9) for x_ in np.arange(1.9,19,1.16)]
        bone=ossuary(ht,col,W,H,1.1,10.5,seed+9,bands,mot,1.1,W-1.1,.75)
        led=(y>10.75)&(y<11.35)&(x>.9)&(x<W-.9); ht[led]=1.55+fbm(*x.shape,H,4,seed+50)[led]*.12; bone[led]=0; col[led]=(LIME*.8*(1+fbm(*x.shape,H*2,4,seed+51)[...,None]*.5))[led]
    if kind=='niche':
        bone=np.zeros_like(ht); r=np.random.default_rng(seed+5)
        for cx in(5.1,10.25,15.4):
            for i in range(3):
                cy=2.7+i*4.1; u=(x-cx)/2.0; v=y-cy; d=np.maximum(np.abs(u)-1,np.where(v>.5,np.hypot(u,(v-.5)/.95)-1,-v-1.3))*1.0
                ht+=sm(.28,.2,d)*.35; ins=sm(.02,-.06,d); ht=ht*(1-ins)+.05*ins; col=mix(col,rgb(16,12,9),ins*.93)
                if r.random()<.75:
                    sub=np.zeros_like(ht)
                    for _ in range(r.integers(5,11)): p,h_=knob(r); stamp(ht,col,bone,cx+r.uniform(-1.6,1.6),cy-1.05+r.uniform(0,.55),H,.2,p,BONE*r.uniform(.6,.95),r,h_)
                    if r.random()<.8: p,h_=skull(1.2,r); stamp(ht,col,bone,cx+r.uniform(-1,1),cy-.55,H,.25,p,BONE*.95,r,h_)
    finish(name,ht,col,rough,W,H,bone,seed)
def door():
    W,H=41.,26.; seed=77; ht,tone,cr=ashlar(W,H,seed); x,y=grid(W,H); c=np.abs(x-W/2); e=np.minimum(x,W-x)
    ht+=sm(1.15,.95,e)*.5
    for yb,hh,d in((0.,1.1,.75),(H-2.6,1.1,.8),(H-1.3,1.3,1.15)): ht+=sm(0,.06,y-yb)*sm(hh,hh-.06,y-yb)*d
    jamb=(c<9.4)&(y<14.); ht=np.where(jamb,.95+fbm(*x.shape,H,5,3)*.2-sm(.07,.0,np.abs((y%2.33)-.05))*.16,ht)
    lint=(c<10.1)&(y>=14)&(y<18.6); ht=np.where(lint,1.15+fbm(*x.shape,H,5,4)*.1,ht); frame=lint&((c>9.3)|(y<14.45)|(y>18.1)); ht+=frame*.22
    cor=(c<10.9)&(y>=18.6)&(y<19.5); ht=np.where(cor,1.75-(19.5-y)*.35,ht)
    col,rough=stonecol(ht,tone,W,H,seed)
    finish('WallDoor',ht,col,rough,W,H,None,seed)
def passage():
    W,H=18.5,10.; ht,tone,cr=ashlar(W,H,91,course=(.6,1.1),length=(1,2.4),rough=.15,stagger=.12,warp=.3); x,y=grid(W,H); col,rough=stonecol(ht,tone,W,H,91)
    bone=ossuary(ht,col,W,H,.5,7.6,92,(2.7,7.2),None,0,W,.6); finish('PassBones',ht,col,rough,W,H,bone,91)
    ht,tone,cr=ashlar(W,H,95,course=(.6,1.2),length=(1,2.8),rough=.17,stagger=.2,warp=.36,missing=.06); ht*=1.5; col,rough=stonecol(ht,tone,W,H,95); finish('PassStone',ht,col,rough,W,H,None,95)
def ceiling():
    W=H=41.; x,y=grid(W,H); h,w=x.shape; e=np.minimum(np.minimum(x,W-x),np.minimum(y,H-y)); t=fbm(h,w,5,6,120)
    lay=np.zeros_like(x)                                             # flat beds that have peeled off in plates
    for i,(th,s) in enumerate(((.02,121),(.1,122),(.17,123))): lay+=sm(th,th+.018,fbm(h,w,5+i*2,6,s))*.38
    ht=.5+lay+t*.5+fbm(h,w,40,5,124,gain=.6)*.22; cr=sm(.01,.0,np.abs(fbm(h,w,3,6,125))); ht-=cr*.3
    ht=ht*sm(0,2.2,e)+.5*(1-sm(0,2.2,e)); tone=fbm(h,w,6,3,126)*2; y[:]=20; col,rough=stonecol(ht,tone,W,H,130,1,0); col*=.72
    col=mix(col,rgb(14,12,11),sm(.35,.25,np.abs(x-W/2+fbm(h,w,4,4,127)*2.5))*sm(-.15,.1,fbm(h,w,14,4,128))*.8)  # the quarrymen's soot guide line
    finish('CeilTile',np.maximum(ht,.04),col,rough,W,H,None,120)
if __name__=='__main__':
    import sys
    for a in [('WallAshlar',11,'ashlar'),('WallHague',23,'hague'),('WallBones',31,'bones'),('WallCross',37,'cross'),('WallHeart',41,'heart'),('WallNiche',53,'niche'),('WallBroken',67,'broken')]: bay(*a)
    door(); passage(); ceiling()
    v=[cv2.resize(cv2.imread(f'out/{n}_view.jpg'),(360,int(360*a))) for n,a in(('WallAshlar',1.268),('WallBones',1.268),('WallCross',1.268),('WallHeart',1.268))]
    v2=[cv2.resize(cv2.imread(f'out/{n}_view.jpg'),(360,456)) for n in('WallHague','WallNiche','WallBroken')]+[cv2.resize(cv2.imread('out/CeilTile_view.jpg'),(360,456))]
    cv2.imwrite('out/sheet.jpg',np.vstack([np.hstack([i[:456] for i in v]),np.hstack(v2)]))
    cv2.imwrite('out/sheet2.jpg',np.vstack([cv2.resize(cv2.imread('out/WallDoor_view.jpg'),(1100,697)),np.hstack([cv2.resize(cv2.imread(f'out/{n}_view.jpg'),(550,297)) for n in('PassBones','PassStone')])]))
