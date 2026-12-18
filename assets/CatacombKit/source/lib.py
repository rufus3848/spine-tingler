import numpy as np, cv2
def fbm(h,w,cells,octv=5,seed=0,per=False,gain=.5):
    r=np.random.default_rng(seed); out=np.zeros((h,w),np.float32); a=1.; tot=0
    cy=cells if np.isscalar(cells) else cells[0]; cx=max(1,round(cells*w/h)) if np.isscalar(cells) else cells[1]
    for o in range(octv):
        gy,gx=int(cy*2**o),int(cx*2**o)
        if gy*2>h or gx*2>w: break
        g=r.random((gy,gx),dtype=np.float32)
        g=np.pad(g,3,mode='wrap' if per else 'reflect') if min(gy,gx)>3 else np.pad(g,3,mode='wrap')
        ys=(np.arange(h)+.5)/h*gy+2.5; xs=(np.arange(w)+.5)/w*gx+2.5
        mx,my=np.meshgrid(xs.astype(np.float32),ys.astype(np.float32))
        out+=a*cv2.remap(g,mx,my,cv2.INTER_CUBIC); tot+=a; a*=gain
    return out/tot-.5
def sm(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def blur(x,s): return cv2.GaussianBlur(x,(0,0),s)
def normal(h,S,k=1.,per=False):
    h=h.astype(np.float32)
    if per: h=np.pad(h,2,mode='wrap')
    gx=cv2.Sobel(h,cv2.CV_32F,1,0,ksize=3)/8*S; gy=cv2.Sobel(h,cv2.CV_32F,0,1,ksize=3)/8*S
    if per: gx,gy=gx[2:-2,2:-2],gy[2:-2,2:-2]
    n=np.dstack([-gx*k,gy*k,np.ones_like(gx)]); n/=np.linalg.norm(n,axis=2,keepdims=True); return n*.5+.5
def cavity(h,S,per=False):
    c=np.ones_like(h)
    for s,w in((.08,.9),(.3,.6),(1.,.3)):
        p=int(s*S*3)+1; q=np.pad(h,p,mode='wrap' if per else 'edge'); b=blur(q,s*S)[p:-p,p:-p]
        c*=1-np.clip((b-h)/(s*1.6),0,1)*w
    return c
def mix(a,b,t): return a+(np.asarray(b,np.float32)-a)*t[...,None]
def rgb(*c): return np.array(c,np.float32)/255
def save(name,col,nrm,rough,size=1024):
    f=lambda i:cv2.resize(i.astype(np.float32),(size,size),interpolation=cv2.INTER_AREA)
    cv2.imwrite(f'out/{name}_c.png',(np.clip(f(col),0,1)*255)[...,::-1].astype(np.uint8))
    cv2.imwrite(f'out/{name}_n.png',(np.clip(f(nrm),0,1)*255)[...,::-1].astype(np.uint8))
    cv2.imwrite(f'out/{name}_r.png',(np.clip(f(rough),0,1)*255).astype(np.uint8))
