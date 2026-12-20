"""The "don't move" whisper: a British male voice (piper, en_GB-northern_english_male-medium, from the sherpa-onnx releases)
with the voice taken out and only the breath left (pyworld), three copies a moment apart and its own echo arriving first."""
import numpy as np, soundfile as sf, glob, wave, pyworld as pw, json, shutil, os
from scipy.signal import butter,sosfilt,resample_poly
from piper import PiperVoice, SynthesisConfig
rng=np.random.default_rng(4)
def say(d,text,ls,name):
    m=glob.glob(d+'/*.onnx')[0]; v=PiperVoice.load(m)
    with wave.open(name,'wb') as w: v.synthesize_wav(text,w,syn_config=SynthesisConfig(length_scale=ls,noise_scale=.5,noise_w_scale=.6))
    x,fs=sf.read(name); return x.astype(float),fs
def whisper(x,fs,formant=0.93,stretch=1.0):
    # WORLD: keep the mouth (spectral envelope), throw away the voice (all excitation is breath)
    f0,t=pw.harvest(x,fs); sp=pw.cheaptrick(x,f0,t,fs); n=sp.shape[1]
    fr=np.linspace(0,fs/2,n)
    sp=np.array([np.interp(fr/formant,fr,s) for s in sp])
    tilt=np.ones(n)*1.0; tilt*= (np.clip(fr,80,None)/1000)**1.15            # a whisper has no low end: 6 dB/oct up
    tilt[fr<250]*=(fr[fr<250]/250)**2
    sp=sp*tilt**1.0+1e-14
    y=pw.synthesize(np.zeros_like(f0),sp,np.ones_like(sp),fs,5.0*stretch)
    return y/np.abs(y).max()
from scipy.signal import fftconvolve
N='vits-piper-en_GB-northern_english_male-medium'; fs0=22050; fs=44100
def voice(ls,form,gate=True):
    x,_=say(N,"Don't... move.",ls,'t.wav'); return resample_poly(whisper(x,fs0,form),2,1)
a=voice(1.75,.90); b=voice(1.75,.74); c=voice(1.9,1.06)
def rms(x): return np.sqrt(np.mean(x**2))
for v in (a,b,c): v/=rms(v)
L=int(fs*4.2); out=np.zeros((L,2)); lead=int(.55*fs)
def put(v,at,l,r,g):
    n=min(len(v),L-at); out[at:at+n,0]+=v[:n]*l*g; out[at:at+n,1]+=v[:n]*r*g
# reversed echo: the whisper arrives before itself
t=np.arange(int(.9*fs))/fs; ir=rng.standard_normal((len(t),2))*np.exp(-t*5.5)[:,None]
for ch in (0,1):
    w=fftconvolve(a[::-1],ir[:,ch])[::-1]; w/=rms(w); s=len(w)-len(a); seg=w[max(0,s-lead):]; n=min(len(seg),L)
    out[:n,ch]+=seg[:n]*.28*np.clip(np.arange(n)/(lead*.8),0,1)
put(a,lead,1,.72,1); put(b,lead+int(.035*fs),.6,1,.75); put(c,lead+int(.21*fs),.15,.8,.3)
e=len(a)+lead
out=np.tanh(out/np.percentile(np.abs(out),99.7)*1.15)
sos=butter(2,16000,fs=fs,output='sos'); out=sosfilt(sos,out,axis=0)
end=min(L,e+int(.8*fs)); out=out[:end]; out[-int(.5*fs):]*=np.linspace(1,0,int(.5*fs))[:,None]**2
out*=.89/np.abs(out).max(); sf.write('WatcherWhisper.wav',out,fs); sf.write('WatcherWhisper.ogg',out,fs,format='OGG',subtype='VORBIS')
env=[round(float(rms(out[i:i+fs//10])),2) for i in range(0,len(out),fs//10)]; print(len(out)/fs,env)
