from bake import *
R_=np.random.default_rng
low=lambda P,s,a=.05,f=.5:noise3(P,f,s,2)*a
# ------------------------------------------------ bones
def skull(P,s=1.,jaw=True):                                          # faces -z, about 1.1 tall, centre of the head at 0
    P=P/s; x,y,z=P; X=np.stack([np.abs(x),y,z])
    d=smin(ell(X,(0,.17,.09),(.335,.325,.44)),ell(X,(0,.2,-.14),(.27,.25,.27)),.1); d=smin(d,ell(X,(0,-.1,-.24),(.2,.2,.2)),.1)
    d=smin(d,cap(X,(.05,.07,-.4),(.2,.1,-.33),.05),.05); d=smin(d,cap(X,(.15,-.1,-.36),(.3,-.06,-.06),.05,.035),.05); d=smin(d,ell(X,(0,-.21,-.29),(.15,.11,.14)),.06); d=smin(d,ell(X,(.22,-.12,.08),(.08,.12,.1)),.08)
    d=-smin(-d,ell(X,(.135,-.005,-.43),(.098,.088,.17)),.03); nose=np.maximum(ell(P,(0,-.11,-.46),(.06,.09,.13)),-(np.abs(x)-.008)); d=-smin(-d,nose,.02); d=-smin(-d,ell(X,(.37,.02,-.12),(.07,.15,.15)),.08)
    k=np.clip(np.round(x/.036),-4,4); cx=k*.036; arc=-.405+cx*cx*4.2; q=np.stack([x-cx,y+.315,z-arc]); d=mn(d,ell(q,(0,0,0),(.0185,.062,.028)))
    if jaw:
        j=mn(cap(X,(.245,-.13,-.0),(.205,-.37,-.06),.042,.05),cap(X,(.205,-.37,-.06),(.07,-.47,-.33),.052,.06),ell(X,(0,-.47,-.36),(.11,.07,.06))); q=np.stack([x-cx,y+.415,z-arc-.012]); d=mn(d,smin(j,ell(q,(0,0,0),(.0165,.05,.024)),.015))
    return d*s
def femur(P,L=2.2,k=1.):                                             # along z
    Q=P/k; H=L/k/2; x,y,z=Q; b=np.stack([x-.045*np.cos(z/H*1.5)+.02,y,z]); d=cap(b,(0,0,-H+.2),(0,0,H-.2),.088+.0*z)
    d=smin(d,np.maximum(np.hypot(b[0],b[1])-.088-.05*sm(.55,.95,np.abs(z)/H),np.abs(z)-H+.15),.05)
    d=smin(d,mn(ell(Q,(.1,0,-H+.11),(.105,.12,.14)),ell(Q,(-.1,0,-H+.11),(.105,.12,.14))),.06); d=smin(d,mn(ell(Q,(.13,.01,H-.13),(.115,.115,.115)),ell(Q,(-.085,0,H-.2),(.085,.085,.16))),.07); return d*k
sk=lambda c,yaw,pit=0,rl=0,s=1.05,jaw=False:(c,.72*s,lambda Q:skull(T(Q,(0,0,0),yaw,pit,rl),s,jaw))
fe=lambda c,yaw,pit=0,L=2.2,k=1.:(c,L*.56+.2,lambda Q:femur(T(Q,(0,0,0),yaw,pit),L,k))
make('Skull',(-.42,-.56,-.5),(.42,.52,.56),[('bone',lambda P:skull(P))],1100,512,True)
make('Femur',(-.32,-.2,-1.15),(.32,.2,1.15),[('bone',lambda P:femur(P))],320,512,True)
make('Rib',(-.8,-.1,-.5),(.8,.1,.5),[('bone',lambda P:np.maximum(np.hypot(np.hypot(P[0],(P[2]-.35)*1.0)-.66,P[1]*1.5)-.06,P[2]-.36))],160,256,True)
def boneend(P): x,y,z=P; return smin(np.maximum(np.hypot(y,z)-.3,np.abs(x+.1)-.5),mn(ell(P,(.35,.22,0),(.3,.3,.42)),ell(P,(.35,-.22,0),(.3,.3,.42))),.15)
make('BoneEnd',(-.62,-.54,-.44),(.68,.54,.44),[('bone',boneend)],180,256,True)
def pile(seed,R,H,ns,nf,top=True):
    r=R_(seed); it=[]
    for i in range(nf): q=r.random()**.6; a=r.uniform(0,6.28); it.append(fe((np.cos(a)*q*R*.75,.16+(1-q)*H*.45*r.uniform(.3,1.1),np.sin(a)*q*R*.75),r.uniform(0,6.28),r.normal(0,.16),r.uniform(1.6,2.4),1.15))
    for i in range(ns): a=i/ns*6.28+r.uniform(-.2,.2); q=R*r.uniform(.4,.62); it.append(sk((np.cos(a)*q,.5+r.uniform(0,.12),np.sin(a)*q),np.pi/2+a+r.uniform(-.5,.5),r.uniform(-.2,.15),r.uniform(-.25,.25)))
    if top: it.append(sk((0,H-.5,0),r.uniform(0,6),.05))
    return lambda P:np.maximum(np.minimum(many(P,it),np.maximum((P[1]-np.clip(1-np.hypot(P[0],P[2])/(R*.85),0,1)*H*.42-.01)*.8,np.hypot(P[0],P[2])-R*.8)),-P[1])
make('BonePile',(-2.2,0,-2.2),(2.2,1.75,2.2),[('bone',pile(5,1.9,1.5,6,16))],5200,1024,True)
def ends(P):                                                         # a panel of stacked bone ends with a row of skulls; front +z
    x,y,z=P; row=np.round((y+3)/.42); yy=y+3-row*.42; col=np.round(x/.46-(row%2)*.5); cx=(col+(row%2)*.5)*.46; j=np.sin(col*12.9+row*78.2)*.5+.5; q=np.stack([x-cx,yy,z-j*.12]); k=mn(ell(q,(.1,0,.1),(.12,.17,.2)),ell(q,(-.1,0,.1),(.12,.17,.2)),np.maximum(np.hypot(q[0],q[1])-.13,np.abs(z)-.3)); k=np.maximum(k,mn(np.abs(x)-1.72,)); k=np.where((np.abs(y-.35)<.5),.5,k)
    s=many(P,[sk((sx,.36,.02),np.pi,0,0,1.0) for sx in(-1.32,-.44,.44,1.32)]); return mn(np.maximum(k,np.abs(y)-3.15),s,box(P,(0,0,-.28),(1.76,3.2,.16)))
make('BoneWallEnds',(-1.85,-3.25,-.48),(1.85,3.25,.62),[('bone',ends)],2600,1024,True,geo=lambda P:mn(box(P,(0,0,-.03),(1.78,3.2,.4),.1),many(P,[sk((sx,.36,.02),np.pi,0,0,1.0) for sx in(-1.32,-.44,.44,1.32)])))
def barrel_g(P):
    r=np.hypot(P[0],P[2]); y=P[1]; pr=2.36+.35*np.sin(np.clip((y-.9)/7.2,0,1)*np.pi); band=np.min([np.abs(y-c) for c in (2.3,4.5,6.7)],0); pr=pr-.1*sm(.6,.4,band)
    return mn(np.maximum(r-pr,np.abs(y-4.5)-3.75)*.9,cyl(P,(0,.35,0),2.75,.35),cyl(P,(0,8.45,0),2.65,.2),cyl(P,(0,8.75,0),2.3,.2))
def barrel_b(P):                                                     # the Barrel of Passion
    x,y,z=P; r=np.hypot(x,z); a=np.arctan2(z,x); prof=2.15+.35*np.sin(np.clip((y-.9)/7.2,0,1)*np.pi); n=32; row=np.round((y-1.1)/.4); w=2*np.pi/n; aa=a+(row%2)*w/2; col=np.round(aa/w); j=np.sin(col%n*12.9+row*78.2)*.06; q=np.stack([(aa-col*w)*prof,y-1.1-row*.4,r-prof-j]); k=mn(ell(q,(.1,0,0),(.13,.18,.22)),ell(q,(-.1,0,0),(.13,.18,.22)))
    ys=[2.3,4.5,6.7]; band=np.min([np.abs(y-c) for c in ys],0); k=np.where(band<.46,.6,k); d=mn(np.maximum(k,np.abs(y-4.5)-3.75),np.maximum(r-prof+.12,np.abs(y-4.5)-3.8)); m=14
    for c in ys: w2=2*np.pi/m; cc=np.round(a/w2); al=a-cc*w2; R0=2.15+.35*np.sin(np.clip((c-.9)/7.2,0,1)*np.pi); Q=np.stack([np.sin(al)*r,y-c,-(np.cos(al)*r-R0-.02)]); mk=np.abs(y-c)<.7; s=np.full(len(r),9.,np.float32); s[mk]=skull(Q[:,mk],1.02,False); d=np.minimum(d,s)
    return d
make('BoneBarrel',(-2.9,0,-2.9),(2.9,9.1,2.9),[('bone',barrel_b),('stone',lambda P:mn(cyl(P,(0,.35,0),2.75,.35),cyl(P,(0,8.45,0),2.65,.2),cyl(P,(0,8.75,0),2.3,.2))+low(P,3,.05))],3400,1024,True,geo=lambda P:mn(barrel_g(P),np.maximum(barrel_b(P),np.hypot(P[0],P[2])-2.95+(np.min([np.abs(P[1]-c) for c in(2.3,4.5,6.7)],0)>.5)*9)))
# ------------------------------------------------ candles, iron, flames' holders
def wax(P,c,r,h,seed,foot=1.5):
    Q=P-v3(c); x,y,z=Q; a=np.arctan2(z,x); q=np.hypot(x,z); g=R_(seed); R=r*(1+.04*np.sin(3*a+seed)+.05*(1-y/h))
    for _ in range(7): ak,L=g.uniform(-3.14,3.14),h*g.uniform(.3,.95); da=(a-ak+np.pi)%(2*np.pi)-np.pi; R=R+r*.2*np.exp(-(da/.16)**2)*sm(h-L-.1,h-L+.08,y)
    top=h*(1+.03*np.sin(a*2+seed)); d=np.maximum(q-R,np.maximum(y-top,-y))*.75; d=-smin(-d,ell(Q,(0,h+.02,0),(r*.72,r*.45,r*.72)),.04)
    return smin(d,ell(Q,(0,0,0),(r*foot,.09,r*foot)),.08) if foot else d
wick=lambda P,c,h:cap(P,(c[0],c[1]+h-.12,c[2]),(c[0]+.02,c[1]+h+.13,c[2]),.028)
make('CandleTall',(-.75,0,-.75),(.75,1.5,.75),[('wax',lambda P:wax(P,(0,0,0),.36,1.25,3,1.75)),('char',lambda P:wick(P,(0,0,0),1.25))],900,512,True)
cs=[((0,0,0),.26,1.32,1),((.46,0,.12),.23,.78,2),((-.42,0,.22),.24,.95,3),((.1,0,-.47),.22,.58,4),((-.25,0,-.36),.2,.42,5),((.18,0,.5),.2,.36,6)]
make('Candles',(-.95,0,-.95),(.95,1.5,.95),[('wax',lambda P:mn(*[wax(P,c,r,h,s,1.9) for c,r,h,s in cs])),('char',lambda P:mn(*[wick(P,c,h) for c,r,h,s in cs]))],2000,1024,True)
def cstand(P): d=mn(cap(P,(0,.5,0),(0,3.1,0),.07),tor(P,(0,1.7,0),.1,.07),tor(P,(0,2.6,0),.1,.06),cap(P,(-.85,2.75,0),(.85,2.75,0),.055),cap(P,(-.85,2.75,0),(-.85,3,0),.05),cap(P,(.85,2.75,0),(.85,3,0),.05)); d=mn(d,*[cap(P,(0,.6,0),(np.cos(a)*.62,.06,np.sin(a)*.62),.06,.075) for a in(.5,2.6,4.7)]); return mn(d,*[cyl(P,(x,y,0),.27,.045,.02) for x,y in((0,3.12),(-.85,3),(.85,3))])
make('CandleStand',(-1.2,0,-.75),(1.2,4.35,.75),[('iron',cstand),('wax',lambda P:mn(wax(P,(0,3.15,0),.17,.85,7,0),wax(P,(-.85,3.03,0),.16,.6,8,0),wax(P,(.85,3.03,0),.16,.42,9,0))),('char',lambda P:mn(wick(P,(0,3.15,0),.85),wick(P,(-.85,3.03,0),.6),wick(P,(.85,3.03,0),.42)))],2600,1024,True)
def torch(P):
    x,y,z=P; a=np.arctan2(z,x); r=np.hypot(x,z); bowl=np.maximum(np.abs(np.sqrt(x*x+((y-5.2)*1.15)**2+z*z)-1.0)-.06,y-5.15); d=mn(bowl,tor(P,(0,5.12,0),1.0,.09),tor(P,(0,2.2,0),.43,.05)); bars=np.maximum(np.abs(((a/(np.pi/4)+.5)%1-.5)*np.pi/4*r)-.06,np.abs(r-1.0)-.04); d=mn(d,np.maximum(bars,np.abs(y-5.32)-.22))
    for k in range(3): t=k*2.094+.4; d=mn(d,cap(P,(np.cos(t)*.35,4.35,np.sin(t)*.35),(np.cos(t)*.45,2.2,np.sin(t)*.45),.085),cap(P,(np.cos(t)*.45,2.2,np.sin(t)*.45),(np.cos(t)*1.05,.08,np.sin(t)*1.05),.085,.1))
    return d
make('TorchStand',(-1.25,0,-1.25),(1.25,5.65,1.25),[('iron',torch),('coal',lambda P:np.maximum(ell(P,(0,4.95,0),(.9,.42,.9))+noise3(P,2.6,4,2)*.22+(np.hypot(P[0],P[2])>.97)*9,-P[1]+4.5))],2800,1024,True)
def sconce(P):                                                       # wall at +z; 0 = the plate's middle
    x,y,z=P; d=mn(box(P,(0,0,-.08),(.42,.85,.09)),tor(P,(0,.0,-.2),.2,.05,2),cap(P,(0,-.55,-.1),(0,-.7,-.8),.08),cap(P,(0,-.7,-.8),(0,-.25,-1.45),.08),cap(P,(0,.2,-.1),(0,.0,-1.3),.06)); bowl=np.maximum(np.abs(np.sqrt(x*x+(y-.3)**2+(z+1.45)**2)-.55)-.05,y-.3); d=mn(d,bowl,tor(P,(0,.28,-1.45),.55,.07)); return mn(d,*[cap(P,(np.cos(k*1.257)*.55,.28,-1.45+np.sin(k*1.257)*.55),(np.cos(k*1.257)*.68,.75,-1.45+np.sin(k*1.257)*.68),.05,.03) for k in range(5)])
make('Sconce',(-.75,-.95,-2.2),(.75,.9,.05),[('iron',sconce),('coal',lambda P:ell(P,(0,.18,-1.45),(.48,.25,.48))+noise3(P,3.,4,2)*.14+(np.hypot(P[0],P[2]+1.45)>.53)*9)],2000,1024,True)
def chain(P):                                                        # 4 studs of it, along y
    y=(P[1]+2); k=np.floor(y/.4); yy=y-k*.4-.2; o=(k%2)>0; a=np.where(o,P[2],P[0]); b=np.where(o,P[0],P[2]); D=9.
    def link(u,v,w): vv=np.maximum(np.abs(v)-.14,0); return np.hypot(np.hypot(u,vv)-.12,w)-.042
    d=link(a,yy,b); up=np.where(yy>0,yy-.4,yy+.4); return np.minimum(d,link(b,up,a))
make('Chain',(-.2,-2,-.2),(.2,2,.2),[('iron',lambda P:np.maximum(chain(P),np.abs(P[1])-1.98))],1100,512,True,.014)
def hook(P): x,y,z=P; h=np.where((x<0)|(y<-.1),np.hypot(np.hypot(x,y+.1)-.3,z),9); return mn(h-.05-.02*sm(-.4,.2,-y),cap(P,(0,.25,0),(-.02,.6,0),.055),tor(P,(0,.68,0),.1,.045,2),cap(P,(0,.25,0),(-.3,-.05,0),.055),cap(P,(.3,-.1,0),(.36,.08,0),.06,.01))
make('Hook',(-.42,-.5,-.12),(.45,.85,.12),[('iron',hook)],500,256,True)
def wheel(P): d=mn(np.maximum(np.abs(np.hypot(P[0],P[2])-2.6)-.09,np.abs(P[1])-.16),cap(P,(-2.6,0,0),(2.6,0,0),.08),cap(P,(0,0,-2.6),(0,0,2.6),.08),cyl(P,(0,0,0),.3,.2)); return mn(d,*[cap(P,(np.cos(a)*2.6,.1,np.sin(a)*2.6),(0,3.2,0),.05) for a in np.arange(4)*1.5708],tor(P,(0,3.3,0),.18,.06,2))
make('Chandelier',(-2.8,-.25,-2.8),(2.8,3.55,2.8),[('iron',wheel)],2600,1024,True,.03)
def lan(P):
    X=np.stack([np.abs(P[0]),P[1],np.abs(P[2])]); X=np.where(X[2]>X[0],X[[2,1,0]],X); roof=np.maximum(X[0]-.5+(P[1]-1.3)*.95,np.maximum(1.3-P[1],P[1]-1.68))*.7
    return mn(box(P,(0,.07,0),(.48,.07,.48),.03),box(P,(0,1.28,0),(.47,.05,.47),.03),cap(X,(.4,.1,.4),(.4,1.3,.4),.045),cap(X,(.42,.1,0),(.42,1.3,0),.02),cap(X,(.42,.7,0),(.42,.7,.4),.02),roof,tor(P,(0,1.82,0),.13,.035,2))
make('Lantern',(-.55,0,-.55),(.55,2.02,.55),[('iron',lan),('wax',lambda P:wax(P,(0,.12,0),.16,.55,12,1.4)),('char',lambda P:wick(P,(0,.12,0),.55))],1500,512,True)
def cage(P):
    y=P[1]; a=np.arctan2(P[2],P[0]); r=np.hypot(P[0],P[2]); pr=np.interp(y,[0,.1,1.3,2.6,3.7,4.2],[1.2,1.25,1.62,1.5,.7,.1]); w=2*np.pi/10; al=(a/w-np.round(a/w))*w*r; bars=np.maximum(np.hypot(al,(r-pr)*.85)-.07,np.abs(y-2.1)-2.1)
    return mn(bars,*[tor(P,(0,h,0),q,.1) for h,q in((.1,1.25),(1.3,1.62),(2.6,1.5),(3.7,.7))],tor(P,(0,4.35,0),.16,.06,2),np.maximum(mn(*[box(P,(0,.1,d),(1.3,.04,.1),.02) for d in(-.8,-.4,0,.4,.8)]),r-1.25))
make('Cage',(-1.8,-.05,-1.8),(1.8,4.6,1.8),[('iron',cage)],4200,1024,False,.03)
# ------------------------------------------------ timber
def boards(P,items): return many(P,[(c,np.linalg.norm(h)+.1,lambda Q,h=h,e=e:box(T(Q,(0,0,0),*e),(0,0,0),h,.035)) for c,h,e in items])
def crate():
    r=R_(3); a=[];b=[];H=1.3
    for s in(-1,1):
        for i in range(4):
            y=-H+.33+i*.65
            if not(s==1 and i==2): a.append(((0,y,s*1.3),(1.36,.3,.08),(0,0,r.normal(0,.012))))
        for i in range(4): a.append(((s*1.3,-H+.33+i*.65,0),(.08,.3,1.26),(0,r.normal(0,.012),0)))
    for i in range(4): a.append(((-1.0+i*.67,H+.0,0),(.31,.07,1.36),(r.normal(0,.02),0,0)))
    a.append(((.35,.28,1.36),(.95,.28,.07),(0,0,.32)))
    for x in(-1,1):
        for z in(-1,1): b.append(((x*1.32,0,z*1.32),(.14,H+.06,.14),(0,0,0)))
    c=[((0,y,z*1.42),(1.44,.13,.06),(0,0,0)) for y in(-H+.14,H-.14) for z in(-1,1)]; return a,b,c
ca,cb,cc=crate()
make('Crate',(-1.55,-1.4,-1.55),(1.55,1.4,1.55),[('wood',lambda P:mn(boards(P,[i for i in ca if i[1][0]>.5]+cc)),0),('wood',lambda P:boards(P,[i for i in ca if i[1][2]>1]),2),('wood',lambda P:boards(P,cb),1),('char',lambda P:box(P,(0,0,0),(1.2,1.2,1.2)),1),('iron',lambda P:mn(*[np.maximum(box(P,(sx*1.3,sy*1.16,sz*1.3),(.22,.22,.22),.03),-box(P,(0,0,0),(1.3+.16,1.38,1.3+.16),.0)) for sx in(-1,1) for sy in(-1,1) for sz in(-1,1)])-.02,1)],1500,1024,True)
def staves(P): x,y,z=P; a=np.arctan2(z,x); r=np.hypot(x,z); R=1.02+.22*np.cos(np.clip(y/1.7,-1,1)*1.35); n=16; g=sm1((a/(2*np.pi/n)+.5)%1-.5,.045)*.05; d=np.maximum(np.abs(r-R+.07)-.08+g,np.abs(y+.02*np.sin(np.floor(a/(2*np.pi/n)+.5)*9.))-1.68); return mn(d,np.maximum(np.maximum(r-R+.08,np.abs(y-1.28)-.06)+sm1((x/.42+.5)%1-.5,.06)*.04,-9),np.maximum(r-R+.08,np.abs(y+1.4)-.06))
make('Barrel',(-1.35,-1.72,-1.35),(1.35,1.72,1.35),[('wood',staves,1),('iron',lambda P:mn(*[np.maximum(np.abs(np.hypot(P[0],P[2])-(1.02+.22*np.cos(y/1.7*1.35))-.035)-.04,np.abs(P[1]-y)-.12) for y in(-1.4,-.62,.62,1.4)]),1)],2200,1024,True)
def hexa(P,s=1.,o=0): x,y,z=P; w=np.interp(x/s,[-3.5,-1.9,3.5],[.95,1.45,.72])*s; return np.maximum(np.abs(z)-w+o,np.abs(x)-3.5*s+o)*.95
def coff(P): side=np.maximum(np.maximum(hexa(P),-hexa(P,1,.14)),np.abs(P[1]-.95)-.95); return mn(side,np.maximum(hexa(P,1,.05),np.abs(P[1]-.1)-.1))+sm1((P[1]-.1)%.62-.31,.04)*.04
lidT=lambda P:T(P,(.12,2.06,.1),.045,.02)
make('Coffin',(-3.75,0,-1.65),(3.85,2.5,1.75),[('wood',coff,0),('wood',lambda P:np.maximum(hexa(lidT(P),1.03),np.abs(lidT(P)[1])-.12)+sm1((lidT(P)[2]+.3)%.6-.3,.04)*.04,0),('iron',lambda P:mn(box(lidT(P),(-1.2,.15,0),(1.0,.05,.11),.02),box(lidT(P),(-1.6,.15,0),(.11,.05,.62),.02),*[np.maximum(tor(P,(x,1.1,s*np.interp(x,[-3.5,-1.9,3.5],[.95,1.45,.72])+s*.06),.2,.05,2),9*0-9) for x in(-1.7,1.5) for s in(-1,1)]),1)],2400,1024,True)
ch=[((x,.95,-.55),(.09,.95,.09),(0,.0,0)) for x in(-.5,.5)]
make('Chair',(-.85,0,-.85),(.85,3.3,.9),[('wood',lambda P:boards(P,ch+[((-.5,1.6,.55),(.09,1.6,.09),(0,-.07,0)),((.5,1.6,.55),(.09,1.6,.09),(0,-.07,0))]),1),('wood',lambda P:boards(P,[((0,1.85,z),(.66,.06,.16),(0,0,0)) for z in(-.5,-.14,.25)]+[((0,2.95,.64),(.6,.16,.06),(0,0,.03)),((.05,2.45,.6),(.58,.13,.05),(0,0,-.2)),((0,.7,-.55),(.5,.05,.05),(0,0,0)),((0,.6,.5),(.5,.05,.05),(0,0,0))]),0),('wood',lambda P:boards(P,[((x,.9,0),(.05,.05,.5),(0,0,0)) for x in(-.5,.5)]),2)],1100,512,True)
tb=[((0,2.28,-1.1+i*.55),(1.75,.08,.265),(0,0,0)) for i in range(5)]
def book(P): return box(T(P,(-.95,2.52,.55),.4),(0,0,0),(.34,.12,.45),.03)
make('ExpeditionTable',(-1.85,0,-1.5),(1.85,3.5,1.5),[('wood',lambda P:boards(P,tb),0),('wood',lambda P:boards(P,[((x,1.1,s*.62),(.1,1.2,.1),(0,s*.36,0)) for x in(-1.35,1.35) for s in(-1,1)]),1),('wood',lambda P:boards(P,[((x,.75,0),(.08,.1,.95),(0,0,0)) for x in(-1.35,1.35)]+[((x,2.1,0),(.1,.1,1.3),(0,0,0)) for x in(-1.35,1.35)]),2),('paper',lambda P:mn(box(T(P,(.55,2.385,-.35),.3),(0,0,0),(.75,.02,.55),.01)-.008*np.sin(P[0]*5),box(T(P,(1.0,2.4,.6),-.5),(0,0,0),(.32,.02,.42),.01),np.maximum(cap(P,(-1.4,2.46,-.75),(-.5,2.46,-.95),.1),-9)),1),('cloth',book,1),('iron',lambda P:mn(np.maximum(np.abs(np.hypot(P[0]-1.35,P[2]+.85)-.17)-.025,np.abs(P[1]-2.56)-.2),cyl(P,(0,2.39,.55),.34,.035,.02)),1),('wax',lambda P:wax(P,(0,2.4,.55),.2,.85,15,1.4),1),('char',lambda P:wick(P,(0,2.4,.55),.85),1)],3200,1024,True)
make('GraveMarker',(-1.05,0,-.2),(1.05,4.2,.22),[('wood',lambda P:box(P,(0,2.05,0),(.17,2.1,.11),.03),1),('wood',lambda P:box(T(P,(0,2.95,-.13),0,0,.07),(0,0,0),(.95,.15,.08),.03),0),('cloth',lambda P:mn(tor(T(P,(0,2.95,-.05),0,0,.78),(0,0,0),.27,.045,2),tor(T(P,(0,2.95,-.05),0,0,-.78),(0,0,0),.27,.045,2))*1.,1)],700,512,True)
for i,sd in enumerate((4,9)):
    def plank(P,sd=sd): x,y,z=P; e=6+noise3(np.stack([y*0+sd,y*4,z*2]),1.,sd,2)*1.1; return np.maximum(box(P,(0,0,0),(6.3,.64,.26),.05)+noise3(P*v3((.25,1,1)),.6,sd,2)*.12,np.abs(x)-e)+sm1(y-.2*np.sin(x*.5+sd)-.1,.03)*.06*sm(2.,5.,x*(1 if i else -1))
    make('Plank'+'AB'[i],(-6.5,-.75,-.4),(6.5,.75,.42),[('wood',plank,0),('iron',lambda P:mn(*[ell(P,(x,y,-.25),(.1,.1,.08)) for x in(-5.2,5.2) for y in(-.3,.28)]),1)],900,1024,True,.05)
make('CaveShovel',(-.55,0,-.22),(.55,3.75,.25),[('wood',lambda P:mn(cap(P,(0,1.1,0),(0,3.55,0),.075),cap(P,(-.26,3.6,0),(.26,3.6,0),.07)),1),('iron',lambda P:mn(np.maximum(np.abs(P[2]-.12+P[0]**2*.5)-.035,np.maximum(np.abs(P[0])-.46*sm(-.25,.5,P[1]),np.abs(P[1]-.6)-.6)),cap(P,(0,1.0,.06),(0,1.6,0),.12,.09)),1)],700,512,True,.018)
make('WellFrame',(-9.1,0,-.9),(9.1,10.75,.9),[('wood',lambda P:boards(P,[((s*8.2,5,0),(.42,5,.42),(0,0,0)) for s in(-1,1)]),1),('wood',lambda P:mn(boards(P,[((0,10.1,0),(9,.4,.45),(0,0,.012))]+[((s*7.1,9.05,0),(1.3,.2,.2),(0,0,s*-.8)) for s in(-1,1)]),np.maximum(np.hypot(P[1]-8.2,P[2])-.5,np.abs(P[0])-7.9)),0),('cloth',lambda P:np.maximum(np.hypot(P[1]-8.2,P[2])-.62+.06*np.cos(P[0]*30),np.abs(P[0])-1.1),1),('wood',lambda P:np.maximum(np.abs(np.hypot(P[0],P[2])-.62-(P[1]-4.3)*.08)-.06,np.abs(P[1]-4.3)-.62),1),('iron',lambda P:mn(*[np.maximum(np.abs(np.hypot(P[0],P[2])-.7-(y-4.3)*.08)-.03,np.abs(P[1]-y)-.07) for y in(3.95,4.65)]),1)],2600,1024)
hp=lambda P:T(P,(0,1.9,0))
def lidc(P,o=0): x,y,z=P; return np.maximum(np.maximum(np.hypot((y-1.75)*1.0,z)-1.36+o,1.8-y),np.abs(x)-2.06+o)
make('Chest',(-2.2,0,-1.6),(2.2,3.25,1.6),[('wood',lambda P:mn(box(P,(0,.95,0),(1.98,.9,1.28)),lidc(P,.06))+sm1((P[1]+.1)%.6-.3,.035)*.04,0),('iron',lambda P:mn(*[np.maximum(mn(box(P,(0,.95,0),(2.06,.96,1.36),.03),lidc(P)),np.abs(P[0]-x)-.17) for x in(-1.55,0,1.55)],box(P,(0,1.65,-1.42),(.34,.36,.09)),np.maximum(np.maximum(box(P,(0,1.75,0),(2.05,.09,1.36),.03),-9),-9)),1)],2400,1024)
make('Pew',(-5.8,0,-1.4),(5.8,4.7,1.5),[('wood',lambda P:boards(P,[((0,1.75,-.5),(5.5,.12,.42),(0,0,0)),((0,1.75,.4),(5.5,.12,.42),(0,0,0)),((0,2.75,1.0),(5.5,.42,.1),(0,-.1,0)),((0,3.65,1.1),(5.5,.42,.1),(0,-.1,0)),((0,4.35,1.14),(5.65,.13,.24),(0,0,0))]),0),('wood',lambda P:np.maximum(mn(*[box(P,(x,2.0,.15),(.16,2.0,1.15),.06) for x in(-5.1,0,5.1)]),-np.maximum((P[2]+.62)*-1+9,0)+np.where(P[1]>2.1,(.62-P[2]-(P[1]-2.1)*.12),-9)),1)],1700,1024)
def timb(P): w,h=8.6,7.6; return boards(P,[((s*(w/2-.4),h/2,0),(.38,h/2,.4),(0,0,s*.04)) for s in(-1,1)])
make('CaveTimber',(-4.8,0,-1.7),(4.8,8.2,1.7),[('wood',timb,1),('wood',lambda P:boards(P,[((0,7.2,0),(4.45,.4,.44),(0,0,.02)),((-3,6.2,0),(1.05,.2,.22),(0,0,.8)),((3,6.2,0),(1.05,.2,.22),(0,0,-.8))]),0),('wood',lambda P:boards(P,[((x,7.72,0),(.5,.1,1.6),(y,0,0)) for x,y in((-2.6,.05),(-.9,-.06),(.9,.03),(2.5,-.04))]),2),('iron',lambda P:mn(*[box(P,(s*3.85,7.15,0),(.5,.12,.5),.03) for s in(-1,1)]),1)],2200,1024)
# ------------------------------------------------ roots (the Root Cellar and the decayed tombs only)
def groot(P,seed=91,n=5,H=26.2,sp=1.):
    r=R_(seed); d=np.full(P.shape[1],9.,np.float32)
    for k in range(n):
        p=np.array([r.normal(0,.5),H,r.normal(0,.5)])*[sp,1,sp]; R=r.uniform(.5,.9)*sp
        for i in range(9): q=p+np.array([r.normal(0,.7)*sp,-H/8.8,r.normal(0,.7)*sp])-np.array([p[0],0,p[2]])*.12*(i<6); d=smin(d,cap(P,p,q,R,R*.93).astype(np.float32),.3*sp); p=q; R*=.93
    return d
make('GreatRoot',(-4.5,0,-4.5),(4.5,26,4.5),[('root',lambda P:np.maximum(groot(P),np.abs(P[1]-13)-13)+np.sin(np.arctan2(P[2],P[0])*9+P[1]*.8)*.05,1)],5200,1024,False,.14)
def hroot(P):
    r=R_(7); d=np.full(P.shape[1],9.,np.float32)
    for k in range(6):
        p=np.array([r.normal(0,.12),2.,r.normal(0,.12)]); L=r.uniform(.55,1); R=r.uniform(.1,.2)
        for i in range(6): q=p+np.array([r.normal(0,.16),-.66*L,r.normal(0,.16)]); d=smin(d,cap(P,p,q,R,R*.75).astype(np.float32),.07); p=q; R*=.75
    return np.maximum(d,P[1]-2)
make('HangRoot',(-1.1,-2.05,-1.1),(1.1,2.05,1.1),[('root',hroot,1)],900,512,True)
# ------------------------------------------------ cut stone
def course(y,h,w=.05,o=0.): return sm1((y+o)%h-h/2,w)
make('PillarDressed',(-2.4,0,-2.4),(2.4,26,2.4),[('stone',lambda P:mn(np.maximum(np.maximum(np.maximum(np.abs(P[0]),np.abs(P[2])),(np.abs(P[0])+np.abs(P[2]))*.7071)-1.45+course(P[1],2.6)*.09,np.abs(P[1]-13)-13),box(P,(0,.5,0),(2.2,.5,2.2),.1),box(P,(0,1.25,0),(1.85,.3,1.85),.12),box(P,(0,25.5,0),(2.2,.5,2.2),.1),box(P,(0,24.75,0),(1.85,.3,1.85),.12))+low(P,9,.09))],2200,1024,False,.11)
def dryp(P):
    r=R_(3); it=[]; y=0
    while y<25.9:
        h=min(r.uniform(.9,1.7),26-y); h=26-y if 26-y-h<.6 else h; w=1.68+max(0,1.6-y)*.3+max(0,y-23.8)*.25; k=r.uniform(-.55,.55); al=r.random()<.5; yw=r.normal(0,.025)
        for s in(-1,1): a=(w+s*k)/2; c=(s*(w-a),y+h/2,0); hh=(a-.03,h/2-.025,w*r.uniform(.95,1.03)); c,hh=((c[2],c[1],c[0]),(hh[2],hh[1],hh[0])) if al else (c,hh); it.append((c,np.linalg.norm(hh)+.2,lambda Q,hh=hh,yw=yw:box(T(Q,(0,0,0),yw),(0,0,0),hh,.11)))
        y+=h
    return lambda P:np.minimum(many(P,it),np.maximum(np.maximum(np.abs(P[0]),np.abs(P[2]))-1.5,np.abs(P[1]-13)-13))+low(P,5,.13,.7)
make('PillarDry',(-2.6,0,-2.6),(2.6,26,2.6),[('stone',dryp(0) if False else (lambda f:f)(None) or None)] if False else [('stone',(lambda P,_c={}:(_c.setdefault('f',dryp(None)))(P)))],4200,1024,False,.1)
def brok(P): return mn(np.maximum(np.maximum(np.maximum(np.abs(P[0]),np.abs(P[2])),(np.abs(P[0])+np.abs(P[2]))*.7071)-1.45+course(P[1],2.6)*.09,np.maximum(-P[1],(P[1]-5.4-noise3(P*v3((1,.15,1)),.7,8,3)*5-P[0]*.7)*.6)),box(P,(0,.5,0),(2.2,.5,2.2),.1),box(P,(0,1.25,0),(1.85,.3,1.85),.12))+low(P,9,.09)
make('PillarBroken',(-2.4,0,-2.4),(2.4,8.4,2.4),[('stone',brok)],1600,1024)
def arcs(P,rin,hs,t,zc,zh,n,sq=1.):                                  # voussoirs on two piers: opening half rin, springing hs
    x,y,z=P; ax=np.abs(x); up=y>hs; rr=np.where(up,np.hypot(x,(y-hs)*sq),ax); d=np.maximum(np.abs(rr-rin-t/2)-t/2,np.abs(z-zc)-zh); a=np.arctan2(np.maximum(y-hs,0)*sq,x)/np.pi; g=np.where(up,sm1((a*n)%1-.5,.06*n/9/ rin*3.),0)+np.where(up,0,course(y,hs/4,.05)); return np.maximum(d,-y)*.9+g*.1
def alcove(P):
    x,y,z=P; ax=np.abs(x); hs=6.2; rr=np.where(y>hs,np.hypot(x,(y-hs)*1.22),ax); ins=rr-5.6
    lin=np.maximum(np.maximum(-ins,rr-6.15),np.abs(z+1.35)-1.7); back=np.maximum(np.maximum(ins-.2,np.abs(z+2.8)-.3),-y); bj=mn(*[9+0*x]) ; back=back+(course(y,1.9,.05)+np.where(np.floor(y/1.9)%2>0,course(x,3.4,.05),course(x,3.4,.05,1.7)))*.07
    col=mn(*[mn(cyl(P,(s*6.45,3.3,1.55),.48,2.6),box(P,(s*6.45,.42,1.55),(.74,.42,.74),.08),box(P,(s*6.45,6.15,1.55),(.78,.3,.78),.08)) for s in(-1,1)])
    return mn(arcs(P,5.75,hs,1.35,1.0,.85,11,1.22),lin,back,np.maximum(box(P,(0,.32,-.55),(5.8,.32,2.5),.08),-9),box(P,(0,.17,2.15),(6.2,.17,.55),.07),col,box(P,(0,11.7,1.75),(.72,.95,.5),.1))+low(P,12,.07)
make('Alcove',(-7.4,0,-3.2),(7.4,12.75,2.8),[('stone',lambda P:np.maximum(alcove(P),-P[1])),('bone',lambda P:near(P,(0,11.72,2.35),.9,lambda Q:skull(Q*v3((1,1,-1)),1.15,False)))],6500,2048,False,.085)
make('CeilRib',(-20.5,0,-1.35),(20.5,2.35,1.35),[('stone',lambda P:np.maximum(mn(box(P,(0,1.5,0),(21,.85,1.1),.1),box(P,(0,.55,0),(21,.5,.7),.14)),np.abs(P[0])-20.5)+course(P[0],2.7333,.05,1.3667)*.1+low(P,13,.09))],1100,1024,False,.1)
make('PassArch',(-4.45,0,-.95),(4.45,10.15,.95),[('stone',lambda P:(lambda x,y,z:np.maximum(mn(np.maximum(np.maximum(-(np.where(y>6.4,np.hypot(x,(y-6.4)*1.15),np.abs(x))-3.55),np.maximum(np.abs(x)-4.35,y-10.1)),np.abs(z)-.62),arcs(P,3.5,6.4,.62,0,.85,9,1.15),*[box(P,(s*4.0,6.3,0),(.55,.22,.9),.06) for s in(-1,1)]),-y))(*P)+np.where(P[1]<6.4,course(P[1],1.6,.05),0)*.07+low(P,14,.06))],2600,1024,False,.07)
def ring(P,R0,R1,y0,y1,n,off=0):
    r=np.hypot(P[0],P[2]); a=np.arctan2(P[2],P[0])/(2*np.pi/n)+off; ph=(a-np.round(a))*2*np.pi/n; q=np.stack([np.abs(r-(R0+R1)/2)-(R1-R0)/2+.1,np.abs(P[1]-(y0+y1)/2)-(y1-y0)/2+.1,np.abs(ph*r)-np.pi/n*r+.03+.1]); return np.sqrt((np.maximum(q,0)**2).sum(0))+np.minimum(q.max(0),0)-.1
make('WellHead',(-7,0,-7),(7,3.75,7),[('stone',lambda P:mn(ring(P,5.1,6.45,0,1.1,15),ring(P,5.1,6.4,1.1,2.15,15,.5),ring(P,5.1,6.35,2.15,3.1,15),ring(P,4.9,6.75,3.1,3.68,12,.5),np.maximum(np.abs(np.hypot(P[0],P[2])-5.75)-.5,np.abs(P[1]-1.6)-1.6))+low(P,41,.08))],4200,2048,False,.085)
make('PoolRim',(-14.4,0,-14.4),(14.4,1.25,14.4),[('stone',lambda P:mn(ring(P,11.5,13.6,.0,1.15,20),np.maximum(np.abs(np.hypot(P[0],P[2])-12.6)-1.0,np.abs(P[1]-.5)-.5),ring(P,13.4,14.3,0,.5,28,.5))+low(P,45,.07))],4200,2048,False,.1)
make('Altar',(-7.6,0,-3.6),(7.6,11.5,3.4),[('stone',lambda P:(lambda x,y,z:mn(np.maximum(box(P,(0,2.2,0),(6.5,1.6,2.6),.1),-np.maximum(np.maximum(np.hypot(np.abs((x+6)%2.4-1.2),np.maximum(y-2.3,0))-.8,1.15-y),np.abs(z+2.6)-.4)),box(P,(0,.35,0),(7.2,.35,3.2),.08),box(P,(0,3.98,0),(7.35,.34,3.25),.08),box(P,(0,3.5,0),(6.9,.16,2.95),.08),box(P,(0,5.5,2.5),(4.7,1.4,.45),.08),box(P,(0,6.95,2.5),(5.0,.18,.65),.07),box(P,(0,8.9,2.4),(.42,2.4,.34),.07),box(P,(0,9.6,2.4),(1.7,.42,.34),.07),*[cyl(P,(-6+2.4*i,2.2,-2.55),.2,1.1) for i in range(6)]))(*P)+low(P,31,.06)),('bone',lambda P:many(P,[((-3.6+1.2*i,5.45,2.0),.8,lambda Q:skull(Q,1.1,False)) for i in range(7)]))],6000,2048,False,.08)
def stat(P):
    x,y,z=P; th=np.arctan2(x,-z); yy=np.clip((y-1.6)/7,0,1); prof=np.interp(yy,[0,.08,.4,.6,.73,.79,.86,.94,1],[1.55,1.38,1.05,1.12,1.05,.6,.62,.5,.1]); prof=prof
    fold=(np.sin(th*10+y*.35+np.sin(y*.9)*.7)*.1+np.sin(th*21+y*.6)*.03)*np.interp(yy,[0,.55,.76,1],[1.2,.85,.4,.1]); body=np.maximum((np.hypot(x,z*1.15)-prof-fold)*.6,np.abs(y-5.0)-3.45)
    X=np.stack([np.abs(x),y,z]); veil=smin(ell(X,(0,7.7,-.02),(.66,.86,.74)),ell(X,(.45,6.6,.1),(.8,.62,.72)),.4); hole=ell(X,(0,7.58,-.72),(.4,.58,.42)); arm=cap(X,(1.02,6.25,-.1),(.95,5.15,-.75),.36,.33); fore=cap(X,(.95,5.15,-.75),(.12,5.75,-1.28),.3,.17); hand=ell(X,(.07,5.95,-1.3),(.09,.36,.14))
    d=smin(smin(body,veil,.28),smin(arm,fore,.12),.16); d=-smin(-d,hole,.06); face=mn(ell(X,(0,7.55,-.4),(.33,.47,.36)),cap(X,(0,7.62,-.74),(0,7.45,-.82),.05,.07)); face=-smin(-face,ell(X,(.14,7.64,-.76),(.09,.06,.08)),.04); return mn(d,hand,face)
make('Statue',(-2.1,0,-2.1),(2.1,8.75,2.1),[('stone',stat),('stone',lambda P:mn(box(P,(0,.45,0),(1.95,.45,1.95),.08),box(P,(0,1.2,0),(1.65,.42,1.65),.1))+low(P,23,.05))],6500,2048,False,.055)
make('MoundTiers',(-12.3,0,-12.3),(12.3,8.1,12.3),[('stone',lambda P:mn(*[mn(ring(P,r-2.4,r,y0,y1,n,o),np.maximum(np.hypot(P[0],P[2])-r+.25,np.abs(P[1]-(y0+y1)/2)-(y1-y0)/2+.06)) for r,y0,y1,n,o in((12,0,1.6,26,0),(9.6,1.6,3.2,21,.5),(7.2,3.2,4.8,16,0),(4.8,4.8,6.4,11,.5),(2.6,6.4,8,6,0))])+low(P,87,.09))],5200,2048,False,.13)
def tomb(P,L,W,H,arch=True,eff=False):                               # along x
    x,y,z=P; b=box(P,(0,H*.36,0),(L*.44,H*.3,W*.4),.06)
    if arch:
        n=5; s=L*.88/n; u=np.abs((x+L*.44)%s-s/2); b=np.maximum(b,-np.maximum(np.maximum(np.hypot(u,np.maximum(y-H*.42,0))-s*.36,H*.14-y),-(np.abs(z)-W*.4+.14))); u=np.abs((z+W*.4)%(W*.4)-W*.2); b=np.maximum(b,-np.maximum(np.maximum(np.hypot(u,np.maximum(y-H*.42,0))-W*.14,H*.14-y),-(np.abs(x)-L*.44+.14)))
    ly=H*.7; lid=mn(box(P,(0,ly,0),(L*.5,H*.05,W*.5),.05),box(P,(0,H*.05,0),(L*.5,H*.05,W*.5),.05),box(P,(0,H*.125,0),(L*.47,H*.03,W*.45),.05)); gab=np.maximum(np.maximum(np.abs(x)-L*.46,(np.abs(z)-W*.44+(y-ly)*(W*.3/(H*.26)))*.8),np.maximum(y-H*.985,ly-y)); gab=gab if not eff else box(P,(0,ly+H*.06,0),(L*.46,H*.05,W*.42),.05); d=mn(b,lid,gab)
    if eff:
        t=ly+H*.1; d=mn(d,smin(smin(cap(P,(-L*.24,t,0),(L*.32,t,0),W*.19,W*.12),ell(P,(-L*.16,t+.02,0),(L*.1,H*.12,W*.24)),.2),ell(P,(-L*.33,t+.12,0),(W*.14,H*.13,W*.12)),.06),box(P,(-L*.34,t-.02,0),(L*.07,.14,W*.25),.1),cap(P,(-L*.12,t+H*.1,W*.08),(-L*.16,t+H*.16,0),.13,.1),cap(P,(-L*.12,t+H*.1,-W*.08),(-L*.16,t+H*.16,0),.13,.1),box(P,(L*.36,t+.15,0),(L*.02,.3,W*.15),.08))+0
    else: d=mn(d,box(P,(0,ly+H*.16,W*.0),(.0,.0,.0),.0)+9)
    return d
make('TombChest',(-5.6,0,-2.85),(5.6,5.1,2.85),[('stone',lambda P:tomb(P,11,5.5,5)+low(P,55,.06))],3600,1024,True,.07)
make('Sarcophagus',(-4.1,0,-1.95),(4.1,4.1,1.95),[('stone',lambda P:tomb(P,8,3.7,3.7,True,True)+low(P,56,.04))],4200,1024,True,.05)
def memo(P):                                                        # front +z
    x,y,z=P; f=np.maximum(box(P,(0,-.2,0),(3.4,2.1,.3),.06),-box(P,(0,-.2,.35),(2.75,1.6,.3),.06)); p=np.maximum(np.maximum(y-2.75+np.abs(x)*.28,1.9-y),np.abs(z)-.33); p=np.maximum(p,np.abs(x)-3.2); scr=mn(*[np.maximum(np.abs(np.hypot(np.abs(x)-3.2,y-c)-.28)-.1,np.abs(z-.05)-.28) for c in(1.35,-1.75)]); return mn(f,p,box(P,(0,1.9,0),(3.65,.16,.38),.05),box(P,(0,-2.4,0),(3.6,.2,.38),.06),scr)
make('MemorialFrame',(-3.75,-2.8,-.42),(3.75,2.8,.45),[('stone',lambda P:memo(P)+low(P,57,.04)),('bone',lambda P:near(P,(0,2.28,.12),.6,lambda Q:skull(Q*v3((1,1,-1)),.62,False)))],2600,1024,True,.045)
def cross(P): x,y,z=P; X=np.stack([np.abs(x),y,z]); d=mn(box(P,(0,3.9,0),(.42,2.7,.3),.08),box(P,(0,5.1,0),(1.5,.4,.3),.08),np.maximum(np.abs(np.hypot(x,y-5.1)-1.05)-.16,np.abs(z)-.2)); return mn(d,box(P,(0,.35,0),(1.7,.35,1.35),.07),box(P,(0,.9,0),(1.25,.28,.95),.07),box(P,(0,1.35,0),(.8,.25,.6),.07))
make('StoneCross',(-1.8,0,-1.45),(1.8,6.75,1.45),[('stone',lambda P:T(P,(0,0,0),0,0,0)[0]*0+cross(P)+low(P,58,.06))],2000,1024,True)
def urn(P): x,y,z=P; r=np.hypot(x,z); pr=np.interp(y,[0,.25,.4,.75,1.3,2.3,2.9,3.2,3.4,3.55,3.75,4.2,4.45,4.6],[.85,.85,.5,.42,.95,1.35,1.12,.72,.78,1.0,.95,.5,.2,.22]); d=np.maximum(np.maximum(r-pr-np.where((y>1.3)&(y<2.9),np.cos(np.arctan2(z,x)*14)*.035,0),np.abs(y-2.3)-2.3)*.6,-9); X=np.stack([np.abs(x),y,z]); return mn(d,np.where(X[0]>1.0,tor(X,(1.15,2.6,0),.42,.12,2),9),ell(P,(0,4.6,0),(.2,.26,.2)))
make('StoneUrn',(-1.8,0,-1.45),(1.8,4.9,1.45),[('stone',lambda P:urn(P)+low(P,59,.04))],2200,1024,True,.04)
def lamp(P): x,y,z=P; r=np.hypot(x,z); pr=np.interp(y,[1.6,1.9,2.2,4.4,4.8,5.2,6.3,6.9,7.2],[1.35,1.3,.85,.72,1.1,1.0,2.2,2.75,2.75]); d=np.maximum(r-pr-np.where((y>2.2)&(y<4.4),np.cos(np.arctan2(z,x)*10)*.05,0),np.maximum(1.55-y,y-7.2))*.65; d=-smin(-d,ell(P,(0,7.5,0),(2.3,1.1,2.3)),.05); return mn(d,box(P,(0,.35,0),(2.8,.35,2.8),.08),box(P,(0,.95,0),(2.25,.3,2.25),.08),box(P,(0,1.45,0),(1.7,.22,1.7),.08),box(P,(0,1.45,0),(1.6,.1,1.6),.05))
make('SepulchralLamp',(-3,0,-3),(3,7.6,3),[('stone',lambda P:lamp(P)+low(P,60,.06)),('coal',lambda P:ell(P,(0,6.75,0),(2.0,.5,2.0))+noise3(P,1.5,4,2)*.35+(np.hypot(P[0],P[2])>2.3)*9),('bone',lambda P:many(P,[((np.cos(a)*1.18,4.95,np.sin(a)*1.18),.6,lambda Q,a=a:skull(T(Q,(0,0,0),a+np.pi/2),.85,False)) for a in np.arange(4)*np.pi/2]))],5200,1024,True,.06)
def basin(P): x,y,z=P; o=box(P,(0,2.3,0),(5.9,1.3,4.4),.5); d=np.maximum(o,-box(P,(0,4.0,0),(5.0,2.9,3.5),.4)); ped=box(P,(0,.65,.4),(4.2,.75,3.2),.12); rim=np.maximum(box(P,(0,3.55,0),(6.1,.2,4.6),.1),-box(P,(0,3.5,0),(5.0,1,3.5),.35)); return mn(d,ped,box(P,(0,.2,.3),(4.8,.2,3.7),.08),rim,*[box(P,(-4+2*i,2.2,-4.4),(.14,.9,.12),.05) for i in range(5)])
make('FountainBasin',(-6.2,0,-4.75),(6.2,3.85,4.7),[('stone',lambda P:basin(P)+low(P,61,.07))],3200,1024,True,.08)
# ------------------------------------------------ rubble, earth, gold
def stone(h,e,s): return lambda Q:(lambda q:np.maximum(box(q,(0,0,0),h,min(h)*.25),(np.abs(q[0])/h[0]+np.abs(q[1])/h[1]+np.abs(q[2])/h[2]-2.1-noise3(q,.4,s,1)*.8)*min(h)*.5))(T(Q,(0,0,0),*e))+noise3(Q,.9/max(h),s,2)*min(h)*.28
def heap(seed,Rr,H,n,big):
    r=R_(seed); it=[]
    for i in range(n): q=(i/n)**.6; a=i*2.4+r.uniform(-.4,.4); s=r.uniform(.5,1)*big*(1.1-.5*q); h=(s,s*r.uniform(.5,.85),s*r.uniform(.65,1)); it.append(((np.cos(a)*q*Rr,H*(1-q)**1.1*r.uniform(.45,.9)+s*.25,np.sin(a)*q*Rr*.85),np.linalg.norm(h)*1.1+.1,stone(h,(r.uniform(0,3),r.normal(0,.35),r.normal(0,.35)),seed+i)))
    return [('stone',lambda P:many(P,it)),('earth',lambda P:(P[1]-np.clip(1-np.hypot(P[0],P[2]/.85)/Rr,0,1)*H*.6+.06)*.75+np.maximum(0,np.hypot(P[0],P[2]/.85)-Rr*.93)*2+(P[1]<0)*9)]
make('RubbleA',(-6.8,0,-6),(6.8,5,6),heap(51,5.4,3.5,26,1.35),4200,1024,False,.1)
make('RubbleB',(-4.4,0,-4),(4.4,3.4,4),heap(57,3.2,2.1,18,.9),2600,1024,False,.065)
make('Rubble',(-2.3,0,-2.2),(2.3,2.6,2.2),heap(63,1.5,1.3,11,.75),1400,512,True)
def strip(seed,n,X,Z0,Z1,s0,s1): r=R_(seed); return [((r.uniform(-X,X),s*.35,r.uniform(Z0,Z1)),s*1.9,stone((s,s*.7,s*.85),(r.uniform(0,3),r.normal(0,.4),r.normal(0,.4)),seed+i)) for i in range(n) for s in[r.uniform(s0,s1)]]
dr=strip(61,24,4.5,-.2,1.5,.18,.5)
make('Drift',(-5.2,0,-.7),(5.2,1.3,2.4),[('stone',lambda P:many(P,dr)),('earth',lambda P:(P[1]-np.clip(1-(P[2]+.5)/2.4,0,1)**1.5*np.clip((5-np.abs(P[0]))/2.5,0,1)*(.75+noise3(P,.5,63,2)*.8)+.02)*.8+(P[1]<.03)*9)],2000,1024,False,.06)
cp=strip(67,15,1.9,-1.9,1.9,.07,.24)
make('Chips',(-2.3,0,-2.3),(2.3,.5,2.3),[('stone',lambda P:many(P,cp))],900,512,True,.022)
make('Mound',(-6.3,0,-5.4),(6.3,3.6,5.4),[('earth',lambda P:(P[1]-np.clip(1-(P[0]/6)**2-(P[2]/5.1)**2,0,1)**.8*(2.6+noise3(P*v3((1,0,1)),.35,71,3)*1.8)+.02)*.8+(P[1]<.03)*9),('stone',lambda P:many(P,[((c[0]*1.1,max(.1,2.1*(1-(c[0]*1.1/6)**2-(c[2]*2.2/5.1)**2)),c[2]*2.2-1.2),R,f) for c,R,f in strip(72,12,4.2,-.8,2.2,.2,.45)]))],2200,1024,False,.09)
coin=lambda c,e,R=.3:(c,.45,lambda Q:(lambda q:cyl(q,(0,0,0),R,.045,.015)-.012*sm1(np.hypot(q[0],q[2])-R*.82,.04))(T(Q,(0,0,0),*e)))
def goldh():
    r=R_(81); it=[]
    for i in range(120): q=3.8*np.sqrt((i+.5)/120); a=i*2.4; hh=max(0,1-q/3.7)**.85*2.3; it.append(coin((np.cos(a)*q,hh+.05,np.sin(a)*q),(r.uniform(0,6),r.normal(0,.35) if q<3.5 else 0,r.normal(0,.3)-(.45 if 0 else 0)),r.uniform(.34,.48)))
    return [('gold',lambda P:mn(many(P,it),(P[1]-np.clip(1-np.hypot(P[0],P[2])/3.7,0,1)**.85*2.3+.05)*.75+(P[1]<.03)*9,np.maximum(np.abs(np.hypot(T(P,(1.2,2.3,.5),0,0,.5)[0],T(P,(1.2,2.3,.5),0,0,.5)[2])-np.interp(T(P,(1.2,2.3,.5),0,0,.5)[1],[-.8,-.65,-.5,0,.3,.8],[.42,.12,.1,.12,.45,.55]))-.05,np.abs(T(P,(1.2,2.3,.5),0,0,.5)[1])-.8)*.7,tor(T(P,(-1.1,1.95,-.6),0,.5,.3),(0,0,0),.5,.09)))]
make('GoldHeap',(-4.3,0,-4.3),(4.3,3.2,4.3),goldh(),6000,1024,False,.05)
r=R_(83); co=[coin((r.uniform(-1.8,1.8),.06,r.uniform(-1.8,1.8)),(0,r.normal(0,.12),r.normal(0,.12)),.3) for _ in range(11)]
make('Coins',(-2.2,0,-2.2),(2.2,.22,2.2),[('gold',lambda P:many(P,co))],700,512,True,.022)
for i,(a,b,c) in enumerate(((1.6,1.1,1.3),(1.1,1.5,1.),(2,.9,1.5))): make(f'Boulder{i+1}',(-a*1.3,-b*1.3,-c*1.3),(a*1.3,b*1.3,c*1.3),[('rock',lambda P,a=a,b=b,c=c,i=i:stone((a*.95,b*.95,c*.95),(.3*i,.2,.1),101+i)(P))],700,512)
