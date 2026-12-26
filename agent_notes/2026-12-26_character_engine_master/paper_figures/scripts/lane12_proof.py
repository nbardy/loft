"""Make the numerical plate from measured arrays and combine the evidence."""
from pathlib import Path
from functools import lru_cache
import json
import hashlib
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageColor

HERE = Path(__file__).resolve().parent
FONT = Path('/System/Library/Fonts/Supplemental')
S = 2
W,H = 2840,2010
PAPER = '#fdfcf9'
INK = '#172d38'
MUTED = '#50636c'
THIN = '#cad4d4'
TEAL = '#006d65'
RUST = '#bd4a22'
OCHRE = '#99640d'
BLUE = '#385d96'
IM = Image.new('RGB',(W*S,H*S),PAPER)
D = ImageDraw.Draw(IM)


def read(name):
    return json.loads((HERE/name).read_text())


def digest(name):
    return hashlib.sha256((HERE/name).read_bytes()).hexdigest()


@lru_cache(None)
def face(size,style):
    name = {'b':'Arial Bold','r':'Arial','s':'Georgia','i':'Georgia Italic'}[style]
    return ImageFont.truetype(str(FONT/(name+'.ttf')),size*S)


def text(x,y,string,size=26,fill=INK,style='r',anchor='lm'):
    pos = (round(x*S),round(y*S))
    font = face(size,style)
    box = D.textbbox(pos,string,font=font,anchor=anchor)
    assert box[0]>0 and box[1]>0 and box[2]<W*S and box[3]<H*S, string
    D.text(pos,string,font=font,anchor=anchor,fill=fill)


def line(x,y,u,v,color=THIN,weight=1):
    D.line((x*S,y*S,u*S,v*S),fill=color,width=round(S*weight))


def block(x,y,u,v,color):
    D.rectangle((x*S,y*S,u*S,v*S),fill=color)


def section(x,y,letter,title):
    text(x,y,letter,37,TEAL,'b')
    text(x+64,y,title,39,INK,'b')


def palette(v):
    rgb = [ImageColor.getrgb(c) for c in ('#e3f2e9','#77c7ba','#246681','#54486f','#be502b','#ffb449')]
    return np.stack([np.interp(v,[0,.10,.25,.45,.75,1.0],k) for k in np.array(rgb).T],axis=-1).astype('u1')


def geometry(data):
    section(82,231,'A','Anatomical phase alignment')
    text(82,289,'GNM head   /   24,820 triangles, original weights, no seam masking',26,MUTED)
    z = np.load(HERE/'phase_charts.npz')
    tri = z['p'][z['f']]
    order = np.argsort(tri[:,:,2].mean(1))
    centers = [326,840]
    for x,field,label,stat in zip(centers,['old_rel','new_rel'],['Lane C','Cut charts'],['baseline','new']):
        err = z[field]
        m = data[stat]
        assert abs(100*np.sqrt(np.average(err**2,weights=z['w']))-m['weighted_rms_pct']) < .0001
        text(x,366,f"{m['weighted_rms_pct']:.2f}%",53,RUST if stat=='baseline' else TEAL,'b','mm')
        text(x,421,f"{label}   /   {m['charts']} charts",26,INK,'r','mm')
        tile = Image.new('RGB',(S*470,S*493),PAPER)
        dd = ImageDraw.Draw(tile)
        xy = ((tri[:,:,:2]-[0,300])*[2.13,-2.13]+[235,249])*S
        colors = palette(err)
        for i in order:
            if xy[i,:,1].min()>493*S or xy[i,:,1].max()<0:
                continue
            dd.polygon(xy[i].reshape(-1).tolist(),fill=tuple(colors[i]))
        IM.paste(tile,((x-235)*S,452*S))
    text(82,983,'Local error',25,MUTED,'b')
    colors = palette(np.linspace(0,1,690))
    for i,c in enumerate(colors):
        block(273+i,970,274+i,993,tuple(c))
    for v in [0,.25,.5,.75,1]:
        text(273+690*v,1023,f'{int(v*100)}%' if v<1 else '100%+',22,MUTED,'r','mm')
    a,b = data['baseline'],data['new']
    text(82,1079,f"Axial RMS falls from {a['weighted_axial_rms_degrees']:.1f}° to {b['weighted_axial_rms_degrees']:.1f}°. Cut length rises from {a['cut_length_pct']:.2f}% to {b['cut_length_pct']:.2f}%.",26,INK)
    text(82,1121,f"Area-only error is {b['area_rms_pct']:.2f}%. Both orbital regions exceed 17%.",25,MUTED)


def table(o):
    x = 1170
    section(x,231,'B','Linear RGB error under four light rigs')
    text(x,289,'RMSE × 1,000   /   108 profiles per cell, 81 tilts per profile, 256 reference samples',26,MUTED)
    keys = ['gaussian','lean','toksvig','equal','bare','lane_c','hermite']
    positions = [1690,1850,2014,2177,2336,2517,2740]
    tags = ['Gaussian','LEAN','Toksvig','Equal','Bare','Lane C','Hermite']
    block(2560,327,2758,1075,'#e8f4ef')
    text(x,353,'Material',25,MUTED,'b')
    text(x+186,353,'Light',25,MUTED,'b')
    for k,col in enumerate(positions):
        text(col,353,tags[k],25,TEAL if k==6 else MUTED,'b','rm')
    for i,(material,name) in enumerate(zip(['dark','fair','silk','leather'],['Dark skin','Fair skin','Silk','Leather'])):
        y = 404+i*160
        line(x,y-23,2758,y-23,'#9aaeb3' if i==0 else THIN,1.4)
        text(x,y,name,26,INK,'b')
        for j,(l,label) in enumerate(zip(['sun','studio','rim','hdr8'],['Sun','Softbox','Rim 75°','HDR 8'])):
            row = o['cells'][material+'_'+l]
            text(x+186,y+39*j,label,25,MUTED)
            for k,(m,col) in enumerate(zip(keys,positions)):
                v = row[m]['rgb_rmse']*1000
                digits = 2 if k<5 else 3 if k==5 else 4
                text(col,y+39*j,f'{v:.{digits}f}',26,TEAL if k==6 else INK,'b' if k==6 else 'r','rm')
    line(x,1025,2758,1025,INK,1.6)
    text(x,1055,'Pooled',26,INK,'b')
    for k,(m,col) in enumerate(zip(keys,positions)):
        digits = 2 if k<5 else 3 if k==5 else 4
        text(col,1055,f"{o['pooled'][m]*1000:.{digits}f}",26,TEAL if k==6 else INK,'b','rm')
    text(x,1112,'Equal uses ½ per node. Bare uses Jacobi weights. The eight-lobe HDR map is synthetic.',25,MUTED)


def zoom(z,g):
    section(82,1220,'C','Dark-skin luminance through zoom')
    text(82,1275,'Largest drift reached so far across 48 sweeps   /   128 phases, 2 mm pitch, 1,024 pixels',26,MUTED)
    curves = np.load(HERE/'zoom_curves.npz')
    w = curves['width_mm']
    x0,x1,y0,y1 = 198,1250,1354,1726
    def X(w):
        return x0+(x1-x0)*np.log10(w/.2)/5
    def Y(y):
        return y1-(y1-y0)*(np.log10(np.maximum(.001,y))+3)/5
    for n in [-3,-2,-1,0,1,2]:
        line(x0,Y(10.**n),x1,Y(10.**n))
        text(x0-17,Y(10.**n),('≤ ' if n==-3 else '')+f'{10.**n:g}%',22,MUTED,'r','rm')
    for tick,label in zip([.2,2,20,200,2000,20000],['0.2 mm','2 mm','20 mm','200 mm','2 m','20 m']):
        x = X(tick)
        line(x,y1,x,y1+10,MUTED,1.7)
        text(x,y1+39,label,23,MUTED,'r','mm')
    for x in range(x0,x1,18):
        line(x,Y(.5),x+10,Y(.5),'#859998',2)
    text(222,Y(.5)-17,'0.5% target',22,MUTED)
    for m,label,color,dy in [('bare','Bare',RUST,0),('lane_c','Lane C',BLUE,-14),('hermite','Hermite',TEAL,0)]:
        data = np.concatenate([curves[l+'_'+m] for l in ('sun','studio','rim','hdr8')])
        # Use each sweep's single mean at every width, so the end equals
        # the independently tabulated peak-to-peak ratio by definition.
        d = 100*(np.maximum.accumulate(data,1)-np.minimum.accumulate(data,1))/data.mean(1,keepdims=True)
        peak = d.max(0)
        assert abs(peak[-1]-z['max_drift_pct'][m])<1e-6
        coords = [(round(x*S),round(y*S)) for x,y in zip(X(w),Y(peak))]
        D.line(coords,fill=color,width=5*S,joint='curve')
        cy = Y(peak[-1])
        D.ellipse(((x1-7)*S,(cy-7)*S,(x1+7)*S,(cy+7)*S),fill=color)
        text(x1+24,cy+dy-14,label,23,color,'b')
        text(x1+24,cy+dy+17,f'{peak[-1]:.3f}%',25,color,'b')
    text(82,1830,'The original 50× reduction becomes %.1f× for Lane C in this expanded test.'%z['ratio_bare_to_lane_c'],26,INK)
    text(82,1874,f"Opposed ±75° gives {z['opposed75_max_drift_pct']['hermite']:.2f}% drift. A separate order-96 CPU control gives {g['angles']['75']['maxima']['drift_pct']:.3f}%.",25,MUTED)


def precision(o,d):
    x = 1510
    section(x,1220,'D','Precision and reference checks')
    text(x,1275,'CPU arithmetic only   /   absolute linear error on a log scale',26,MUTED)
    start,end = 1970,2565
    def X(a):
        return start+(end-start)*(np.log10(a)+9)/7
    for i in range(-9,-1):
        u = X(10.**i)
        line(u,1349,u,1708,THIN,1)
        text(u,1741,'1e'+str(i),21,MUTED,'r','mm')
    rows = [
        ('Shader mirror, f32 vs f64',d['f32_vs_partial_fraction']['rmse'],TEAL),
        ('Hermite, f32 vs f64',o['precision']['rmse'],TEAL),
        ('256 vs 1,024 samples',o['refinement_256_to_1024_rmse'],MUTED),
        ('Displaced vs analytic slopes',o['polygon_rmse'],MUTED),
        ('Hermite vs reference',o['pooled']['hermite'],BLUE),
        ('Gaussian vs reference',o['pooled']['gaussian'],RUST)]
    for i,(label,v,color) in enumerate(rows):
        y = 1375+60*i
        text(x,y,label,25,INK)
        line(start,y,X(v),y,color,3)
        u = X(v)
        D.ellipse(((u-8)*S,(y-8)*S,(u+8)*S,(y+8)*S),fill=color)
        text(2757,y,f'{v:.2e}',25,color,'b','rm')
    text(x,1830,'The shader mirror uses key red. All other rows use linear RGB RMSE.',25,INK)
    text(x,1874,'The full-period demo uses a linear mask. GPU parity and time are unmeasured.',25,MUTED)


def main():
    p = read('phase_metrics.json')
    scores = read('optics_metrics.json')
    o,z = scores['optics'],scores['zoom']
    g,d = read('grazing_metrics.json'),read('demo_parity.json')
    loft,wgsl = read('loft_check.json'),read('wgsl_check.json')
    assert d['shader_sha256']==digest('buckling_egsr_demo.wgsl')
    assert scores['metadata']['protocol_sha256']==digest('PROTOCOL.md')
    assert '//' not in (HERE/'buckling_egsr_demo.loft').read_text()
    assert loft['ok'] and wgsl['ok'] and wgsl['failed']==0 and wgsl['checked']==1
    static = loft['l0_static']
    assert all(v['det'] for v in static['passes']) and static['max_storage_per_stage']<=8
    assert len(o['cells'])==16
    profiles = np.load(HERE/'optical_profiles.npz')
    for i,m in enumerate(o['methods']):
        for name,cell in o['cells'].items():
            a = profiles[name+'_rmse'][i]
            np.testing.assert_allclose(np.sqrt(np.mean(a*a)),cell[m]['rgb_rmse'],rtol=1e-8)
        rs = np.array([c[m]['rgb_rmse'] for c in o['cells'].values()])
        np.testing.assert_allclose(np.sqrt(np.mean(rs*rs)),o['pooled'][m],rtol=1e-8)
    amplitude = {m:dict(mean_abs_pct=float(np.mean([c[m]['mean_abs_peak_pct'] for c in o['cells'].values()])),
        worst_abs_pct=max(c[m]['worst_abs_peak_pct'] for c in o['cells'].values())) for m in o['methods']}
    text(82,65,'APPEARANCE     /     MICROGEOMETRY',24,TEAL,'b')
    text(2758,65,'GNM     •     1,728 profiles     •     139,968 RGB samples',25,MUTED,'r','rm')
    text(82,135,'Exact-arclength buckling with two GGX samples per light',61,INK,'s')
    line(82,188,2758,188,INK,2)
    geometry(p)
    table(o)
    line(82,1168,2758,1168,'#90a5a6',1.6)
    zoom(z,g)
    precision(o,d)
    line(82,1922,2758,1922,INK,1.6)
    text(82,1963,'Hermite uses visibility derivatives at the two Jacobi nodes. The 256-sample reference integrates projected profiles without self-occlusion.',25,INK)
    text(2758,1963,'LANE 12    /    CPU',23,TEAL,'b','rm')
    fig = IM.resize((W,H),Image.Resampling.LANCZOS)
    fig.save(HERE/'buckling_egsr_proof.webp',quality=95,method=6)
    cache = HERE/'.runtime'
    cache.mkdir(exist_ok=True)
    fig.resize((1420,1005),Image.Resampling.LANCZOS).save(cache/'proof_review.webp',quality=95)
    tests = dict(weighted_below_15=p['new']['f32_weighted_rms_pct']<15,
                 length_below_0_001=p['arclength']['max_length_error_pct']<.001,
                 rigid_zero=p['rigid']['nonzero_q']==0,
                 win_25_each=o['wins_at_least_25_pct']==16,
                 primary_zoom_below_0_5=z['max_drift_pct']['hermite']<.5,
                 lane_c_zoom_below_0_5=z['max_drift_pct']['lane_c']<.5,
                 opposed75_hermite_below_0_5=z['opposed75_max_drift_pct']['hermite']<.5,
                 opposed75_posthoc_below_0_5=g['angles']['75']['maxima']['drift_pct']<.5,
                 static_checks=True,gpu_ms_below_1=None,gpu_parity=None)
    result = dict(scope='CPU study and offline Loft validation',gpu_measured=False,gpu_ms=None,
        gates=tests,phase=p,**scores,peak_error=amplitude,grazing_posthoc=g,demo_parity=d,
        loft=loft,wgsl=wgsl)
    result.update(read('ablation.json'))
    result['six_columns'] = read('plate_metrics.json')
    result['sha256'] = {f.name:digest(f.name) for f in sorted(HERE.iterdir())
        if f.is_file() and f.suffix in {'.py','.wgsl','.loft','.bin','.npz','.webp'}}
    (HERE/'metrics_lane_12.json').write_text(json.dumps(result,indent=2,allow_nan=False)+'\n')
    print(json.dumps(dict(gates=tests,peaks=amplitude),indent=2))


if __name__ == '__main__':
    main()
