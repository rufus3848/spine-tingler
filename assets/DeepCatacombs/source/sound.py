"""FaceWake / FaceLast: made from nothing (sines, filtered noise, a synthetic stone-chamber reverb). No samples."""
import numpy as np, subprocess
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io import wavfile
SR=44100; rg=np.random.default_rng(4)
def bp(x,a,b): return sosfilt(butter(2,[a,b],"bandpass",fs=SR,output="sos"),x)
def lp(x,a): return sosfilt(butter(2,a,"lowpass",fs=SR,output="sos"),x)
def T(s): return np.arange(int(s*SR))/SR
def bowl(f,s):                                     # inharmonic, each partial a slightly detuned pair, so it beats
    t=T(s); o=np.zeros_like(t)
    for r,a,d in ((1,1,3.4),(2.71,.55,2.3),(5.15,.28,1.5),(8.43,.13,.9),(12.2,.06,.5)):
        for det in (-.0021,.0017): o+=a*np.sin(2*np.pi*f*r*(1+det)*t+rg.uniform(0,6))*np.exp(-t/d)
    return o*np.clip(t/.012,0,1)
def throat(f,s,rise,fall):                         # many voices on one vowel, sung in stone
    t=T(s); o=np.zeros_like(t)
    for k in range(9):
        ph=np.cumsum(f*(1+rg.uniform(-.007,.007)+.004*np.sin(2*np.pi*rg.uniform(3.6,5)*t+rg.uniform(0,6))))/SR; o+=2*((ph+rg.random())%1)-1
    o=o/9; v=bp(o,240,460)*1.5+bp(o,620,900)*.7+bp(o,2100,2700)*.10+lp(o,160)*.8; return v*np.clip(t/rise,0,1)**1.6*np.clip((s-t)/fall,0,1)**1.4
def grind(s,g0):                                   # stone turning on stone
    t=T(s); k=np.arange(0,s+.05,.045); n=bp(rg.normal(0,1,len(t)),120,900); return n*np.interp(t,k,np.clip(rg.normal(.35,.35,len(k)),0,1)**2)*g0*np.sin(np.pi*np.clip(t/s,0,1))**.6
def room(x,s=3.2,wet=.45):
    t=T(s); ir=lp(rg.normal(0,1,len(t))*np.exp(-t*6.9/s),2600); ir[:int(.018*SR)]=0; ir/=np.sqrt((ir**2).sum()); y=fftconvolve(x,ir); return np.concatenate([x,np.zeros(len(ir)-1)])*(1-wet)+y*wet
def mix(L,s):
    o=np.zeros(int(s*SR))
    for x,at,g in L: i=int(at*SR); n=min(len(x),len(o)-i); o[i:i+n]+=x[:n]*g
    return o
def out(x,name):
    x=x-x.mean(); x=np.tanh(x/np.abs(x).max()*1.6)*.82; n=int(1.2*SR); x[-n:]*=np.linspace(1,0,n)**2; wavfile.write(name+".wav",SR,(x*32767).astype(np.int16)); r=subprocess.run(["ffmpeg","-y","-loglevel","error","-i",name+".wav","-c:a","libvorbis","-q:a","5",name+".ogg"],capture_output=True,text=True); print(name,round(len(x)/SR,1),"s rms",round(float(np.sqrt((x**2).mean())),3),r.stderr[:200])
f=73.4
wake=mix([(grind(1.9,1.),0,.8),(np.sin(2*np.pi*36.7*T(5))*np.exp(-((T(5)-1.7)/1.0)**2),0,.9),(throat(f*2,5.2,2.4,2.2),.5,1.1),(throat(f*3.0,4.4,2.6,1.6),1.1,.35),(bowl(f*3,5.5),1.75,.42),(bowl(f*4.24,4.5),2.35,.14)],7)
out(room(wake)[:int(7.6*SR)],"FaceWake")
last=mix([(grind(3.6,1.4),0,1.1),(np.sin(2*np.pi*30*T(9)*(1-.012*T(9)))*np.exp(-((T(9)-3)/2.0)**2),0,1.3),(throat(f,8,3.4,3.2),.3,1.4),(throat(f*1.414,7,3.6,2.6),1.,.55),(throat(f*2,7,3.,2.8),1.2,.8)]+[(bowl(f*r,6),1.2+.62*k,.36+.05*k) for k,r in enumerate((2,2.83,3,4.24,1.5))]+[(bowl(f*.75,7),4.4,1.1)],11)
out(room(last,4.6,.5)[:int(12.5*SR)],"FaceLast")
