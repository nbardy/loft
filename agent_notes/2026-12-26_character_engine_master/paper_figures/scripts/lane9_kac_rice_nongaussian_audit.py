"""Lane 9, CPU only. See REPORT.md for the experiment, assumptions and command.
Units: mm, dimensionless slopes, rad/mm. Numerical results carry tile, not hit, uncertainty.
"""
import hashlib
import json
import math
import os
import sys
from pathlib import Path

import numpy as np
import scipy
import PIL
from scipy import fft, integrate, special, spatial
from scipy.linalg import block_diag

HERE = Path(__file__).resolve().parent
METRICS = HERE / "metrics_lane_9.json"
FIGURE = HERE / "kac_rice_nongaussian_proof.webp"
SEED = 2026122609
L, N, BLOCKS = 3.2, 128, 16
K = 2*np.pi*fft.fftfreq(N, L/N)
X = np.arange(N)*L/N
kx, ky = K[None, :], K[:, None]
x, y = X[None, :], X[:, None]
RADIUS = np.array([0.006, 0.018, 0.054])
WIDTHS = np.array([.2, .4, .8, 1.6, *[3.2*i for i in
    (1,2,3,4,6,8,12,16,20,24,28,32,40,48,56,64,96,128,192,256,384,512,768,1024,1536,2048,3125,4096,5000,6250)]])
Z = np.array([[0.,0.],[1.,0.],[0.,1.],[1.,1.]])
Q = np.array([[0.,0.,.5],[0.,-1.,0.],[.5,0.,0.]])
THREADS = ['OPENBLAS_NUM_THREADS','OMP_NUM_THREADS','VECLIB_MAXIMUM_THREADS']
PREDICTIONS = dict(gaussian_error_ceiling=.05, max_iso_c_error=np.pi/3-1,
                   max_equal_mark_rms_change=np.sqrt(np.pi/3)-1,
                   prior_agreement_atol=1e-10, no_universal_kurtosis_rescue=True,
                   swept_light_radii=RADIUS, forecast_loft_zero_from_mm=1000*np.sqrt(64/(2**19*.075**2)))


def require(condition, evidence):
    if not condition:
        raise AssertionError(evidence)


def cook(eta):
    beta = 2*np.sqrt(eta/27)
    def f(u):
        z = (1+u*u*(1+1j*beta*u))**.5
        return (2/np.pi)*((1+1j*beta*u)/(z*(1+z))).real
    return integrate.quad(f, 0, np.inf, epsabs=2e-13, epsrel=2e-13, limit=250)[0]


def prior():
    curve, mismatch = [], []
    for t in np.linspace(0, .5, 201):
        d = 1-t+t*t
        eta = 27*(t*(1-t))**2/(4*d**3)
        m = (1-2*t)/(1-t*t)
        phi = 1. if t == 0 else (np.sqrt(1-t*t)*special.ellipe(m)
                                 - t*np.sqrt((1-t)/(1+t))*special.ellipk(m))
        c = cook(eta)
        mismatch.append(abs(c - 2*phi/(np.pi*np.sqrt(d))))
        curve.append([eta,c])
    a,b = np.array(curve).T
    chords = np.diff(b)/np.diff(a)
    require(max(mismatch) < 1e-10 and min(chords) > 0 and max(np.diff(chords)) < 0, max(mismatch))
    # Equal E[V] and E[V^2] fix every joint moment of (gradient, Hessian) through degree four.
    mixtures = []
    for v,w in [([1.,49.],[.5,.5]), ([16.,89.],[64/73,9/73])]:
        mixtures.append(dict(V=v,probability=w,EV=np.dot(w,v),EV2=np.dot(w,np.square(v)),
                             rho0=np.dot(w,np.sqrt(v))/np.pi**2))
    factor = mixtures[1]['rho0']/mixtures[0]['rho0']
    require(factor > 1.05/.95 and all(abs(m['EV']-25)<1e-12 and
            abs(m['EV2']-1201)<1e-10 for m in mixtures), mixtures)
    return curve, dict(max_abs_c_minus_elliptic=max(mismatch), t_samples=len(curve),
                       minimum_chord=min(chords),max_chord_increase=max(np.diff(chords)),
                       counterexample=mixtures,ratio=factor,minimax_relative_error=(factor-1)/(factor+1))


def filt(sx,sy):
    return np.exp(-.5*((kx*sx)**2+(ky*sy)**2))


def grain(rng, sx, sy):
    w = filt(sx,sy)
    return fft.ifft2(fft.fft2(rng.standard_normal((N,N)))*w).real/np.sqrt(np.mean(w*w))


# PSD is known before sampling. Independent normal coefficients are not RMS-normalized by tile.
def control_filter():
    p = sum(a*a*w*w/np.mean(w*w) for a,w in [
        (1.,filt(.047,.46)), (.82,filt(.55,.058)), (.065,filt(.05,.05))])
    p[N//2,:] = p[:,N//2] = 0
    return np.sqrt(p)


CONTROL = control_filter()


def gaussian(rng):
    return fft.ifft2(CONTROL*fft.fft2(rng.standard_normal((N,N)))).real


def local(rng, size):
    a,b = rng.uniform(0,L,2)
    i,j = np.where(abs((X-a+L/2)%L-L/2)<size)[0], np.where(abs((X-b+L/2)%L-L/2)<size)[0]
    return np.ix_(j,i), (x[:,i]-a+L/2)%L-L/2, (y[j,:]-b+L/2)%L-L/2


def pores(rng):
    h = .045*grain(rng,.045,.041)
    for _ in range(rng.poisson(4.8*L*L)):
        idx,u,v = local(rng,.48)
        r = rng.uniform(.032,.079)
        a = rng.normal(0,.32)
        t,w = np.cos(a)*u+np.sin(a)*v, -np.sin(a)*u+np.cos(a)*v
        r2 = (t/(r*rng.uniform(1.,1.55)))**2 + (w/r)**2
        h[idx] -= rng.lognormal(0,.43)*np.exp(-r2/2)
    for sign in [-1,1]:
        phase = 2*np.pi*(6*x+sign*10*y)/L + .72*grain(rng,.21,.21)+rng.uniform(0,2*np.pi)
        h -= .21*np.exp(3.8*(np.cos(phase)-1))
    return h


def cells(rng, density):
    seeds = rng.uniform(0,L,(max(4,rng.poisson(L*L*density)),2))
    points = np.stack(np.broadcast_arrays(x,y),-1)
    d,which = spatial.cKDTree(seeds,boxsize=L).query(points,k=2,workers=1)
    return d[...,1]-d[...,0], which[...,0], (points-seeds[which[...,0]]+L/2)%L-L/2, len(seeds)


def hide(rng):
    h = .075*grain(rng,.08,.052)
    for density,width,amp in [(2.6,.068,.85),(15.,.028,.32)]:
        gap,*_ = cells(rng,density)
        h -= amp*np.exp(-.5*(gap/width)**2)
    fold = 2*np.pi*(x+4*y)/L+1.2*grain(rng,.41,.18)+rng.uniform(0,2*np.pi)
    return h-.9*np.exp(3*(np.cos(fold)-1))


def bronze(rng):
    h = .024*grain(rng,.08,.046)
    for _ in range(rng.poisson(7*L*L)):
        r = rng.uniform(.09,.31)
        idx,u,v = local(rng,r)
        radius = 2.7*r
        # True spherical cap sag, additive at overlaps, zero outside the rim.
        h[idx] -= 16*(np.sqrt(radius**2-np.minimum(r*r,u*u+v*v))-np.sqrt(radius**2-r*r))
    for _ in range(rng.poisson(5.4*L*L)):
        idx,u,v = local(rng,1.45)
        s = rng.normal(.08,.06)
        h[idx] -= rng.lognormal(-1.45,.61)*np.exp(-.5*((u/rng.uniform(.14,.43))**2
                                                    +((v-s*u)/rng.uniform(.009,.028))**2))
    return h


def granite(rng):
    gap,j,uv,k = cells(rng,6.4)
    v = np.clip(rng.standard_t(2.4,(k,3)),-6,6)[j]
    h = np.clip(.4*v[...,0]+2.2*(v[...,1:]*uv).sum(-1),-1.45,1.45)
    return h-.62*np.exp(-.5*(gap/.026)**2)+.038*grain(rng,.043,.043)


def wrinkles(rng):
    p,q = rng.uniform(0,2*np.pi,2)
    a = 2*np.pi*(13*x+2*y)/L + .61*grain(rng,.21,.16)+p
    b = 2*np.pi*(8*y-2*x)/L + .45*grain(rng,.23,.25)+q
    return np.sin(a)+.29*np.cos(b)+.085*np.sin(2*a+.6*np.sin(b))+.025*grain(rng,.064,.054)


SURFACES = [('Gaussian',gaussian,0.,128),('Pores',pores,.026,40),
            ('Hide',hide,.030,40),('Bronze',bronze,.026,40),
            ('Granite',granite,.028,40),('Wrinkles',wrinkles,.021,40)]


def spectrum(rng, generator, sigma):
    a = fft.fft2(generator(rng))*filt(sigma,sigma)
    # Preserve one continuous trigonometric interpolant on every mesh.
    a[0,0] = 0
    a[N//2,:] = a[:,N//2] = 0
    return a


DERIV = [1j*kx,1j*ky,-kx**2,-kx*ky,-ky**2]


def derivatives(f, scale, hessian=False):
    def invert(d):
        if scale == 1:
            return fft.ifft2(f*d).real.copy()
        pad = N*(scale-1)//2
        return fft.ifft2(fft.ifftshift(np.pad(fft.fftshift(f*d),pad))).real.copy()*scale**2
    return tuple(invert(d) for d in DERIV[:5 if hessian else 2])


def pilot(index,generator,sigma):
    if index == 0:
        power = CONTROL**2/N**2
    else:
        rng = np.random.default_rng([SEED,index,0])
        power = sum(abs(spectrum(rng,generator,sigma)/N**2)**2 for _ in range(12))/12
    cov = np.array([[(power*a*b.conj()).real.sum() for b in DERIV] for a in DERIV])
    gain = .14/np.sqrt(np.trace(cov[:2,:2]))
    return gain, cov*gain**2


def root_measure(gx,gy,slopes):
    # Spatial triangles (00,10,01) and (11,01,10) both wind counterclockwise.
    # Cull cells by bounding boxes, then use strict oriented edge tests.
    a,b = np.roll(gx,-1,1),np.roll(gy,-1,1)
    c,d = np.roll(gx,-1,0),np.roll(gy,-1,0)
    e,f = np.roll(a,-1,0),np.roll(b,-1,0)
    xx,yy = [gx,a,c,e],[gy,b,d,f]
    x0,x1 = np.minimum.reduce(xx),np.maximum.reduce(xx)
    y0,y1 = np.minimum.reduce(yy),np.maximum.reduce(yy)
    out = []
    for s,t in slopes:
        idx = np.where((x0<=s)&(x1>=s)&(y0<=t)&(y1>=t))
        x00,x10,x01,x11 = [u[idx]-s for u in xx]
        y00,y10,y01,y11 = [u[idx]-t for u in yy]
        u,v = np.r_[x00,x11],np.r_[y00,y11]
        p,q = np.r_[x10,x01],np.r_[y10,y01]
        r,w = np.r_[x01,x10],np.r_[y01,y10]
        l,m,n = u*q-v*p,p*w-q*r,r*v-w*u
        low,high = np.minimum.reduce([l,m,n]),np.maximum.reduce([l,m,n])
        require(not np.any((low==0)|(high==0)),('edge hit',s,t))
        det = (l+m+n)[(low>0)|(high<0)]
        require(np.sign(det).sum()==0,('degree',s,t))
        # Coarea slope PDF: area-weight each hit by reciprocal affine Jacobian.
        inv = 1/np.abs(det)/gx.size
        out.append([len(det),inv.sum(),(inv**2).sum()])
    return np.array(out)


def disk_fraction(u,v,p,q,r,w):
    """Fraction of an affine slope triangle within the unit disk, using signed sectors."""
    l,m,n = u*q-v*p,p*w-q*r,r*v-w*u
    det = (p-u)*(w-v)-(q-v)*(r-u)
    require(np.all(det!=0),'singular triangle')
    inside = ((l>0)&(m>0)&(n>0))|((l<0)&(m<0)&(n<0))
    twice = np.sign(det)*inside*(2*np.pi)
    for a,b,c,d,cr in ((u,v,p,q,l),(p,q,r,w,m),(r,w,u,v,n)):
        dx,dy = c-a,d-b
        length2 = dx*dx+dy*dy
        mid = -(a*dx+b*dy)/length2
        half = np.sqrt(np.maximum(length2-cr*cr,0))/length2
        lo,hi = np.clip(mid-half,0,1),np.clip(mid+half,0,1)
        dot = (a+lo*dx)*(a+hi*dx)+(b+lo*dy)*(b+hi*dy)
        chord = cr*(hi-lo)
        twice += chord-np.arctan2(chord,dot)
    result = twice/det
    require(np.all((result>=-1e-6)&(result<=1.000001)),('area',result.min(),result.max()))
    return np.clip(result,0,1)


def render(gx,gy):
    # Whole cells are integrated before pooling. No subpixel or light-direction MC.
    a,b = np.roll(gx,-1,1),np.roll(gy,-1,1)
    c,d = np.roll(gx,-1,0),np.roll(gy,-1,0)
    e,f = np.roll(a,-1,0),np.roll(b,-1,0)
    accum = np.zeros((len(RADIUS),BLOCKS,BLOCKS))
    n = len(gx)//BLOCKS
    for U,V,P,Qy,R,W in [(gx,gy,a,b,c,d),(e,f,c,d,a,b)]:
        xlo,xhi = np.minimum.reduce([U,P,R]),np.maximum.reduce([U,P,R])
        ylo,yhi = np.minimum.reduce([V,Qy,W]),np.maximum.reduce([V,Qy,W])
        rmax = np.maximum.reduce([U*U+V*V,P*P+Qy*Qy,R*R+W*W])
        for j,s in enumerate(RADIUS):
            full = rmax<=s*s
            sel = np.where((~full)&(xlo<s)&(xhi>-s)&(ylo<s)&(yhi>-s))
            frac = full.astype(float)
            frac[sel] = disk_fraction(*(z[sel]/s for z in (U,V,P,Qy,R,W)))
            accum[j] += .5*frac.reshape(BLOCKS,n,BLOCKS,n).mean(axis=(1,3))
    return accum


def self_test():
    # A triangular wave in each slope has four torus roots and uniform pushforward.
    g = 4*np.abs((np.arange(128)+.32)/128-.5)-1
    gx,gy = np.meshgrid(g,.8*(4*np.abs((np.arange(128)+.13)/128-.5)-1))
    test = root_measure(gx,gy,[[0,0],[.12,.22]])
    require(np.all(test[:,0]==4) and np.allclose(test[:,1],1/3.2),test)
    expected = np.pi*RADIUS**2/3.2
    err = max(abs(render(gx,gy).mean(axis=(1,2))/expected-1))
    require(err<1e-11,err)
    return dict(tent_count=test[:,0],tent_pdf=test[:,1],max_relative_disk_error=err)


I,J = np.triu_indices(5)
PAIRS = np.zeros((5,5),int)
PAIRS[I,J] = PAIRS[J,I] = np.arange(len(I))
IDENT = np.eye(5)
WICK = sum(np.einsum(pattern,IDENT,IDENT) for pattern in
           ('ij,kl->ijkl','ik,jl->ijkl','il,jk->ijkl'))


def moments(jet):
    data = np.array(jet).reshape(5,-1)
    products = np.empty((len(I),data.shape[1]))
    for out,i,j in zip(products,I,J):
        np.multiply(data[i],data[j],out=out)
    cov = data@data.T/data.shape[1]
    fourth = (products@products.T/data.shape[1])[PAIRS[:,:,None,None],PAIRS]
    require(abs(cov[2,4]-cov[3,3])<1e-10 and np.max(abs(cov[:2,2:]))<1e-10,cov)
    return cov,fourth


def invariants(cov):
    a,b,c = cov[2,2:]
    d,e = cov[3,4],cov[4,4]
    h = a*e-4*b*d+3*c*c
    det = np.linalg.det(cov[2:,2:])
    eta = 27*det**2/h**3
    require(0<eta<=1+1e-11,(eta,h,det))
    return h,det,eta,cook(eta)


# Integrate |D| times the degree 0, 2 and 4 Hermite functions. Split at D=0
# so the latitude integrals are polynomials of degree at most six.
NODE,WEIGHT = np.polynomial.legendre.leggauss(4)
COS2 = np.cos((np.arange(384)+.5)*2*np.pi/384)**2


def tilted(lam):
    b = -(lam[0]*COS2+lam[1]*(1-COS2))
    root = np.sqrt(b/(b+lam[2]))
    lo,hi = np.stack([0*root,root]),np.stack([root,0*root+1])
    h = ((hi-lo)/2)[:,:,None]
    z2 = (lo[:,:,None]+h*(1+NODE))**2
    u2 = np.stack([(1-z2)*COS2[:,None],(1-z2)*(1-COS2[:,None]),z2]).reshape(3,-1)
    w = (WEIGHT*h).ravel()*abs(lam@u2)/len(COS2)
    norm = w.sum()
    u = 5*(u2@w)/norm
    v = 35*((u2*w)@u2.T)/norm
    return 3*norm,u-1,v-u[:,None]-u[None,:]+1,np.diag(v)-6*u+3


def model(cov,fourth,slopes):
    h,delta,eta,c = invariants(cov)
    scale = np.linalg.cholesky(cov[:2,:2])
    z = slopes@np.linalg.inv(scale).T
    r2 = (z*z).sum(axis=1)
    p = np.exp(-.5*r2)/(2*np.pi*np.linalg.det(scale))
    B = np.linalg.cholesky(cov[2:,2:])
    lam,R = np.linalg.eigh(B.T@Q@B)
    T = block_diag(np.linalg.inv(scale),R.T@np.linalg.inv(B))
    cumulant = np.einsum('ia,jb,kc,ld,abcd->ijkl',T,T,T,T,fourth,optimize=True)-WICK
    G = cumulant[:2,:2,:2,:2]
    kappa = 3/8*np.einsum('iijj',G)
    radial_term = kappa*(r2**2-8*r2+8)/24
    # Full *linear* fourth-cumulant term. Hessian signs eliminate odd powers.
    norm,h2,h22,h4 = tilted(lam)
    require(abs(norm/(np.sqrt(h)*c)-1)<2e-7,(lam,norm,np.sqrt(h)*c))
    grad = (np.einsum('ijkl,ni,nj,nk,nl->n',G,z,z,z,z)
            -6*np.einsum('iijk,nj,nk->n',G,z,z)+3*np.einsum('iijj',G))/24
    mix = np.einsum('ijkk,k->ij',cumulant[:2,:2,2:,2:],h2)
    mixed = (np.einsum('ij,ni,nj->n',mix,z,z)-np.trace(mix))/4
    pure = sum(cumulant[i+2,i+2,i+2,i+2]*h4[i]/24 for i in range(3))
    pure += sum(cumulant[i+2,i+2,j+2,j+2]*h22[i,j]/4
                for i in range(3) for j in range(i))
    f = p*np.sqrt(h)
    return dict(H4=h,Delta4=delta,eta=eta,c=c,kappa4=kappa,
                p_G=p,iso=f*2/3,cook=f*c,radial=f*c*(1+radial_term),
                joint=f*c*(1+grad+mixed+pure),gradient_term=grad,mixed_term=mixed,
                curvature_term=pure,max_tilted_error=abs(norm/(np.sqrt(h)*c)-1))


def leave_one(a):
    return (a.sum(axis=0)-a)/(len(a)-1)


def interval(center,loo):
    n = len(loo)
    se = np.std(loo,axis=0)*np.sqrt(n-1)
    margin = special.stdtrit(n-1,.975)*se
    return np.stack([center-margin,center+margin],axis=-1)


def densities(covs,fourths,roots,slopes,population):
    def estimate(cov,fourth,obs):
        m = model(cov,fourth,slopes)
        if population is not None:
            # Use ensemble moments for the baseline. Estimate cumulants from actual tiles.
            h,delta,eta,c = invariants(population)
            cov0 = population[:2,:2]
            p = np.exp(-.5*np.sum(Z**2,axis=1))/(2*np.pi*np.sqrt(np.linalg.det(cov0)))
            m.update(H4=h,Delta4=delta,eta=eta,c=c,p_G=p,
                     iso=p*np.sqrt(h)*2/3,cook=p*np.sqrt(h)*c)
        rho = obs[:,0]/L**2
        m.update(rho=rho,p_mesh=obs[:,1],effective_c=rho/(m['p_G']*np.sqrt(m['H4'])),
                 empirical_p_c=rho/(obs[:,1]*np.sqrt(m['H4'])),
                 cook_mesh_p=obs[:,1]*np.sqrt(m['H4'])*m['c'])
        for key in ('cook','iso','radial','joint','cook_mesh_p'):
            m[key+'_err_pct'] = 100*(m[key]/rho-1)
        return m
    mean = estimate(covs.mean(0),fourths.mean(0),roots.mean(0))
    jack = [estimate(*args) for args in zip(*map(leave_one,(covs,fourths,roots)))]
    ci = {k:interval(v,np.array([m[k] for m in jack])) for k,v in mean.items()}
    result = {k:v for k,v in mean.items() if np.ndim(v)==0}
    result.update(kappa4_ci=ci['kappa4'],eta_ci=ci['eta'],targets=[])
    for j,s in enumerate(slopes):
        data = dict(s=s,count_total=int(roots[:,j,0].sum()),
                    inverse_weight_ess=roots[:,j,1].sum()**2/roots[:,j,2].sum())
        for k,v in mean.items():
            if np.ndim(v):
                data[k] = v[j]
                data[k+'_ci'] = ci[k][j]
                if k.endswith('_err_pct'):
                    data[k[:-8]+'_pass'] = abs(v[j])<5
                    low,high = ci[k][j]
                    data[k[:-8]+'_interval_status'] = ('inside' if max(abs(low),abs(high))<5
                                                     else 'outside' if low>5 or high<-5 else 'straddles')
        result['targets'].append(data)
    return result


def gate_law(n,p):
    """Continuous uniform version of glint_count, including the two local series."""
    if n<=1:
        return n*p,np.ones_like(p),np.zeros_like(p)
    a = np.where(p<.01,1+p*(.5+p/3),-np.log1p(-p)/p)
    x = -n*p*a
    b = np.where(x>-.01,1+x*(.5+x*(1/6+x/24)),np.expm1(x)/x)
    hit = np.clip(-x*b,0.,1.)
    mu = n*p/hit
    var = np.maximum(0.,mu*(1-p+n*p-mu))
    half = np.minimum(np.maximum(0.,np.minimum(mu-1,n-mu)),np.sqrt(6*var))
    return hit,mu,half


def gate_cov(n,p,weights):
    # Each bilinear slope node reuses the SAME quantile at all light directions.
    # Split [0,1] at every ramp endpoint. A two-point rule is exact for gate products.
    hit,mu,half = gate_law(n,p)
    band = np.maximum(1e-12,.16*np.minimum(hit,1-hit))
    cuts = np.unique(np.clip(np.r_[0,hit-band/2,hit+band/2,1],0,1))
    length = np.diff(cuts)
    u = cuts[:-1,None]+length[:,None]*(.5+np.array([-1,1])/np.sqrt(12))
    gate = np.clip(.5+(hit-u.reshape(-1,1))/band,0,1)
    q = np.repeat(length/2,2)
    val = (gate*mu)@weights
    tri = (gate*half)@weights
    # Integrate out the shared triangular noise, variance 1/6.
    variance = q@((val-n*p@weights)**2+tri*tri/6)
    return variance@np.array([1.,4.,4.])


def shader_light(radius, count):
    # Orthographic normal view, F=1. dOmega=4*pi*d(r^2)/(1+r^2)^2.
    # With radius < micro, the disk spans four bilinear cells, 9 slope nodes.
    a,b = np.polynomial.legendre.leggauss(count)
    r = radius*(a+1)/2
    alpha,micro = .55**2,.075
    cos_i = (1-r*r)/(1+r*r)
    smith = .5*cos_i/(cos_i+np.sqrt(alpha**2*(1-cos_i**2)+cos_i**2))
    relative = ((1+r*r)/(1+r*r/alpha**2))**2
    p = micro**2*relative
    w = smith*(4*np.pi*radius*r*b)/(1+r*r)**2
    mean = w@relative/(np.pi*alpha**2)
    t = r/micro
    centre = 1-4*t/np.pi+t*t/np.pi
    axis = (t-t*t/2)/np.pi
    corner = t*t/(4*np.pi)
    weights = np.column_stack([centre,axis,corner])*(w/(w@p))[:,None]
    require(np.allclose(centre+4*axis+4*corner,1), 'angular partition')
    return p,weights,mean


def shader_curve(radius,count=32,density=2**19):
    p,weights,mean = shader_light(radius,count)
    values = []
    for mm in WIDTHS:
        area = (mm/1000)**2
        n = max(1.,area*density)
        a = area/2**np.floor(np.log2(area))-1
        t = np.clip((n*.075**2-12)/52,0,1)
        fade = t*t*(3-2*t)
        if fade==1:
            values.append(0.)
        else:
            # Uniform triangle barycentrics have E sum(w²)=1/2 at each LOD.
            values.append((1-fade)**2*.5*sum(gate_cov(n*g,p,weights)
                          for g in (a,1-a) if g>0)/n**2)
    return np.array(values),mean


def mix32(k):
    k = (k^(k>>16))*np.uint32(0x7feb352d)
    k = (k^(k>>15))*np.uint32(0x846ca68b)
    return k^(k>>16)


def hash_check(rng,mm,radius,samples=65536):
    # Independent UV samples over a large domain. CPU u32 hash replay, f64 algebra.
    p,weights,_ = shader_light(radius,10)
    area = (mm/1000)**2
    n = max(1.,area*2**19)
    level = math.floor(math.log2(area))
    a = area/2**level-1
    t = np.clip((n*.075**2-12)/52,0,1)
    fade = t*t*(3-2*t)
    uv = rng.uniform(-512,512,(2,samples))
    total = np.zeros(samples)
    def rnd(k):
        return (mix32(k).astype(float)+.5)/2**32
    for i,g in enumerate([1-a,a]):
        if g<=0:
            continue
        px,py = uv/2**(.5*(level+i))
        grid = np.array([px-py*.577350269,py*1.154700538])
        cell = np.floor(grid).astype(np.int64)
        fx,fy = grid-cell
        up = fx+fy>1
        base = up.astype(int)
        seed0 = mix32(np.array([((level+i)*0x27d4eb2d)&0xffffffff],dtype='uint32'))
        hit,mu,hw = gate_law(n*g,p)
        band = np.maximum(.16*np.minimum(hit,1-hit),1e-12)
        for ix,iy,wt in [(base,base,abs(1-fx-fy)),(1,0,np.where(up,1-fy,fx)),
                         (0,1,np.where(up,1-fx,fy))]:
            seed = seed0 ^ mix32((cell[0]+ix).astype('uint32')*np.uint32(0xd1b54a35))
            seed ^= mix32((cell[1]+iy).astype('uint32')*np.uint32(0x94d049bb))
            for dx in (-1,0,1):
                for dy in (-1,0,1):
                    code = np.array([(dx*0x9e3779b9)&0xffffffff,(dy*0x85ebca6b)&0xffffffff],dtype='uint32')
                    h1,h2 = mix32(code)
                    key = seed^h1^h2
                    u = rnd(key)
                    z = rnd(key^np.uint32(0x68bc21eb))-rnd(key^np.uint32(0x02e5be93))
                    # Integrate constant plateaus in one step. Only transition seeds
                    # need a light-direction array, which bounds memory under paging.
                    weight = weights[:,abs(dx)+abs(dy)]
                    lo,hi = (hit-band/2).min(),(hit+band/2).max()
                    v = ((mu@weight)+(hw@weight)*z)*(u<=lo)
                    transition = (u>lo)&(u<hi)
                    gate = np.clip(.5+(hit-u[transition,None])/band,0,1)
                    v[transition] = np.sum(gate*(mu+z[transition,None]*hw)*weight,axis=1)
                    total += wt*v
    intensity = fade+(1-fade)*total/n
    return dict(samples=samples,mm=mm,mean=intensity.mean(),var=intensity.var(ddof=1),
                variance_se=np.std((intensity-intensity.mean())**2,ddof=1)/np.sqrt(samples))


def shader():
    rng = np.random.default_rng([SEED,700])
    baselines = []
    for radius in RADIUS:
        values,mean = shader_curve(radius)
        high,_ = shader_curve(radius,64)
        replay = []
        for mm in (.2,12.8,76.8,128.):
            check = hash_check(rng,mm,radius)
            idx = np.argmin(abs(WIDTHS-mm))
            check['ideal'] = values[idx]
            check['z'] = (check['var']-values[idx])/check['variance_se']
            replay.append(check)
        print("Light",radius,"replayed",flush=True)
        baselines.append(dict(radius=radius,loft_mean=mean,relative_variance=values,
                              max_quad_relative_difference=max(abs(values-high)/np.maximum(1e-20,high)),
                              spatial_hash_check=replay))
    return baselines


def display_test(counts):
    """Two exactly quantized Poisson intensities under a matched mean and rank."""
    edges = (np.arange(255)+.5)/255
    thresholds = np.where(edges<=.04045,edges/12.92,((edges+.055)/1.055)**2.4)
    cdf = np.column_stack([np.r_[0.,special.gammaincc(1+np.floor(thresholds*mu/.18),mu),1.]
                           for mu in counts])
    mass = np.diff(cdf,axis=0)
    require(mass.min()>-1e-12 and np.allclose(mass.sum(0),1),counts)
    codes = np.arange(256)[:,None]
    means = (codes*mass).sum(0)
    std = np.sqrt(((codes-means)**2*mass).sum(0))
    # Common uniform quantile coupling minimizes mean squared difference in 1D.
    union = np.unique(cdf)
    ranks = (union[1:]+union[:-1])/2
    delta = np.searchsorted(cdf[:,1],ranks)-np.searchsorted(cdf[:,0],ranks)
    return dict(mean_codes=means,std_codes=std,delta_std_codes=std[1]-std[0],
                paired_code_rmse=np.sqrt(np.diff(union)@(delta**2)),
                paired_different_fraction=np.diff(union)@(delta!=0),
                marginal_tv=abs(mass[:,1]-mass[:,0]).sum()/2)


def zoom(maps,j,design,baseline,rng):
    light = maps[:,j]
    tile = light.mean(axis=(1,2))
    mean = tile.mean()
    loo = leave_one(tile)
    centered = light-tile[:,None,None]
    # Exact mean over cyclic translations of the base block grid, plus
    # unbiased between-tile variance. Explicitly retain anisotropic lags.
    power = abs(fft.fft2(centered))**2
    ac = fft.ifft2(power).real/BLOCKS**2
    h = np.arange(1-BLOCKS,BLOCKS)
    corr = ac[:,h[:,None],h[None,:]]
    base = tile.var(ddof=1)
    base_loo = ((tile-mean)@(tile-mean)-len(tile)/(len(tile)-1)*(tile-mean)**2)/(len(tile)-2)
    omega = 4*np.pi*RADIUS[j]**2/(1+RADIUS[j]**2)
    predicted = design['targets'][0]
    rows = []
    for i,mm in enumerate(WIDTHS):
        n = round(mm/.2)
        sides = max(n//BLOCKS,1)
        require(n<=BLOCKS or n%BLOCKS==0,n)
        lag = np.maximum(n-abs(h),0)/n**2
        seam = lag*(1-abs(h)/BLOCKS)
        random_shift = (corr.mean(axis=0)+base)
        mosaic_var = seam@random_shift@seam
        sample = np.einsum('i,nij,j->n',lag,corr,lag)
        if n<=BLOCKS:
            val = sample.mean()+base
            delete = leave_one(sample)+base_loo
            # Independent spatial implementation checks all translates via box sums.
            tiled = np.tile(light,(1,2,2))
            sat = np.pad(tiled,((0,0),(1,0),(1,0))).cumsum(1).cumsum(2)
            means = (sat[:,n:,n:]+sat[:,:-n,:-n]-sat[:,n:,:-n]-sat[:,:-n,n:])[:,:BLOCKS,:BLOCKS]/n**2
            require(abs(means.var(axis=(1,2)).mean()+base-val)<1e-12,'covariance bridge')
        else:
            val,delete = base/sides**2,base_loo/sides**2
        result = val/mean**2
        count = max(1,round((mm/1000)**2*2**19))
        row = dict(mm=mm,mm2=mm**2,source='mesh' if n<=BLOCKS else 'iid_tiles',
                   var_pixel=val,var_pixel_ci=interval(val,delete),
                   micro=result,micro_ci=interval(result,delete/loo**2),
                   stationary_mosaic=mosaic_var/mean**2,
                   binomial=(1-mean)/(count*mean),trials=count,
                   loft=baseline['relative_variance'][i],iso=1/(mm**2*predicted['iso']),
                   cook=1/(mm**2*predicted['cook']),measured_count_proxy=1/(mm**2*predicted['rho']),
                   micro_to_cook=result*mm**2*predicted['cook'])
        if j==1:
            row['display_proxy'] = display_test([mm**2*predicted[k] for k in ('iso','cook')])
        row['loft_var_raw'] = row['loft']*baseline['loft_mean']**2
        row['rms_change_in_mean_units'] = np.sqrt(row['cook'])-np.sqrt(row['iso'])
        row['relative_variance_se'] = np.diff(row['micro_ci'])[0]/(2*special.stdtrit(len(tile)-1,.975)*result)
        if sides>1:
            # Exact bootstrap distribution of the average of whole iid empirical tiles.
            # Multinomial grouping avoids allocating 39,062,500 tiles for a 20 m pixel.
            copies = rng.multinomial(sides*sides,np.ones(len(tile))/len(tile),4096)
            sims = (copies@(tile-mean))/sides**2
            row['iid_resample'] = sims.var(ddof=1)/mean**2
            row['iid_expected_empirical'] = result*(len(tile)-1)/len(tile)
        rows.append(row)
    return dict(omega_sr=omega,radius=RADIUS[j],mean_pixel=mean,mean_pixel_ci=interval(mean,loo),
                rows=rows,loft_mean=baseline['loft_mean'],
                max_resample_relative_error=max(abs(r['iid_resample']/r['iid_expected_empirical']-1)
                                               for r in rows if 'iid_resample' in r))


def scale_test(coarse,fine):
    a,b = [p[:min(len(coarse),len(fine))] for p in (coarse,fine)]
    def measure(data):
        hits,maps = zip(*data)
        counts = np.array(hits)[:,:,0].sum(0)
        images = np.array(maps)
        return counts,images.mean(axis=(0,2,3)),images.var(axis=(0,2,3))
    lo,hi = measure(a),measure(b)
    return dict(tiles=len(a),count_coarse=lo[0],count_fine=hi[0],
                density_change=lo[0]/hi[0]-1,mean_change=lo[1]/hi[1]-1,
                variance_0p2mm_change=lo[2]/hi[2]-1)


def experiment(index,design,baselines):
    name,generator,sigma,num = design
    gain,pilot_cov = pilot(index,generator,sigma)
    slopes = Z@np.linalg.cholesky(pilot_cov[:2,:2]).T
    rng = np.random.default_rng([SEED,index,1])
    fine,base,extra,stats_list = [],[],[],[]
    print('Starting',name,num,flush=True)
    for k in range(num):
        f = gain*spectrum(rng,generator,sigma)
        # Double sampling integrates every fourth-degree derivative monomial
        # exactly on the Nyquist-cleared torus, including mixed cumulants.
        jet = derivatives(f,2,True)
        stats_list.append(moments(jet))
        for scale,observations in [(2,base),(4,fine),(8,extra)]:
            if scale==8 and k>=6:
                continue
            if scale==2:
                gx,gy = jet[:2]
            else:
                gx,gy = derivatives(f,scale)
            hits = root_measure(gx,gy,slopes)
            samples = render(gx,gy)
            observations.append((hits,samples))
        if k in (0,5) or (k+1)%16==0:
            print(name,k+1,flush=True)
    covs,fourths = map(np.array,zip(*stats_list))
    roots,maps = map(np.array,zip(*fine))
    result = densities(covs,fourths,roots,slopes,pilot_cov if index==0 else None)
    result.update(name=name,tiles=num,sigma_mm=sigma,gain_mm=gain,pilot_cov=pilot_cov,
                  covariance=covs.mean(0),raw_fourth_moments=fourths.mean(0),
                  tile_counts=roots[:,:,0].astype(int),tile_p=roots[:,:,1],
                  tile_light_means=maps.mean(axis=(2,3)),
                  coarse_vs_fine=scale_test(base,fine),fine_vs_extra=scale_test(fine,extra))
    result['lights'] = [zoom(maps,j,result,b,np.random.default_rng([SEED,index,2,j]))
                        for j,b in enumerate(baselines)]
    result['variance_shift_pct'] = 100*((2/3)/result['c']-1)
    result['rms_shift_pct'] = 100*(np.sqrt((2/3)/result['c'])-1)
    # Applied only as a sensitivity sweep: the actual Loft shader has no eta input.
    shifted = shader_curve(RADIUS[1],density=2**19*result['c']/(2/3))[0]
    result['loft_density_rescaled_mid_light'] = shifted
    for item in result['targets']:
        print(name, 'rho %.4f'%item['rho'],'errors %',*[round(item[k+'_err_pct'],2)
              for k in ('iso','cook','radial','joint','cook_mesh_p')],flush=True)
    return result


def to_builtin(obj):
    if isinstance(obj,np.ndarray):
        return obj.tolist()
    if isinstance(obj,np.generic):
        return obj.item()
    raise TypeError(type(obj))


def score():
    require(all(os.environ.get(t)=='1' for t in THREADS),THREADS)
    print('Predictions',PREDICTIONS,flush=True)
    curve,checks = prior()
    checks.update(self_test())
    print('Calibration',checks,flush=True)
    baselines = shader()
    print('Shader checks',[(b['max_quad_relative_difference'],
                   [round(x['z'],3) for x in b['spatial_hash_check']]) for b in baselines],flush=True)
    (HERE/".uv").mkdir(exist_ok=True)
    materials = []
    for i,d in enumerate(SURFACES):
        materials.append(experiment(i,d,baselines))
        (HERE/'.uv'/'audit-partial.json').write_text(json.dumps(dict(shader=baselines,materials=materials),
                                                   default=to_builtin,allow_nan=False))
    targets = [t for m in materials for t in m['targets']]
    scorecard = {key:dict(pass_count=sum(int(t[key+'_pass']) for t in targets),
                           confirmed_inside=sum(t[key+'_interval_status']=='inside' for t in targets),
                           non_gaussian_pass=sum(int(t[key+'_pass']) for t in targets[4:]),
                           negative_predictions=sum(t[key]<0 for t in targets))
                 for key in ('iso','cook','radial','joint','cook_mesh_p')}
    shader_path = HERE.parents[2]/'stdlib/materials/glint_ggx.wgsl'
    return dict(seed=SEED,python=sys.version,numpy=np.__version__,scipy=scipy.__version__,pillow=PIL.__version__,
        threads={key:os.environ[key] for key in THREADS},predictions=PREDICTIONS,
        shader_sha256=hashlib.sha256(shader_path.read_bytes()).hexdigest(),
        config=dict(tile_mm=L,source_size=N,mesh_sizes=[2*N,4*N,8*N],main_mesh=4*N,probe_z=Z,pilot_tiles_non_gaussian=12,
                    mm=WIDTHS,base_pixels_per_tile=BLOCKS**2,radii=RADIUS,
                    unit='mm',iid_replicates=4096,ci='pointwise 95% tile jackknife t, conditional on pilot'),
        summary=scorecard,checks=checks,curve=curve,shader=baselines,materials=materials)


if __name__=='__main__':
    match sys.argv[1:]:
        case [] | ['--measure']:
            result = score()
            METRICS.write_text(json.dumps(result,indent=2,default=to_builtin,allow_nan=False)+'\n')
            print('Scorecard',result['summary'],flush=True)
        case ['--figure']:
            pass
        case _:
            raise SystemExit('usage: kac_rice_nongaussian_audit.py [--measure | --figure]')
    if sys.argv[1:] != ['--measure']:
        from figure import make_figure
        make_figure(json.loads(METRICS.read_text()),FIGURE)


