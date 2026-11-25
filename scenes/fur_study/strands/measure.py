"""uv run --no-project --with pillow --with numpy --with scipy measure.py ROUND

Use the harness's lossless input identified by its complete source hash.
All boxes are native-resolution 40 x 40. Blur is Gaussian sigma 3 pixels.
"""
import hashlib
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

HERE = Path(__file__).resolve().parent
BASE = Path.home()/'git/loft/out/meta'
BOX = {'ball':(398,255), 'otter':(420,305), 'photo':(546,375)}

def raw(folder, scene):
    h = hashlib.sha256(scene.read_bytes())
    for f in sorted(folder.glob('*.loft')):
        if '\nschedule ' not in f.read_text():
            h.update(f.read_bytes())
    return BASE/'fur/work'/f'{scene.stem}-{h.hexdigest()[:12]}'

def pixels(path):
    return np.asarray(Image.open(path).convert('RGB'),dtype=float)/255

def scores(im, subject, mask):
    y = im @ [0.2126,0.7152,0.0722]
    x0,y0 = BOX[subject]
    contrast = (y-ndi.gaussian_filter(y,3))[y0:y0+40,x0:x0+40].std()
    bright, n = ndi.label((y>.8)&mask, structure=np.ones((3,3)))
    largest = int(np.bincount(bright.ravel())[1:].max()) if n else 0
    # Crofton perimeter on the filled main outline. Exclude detached sparkles and interior gaps.
    ids,n = ndi.label(mask, structure=np.ones((3,3)))
    m = ndi.binary_fill_holes(ids == 1+np.argmax(np.bincount(ids.ravel())[1:]))
    m = np.pad(m,1)
    count = lambda a,b: np.count_nonzero(a!=b)
    perimeter = np.pi/8*(count(m[1:],m[:-1])+count(m[:,1:],m[:,:-1])+
                   (count(m[1:,1:],m[:-1,:-1])+count(m[1:,:-1],m[:-1,1:]))/np.sqrt(2))
    return dict(fine=float(contrast),bright=largest,perimeter=float(perimeter))

def measure(rnd):
    folder = HERE/'rounds'/rnd
    photo = pixels(BASE/'refs/otter/05.jpg')
    ref = scores(photo,'photo',np.ones(photo.shape[:2],bool))['fine']
    result = {'photo':ref}
    for f in sorted(folder.glob('*.loft')):
        src=f.read_text()
        if '\nschedule ' not in src or f.stem.startswith('z_'): continue
        d=raw(folder,f)
        subject='otter' if 'kind Otter ' in src else 'ball'
        captured=(d/'frame_000.png').is_file()
        if captured:
            im=pixels(d/'frame_000.png')
        elif src.split('\n',1)[1] == (HERE/'start'/(subject+'.loft')).read_text().split('\n',1)[1]:
            # Exact unchanged fixture; report no timing for a refused frame.
            key={'ball':'ball-5ce776aa655d','otter':'otter-4ed9aa853fe2'}[subject]
            im=pixels(BASE/'fur/work'/key/'frame_000.png')
        else: continue
        mask_dir = folder.parent/(rnd+'-masks')
        matched = mask_dir/f.name
        if (folder/('z_'+f.name)).exists():
            mask_dir=folder
            matched=folder/('z_'+f.name)
        whiskers=None
        if matched.exists() and (raw(mask_dir,matched)/'frame_000.png').exists():
            matte=pixels(raw(mask_dir,matched)/'frame_000.png')
            mask=(matte[:,:,0] > 0.25) & (matte[:,:,1] < 0.02)
            whiskers=(matte[:,:,1]>0.25)&(matte[:,:,0]<0.02)
        else:
            # For previews only. The final comparison uses material-ID renders.
            mask=im[:,:,0]>im[:,:,2]
            horizon=im[133:140]
            mask[133:140] &= ~((abs(horizon[:,:,0]-160/255)<3/255)&(abs(horizon[:,:,1]-151/255)<3/255)&(abs(horizon[:,:,2]-131/255)<3/255))
        out=scores(im,subject,mask)
        if whiskers is not None and subject=='otter':
            out['coat_bright']=out['bright']
            out['bright']=scores(im,subject,mask|whiskers)['bright']
        out['ratio']=out['fine']/ref
        out['gpu_ms']=json.loads((d/'timing.json').read_text())['frame_gpu_p95_ms'] if captured else None
        result[f.stem]=out
    return result

if __name__=='__main__':
    print(json.dumps(measure(sys.argv[1]),indent=2))
