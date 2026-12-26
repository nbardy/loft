"""Lane 10. Fixed glossy skeleton, editable pigment, reciprocal port power.

Run from a one-core agent-build slot. No GPU calls. The only native helper
integrates projected spatial overlap. All transport and scoring is below.
"""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from functools import cache

import numpy as np
from numpy.linalg import eigvalsh, norm, solve
import scipy
from scipy.sparse import coo_matrix, csr_matrix

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
FAMILIES = ('Pore', 'Wrinkle', 'Hide', 'Bronze')
SEED = 10261227
HERO = 5
W = np.array([6, 9, 9, 10, 15, 15], float) / 64
N = 9
M = len(W)
AZ = 6
L = 2*AZ
UP = np.triu_indices(N, 1)
TP = np.triu_indices(M, 1)
PP_TOL = 1e-9
EIG_TOL = 1e-10
RIM = np.array([[.93,.52,.33],[.87,.38,.22],[.57,.68,.31],[.97,.56,.19]])
DEEP = np.array([[.24,.035,.015],[.115,.018,.012],[.025,.044,.026],[.055,.16,.12]])


def peak(x):
    return float(np.max(np.abs(x)))


def pp(x):
    return 100*peak(x/W[:,None])


def facets(t):
    return .5*np.cross(t[:,1]-t[:,0], t[:,2]-t[:,0])


def wrinkle(j, rng):
    # Open Y-shaped channel, with independent curvature along the three arms.
    k, m = 10, 8
    y, x = np.mgrid[-1:1:complex(m+1), -1:1:complex(k+1)]
    p = rng.uniform(-1,1)
    spine = .13*np.sin(3*y+p)+.06*p
    branch = np.maximum(y+.15,0)
    d = np.minimum(abs(x-spine-(.54+.11*p)*branch),abs(x-spine+.64*branch))
    width = .14+.09*rng.random()
    h = np.exp(-(d/width)**(1 if j%2==0 else 2))
    z = -(.55+.87*rng.random())*(.09+.91*h)*((1-x*x)*(1-y*y))**.42
    grid = np.stack((x, y*rng.uniform(1.05,1.65), z), axis=-1)
    wall = []
    for r in range(m):
        for c in range(k):
            a,b = grid[r,c:c+2]
            d,e = grid[r+1,c:c+2]
            # Cut each corner through its interior point. A flat zero-depth
            # corner triangle would coincide with the aperture.
            if (r==0 and c==k-1) or (r==m-1 and c==0):
                wall.extend([[a,b,d],[b,e,d]])
            else:
                wall.extend([[a,b,e],[e,d,a]])
    rim = np.concatenate([grid[0,:-1],grid[:-1,-1],grid[-1,:0:-1],grid[:0:-1,0]])
    return wall, rim


def ring_mesh(c, j, rng):
    count = 16
    phi = np.arange(count)*2*np.pi/count
    u,v = np.cos(phi),np.sin(phi)
    phase = rng.uniform(0, 2*np.pi)
    wobble = np.cos(3*phi+phase)
    t = np.arange(4)[:,None]/4
    if c==0:
        # Spherical polar sampling gives an actual faceted hemisphere at j=0.
        radius = np.cos(t*np.pi/2)*(1+(j!=0)*.07*wobble)
        depth = 1. if j==0 else rng.uniform(.78,1.42)
        ratio = 1. if j==0 else rng.uniform(.77,1.18)
        z = -depth*np.sin(t*np.pi/2)*np.ones_like(u)
        rings = np.stack((radius*u,ratio*radius*v,z),axis=-1)
    elif c==2:
        # A slit above a flared chamber. Changing radius with depth produces
        # re-entrant walls even in the absence of the meandering center line.
        depth = rng.uniform(.85,1.58)
        neck = rng.uniform(.105,.24)
        width = np.array([neck, .72*neck, rng.uniform(.37,.62), .36])[:,None]
        length = np.array([1., .95, 1.05, .84])[:,None]
        x = length*u
        y = width*v*(1+.13*wobble)+.095*np.sin(3.7*x+phase)
        z = -depth*np.array([0.,.16,.48,.86])[:,None]*np.ones_like(x)
        rings = np.stack((x,y,z),axis=-1)
    elif c==3:
        depth = rng.uniform(.29,.76)
        radius = (1-t)*(1+.085*wobble+.04*np.sin(5*phi))
        x,y = radius*u, rng.uniform(.67,1.25)*radius*v
        z = -depth*(1-(1-t)**rng.uniform(1.4,2.8))*(1+.22*(1-t)*wobble+.08*u)
        rings = np.stack((x,y,z),axis=-1)
    else:
        raise ValueError(c)
    bottom = np.array([0., .095*np.sin(phase) if c==2 else 0., -depth])
    wall = []
    for i in range(count):
        k = (i+1)%count
        for top,base in zip(rings[:-1],rings[1:]):
            wall.extend([[top[i],top[k],base[i]], [top[k],base[k],base[i]]])
        wall.append([rings[-1,i],rings[-1,k],bottom])
    return wall, rings[0]


def mesh(c,j):
    rng = np.random.default_rng(SEED+c*100+j)
    wall,rim = wrinkle(j,rng) if c==1 else ring_mesh(c,j,rng)
    # A fan is valid for the round and rectangular mouths. Curved slits
    # require a strip triangulation between the +y and -y rim chains.
    if c==2:
        cap = [[rim[0],rim[1],rim[-1]],[rim[7],rim[8],rim[9]]]
        for i in range(1,7):
            cap.extend([[rim[i],rim[i+1],rim[-i]],[rim[i+1],rim[-i-1],rim[-i]]])
    else:
        cap = [[a,b,np.zeros(3)] for a,b in zip(rim,np.roll(rim,-1,axis=0))]
    aperture = facets(np.array(cap))[:,2]
    assert aperture.min()>0
    # Transform each vertex once. Different rows of a batched 3x2 multiply
    # can round the same shared vertex differently, opening a hairline seam.
    points,index = np.unique(np.asarray(wall+cap).reshape(-1,3),axis=0,return_inverse=True)
    points /= np.sqrt(aperture.sum())
    angle = rng.uniform(0,2*np.pi)
    points[:,:2] = points[:,:2] @ np.array([[np.cos(angle),np.sin(angle)],[-np.sin(angle),np.cos(angle)]])
    ids = index.reshape(-1,3)
    edges = np.sort(np.stack([ids,np.roll(ids,-1,axis=1)],axis=-1).reshape(-1,2),axis=1)
    count = np.unique(edges,axis=0,return_counts=True)[1]
    assert (count==2).all() and len(points)-len(count)+len(ids)==2,(c,j,count)
    return np.ascontiguousarray(points[ids]),len(wall)


def ordinates(refine):
    # Integrate dOmega/pi = dmu dphi/pi. Clipping in the projection plane
    # already contributes the cosine. Split exactly at every aperture edge.
    na = 24*refine
    phi = -np.pi/4 + (np.arange(na)+.5)*2*np.pi/na
    split = np.sqrt(5/8)
    dirs,weights,ports,world = [],[],[],[]
    for band,(lo,hi,k) in enumerate([(split,1.,4),(0.,split,8)]):
        x,w = np.polynomial.legendre.leggauss(k*refine)
        for z,dz in zip(lo+(hi-lo)*(x+1)/2,w*(hi-lo)/2):
            r = np.sqrt(1-z*z)
            dirs.extend(np.column_stack((r*np.cos(phi),r*np.sin(phi),np.full(na,z))))
            weights.extend([2*dz/na]*na)
            ports.extend(3*band+np.searchsorted([np.pi/4,np.pi],phi))
            world.extend(8*band+np.arange(na)*8//na)
    dirs,weights,ports,world = map(np.asarray,(dirs,weights,ports,world))
    assert peak(np.bincount(ports,weights*dirs[:,2])-W)<2e-15
    return dirs,weights,ports,world


@cache
def integrator():
    ext = '.dylib' if sys.platform=='darwin' else '.so'
    lib = HERE/('.footprints'+ext)
    cmd = ['clang++','-O3','-std=c++17','-ffp-contract=off',
           '-dynamiclib' if sys.platform=='darwin' else '-shared','-fPIC',
           str(HERE/'footprints.cpp'),'-o',str(lib)]
    if not lib.exists() or lib.stat().st_mtime < (HERE/'footprints.cpp').stat().st_mtime:
        subprocess.run(cmd,check=True,cwd=HERE)
    fn = ctypes.CDLL(str(lib)).footprints
    fn.argtypes = [ctypes.c_int]*2+[ctypes.c_void_p]*3
    fn.restype = ctypes.c_int
    return fn


def flights(tri,n,refine):
    """Symmetric first-flight matrix in (triangle, local incident bin) space."""
    dirs,wt,port,world = ordinates(refine)
    face = facets(tri[:n])
    area = norm(face,axis=1)
    normal = face/area[:,None]
    tangent = np.cross(np.eye(3)[np.argmin(abs(normal),axis=1)],normal)
    tangent /= norm(tangent,axis=1)[:,None]
    bitan = np.cross(normal,tangent)
    # Store only nonzero ordered flights. Reverse flights have equal power.
    rows,cols,power = [],[],[]
    B = np.zeros((n*L,M))
    U = np.zeros((n*L,32))
    moment = np.zeros((n*L,3))
    spatial = 0.
    for start in range(0,len(dirs),48):
        sub = slice(start,start+48)
        d = np.ascontiguousarray(dirs[sub])
        F = np.zeros((len(d),len(tri),len(tri)))
        status = integrator()(len(tri),len(d),tri.ctypes.data,d.ctypes.data,F.ctypes.data)
        if status:
            raise ArithmeticError(f'footprint status {status} at direction {start}')
        signed = d@face.T
        pos,neg = F[:,:n].sum(2), F[:,:,:n].sum(1)
        spatial = max(spatial,peak(pos-np.maximum(signed,0)),peak(neg-np.maximum(-signed,0)),
                      peak(F[:,n:,:]),peak(F[:,:n,n:].sum((1,2))-d[:,2]))
        # A facet sees +d at the start of a flight, -d at the end.
        sign = np.where(signed>=0,1.,-1.)
        mu = abs(d@normal.T)
        az = np.arctan2((d@bitan.T)*sign,(d@tangent.T)*sign)
        cell = np.floor(az*(AZ/(2*np.pi))).astype(int)%AZ + AZ*(mu<np.sqrt(.5))
        ids = np.arange(n)*L+cell
        qt = wt[sub,None]
        np.add.at(moment,ids,((pos-neg)*qt)[:,:,None]*d[:,None,:])
        np.add.at(B,(ids,port[sub,None]),F[:,:n,n:].sum(2)*qt)
        k,i,j = np.nonzero(F[:,:n,:n])
        src,dst = ids[k,i],ids[k,j]
        mass = F[k,i,j]*wt[start+k]
        rows.append(src)
        cols.append(dst)
        power.append(mass)
        # Same directional marginals as exact flights, but no pair identity.
        np.add.at(U,(src,world[start+k]),mass)
        np.add.at(U,(dst,16+world[start+k]),mass)
    row,col,val = map(np.concatenate,(rows,cols,power))
    J = coo_matrix((val,(row,col)),shape=(L*n,L*n)).tocsr()
    J = J+J.T
    h = (J@np.ones(n*L)+B.sum(1)).reshape(n,L)
    unit = moment.reshape(n,L,3)
    length = norm(unit,axis=2)
    unit /= np.where(length>0,length,1.)[:,:,None]
    unit = np.where((length>0)[:,:,None],unit,normal[:,None,:])
    assert peak(J@np.ones(n*L)-U.sum(1))<2e-12
    assert spatial<2e-10 and peak(B.sum(0)-W)<1e-11
    return J,B,U,h,unit,normal,dict(ordinates=len(dirs),footprint_error=spatial,
        port_error=peak(B.sum(0)-W),area_relative=peak(h.sum(1)/area-1),
        no_direct_view=int((B.reshape(n,L,M).sum((1,2))==0).sum()),
        wall_area=float(area.sum()),wall_facets=n,empty_channels=int((h==0).sum()))


def ggx(h,unit,normal,f0,alpha):
    """Power to radiance. Schlick + GGX + separable Smith masking."""
    mu = (unit*normal[:,None,:]).sum(2)
    assert mu.min()>0
    dot = unit@unit.transpose(0,2,1)
    vh = np.sqrt(np.clip((1+dot)/2,1e-15,1.))
    nh = (mu[:,:,None]+mu[:,None,:])/(2*vh)
    piD = alpha**2/(1+(alpha**2-1)*np.minimum(nh,1.)**2)**2
    fresnel = f0+(1-f0)*(1-vh)**5
    g = 1/(mu+np.sqrt(alpha**2+(1-alpha**2)*mu**2))
    R = piD*fresnel*(g[:,:,None]*g[:,None,:])/h.sum(1)[:,None,None]
    # If a coarse angular cell oversamples a spike, scale the entire block
    # symmetrically. A one-sided row clamp would destroy reciprocity.
    before = np.einsum('ijk,ik->ij',R,h).max(1)
    R *= np.minimum(1.,.95/before)[:,None,None]
    ell = 1-np.einsum('ijk,ik->ij',R,h)
    a = (h*ell).sum(1)
    return R,ell,a,dict(specular_max_before=float(before.max()),scaled_facets=int(sum(before>.95)),
                        min_diffuse_share=float(ell.min()))


def eliminate(J,B,R,ell,a):
    """Collapse arbitrary fixed specular paths into a reciprocal diffuse graph."""
    n = len(a)
    E = csr_matrix((ell.ravel(),(np.arange(n*L),np.repeat(np.arange(n),L))),shape=(n*L,n))
    src = np.column_stack(((J@E).toarray(),B))
    def reflect(x):
        return (R@x.reshape(n,L,-1)).reshape(n*L,-1)
    V = src
    for step in range(1,512):
        reflected = reflect(V)
        nex = src+J@reflected
        # Test the residual of every diffuse and aperture RHS before reuse.
        residual = peak(nex-V)
        if residual<2e-16:
            break
        V = nex
    else:
        raise ArithmeticError('glossy elimination failed')
    upper = E.T@V
    lower = B.T@reflected
    lower[:,:n] += (E.T@B).T
    raw = np.vstack([upper,lower])
    assert raw.min()>=0 and peak(raw-raw.T)<1e-11
    S = (raw+raw.T)*.5
    G,Z,T = S[:n,:n],S[:n,n:],S[n:,n:]
    audit = dict(specular_iterations=step,specular_residual=residual,pre_symmetry=peak(raw-raw.T),
                 eliminated_row=peak(S.sum(1)-np.r_[a,W]),direct_specular_fraction=float(T.sum()))
    assert audit['eliminated_row']<1e-11
    return G,Z,T,audit


def direct_walk(J,B,R,ell,a,rho):
    """Independent full angular fixed point. No Schur elimination or grouping."""
    n = len(a)
    K = R+(rho/a)[:,None,None]*ell[:,:,None]*ell[:,None,:]
    X = np.zeros_like(B)
    for step in range(1,4001):
        update = (K@(J@X+B).reshape(n,L,M)).reshape(n*L,M)
        if peak(update-X)<1e-13:
            return B.T@update,step
        X = update
    raise ArithmeticError('full angular iteration did not converge')


def shuffled_walk(U,B,R,ell,a):
    """Directional, height-independent redistribution between wall hits."""
    n = len(a)
    masses = U.sum(0)[:16]
    assert peak(masses-U.sum(0)[16:])<1e-12
    keep = np.flatnonzero(masses>0)
    k = len(keep)
    D = np.diag(masses[keep])
    Z = np.block([[np.zeros_like(D),D],[D,np.zeros_like(D)]])
    C = np.column_stack([B,U[:,np.r_[keep,keep+16]]]).reshape(n,L,-1)
    spec = np.einsum('nji,njk->ik',C,R@C)
    diff = np.einsum('ni,nij->nj',ell,C)
    def scatter(rho):
        local = spec+diff.T@((rho/a)[:,None]*diff)
        coupling = local[M:,:M]
        # Woodbury reduction sums the infinite random walk on 2k directions.
        return local[:M,:M]+coupling.T@solve(Z-local[M:,M:],coupling)
    return scatter


def cluster(a,G,B):
    """Cook's weighted Ward + constant-probe descent, with glossy self returns."""
    from scipy.spatial.distance import pdist
    probes = (.53,.87,1.)
    refs = [solve(np.diag(a/r)-G,B) for r in probes]
    X = np.hstack([z/np.sqrt(W) for z in [B/a[:,None],*refs]])
    labels = np.arange(len(a))
    mass = a.copy()
    while len(X)>N:
        i,j = np.triu_indices(len(X),1)
        idx = np.argmin(pdist(X,'sqeuclidean')/(1/mass[i]+1/mass[j]))
        u,v = i[idx],j[idx]
        X[u] += (X[v]-X[u])*mass[v]/(mass[u]+mass[v])
        mass[u] += mass[v]
        X,mass = np.delete(X,v,0),np.delete(mass,v)
        labels[labels==v] = u
        labels[labels>v] -= 1
    eye = np.eye(N)
    for _ in range(12):
        P = eye[labels]
        src,dst = np.nonzero((P==0)&(P.sum(0)[labels,None]>1))
        src,dst = np.r_[src,0],np.r_[dst,labels[0]]
        d = eye[dst]-P[src]
        areas = P.T@a+d*a[src,None]
        z = P.T@B+d[:,:,None]*B[src,None,:]
        update = d[:,:,None]*(G@P)[src,None,:]
        # Unlike bare planar transport, returning via a mirror can put
        # power on the same face. Keep the quadratic term of the move.
        q = P.T@G@P+update+update.transpose(0,2,1)+G[src,src,None,None]*d[:,:,None]*d[:,None,:]
        loss = np.zeros(len(d))
        for r,ref in zip(probes,refs):
            y = solve(areas[:,:,None]/r*eye-q,z)
            err = ((B*ref).sum(0)-(z*y).sum(1))/W
            loss += err.max(1)+err.mean(1)
        best = loss.argmin()
        if loss[best]>=loss[-1]-1e-14:
            break
        labels[src[best]] = dst[best]
    P = eye[labels]
    order = np.argsort((P.T@B).sum(1)/(P.T@a))
    return P[:,order]


def paints(c,j):
    rng = np.random.default_rng(SEED+1000+100*c+j)
    t = np.clip((np.arange(N)/8-.12)/.78,0.,1.)
    blend = (1-t*t*(3-2*t))*.85
    edits = [np.full(N,r) for r in (1.,.99,.94,.82,.6,.35,.12,.02)]
    edits.extend((RIM[c]+blend[:,None]*(DEEP[c]-RIM[c])).T)
    edits.extend([np.linspace(.03,.98,N),np.linspace(.98,.03,N)])
    for k in (2,4,7):
        mask = np.arange(N)<k
        edits.extend([np.where(mask,.02,.99),np.where(mask,.99,.02)])
    edits.extend(.02+.97*rng.beta(.4,.4,(5,N)))
    edits.extend(.02+.97*rng.beta(2.,2.,(5,N)))
    for k in (1,4,7):
        mask = np.where(rng.permutation(N)<k,.02,.99)
        while np.any(np.all(np.asarray(edits)==mask,axis=1)):
            mask = np.where(rng.permutation(N)<k,.02,.99)
        edits.append(mask)
    assert len(edits)==32 and len(np.unique(edits,axis=0))==32
    return np.array(edits)


def unpack(words):
    v = words.view('<f2').astype(float)
    Q,T = np.zeros((N,N)),np.zeros((M,M))
    Q[UP],T[TP] = v[:36],v[99:]
    Q += Q.T.copy()
    T += T.T.copy()
    Z,A = v[36:90].reshape(N,M),v[90:99]
    np.fill_diagonal(Q,A-(Q.sum(1)+Z.sum(1)))
    np.fill_diagonal(T,W-(T.sum(1)+Z.sum(0)))
    return A,Q,Z,T


def pack(A,Q,Z,T):
    raw = np.r_[Q[UP],Z.ravel(),A,T[TP]].astype('<f2')
    if not np.isfinite(raw).all() or raw.min()<0:
        raise ValueError('invalid f16 exchange scale')
    a,q,z,t = unpack(raw.view('<u4'))
    before = np.r_[q.diagonal(),t.diagonal()]
    # All coefficients are dyadic. Lower a single positive port coupling
    # to floor16 if its column overdraws the exact aperture measure.
    for b in np.flatnonzero(t.diagonal()<0):
        i = z[:,b].argmax()
        value = z[i,b]+t[b,b]
        if value<0:
            raise ArithmeticError('insufficient port exchange to absorb quantization')
        h = np.float16(value)
        if float(h)>value:
            h = np.nextafter(h,np.float16(0.))
        raw[36+i*M+b] = h
    _,q,z,_ = unpack(raw.view('<u4'))
    np.fill_diagonal(q,0.)
    floor = q.sum(1)+z.sum(1)
    ceiling = floor.astype('<f2')
    low = ceiling.astype(float)<floor
    ceiling[low] = np.nextafter(ceiling[low],np.float16(np.inf))
    raw[90:99] = np.maximum(raw[90:99],ceiling)
    words = raw.view('<u4')
    a,q,z,t = unpack(words)
    if not np.isfinite(raw).all() or a.min()<=0 or z.sum(0).min()<=0:
        raise ValueError('underflow or overflow')
    # Positive definite grounded Laplacian iff each component has an exit.
    np.linalg.cholesky(np.diag(a)-q)
    row = max(peak(q.sum(1)+z.sum(1)-a),peak(t.sum(1)+z.sum(0)-W))
    after = np.r_[q.diagonal(),t.diagonal()]
    assert words.nbytes==228
    return words,(a,q,z,t),dict(row=row,negative=int(sum(after<0)),
        min_diagonal=float(after.min()),before_negative=int(sum(before<0)),
        before_min=float(before.min()),lowered_ports=int(sum(before[N:]<0)),
        raised_areas=int(sum(a>A.astype('<f2').astype(float))))


def mirror(a,q,z,t,edits):
    """F32 operation-order model of the solve pass, without FMA contraction."""
    r = edits.astype('f')
    area,Q,Z,T = [x.astype('f') for x in (a,q,z,t)]
    l = np.zeros((len(r),N,N),'f')
    u = np.broadcast_to(Z,(len(r),N,M)).copy()
    for i in range(N):
        l[:,i,i] = area[i]*(1-r[:,i])/r[:,i]
        for b in range(M):
            l[:,i,i] += Z[i,b]
    for i,j in zip(*UP):
        l[:,j,i] = -Q[i,j]
        l[:,i,i] += Q[i,j]
        l[:,j,j] += Q[i,j]
    for i in range(N):
        for j in range(i):
            for k in range(j):
                l[:,i,j] -= l[:,i,k]*l[:,j,k]
            l[:,i,j] /= l[:,j,j]
        for k in range(i):
            l[:,i,i] -= l[:,i,k]*l[:,i,k]
        l[:,i,i] = np.sqrt(l[:,i,i])
        for k in range(i):
            u[:,i] -= l[:,i,k,None]*u[:,k]
        u[:,i] /= l[:,i,i,None]
    # All rounded port summands are multiples of 2^-24 and total < 1.
    s = np.broadcast_to(T,(len(r),M,M)).copy()
    for i in range(N):
        s += u[:,i,:,None]*u[:,i,None,:]
    measure = (W[:,None]*W[None,:]).astype('f')
    return (s/measure).astype(float)*measure


def evaluate(a,G,B,T,P,coarse,decoded,edits,shuffle,G0,B0):
    A,Q,Z,_ = coarse
    aq,q,z,t = decoded
    H = np.diag(a)-G
    D = np.column_stack([B,H@P,a[:,None]*P])
    K = D.T@solve(H,D)
    a0 = G0.sum(1)+B0.sum(1)
    W0 = np.diag(a0)-G0
    K0 = D.T@solve(W0,D)
    f32 = mirror(aq,q,z,t,edits)
    rows = []
    b = B.sum(1)
    f = 1-b/a
    escape = b.sum()/a.sum()
    shape = B.T@f
    for r,sh in zip(edits,f32):
        rho = P@r
        Hr = np.diag(A/r)-Q
        Y = solve(Hr,Z)
        Sc = T+Z.T@Y
        Sq = t+z.T@solve(np.diag(aq/r)-q,z)
        C = np.vstack([np.eye(M),-Y,-(1/r-1)[:,None]*Y])
        upper = C.T@K@C
        # A priori entry bounds using the two reduced solves only. The
        # diagonal of a PSD error is one-sided. Include the signed shift.
        def bound(approx):
            e = np.maximum(upper.diagonal(),0.)
            shift = approx-Sc
            limit = np.sqrt(np.outer(e,e))+abs(shift)
            np.fill_diagonal(limit,np.maximum(abs(shift.diagonal()),abs(e-shift.diagonal())))
            return limit
        cert = bound(Sq)
        cert32 = bound(sh)
        # Full solves below this line are exclusively for scoring.
        Hfine = np.diag(a/rho)-G
        fine = T+B.T@solve(Hfine,B)
        raw = B0.T@solve(np.diag(a0/rho)-G0,B0)
        blind = T+np.outer(B.sum(0),B.sum(0))/(b.sum()+a.sum()*(a.sum()/(a@rho)-1))
        mean = (a@rho)/a.sum()
        one = T+B.T@((rho/a)[:,None]*B)
        kc = one+np.outer(shape,shape)/shape.sum()*(mean**2*escape/(1-mean*(1-escape)))
        d = B.T@(rho*f)
        wm = one+np.outer(d,d)/((a*f)@(1-rho*f))
        proxy = shuffle(rho)
        delta = fine-Sc
        res = B-Hfine@P@Y
        identity = peak(delta-res.T@solve(Hfine,res))
        eps = peak(eigvalsh(Sq-Sc))
        eig = [eigvalsh(X)[0] for X in (delta,upper-delta,
               fine-Sq+eps*np.eye(M),upper-(fine-Sq)+eps*np.eye(M))]
        rows.append(dict(error=pp(Sq-fine),blind=pp(blind-fine),heitz=pp(proxy-fine),
             kc=pp(kc-fine),well_mixed=pp(wm-fine),no_gloss=pp(raw-fine),
             ideal=pp(delta),quantization=pp(Sq-Sc),eps_quant=eps,
             f32_error=pp(sh-fine),f32_drift=pp(sh-Sq),cert=pp(cert),cert32=pp(cert32),
             excess=float(np.max(100*(abs(Sq-fine)-cert)/W[:,None])),
             excess32=float(np.max(100*(abs(sh-fine)-cert32)/W[:,None])),
             eig_lower=eig[0],eig_upper=eig[1],eig_packed=min(eig[2:]),
             # Factor m^-2 is applied outside for the geometry-only bound.
             gram0=C.T@K0@C,identity=identity,
             sym=max(peak(x-x.T) for x in (fine,Sq,sh)),min_entry=min(x.min() for x in (fine,Sq,sh)),
             energy=max(np.max(x.sum(1)/W-1) for x in (fine,Sq,sh)),
             S=fine,decoded=Sq,coarse=Sc,upper=upper,proxy=proxy,scalar=blind,
             f32=sh,kc_S=kc,mixed_S=wm))
    results = {k:np.array([row[k] for row in rows]) for k in rows[0]}
    results['best'] = np.minimum(results['blind'],results['heitz'])
    results['best_four'] = np.minimum.reduce([results[k] for k in ('blind','heitz','kc','well_mixed')])
    return results,K


def score(c,j):
    tri,n = mesh(c,j)
    alpha = (.32,.43,.56,.68)[j%4]
    f0 = ((.025,.043,.07),(.03,.055,.09),(.035,.065,.12),(.28,.46,.63))[c][j//4]
    J,B,U,h,unit,normal,audit = flights(tri,n,1)
    R,ell,a,gloss = ggx(h,unit,normal,f0,alpha)
    G,Z,T,spec = eliminate(J,B,R,ell,a)
    G0 = J.toarray().reshape(n,L,n,L).sum((1,3))
    B0 = B.reshape(n,L,M).sum(1)
    P = cluster(a,G,Z)
    coarse = P.T@a,P.T@G@P,P.T@Z,T
    words,decoded,proj = pack(*coarse)
    edits = paints(c,j)
    shuffled = shuffled_walk(U,B,R,ell,a)
    data,K = evaluate(a,G,Z,T,P,coarse,decoded,edits,shuffled,G0,B0)
    data['geometry_upper'] = data.pop('gram0')/ell.min()**2
    data['eig_geometry'] = eigvalsh(data['geometry_upper']-(data['S']-data['coarse']))[:,0]
    white = {f'white_{key}':peak(data[key][0].sum(1)/W-1) for key in
             ('S','decoded','f32','scalar','proxy','kc_S','mixed_S')}
    white['white'] = max(white['white_S'],white['white_decoded'],white['white_f32'])
    # Score the native phase-space transport without specular elimination.
    walk,steps = direct_walk(J,B,R,ell,a,P@edits[9])
    audit.update(gloss,**spec,**proj,**white,family=FAMILIES[c],case=j,alpha=alpha,f0=f0,
                 walk_steps=steps,walk_residual=peak(walk-data['S'][9]),sym=peak(data.pop('sym')))
    fine = dict(tri=tri,a=a,G=G,B=Z,T=T,G0=G0,B0=B0,P=P,K=K)
    if j==HERO:
        Jh,Bh,_,hh,uh,nh,info = flights(tri,n,2)
        Rh,eh,ah,_ = ggx(hh,uh,nh,f0,alpha)
        Gh,Zh,Th,_ = eliminate(Jh,Bh,Rh,eh,ah)
        refined = np.array([Th+Zh.T@solve(np.diag(ah/(P@r))-Gh,Zh) for r in edits])
        fine['refined_S'] = refined
        audit.update(refined_area_relative=info['area_relative'],
                     angular_drift_pp=[pp(x-y) for x,y in zip(data['S'],refined)])
    data.update(rho=edits,payload=words)
    return audit,data,fine


def stats(x):
    return dict(mean=float(np.mean(x)),p95=float(np.percentile(x,95)),max=float(np.max(x)))


def summary(data,ix):
    keys = ('error','blind','heitz','kc','well_mixed','best','best_four','ideal',
            'no_gloss','quantization','f32_drift','f32_error','cert','cert32')
    values = {k:stats(data[k][ix]) for k in keys}
    err = data['error'][ix]
    bound = data['cert'][ix]
    gains = {}
    for k in ('blind','heitz','kc','well_mixed','best','best_four'):
        gains[k] = {q:values[k][q]/values['error'][q] for q in ('mean','p95')}
        gains[k].update(wins=int(np.sum(err<data[k][ix])),
                        reduction_pct=100*(1-1/gains[k]['mean']))
    lower = {k:float(np.min(data[k][ix])) for k in
             ('eig_lower','eig_upper','eig_packed','eig_geometry','min_entry')}
    upper = {k:float(np.max(data[k][ix])) for k in
             ('excess','excess32','identity','eps_quant','energy')}
    violations = np.logical_or.reduce([data[k][ix]<-EIG_TOL for k in lower if k.startswith('eig_')])
    return dict(n=err.size,pp=values,gain=gains,minima=lower,maxima=upper,
                within_2_5=int((err<=2.5).sum()),certified_2_5=int((bound<=2.5).sum()),
                false_accepts=int(((err>2.5)&(bound<=2.5)).sum()),psd_violations=int(sum(violations.ravel())),
                cert_violations=int((data['excess'][ix]>PP_TOL).sum()),
                mirror_violations=int((data['excess32'][ix]>PP_TOL).sum()))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path,obj):
    path.write_text(json.dumps(obj,indent=2,allow_nan=False,default=lambda x:x.item())+'\n')


def integrate_scene(payload):
    wgsl,scene = [HERE/('micro_cavity_demo.'+ext) for ext in ('wgsl','loft')]
    words = payload[HERO::12].ravel()
    assert words.shape==(228,) and '//' not in scene.read_text()
    body = ',\n'.join('    '+', '.join(f'0x{int(v):08x}u' for v in words[i:i+6]) for i in range(0,228,6))
    pattern = r'const PAYLOAD: array<u32, 228> = array<u32, 228>\([^;]*\);'
    source,count = re.subn(pattern,'const PAYLOAD: array<u32, 228> = array<u32, 228>(\n'+body+'\n);',
                           wgsl.read_text())
    if count!=1:
        raise ValueError('expected one 228-word WGSL payload declaration')
    wgsl.write_text(source)
    embedded = [int(v,16) for v in re.findall(r'0x([0-9a-f]+)u',re.search(pattern,source).group())]
    assert np.array_equal(embedded,words)
    checks = {}
    for name,cmd in [('wgsl',['wgsl-check','--forbid-holes','--json',wgsl]),
                     ('loft',['check','--offline','--json',scene])]:
        proc = subprocess.run([ROOT/'target/lab/loft',*cmd],cwd=ROOT,capture_output=True,text=True)
        if proc.returncode:
            print(proc.stdout,proc.stderr)
        checks[name] = json.loads(proc.stdout)
    passes = checks['loft'].get('l0_static',{}).get('passes',[])
    checks['valid'] = bool(checks['loft']['ok'] and checks['wgsl']['ok'] and
        len(passes)==2 and all(p['det'] and p['storage_buffers']<=8 for p in passes))
    checks.update(embedded_bytes=int(words.nbytes),gpu_executed=False,metal_overhead_ms=None,
                  target_ms=.3,hero_indices=list(range(HERO,48,12)),cache_bytes=168*16)
    return checks


def package(data,audits):
    from proof import main as draw_plate
    pooled = summary(data,slice(None))
    families = {name:summary(data,data['family']==name) for name in FAMILIES}
    maxima = {k:max(g[k] for g in audits) for k in
             ('row','sym','white','white_S','white_decoded','white_f32','white_proxy','white_scalar',
              'white_kc_S','white_mixed_S','footprint_error','area_relative','port_error',
              'walk_residual','walk_steps','pre_symmetry','eliminated_row','specular_iterations',
              'specular_residual','specular_max_before')}
    counts = {k:sum(a[k] for a in audits) for k in
              ('wall_facets','before_negative','negative','raised_areas','lowered_ports',
               'no_direct_view','scaled_facets','empty_channels')}
    refine = {a['family']:stats(a['angular_drift_pp']) for a in audits if 'angular_drift_pp' in a}
    worst = np.unravel_index(np.argmax(data['error']),data['error'].shape)
    checks = integrate_scene(data['payload'])
    draw_plate()
    gates = dict(scene=checks['valid'],nonnegative=counts['negative']==0 and pooled['minima']['min_entry']>=0,
        row=maxima['row']==0,white=maxima['white']<=1e-4,reciprocity=maxima['sym']<1e-10,
        angular_solve=maxima['walk_residual']<1e-9,identity=pooled['maxima']['identity']<1e-10,
        psd=pooled['psd_violations']==0,certified=pooled['cert_violations']==pooled['mirror_violations']==0,
        no_false_accepts=pooled['false_accepts']==0)
    files = ['cavity_3d_glossy.py','footprints.cpp','proof.py','micro_cavity_demo.loft',
             'micro_cavity_demo.wgsl','cavities_228b.bin','case_scores.npz','bakes.npz',
             'geometry_audit.json','cavity_3d_glossy_proof.webp','PLAN.md']
    result = dict(seed=SEED,python=sys.version.split()[0],numpy=np.__version__,scipy=scipy.__version__,
        scope='CPU discrete ordinates, exact projected spatial integral per direction, fixed specular wall',
        score='max over a,b of 100 |delta S_ab|/w_a, pp',pp_tolerance=PP_TOL,eigen_tolerance=EIG_TOL,
        directions=288,refined_directions=1152,wall_channels=L,aperture_weights=W.tolist(),
        payload_bytes=228,offline_gram_bytes=24*24*8,groups=N,diagonals_checked=(N+M)*48,
        totals=counts,maxima=maxima,pooled=pooled,by_family=families,refined_drift_pp=refine,
        worst=dict(family=data['family'][worst[0]],case=worst[0]%12,edit=worst[1],
                   error_pp=data['error'][worst],bound_pp=data['cert'][worst]),
        failures_2_5=np.argwhere(data['error']>2.5).tolist(),
        static=checks,gates=gates,sha256={file:digest(HERE/file) for file in files})
    write_json(HERE/'metrics_lane_10.json',result)
    print(json.dumps(dict(gates=gates,means={k:v['mean'] for k,v in pooled['pp'].items()},
                          gain=pooled['gain'],maxima=maxima,totals=counts),default=lambda x:x.item(),indent=2))
    if not all(gates.values()):
        raise ArithmeticError(gates)
    # Reuse the same CPU admission for the independent checks and preview.
    import replay
    replay.main()


def main():
    if sys.argv[1:]==['--package']:
        with np.load(HERE/'case_scores.npz') as cache_data:
            package(dict(cache_data),json.loads((HERE/'geometry_audit.json').read_text()))
        return
    if sys.argv[1:]:
        raise ValueError('expected no arguments or --package')
    audits,results,bakes = [],[],{}
    for c,name in enumerate(FAMILIES):
        for j in range(12):
            audit,data,fine = score(c,j)
            audits.append(audit)
            results.append(data)
            bakes.update({f'{k}_{12*c+j:02d}':v for k,v in fine.items()})
            print(f"{name} {j:2d} | mean {data['error'].mean():.4f} pp | "
                  f"max {data['error'].max():.4f} | white {audit['white']:.2e}",flush=True)
    combined = {k:np.stack([d[k] for d in results]) for k in results[0]}
    combined.update({k:np.array([a[k] for a in audits]) for k in
                     ('family','alpha','f0','white','sym','row','negative')})
    combined['w'] = W
    for c in range(4):
        idx = 12*c+HERO
        combined[f'tri{c}'] = bakes[f'tri_{idx:02d}'][:audits[idx]['wall_facets']]
    assert combined['error'].shape==(48,32) and combined['payload'].nbytes==48*228
    for k,v in combined.items():
        if k!='family' and not np.isfinite(v).all():
            raise ArithmeticError(f'non-finite {k}')
    combined['payload'].tofile(HERE/'cavities_228b.bin')
    np.savez_compressed(HERE/'case_scores.npz',**combined)
    np.savez_compressed(HERE/'bakes.npz',**bakes)
    write_json(HERE/'geometry_audit.json',audits)
    package(combined,audits)


if __name__=='__main__':
    main()
