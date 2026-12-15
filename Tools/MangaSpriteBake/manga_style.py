import cv2, numpy as np

def load(path):
    im = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    a = im[:,:,3]
    ys,xs = np.where(a>12)
    pad=24
    y0,y1,x0,x1 = max(ys.min()-pad,0),ys.max()+pad,max(xs.min()-pad,0),xs.max()+pad
    im = im[y0:y1,x0:x1]
    return im[:,:,:3].astype(np.float32)/255, im[:,:,3].astype(np.float32)/255


def kuwahara(img, r):
    k=r+1
    mean = cv2.blur(img,(k,k),borderType=cv2.BORDER_REFLECT)
    sq = cv2.blur(img*img,(k,k),borderType=cv2.BORDER_REFLECT)
    var = (sq-mean*mean).sum(2)
    h,w=img.shape[:2]
    best=None; bestv=None
    for dy in (-r//2, r//2):
        for dx in (-r//2, r//2):
            M=np.float32([[1,0,dx],[0,1,dy]])
            m=cv2.warpAffine(mean,M,(w,h),borderMode=cv2.BORDER_REFLECT)
            v=cv2.warpAffine(var,M,(w,h),borderMode=cv2.BORDER_REFLECT)
            if best is None: best,bestv=m,v
            else:
                sel=v<bestv
                best[sel]=m[sel]; bestv=np.minimum(v,bestv)
    return best


def luma(c): return c[...,0]*0.114+c[...,1]*0.587+c[...,2]*0.299  # BGR


def vibrance(c, amt):
    l=luma(c)[...,None]; s=(c.max(2)-c.min(2))[...,None]
    return np.clip(l+(c-l)*(1+amt*(1-s)),0,1)


def mask_edge(mask, w=2):
    m=(mask>0.5).astype(np.uint8)
    k=np.ones((2*w+1,2*w+1),np.uint8)
    return (cv2.dilate(m,k)-m).astype(np.float32)


def spray(mask, rng, radius=6):
    soft=cv2.GaussianBlur(mask,(0,0),radius*0.35)
    speck=(rng.random(mask.shape)<cv2.GaussianBlur(mask,(0,0),radius)*0.18).astype(np.float32)
    return np.clip(np.maximum(mask, soft)+speck*0.7,0,1)


def on_bg(rgb,a,bg=(0.92,0.86,0.70)):
    b=np.ones_like(rgb)*np.array(bg[::-1],np.float32)
    return rgb*a[...,None]+b*(1-a[...,None])


def label(img,text):
    img=img.copy(); cv2.rectangle(img,(0,0),(img.shape[1],40),(30,30,30),-1)
    cv2.putText(img,text,(12,28),cv2.FONT_HERSHEY_SIMPLEX,0.8,(255,255,255),2,cv2.LINE_AA); return img


def small_blobs(mask, max_area):
    n,lab,stats,_=cv2.connectedComponentsWithStats(mask.astype(np.uint8))
    keep=np.zeros(n,bool); keep[1:]=stats[1:,cv2.CC_STAT_AREA]<=max_area
    return keep[lab].astype(np.float32)


def lowfreq_noise(shape, scale, rng):
    h,w=shape; n=rng.random((h//scale+2,w//scale+2)).astype(np.float32)
    return cv2.resize(n,(w,h),interpolation=cv2.INTER_CUBIC)[:h,:w]


def broken_hatch(shadow, rng, angle=45, jitter=7, spacing=6, density=0.75):
    h,w=shadow.shape; layer=np.zeros((h,w),np.float32)
    ys,xs=np.where(shadow>0.5)
    if len(xs)==0: return layer
    dist=cv2.distanceTransform((shadow>0.5).astype(np.uint8),cv2.DIST_L2,3)
    n=int(len(xs)/(spacing*spacing)*density*2)
    idx=rng.choice(len(xs),n)
    for i in idx:
        x,y=xs[i],ys[i]
        # fewer strokes near the shadow border, more inside
        if rng.random()>min(1.0,0.25+dist[y,x]/8): continue
        a=np.deg2rad(angle+rng.normal(0,jitter/2))
        L=rng.uniform(5,18)
        dx,dy=np.cos(a)*L/2,np.sin(a)*L/2
        cv2.line(layer,(int(x-dx),int(y-dy)),(int(x+dx),int(y+dy)),float(rng.uniform(0.55,1.0)),1,cv2.LINE_AA)
    return layer*(shadow>0.5)


def spray_soft(mask, rng, radius):
    core=cv2.erode(mask,np.ones((3,3),np.uint8))
    halo=cv2.GaussianBlur(mask,(0,0),radius*0.6)
    zone=cv2.GaussianBlur(mask,(0,0),radius*1.4)
    speck=(rng.random(mask.shape)<zone*0.22).astype(np.float32)
    return np.clip(np.maximum(core,halo*0.85)+speck*0.75,0,1)


def smoothstep(e0,e1,x):
    t=np.clip((x-e0)/(e1-e0),0,1); return t*t*(3-2*t)


def soften(mask2x, sigma=1.1):
    # round off pixel steps: blur at 2x then re-threshold softly
    return smoothstep(0.35,0.65,cv2.GaussianBlur(mask2x,(0,0),sigma))


def ink_layer(rgb, inside, min_w=3.0):
    l0=luma(rgb); local=cv2.GaussianBlur(l0,(0,0),3)
    hsv=cv2.cvtColor(rgb,cv2.COLOR_BGR2HSV)
    ls=np.clip((local-l0-0.04)/0.12,0,1)*inside
    ls=np.maximum(ls,((hsv[...,2]<0.22)&inside).astype(np.float32))
    lines=(ls>0.5).astype(np.uint8)
    # minimum stroke: grow thin strokes (same rule everywhere for continuity)
    skel=cv2.ximgproc.thinning(lines*255)>0
    dist=cv2.distanceTransform(lines,cv2.DIST_L2,3)
    thin=(skel&(2*dist<min_w)&(ls>0.6)).astype(np.uint8)
    n,lab,st,_=cv2.connectedComponentsWithStats(thin,connectivity=8)
    keep=np.zeros(n,bool); keep[1:]=st[1:,cv2.CC_STAT_AREA]>=6
    grown=cv2.dilate(keep[lab].astype(np.uint8),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(3,3)))
    M=np.maximum(lines,grown)&inside.astype(np.uint8)
    # round off pixel steps at 2x
    h,w=M.shape
    M2=cv2.resize(M.astype(np.float32),(w*2,h*2),interpolation=cv2.INTER_LINEAR)
    cov=cv2.resize(soften(M2,1.2),(w,h),interpolation=cv2.INTER_AREA)
    # ink color: the line's own color pushed toward near black
    darkest=cv2.erode(rgb,np.ones((3,3),np.uint8))
    ink=darkest*0.35+np.array([0.05,0.05,0.06],np.float32)*0.65
    return cov,ink


def outer_contour(alpha, width=2):
    h,w=alpha.shape; S=2
    a2=cv2.resize(alpha,(w*S,h*S),interpolation=cv2.INTER_LINEAR)
    m=soften((a2>0.5).astype(np.float32))
    k=cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*width*S+1,2*width*S+1))
    inner=soften(cv2.erode((a2>0.5).astype(np.uint8),k).astype(np.float32))
    return cv2.resize(np.clip(m-inner,0,1),(w,h),interpolation=cv2.INTER_AREA)


def render_v4(rgb, alpha):
    rng=np.random.default_rng(7)
    inside=alpha>0.5
    cov,ink=ink_layer(rgb,inside)
    lines=(cov>0.3).astype(np.uint8)
    col8=(rgb*255).astype(np.uint8)
    col8=cv2.inpaint(col8,cv2.dilate(lines,np.ones((3,3),np.uint8)),3,cv2.INPAINT_TELEA)
    col=vibrance(kuwahara(col8.astype(np.float32)/255,3),0.25)
    l=luma(col)
    lmax=cv2.dilate(cv2.GaussianBlur(l,(0,0),2),np.ones((25,25),np.uint8))
    shadow=((l<lmax*0.86)&inside).astype(np.uint8)
    shadow=cv2.morphologyEx(shadow,cv2.MORPH_OPEN,np.ones((5,5),np.uint8))
    shadow=cv2.morphologyEx(shadow,cv2.MORPH_CLOSE,np.ones((5,5),np.uint8)).astype(np.float32)
    lit=cv2.GaussianBlur(col,(0,0),1.2)
    out=lit*(1-shadow[...,None])+lit*0.84*shadow[...,None]
    hz=broken_hatch(shadow,rng)
    out*=(1-hz*0.6)[...,None]
    edge=mask_edge(shadow,1)
    keep=(lowfreq_noise(shadow.shape,14,rng)>0.42).astype(np.float32)
    weight=0.5+0.5*lowfreq_noise(shadow.shape,9,rng)
    out*=(1-edge*keep*weight)[...,None]
    rel=l-cv2.GaussianBlur(l,(0,0),8)
    hl=((rel>0.06)&(l>0.7)&inside&(shadow<0.5)&(lines==0)).astype(np.uint8)
    hl=small_blobs(cv2.morphologyEx(hl,cv2.MORPH_OPEN,np.ones((3,3),np.uint8)),400)
    hl=spray_soft(hl,rng,4)
    out=out*(1-hl[...,None])+hl[...,None]
    # smooth, near-black ink on top
    out=out*(1-cov[...,None])+ink*cov[...,None]
    oc=outer_contour(alpha,2)[...,None]
    out=out*(1-oc)+np.array([0.04,0.04,0.05],np.float32)*oc
    return out,alpha


def recolor(col, strong=False):
    hsv=cv2.cvtColor(col,cv2.COLOR_BGR2HSV)   # H 0-360, S,V 0-1
    H,S,V=hsv[...,0],hsv[...,1],hsv[...,2]
    def band(c,w): d=np.abs(((H-c+180)%360)-180); return np.clip(1-(d-w)/12,0,1)
    skin=band(35,16)*np.clip((S-0.08)/0.1,0,1)*np.clip((0.7-S)/0.15,0,1)*(V>0.45)
    white=np.clip((0.16-S)/0.08,0,1)*np.clip((V-0.65)/0.1,0,1)
    blue=band(228,22)*np.clip((S-0.25)/0.1,0,1)
    shoes=band(35,14)*np.clip((S-0.65)/0.1,0,1)
    Hn,Sn,Vn=H.copy(),S.copy(),V.copy()
    # skin: pale peach, less yellow
    Hn=Hn*(1-skin)+24*skin; Sn=Sn*(1-skin)+S*0.6*skin; Vn=Vn*(1-skin)+np.minimum(V*1.05,0.97)*skin
    # whites: clean, very slightly cool
    Hn=Hn*(1-white)+220*white; Sn=Sn*(1-white)+0.03*white; Vn=Vn*(1-white)+np.clip(V*1.06,0,0.96)*white
    # blue: deep navy instead of electric blue
    bv=0.42 if strong else 0.62
    Hn=Hn*(1-blue)+232*blue; Sn=Sn*(1-blue)+0.72*blue; Vn=Vn*(1-blue)+V*bv*blue
    # shoes: accent kept, a bit deeper
    Vn=Vn*(1-shoes)+V*0.9*shoes; Sn=Sn*(1-shoes)+np.minimum(S*1.05,1)*shoes
    return cv2.cvtColor(np.dstack([Hn,Sn,Vn]).astype(np.float32),cv2.COLOR_HSV2BGR)



def render_persona(rgb, a):
    # Persona soft palette applied to the flattened color layer
    global kuwahara
    base=kuwahara
    kuwahara=lambda img,r: recolor(base(img,r),False)
    try:
        return render_v4(rgb,a)
    finally:
        kuwahara=base
