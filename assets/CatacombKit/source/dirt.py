# Tiling PBR sets for MaterialVariants: cave earth, trodden cave floor, cave rock, tomb flagstones
import numpy as np, cv2
from lib import *
N=1024
def earth(name,seed,base,wet,stones,S):
    r=np.random.default_rng(seed); f=lambda c,o,s,g=.5:fbm(N,N,c,o,s,True,g)
    ht=f(4,7,seed,.6)*1.0+np.abs(f(6,6,seed+1))*-.55+f(48,4,seed+2,.7)*.16
    clod=1-np.abs(f(14,4,seed+3))*5; ht+=sm(.3,1,clod)*.07
    col=np.broadcast_to(rgb(*base),(N,N,3)).copy()*(1+f(5,6,seed+4)*.7+f(60,3,seed+5)*.5)[...,None]
    col=mix(col,rgb(base[0]*1.25,base[1]*1.12,base[2]*.95),sm(.02,.25,f(3,6,seed+6))*.35); col=mix(col,rgb(30,23,17),sm(.0,.28,f(4,6,seed+7))*.5)
    st=np.zeros((N,N),np.float32); yy,xx=np.mgrid[0:N,0:N].astype(np.float32)
    for _ in range(stones):                                        # pebbles bedded in the soil (wrapped so the tile repeats)
        cx,cy,R=r.uniform(0,N),r.uniform(0,N),N*np.clip(r.lognormal(-5.0,.45),.003,.02); a=r.uniform(0,3.1); e=r.uniform(.6,.95)
        k=int(R*1.4)+2; ix=(np.arange(int(cx)-k,int(cx)+k)); iy=(np.arange(int(cy)-k,int(cy)+k)); u,v=np.meshgrid(ix-cx,iy-cy); p,q=(u*np.cos(a)+v*np.sin(a))/R,(-u*np.sin(a)+v*np.cos(a))/R/e
        z=np.sqrt(np.clip(1-np.abs(p)**2.6-np.abs(q)**2.6,0,1)); m=z>.25; I=np.ix_(iy%N,ix%N); h=ht[I]; h[m]=h[m]*.4+(z[m]-.25)*R/N*9; ht[I]=h
        c=col[I]; c[m]=rgb(104,96,84)*r.uniform(.6,1.05)*(.7+.3*z[m][:,None]); col[I]=c; s_=st[I]; s_[m]=1; st[I]=s_
    col=mix(col,rgb(*[b*.8 for b in base]),sm(.05,.3,f(20,4,seed+8))*.5)
    col*=(.35+.65*cavity(ht,N/S,True))[...,None]; rough=np.clip(.93-wet*sm(-.02,.22,f(4,5,seed+9)),.3,1)
    save(name,col,normal(ht,N/S,1.,True),rough); cv2.imwrite(f'out/{name}_view.jpg',np.clip(cv2.imread(f'out/{name}_c.png').astype(float)*1.7,0,255))
def flags(name,seed,S=16):
    r=np.random.default_rng(seed); f=lambda c,o,s,g=.5:fbm(N,N,c,o,s,True,g); G=5; pts=[((i+r.uniform(.18,.82))/G*N,(j+r.uniform(.18,.82))/G*N) for i in range(G) for j in range(G)]
    yy,xx=np.mgrid[0:N,0:N].astype(np.float32); xx+=f(8,4,seed)*70; yy+=f(8,4,seed+1)*70
    D=[]; 
    for k,(a,b) in enumerate(pts): dx=np.abs(xx-a)%N; dy=np.abs(yy-b)%N; D.append(np.maximum(np.minimum(dx,N-dx),np.minimum(dy,N-dy))*.75+np.hypot(np.minimum(dx,N-dx),np.minimum(dy,N-dy))*.25)
    D=np.array(D); o=np.argsort(D,0)[:2]; d1=np.take_along_axis(D,o[:1],0)[0]; d2=np.take_along_axis(D,o[1:2],0)[0]; idx=o[0]; e=(d2-d1)/N*S
    top=sm(.06,.26,e+f(40,3,seed+2)*.25); lev=r.normal(0,.05,len(pts))[idx]; crack=sm(.012,.002,np.abs(f(3,6,seed+3)))*(r.random(len(pts))[idx]<.45)
    ht=top*(.24+lev)+f(10,6,seed+4,.6)*.16-crack*.12-sm(.14,.28,f(60,3,seed+5))*.04
    tone=r.normal(0,.09,len(pts))[idx]; col=np.broadcast_to(rgb(98,90,76),(N,N,3)).copy()*(1+tone+f(6,6,seed+6)*.5+f(70,3,seed+7)*.3)[...,None]
    soil=np.maximum(1-top,sm(.04,.26,f(3,6,seed+8))*.6); col=mix(col,rgb(58,48,36),soil*.85); col=mix(col,rgb(128,119,100),sm(.1,.3,f(4,6,seed+9))*.35); col*=(.4+.6*cavity(ht,N/S,True))[...,None]
    save(name,col,normal(ht,N/S,1.,True),np.clip(.88-.35*sm(.06,.3,f(3,5,seed+10)),.3,1)); cv2.imwrite(f'out/{name}_view.jpg',np.clip(cv2.imread(f'out/{name}_c.png').astype(float)*1.4,0,255))
earth('CaveEarth',201,(74,60,46),.12,95,11); earth('CaveFloor',231,(58,47,36),.4,200,9); flags('TombFlags',261)
# bedrock showing through in places
f=lambda c,o,s,g=.5:fbm(N,N,c,o,s,True,g); ht=np.abs(f(4,7,281,.55))*-2+f((10,3),5,282)*.6; col=rgb(92,82,68)*(1+f(5,6,283)*.6+f(50,3,284)*.3)[...,None]; col=mix(col,rgb(74,55,38),sm(0,.25,f(4,5,285))*.6); col*=(.35+.65*cavity(ht,100,True))[...,None]
save('CaveStone',col,normal(ht,100,1.,True),.86+f(4,4,286)*.2)
cv2.imwrite('out/sheet3.jpg',np.hstack([cv2.resize(cv2.imread(f'out/{n}_view.jpg'),(480,480)) for n in('CaveEarth','CaveFloor','TombFlags')]))
