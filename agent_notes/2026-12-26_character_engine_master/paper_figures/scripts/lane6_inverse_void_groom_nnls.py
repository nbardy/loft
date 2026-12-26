"""CPU falsifier for Boolean bundle inversion. Run with ./cpu inverse_void_groom_nnls.py."""
import json
from pathlib import Path

import numpy as np
from scipy.linalg import solve_triangular
from scipy.optimize import nnls

ROOT = Path(__file__).resolve().parent
PITCH = .328125 / 16  # mm per unit, 16 samples per portrait pixel
W, H, CELL, GUARD = 512, 1536, 32, 160
REPS, SEED, SEG = 10, 726119, 16
NC = (W + 2 * GUARD) // CELL
VIEWS = np.array([(0., 0.), (.4, -.22), (-.35, .30), (.48, .24), (-.53, -.19),
                  (.07, -.56), (-.21, .54), (.67, -.38)])
STYLES = ['Swept clumps', 'Sparse hairline', 'Scar parting']
METHODS = ['reference', 'density', 'pair', 'copies']
FAMILIES = ['clumped', 'splayed', 'curled', 'gravity', 'tapered', 'sparse']
# Nearest lattice vector at angles 0, 45, 90, 135 degrees. Every query is unordered.
LAGS = [(0, 0)] + [lag for d, a in [(2,1), (4,3), (8,6), (16,11)]
                   for lag in [(d,0), (a,a), (0,d), (a,-a)]]
BETA, ETA, LAG_WEIGHT = .002, .00004, .375
T = np.linspace(0, 1, SEG+1)[None, :]
J = np.array([-1, 0, 1])[:, None]
K = 2 * len(FAMILIES)
SCAR_HALF = 14  # forbidden open interval around x = W/2
# The guard is part of the root domain. Its outermost bundles can *also* point outward.
PAD = GUARD+192

def roots(style):
    # Each member of a triplet has root x offset -1, 0 or +1 and y offset 4*j.
    x = np.arange(-GUARD, W+GUARD).reshape(NC, CELL)
    legal = np.ones_like(x, dtype=bool)
    if style == 2:
        legal = np.abs(x-W//2) >= SCAR_HALF+1
    return [v[ok] for v, ok in zip(x, legal)]

def template(k):
    """Dictionary of equal-work triads, in lattice units, two signs per family."""
    side = 2*(k % 2)-1
    f = k//2
    angle, length, lift, diameter, taper = [
        (42, 124, 23, 72, .39), (30, 112, 24, 65, .42), (18, 131, 27, 71, .36),
        (25, 140, 29, 70, .34), (37, 106, 17, 58, .72), (16, 73, 15, 45, .63)
    ][f]
    u, j = T, J
    a = np.deg2rad(angle)
    arc = length*u*(1-.032*j)
    if f == 0:
        dev = 2.2*np.sin(2*np.pi*u) + j*(1-np.exp(-11*u))*1.6
    elif f == 1:
        dev = 4*np.sin(np.pi*u) + j*20*u**1.1
    elif f == 2:
        dev = 10*np.sin(3.2*np.pi*u) + 3*j*u
    elif f == 3:
        dev = 24*u*(1-u) + j*6*u - 12*u**3
    elif f == 4:
        dev = 2*np.sin(2.6*np.pi*u) + 7*j*u
    else:
        dev = 8*u*(1-u) + 16*j*u
    x = j + side*(np.sin(a)*arc + np.cos(a)*dev)
    y = 4*j + np.cos(a)*arc - np.sin(a)*dev
    z = lift*(1-(1-u)**2) + (1.3*j+3)*np.sin(np.pi*u)
    r = diameter/(2000*PITCH)*(1-taper*u**2.7) * (1+j*.025)
    return np.stack((x, y, z, r), -1)

def authored(style, index):
    """Independent hand-authored swept, vellus, and parted centerlines with random marks."""
    # No dictionary templates, sampled bundle counts or optimized parameters enter the target.
    rng = np.random.default_rng(51502 + 100*style + index)
    t, j = T, J
    wave = rng.uniform(0, 2*np.pi)
    if style == 0:
        side = 1
        fine = index % 5 == 0
        a, length, rise, width = (25,119,25,67) if fine else (43,127,22,73)
        bow = 2.6*np.sin(2*np.pi*t+.3)*t**.3 + .65*np.sin(np.pi*t)
        separate = (17*t**1.3) if fine else 2.1*(1-np.exp(-9*t))
        sharpen = .40
    elif style == 1:
        side = -1
        fine = index % 4 == 0
        a, length, rise, width = (13,74,15,46) if fine else (36,110,18,59)
        bow = np.sin(2.7*np.pi*t)*2 + 1.4*t*(1-t)
        separate = (14 if fine else 7)*t**.91
        sharpen = .69
    else:
        side = 2*(index % 2)-1
        fine = (index//2) % 4 == 0
        a, length, rise, width = (21,129,26,70) if fine else (25,140,28,69)
        bow = 9*np.sin(3.25*np.pi*t) if fine else 7.4*np.sin(1.35*np.pi*t)-6*t**2
        separate = (3.6 if fine else 6.5)*t
        sharpen = .36
    theta = np.deg2rad(a+rng.uniform(-3, 3))
    run = t*(length+rng.uniform(-5,5))*(1-.027*j)
    across = bow + j*separate + t*1.4*np.sin(wave+5*t+.3*j)
    x = j + side*(run*np.sin(theta) + across*np.cos(theta))
    y = 4*j + run*np.cos(theta) - across*np.sin(theta)
    z = rise*(2*t-t*t) + (2.6+j)*np.sin(np.pi*t) + rng.uniform(-1.5, 1.5)*t
    r = (width+rng.uniform(-2,2))/(2000*PITCH)*(1-sharpen*t**2.55)*(1-.024*j)
    return np.stack((x, y, z, r), -1)

def copies(sign):
    # Conventional repeated guide with a common wave. Three strands and the same 16 segments.
    t, j = T, J
    x = j + sign*(54*t + 5*np.sin(2.3*np.pi*t) + 6*j*t)
    y = 4*j + 109*t*(1+.032*j)
    z = 24*t*(2-t)+0*j
    r = 66/(2000*PITCH)*(1-.5*t*t)+0*j
    return np.stack((x, y, z, r), -1)

def raster(curves, view):
    """Orthographic intersection with the union of continuously tapered swept spheres."""
    q = np.asarray(view)
    m = np.eye(2) - np.outer(q, q)/(1+q@q)
    xy = curves[..., :2] + curves[..., 2:3]*q
    radius = curves[..., 3]
    # Conservative 4-sample halo for oblique projection, extra space for the largest pair lag.
    lo = np.floor(xy.min((0,1))).astype(int) - 21
    hi = np.ceil(xy.max((0,1))).astype(int) + 22
    mask = np.zeros(hi-lo, bool)
    xy -= lo
    for strand, rs in zip(xy, radius):
        for p, e, r, s in zip(strand, strand[1:], rs, rs[1:]):
            a,b = np.floor(np.minimum(p,e)).astype(int)-4
            c,d = np.ceil(np.maximum(p,e)).astype(int)+5
            x = np.arange(a,c)[:,None]-p[0]
            y = np.arange(b,d)[None,:]-p[1]
            v, dr = e-p, s-r
            h = m@v
            denom = v@h-dr*dr
            assert denom > 0
            # Minimize squared distance to the ray minus the squared radius, not distance alone.
            u = np.clip((h[0]*x+h[1]*y+r*dr)/denom,0,1)
            dx, dy = x-u*v[0], y-u*v[1]
            mask[a:c,b:d] |= m[0,0]*dx*dx+2*m[0,1]*dx*dy+m[1,1]*dy*dy <= (r+u*dr)**2
    ix, iy = np.nonzero(mask)
    assert np.max(np.abs(ix+lo[0])) < PAD-GUARD and np.max(np.abs(iy+lo[1])) < PAD
    offsets = (ix+lo[0])*(H+2*PAD)+(iy+lo[1])
    return mask, lo[0], offsets

def capacity(stamps, valid):
    """A[lag, x, cell, family] exactly sums all legal integer translations of a stamp."""
    x = np.arange(W)[:,None]
    start = np.array([v.min() for v in valid])
    end = np.array([v.max() for v in valid])
    assert all(np.all(np.diff(v)==1) for v in valid)
    A = np.empty((len(LAGS),W,NC,K))
    for k,(mask, left, _) in enumerate(stamps):
        a = (x-end-left).clip(0,len(mask))
        b = (x-start-left+1).clip(0,len(mask))
        for l,(dx,dy) in enumerate(LAGS):
            # The 21-sample blank rim makes a circular shift exactly a zero-padded shift.
            kernel = (mask & np.roll(mask, (-dx,-dy), (0,1))).sum(axis=1)
            cumul = np.r_[0, kernel.cumsum()]
            A[l,:,:,k] = (cumul[b]-cumul[a])/((end-start+1)*H)
    return A.reshape(len(LAGS),W,-1)

def reference_sites(style, valid, rep):
    rng = np.random.default_rng(SEED+100*style+rep)
    sites = []
    for v in valid:
        x = (v.mean()-W/2)/W
        # Author follicle counts on the scalp. There is no camera-space alpha anywhere.
        if style == 0:
            count = 65*(1+.09*np.sin(4.7*x))
        elif style == 1:
            count = np.interp(x, [-.8,-.42,-.32,-.22,-.03,.11,.35,.85],
                              [0, 1, 7, 24, 58, 80, 84, 78])
        else:
            count = np.interp(abs(x), [0,.045,.105,.23,.9], [0,39,66,60,61])
        n = rng.poisson(count*len(v)/CELL)
        k = rng.integers(0,16,n)
        if style == 2:
            k = k//2*2+int(x>0)
        sites.append(np.stack((rng.choice(v,n), rng.integers(H,size=n), k),axis=1))
    return np.vstack(sites)

def synth_sites(style, valid, rates, rep):
    rng = np.random.default_rng(SEED+10000+100*style+rep)
    # Random-phase balanced rounding fixes the total while leaving fractional cell counts unbiased.
    counts = np.diff(np.floor(np.r_[0,rates.cumsum()]+rng.random())).astype(int).reshape(NC,K)
    result = []
    for n, v in zip(counts, valid):
        m = n.sum()
        result.append(np.stack((rng.choice(v,m), rng.integers(H,size=m),
                                np.repeat(np.arange(K),n)),axis=1))
    return np.vstack(result)

def render(sites, stamps):
    # A pooled set of independent y-periodic tiles, always projected from the *same* 3D sites.
    clear = np.ones((W+2*PAD,H+2*PAD),bool)
    flat = clear.ravel()
    for k,(_,_,offsets) in enumerate(stamps):
        x, y, _ = sites[sites[:,2]==k].T
        centers = (x+PAD)*(H+2*PAD)+(y+PAD)
        for i in range(0,len(centers),256):
            flat[centers[i:i+256,None]+offsets] = False
    crop = clear[PAD:-PAD]
    crop[:,PAD:2*PAD] &= crop[:,PAD+H:]
    crop[:,H:H+PAD] &= crop[:,:PAD]
    return crop[:,PAD:PAD+H].copy()

def statistics(clear):
    out = np.zeros((len(LAGS),W))
    first = np.packbits(clear,axis=1)
    for l,(dx,dy) in enumerate(LAGS):
        n = W-dx
        second = np.packbits(np.roll(clear[dx:],-dy,axis=1),axis=1) if dy else first[dx:]
        out[l,:n] = np.bitwise_count(first[:n] & second).sum(axis=1)/H
    return out

def fit(training, A, use_pairs, budget=None):
    # Comparable dimensionless weights for a nominal load of 64 families per 32 x H cell.
    scale = 64.
    dim = K*NC
    gram = np.zeros((dim,dim))
    rhs = np.zeros(dim)
    for obs, design in zip(training, A):
        singles = np.maximum(obs[0], .5/(H*REPS))
        for l,(dx,_) in enumerate(LAGS if use_pairs else LAGS[:1]):
            n = W-dx
            if l:
                y = np.log(np.maximum(obs[l,:n], .5/(H*REPS))/(singles[:n]*singles[dx:]))
            else:
                y = -np.log(singles)
            w = (LAG_WEIGHT if l else 1.)/np.sqrt(3*W)
            X = design[l,:n]*(w*scale)
            gram += X.T@X
            rhs += X.T@(y*w)
    L = np.kron(np.diff(np.eye(NC),axis=0),np.eye(K))
    gram += BETA/NC*(L.T@L+1e-5*np.eye(dim))
    rhs -= ETA/(2*NC)
    # R^T R=Gram, R^T b=rhs converts even the L1 term exactly on the nonnegative orthant.
    R = np.linalg.cholesky(gram).T
    def solve(dual):
        b = solve_triangular(R.T, rhs-dual, lower=True)
        return nnls(R,b,maxiter=20*dim)[0]
    dual = 0.
    sol = solve(dual)
    uncapped = sol.sum()*scale
    if budget is not None and uncapped > budget:
        lo, hi = 0., rhs.max()
        for _ in range(32):
            mid = (lo+hi)/2
            if solve(mid).sum()*scale > budget:
                lo = mid
            else:
                hi = mid
        dual, sol = hi,solve(hi)
    g = gram@sol-rhs+dual
    kkt = np.max(np.abs(np.minimum(g,sol)))
    assert kkt < 1e-8
    return sol*scale, dict(uncapped_bundles=float(uncapped), bundles=float(sol.sum()*scale),
                           dual=float(dual), max_kkt=float(kkt))

def summary(obs):
    return np.stack([obs[...,l,:W-dx].mean(axis=-1) for l,(dx,_) in enumerate(LAGS)],axis=-1)

def expected(design, rates):
    """Poisson prediction before integer realization. Keep this diagnostic separate."""
    optical = design @ rates
    clear = np.zeros_like(optical)
    for l,(dx,_) in enumerate(LAGS):
        n = W-dx
        shared = optical[l,:n]
        assert np.all(shared <= np.minimum(optical[0,:n], optical[0,dx:])+1e-12)
        clear[l,:n] = np.exp(shared-optical[0,:n]-optical[0,dx:])
    return summary(clear)

def errors(obs):
    # ... x method x view x lag
    delta = obs-obs[...,0:1,:,:]
    pair = delta[...,1:].reshape(delta.shape[:-1]+(4,4))
    return dict(gap_mae=np.abs(pair).mean(axis=(-1,-2,-3)),
                opacity_mae=np.abs(delta[...,0]).mean(axis=-1),
                anisotropy_mae=np.abs(pair-pair.mean(axis=-1,keepdims=True)).mean(axis=(-1,-2,-3)))

def boundary(profile):
    # Largest adjacent jump between consecutive 0.328 mm strips in the y-averaged opacity.
    means = profile[...,0,:].reshape(4,5,-1,16).mean(axis=-1)
    slope = np.abs(np.diff(means,axis=-1))
    return dict(max_step=slope.max(axis=(1,2)), max_extra_step=(slope-slope[:1]).max(axis=(1,2)),
                strip_opacity_mae=np.abs(means-means[:1]).mean(axis=(1,2)))

def run():
    refshape = [[authored(s,i) for i in range(16)] for s in range(3)]
    templates = [template(k) for k in range(K)]
    replicated = [copies(-1),copies(1)]
    results, raw, proof, assets = [], [], [], {}
    for s,style in enumerate(STYLES):
        print('Training',style,flush=True)
        valid = roots(s)
        ref = [reference_sites(s,valid,r) for r in range(REPS)]
        training, A = [], []
        for v in VIEWS[:3]:
            stamp = [raster(c,v) for c in refshape[s]]
            training.append(np.mean([statistics(render(sites,stamp)) for sites in ref],axis=0))
            A.append(capacity([raster(c,v) for c in templates],valid))
        d, dd = fit(training,A,False)
        p, pd = fit(training,A,True,budget=d.sum())
        del A
        # Equal-cost copies deliberately inherit all inferred root positions; only the shapes differ.
        density = [synth_sites(s,valid,d,r) for r in range(REPS)]
        pair = [synth_sites(s,valid,p,r) for r in range(REPS)]
        duplicate = [sites.copy() for sites in pair]
        for sites in duplicate:
            sites[:,2] = sites[:,0] >= W//2 if s==2 else int(s==0)
        methods = [ref,density,pair,duplicate]
        counts = np.array([[len(a) for a in m] for m in methods])
        assert np.all(counts[2]<=counts[1]) and np.array_equal(counts[2],counts[3])
        bad = [int(sum(np.count_nonzero(np.abs(a[:,0,None]+J.ravel()-W//2)<SCAR_HALF)
                       for a in m)) for m in methods] if s==2 else [0]*4
        assert sum(bad)==0
        assets[f'lambda_{s}'] = np.stack((d,p)).reshape(2,NC,K)
        assets[f'reference_shapes_{s}'] = np.array(refshape[s])
        for m,group in enumerate(methods):
            assets[f'sites_{s}_{m}'] = group[0]
        held = np.zeros((4,REPS,5,len(LAGS),W))
        sample, poisson = [], []
        print('Held out',style, dd, pd,flush=True)
        for i,v in enumerate(VIEWS[3:]):
            ts = [raster(c,v) for c in templates]
            design = capacity(ts,valid)
            poisson.append([expected(design,rates) for rates in (d,p)])
            del design
            stamps = [[raster(c,v) for c in refshape[s]],ts,ts,[raster(c,v) for c in replicated]]
            for m,group in enumerate(methods):
                for rep,sites in enumerate(group):
                    clear = render(sites,stamps[m])
                    if i==rep==0:
                        sample.append(clear[:,H//2-160:H//2+160].T.astype('u1')*255)
                    held[m,rep,i] = statistics(clear)
        proof.append(sample)
        avg = held.mean(axis=1)
        per = summary(held)
        raw.append(per)
        score = errors(per.mean(axis=1))
        singles = errors(per.transpose(1,0,2,3))
        expected_stats = np.concatenate((per[:1].mean(axis=1),np.swapaxes(poisson,0,1)))
        # Local diagnostic averages within 32-sample root cells before taking absolute errors.
        local = []
        for l,(dx,_) in enumerate(LAGS[1:],start=1):
            for left in range(0,W-dx,CELL):
                segment = avg[:,:,l,left:min(W-dx,left+CELL)]
                local.append(np.abs((segment-segment[:1]).mean(axis=-1)))
        name = dict(style=style,density_solve=dd,pair_solve=pd, mean_bundles=counts.mean(axis=1),
                    counts=counts, scar_violations=bad, **score, **boundary(avg),
                    local_gap_mae=np.mean(local,axis=(0,2)),
                    poisson_diagnostic_reference_density_pair=errors(expected_stats),
                    individual_tiles={k:v.mean(axis=0) for k,v in singles.items()},
                    per_view_gap_mae=np.abs((per-per[:1]).mean(axis=1)[:,:,1:]).mean(axis=-1),
                    per_view_opacity=1-per.mean(axis=1)[:,:,0],
                    gap_reduction=1-score['gap_mae'][2]/score['gap_mae'][1])
        print(style,score,flush=True)
        results.append(name)
        assets[f'heldout_profiles_{s}'] = avg
    raw = np.stack(raw)  # style x method x rep x view x lag
    pooled = errors(raw.mean(axis=2))
    score = {k:v.mean(axis=0) for k,v in pooled.items()}
    gain = 1-score['gap_mae'][2]/score['gap_mae'][1]
    # Paired tile bootstrap includes reference variation, conditioned on the fitted rates.
    idx = np.random.default_rng(7796).integers(0,REPS,size=(500,REPS))
    bootstrap = errors(raw[:,:,idx].mean(axis=3).transpose(0,2,1,3,4))['gap_mae'].mean(axis=0)
    ci = np.quantile(1-bootstrap[:,2]/bootstrap[:,1],[.025,.975])
    gates = dict(gap_40=bool(gain>=.4),opacity_2pp=bool(score['opacity_mae'][2]<=.02),
                 scar_zero=bool(results[-1]['scar_violations'][2]==0),within_density_budget=True)
    report = dict(methods=METHODS,styles=results,**score,gap_reduction=gain,paired_tile_95=ci,
                  gates=gates, families=FAMILIES,pitch_mm=PITCH,train=VIEWS[:3],heldout=VIEWS[3:],
                  y_period=H,width=W,replicates=REPS,segments=SEG,seed=SEED,lag_offsets=LAGS[1:],
                  beta=BETA,eta=ETA,pair_weight=LAG_WEIGHT,scar_half_width_mm=PITCH*SCAR_HALF)
    (ROOT/'inverse_metrics.json').write_text(json.dumps(report,indent=2,allow_nan=False,
                                               default=lambda v:v.tolist())+'\n')
    np.savez_compressed(ROOT/'inverse_proof.npz',clear=np.array(proof),observations=raw,
                        dictionary=np.array(templates),copies=np.array(replicated),**assets)
    print(score,'relative gain',gain,'CI',ci,'gates',gates)

if __name__ == '__main__':
    run()
