"""Render the existing two portraits on the display grid. Run from the repository root."""
from pathlib import Path
import math, sys, subprocess
import cv2 as cv
import numpy as np
import imageio_ffmpeg
cv.setNumThreads(3)
W,H=2560,1440
F=30
def smooth(x):
    z=np.clip(x,0,1)
    return z*z*(3-2*z)
def ease(t,a,b):
    return smooth((t-a)/(b-a))
def blur(x,s):return cv.GaussianBlur(x,(0,0),s)
def build(day):
    name='Day' if day else 'Night'
    raw=cv.imread('films/'+name+'.png')
    art=cv.resize(raw,(W,H),interpolation=cv.INTER_LANCZOS4)
    ink=cv.cvtColor(art,cv.COLOR_BGR2GRAY).astype('float32')
    # Keep the original line centres. Broad light is restricted to the moving front.
    dark=np.maximum(0,blur(ink,2.5)-ink-1)
    fine=np.maximum(0,blur(ink,1.15)-ink-0.4)
    ridge=1-np.exp(-.037*dark-.07*fine)
    contour=cv.Canny(blur(ink,.72).astype('uint8'),32,84,L2gradient=True).astype('float32')/255
    edge=np.minimum(1,cv.max(ridge,blur(contour,.50)*.86))
    X=np.linspace(0,1,W,dtype='float32')[None,:]
    Y=np.linspace(0,1,H,dtype='float32')[:,None]
    tint=((X-.65)**2+(Y-.42)**2)*13
    base=cv.merge([np.clip(a+(-1 if day else 1)*tint,0,255).astype('uint8') for a in ((251,247,243) if day else (36,20,13))])
    amount=np.minimum(1,edge*.94+np.maximum(0,238-ink)*.00059)
    wire=np.clip(base.astype('float32')+amount[:,:,None]*np.array((-102,-153,-191) if day else (210,162,90),np.float32),0,255).astype('uint8')
    wire=cv.addWeighted(wire,.95,art,.05,0)
    dist=.8*X+.19*(1-Y)+.036*np.sin(X*6+Y*4)
    eye=np.sqrt(((X-.954)*1.778)**2+(Y-.54)**2)
    flood=eye+.028*np.sin(11*Y+7*X)
    rng=np.random.default_rng(2345)
    dots=rng.uniform(0,1,(92,5))
    def paint(t):
        lead=-.04+1.165*ease(t,0,5.1)
        wash=-.15+2.18*ease(t,5.35,10.85)
        line=smooth((lead-dist)/.066+.5)
        dye=smooth((wash-flood)/.10+.5)
        mat=cv.blendLinear(base,wire,1-line,line)
        mat=cv.blendLinear(mat,art,1-dye,dye)
        # Controlled narrow sweep, leaving crisp ink behind the wave.
        front=np.maximum(0,1-np.abs(dist-lead)/.032)**2
        crest=np.maximum(0,1-np.abs(flood-wash)/.042)**2
        gleam=np.maximum(0,1-eye/.033)**2 * math.exp(-((t-5.57)/.20)**2)
        shine=(front*.65+crest*.36)*(1-edge*.86)+gleam*.7
        if t<10.8:
            c=(21,4,-14) if day else (105,72,39)
            mat=cv.add(mat,cv.merge([shine*k for k in c]),dtype=cv.CV_8U)
        # A small, animated silver tracer and individual dust points.
        end=math.sin(math.pi*min(t/10.9,1))**1.4
        accent=(181,115,68) if day else (248,204,145)
        if t<5.4:
            for j in range(3):
                h=(t-.09*j)/4.7
                samples=np.linspace(max(0,h-.17),min(1,h),80)
                if samples[-1]<=samples[0]:continue
                x=(samples-.04)*W
                y=H*(.54+(.105+.017*j)*np.sin(samples*10-1+j*.17)*(1-samples)**.77)
                pts=np.int32(np.column_stack((x,y)))
                for k in range(0,78,3):
                    xx,yy=pts[k+1]
                    if 0<=xx<W:
                        rgb=tuple(map(int,mat[yy,xx]*(1-k/170)+np.array(accent)*k/170))
                        cv.polylines(mat,[pts[k:k+4]],False,rgb,1,cv.LINE_AA)
        for u,v,size,phase,speed in dots:
            x=int(W*u+15*math.sin(phase*6+t*.8));y=int(H*v-12*t*speed)
            if 0<=x<W and 0<=y<H:
                a=(.22+.28*size)*math.sin(t*1.25+6*phase)**2*end
                rgb=tuple(map(int,mat[y,x]*(1-a)+np.array(accent)*a))
                cv.circle(mat,(x,y),1+int(size>.74),rgb,-1,cv.LINE_AA)
        return mat
    return paint,art
def run(name):
    paint,ref=build(name=='Day')
    if 'sample' in sys.argv:
        cv.imwrite('rendered/'+name+'-sample.png',paint(5.05));return
    output='rendered/'+name+'.mp4'
    proc=subprocess.Popen([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-n','-f','rawvideo','-pix_fmt','bgr24','-s','2560x1440','-r','30','-i','-','-an','-c:v','libx264','-threads','4','-crf','13','-preset','veryfast','-pix_fmt','yuv420p','-movflags','+faststart',output],stdin=subprocess.PIPE)
    for i in range(330):
        frame=paint(i/F)
        proc.stdin.write(frame.tobytes())
        if i%60==0:print(name,i,flush=True)
    proc.stdin.close();assert proc.wait()==0
    print(name,'end delta',np.mean(cv.absdiff(frame,ref)),flush=True)
if __name__=='__main__':
    if len(sys.argv)<2 or sys.argv[1] not in ('Day','Night'):
        raise SystemExit('python3 tools/render.py Day|Night [sample]')
    Path('rendered').mkdir(exist_ok=True)
    run(sys.argv[1])
