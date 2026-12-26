"""Lane 12. Projected microprofile integration, in linear RGB. CPU only.

The reference evaluates the rotated frame directly. No pole code, normal-moment
closure or response lookup is used to form the reference. Run after the phase bake.
"""
from pathlib import Path
import hashlib
import json
import platform
import numpy as np
import scipy
from scipy.special import roots_hermitenorm, roots_legendre

HERE = Path(__file__).resolve().parent
TAU = 2*np.pi
Y = np.array([.2126,.7152,.0722])
# Authored reflectances and GGX widths. Interlace alternates warp and weft
# at different material probes, never two BRDFs in one two-node evaluation.
MATERIALS = {
    'dark': ([.081,.038,.024], .25, .25),
    'fair': ([.53,.29,.20], .2304, .2304),
    'silk': ([.065,.26,.31], .15, .32),
    'leather': ([.154,.052,.022], .32, .19),
}
# Polar angle from V, azimuth, linear RGB integrated energy, isotropic half-vector
# variance. A finite panel uses the same broadening on reference and estimators.
RIGS = {
    'sun': [(30,0,[3.3,2.95,2.49],0.)],
    'studio': [(40,0,[2.95,2.66,2.34],(.32**2+.28**2)/12),
               (49,161,[.72,.88,1.12],(.09**2+.28**2)/12),
               (101,104,[1.12,.82,.58],(.10**2+.24**2)/12)],
    'rim': [(75,0,[3.35,2.95,2.64],0.)],
    'hdr8': [(-35,0,[5.8,4.25,2.82],.25/1800),
             (34,37,[.38,.67,1.25],.25/18),
             (73,85,[.35,.46,.74],.25/32),
             (76,178,[.9,.48,.19],.25/210),
             (106,24,[1.1,1.15,1.27],.25/125),
             (122,237,[.12,.22,.45],.25/9),
             (51,303,[.07,.047,.041],.25/11),
             (138,148,[.026,.032,.051],.25/6)],
}
GRAZING = [(150,0,[3.35,2.95,2.64],0.)]
EXCESS = [.00225,.00616,.015,.02808]
ROLL = [0,45,80]
ANGLES = np.linspace(-.66,.66,81)
METHODS = ('gaussian','lean','toksvig','equal','bare','lane_c','hermite')
F32 = np.float32
F64 = np.float64


def unit_direction(polar, azimuth):
    p, a = np.deg2rad([polar,azimuth])
    return np.array([np.sin(p)*np.cos(a), np.sin(p)*np.sin(a), np.cos(p)])


def environment():
    # Discretize the analytic SG map solely for archiving and energy validation.
    # The evaluator uses the eight integrated lobes, with no texel gathering.
    h,w = 256,512
    phi = TAU*(np.arange(w)+.5)/w-np.pi
    t = np.pi*(np.arange(h)[:,None]+.5)/h
    v = np.stack(np.broadcast_arrays(np.sin(t)*np.cos(phi), np.sin(t)*np.sin(phi), np.cos(t)), -1)
    image = np.zeros((h,w,3))
    energy = np.zeros(3)
    for p,a,rgb,var in RIGS['hdr8']:
        concentration = .25/var
        norm = concentration / (TAU * -np.expm1(-2*concentration))
        image += (norm*np.exp(concentration*(v@unit_direction(p,a)-1)))[...,None]*rgb
        energy += rgb
    measured = (image*np.sin(t)[...,None]).sum((0,1))*(TAU/w)*(np.pi/h)
    np.savez_compressed(HERE/'hdr8.npz',linear_rgb=image.astype('f'))
    return dict(source='authored spherical Gaussian mixture',width=w,height=h,
                integrated_rgb=energy.tolist(),raster_integral_rgb=measured.tolist(),
                peak_Y=float((image@Y).max()),median_Y=float(np.median(image@Y)),
                peak_over_median=float((image@Y).max()/np.median(image@Y)))


def lookup():
    table = np.fromfile(HERE/'ArclengthLUT.bin','<f4')
    assert table.size == 256 and np.all(np.diff(table)>0)
    k = np.sqrt(4*np.array(EXCESS,dtype='f'))*255
    i = k.astype(int)
    return table[i]+(k-i.astype('f'))*(table[i+1]-table[i])


def smooth(x, a, b):
    r = np.clip((x-a)/(b-a),0,1)
    return r*r*(3-2*r)


def pixel(q, phase, a, b, dtype):
    q,phase,a,b = [np.asarray(x,dtype) for x in (q,phase,a,b)]
    def harmonic(n):
        return np.cos(n*phase)*np.sinc(n*a/dtype(TAU))*np.sinc(n*b/dtype(TAU))
    c = harmonic(1)
    mu = q*c
    m2 = .5*q*q*(1+harmonic(2))
    m3 = .25*q*q*q*(3*c+harmonic(3))
    var = np.maximum(m2-mu*mu,0)
    mid = .5*((m3-2*mu*m2+mu**3)/np.maximum(var,1e-7)-mu)
    rad = np.sqrt(mid*mid+var)
    weight = np.where(var<=1e-7,dtype(1),np.clip(.5+.5*mid/np.maximum(rad,1e-12),0,1))
    blend = smooth(var,1e-7,2e-6)
    lo, hi = mu+blend*(mid-rad), mu+blend*(mid+rad)
    alpha = np.arccos(np.clip(lo/q,-1,1))
    beta = np.arccos(np.clip(hi/q,-1,1))
    residual = [harmonic(n)-weight*np.cos(n*alpha)-(1-weight)*np.cos(n*beta)
                for n in range(4,25)]
    assert weight.dtype == dtype and residual[0].dtype == dtype
    return q,lo,hi,weight,mu,var,residual


def frame(key, roll, angle, dtype):
    # N sweeps along the fold gradient T through the key half-vector.
    theta = dtype(np.deg2rad(key)/2)
    cp,sp = np.cos(theta),np.sin(theta)
    roll = np.deg2rad(np.asarray(roll,dtype))
    angle = np.asarray(angle,dtype)
    co,si = np.cos(angle),np.sin(angle)
    def project(direction):
        x,y,z = np.asarray(direction,dtype)
        across = cp*x-sp*z
        nz = sp*x+cp*z
        tx = np.cos(roll)*across+np.sin(roll)*y
        by = -np.sin(roll)*across+np.cos(roll)*y
        return co*tx-si*nz, by, si*tx+co*nz
    return project


def light(project, source, ax, ay, dtype):
    polar,azimuth,rgb,spread = source
    v = np.array([0,0,1],dtype=dtype)
    l = unit_direction(polar,azimuth).astype(dtype)
    h = (v+l)/np.linalg.norm(v+l)
    fresnel = dtype(.035)+dtype(.965)*(dtype(1)-h[2])**5
    color = np.array(rgb,dtype)
    return (project(h),project(v),project(l),fresnel,color,dtype(spread),ax,ay)


def widths(lamp):
    _,_,_,_,_,spread,ax,ay = lamp
    return np.sqrt(ax*ax+spread), np.sqrt(ay*ay+spread), (1+np.sqrt(np.sqrt(ax*ay)))**2/8


def direct(s, lamp, sample_axis=False):
    # Reference via unit normals and tangents, independently of the pole expansion.
    (hx,hy,hz),(vx,_,vz),(lx,_,lz),f,_,_,_,_ = lamp
    ax,ay,k = widths(lamp)
    if sample_axis:
        hx,hy,hz,vx,vz,lx,lz,ax,ay,k = [x[...,None] for x in (hx,hy,hz,vx,vz,lx,lz,ax,ay,k)]
    inv = 1/np.sqrt(1+s*s)
    nv = np.maximum((vz-vx*s)*inv,.001)
    nl = np.maximum((lz-lx*s)*inv,0)
    nh = (hz-hx*s)*inv
    th = (hx+hz*s)*inv
    den = nh**2+(th/ax)**2+(hy/ay)**2
    mask = nl / ((nv*(1-k)+k)*(nl*(1-k)+k))
    return (nh>0)*f*mask / (4*np.pi*ax*ay*den**2)


def node(s,lamp):
    (x,y,z),(vx,_,vz),(lx,_,lz),f,_,_,_,_ = lamp
    ax,ay,k = widths(lamp)
    inv = 1/np.sqrt(1+s*s)
    cv,cl = (vz-s*vx)*inv, (lz-s*lx)*inv
    nv,nl = np.maximum(cv,.001), np.maximum(cl,0)
    dv = np.where(cv>.001,-(vx+s*vz)*inv**3,0)
    dl = np.where(cl>0,-(lx+s*lz)*inv**3,0)
    av,al = nv*(1-k)+k, nl*(1-k)+k
    mask = nl/(av*al)
    derivative = (k*dl/al-nl*(1-k)*dv/av)/(av*al)
    den = (z-x*s)**2 + ((x+z*s)/ax)**2 + (y/ay)**2*(1+s*s)
    value = (z>x*s)*f*mask*((1+s*s)/den)**2/(4*np.pi*ax*ay)
    return value, mask, derivative


def series(rho, residual, order):
    r4 = (rho*rho)**2
    if order == 'period':
        # Full periods have e_(4j) = (-1)^(j+1) and zero otherwise.
        return r4/(1+r4),4*r4/(1+r4)**2
    p,d = residual[order-4], 0
    for e in reversed(residual[:order-4]):
        d = rho*(p+d)
        p = e+rho*p
    return r4*p,r4*(4*p+d)


def two_nodes(px,lamp,variants):
    q,lo,hi,w,_,_,errors = px
    low,m0,d0 = node(lo,lamp)
    high,m1,d1 = node(hi,lamp)
    base = w*low+(1-w)*high
    results = {'equal':.5*(low+high),'bare':base}
    (x,y,z),(vx,_,vz),(lx,_,lz),f,_,_,_,_ = lamp
    ax,ay,_ = widths(lamp)
    A = x*x+(z/ax)**2+(y/ay)**2
    B = x*z*(1/(ax*ax)-1)
    C = z*z+(x/ax)**2+(y/ay)**2
    u = -B/A
    t = np.sqrt(np.maximum(C/A-u*u,1e-10))
    pole = u+1j*t
    delta = np.sqrt(pole*pole-q*q)
    delta = np.where(delta.imag<0,-delta,delta)
    rho = q/(pole+delta)
    gain = smooth(z,.42,.55)*smooth(z-q*abs(x),0,.12)
    gain = gain*smooth(q,.02,.04)*smooth(hi-lo,.001,.005)
    gap = np.maximum(hi-lo,1e-5)
    dm = (m1-m0)/gap
    r = pole-lo
    H = m0+dm*r
    factor = (1+pole*pole)
    scale = -1/(4*t*t)
    # At a repeated pole evaluate the numerator and its derivative. The
    # quotient is at most cubic, so its two-node residual vanishes exactly.
    for name in variants:
        order = {'lane_c':12,'linear24':24,'hermite12':12,'hermite':24,'demo':'period'}[name]
        h,hprime = H,dm
        if name in ('hermite','hermite12'):
            # The mask has a kink at either clamped cosine. Use the secant on
            # crossing footprints, and when near-coincident nodes lose digits.
            strength = smooth(hi-lo,.015,.045)*(lz>q*abs(lx))*(vz>q*abs(vx)+.002)
            a = strength*(dm-d0)/gap
            b = strength*(d1+d0-2*dm)/(gap*gap)
            h = H+r*(r-gap)*(a+b*r)
            hprime = dm+(2*r-gap)*(a+b*r)+b*r*(r-gap)
        p,dp = series(rho,errors,order)
        first = -2*p/delta
        second = 2*(dp+p*pole/delta)/(delta*delta)
        D2 = scale*factor*factor*h
        D1 = scale*factor*(4*pole*h+factor*hprime)+1j*D2/t
        fix = 2*(D2*second+D1*first).real
        results[name] = np.maximum(0,base+gain*f*fix/(4*np.pi*ax*ay*A*A))
        assert results[name].dtype == q.dtype
    return results


def reference_slopes(params,order=16,secants=False):
    q,t,a,b = params
    x,w = roots_legendre(order)
    grid = (x[:,None]*a[...,None,None]+x*b[...,None,None])*.5
    grid = grid.reshape(*a.shape,-1)
    weights = np.broadcast_to(np.outer(w,w).ravel()/4,grid.shape).copy()
    period = (a==TAU)&(b==0)
    n = order*order
    grid[period] = TAU*(np.arange(n)+.5)/n
    weights[period] = 1/n
    phase = grid+t[...,None]
    if secants:
        # Uniform projected x in mm. Actual polygon edges, no normal formula.
        assert np.all(period)
        edges = np.arange(n+1)*(2/n)
        heights = q[...,None]/np.pi*np.sin(t[...,None]+np.pi*edges)
        return np.diff(heights,axis=-1)/np.diff(edges), weights
    return q[...,None]*np.cos(phase),weights


def evaluate(material,rig,params,roll,angle,weft,dtype,bench):
    color,ax,ay = MATERIALS[material]
    ax,ay = np.where(weft,ay,ax).astype(dtype), np.where(weft,ax,ay).astype(dtype)
    project = frame(rig[0][0],roll,angle,dtype)
    px = pixel(*params,dtype)
    q,lo,hi,w,mu,var,_ = px
    variants = ('lane_c','hermite')
    full = np.all(params[2]==TAU) and np.all(params[3]==0)
    if full:
        variants += ('demo',)
    if bench:
        slopes,weights = reference_slopes(params)
        gh,gw = roots_hermitenorm(32)
        gs = mu[...,None]+np.sqrt(var[...,None])*gh
        inv = weights/np.sqrt(1+slopes**2)
        nx,nz = (slopes*inv).sum(-1),inv.sum(-1)
        length = np.minimum(1,np.hypot(nx,nz))
        isotropic = 2*(1-length)/length
        if full:
            polygon,_ = reference_slopes(params,secants=True)
    result = {}
    macro = 0
    for source in rig:
        lamp = light(project,source,ax,ay,dtype)
        rgb = lamp[4]
        macro = macro + np.maximum(0,lamp[2][2])[...,None]*rgb*np.asarray(color,dtype)/np.pi
        vals = two_nodes(px,lamp,variants)
        if bench:
            vals['reference'] = (weights*direct(slopes,lamp,True)).sum(-1)
            vals['gaussian'] = (direct(gs,lamp,True)@(gw/np.sqrt(TAU)))
            vals['lean'] = direct(mu,(*lamp[:-2],np.sqrt(np.minimum(1,ax*ax+2*var)),ay))
            vals['toksvig'] = direct(nx/nz,(*lamp[:-2],
                np.sqrt(np.minimum(1,ax*ax+isotropic)),np.sqrt(np.minimum(1,ay*ay+isotropic))))
            if full:
                vals['polygon'] = (weights*direct(polygon,lamp,True)).sum(-1)
        for name,value in vals.items():
            result[name] = result.get(name,0)+value[...,None]*rgb
    assert result['hermite'].dtype == dtype and np.isfinite(result['hermite']).all()
    return result,macro


def probes(material,full):
    footprints = [(TAU,0.,.41)] if full else [
        (a,b,t) for a,b in [(1.8,.75),(3.9,1.35)] for t in [.21,1.16,2.27,4.92]]
    rows = [(q,t,a,b,roll,material=='silk' and (i+j+k)%2==1)
            for i,q in enumerate(lookup()) for j,roll in enumerate(ROLL)
            for k,(a,b,t) in enumerate(footprints)]
    q,t,a,b,roll,weft = np.array(rows).T[:,:,None]
    return (q,t,a,b),roll,weft.astype(bool)


def rmse(x):
    return float(np.sqrt(np.mean(x*x)))


def score(values,reference):
    e = values-reference
    peak = np.max(reference@Y,axis=1)
    rel = (np.max(values@Y,axis=1)-peak)/np.maximum(peak,1e-12)
    return dict(rgb_rmse=rmse(e),rgb_max_abs=float(np.max(abs(e))),
                mean_abs_peak_pct=float(100*np.mean(abs(rel))),worst_abs_peak_pct=float(100*np.max(abs(rel))),
                peak_signed_bias_pct=float(100*np.mean(rel)))


def higher_order(material,rig,full):
    params,roll,weft = probes(material,full)
    # Independent order check on every complete footprint and both partial
    # widths at the highest compression. Use the full angle range at stride 4.
    subset = slice(None) if full else slice(-24,None,3)
    p = tuple(a[subset] for a in params)
    project = frame(rig[0][0],roll[subset],ANGLES[::4],F64)
    _,x,y = MATERIALS[material]
    ax,ay = np.where(weft[subset],y,x),np.where(weft[subset],x,y)
    results = []
    for n in [16,32]:
        slopes,weights = reference_slopes(p,n)
        results.append(sum((weights*direct(slopes,light(project,s,ax,ay,F64),True)).sum(-1)[...,None]
                           *s[2] for s in rig))
    return results[1]-results[0]


def benchmark():
    cells,arrays,all_errors,parity,conv,poly,demo = {},{},[],[],[],[],[]
    for material in MATERIALS:
        for lighting,rig in RIGS.items():
            key = material+'_'+lighting
            packs = []
            for full in [True,False]:
                params,roll,weft = probes(material,full)
                args = material,rig,params,roll,ANGLES,weft
                spec,macro = evaluate(*args,F64,True)
                f32,macro32 = evaluate(*args,F32,False)
                pack = {m:spec[m] for m in (*METHODS,'reference')}
                pack['f32'] = f32['hermite']
                packs.append(pack)
                parity.append(f32['hermite']+macro32-(spec['hermite']+macro))
                conv.append(higher_order(material,rig,full))
                if full:
                    poly.append(spec['polygon']-spec['reference'])
                    demo.append([spec['demo']-spec['reference'],f32['demo']-spec['demo']])
                    arrays[key+'_period'] = np.stack([spec[m] for m in
                        ['reference','polygon','gaussian','lean','bare','lane_c','hermite','demo']])
            values = {k:np.concatenate([v[k] for v in packs]) for k in packs[0]}
            ref = values['reference']
            scores = {m:score(values[m],ref) for m in METHODS}
            scores['win_pct'] = 100*(1-scores['hermite']['rgb_rmse']/scores['gaussian']['rgb_rmse'])
            scores['lane_c_win_pct'] = 100*(1-scores['lane_c']['rgb_rmse']/scores['gaussian']['rgb_rmse'])
            scores['precision_rmse'] = rmse(values['f32']-values['hermite'])
            cells[key] = scores
            all_errors.append(np.stack([values[m]-ref for m in METHODS]))
            arrays[key+'_rmse'] = np.sqrt(np.mean(all_errors[-1]**2,axis=(2,3)))
            print(key, 'RGB RMSE',*[f'{m}={scores[m]["rgb_rmse"]:.6g}' for m in ('gaussian','lane_c','hermite')],flush=True)
    errors = np.stack(all_errors)
    pooled = {m:rmse(errors[:,i]) for i,m in enumerate(METHODS)}
    pooled['win_pct'] = 100*(1-pooled['hermite']/pooled['gaussian'])
    pooled['lane_c_win_pct'] = 100*(1-pooled['lane_c']/pooled['gaussian'])
    f = np.concatenate(parity)
    delta = np.concatenate(conv)
    d = np.array(demo)
    arrays['angle_rad'] = ANGLES
    arrays['f32_abs_error'] = np.abs(f)
    np.savez_compressed(HERE/'optical_profiles.npz',**arrays)
    return dict(cells=cells,pooled=pooled,profiles_per_cell=int(errors.shape[2]),
                angles_per_profile=len(ANGLES),methods=list(METHODS),
                period_array_order=['reference','polygon','gaussian','lean','bare','lane_c','hermite','demo'],
                max_pitch_shape_error_rgb=float(np.max(abs(np.array(poly)))),
                polygon_rmse=rmse(np.array(poly)),refinement_256_to_1024_rmse=rmse(delta),
                refinement_max_abs=float(np.max(abs(delta))),
                precision=dict(cpu_only=True,rmse=rmse(f),max_abs=float(np.max(abs(f))),
                               p99_abs=float(np.quantile(abs(f),.99)),values=f.size,
                               demo_period_rmse=rmse(d[:,1]),demo_period_max_abs=float(np.max(abs(d[:,1])))),
                demo_period_vs_reference_rmse=rmse(d[:,0]),
                wins_at_least_25_pct=sum(s['win_pct']>=25 for s in cells.values()))


def zoom(rig,tilt=0.):
    # Sweep field width, not wavelength. Mean over phase is invariant under
    # normalized convolution. Keep the material population fixed at all scales.
    widths_mm = np.geomspace(.2,20_000,101)
    phase = TAU*(np.arange(128)+.5)/128
    records = []
    for q in lookup():
        for roll in ROLL:
            diameter = widths_mm[:,None]*(TAU/(1024*2))
            a = diameter*np.cos(np.deg2rad(roll))
            b = diameter*np.sin(np.deg2rad(roll))
            t = phase+.33*diameter
            params = (np.asarray(q,F64),t,a,b)
            args = 'dark',rig,params,roll,tilt,False
            spec,macro = evaluate(*args,F64,False)
            mirror,macro32 = evaluate(*args,F32,False)
            spec['hermite32'] = mirror['hermite']+macro32-macro
            y = {k:((val+macro)@Y).mean(-1) for k,val in spec.items()}
            drift = {k:float(100*np.ptp(val)/np.mean(val)) for k,val in y.items()}
            records.append(dict(q=float(q),roll_deg=roll,drift_pct=drift,
                 Y={k:val.tolist() for k,val in y.items()}))
    return records


def dark_zoom():
    records = {k:zoom(r) for k,r in RIGS.items()}
    all_rows = sum(records.values(),[])
    worst = {m:max(row['drift_pct'][m] for row in all_rows) for m in all_rows[0]['Y']}
    stress = zoom(GRAZING)
    worst_grazing = {m:max(row['drift_pct'][m] for row in stress) for m in worst}
    by_light = {k:{m:max(row['drift_pct'][m] for row in rows) for m in worst} for k,rows in records.items()}
    np.savez_compressed(HERE/'zoom_curves.npz',width_mm=np.geomspace(.2,20000,101),
        **{k+'_'+m:np.array([r['Y'][m] for r in rows]) for k,rows in
           {**records,'opposed75':stress}.items() for m in worst})
    return dict(max_drift_pct=worst,by_light_max_pct=by_light,opposed75_max_drift_pct=worst_grazing,
                ratio_bare_to_hermite=worst['bare']/worst['hermite'],
                ratio_bare_to_lane_c=worst['bare']/worst['lane_c'],
                resolution=1024,phase_count=128,field_width_mm=[.2,20000],steps=101,wavelength_mm=2,
                rows={k:[{a:b for a,b in r.items() if a!='Y'} for r in rows]
                      for k,rows in {**records,'opposed75':stress}.items()})


def main():
    metadata = dict(protocol_sha256=hashlib.sha256((HERE/'PROTOCOL.md').read_bytes()).hexdigest(),
                    python=platform.python_version(),numpy=np.__version__,scipy=scipy.__version__,
                    materials=MATERIALS,light_columns=['polar_deg','azimuth_deg','rgb','half_vector_variance'],
                    lights=RIGS,opposed75=GRAZING,excess=EXCESS,q=lookup().tolist(),
                    azimuths_deg=ROLL,f0=.035,environment=environment(),gpu_measured=False)
    optics = benchmark()
    zoom_stats = dark_zoom()
    print('Pooled',optics['pooled'],'Precision',optics['precision'],'Zoom',zoom_stats['max_drift_pct'],
          'Double grazing',zoom_stats['opposed75_max_drift_pct'],flush=True)
    (HERE/'optics_metrics.json').write_text(json.dumps(dict(metadata=metadata,optics=optics,zoom=zoom_stats),
                                                   indent=2,allow_nan=False)+'\n')


if __name__ == '__main__':
    main()
