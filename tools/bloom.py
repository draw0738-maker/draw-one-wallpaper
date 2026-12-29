"""Composite two 11-second films from the plates produced by tools/render.py."""
from pathlib import Path
import sys, subprocess, random
from math import sin, cos, pi
from functools import lru_cache
from PIL import Image as I, ImageDraw as D
import cv2 as cv
import numpy as np
import imageio_ffmpeg

src = Path('rendered')
dst = src / 'bloom'
W,H=2560,1440
F=30
S=4/3
cv.setNumThreads(2)
ff=imageio_ffmpeg.get_ffmpeg_exe()
def clamp(x):return min(1,max(0,x))
def u(a,b,t):return clamp((t-a)/(b-a))
def smooth(x):return x*x*(3-2*x)
def ease(a,b,t):return smooth(u(a,b,t))
def fade(t,a,b,c,d):return ease(a,b,t)*(1-ease(c,d,t))
def dot(d,x,y,r,col,outline=None,w=1):
    d.ellipse((round(x-r),round(y-r),round(x+r),round(y+r)),col,outline,w)
def sparkle(d,x,y,r,col):
    d.polygon([(round(x+r*i),round(y+r*j)) for i,j in [(0,-1.5),(.19,-.22),(1,0),(.19,.22),(0,1.5),(-.19,.22),(-1,0),(-.19,-.22)]],fill=col)
def put(im,l,x,y,a=1):
    if a<.002:return
    if a<.999:
        l=l.copy()
        l.putalpha(l.getchannel('A').point([round(i*clamp(a)) for i in range(256)]))
    im.paste(l,(round(x*S-l.width/2),round(y*S-l.height/2)),l)
@lru_cache(32)
def glow(r,color):
    r=round(r*S)
    y,x=np.ogrid[-r:r,-r:r];q=(x*x+y*y)/(r*r)
    f=I.new('RGBA',(2*r,2*r),color)
    f.putalpha(I.fromarray(np.uint8(255*np.maximum(0,np.exp(-5.4*q)-.005))))
    return f
# Continuous spine with increasing amplitude toward the flukes, from the original star-whale animation.
def track(p):
    return 213+1172*(p*.64+smooth(p)*.36),780+sin(p*2.9*pi)*52-177*ease(.73,.997,p)
def swimmer(im,t,n):
    p=u(.01,8.93,t)
    if not 0<p<1:return
    x,y=track(p)
    phi=t*4.48
    sc=(1-.83*ease(.790,1,p))*(.52+.48*ease(0,.19,p))*(1.065 if n else .96)
    ang=.23*cos(p*3*pi)-.92*ease(.685,.966,p)-.14*ease(.80,.96,p)
    strength=fade(p,0,.056,.948,1)
    tint=(188,239,255) if n else (38,108,177)
    # When the dark ribbon overtakes the swimmer, use the same luminous line as at night.
    if not n:
        hot=ease(6.24,7.21,t)
        tint=tuple(round(c+(e-c)*hot) for c,e in zip(tint,(197,241,255)))
    G=4
    def turn(i,j):
        yy=j+sin(phi+i/48)*.263*max(0,-i+30)
        return round(G*(200+sc*(i*cos(ang)-yy*sin(ang)))),round(G*(158+sc*(i*sin(ang)+yy*cos(ang))))
    def curve(*segments):
        pts=[];x0,y0=segments[0]
        for bx,by,cx,cy,dx,dy in segments[1:]:
            for h in range(26):
                k=h/26;l=1-k
                pts.append(turn(l*l*l*x0+3*l*l*k*bx+3*l*k*k*cx+k*k*k*dx,l*l*l*y0+3*l*l*k*by+3*l*k*k*cy+k*k*k*dy))
            x0,y0=dx,dy
        return pts+[turn(x0,y0)]
    body=curve((97,9),(100,-27,63,-42,29,-35),(-27,-26,-51,29,-97,2),(-118,2,-99,39,-48,32),(3,23,83,69,97,9))
    flukes=curve((-93,6),(-128,2,-124,-24,-153,-28),(-131,-45,-100,-31,-93,-3),(-83,-30,-68,-30,-62,-31),(-70,-22,-68,-5,-93,6))
    v=sin(phi)*14
    fin=curve((20,18),(9,40+v,-25,44+v,-42,46+v),(-8,24+v,1,9,20,18))
    a=I.new('RGBA',(400*G,316*G));d=D.Draw(a)
    col=(*tint,246)
    width=round(4+3.5*sc)
    if not n and t>4.25:
        stroke=round(230*ease(4.25,5.16,t))
        for shape in [flukes,body,fin]:
            d.line(shape,(248,253,255,stroke),width+8,joint='curve')
    for shape in [flukes,body,fin]:
        d.polygon(shape,fill=(88,174,242,52 if n else 45))
        d.line(shape,col,width,joint='curve')
    d.line(curve((94,7),(85,26,70,31,37,34)),col,width)
    dot(d,*turn(64,-8),max(1,3.7*sc)*G,'#fffdf0' if n else '#1262b0')
    for j in range(5):
        q=(t*.85+j/5)%1
        tx,ty=turn(45+sin(j*4)*q*33,-38-50*q)
        dot(d,tx,ty,G*(4+1.5*(j%2))*(1-q)*sc,(*tint,round(90*(1-q))),(*tint,round(246*(1-q))),4)
    for i,j in [(97,9),(20,18),(-42,46+v),(-153,-28),(-62,-31),(-63,13)]:
        sparkle(d,*turn(i,j),4.8*G*sc,'#fff7d0' if n else '#fffef5')
    put(im,glow(160,'#349cff' if n else '#fff'),x,y,.39*strength)
    # The tail sheds progressively lighter flecks. Geometry follows the trailing arc.
    trail=I.new('RGBA',(1100,600));sd=D.Draw(trail)
    for j in range(59):
        q=p-.0035*j
        if q<0:continue
        xx,yy=track(q)
        xx=800+2*(xx-x-121*sc)
        yy=300+2*(yy-y+sin(j*4.6+t*5.50)*(4+j*.55))
        r=(1-j/61)**.72*8
        if j%6==0:sparkle(sd,xx,yy,r*2,(*tint,221))
        else:dot(sd,xx,yy,r*.64,(*tint,201))
    put(im,trail.resize((733,400),I.Resampling.LANCZOS),x-125,y,strength)
    put(im,a.resize((533,421),I.Resampling.LANCZOS),x,y,strength)
def sparkleField(im,t,n):
    strength=fade(t,0,.72,9.7,10.92)
    if strength<.001:return
    d=D.Draw(im,'RGBA')
    rnd=random.Random(46 if n else 15)
    for j in range(107 if n else 65):
        x,y=rnd.random()*1920,rnd.random()*1080
        r=rnd.uniform(1.8,7.1)
        p=t/rnd.uniform(3.9,8.6)+rnd.random()
        c=rnd.choice([(255,255,255),(255,220,147),(165,220,255)] if n else [(255,255,255),(93,152,222),(255,255,255)])
        x+=cos(p*6.28+j)*12;y+=90*(.5-p%1)
        k=sin(pi*p)**2*strength
        if k<.02:continue
        if r<4:dot(d,x*S,y*S,r*.58*S,(*c,round(k*211)))
        else:sparkle(d,x*S,y*S,r*(.4+.6*k)*S,(*c,round(k*234)))
    # Stray bubbles rising from the current after the flukes pass.
    for j in range(27):
        p=(t-rnd.uniform(-1,7))/rnd.uniform(2.7,5.0)
        x=rnd.uniform(280,1230)+cos(p*4+j*3.1)*26
        y=rnd.uniform(745,1040)-p*536
        r=rnd.uniform(3.2,10.5)*S*(.68+.28*p)
        if not 0<p<1:continue
        k=sin(pi*p)**1.7*strength
        c=(170,223,255) if n else (110,169,222)
        dot(d,x*S,y*S,r,(*c,round(k*17)),(*c,round(k*121)),2)
        dot(d,x*S-r*.38,y*S-r*.37,r*.19,(255,255,255,round(k*182)))
def tinsel(im,t,n):
    for when,x,y,r,dur in [(5.52,1424,298,16,1.11),(6.18,1313,377,21,1.21),(6.95,1387,492,14,.97),(7.35,1385,544,14,.99),(7.68,1310,668,13,.99),(8.02,1294,752,12,.94),(8.71,1384,612,24,1.32),(9.27,1417,298,16,1.12),(9.87,1818,566,11,1.09)]:
        k=sin(pi*u(when-dur/2,when+dur/2,t))**2
        if k<.001:continue
        angle=(.41 if x==1818 else 1)
        put(im,glow(108,'#8ee6ff' if n else '#b0ddff'),x,y,.76*k*angle)
        put(im,glow(55,'#fff7d5' if n else '#fffdf1'),x,y,.68*k*angle)
        small=I.new('RGBA',(260,260))
        sparkle(D.Draw(small),130,130,r*3*k**.67,(255,253,226,round(255*min(1,2*k))))
        put(im,small.resize((116,116),I.Resampling.LANCZOS),x,y)
def step(z):
    a=np.clip(z,0.,1.)
    return a*a*(3.-2.*a)
def resize(im,dims):return cv.resize(im,dims,interpolation=cv.INTER_LINEAR)
def blend(a,b,alpha):
    weight=resize(alpha,(W,H))
    return cv.blendLinear(a,b,1-weight,weight)
def frames(name):
    # Use only the base, finished ink and original portrait from the intermediate film.
    cap=cv.VideoCapture(str(src/(name+'.mp4')))
    out=[]
    for i in range(330):
        if not cap.grab():
            raise ValueError(f'Expected 330 frames in rendered/{name}.mp4. Run tools/render.py {name} first.')
        if i in [0,159,329]:out.append(cap.retrieve()[1])
    cap.release()
    return out
class Bloom:
    def __init__(self,name):
        self.n=name=='Night'
        self.base,self.wire,self.art=frames(name)
        # All fields live in painting coordinates, independent of the output or host frame.
        w,h=960,540
        y,x=np.mgrid[0:h,0:w].astype('float32')*2
        rng=np.random.default_rng(8349)
        def noise(d):
            return cv.resize(rng.standard_normal((d,round(d*16/9))).astype('float32'),(w,h),interpolation=cv.INTER_CUBIC)
        def gray(im):
            return cv.cvtColor(cv.resize(im,(w,h),interpolation=cv.INTER_AREA),cv.COLOR_BGR2GRAY).astype('float32')
        # Hand-shaped fields follow the strands, the fin's arc and the curving pendant chain.
        hair=x+.32*(y-430)+61*np.sin(.007*y+.0017*x)
        fan=hair+np.sin(hair*.068)*7
        grain=noise(10)*.076+noise(32)*.045+noise(92)*.021
        fiber=(np.sin(.061*fan+.001*y)+np.sin(.124*fan-.003*y)+.5*np.cos(.265*hair))*.075
        mode=step((y-280)/260)*step((1570-x)/570)+step((x-1500)/260)*step((480-y)/200)
        fiber*=mode
        line=gray(self.wire);color=gray(self.art)
        grooves=np.abs(line-cv.GaussianBlur(line,(0,0),3))
        ink=np.minimum(grooves/55,1)
        pigment=np.minimum(np.abs(color-line)/105,1)
        # Each family has several independent starts. Sum overlapping static influences,
        # avoiding a hard minimum or a visible threshold advancing over the whole canvas.
        def influence(cx,cy,wx,wy,tilt=0,bend=0):
            v=(y-cy)/wy
            u=(x-cx)/wx + tilt*v + bend*np.sin(2.2*v)
            return np.exp(-.5*(u*u+v*v))
        fin=influence(715,426,220,108,-.68,.19)
        ribbon=influence(1010,389,206,78,1.1,.13)
        brow=influence(1839,523,190,105,.44,.08)
        tail=influence(710,873,207,194,.85,-.15)
        petal=influence(1376,358,154,123,-.36,.16)
        thread=influence(1372,627,106,191,.36,-.06)
        curl=influence(972,789,139,221,.92,-.19)
        fringe=influence(1673,176,154,188,.31,.1)
        bow=influence(1360,161,242,105,.35,-.03)
        lower=influence(1170,990,201,191,.48,-.27)
        loose=influence(1680,853,166,210,-.34,.13)
        waist=influence(1230,651,181,207,.35,.09)
        # A fine underdrawing is already on paper in frame zero. Edges lead the washes.
        opening=(1.4*fin+1.22*tail+1.26*brow+.70*petal+.32*fringe+.46*loose+.27*curl+.39*thread)
        drifts=.18*np.sin(.009*hair)+.09*np.sin(.018*hair+.004*y)
        self.inkTime=(2.07-1.99*np.tanh(opening*1.23)-.34*ink+
                      drifts+fiber+grain+.096*np.sin(y*.022-x*.014))
        self.inkWidth=(1.83-.75*ink+.21*np.cos(.012*y-.002*x)).astype('float32')
        self.ghost=.13+.13*ink+.11*step(opening)
        # As the whale follows the ink, several color accents bloom slightly ahead of it.
        # Peak arrivals are spread across the hair, fin, eye, pendant and bow.
        self.washTime=(7.82 - .46*brow - .72*petal - .30*bow - .29*thread
                    - .49*lower - .64*curl - .30*fin - .38*loose - .09*ribbon
                    - .30*fringe - .22*waist + .30*pigment
                    -1.84*np.tanh(.96*brow+.75*petal+.29*tail+.31*curl+.26*fringe)
                    -.26*ink + .77*drifts+grain*.87+fiber*1.25)
        self.washWidth=(3.66+.63*pigment-.4*ink+.36*np.cos(.014*y+.001*x)).astype('float32')
        self.accent=(.67*petal+.92*brow+.34*bow+.29*tail+.26*thread)
        self.contour=step((np.abs(line-gray(self.base))-19.)/24.)
        self.chromatic=step((x-420.)/810.)*.87+.13
        self.inkTime=self.inkTime.astype('float32')
        self.washTime=self.washTime.astype('float32')
        if self.n:
            # Gentle, fixed feathery illumination; never whiten dark ink.
            self.boost=np.interp(np.arange(256),[0,16,32,70,115,160,225,255],[0,18,39,98,151,193,236,255])
    def frame(self,i):
        if i==329:return self.art.copy()
        t=i/F
        if t<3.78:
            front=step(.5+(t-self.inkTime)/self.inkWidth)
            field=step((t+.69)/4.19)
            a=self.ghost+(1-self.ghost)*(.80*front+.20*field)
            if self.n:
                # Flat deep blue evolves together. Only the fine ink should travel.
                base=.22+.78*field
                a=base+(a-base)*self.contour
            b=blend(self.base,self.wire,a)
        else:b=self.wire
        if t>2.84:
            dust=step((t-2.84)/4.1)
            detail=step(.5+(t-self.washTime)/self.washWidth)
            low=step((t-3.13)/6.4)
            combine=.71*detail+.29*low
            # Ensure absolutely continuous first and last contributions.
            accent=np.minimum(self.accent,1)*.14*dust
            pigment=(accent+(1-accent)*combine)*step((t-2.84)/1.43)
            if self.n:
                deep=step((t-4.2)/5.82)
                pigment=deep+(pigment-deep)*self.chromatic
            blendOut=step((t-8.51)/1.99)
            b=blend(b,self.art,pigment+(1-pigment)*blendOut)
        if self.n:
            k=fade(t,-1.1,2.15,8.16,10.9)
            a=np.arange(256)
            b=cv.LUT(b,np.rint(a+k*(self.boost-a)).astype(np.uint8))
        im=I.fromarray(cv.cvtColor(b,cv.COLOR_BGR2RGB))
        sparkleField(im,t,self.n)
        swimmer(im,t,self.n)
        tinsel(im,t,self.n)
        return cv.cvtColor(np.asarray(im),cv.COLOR_RGB2BGR)
def encode(name):
    film=Bloom(name)
    cmd=[ff,'-loglevel','error','-n','-f','rawvideo','-s','2560x1440','-pix_fmt','bgr24','-r','30','-i','-','-an','-vf','scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-c:v','libx264','-profile:v','high','-level','5.0','-crf','13','-threads','3','-preset','veryfast','-video_track_timescale','30000','-movflags','+faststart',str(dst/(name+'.mp4'))]
    with subprocess.Popen(cmd,stdin=subprocess.PIPE) as proc:
        for i in range(330):
            if proc.stdin.write(memoryview(film.frame(i))) != W*H*3:
                raise IOError('Short write to encoder')
            if i%60==0: print(name,i,flush=True)
        proc.stdin.close()
        if proc.wait()!=0: raise RuntimeError('Encoder failed')
    print('OK',name,flush=True)

if __name__ == '__main__':
    if len(sys.argv) != 2 or sys.argv[1] not in ('Day', 'Night'):
        raise SystemExit('python3 tools/bloom.py Day|Night')
    dst.mkdir(parents=True, exist_ok=True)
    encode(sys.argv[1])
