# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Choose sensor positions for an odd number of moving exposures.

A step edge integrated across shutter and pixel is a CDF of a projected
box. Its integrated squared error is a weighted sum of mean distances.
Keep time, equal weights and opposite pairs, varying only the sensor.
"""
from pathlib import Path
import json
import os
import sys

import numpy as np
from scipy.optimize import minimize

OUT = Path(os.environ.get('OUT', 'out/sandworm_atlas')).resolve()
GAUSS, W = np.polynomial.legendre.leggauss(20)
GRID = np.stack(np.meshgrid(GAUSS,GAUSS),axis=-1).reshape(-1,2)/2
WEIGHTS = np.outer(W,W).ravel()/4
# Directional mean |cos| on S1 and S2 respectively.
FAMILY = [(0.,.28*2/np.pi),(1.,.17),(2.5,.12),(6.,.07)]


def pairs(x):
    p=x.reshape(-1,2)
    return np.concatenate((p,-p,np.zeros((1,2))))


def clock(n):
    v=np.arange(n//2,0,-1)/n
    return np.r_[v,-v,0.]


def prior(n):
    k=np.arange(n//2)[:,None]
    return ((.5+np.array([.754877666,.569840296])*(k+.5))%1.-.5).ravel()


def energy(x):
    p=pairs(x)
    n=len(p)
    z=clock(n)
    xy=p[:,None,:]-GRID[None,:,:]
    d=np.sqrt(np.sum(xy*xy,axis=-1)+1.e-18)
    diff=p[:,None,:]-p[None,:,:]
    r2=np.sum(diff*diff,axis=-1)+1.e-18
    dt=z[:,None]-z[None,:]
    score=0.
    g=np.zeros_like(p)
    for height,weight in FAMILY:
        r=np.sqrt(r2+dt**2*height**2)
        if height==0:
            segment=d
            grad=1/d
        else:
            # Exact integral over the shutter. At r=0 its derivative
            # has a logarithmic singularity multiplied by a zero vector.
            a=height*(.5-z[:,None])
            b=height*(.5+z[:,None])
            grad=(np.arcsinh(a/d)+np.arcsinh(b/d))/height
            segment=(a*np.hypot(d,a)+b*np.hypot(d,b))/(2*height)+.5*d*d*grad
        score+=weight*(np.mean(segment@WEIGHTS)-.5*np.mean(r))
        force=np.sum(xy*(grad*WEIGHTS)[:,:,None],axis=1)-np.mean(diff/r[:,:,None],axis=1)
        g+=weight*force/n
    return score,(g[:n//2]-g[n//2:-1]).ravel()


def fit(n):
    rng=np.random.default_rng(72383+n)
    start=prior(n)
    du=rng.uniform(-1,1,start.size)
    h=1.e-6
    slope=(energy(start+h*du)[0]-energy(start-h*du)[0])/(2*h)
    assert abs(slope-du@energy(start)[1])<1.e-8
    seeds=[start]+[rng.uniform(-.47,.47,start.size) for _ in range(9)]
    options=dict(ftol=5.e-12,gtol=1.e-7,maxiter=180)
    runs=[minimize(energy,s,jac=True,method='L-BFGS-B',bounds=[(-.5,.5)]*s.size,options=options) for s in seeds]
    best=min(runs,key=lambda r:r.fun)
    assert best.success and best.fun<energy(start)[0]
    return best.x.round(8)


def verify(x):
    # Independent directions. The exact volume below a step is obtained
    # by subtracting the translated simplices clipped by each box wall.
    # Sample halfway inside each spatial interval to avoid lattice ties.
    n=x.size+1
    t=clock(n)
    s=pairs(x)
    assert np.max(abs(s))<=.5 and np.max(abs(s.sum(axis=0)))<1.e-9
    stride=381
    angle=(np.arange(stride)+.341)*np.pi/stride
    dx=np.cos(angle)[:,None]
    dy=np.sin(angle)[:,None]
    u=(np.arange(641)+.5)/641
    vals=[]
    for motion in [0.,.15,.48,1.,1.6,2.5,4.,6.]:
        spans=[abs(dx),abs(dy)]+([] if motion==0 else [motion])
        width=sum(spans)
        coord=width*u
        a,b=spans[:2]
        def volume(y):
            k=len(spans)
            v=lambda s:np.maximum(y-s,0.)**k
            return v(0.)-v(a)-v(b)+v(a+b)
        cdf=volume(coord)
        if motion:
            cdf=(cdf-volume(coord-motion))/(6*a*b*motion)
        else:
            cdf/=2*a*b
        assert np.max(cdf)<=1.00000001 and np.min(cdf)>=-1.e-8
        empirical=np.zeros_like(cdf)
        for (sx,sy),st in zip(s,t):
            empirical+=coord>=.5*width+dx*sx+dy*sy+motion*st
        err=abs(empirical/n-cdf)
        totals=np.mean(err**2*width,axis=1)
        vals.append(dict(speed=motion,mean=float(np.mean(totals)),p95=float(np.quantile(totals,.95)),worst=float(max(totals))))
    return vals


def fixed(n):
    speeds=np.array([.026,.171,.364,.62,.86,1.11,1.38,1.82,2.21,2.57,3.15,4.06,5.,5.94])
    theta=(np.arange(48)+.5)*np.pi/24
    a,b,c=np.broadcast_arrays(abs(np.cos(theta)),abs(np.sin(theta)),speeds[:,None])
    axes=np.stack([np.broadcast_to(np.cos(theta),a.shape),np.broadcast_to(np.sin(theta),a.shape)],axis=-1)
    axes=axes.reshape(-1,2)
    a,b,c=[x.ravel()[:,None] for x in [a,b,c]]
    heights=c*clock(n)[None,:]
    h=(a+b+c)*.5
    denom=12*a*b*c
    # Use the old pattern's measured directional mean as a unit of
    # cost. Balance the slow turn with the faster moving grit.
    source=json.loads((OUT/'checks/sensor.json').read_text())[str(n)]['before']
    base=np.interp(speeds,[q['speed'] for q in source],[q['mean'] for q in source])
    w=np.repeat(1./base,theta.size)
    w/=w.sum()
    order=(2*np.arange(n)+1-n)/n

    def distance(x):
        v=pairs(x)
        z=axes@v.T+heights
        perm=np.argsort(z,axis=1)
        ranks=np.empty_like(z)
        np.put_along_axis(ranks,perm,order[None,:],axis=1)
        volume=np.zeros_like(z)
        grad=np.zeros_like(z)
        s=z+h
        for k,r in [(1,0.),(-1,a),(-1,b),(-1,c),(1,a+b),(1,b+c),(1,a+c),(-1,a+b+c)]:
            d=np.maximum(s-r,0.)
            t=k*d*d*d
            volume+=t*d
            grad+=t
        # The last, all-uniform expectation is independent of x.
        cost=w@np.mean(volume/denom-z*(1.+ranks),axis=1)
        # Each pair appears once after sorting. The signed rank already
        # contains the contributions of both ends of that pair.
        partial=4.*grad/denom-(1.+ranks)
        g=(partial*w[:,None]).T@axes/n
        return cost,(g[:n//2]-g[n//2:-1]).ravel()
    return distance


def refine(n,seed):
    rng=np.random.default_rng(81950+n)
    objective=fixed(n)
    start=prior(n)
    du=rng.uniform(-1.,1.,start.size)
    h=1.e-7
    slope=(objective(start+h*du)[0]-objective(start-h*du)[0])/(2*h)
    assert abs(slope-du@objective(start)[1])<2.e-6
    seeds=[seed,start,start*.82]+[rng.uniform(-.43,.43,start.size) for _ in range(12)]
    solutions=[]
    for s in seeds:
        opt=minimize(objective,s,method='L-BFGS-B',jac=True,bounds=[(-.5,.5)]*s.size,
                     options=dict(ftol=3.e-9,gtol=1.e-6,maxiter=120))
        if opt.success:
            solutions.append(opt)
    return min(solutions,key=lambda r:r.fun).x.round(8)


def main():
    table={}
    name,=sys.argv[1:] or ['sensor']
    assert name in ('sensor','circle')
    for n in [3,5,7,9,11,15]:
        old=prior(n)
        if name=='sensor':
            x=fit(n)
        else:
            first=json.loads((OUT/'checks/sensor.json').read_text())[str(n)]
            x=refine(n,np.array(first['pixel']).ravel())
        before,after=verify(old),verify(x)
        ratio=lambda a,b:a['mean']/b['mean']
        average=np.mean([ratio(a,b) for a,b in zip(after,before)])
        print(n,'static %.4f   all %.4f   speeds'%(ratio(after[0],before[0]),average),
              ' '.join('%.2f'%ratio(a,b) for a,b in zip(after,before)),flush=True)
        table[n]=dict(pixel=x.reshape(-1,2).tolist(),before=before,after=after)
    (OUT/'checks'/(name+'.json')).write_text(json.dumps(table,indent=2,allow_nan=False)+'\n')


if __name__=='__main__':
    main()
