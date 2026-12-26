"""Lane 6. Run ./cpu nonexp_transport_bake.py to trace, fit, audit, bake and score."""
import hashlib
import json
from pathlib import Path
import numpy as np
from scipy.optimize import least_squares, minimize_scalar
from scipy.special import expit, i0e, roots_legendre

import micro_cylinders as mc
from micro_cylinders import ALPHA, ARC, BM, BN, DEPTHS, ETA, LIGHTS, PI, T

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[2]/'stdlib/materials/hair_marschner.wgsl'
TABLE = HERE/'tables/NonExpLockTransport.bin'
PIGMENTS = ['Chestnut', 'Espresso', 'Grey', 'Pale-Blonde']
PIGMENT_AMOUNT = np.array([[.48,.20],[1.6,.12],[.035,.012],[.085,.13]])
# B, G, R doublets. Each pair averages back to hair_sigma_from_melanin.
NM = np.arange(435, 636, 40)
SIGMA = (PIGMENT_AMOUNT @ np.array([[1.37,.697,.419],[1.05,.400,.187]])).repeat(2,axis=1)
SIGMA *= np.tile([1.12,.88],3)
BANDS = 6
LIGHT_NAMES = ['front', 'raking', 'backlit']
CAM = np.arange(2,6)  # negative slab normal
PROJECTED = np.abs(np.diff(np.sin(ARC*np.arange(9))))*PI/2
TRAIN = (4400, 4, 128, 48)
TEST = (6400, 10, 192, 64)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rms(a):
    return float(np.sqrt(np.mean(a**2)))


def rgb(a):
    return a.reshape(*a.shape[:-1],3,2).mean(-1)[...,::-1]


def phase(sigma, n=32):
    """Chiang projected single-fiber kernel integrated in flux measure.

    The polar variable of hair_mp integrates to unity in d(sin theta_i).
    Check the integral numerically *before* using it. hair_np uses a trimmed
    logistic, integrated by its periodic antiderivative, including shifted lobes.
    """
    x, w = roots_legendre(n)
    theta = PI*x/2
    so, co = np.sin(theta), np.cos(theta)
    # Uniform angular radiance gives incident measure cos(theta_o)^2 dtheta_o.
    h = np.sin(theta)
    measure = (w*co**2)[:,None]*(PI/4*w*co)[None,:]
    a, wa = roots_legendre(128)
    ci = np.sqrt(1.-a*a)
    width = .726*BM+.812*BM**2+3.7*BM**20
    mp_error = 0.
    for shift, factor in zip((-2,1,4,0),(1,.25,4,4)):
        v = width**2*factor
        angle = theta[:,None]+shift*ALPHA
        sa, ca = np.sin(angle), np.abs(np.cos(angle))
        mp = i0e(ci*ca/v)*np.exp(-.5*((ci-ca)**2+(a+sa)**2)/v)/(v*(-np.expm1(-2/v)))
        mp_error = max(mp_error, float(abs(mp@wa-1).max()))
    assert mp_error < 2.e-10
    s = .626657069*(.265*BN+1.194*BN**2+5.372*BN**22)
    def primitive(delta):
        turn = np.floor((delta+PI)/(2*PI))
        return turn + (expit((delta-turn*2*PI)/s)-expit(-PI/s))/np.tanh(PI/(2*s))

    gt = np.arcsin(h[None,:]*co[:,None]/np.sqrt(ETA**2-so[:,None]**2))
    cos_i = co[:,None]*np.sqrt(1-h*h)
    cos_t = np.sqrt(1-(1-cos_i**2)/ETA**2)
    fr = .5*(((cos_i-ETA*cos_t)/(cos_i+ETA*cos_t))**2+
             ((ETA*cos_i-cos_t)/(ETA*cos_i+cos_t))**2)
    path = 2*np.cos(gt)/np.sqrt(1-(so[:,None]/ETA)**2)
    f = fr[:,:,None]
    tr = np.exp(-path[:,:,None]*sigma.ravel())
    tt = (1-f)**2*tr
    bounce = f*tr
    loss = (1-f)*(1-tr)/(1-bounce)
    absorb = np.einsum('ij,ijb->b',measure,loss)
    col = np.zeros((sigma.size,8))
    np_error = 0.
    for p, attenuation in enumerate([f,tt,tt*bounce,tt*bounce**2/(1-bounce)]):
        prob = np.full((*fr.shape,8),1/8.)
        if p != 3:
            center = PI+2*p*gt-2*np.arcsin(h)+p*PI
            # Uniform incoming azimuth inside an internal flux cell (rotational symmetry).
            prob.fill(0.)
            for u, wt in zip((x+1)*.5*ARC, w*.5):
                at = ARC*np.arange(9)-u-center[:,:,None]
                prob += wt*np.diff(primitive(at),axis=-1)
            np_error = max(np_error, float(np.max(abs(prob.sum(-1)-1))))
        col += np.einsum('ij,ijb,ijd->bd',measure,attenuation,prob)
    phase8 = col[:,(np.arange(8)[:,None]-np.arange(8)) % 8]
    return np.kron(np.eye(4), phase8), absorb, mp_error, np_error


def law(rates, weights):
    mu = np.asarray(rates)
    w = np.asarray(weights)
    assert np.all(mu>0) and np.all(w>0) and abs(w.sum()-1)<1.e-12
    # Derivative ratio. These are size-biased rates, not freshly fitted weights.
    return mu, w, w*mu/(w@mu)


def survival(model):
    mu, wu, wc = model
    return np.stack((wu,wc)) @ np.exp(-mu[:,None]*T)


def fit(points):
    target = points[0]
    def decode(p):
        a, b, t = p
        return law([a,a+b],[t,1-t])
    sol = least_squares(lambda p: survival(decode(p))[0]-target, [.45,4.,.78],
                        bounds=([.001,.001,.001],[10.,200.,.999]), gtol=1.e-13)
    if not sol.success:
        raise ArithmeticError(sol.message)
    one = minimize_scalar(lambda r: rms(np.exp(-T*r)-target),bounds=(.01,10.),method='bounded')
    assert one.success
    return decode(sol.x), law([one.x],[1.])


def flights(model, depth):
    """Return B,G,E,D integrated exactly in zone depth and by quadrature in azimuth."""
    mu, wu, wc = model
    x, q = roots_legendre(64)
    b, g, e, d = np.zeros((32,8)),np.zeros((32,32)),np.zeros((8,32)),np.zeros((8,8))
    for i in range(8):
        cos_phi = np.abs(np.cos(ARC*(i+.5+x*.5)))
        area = q*cos_phi/(q@cos_phi)
        # First hits see boundary flux. After collision the azimuth density is uniform.
        a = mu[:,None]*(depth/4)/cos_phi
        stay = np.exp(-a)
        hit = -np.expm1(-a)
        avg = hit/a  # mean survival to the downstream face of a uniformly populated zone
        def u(p):
            return wu@p@area
        def c(p):
            return wc@p@(q*.5)
        d[i,i] = u(stay**4)
        order = np.arange(i,32,8)
        if i in CAM:
            order = order[::-1]
        for j, src in enumerate(order):
            b[src,i] = u(stay**j*hit)
            e[i,src] = c(avg*stay**(3-j))
            g[src,src] = c(1-avg)
            for k, dst in enumerate(order[j+1:]):
                g[dst,src] = c(avg*stay**k*hit)
    return b, g, e, d


def solve(model, phase32, absorb, audit=True):
    """Return [direct, once-or-more] x depth x spectrum x out x in."""
    out, once = [], []
    err, rho, low, residual = 0.,0.,1.,0.
    for depth in DEPTHS:
        b,g,e,d = flights(model, depth)
        gs, es = g@phase32, e@phase32
        inv_b = np.linalg.solve(np.eye(32)-gs, np.broadcast_to(b,es.swapaxes(1,2).shape))
        scattered = es@inv_b
        once.append(es@b)
        out.append(np.stack([np.broadcast_to(d,scattered.shape), scattered]))
        if audit:
            rho = max(rho,float(abs(np.linalg.eigvals(gs)).max()))
            low = min(low, *(float(o.min()) for o in (b,e,g,d,phase32,absorb,scattered)))
            residual = max(residual, float(abs(inv_b-gs@inv_b-b).max()))
            for total in (b.sum(0)+d.sum(0),g.sum(0)+e.sum(0),
                          phase32.sum(1)+absorb[:,None],gs.sum(1)+es.sum(1)+absorb[:,None],
                          scattered.sum(1)+d.sum(0)+absorb[:,None]*inv_b.sum(1)):
                err = max(err,float(abs(total-1).max()))
    if audit and not (rho<1 and low>=0 and err<1.e-10 and residual<1.e-10):
        raise ArithmeticError((rho,low,err,residual))
    stats = dict(rho_max=rho,min_entry=low,column_max_abs=err,solve_max_abs=residual)
    return np.stack(out,axis=1), np.stack(once), stats


def as_flux(response):
    # [depth, pigment*band, out, in] -> [light,depth,out,pigment,band]
    return response[..., list(LIGHTS)].transpose(3,0,2,1).reshape(3,5,8,4,6)


def radiance(flux):
    return rgb(flux[:,:,CAM])/PROJECTED[CAM,None,None]


def dataset(settings):
    seed, blocks, stacks, rays = settings
    paths, flux, steps, longest, tile = [], [], 0, 0, None
    for j in range(blocks):
        p,f,n,m,tile = mc.block(seed+j, stacks, rays, SIGMA)
        paths.append(p)
        flux.append(f)
        steps += n
        longest = max(longest,m)
        print(f'block {seed+j}   {n} flight calls   last order {m}')
    stats = dict(first_seed=seed, blocks=blocks, stacks_per_block=stacks, rays_per_stack=rays,
                 primary_per_light=blocks*stacks*rays, flights=steps, max_order=longest)
    return np.array(paths), np.array(flux), stats, tile


def stats_for_law(model, empirical):
    mu, wu, wc = model
    pred = survival(model)
    return dict(rate=mu.tolist(),weight_u=wu.tolist(),weight_c=wc.tolist(),
                heldout_Xu_rmse=rms(pred[0]-empirical[0]), heldout_Xc_rmse=rms(pred[1]-empirical[1]))


def score(reference, candidates):
    # [block, light, order class, depth, out, pigment, band]
    ref = reference.mean(0)
    ref_s = ref[:,1:].sum(1)
    ref_l = radiance(ref_s)
    ref_total = radiance(ref.sum(1))
    errors, primary, all_flux, per_cell = {}, {}, {}, []
    for name, (direct, scatter, once) in candidates.items():
        primary[name] = radiance(scatter)
        errors[name] = dict(scattered=rms(primary[name]-ref_l),
                            total=rms(radiance(direct+scatter)-ref_total),
                            one=rms(radiance(once)-radiance(ref[:,1])),
                            multiple=rms(radiance(scatter-once)-radiance(ref[:,2])))
        # Fixed integrated camera-side hemispherical flux per pigment and thickness.
        def flux(t):
            return rgb(t[2,:,CAM].sum(0)) @ np.array([.2126,.7152,.0722])
        all_flux[name] = {}
        for mode, m, true in [('total',direct+scatter,ref.sum(1)),('scattered',scatter,ref_s)]:
            val, target = flux(m),flux(true)
            rel = abs(val-target)/target
            all_flux[name][mode] = dict(estimate=val.tolist(),mc=target.tolist(),
                                      error=rel.tolist(),max_rel=float(rel.max()),
                                      mean_rel=float(rel.mean()))
    for p, pigment in enumerate(PIGMENTS):
        for l, light in enumerate(LIGHT_NAMES):
            for j, tau in enumerate(DEPTHS):
                err = {k:rms(v[l,j,:,p]-ref_l[l,j,:,p]) for k,v in primary.items()}
                per_cell.append(dict(pigment=pigment,light=light,tau=float(tau),
                                     scattered_rgb_rmse=err))
    blocks = np.array([radiance(b[:,1:].sum(1)) for b in reference])
    rng = np.random.default_rng(616)
    samples = rng.multinomial(len(blocks),np.full(len(blocks),1/len(blocks)),size=1000)/len(blocks)
    estimates = np.tensordot(samples,blocks,axes=1)
    boot = {name:np.sqrt(((L-estimates)**2).mean(axis=(1,2,3,4,5))) for name,L in primary.items()}
    gains = {}
    for name in ['single_xu','single_radiance']:
        gains[name] = dict(reduction=1-errors['renewal']['scattered']/errors[name]['scattered'],
                           total_reduction=1-errors['renewal']['total']/errors[name]['total'],
                           block_95=np.quantile(1-boot['renewal']/boot[name],[.025,.975]).tolist())
    return dict(rmse=errors, gain=gains, cells=per_cell,backlit=all_flux,
                mc_radiance_se_rms=rms(blocks.std(0,ddof=1))/np.sqrt(len(blocks)))


def main():
    sigma = np.r_[SIGMA.ravel(),0.]
    phase32, absorb, mp, np_err = phase(sigma)
    coarse = phase(sigma,20)[0]
    full, white = phase32[:-1], phase32[-1:]
    loss = absorb[:-1]
    train_p, train_f, train_info, _ = dataset(TRAIN)
    renewal, single = fit(train_p.mean(0))
    target = radiance(train_f.mean(0)[:,1:].sum(1))
    def calibrate(rate):
        sol = solve(law([rate],[1.]),full,loss,audit=False)[0]
        return rms(radiance(as_flux(sol[1]))-target)
    opt = minimize_scalar(calibrate, bounds=(.02,6.),method='bounded',options=dict(xatol=1.e-7))
    assert opt.success
    models = dict(renewal=renewal, single_xu=single, single_radiance=law([opt.x],[1.]))
    # Exercise the reciprocity relation in the lossless limit with a white field.
    furnace, _, white_stats = solve(renewal,white,absorb[-1:])
    rwhite = furnace.sum(0)[:,0]
    white_error = float(abs(rwhite@PROJECTED/PROJECTED-1).max())
    white_col = float(abs(rwhite.sum(1)-1).max())
    audits, candidates = {}, {}
    for key, model in models.items():
        result, once, audits[key] = solve(model, full,loss)
        if key=='renewal':
            TABLE.parent.mkdir(exist_ok=True)
            packed = result.reshape(2,5,4,6,8,8).transpose(2,1,3,4,5,0)
            packed.astype('<f4').tofile(TABLE)
            raw = np.fromfile(TABLE,dtype='<f4').reshape(4,5,6,8,8,2).astype(float)
            # Score exactly the bytes shipped to the shader, including the channel stride.
            restored = raw.transpose(5,1,0,2,3,4).reshape(result.shape)
            quant = float(abs(restored-result).max())
            assert quant < 6.e-8 and np.all(restored>=0)
            result = restored
        candidates[key] = as_flux(result[0]),as_flux(result[1]),as_flux(once)
    print('frozen rates', {k:m[0].tolist() for k,m in models.items()})
    p,f, info, tile = dataset(TEST)
    fit_stats = {k:stats_for_law(v,p.mean(0)) for k,v in models.items()}
    measured = score(f,candidates)
    gate = dict(rgb_gain=all(x['reduction']>=.30 for x in measured['gain'].values()),
                backlit_total=measured['backlit']['renewal']['total']['max_rel']<=.08,
                backlit_scattered=measured['backlit']['renewal']['scattered']['max_rel']<=.08,
                white=max(white_col,white_error)<=.02, storage=TABLE.stat().st_size<=16*1024**2)
    data = dict(gates=gate, passed=all(gate.values()), pigments=PIGMENTS,lights=LIGHT_NAMES,
                wavelength_nm=NM.tolist(),sigma=SIGMA.tolist(),depths=DEPTHS.tolist(), fit=fit_stats,
                phase=dict(mp_norm_error=mp,np_norm_error=np_err,
                           convergence_20_32=float(abs(coarse-phase32).max()),absorption=loss.reshape(4,6).tolist()),
                furnace=dict(field_max_rel=white_error,energy_max_abs=white_col,**white_stats),
                operators=audits, training=train_info,test=info,table_bytes=TABLE.stat().st_size,
                table_quant_max_abs=quant,table_sha256=sha(TABLE),shader_source_sha256=sha(SOURCE),
                **measured)
    (HERE/'transport_metrics.json').write_text(json.dumps(data,indent=2,allow_nan=False)+'\n')
    np.savez_compressed(HERE/'transport_proof.npz', grid=T, tile=tile, survival=p,
                        train_survival=train_p, train_flux=train_f, reference=f,
                        phase=phase32, white=furnace, projected=PROJECTED,
                        **{k:survival(v) for k,v in models.items()},
                        **{k+'_flux':np.stack(v) for k,v in candidates.items()})
    print(json.dumps(dict(gates=gate,fit=fit_stats,gain=measured['gain'],rmse=measured['rmse'],
                          white=data['furnace'],operators=audits),indent=2))


if __name__ == '__main__':
    main()
