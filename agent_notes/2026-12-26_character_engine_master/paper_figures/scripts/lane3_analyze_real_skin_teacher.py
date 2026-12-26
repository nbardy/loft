"""R4 offline teacher. Run with the CPU command in REPORT.md. No renderer or texture export."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image, __version__ as pillow_version
import scipy
from scipy import ndimage, spatial

from freckles import measure

OUT = Path(__file__).resolve().parent
ROOT = OUT.parents[2]
TABLES = OUT / 'tables'
REF = 'out/reference_board/ref_'
STUDIO = 'out/aaa_face_sprint/renders/'
CU = 'out/aaa_hero_unified/renders/'
FIT = ROOT/'out/gnm_frontier_12/exp11_materials/bioskin_fit.json'
PARAMS = json.loads(FIT.read_text())['fit_params']
LUMA = np.array([.2126, .7152, .0722])
# (source, size, projected px/mm, basis). The two camera families use different presets.
FILES = {
    'fair': (REF+'human_fair_beard_smile.jpg', (1280,1600), np.hypot(229,28)/63, '229,-28 pupil delta / 63 mm'),
    'dark': (REF+'human_dark_skin.jpg', (1280,960), np.hypot(161,1)/63, '161,1 pupil delta / 63 mm'),
    'mono': (REF+'human_freckles_unsplash.jpg', (1280,1811), 14., 'obscured iris ~165 px / 11.8 mm, rounded'),
    'beard': (REF+'human_beard_unsplash.jpg', (1280,853), 1.1, 'oblique iris ~13 px / 11.8 mm, rounded'),
    'weta': (REF+'weta_trolls.jpg', (1280,1707), 1.6, '240 px projected head remapped to 150 mm design width'),
    'fair_studio': (STUDIO+'human_fair_studio.webp', (1024,1024), 3.444, 'portrait eye plane'),
    'dark_studio': (STUDIO+'human_dark_studio.webp', (1024,1024), 3.444, 'portrait eye plane'),
    'orc': (STUDIO+'orc_hero_studio.webp', (1024,1024), 3.444, 'portrait eye plane approximation'),
    'fair_cu': (CU+'cu_human_eye.webp', (1024,1024), 11.08, 'CU fair eye plane'),
    'dark_cu': (CU+'cu_dark_eye_hair.webp', (1024,1024), 6.98, 'CU dark eye plane'),
    'fair_2k': (CU+'_2k/cu_human_eye.webp', (2048,2048), 22.16, 'same CU fair, before 2x box'),
}
# Paired window dimensions in projected mm. Centers in native pixels, viewer left/right.
ZONES = {
    'forehead': (54,30), 'bridge': (10,16), 'tip': (12,8),
    'cheek': (20,18), 'cheek_left': (20,18), 'under_eye': (17,6.4),
    'upper_lip': (12,2.4), 'lower_lip': (12,4), 'jaw': (18,21),
}
CENTERS = {
    'fair': [(609,380),(608,582),(612,649),(794,626),(489,657),(750,550),(643,775),(641,833),(819,737)],
    'dark': [(645,287),(650,437),(651,491),(732,473),(564,471),(729,424),(646,570),(646,589),(754,528)],
    'studio': [(451,286),(410,467),(387,547),(552,521),(315,518),(535,467),(414,642),(414,721),(606,657)],
    'fair_cu': [(442,116),(147,486),(105,857),(578,774),None,(535,612)],
    'dark_cu': [(366,310),(283,593),(235,798),(533,748),(96,732),(534,645)],
}
BANDS = {'macro': (10,25), 'meso': (2,10), 'crease': (.5,2), 'pore': (.15,.5)}
FOLDS = {'fold': (1,15), 'broad': (5,15), 'ridge': (2,5), 'crag': (1,2)}
OPTICAL = ('forehead','bridge','tip','cheek','cheek_left')
RADIAL = np.geomspace(1/25, 1/.15, 37)
PITCH = 2.5


def windows():
    for tone in ('fair','dark'):
        for tag in ('studio','cu'):
            for z, a, b in zip(ZONES, CENTERS[tone], CENTERS[tag if tag=='studio' else tone+'_cu']):
                if b is None:
                    continue
                size = ZONES[z]
                if tag == 'cu' and z == 'forehead':
                    size = (46,13) if tone=='fair' else (54,17)
                yield tone+'_'+tag, z, size, tone, a, tone+'_'+tag, b
    for tag, k in (('fair_cu',1),('fair_2k',2)):
        # Deliberately separate the hairy freckle field and smoother medial control.
        yield 'mono_'+tag, 'upper_cheek', (20,20), 'mono', (420,564), tag, (534*k,733*k)
        yield 'mono_'+tag, 'inner_cheek', (7,6), 'mono', (442,665), tag, (527*k,774*k)
    for tone in ('fair','dark'):
        yield 'beard_'+tone, 'jaw', (26,30), 'beard', (567,211), tone+'_studio', (606,657)
        yield 'beard_'+tone, 'cheek', (18,16), 'beard', (578,182), tone+'_studio', (316,518)
    yield 'weta_orc','forehead',(54,40),'weta',(484,603),'orc',(449,262)
    yield 'weta_orc','cheek',(17,14),'weta',(550,746),'orc',(291,535)
    # Extra hide sites are descriptive. No implied Orc arm or neck correspondence.
    yield 'weta_hide','neck',(76,60),'weta',(706,576),None,None
    yield 'weta_hide','arm',(60,42),'weta',(941,635),None,None


def read_sources():
    images, info = {}, {}
    for key,(path, size, pitch, basis) in FILES.items():
        fp = ROOT/path
        with Image.open(fp) as im:
            if im.size != size or im.getexif().get(274,1) != 1:
                raise ValueError('Recalibrate crop coordinates for '+path)
            images[key] = im.convert('RGB')
            info[key] = dict(path=path, sha256=hashlib.sha256(fp.read_bytes()).hexdigest(),
                             mode=im.mode, size=size, px_per_mm=pitch, basis=basis,
                             icc_present=bool(im.info.get('icc_profile')))
    return images, info


def crop(images, src, center, mm, scale=1.):
    w, h = np.rint(np.array(mm)*FILES[src][2]*scale).astype(int)
    x, y = center[0]-w//2, center[1]-h//2
    box = tuple(map(int, (x,y,x+w,y+h)))
    if x<0 or y<0 or x+w>images[src].width or y+h>images[src].height or min(h,w)<5:
        raise ValueError((src,box))
    raw = images[src].crop(box)
    c = np.asarray(raw, float)/255.
    rgb = np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4)
    return raw, rgb, dict(source=src, xyxy=box, mean_Y=(rgb@LUMA).mean(),
                          clip_fraction=((c==0)|(c==1)).any(axis=2).mean())


def area(y, size, rate):
    """Exact fractional area coverage per output pixel. Never increase sampling."""
    a = y
    for axis, length in enumerate(size[::-1]):
        n, m = a.shape[axis], round(length*rate)
        if m>n:
            raise ValueError('Attempted super-resolution')
        edges = np.linspace(0,n,m+1)
        weights = np.diff(np.clip(edges[:,None]-np.arange(n),0,1),axis=0)*m/n
        a = np.moveaxis(weights @ np.moveaxis(a,axis,0),0,axis)
    return a


def power(y, *, fractional=True):
    h,w = y.shape
    yy,xx = np.mgrid[:h,:w]
    win = np.outer(np.hanning(h),np.hanning(w))
    t = win**2
    t /= t.sum()
    xx, yy = xx-(w-1)/2, yy-(h-1)/2
    z = y/(t*y).sum()-1 if fractional else y.copy()
    # Odd grid axes are orthogonal under the separable squared Hann window.
    z -= (t*z).sum()
    for v in (xx,yy):
        z -= v*((v*t*z).sum()/(v*t*v).sum())
    tapered = z*np.sqrt(t)
    p = np.fft.fftshift(abs(np.fft.fft2(tapered))**2)/y.size
    error = abs(p.sum()-(tapered**2).sum())
    if error > 2e-12*max(1,p.sum()):
        raise ArithmeticError('Parseval mismatch')
    return p


def grid(fields, mm):
    # Matching *integer* signed Fourier modes on a common extent avoids interpolation
    # and includes neither unilateral even-size Nyquist samples nor aliased corners.
    ky,kx = np.min([(np.array(p.shape)-1)//2 for p in fields],axis=0)
    yy,xx = np.mgrid[-ky:ky+1,-kx:kx+1]
    fx,fy = xx/mm[0], yy/mm[1]
    f = np.hypot(fx,fy)
    theta = np.arctan2(fy,fx) % np.pi
    powers = [p[yy+p.shape[0]//2,xx+p.shape[1]//2] for p in fields]
    return f,theta,1/min(mm),min(kx/mm[0],ky/mm[1]),powers


def rings(f,p,edges):
    # The last interval also excludes its right boundary, just like the band integral.
    i = np.searchsorted(edges, f,side='right')-1
    good = (i>=0)&(i<len(edges)-1)
    n = np.bincount(i[good],minlength=len(edges)-1)
    values = np.bincount(i[good],p[good],minlength=len(edges)-1)
    return np.divide(values,n,out=np.full_like(values,np.nan),where=n>0), n


def spectrum(f,theta,p,lo,hi,mm):
    e = p.sum()
    edges = np.geomspace(lo,hi,7)
    avg,n = rings(f,p,edges)
    ff,_ = rings(f,f,edges)
    ok = (n>=4)&(avg>0)
    beta = np.polyfit(np.log(ff[ok]),np.log(avg[ok]),1)[0] if ok.sum()>=3 else None
    direction = np.floor(theta*6/np.pi+.5).astype(int)%6
    n_dir = np.bincount(direction,minlength=6)
    sums = np.bincount(direction,p,minlength=6)
    axial = (p*np.exp(2j*theta)).sum()/e
    return dict(energy=e, slope=beta, A2=abs(axial), normal_deg=np.rad2deg(np.angle(axial)/2)%180,
                dir_density=[a*mm[0]*mm[1]/b if b else None for a,b in zip(sums,n_dir)])


def db(x,y):
    return 10*np.log10(x/y)


def analyze(fields,mm,bands):
    f,theta,low,high,pp = grid(fields,mm)
    result, curves = {}, []
    for p in pp:
        m = (f>=low)&(f<=high)
        v,n = rings(f[m],p[m]*mm[0]*mm[1],RADIAL)
        curves.append([a if count else None for a,count in zip(v,n)])
    for key,(short,long) in bands.items():
        lo,hi = max(low,1/long),min(high,1/short)
        mask = (f>=lo)&(f<=high)&(f<1/short)
        nmodes = int(mask.sum()//2)
        if lo>=hi or nmodes<3:
            result[key] = dict(status='unresolved',modes=nmodes)
            continue
        status = 'full' if low<=1/long and high>=1/short else 'partial'
        entry = dict(status=status,mm=[1/hi,1/lo],modes=nmodes)
        for k,p in zip(('photo','loft'),pp):
            entry[k] = spectrum(f[mask],theta[mask],p[mask],lo,np.nextafter(hi,np.inf),mm)
        if len(pp)==2:
            entry['gap_db'] = db(entry['photo']['energy'],entry['loft']['energy'])
            entry['contrast_gain'] = 10**(entry['gap_db']/20)
        result[key] = entry
    return result,curves


def instrument_checks():
    yy,xx=np.mgrid[:160,:160]
    z=1+.1*np.cos(2*np.pi*xx/16)
    p=power(z)
    test,_=analyze([p,power(4*z)], (40,40),BANDS)
    a=test['meso']
    assert abs(a['photo']['energy']-.005)<1e-6 and abs(a['gap_db'])<1e-10
    assert a['photo']['A2']>.98 and test['pore']['status']=='unresolved'
    low = power(z[::2,::2])
    pair,_=analyze([low,p],(40,40),BANDS)
    assert abs(pair['meso']['gap_db'])<.01
    assert np.allclose(area(z,(40,40),2).mean(),z.mean())
    return dict(tone_4mm_energy=a['photo']['energy'], expected=.005, exposure_gap_db=a['gap_db'],
                pitch_gap_db=pair['meso']['gap_db'], A2=a['photo']['A2'])


def proxy(y,mm,sigma):
    scale = np.array(y.shape)/mm[::-1]
    return y/ndimage.gaussian_filter(y,scale*sigma,mode='reflect')-1


def describe(values):
    def skew(x):
        return np.mean(((x-x.mean())/x.std())**3) if x.std()>0 else None
    v=np.maximum(values,0)
    return dict(S_over_D_p99=np.quantile(v,.99), signed_skew=skew(values),
                positive_skew=skew(v), area_gt_20pct=(v>.20).mean(),
                rms=np.mean(values**2)**.5)


def optical(patches):
    hist_edges=np.arange(-.50,.50001,.025)
    out={}
    for name,group in patches.items():
        out[name]={}
        for side in ('photo','loft'):
            all_scales={}
            for sigma in (.75,1.5,3.):
                zones={}
                pool=[]
                for z in OPTICAL:
                    mm=ZONES[z]
                    rgb=group[z][side]
                    # Luminance histograms are equal-zone mixtures on the same physical raster.
                    y=area(rgb@LUMA,mm,PITCH)
                    r=proxy(y,mm,sigma)
                    zones[z]=describe(r)
                    pool.append(np.quantile(r,(np.arange(1000)+.5)/1000))
                    if sigma==1.5:
                        chroma=(rgb.max(2)-rgb.min(2))/np.maximum(rgb.max(2),1e-6)
                        c=area(chroma,mm,PITCH)
                        zones[z]['desaturation_top1']=np.median(c)-np.median(c[r>=np.quantile(r,.99)])
                        clip=area(((rgb==0)|(rgb==1)).any(axis=2).astype(float),mm,PITCH)
                        zones[z]['p99_omit_clipped']=np.percentile(r[clip==0],99)
                x=np.concatenate(pool)
                all_scales[str(sigma)]=describe(x)
                if sigma==1.5:
                    summary=describe(x)
                    summary['mass'] = np.histogram(x.clip(hist_edges[0],hist_edges[-1]),hist_edges)[0]/len(x)
                    summary['zones']=zones
            out[name][side]=dict(**summary,by_sigma_mm=all_scales)
        out[name]['gain']=out[name]['photo']['S_over_D_p99']/out[name]['loft']['S_over_D_p99']
    return dict(sigma_mm=1.5, px_mm=PITCH, zones=OPTICAL, hist_edges=hist_edges,
                tails='folded into edge bins',pairs=out)


def nonstationarity(patches,zones,extents):
    # Replicate each aperture in the null, so an unusually broad forehead or
    # a short strip under the eye does not silently change the reference law.
    def metric(p,extent):
        f,_,lo,_,(q,)=grid([p],extent)
        return 10*np.log10(q[(f>=max(lo,.1))&(f<.5)].sum())
    shapes=[tuple(round(t*PITCH) for t in ext[::-1]) for ext in extents]
    result={}
    for group,items in patches.items():
        result[group]={}
        for side in ('photo','loft'):
            levels=[]
            for z,(h,w),ext in zip(zones,shapes,extents):
                y=area(items[z][side]@LUMA,ZONES[z],PITCH)
                i,j=(np.array(y.shape)-[h,w])//2
                levels.append(metric(power(y[i:i+h,j:j+w]),ext))
            result[group][side]=dict(energy_db=levels,sd_db=np.std(levels),span_db=np.ptp(levels))
    rng=np.random.default_rng(2603)
    side_px=2*max(max(sh) for sh in shapes)
    f=np.hypot(np.fft.fftfreq(side_px)[:,None],np.fft.rfftfreq(side_px))
    f[0,0]=np.inf
    amplitude=f**-1.5
    null=[]
    for _ in range(199):
        # Constant fractional amplitude. Do not normalize each draw by its realized RMS.
        white=rng.standard_normal((len(zones),side_px,side_px))
        noise=np.fft.irfft2(np.fft.rfft2(white)*amplitude,axes=(-2,-1))
        null.append(np.std([metric(power(x[:h,:w],fractional=False),ext)
                               for x,(h,w),ext in zip(noise,shapes,extents)]))
    for pair in result.values():
        for val in pair.values():
            val['p_ge']=(1+np.sum(np.asarray(null)>=val['sd_db']))/200
    return dict(zones=zones,mm=extents,band_mm=[2,min(10,min(map(min,extents)))],draws=199,seed=2603,
                null_sd_db_p05_50_95=np.percentile(null,[5,50,95]),pairs=result)


# The two-layer fit and nominal oxygen coefficients come from Lane 08.
M,H,D,F = (np.array(PARAMS[k]) for k in ('sigma_melanin_rgb','sigma_hemoglobin_rgb',
                                           'base_dermis_rgb','epi_floor_rgb'))
SHIFT=np.array([-11.5,4.2,-3.5])
ANCHORS={'fair':(.04,.015),'dark':(.18,.015)}
DIFFS={'lower_upper':('lower_lip','upper_lip'),'cheek_forehead':('cheek','forehead'),
       'eye_cheek':('under_eye','cheek'),'left_right':('cheek_left','cheek')}


def reflect(mh, oxygen=.70):
    m,h=np.moveaxis(np.asarray(mh),-1,0)
    sigma=np.maximum(H+SHIFT*(np.asarray(oxygen)[...,None]-.70),1)
    return F+np.exp(-m[...,None]*M)*(D*np.exp(-h[...,None]*sigma)-F)


def chroma(rgb):
    return np.log(np.maximum(rgb[...,1:],1e-5)/np.maximum(rgb[...,:1],1e-5))


def invert(patches):
    # A constant per-image log illuminant cancels against the forehead. Retain the
    # observable log ratios even if the regularized tissue inverse hits its bounds.
    states=np.stack(np.meshgrid(np.arange(4,701)*.0005,np.arange(1,181)*.0005),-1).reshape(-1,2)
    ridge=np.array([.04/.06,.04/.02])
    colors=chroma(reflect(states))
    tree=spatial.cKDTree(np.c_[colors,states*ridge])
    def fit(c,anchor):
        target=np.atleast_2d(c)+chroma(reflect(anchor))
        _,i=tree.query(np.c_[target,np.broadcast_to(anchor*ridge,target.shape)])
        return states[i],np.linalg.norm(colors[i]-target,axis=1)

    output={}
    for name,items in patches.items():
        a=np.array(ANCHORS[name.split('_')[0]])
        pair={}
        for side in ('photo','loft'):
            samples,centers,median,records={},{},{},{}
            for zone,channels in items.items():
                rgb=channels[side]
                y=rgb@LUMA
                lower,upper=np.quantile(y,[.15,.80])
                middle=rgb[(y>=lower)&(y<=upper)]
                samples[zone]=chroma(middle)
                centers[zone]=np.median(samples[zone],axis=0)
                records[zone]=dict(median_Y=np.median(y),n_mid=len(middle),
                                   log_GR_BR=centers[zone])
            relative={z:c-centers['forehead'] for z,c in centers.items()}
            for z,c in relative.items():
                est,err=fit(c,a)
                median[z]=est[0]
                points,_=fit(samples[z]-centers['forehead'],a)
                out=(points[:,0]<.008)|(points[:,0]>.32)|(points[:,1]<.002)|(points[:,1]>.026)
                records[z].update(mh=est[0],mh_p10_50_90=np.percentile(points,[10,50,90],axis=0),
                                  log_residual=err[0],outside_fit_fraction=out.mean())
            deltas={}
            for key,(z,b) in DIFFS.items():
                if z not in records or b not in records:
                    continue
                d=centers[z]-centers[b]
                trials=[]
                for m in [a[0]*.7,a[0],a[0]*1.3]:
                    for h in [.010,.015,.020]:
                        both,_=fit(np.array([relative[z],relative[b]]),np.array([m,h]))
                        trials.append(both[0]-both[1])
                deltas[key]=dict(delta_mh=median[z]-median[b],ratio_mh=median[z]/median[b],
                    delta_mh_anchor_minmax=[np.min(trials,0),np.max(trials,0)],
                    delta_log_GR_BR=d,delta_log2_BR=d[1]/np.log(2),
                    Y_ratio=records[z]['median_Y']/records[b]['median_Y'])
            do=np.arange(250,1001)*.001-.70
            d=centers['under_eye']-centers['cheek']
            pred=chroma(reflect(median['cheek'],.70+do))-chroma(reflect(median['cheek']))
            err=np.linalg.norm(pred-d,axis=1)
            j=err.argmin()
            deltas['eye_cheek']['oxygen_only']=dict(delta_o=do[j],residual=err[j],
                unchanged_residual=np.linalg.norm(d),at_bound=bool(j==0 or j==len(do)-1))
            pair[side]=dict(zones=records,shifts=deltas)
        pair['gap']={k:dict(delta_mh=v['delta_mh']-pair['loft']['shifts'][k]['delta_mh'],
                            delta_log_GR_BR=v['delta_log_GR_BR']-pair['loft']['shifts'][k]['delta_log_GR_BR'])
                     for k,v in pair['photo']['shifts'].items()}
        output[name]=pair
    return dict(model='Lane08 nominal 15 mm, o=0.70, eu=0.74. Conditional proxies only.',
                anchors=ANCHORS, coefficients=PARAMS,oxygen_shift=SHIFT, ridge=ridge,
                mh_bounds=[[.002,.35],[.0005,.090]],step=.0005,mid_Y=[.15,.80],
                differences=DIFFS,pairs=output)


def crevices(y,mm):
    r=proxy(y,mm,2.)
    lo,hi=np.percentile(r,[5,95])
    return dict(depth_p05=-lo,local_michelson=(hi-lo)/(2+hi+lo),area_below_70pct=np.mean(r<-.30))


def band_correlations(rgb,size):
    # Cross-power in the same meso window for red-green, blue-red and intensity.
    y=rgb@LUMA
    c=chroma(rgb)
    z=np.stack((y/y.mean(),-c[:,:,0],c[:,:,1]),axis=0)
    residual=z-ndimage.gaussian_filter(z,(0,*((np.array(y.shape)/size[::-1])*1.6)))
    win=np.outer(np.hanning(y.shape[0]),np.hanning(y.shape[1]))
    coeff=np.fft.fftshift(np.fft.fft2(residual*win),axes=(-2,-1))
    f,_,low,high,values=grid(coeff,size)
    mask=(f>=max(.1,low))&(f<.5)&(f<=high)
    if mask.sum()<6:
        return None
    x=np.array(values)[:,mask]
    cov=(x@x.conj().T).real
    std=np.sqrt(np.diag(cov))
    if np.min(std)<1e-12:
        return None
    return (cov/np.outer(std,std))[np.triu_indices(3,1)]


def run():
    checks=instrument_checks()
    images,sources=read_sources()
    print('Instrument verified. Loaded',len(sources),'sources.',flush=True)
    data,curves,boxes,patches,crops,hide,scale_test={},{},{},{},{},{},{}
    for group,z,mm,src,xy,other,xy2 in windows():
        bands=FOLDS if group.startswith('weta') else BANDS
        pair={}
        info={'mm':mm}
        thumbs={}
        inputs=[(src,xy)]+([(other,xy2)] if other else [])
        for side,(key,pos) in zip(('photo','loft'),inputs):
            raw,rgb,meta=crop(images,key,pos,mm)
            pair[side]=rgb
            thumbs[side]=raw
            if key!='mono':
                meta['meso_correlations']=band_correlations(rgb,mm)
            info[side]=meta
        if group in ('fair_studio','dark_studio','fair_cu','dark_cu'):
            patches.setdefault(group,{})[z]=pair
        boxes.setdefault(group,{})[z]=info
        crops.setdefault(group,{})[z]=thumbs
        fields=[power(v@LUMA) for v in pair.values()]
        result,radial=analyze(fields,mm,bands)
        data.setdefault(group,{})[z]=result
        curves.setdefault(group,{})[z]=radial
        if bands is FOLDS:
            hide[z]={s:crevices(area(rgb@LUMA,mm,1.6),mm) for s,rgb in pair.items()}
        if group in ('fair_studio','dark_studio','weta_orc','mono_fair_2k'):
            tests={}
            for factor in ((.75,1.25) if bands is FOLDS else ((.85,1.15) if src=='mono' else (.9,1.1))):
                _,scaled,_=crop(images,src,xy,mm,factor)
                trial,_=analyze([power(scaled@LUMA),fields[1]],mm,bands)
                tests[str(factor)]={b:q.get('gap_db') for b,q in trial.items()}
            scale_test.setdefault(group,{})[z]=tests

    # Only the two studio pairs share all five full-size optical windows.
    # The close-up crops lack either one cheek or the full forehead height.
    studios={k:v for k,v in patches.items() if k.endswith('studio')}
    optics=optical(studios)
    print('Native spectra and studio histograms complete.',flush=True)
    tissue=invert(patches)
    full=('forehead','bridge','cheek','cheek_left')
    small=('forehead','tip','cheek','cheek_left','under_eye')
    null=dict(meso=nonstationarity(studios,full,[ZONES[z] for z in full]),
              equal_window=nonstationarity(studios,small,[(12,6)]*len(small)))
    print('Conditional color fits and zone nulls complete.',flush=True)
    spots,overlays={},{}
    for i,(side,key) in enumerate((('photo','mono'),('loft','fair_cu'))):
        raw,rgb,_=crop(images,key,((420,564),(534,733))[i],(20,20))
        spots[side],coords=measure(rgb@LUMA,FILES[key][2],41+i)
        overlays[side]=(raw,coords,FILES[key][2],spots[side]['border_px'])
    target=dict(schema='R4.1',purpose='Offline appearance targets only. No runtime images.',
        band_mm=BANDS,fold_mm=FOLDS,
        units=dict(energy='fractional linear Y variance',slope='OLS ln radial mean density / ln cycles per mm',
                   dir_density='mm^2, six axial sectors centered 0:30:150 deg clockwise from image right',
                   normal_deg='Fourier normal axial, add 90 degrees for fold tangent',
                   gap_db='10 log10(photo/loft), positive = Loft deficit', contrast_gain='sqrt(photo/loft)',
                   status='full or partial shared support, unresolved omitted from loss. mm = measured subrange',
                   modes='independent sign pairs before taper correlation',mh='regularized proxy fractions, exclude from physical loss'),
        safety=dict(physical_scale='assumed projection, Weta in design mm',mono='gray, defocus and strands',
                    cues='highlight proxy, tissue priors, and spot candidates are not intrinsic properties',
                    fit='Prefer full meso support. Keep CU, studio and mixed references separate.'),
        px_per_mm={k:v[2] for k,v in FILES.items()},spectra=data, highlights=optics,
        meso_correlations={g:{z:{s:m[s]['meso_correlations'] for s in ('photo','loft')}
                              for z,m in boxes[g].items()} for g in studios},
        correlation_order=['Y,ln(R/G)','Y,ln(B/R)','ln(R/G),ln(B/R)'],
        bioskin=tissue, spots=spots,stationarity=null, crevices=hide)
    # Seed loss for a matched new render. Samples spanning only a fraction of
    # a band, or contaminated by hair, are excluded from the default scalar.
    target['calibration'] = dict(
        pairs=list(studios), zones=full, band='meso',
        objective='mean across selected zones of (10 log10(candidate energy / photo energy))^2',
        baseline_db2={g:np.mean([data[g][z]['meso']['gap_db']**2 for z in full]) for g in studios},
        highlights='compare each zone S_over_D_p99 AND area_gt_20pct, never just pooled p99',
        color='use shifts.delta_log_GR_BR before conditional mh',
        pore='diagnostic only, inner_cheek is less crossed by hairs',
        holdout=False)
    audit=dict(sources=sources, crops=boxes, radial_edges_cyc_mm=RADIAL, radial_density=curves,
               radial_order=['photo','loft_if_present'],correlation_order=['Y,ln(R/G)','Y,ln(B/R)','ln(R/G),ln(B/R)'],
               scale_sensitivity_db=scale_test,checks=checks,
               versions=dict(numpy=np.__version__,scipy=scipy.__version__,pillow=pillow_version,python=sys.version.split()[0]),
               fit_sha256=hashlib.sha256(FIT.read_bytes()).hexdigest())
    TABLES.mkdir(exist_ok=True)
    for name,obj in [('BioSkinTeacherTarget',target),('audit',audit)]:
        (TABLES/(name+'.json')).write_text(json.dumps(clean(obj),allow_nan=False,separators=(',',':'))+'\n')
    from plates import proof, crop_plate
    proof(OUT,target,audit,crops)
    crop_plate(OUT,crops,overlays)
    print('Validated',sum(map(len,data.values())),'window sets across',len(images),'encodings.')
    print('Instrument',clean(checks))
    for g,rows in data.items():
        for z,r in rows.items():
            print(g,z,' '.join(k+' '+(format(v['gap_db'],'+.2f') if 'gap_db' in v else '—') for k,v in r.items()))


def clean(x):
    if isinstance(x,dict):
        return {k:clean(v) for k,v in x.items()}
    if isinstance(x,(tuple,list,np.ndarray)):
        return [clean(v) for v in x]
    if isinstance(x,(float,np.floating)):
        return float(f'{x:.7g}')
    if isinstance(x,np.integer):
        return int(x)
    return x


if __name__=='__main__':
    run()

