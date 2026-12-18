import numpy as np, cv2
from lib import *
N=1024; f=lambda c,o,s,g=.5:fbm(N,N,c,o,s,True,g)
ht=f(5,7,301,.6)*.8-sm(.12,.28,f(34,4,302))*.12-sm(.01,.0,np.abs(f(3,6,303)))*.08+f(90,2,304)*.12
c=rgb(130,121,103)*(1+f(4,6,305)*.55+f(60,3,306)*.35)[...,None]; c=mix(c,rgb(126,98,66),sm(.04,.34,f(3,6,307))*.35); c=mix(c,rgb(44,38,31),sm(.04,.32,f(4,6,308))*.6); c=mix(c,rgb(160,152,136),sm(.16,.32,f(5,6,309))*.35); c*=(.45+.55*cavity(ht,100,True))[...,None]
save('TombStone',c,normal(ht,100,1.,True),.86+f(4,4,310)*.2)
