# the flame (16-frame loop, additive) and the cobweb
import numpy as np,cv2,math
F=256; S=np.zeros((F*4,F*4,4),np.float32); Y,X=np.mgrid[0:F,0:F].astype(np.float32); x=(X-F/2+.5)/(F/2); y=1-(Y+.5)/F; tau=2*np.pi
for k in range(16):
    t=k/16*tau; y0=np.clip((y-.1)/.8,-.2,1.3); sway=(np.sin(y0*4-t)*.10+np.sin(y0*7.5-2*t+1)*.05+np.sin(t+.7)*.03)*np.clip(y0,0,1)**1.3; top=1+.07*np.sin(t*2+.4)+.05*np.sin(t*3)
    q=np.clip(y0/top,1e-4,1); w=.36*np.sin(np.pi*q**.62)**.9*(1-q*.25)+.004; u=np.abs(x-sway)/w; u=np.where((y0<0)|(y0>top),9,u)
    body=np.clip(1-u**2,0,1); core=np.clip(1-(u*1.35)**2,0,1)*np.clip(1-np.abs(q-.36)/.5,0,1); a=body**.75*np.clip(q/.12,0,1)**.6*np.clip((1-q)/.3,0,1)**.7
    g=np.exp(-((x-sway*.5)**2/.16+(y-.42)**2/.10))*.16*np.clip((1-np.abs(x))*4,0,1)*np.clip(y*(1-y)*12,0,1)
    r_=np.stack([a*1.0+g,a*(.40+.52*core)+g*.45,a*(.07+.62*core**1.5)+g*.1+a*np.exp(-(q/.1)**2)*.35],-1); r,c=divmod(k,4); S[r*F:r*F+F,c*F:c*F+F,:3]=np.clip(r_,0,1); S[r*F:r*F+F,c*F:c*F+F,3]=np.clip(a+g,0,1)
cv2.imwrite('/mnt/user-data/outputs/FlameSheet.png',(S[...,[2,1,0,3]]*255).astype(np.uint8))
N=1024; W=np.zeros((N*2,N*2),np.uint8); r=np.random.default_rng(4); hub=np.array([980,1080.]); ang=np.sort(np.linspace(0,tau,17,endpoint=False)+r.normal(0,.09,17)); R=[]
for a in ang:
    d=np.array([math.cos(a),math.sin(a)]); L=min(*[((2030 if d[i]>0 else 18)-hub[i])/d[i] if abs(d[i])>1e-3 else 9e9 for i in(0,1)]); L=L if d[1]<.55 else L*r.uniform(.6,.95); R.append((d,L)); cv2.line(W,tuple((hub*8).astype(int).tolist()),tuple(((hub+d*L)*8).astype(int).tolist()),190,4,cv2.LINE_AA,3)
for s in np.arange(60,1150,46):
    for i in range(17):
        (d,L),(e,M)=R[i],R[(i+1)%17]
        if s>min(L,M)*.97 or r.random()<.10+(s/1150)*.28: continue
        p,q=hub+d*s*r.uniform(.97,1.03),hub+e*s*r.uniform(.97,1.03); m=(p+q)/2*.90+hub*.10+np.array([0,s*.035]); c=[((1-t)**2*p+2*t*(1-t)*m+t*t*q) for t in np.linspace(0,1,14)]; cv2.polylines(W,[(np.array(c)*8).astype(np.int32)],False,int(r.uniform(110,190)),3,cv2.LINE_AA,3)
for _ in range(26): p=hub+r.normal(0,430,2); L=r.uniform(40,260); cv2.polylines(W,[(np.stack([p+[math.sin(t*5)*8,t*L] for t in np.linspace(0,1,12)])*8).astype(np.int32)],False,int(r.uniform(60,140)),2,cv2.LINE_AA,3)
A=cv2.resize(W,(N,N),interpolation=cv2.INTER_AREA).astype(np.float32); A=np.clip(A*1.25+cv2.GaussianBlur(A,(0,0),9)*.55,0,255); cv2.imwrite('/mnt/user-data/outputs/Cobweb.png',np.dstack([np.full_like(A,196),np.full_like(A,206),np.full_like(A,210),A]).astype(np.uint8))
B=np.full((N,N*2,3),24,np.float32); B[:,:N]+=cv2.resize(S[...,[2,1,0]],(N,N))*255; B[:,N:]+=(A/255)[...,None]*200; cv2.imwrite('/tmp/fx.jpg',np.clip(cv2.resize(B,(1200,600),interpolation=cv2.INTER_AREA),0,255))
