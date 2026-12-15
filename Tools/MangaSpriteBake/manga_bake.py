"""Bakes the manga/anime look into a stylized copy of each sprite frame.
Usage: python manga_bake.py <reference_frame.png> <out_dir> <frame1.png> [frame2.png ...]
The reference frame sets the working scale so every frame of a character matches."""
import cv2, numpy as np, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from manga_style import *

TUNED_HEIGHT=760

def bbox(alpha):
    ys,xs=np.where(alpha>12/255); pad=24
    h,w=alpha.shape
    return max(ys.min()-pad,0),min(ys.max()+pad,h),max(xs.min()-pad,0),min(xs.max()+pad,w)

ref=cv2.imread(sys.argv[1],cv2.IMREAD_UNCHANGED)
y0,y1,_,_=bbox(ref[:,:,3].astype(np.float32)/255)
scale=TUNED_HEIGHT/(y1-y0)
out_dir=sys.argv[2]; os.makedirs(out_dir,exist_ok=True)

for path in sys.argv[3:]:
    im=cv2.imread(path,cv2.IMREAD_UNCHANGED)
    rgb=im[:,:,:3].astype(np.float32)/255; a=im[:,:,3].astype(np.float32)/255
    y0,y1,x0,x1=bbox(a)
    crgb,ca=rgb[y0:y1,x0:x1],a[y0:y1,x0:x1]
    small=lambda x: cv2.resize(x,None,fx=scale,fy=scale,interpolation=cv2.INTER_AREA)
    o,_=render_persona(small(crgb),small(ca))
    o=cv2.resize(np.clip(o,0,1),(x1-x0,y1-y0),interpolation=cv2.INTER_CUBIC)
    result=rgb.copy(); result[y0:y1,x0:x1]=np.clip(o,0,1)
    outp=np.dstack([(result*255).astype(np.uint8),im[:,:,3]])  # alpha untouched: hitbox stays the same
    name=os.path.splitext(os.path.basename(path))[0]+'_Manga.png'
    cv2.imwrite(os.path.join(out_dir,name),outp)
    print('baked',name)
