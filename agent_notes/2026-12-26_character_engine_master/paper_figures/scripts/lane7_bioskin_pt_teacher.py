"""Exact Lane 3 crops and CPU checkpoint evaluation. Run with bash cpu.sh bioskin_pt_teacher.py."""
from pathlib import Path
import hashlib
import itertools
import json
import sys

import numpy as np
from PIL import Image, __version__ as pillow_version
import scipy
from scipy.special import expit
from collections import OrderedDict
import pickle
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
WEIGHTS = ROOT/'out/character-weights'
L3 = HERE.parent/'lane_3_bioskin_teacher/tables'
TABLES = HERE/'tables'
SCRIPTS = ROOT/'agent_notes/2026-12-26_frontier_theory_session/scripts'
sys.path.insert(0, str(SCRIPTS))
import verify_T13_wave_diffraction as cie

LABELS = ['melanin_fraction','blood_fraction','epidermis_cm','oxygenation','eumelanin_fraction']
LUMA = np.array([.2126, .7152, .0722])
RGB_DEC = ('l1','l1_1','l1_2','l2')
RGB_ENC = ('l3','l3_1','l3_2','l4')
SPEC_DEC = ('fc_dec_in','fc_dec','fc_dec_out')
SPEC_ENC = ('fc_enc_in','fc_enc','fc_enc_out')
EXPOSURES = [-.5,0,.5]
PAIRS = ['fair_studio','fair_cu','dark_studio','dark_cu']


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class FloatState(pickle.Unpickler):
    """Only the dense f32 subset used by the two SHA-pinned Torch archives."""
    def __init__(self, archive):
        self.archive = archive
        super().__init__(archive.open('archive/data.pkl'))

    def find_class(self,module,name):
        supported = {('collections','OrderedDict'): OrderedDict, ('torch','FloatStorage'):np.float32,
                     ('torch._utils','_rebuild_tensor_v2'):self.tensor}
        if (module,name) not in supported:
            raise pickle.UnpicklingError((module,name))
        return supported[module,name]

    def persistent_load(self,record):
        tag,dtype,key,location,n = record
        assert tag=='storage' and dtype is np.float32 and key.isdigit() and location=='cuda:0'
        values = np.frombuffer(self.archive.read('archive/data/'+key),dtype='<f4')
        assert len(values)==n
        return values

    @staticmethod
    def tensor(storage,offset,shape,strides,grad,hooks):
        a = storage.reshape(shape)
        assert offset==0 and a.strides==tuple(4*x for x in strides) and not grad
        return a


def model(name, layers, manifest):
    for ext in ('.json','.pt'):
        p = WEIGHTS/(name+ext)
        if digest(p) != manifest[p.name]:
            raise ValueError('unrecognized model file '+str(p))
    cfg = json.loads((WEIGHTS/(name+'.json')).read_text())
    assert (cfg['D_rgb'],cfg['D_skin'],cfg['D_spec'],cfg['param_mode']) == (3,5,310,'linear')
    with zipfile.ZipFile(p) as archive:
        data = FloatState(archive).load()
    w = {k.removeprefix('module.'):v for k,v in data.items()}
    assert set(w) == {k+'.'+suffix for layer in layers for k in layer for suffix in ['weight','bias']}
    assert all(v.dtype == np.float32 and np.isfinite(v).all() for v in w.values())

    def run(x, names):
        for key in names:
            x = x @ w[key+'.weight'].T + w[key+'.bias']
            x = expit(x) if key == names[-1] else np.tanh(x)
        return x

    info = dict(sha256=manifest[p.name],config_sha256=manifest[name+'.json'],
                n=sum(t.size for t in w.values()),
                layers={k:list(v.shape) for k,v in w.items() if k.endswith('weight')})
    return run, info, cfg


def encode(t):
    m,h,d,o,e = t.T
    return np.stack([m**(1/3), h**.25, (d-.001)/.034, o, e], -1)


def physical(t):
    m,h,d,o,e = t.T
    return np.stack([m**3,h**4,.001+.034*d,o,e], -1)


def visible_kernel(count):
    # Independent D65 integral on BioSkin's 200 visible bins [380,780).
    # The panel includes an additional decoder sample at exactly 780 nm.
    assert np.array_equal(cie.WL[:count], 380+2*np.arange(count))
    xyz = np.stack([cie.CIE_X,cie.CIE_Y,cie.CIE_Z],1)[:count]*cie.SPD_D65[:count,None]
    rgb = (xyz/xyz[:,1].sum()) @ cie.M_XYZ_TO_SRGB.T
    assert abs(rgb.sum(0)-1).max() < .002
    return rgb


def fixtures(rgb,spec,k):
    t = np.array(list(itertools.product([.01,.08,.25],[.002,.01,.02],
                 [.008,.015,.023],[.6,.7,.8],[.72,.74,.76])), dtype=np.float32)
    z = encode(t)
    bgr = rgb(z,RGB_DEC)
    inv = rgb(bgr,RGB_ENC)
    recovered = rgb(inv,RGB_DEC)
    anchors = np.array([[.008,.002,.015,.7,.74],[.035,.002,.015,.7,.74],[.035,.02,.015,.7,.74]],dtype=np.float32)
    swatch = rgb(encode(anchors[:1]),RGB_DEC)[0][::-1]
    assert np.max(abs(swatch-[.78666538,.51198632,.38160780])) < 2e-6
    probe = spec(encode(anchors[1:]),SPEC_DEC)[:,[80,135]]
    assert np.max(abs(probe-[[.28786,.47345],[.20256,.44209]])) < .0001
    mae = float(abs(recovered-bgr).mean())
    rel = np.median(abs(physical(inv)-t)/t,axis=0)
    assert abs(mae-.00104) < 1e-5 and rel[1] > .3
    assert abs(physical(z)-t).max()<1e-6
    # A channel-swap negative control also checks both independent encoders.
    true_rgb = bgr[:,::-1]
    def cross(x,network,names):
        s = spec(network(x,names),SPEC_DEC)
        return float(abs(s[:,:len(k)]@k-true_rgb).mean())
    aligned = [cross(bgr,rgb,RGB_ENC),cross(bgr,spec,SPEC_ENC)]
    swapped = [cross(bgr[:,::-1],rgb,RGB_ENC),cross(bgr[:,::-1],spec,SPEC_ENC)]
    assert np.all(np.array(aligned)<np.array(swapped))
    return dict(count=len(t),internal_rgb_linear_mae=mae,relative_param_median=rel.tolist(),
                rgb_fixture=swatch.tolist(),spectrum_540_650=probe.tolist(),
                rgb_and_spectral_encoder_D65_mae=aligned,wrong_order_mae=swapped,
                unit_diffuser_linear_rgb=k.sum(0).tolist())


def infer(colors, rgb, spec, k):
    # Cache by *exact* 24-bit color. Inverse indices restore every pixel and multiplicity.
    x = colors.astype(np.float64)/255
    lin = np.where(x <= .04045, x/12.92, ((x+.055)/1.055)**2.4)
    bgr = np.array(lin, dtype=np.float32)[:,::-1]
    estimates = [physical(rgb((bgr*(2**ev)).clip(0,1),RGB_ENC)) for ev in EXPOSURES]
    z = rgb(bgr,RGB_ENC)
    alt = spec(bgr,SPEC_ENC)
    direct = rgb(z,RGB_DEC)[:,::-1]
    spectra = []
    alternative = []
    for i in range(0,len(x),2048):
        s = spec(z[i:i+2048],SPEC_DEC)
        spectra.append(s)
        alternative.append(spec(alt[i:i+2048],SPEC_DEC)[:,:len(k)]@k)
    s = np.vstack(spectra)
    assert s.shape == (len(x),310) and np.isfinite(s).all() and s.min()>=0 and s.max()<=1
    rec = s[:,:len(k)]@k
    enc = cie.linear_to_srgb(rec)
    err = np.column_stack([np.mean(abs(v),1) for v in
                           [enc-x,rec-lin,direct-lin,cie.linear_to_srgb(np.vstack(alternative))-x]])
    return lin,np.stack(estimates,1),physical(alt),s,enc,err,((rec<0)|(rec>1)).any(1)


def analyze():
    registry = json.loads((WEIGHTS/'weights.json').read_text())['models'][0]
    assert registry['repository']=='facebookresearch/BioSkin'
    pins = {Path(x['path']).name:x['sha256'] for x in registry['files']}
    rgb,m1,_ = model('BioSkinRGB',[RGB_ENC,RGB_DEC],pins)
    spec,m2,cfg = model('BioSkin',[SPEC_ENC,SPEC_DEC],pins)
    assert (m1['n'],m2['n']) == (21148,586855)
    nm = np.arange(cfg['wavelength_begin'],cfg['wavelength_end'],cfg['spectral_resolution'])
    assert len(nm)==310 and nm[-1]==998 and cfg['visible_range_limit']==200
    k = visible_kernel(cfg['visible_range_limit'])
    checks = fixtures(rgb,spec,k)
    audit = json.loads((L3/'audit.json').read_text())
    teacher = json.loads((L3/'BioSkinTeacherTarget.json').read_text())
    assert {p:set(z) for p,z in audit['crops'].items()} == {p:set(z) for p,z in teacher['spectra'].items()}
    images = {}
    for name,info in audit['sources'].items():
        path = ROOT/info['path']
        assert digest(path)==info['sha256']
        with Image.open(path) as im:
            assert list(im.size)==info['size'] and im.mode==info['mode'] and im.getexif().get(274,1)==1
            images[name] = im.convert('RGB')
    boxes, pixels, pairs = {}, [], {}
    for pair,zones in audit['crops'].items():
        pairs[pair] = {}
        for zone,item in zones.items():
            refs = {}
            for side in ('photo','loft'):
                if side not in item:
                    continue
                entry = item[side]
                key = (entry['source'],*entry['xyxy'])
                if key not in boxes:
                    name = f'c{len(boxes):02}'
                    boxes[key] = (name,entry)
                    im = images[key[0]]
                    x0,y0,x1,y1 = key[1:]
                    assert 0<=x0<x1<=im.width and 0<=y0<y1<=im.height
                    pixels.append(np.asarray(im.crop(key[1:])).reshape(-1,3))
                refs[side] = boxes[key][0]
            pairs[pair][zone] = refs
    assert sum(map(len,pairs.values()))==41 and sum(len(r) for p in pairs.values() for r in p.values())==80
    colors,idx = np.unique(np.concatenate(pixels),axis=0,return_inverse=True)
    lin,pars,alt,s,rec,err,oog = infer(colors,rgb,spec,k)
    print('Verified weights, fixtures and boxes. Distinct RGB values:',len(colors))
    err_order = ['srgb_via_spectrum','linear_via_spectrum','linear_rgb_internal','srgb_spectral_encoder']
    offsets = np.cumsum([0]+[len(x) for x in pixels])
    records,profiles,archive = {},{},{}
    for n,(key,(ref,meta)) in enumerate(boxes.items()):
        indices = idx[offsets[n]:offsets[n+1]]
        x = lin[indices]
        y = x@LUMA
        assert abs(y.mean()-meta['mean_Y']) < 1e-6
        lo,hi = np.quantile(y,[.15,.8])
        mid = (y>=lo)&(y<=hi)
        j = indices[mid]
        unique,count = np.unique(j,return_counts=True)
        mean_s = (count/count.sum()) @ s[unique].astype(float)
        archive[ref] = mean_s
        q = np.percentile(pars[j,1],[10,50,90],axis=0)
        exposure = np.median(pars[j].astype(float),0)
        log_c = np.median(np.log(lin[j,1:].clip(1e-5)/lin[j,:1].clip(1e-5)),0)
        status = {'mono':'gray_control','weta':'hide_control','orc':'orc_control',
                  'beard':'oblique_control','fair_2k':'resolution_control'}.get(key[0],'appearance')
        records[ref] = dict(source=key[0],xyxy=list(key[1:]),status=status,n=len(indices),n_mid=len(j),
            median_Y=float(np.median(y)),log_GR_BR=log_c.tolist(),clip_fraction=meta['clip_fraction'],
            srgb_mid_mean=(colors[j].mean(0)/255).tolist(),recon_mid_mean=rec[j].mean(0).tolist(),
            p10=q[0].tolist(),p50=exposure[1].tolist(),p90=q[2].tolist(),
            spectral_encoder_p50=np.median(alt[j].astype(float),0).tolist(),
            p50_at_minus_plus_half_EV=exposure[[0,2]].tolist(),mean_spectrum_20nm=mean_s[::10].tolist(),
            mae_all=err[indices].mean(0).tolist(),mae_mid=err[j].mean(0).tolist(),
            srgb_pixel_mae_p95=float(np.percentile(err[indices,0],95)),out_of_gamut=float(oog[indices].mean()))
        profiles[ref] = (exposure, log_c, np.median(y), mean_s, np.array(records[ref]['spectral_encoder_p50']))
    np.savez_compressed(TABLES/'spectra_310.npz',nm=nm,**archive)
    diff = dict(teacher['bioskin']['differences'],tip_forehead=['tip','forehead'],
                upper_cheek=['upper_lip','cheek'],lower_cheek=['lower_lip','cheek'])
    shifts,zone_gaps = {},{}
    for pair in PAIRS:
        zone_gaps[pair] = {}
        for name,refs in pairs[pair].items():
            p,c,y,v,s1 = profiles[refs['photo']]
            q,d,z,w,s2 = profiles[refs['loft']]
            zone_gaps[pair][name] = dict(delta_params=(p[1]-q[1]).tolist(),
                spectral_encoder_delta=(s1-s2).tolist(),delta_Y=float(y-z),
                delta_log_GR_BR=(c-d).tolist(),delta_R540_R650=(v-w)[[80,135]].tolist())
        shifts[pair] = {}
        for key,(a,b) in diff.items():
            if a not in pairs[pair] or b not in pairs[pair]:
                continue
            sides = {}
            for side in ['photo','loft']:
                p,c,y,v,s1 = profiles[pairs[pair][a][side]]
                q,d,z,w,s2 = profiles[pairs[pair][b][side]]
                ratio = y/z
                if key in teacher['bioskin']['differences']:
                    prev = teacher['bioskin']['pairs'][pair][side]['shifts'][key]
                    assert abs(prev['Y_ratio']-ratio)<1e-5 and abs(c-d-prev['delta_log_GR_BR']).max()<2e-6
                sides[side] = dict(Y_ratio=float(ratio),delta_Y=float(y-z),delta_log_GR_BR=(c-d).tolist(),
                    delta_params=(p[1]-q[1]).tolist(),spectral_encoder_delta=(s1-s2).tolist(),
                    blood_delta_EV=(p-q)[:,1].tolist(),
                    delta_R540_R650=(v-w)[[80,135]].tolist())
            gap = {k:(np.array(sides['photo'][k])-sides['loft'][k]).tolist() for k in sides['photo']}
            shifts[pair][key] = dict(**sides,photo_minus_loft=gap)
    selected = {}
    for pair in PAIRS:
        for side in ('photo','loft'):
            rows = [records[z[side]] for z in pairs[pair].values()]
            selected[pair+'_'+side] = dict(zones=len(rows),
                mae_zone_mean=np.mean([r['mae_all'] for r in rows],0).tolist(),
                mae_mid_zone_mean=np.mean([r['mae_mid'] for r in rows],0).tolist())
    metrics = dict(registry_revision=registry['revision'],BioSkinRGB=m1,BioSkin=m2,checks=checks,
        versions=dict(numpy=np.__version__,pillow=pillow_version,reader='FloatState, CPU float32 NumPy + SciPy expit',scipy=scipy.__version__),
        window_sets=sum(map(len,pairs.values())),sides=80,unique_boxes=len(records),
        pixels_in_unique_boxes=int(offsets[-1]),unique_codes=len(colors),
        mae_order=err_order,comparisons=selected,
        lips={p:shifts[p]['lower_upper'] for p in ('fair_studio','dark_studio')})
    out = dict(schema='BioSkinPT/1',revision=registry['revision'],models=[m1['sha256'],m2['sha256']],
        inputs={p.name:digest(p) for p in (L3/'audit.json',L3/'BioSkinTeacherTarget.json',Path(cie.__file__))},
        sources={k:{f:v[f] for f in ['path','sha256','mode','size']} for k,v in audit['sources'].items()},
        parameters=LABELS,primary='BioSkinRGB inverse, BioSkin spectral forward. Pixelwise, linear BGR.',
        estimates='Plausible controls only. Input sRGB as in Lane 3, lighting retained. Gray and hide controls have no tissue interpretation.',
        mask='all pixels for Y and mae_all, inclusive linear Y percentiles 15..80 for profiles, log ratios, spectra and mae_mid',
        color='200 samples [380,780) CIE 1931 2 deg D65, Y_white=1, XYZ to linear sRGB, clip then IEC sRGB',
        spectrum='mean per-pixel decoder reflectance. 380..980 by 20 nm here, all 380..998 by 2 nm in spectra_310.npz keyed by crop ID',
        mae_order=err_order,blood_delta_EV_order=EXPOSURES,windows=pairs,crops=records,
        contrasts=diff,shifts=shifts,zone_photo_minus_loft=zone_gaps)
    (TABLES/'BioSkinPT_TeacherTarget.json').write_text(json.dumps(out,separators=(',',':'),allow_nan=False)+'\n')
    (TABLES/'teacher_metrics.json').write_text(json.dumps(metrics,indent=2,allow_nan=False)+'\n')
    print(json.dumps(checks,indent=2))
    print(json.dumps(metrics['lips'],indent=2))


if __name__ == '__main__':
    analyze()

