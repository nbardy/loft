"""Directional volume projection and cutting planes on embedded surfaces.

Predecessor inputs, material convention, cofactor and frozen probe protocol
are imported read-only. All positions, offsets and distances are in mm.
"""
import ctypes as ct
import os
from pathlib import Path
import subprocess
import sys
from time import perf_counter

import numpy as np
from scipy import sparse as sp
from scipy.linalg import cho_factor, cho_solve
from scipy.optimize import minimize

ROOT = Path(__file__).resolve().parent
OLD = ROOT.parents[1]/'astra_ultra_cook_6/lane_5_r1_directional_flesh'
sys.dont_write_bytecode = True
sys.path.insert(0,str(OLD))
from directional_flesh_v2 import (Domain, Problem, CASES, _six, summary, pair,
                                  stencil, cone_gap, norm, save)
from dense_contact import witnesses
from geometry import exp

def _library():
    so=ROOT/'.cache/proximity.dylib'
    src=ROOT/'proximity.c'
    if not so.exists() or so.stat().st_mtime < src.stat().st_mtime:
        env=dict(os.environ,TMPDIR=str(so.parent),CLANG_MODULE_CACHE_PATH=str(so.parent/'modules'))
        subprocess.run(['clang','-O3','-ffp-contract=off','-dynamiclib',src,'-o',so],env=env,check=True)
    lib=ct.CDLL(str(so))
    ptr=ct.c_void_p
    lib.query.argtypes=[ptr,ptr,ptr,ct.c_int,ptr,ct.c_double,ptr,ptr,ptr,ptr]
    lib.query.restype=None
    lib.sweep.argtypes=[ptr,ptr,ptr,ct.c_int,ptr,ptr]
    lib.sweep.restype=ct.c_double
    lib.intersect.argtypes=[ptr,ptr,ptr,ct.c_int,ptr,ptr,ptr]
    lib.intersect.restype=None
    lib.conemin.argtypes=[ct.c_int,ptr,ptr,ct.c_double,ct.c_double,ptr]
    lib.conemin.restype=None
    return lib

class Tree:
    """Median split on the widest centroid axis. All leaves contain ≤ 6 faces."""
    def __init__(self,t):
        mid=t.mean(1)
        order=np.arange(len(t))
        boxes=[]
        nodes=[]
        def build(i,j):
            k=len(nodes)
            ts=t[order[i:j]]
            boxes.append((ts.min((0,1)),ts.max((0,1))))
            nodes.append([-1,-1,i,j])
            if j-i>6:
                m=mid[order[i:j]]
                axis=np.ptp(m,axis=0).argmax()
                order[i:j]=order[i:j][m[:,axis].argsort()]
                nodes[k][:2]=[build(i,(i+j)//2),build((i+j)//2,j)]
            return k
        build(0,len(order))
        self.arrays=(np.ascontiguousarray(t[order],float),np.asarray(boxes,float),np.asarray(nodes,np.int32))
        self.args=[a.ctypes.data for a in self.arrays]

def lip_problem(domain,name,pose):
    p=Problem(domain,name,pose)
    # Reconstruct Lane 5's active tensor for the PD and Newton element Hessians.
    m=domain.O[domain.t].mean(1)
    m-=m.mean(0)
    power={'lip_pucker':.23,'snarl':.06,'smile':.09}[pose]
    s=1-power*np.exp(-(np.hypot(m[:,0]/26,m[:,1]/12)-.8)**2/.48)
    p.M=s[:,None,None]*np.eye(3)+(s**-2-s)[:,None,None]*p.fiber[:,:,None]*p.fiber[:,None]
    return p

def _dot(a,b):
    return np.einsum('ij,ij->i',a,b)

def _cone(s,c):
    return exp.sd_round_cone_and_grad(s,c['A'],c['B'],c['rA'],c['rB'])[:2]

def _front(s,c):
    """Front point and exact normal of the envelope of balls along a tusk."""
    v=c['B']-c['A']
    r=c['rA']
    dr=c['rB']-r
    a=v[:2]@v[:2]-dr**2
    u=s[:,:2]-c['A'][:2]
    t0=(u@v[:2]+r*dr)/a
    # At fixed (x,y), the available z radius squared is h-a(t-t0)^2.
    h=r*r-_dot(u,u)+a*t0*t0
    t=np.clip(t0+v[2]*np.sqrt(np.maximum(h,0)/(a*(a+v[2]**2))),0.,1.)
    ctr=c['A']+t[:,None]*v
    delta=s-ctr
    delta[:,2]=np.sqrt(np.maximum(0.,(r+dr*t)**2-_dot(delta[:,:2],delta[:,:2])))
    return ctr[:,2]+delta[:,2]-s[:,2],delta/(r+dr*t)[:,None]

def _exit(points,c,side):
    if side==1: return _front(points,c)
    mirror=np.array([1.,1.,-1.])
    back=dict(c,A=c['A']*mirror,B=c['B']*mirror)
    z,n=_front(points*mirror,back)
    return z,n*mirror

class Contacts:
    def __init__(self,p):
        self.p=p
        self.side=1
        self.lip=bool(p.b.S.shape[0])
        b=p.b
        self.start=b.C.shape[0]
        self.W=witnesses(b)
        self.C=sp.vstack([b.C,self.W],format='csr')
        self.H=(self.C@b.B).tocsr()
        self.H.eliminate_zeros()
        self.tri=len(b.tri)
        if self.lip:
            assert self.W.shape[0]==33312
            self.lib=_library()
            self.trees=[Tree(a.t) for a in p.arches]
        p.rows=self.rows
        p.contact_cap=self.cap
        p.samples=self

    def field(self,s,band):
        if not self.lip:
            yield 'ridge',*self.p.gaps(s,band),None
            return
        g=np.full(len(s),1e3)
        n=np.zeros_like(s)
        z=np.zeros_like(g)
        m=np.zeros_like(n)
        s=np.ascontiguousarray(s,dtype=float)
        for tree in self.trees:
            self.lib.query(*tree.args,len(s),s.ctypes.data,band,g.ctypes.data,n.ctypes.data,
                           z.ctypes.data,m.ctypes.data)
        yield 'dental',g,n,(z,m)
        for c in self.p.cones:
            yield 'tusk',*_cone(s,c),c

    def rows(self,x,band):
        surface=self.p.surface(x)
        s=self.C@surface
        G,N,H=[],[],[]
        for _,g,n,_ in self.field(s,band):
            ids=np.flatnonzero(g<band)
            G.append(g[ids]); N.append(n[ids]); H.append(self.H[ids])
        b=self.p.b
        if self.lip:
            a=pair(surface,b.pairs)[:,1]
            i=a<band
            G.append(a[i]); N.append(np.tile([0.,1.,0.],(i.sum(),1))); H.append(b.S[i])
        return np.concatenate(G),np.vstack(N),sp.vstack(H,format='csr')

    def cap(self,x,dx):
        p=self.p
        surface=p.surface(x)
        s=self.C@surface
        ds=self.H@dx
        if not self.lip:
            return p.cap(s,ds)
        # A tangent lower support is valid along the full segment for a convex
        # round cone. For nonconvex teeth intersect the segment with the mesh.
        cap=1.00001
        def limit(g,v):
            dec=v<0.
            return np.min(-g[dec]/v[dec],initial=1.00001)
        cap=min(cap,limit(pair(surface,p.b.pairs)[:,1],(p.b.S@dx)[:,1]))
        for c in p.cones:
            g,n=_cone(s,c)
            cap=min(cap,limit(g,_dot(n,ds)))
        for tree in self.trees:
            cap=min(cap,self.lib.sweep(*tree.args,len(s),s.ctypes.data,ds.ctypes.data))
        return .99*cap if cap<=1 else 1.

    def cuts(self,x,coherent):
        """Exchange the worst row of each face and obstacle, plus every near vertex.

        q is a scalar per volume node. A witness with barycentrics w has
        H = w^T B[tri], hence (n.d) H q >= margin - n.(s-p_surf).
        In a deep crossing, opposite nearest exits disagree. Use instead
        the outward tangent at the anterior ray exit of the same obstacle.
        """
        surface=self.p.surface(x)
        s=self.C@surface
        I,N,B=[],[],[]
        stat={}
        for kind,g,n,obj in self.field(s,.12):
            m=self.start
            local=g[m:].reshape(-1,24)
            ids=m+24*np.arange(len(local))+local.argmin(1)
            ids=ids[g[ids]<.09]
            stat[kind+'_count']=stat.get(kind+'_count',0)+len(ids)
            stat[kind+'_min']=min(stat.get(kind+'_min',1.),float(g.min()))
            ids=np.r_[np.flatnonzero(g[:m]<.09),ids]
            if not len(ids): continue
            gaps=g[ids].copy()
            normals=n[ids].copy()
            if coherent and kind!='ridge':
                side=1 if kind=='dental' else self.side
                use=(gaps<-.06)&(side*normals[:,2]<.18)&(side!=0)
                k=ids[use]
                if len(k):
                    if kind=='dental':
                        z,mv=obj
                        z,mv=z[k],mv[k]
                    else:
                        z,mv=_exit(s[k],obj,side)
                    valid=(side*mv[:,2]>.08)&(z>0)
                    j=np.flatnonzero(use)[valid]
                    normals[j]=mv[valid]
                    gaps[j]=-side*z[valid]*mv[valid,2]
                    stat['ray_exits']=stat.get('ray_exits',0)+len(j)
            I.append(ids); N.append(normals); B.append(gaps)
        matrices=[self.H[np.concatenate(I)]] if I else []
        # Refine the fixed probe grid with actual skin/tooth intersections
        # and closest ball/triangle pairs. Freeze their barycentrics only
        # through this triad, then repeat the geometric search.
        if self.lip:
            b=self.p.b
            faces=np.ascontiguousarray(surface[b.tri])
            if stat['dental_min']>-.2:
                for tree in self.trees:
                    bar=np.zeros((self.tri,3))
                    normals=np.zeros_like(bar)
                    self.lib.intersect(*tree.args,len(faces),faces.ctypes.data,bar.ctypes.data,normals.ctypes.data)
                    k=np.flatnonzero(bar.sum(1)>.5)
                    if not len(k): continue
                    stat['dental_crossings']=stat.get('dental_crossings',0)+len(k)
                    matrices.append(stencil(b.tri[k],bar[k],len(surface))@b.B)
                    B.append(np.zeros(len(k))); N.append(normals[k])
            if stat.get('tusk_min',1.)>-.6:
                for c in self.p.cones:
                    bar=np.zeros((self.tri,3))
                    ab=np.stack([c['A'],c['B']])
                    self.lib.conemin(len(faces),faces.ctypes.data,ab.ctypes.data,c['rA'],c['rB'],bar.ctypes.data)
                    k=np.flatnonzero(bar.sum(1)>.5)
                    if not len(k): continue
                    H=stencil(b.tri[k],bar[k],len(surface))
                    pts=H@surface
                    gaps,normals=_cone(pts,c)
                    stat['cone_min']=min(stat.get('cone_min',1.),float(gaps.min()))
                    use=(gaps<-.06)&(self.side*normals[:,2]<.18)&coherent&(self.side!=0)
                    z,mv=_exit(pts[use],c,self.side)
                    ok=(self.side*mv[:,2]>.08)&(z>0)
                    j=np.flatnonzero(use)[ok]
                    normals[j]=mv[ok]
                    gaps[j]=-self.side*z[ok]*mv[ok,2]
                    matrices.append(H@b.B)
                    B.append(gaps); N.append(normals)
        if not matrices:
            return self.H[:0],np.empty((0,3)),np.empty(0),stat
        return sp.vstack(matrices,format='csr'),np.vstack(N),np.concatenate(B),stat

def _dual(R,RT,E,U,eps,lack):
    """Principal pivots on the small SPD dual. Retain the box solver for cycles."""
    if len(lack)>400:
        # A mass of active determinants can make the dense pivot cost cubic.
        # Apply this same Schur product without materializing its square.
        def product(a):
            u=RT@a
            h=R@(u-U@(E@u))+eps*a
            return a@(.5*h-lack),h-lack
        fit=minimize(product,np.zeros_like(lack),method='L-BFGS-B',jac=True,
                     bounds=[(0.,None)]*len(lack),options=dict(maxiter=200,ftol=1e-13,gtol=1e-9))
        return fit.x,fit.nit
    T=(R@RT).toarray()-(R@U)@(R@E.T).T
    T.flat[::len(T)+1]+=eps
    positive=lack>0
    lam=np.zeros_like(lack)
    for it in range(24):
        k=np.flatnonzero(positive)
        lam[:]=0.
        if len(k):
            # The regularized Schur matrix is SPD even with repeated witnesses.
            G=cho_factor(T[np.ix_(k,k)],overwrite_a=True,check_finite=False)
            lam[k]=cho_solve(G,lack[k],check_finite=False)
        update=(positive&(lam<0.))|(~positive&(T@lam<lack-1e-10))
        if not update.any(): return lam,it+1
        positive^=update
    def objective(a):
        h=T@a
        return a@(.5*h-lack),h-lack
    fit=minimize(objective,np.maximum(lam,0),method='L-BFGS-B',jac=True,
                 bounds=[(0.,None)]*len(T),options=dict(maxiter=300,ftol=1e-13,gtol=1e-9))
    return fit.x,fit.nit+24

def _wedge(p,H,N,g):
    """Predict a *joint* motion when opposed planes require tangential escape.

    The predictor is never applied directly. Three directional constrained
    solves below retract it onto positive cells and exact patch volumes.
    """
    if not len(g): return np.zeros_like(p.r)
    W=p.free/np.sqrt(p.metric)
    A=H.multiply(W).tocsr()
    A=sp.hstack([A.multiply(n[:,None]) for n in N.T],format='csr')
    length=np.sqrt(np.asarray(A.multiply(A).sum(1)).ravel()+1.e-16)
    R=A.multiply(1/length[:,None]).tocsr()
    RT=R.T.tocsr()
    E=np.zeros((0,A.shape[1]))
    a,_=_dual(R,RT,E,E.T,1.e-5,(.016-g)/length)
    dx=(RT@a).reshape(3,-1).T*W[:,None]
    return dx/max(1.,norm(dx).max()/1.2)

def _project(p,x,d,cuts,elastic,guide=None):
    """Weighted projection. Eliminate volume exactly and seam by Schur complement."""
    H,N,g=cuts
    b=p.b
    v,G=_six(x,b.t,True)
    j=v/p.ref6
    D=(G@d)/p.ref6[:,None]
    B=stencil(b.t,D,len(x))
    metric=np.sqrt(p.metric)
    W=p.free/metric
    q0=Problem.elastic_step(p,x,d,B,j) if elastic else np.zeros(len(x))
    if guide is not None: q0=guide@d
    npatch=len(p.vol)
    L=np.bincount((b.patch[:,None]*len(x)+b.t).ravel(),(p.v[:,None]*D).ravel(),
                  minlength=npatch*len(x)).reshape(npatch,-1)
    residual=(p.target-pair(p.surface(x),b.pairs))@d
    E=np.vstack((L,b.S.toarray()))*W
    length=norm(E)
    if min(length)<1e-13: raise ArithmeticError('Unreachable equality')
    E/=length[:,None]
    debt=np.r_[p.vol-np.bincount(b.patch,v/6),residual]/length
    mat=E@E.T
    mat[npatch:,npatch:]+=np.eye(len(residual))*(.003 if elastic else .0008)
    U=E.T@np.linalg.inv(mat)
    def null(a): return a-U@(E@a)
    y0=null(q0*metric)+U@debt
    c=N@d
    # Every unit normal has |n.d| >= 1/sqrt(3) on at least one axis of
    # an orthonormal triad. Defer grazing violations to a better conditioned
    # axis, but guard satisfied rows even on an almost tangential move.
    margin=.045
    keep=(abs(c)>=.575)|((g>=margin)&(abs(c)>1e-8))
    r=margin-g[keep]
    rhs=np.r_[np.minimum(.035,.5*j+.012)-j,r]
    A=sp.vstack([B,H[keep].multiply(c[keep,None])],format='csr')
    A.data*=W[A.indices]
    scales=np.sqrt(np.asarray(A.multiply(A).sum(1)).ravel())
    y=y0
    active=np.zeros(len(rhs),bool)
    nit=0
    for _ in range(14):
        bad=(A@y<rhs-1e-9)&(scales>1e-10)
        if not (bad&~active).any(): break
        active|=bad
        k=np.flatnonzero(active)
        R=A[k].multiply(1/scales[k,None]).tocsr()
        RT=R.T.tocsr()
        lack=rhs[k]/scales[k]-R@y0
        eps=np.where(k<len(j),1e-8,.015+.0003/scales[k]**2)
        lam,its=_dual(R,RT,E,U,eps,lack)
        nit+=its
        y=y0+null(RT@lam)
    q=W*y
    dj=B@q
    fall=dj<0
    step=np.min((j[fall]-np.minimum(.008,.3*j[fall]))/(-dj[fall]),initial=1.)
    x+=(step*q)[:,None]*d
    new=_six(x,b.t)/p.ref6
    err=max(abs(new-j-step*dj))
    if not (err<2e-8 and new.min()>0):
        raise ArithmeticError('Lost directional affinity or orientation')
    g+=(H@(step*q))*(N@d)
    return dict(alpha=step,active=int(active.sum()),iterations=nit,max_step_mm=abs(step*q).max(),
                affine_error=err,min_J=new.min())

def _attempt(p,initial,predict,allow_release,budget,polish=False):
    start=perf_counter()
    x=initial.copy()
    p.target=p.physical.copy()
    p.target[:,1]=np.maximum(p.target[:,1],.035)
    history=[]
    def query(i):
        H,N,g,stat=p.samples.cuts(x,i<12 and not polish)
        if allow_release and len(g):
            reach=abs(H)@p.free.astype(float)
            for k in np.flatnonzero((g<.005)&(reach<1e-7)):
                row=H.getrow(k)
                a=row.indices[np.argmax(abs(row.data))]
                if not p.free[a]:
                    p.free[a]=True
                    p.extra.append(int(p.b.ids[a]))
        return H,N,g,stat
    H,N,g,stat=query(0)
    initial_stat=stat
    for i in range(budget):
        old=x.copy()
        elastic=i==0 and predict
        if polish:
            # Worst-normal frames can repeat when a contact wedge is tight.
            # Rotate the triad independently so tangential motion is possible.
            frame=Problem.frame(p,i+11,[(np.ones(1),np.eye(3)[:1])])
        elif i==0:
            frame=np.eye(3)[[1,0,2]] if p.samples.lip else np.eye(3)[[0,2,1]]
        else:
            frame=Problem.frame(p,i,[(np.r_[g,1.],np.vstack([N,[0.,0.,1.]]))])
        steps=[]
        guide=None
        if polish:
            guide=_wedge(p,H,N,g)
            H,N,g=H[:0],N[:0],g[:0]
        for k,d in enumerate(frame):
            if not polish and i==0 and k==2:
                H,N,g,stat=query(i)
            steps.append(_project(p,x,d,(H,N,g),elastic,guide))
        H,N,g,stat=query(i+1)
        seam=pair(p.surface(x),p.b.pairs)
        opening=norm(seam-p.physical)
        vol=100*abs(np.bincount(p.b.patch,_six(x,p.b.t)/6)/p.vol-1).max()
        move=norm(x-old).max()
        gap=min(v for k,v in stat.items() if k.endswith('_min'))
        y=seam[:,1].min(initial=1.)
        history.append(dict(sweep=i+1,steps=steps,frame=frame,motion_mm=move,
                        patch_pct=vol,min_y=y,max_opening=opening.max(initial=0.),
                        mean_opening=opening.sum()/max(1,len(seam)),wall_s=perf_counter()-start,**stat))
        if vol<1e-7 and gap>.006 and y>.005 and opening.max(initial=0.)<.08 and move<.003 and not stat.get('dental_crossings'):
            break
    return x,dict(sweeps=len(history),history=history,initial=initial_stat,cone_side=p.samples.side,
                  min_gap_mm=gap,min_seam_mm=y,extra=list(p.extra),
                  strict=bool(min(gap,y)>0),wall_s=perf_counter()-start)

def project(p,initial,predict=True,allow_release=True,budget=30):
    # A restarter must restore the original attachments before testing the
    # other side. A failed route must not silently loosen the accepted one.
    start=perf_counter()
    free=p.free.copy()
    extra=p.extra.copy()
    attempts=[]
    routes=[1,-1,0] if p.samples.lip and p.cones else [1]
    for side in routes:
        p.samples.side=side
        p.free[:]=free
        p.extra[:]=extra
        x,r=_attempt(p,initial,predict,allow_release,budget)
        if r['strict']: break
        if r['min_gap_mm']>-.5:
            attempts.append(r)
            x,r=_attempt(p,x,False,allow_release,30,polish=True)
            r['polish']=True
            if r['strict']: break
        attempts.append(r)
        print(p.key,'route',side,'residual',r['min_gap_mm'],'mm',flush=True)
    p.samples.side=1
    if not r['strict']:
        attempts.pop()
    if attempts:
        r['failed_attempts']=attempts
        r['wall_s']=perf_counter()-start
    return x,r

if __name__=='__main__':
    import nonlip_benchmark
    dom=Domain()
    for key in sys.argv[1:] or [a+'_'+b for a,b in CASES]+list(nonlip_benchmark.KEYS):
        p=(nonlip_benchmark.problem(key) if key in nonlip_benchmark.KEYS else
           lip_problem(dom,*next(z for z in CASES if '_'.join(z)==key)))
        Contacts(p)
        x,r=project(p,p.seed)
        save(ROOT/'.cache'/(key+'.json'),r)
        print(key,r['sweeps'],r['wall_s'],r['extra'],r['initial'])
        for h in r['history']:
            print('   ',h['sweep'],*(f'{h.get(k,0):.5g}' for k in
                ('motion_mm','patch_pct','min_y','mean_opening','dental_min','tusk_min','ridge_min')),
                'J',min(t['min_J'] for t in h['steps']))
        if not p.samples.lip: print(p.measure(x))
