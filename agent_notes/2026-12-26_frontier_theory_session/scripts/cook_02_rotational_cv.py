#!/usr/bin/env python3
"""Cook 02. Run with uv run --with numpy --with scipy --with matplotlib python.
Set OPENBLAS_NUM_THREADS, OMP_NUM_THREADS and VECLIB_MAXIMUM_THREADS to 1.
Default runs the full experiment. --resume continues at the next complete case.
--summarize regenerates derived statistics and the plate from measured cases.
"""
import ctypes
import json
import subprocess
import tempfile
import math
import os
import platform
import resource
import sys
from fractions import Fraction as F
from pathlib import Path
from time import perf_counter, process_time

import numpy as np
if "--plate" not in sys.argv:
    import scipy
    from scipy.ndimage import map_coordinates
    from scipy.sparse import coo_matrix
    from scipy.sparse.linalg import splu
    from scipy.special import eval_legendre, erfc

HERE = Path(__file__).parent
OUT = HERE / "cook_02_results.json"
N, EPS, H, SEED = 65536, 1e-5, 1/8, 2026122602
BASE = ("vanilla", "oracle", "fd", "probe", "rq")
ROT = ("2d", "6d", "12d", "2h", "6h", "12h")
METHODS = BASE + ROT
QS = (1, 64, 1024)
DOM = ("cube", "cavity", "bumpy", "peanut")
CENTER = np.array([-.23, .08, .11])[:, None]
GRID = np.indices((17,)*3).reshape(3, -1)*H - 1
PHI = (1+math.sqrt(5))/2
ICO = np.array([[0,1,PHI], [0,-1,PHI], [1,PHI,0], [-1,PHI,0],
                [PHI,0,1], [PHI,0,-1]]) / math.sqrt(1+PHI**2)
HALF = {2: np.eye(3)[:1], 6: np.eye(3), 12: ICO}
ORBITS = {m: np.vstack((q, -q)) for m,q in HALF.items()}
ORBITS[4] = np.array([[1,1,1],[1,-1,-1],[-1,1,-1],[-1,-1,1]])/math.sqrt(3)


def dot(a, b):
    return np.einsum("i...,i...->...", a, b)


def norm(a):
    return np.sqrt(dot(a, a))


def haar(rng, n):
    # Matrix axes first, independent rotations last.
    q = rng.standard_normal((4,n))
    q /= norm(q)
    w,x,y,z = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-w*z), 2*(x*z+w*y)],
                     [2*(x*y+w*z), 1-2*(x*x+z*z), 2*(y*z-w*x)],
                     [2*(x*z-w*y), 2*(y*z+w*x), 1-2*(x*x+y*y)]])


def exact_a(m, l):
    # Rational pair multiplicities. Even P_l at 1/sqrt(5) only uses rational powers.
    if m == 2:
        return F(1+(-1)**l, 2)
    if m == 4:
        return (1+3*sum(F(math.comb(l,j)**2,2**l)*F(-4,3)**(l-j)*F(2,3)**j
                        for j in range(l+1)))/4
    if l%2:
        return F(0)
    p = sum(F((-1)**j*math.comb(l,j)*math.comb(2*l-2*j,l), 2**l) *
            F(0 if m == 6 else 1,5)**(l//2-j) for j in range(l//2+1))
    return (1+(m//2-1)*p)/(m//2)


def spectral():
    results = {}
    for m in sorted(ORBITS):
        q = ORBITS[m]
        a = [exact_a(m,l) for l in range(17)]
        err = max(abs(eval_legendre(l,q@q.T).mean()-float(v)) for l,v in enumerate(a))
        assert err < 2e-14
        rng = np.random.default_rng([SEED, 100, m])
        samples = []
        # Two different zonal axes, residual also has power where A != 0.
        for _ in range(16):
            n = 8192
            xyz = np.einsum('ijn,mj->imn', haar(rng,n), q)
            u = sum(eval_legendre(l,xyz[2])/np.sqrt(l) for l in range(1,11))
            e = sum(.19*(-1)**l*eval_legendre(l,xyz[0]) for l in range(1,11))
            samples.append((u-e).mean(axis=0)+e[rng.integers(m,size=n),np.arange(n)])
        pred = sum((float(a[l])/l+(1-float(a[l]))*.19**2)/(2*l+1) for l in range(1,11))
        y = np.concatenate(samples)
        var = y.var(ddof=1)
        se = ((y-y.mean())**2).std(ddof=1)/np.sqrt(y.size)
        results[str(m)] = dict(A=list(map(str,a)), max_dot_error=err, n=y.size,
                               prediction=pred, mc=var, se=se, z=(var-pred)/se)
    return results


def radius(d, p):
    x,y,z = p
    if d in ("cube","cavity"):
        r = 1-np.maximum(np.maximum(abs(x),abs(y)),abs(z))
        return r if d=="cube" else np.minimum(r,norm(p-CENTER)-.29)
    if d == "bumpy":
        return (.82+.04*np.sin(4*x)*np.sin(4*y)*np.cos(4*z)-norm(p))/1.16
    if d == "peanut":
        t = y*y+z*z
        a,b = np.sqrt((x-.375)**2+t), np.sqrt((x+.375)**2+t)
        return .58-np.minimum(a,b)+np.maximum(.16-abs(a-b),0)**2/.64
    raise ValueError(d)


# A field returns its value or its analytic gradient on columns of points.
def source(s, k=0., power=0):
    c = np.asarray(s)[:,None]
    def evaluate(p, grad=False):
        a = p-c
        r = norm(a)
        f = np.exp(-k*r)/r if k else 1/r
        b = (1+k*r)/r**2
        if power == 0:
            return -a*(b*f) if grad else f
        z = a[2]
        h = (3+3*k*r+(k*r)**2)/r**4
        if power == 1:
            if not grad:
                return -z*b*f
            g = a*(z*h*f)
            g[2] -= b*f
            return g
        if not grad:
            return (z*z*h-b)*f
        j = (15+15*k*r+6*(k*r)**2+(k*r)**3)/r**6
        g = a*((h-z*z*j)*f)
        g[2] += 2*z*h*f
        return g
    evaluate.terms = np.array([[power,1,*s,k]],dtype=float)
    return evaluate


def mix(*terms):
    def evaluate(p,grad=False):
        return sum(w*f(p,grad) for w,f in terms)
    evaluate.terms = np.vstack([f.terms*[1,w,1,1,1,1] for w,f in terms])
    return evaluate


def solid(l):
    def evaluate(p, grad=False):
        t = p[0]+1j*p[1]
        if not grad:
            return (t**l).real
        a = l*t**(l-1)
        return np.array([a.real, -a.imag, np.zeros_like(a.real)])
    evaluate.terms = np.array([[3,1,l,0,0,0]],dtype=float)
    return evaluate


def plane(k, direction, sign=0):
    v = np.array(direction,dtype=float)[:,None]
    v *= k/norm(v)
    def evaluate(p, grad=False):
        t = dot(v,p)
        if not sign:
            return v*np.exp(t) if grad else np.exp(t)
        a,b = (np.cosh,np.sinh) if sign==1 else (np.sinh,np.cosh)
        return v*b(t) if grad else a(t)
    evaluate.terms = np.array([[{0:4,1:5,-1:6}[sign],1,*v[:,0],k]],dtype=float)
    return evaluate


def front(top, offset, k=0.):
    def evaluate(p, grad=False):
        x,y,z = p
        a,b = (x+y)*np.sqrt(.5)-offset, top-z
        f = .5+np.arctan2(a,b)/np.pi
        scale = np.exp(k*(x-y)*np.sqrt(.5)) if k else 1.
        if not grad:
            return f*scale
        c = 1/(np.pi*(a*a+b*b))
        g,h = b*c*np.sqrt(.5), k*f*np.sqrt(.5)
        return scale*np.array([g+h,g-h,a*c])
    evaluate.terms = np.array([[7,1,top,offset,0,k]],dtype=float)
    return evaluate


# Name, domain, query, kappa, exact solution, scalar value/gradient ALU proxies.
def cases():
    a,b,c,d = DOM
    s,t,w = (0,0,1.25), (-1.24,.15,.18), (.22,1.15,-.12)
    p,q,r = (.17,-.23,.24), (.086,.095,.12), (.025,.31,.04)
    return [
        ("L01 point",a,p,0,source(s),12,20),
        ("L02 distant",b,q,0,source((.4,.2,2.2)),12,20),
        ("L03 close",c,(.12,.02,.67),0,source((0,0,.89)),12,20),
        ("L04 dipole",d,r,0,source(t,0,1),19,32),
        ("L05 quadrupole",b,(.22,-.15,.27),0,source(s,0,2),29,49),
        ("L06 solid3",c,p,0,solid(3),10,9),
        ("L07 solid4",d,(-.43,.13,-.12),0,solid(4),16,15),
        ("L08 solid5",a,(-.22,.35,.16),0,solid(5),22,21),
        ("L09 solid6",b,(.19,.35,.13),0,solid(6),28,27),
        ("L10 solid7",c,(.44,-.1,.19),0,solid(7),34,33),
        ("L11 trio",d,(-.03,.2,.15),0,mix((1,source(s)),(-.8,source(t)),(.5,source(w))),41,72),
        ("L12 poles",b,(.32,.22,-.14),0,mix((1,source(t)),(-1,source(w))),25,43),
        ("L13 sharp",a,(.17,-.08,.56),0,front(1.025,.085),17,29),
        ("L14 sharp",c,(.075,-.03,.74),0,front(.862,.04),17,29),
        ("L15 sharp",d,(.39,-.03,.52),0,front(.582,.24),17,29),
        ("L16 jump",a,(.061,-.05,.986),0,front(1.,0.),17,29),
        ("S01 yukawa",b,q,.5,source(s,.5),21,31),
        ("S02 yukawa",a,p,1.5,source(t,1.5),21,31),
        ("S03 close",d,(.86,.08,.09),3,source((1.,0,0),3),21,31),
        ("S04 yukawa",c,p,4,source(w,4),21,31),
        ("S05 plane",a,(-.36,.12,.41),.5,plane(.5,(1,2,-1)),13,16),
        ("S06 plane",b,(.23,-.11,.06),2,plane(2,(1,-2,3)),13,16),
        ("S07 plane",d,r,4,plane(4,(2,1,0)),13,16),
        ("S08 cosh",c,(-.25,.28,.14),3,plane(3,(1,0,1),1),15,18),
        ("S09 sinh",a,(.12,.91,-.21),4,plane(4,(0,1,0),-1),15,18),
        ("S10 cosh",d,(-.48,.1,.18),1,plane(1,(0,1,2),1),15,18),
        ("S11 dipoles",b,(.19,.22,.21),2.5,mix((1,source(s,2.5,1)),(-.7,source(t,2.5,1))),55,91),
        ("S12 poles",c,(-.21,.16,.24),1,mix((1,source(s,1)),(-1,source(w,1))),43,65),
        ("S13 sharp",d,(-.39,.01,.53),1.5,front(.581,-.25,1.5),28,46),
        ("S14 sharp",b,(.2,-.08,.91),2,front(1.002,.09,2),28,46),
        ("S15 sharp",c,(.14,.11,.78),3.5,front(.861,.18,3.5),28,46),
        ("S16 jump",a,(-.037,.044,.981),.75,front(1.,0.,.75),28,46)
    ]+[(f"A{i+1:02} matched",domain,p,0,source(s),12,20) for i,domain in enumerate(DOM)]


def cut(d, x, delta):
    lo,hi = np.zeros(x.shape[1]),np.ones(x.shape[1])
    for _ in range(43):
        mid = (lo+hi)*.5
        inside = radius(d,x+mid*delta)>0
        lo,hi = np.where(inside,mid,lo), np.where(inside,hi,mid)
    return (lo+hi)*.5


def clock():
    return perf_counter(),process_time()


def elapsed(start):
    return perf_counter()-start[0],process_time()-start[1]


def build(d, k, f):
    start = clock()
    inside = radius(d,GRID)>1e-12
    ii = np.flatnonzero(inside)
    x = GRID[:,ii]
    # The exterior extension uses only clamped Dirichlet data, never interior truth.
    g = np.zeros(4913)
    ext = GRID[:,~inside].copy()
    cuts = 0
    if d=="cavity":
        h = norm(ext-CENTER)<.29
        ext[:,h] = CENTER+(ext[:,h]-CENTER)*(.29/norm(ext[:,h]-CENTER))
    elif d in ("bumpy","peanut"):
        origin = np.zeros_like(ext)
        if d=="peanut":
            origin[0] = np.where(ext[0]<0,-.375,.375)
        ext = origin+(ext-origin)*cut(d,origin,ext-origin)
        cuts += ext.shape[1]
    g[~inside] = f(ext)
    n = len(ii)
    row = np.arange(n)
    idx = np.full(g.size,-1)
    idx[ii] = row
    diag,rhs = np.full(n,float(k*k)),np.zeros(n)
    data,rows,cols = [diag],[row],[row]
    for axis,stride in enumerate((289,17,1)):
        neighbors = []
        for sign in (-1,1):
            jj = ii+sign*stride
            delta = GRID[:,jj]-x
            hit = ~inside[jj]
            dist = np.full(n,H)
            if d=="cavity":
                # A chord can cross the cavity with both endpoints in the domain.
                rel = x-CENTER
                u = -sign*rel[axis]
                disc = .29**2-dot(rel,rel)+u*u
                root = u-np.sqrt(np.maximum(disc,0))
                cross = (disc>=0)&(root>0)&(root<=H)
                dist[cross] = root[cross]
                hit |= cross
            elif d!="cube" and hit.any():
                dist[hit] *= cut(d,x[:,hit],delta[:,hit])
                cuts += int(hit.sum())
            neighbors.append((jj,dist,hit,delta))
        span = neighbors[0][1]+neighbors[1][1]
        for jj,dist,hit,delta in neighbors:
            weight = 2/(dist*span)
            diag += weight
            rhs[hit] += weight[hit]*f(x[:,hit]+delta[:,hit]*(dist[hit]/H))
            rows.append(row[~hit])
            cols.append(idx[jj[~hit]])
            data.append(-weight[~hit])
    mat = coo_matrix((np.concatenate(data),(np.concatenate(rows),np.concatenate(cols))),shape=(n,n)).tocsc()
    t = clock()
    lu = splu(mat)
    g[ii] = lu.solve(rhs)
    end = clock()
    # Symbolic outer products give a reproducible sparse elimination work estimate.
    nl,nu = np.diff(lu.L.indptr)-1,np.bincount(lu.U.indices,minlength=n)-1
    meta = dict(seconds=end[0]-start[0],cpu_s=end[1]-start[1],
                solve_s=end[0]-t[0],solve_cpu_s=end[1]-t[1],unknowns=n,nnz=mat.nnz,
                lu_ops=int(2*np.dot(nl.astype(np.int64),nu)+3*nl.sum()+2*nu.sum()+n),
                bisections=cuts, residual=float(np.max(abs(mat@g[ii]-rhs))))
    return g.reshape((17,)*3),meta


def probes(g):
    # Degree 1 and traceless degree 2 regular solid harmonics at FD nodes.
    t = clock()
    coeff = np.empty((8,17,17,17))
    coeff[:3] = np.gradient(g,H,edge_order=2)
    linear = coeff[:3]
    dt = elapsed(t)
    t = clock()
    h = [np.diff(g,n=2,axis=i).take(np.clip(np.arange(17)-1,0,14),axis=i)/H**2 for i in range(3)]
    trace = sum(h)/3
    quad = [h[0]-trace,h[1]-trace]+[np.gradient(linear[i],H,axis=j,edge_order=2)
                                      for i,j in [(0,1),(0,2),(1,2)]]
    coeff[3:] = quad
    return coeff,dt,elapsed(t)


def interp(g, coord):
    return map_coordinates(g,coord,order=1,mode="nearest",prefilter=False)


KERNEL = r"""
#include <math.h>
#include <stdint.h>
#include <stddef.h>

typedef struct { double x,y,z; } Vec;
static inline Vec add(Vec a, Vec b) { return (Vec){a.x+b.x,a.y+b.y,a.z+b.z}; }
static inline Vec mul(Vec a, double s) { return (Vec){a.x*s,a.y*s,a.z*s}; }
static inline double dot(Vec a, Vec b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
static const double pi=3.14159265358979323846, is2=0.70710678118654752440;

enum { CUBE, CAVITY, BUMPY, PEANUT };
static inline double radius(int domain, Vec p) {
    double x=p.x,y=p.y,z=p.z;
    switch (domain) {
    case CUBE: return 1-fmax(fabs(x),fmax(fabs(y),fabs(z)));
    case CAVITY: {
        Vec v={x+.23,y-.08,z-.11};
        return fmin(radius(CUBE,p),sqrt(dot(v,v))-.29);
    }
    case BUMPY: return (.82+.04*sin(4*x)*sin(4*y)*cos(4*z)-sqrt(dot(p,p)))/1.16;
    case PEANUT: {
        double t=y*y+z*z, a=sqrt((x-.375)*(x-.375)+t), b=sqrt((x+.375)*(x+.375)+t);
        double h=fmax(.16-fabs(a-b),0);
        return .58-fmin(a,b)+h*h/.64;
    }
    default: return NAN;
    }
}

// Rows from the Python field constructors: kind, weight, three parameters, k.
enum { MONO, DIPOLE, QUAD, SOLID, EXP, COSH, SINH, FRONT };
static inline double term(const double *t, Vec p, Vec *grad) {
    int kind=(int)t[0];
    Vec v={t[2],t[3],t[4]};
    double k=t[5];
    switch (kind) {
    case MONO: case DIPOLE: case QUAD: {
        Vec a=add(p,mul(v,-1));
        double r=sqrt(dot(a,a)), s=k*r, r2=r*r, f=(k?exp(-s):1)/r;
        double z=a.z, b=(1+s)/r2;
        if (kind==MONO) {
            if (grad) *grad=mul(a,-b*f);
            return f;
        }
        double h=(3+3*s+s*s)/(r2*r2);
        if (kind==DIPOLE) {
            if (grad) { *grad=mul(a,z*h*f); grad->z-=b*f; }
            return -z*b*f;
        }
        if (grad) {
            double j=(15+15*s+6*s*s+s*s*s)/(r2*r2*r2);
            *grad=mul(a,(h-z*z*j)*f);
            grad->z+=2*z*h*f;
        }
        return (z*z*h-b)*f;
    }
    case SOLID: {
        int l=(int)v.x;
        double re=1, im=0;
        for (int i=1;i<l;i++) {
            double next=re*p.x-im*p.y;
            im=re*p.y+im*p.x;
            re=next;
        }
        if (grad) *grad=(Vec){l*re,-l*im,0};
        return re*p.x-im*p.y;
    }
    case EXP: {
        double f=exp(dot(v,p));
        if (grad) *grad=mul(v,f);
        return f;
    }
    case COSH:
        if (grad) *grad=mul(v,sinh(dot(v,p)));
        return cosh(dot(v,p));
    case SINH:
        if (grad) *grad=mul(v,cosh(dot(v,p)));
        return sinh(dot(v,p));
    case FRONT: {
        double a=(p.x+p.y)*is2-v.y, b=v.x-p.z;
        double f=.5+atan2(a,b)/pi, scale=k?exp(k*(p.x-p.y)*is2):1;
        if (grad) {
            double c=1/(pi*(a*a+b*b)), g=b*c*is2, h=k*f*is2;
            *grad=mul((Vec){g+h,g-h,a*c},scale);
        }
        return f*scale;
    }
    default: return NAN;
    }
}

typedef struct { const double *terms; int n; } Field;
static inline double field(Field f, Vec p, Vec *grad) {
    double value=0;
    Vec sum={0};
    for (int i=0;i<f.n;i++) {
        const double *t=f.terms+6*i;
        Vec g={0};
        value+=t[1]*term(t,p,grad?&g:NULL);
        if (grad) sum=add(sum,mul(g,t[1]));
    }
    if (grad) *grad=sum;
    return value;
}

// Clamp to the final cell with fraction one on its upper face.
typedef struct { int i; double x,y,z; } Cell;
static inline Cell cell(Vec p) {
    double x=fmin(16,fmax(0,(p.x+1)*8)), y=fmin(16,fmax(0,(p.y+1)*8));
    double z=fmin(16,fmax(0,(p.z+1)*8));
    int i=x>=16?15:(int)x, j=y>=16?15:(int)y, k=z>=16?15:(int)z;
    return (Cell){289*i+17*j+k,x-i,y-j,z-k};
}
static inline double lerp(double a, double b, double t) { return (1-t)*a+t*b; }
#define INTERPOLATOR(name, type) \
static inline double name(const type *grid, Cell c) { \
    const type *a=grid+c.i, *b=a+289; \
    return lerp(lerp(lerp(a[0],a[1],c.z),lerp(a[17],a[18],c.z),c.y), \
                lerp(lerp(b[0],b[1],c.z),lerp(b[17],b[18],c.z),c.y),c.x); \
}
INTERPOLATOR(tri64, double)
INTERPOLATOR(tri16, _Float16)

void verify(int n, int domain, const double *terms, int count, const Vec *points,
            const double *grid, const _Float16 *half, double *out) {
    for (int i=0;i<n;i++,out+=7) {
        Vec p=points[i], g;
        out[0]=radius(domain,p);
        out[1]=field((Field){terms,count},p,&g);
        out[2]=g.x; out[3]=g.y; out[4]=g.z;
        out[5]=tri64(grid,cell(p)); out[6]=tri16(half,cell(p));
    }
}

typedef struct { uint64_t s[4]; double spare; int ready; } RNG;
static inline uint64_t rotl(uint64_t x, int k) { return (x<<k)|(x>>(64-k)); }
static inline double uniform(RNG *rng) {
    uint64_t *s=rng->s, result=rotl(s[1]*5,7)*9, t=s[1]<<17;
    s[2]^=s[0]; s[3]^=s[1]; s[1]^=s[2]; s[0]^=s[3];
    s[2]^=t; s[3]=rotl(s[3],45);
    return ((result>>12)+.5)*0x1p-52;
}
static inline void box(RNG *rng, double *a, double *b) {
    double r=sqrt(-2*log(uniform(rng))), t=2*pi*uniform(rng);
    *a=r*cos(t); *b=r*sin(t);
}
static inline Vec direction(RNG *rng) {
    Vec v;
    box(rng,&v.x,&v.y);
    if (rng->ready) v.z=rng->spare;
    else box(rng,&v.z,&rng->spare);
    rng->ready=!rng->ready;
    return mul(v,1/sqrt(dot(v,v)));
}
static inline void haar(RNG *rng, Vec *col) {
    double w,x,y,z;
    box(rng,&w,&x); box(rng,&y,&z);
    double s=2/(w*w+x*x+y*y+z*z);
    col[0]=(Vec){1-s*(y*y+z*z),s*(x*y+w*z),s*(x*z-w*y)};
    col[1]=(Vec){s*(x*y-w*z),1-s*(x*x+z*z),s*(y*z+w*x)};
    col[2]=(Vec){s*(x*z+w*y),s*(y*z-w*x),1-s*(x*x+y*y)};
}

enum { VANILLA, ORACLE, FD, PROBE, RQ, D2, D6, D12, H2, H6, H12 };
static inline double probe(const double *grid, Cell c, Vec d, int quadratic) {
    double v[8];
    for (int j=0;j<(quadratic?8:3);j++) v[j]=tri64(grid+4913*j,c);
    double cv=d.x*v[0]+d.y*v[1]+d.z*v[2];
    if (!quadratic) return cv;
    return cv+.5*(v[3]*(d.x*d.x-d.z*d.z)+v[4]*(d.y*d.y-d.z*d.z))
             +v[5]*d.x*d.y+v[6]*d.x*d.z+v[7]*d.y*d.z;
}
static inline double orbit(RNG *rng, Vec *x, double r, int m, const Vec *ico,
                           const void *grid, int half, Field f, double *exact) {
    Vec col[3], next={0};
    haar(rng,col);
    double first=0,sum=0,u0=0,usum=0;
    for (int i=0;i<m/2;i++) {
        Vec v=m==12?add(add(mul(col[0],ico[i].x),mul(col[1],ico[i].y)),mul(col[2],ico[i].z)):col[i];
        Vec d=mul(v,r), a=add(*x,d), b=add(*x,mul(d,-1));
        double va=half?tri16(grid,cell(a)):tri64(grid,cell(a));
        double vb=half?tri16(grid,cell(b)):tri64(grid,cell(b));
        sum+=va+vb;
        if (!i) { next=a; first=va; }
        if (exact) {
            double u=field(f,a,NULL);
            usum+=u+field(f,b,NULL);
            if (!i) u0=u;
        }
    }
    if (exact) *exact=u0-usum/m;
    *x=next;
    return first-sum/m;
}

int walk(int method, int domain, const Vec *start, double k, const double *terms, int count,
         const void *grid, const Vec *ico, const uint64_t *state, int n, double eps, int limit,
         double *out, double *ideal, uint64_t *stats) {
    RNG rng={{state[0],state[1],state[2],state[3]},0,0};
    Field f={terms,count};
    const int sizes[]={0,0,0,0,0,2,6,12,2,6,12};
    int m=sizes[method], paired=method==RQ;
    Vec first={0};
    for (int i=0;i<n;i++) {
        Vec x=*start;
        double weight=1, result=0, replay=0;
        int depth=0;
        for (;;) {
            double r=radius(domain,x);
            if (!(r>=-1e-11)) return 1;
            if (limit<0?r<=eps:depth==limit) break;
            if (depth>=4096) return 2;
            if (k) { double t=k*r; weight*=t/sinh(t); }
            if (m) {
                double exact=0;
                result-=weight*orbit(&rng,&x,r,m,ico,grid,method>=H2,f,ideal?&exact:NULL);
                if (ideal) replay-=weight*exact;
            } else {
                Vec u;
                if (paired && !depth) {
                    if (!(i&1)) first=direction(&rng);
                    u=(i&1)?mul(first,-1):first;
                } else u=direction(&rng);
                Vec d=mul(u,r);
                if (method==ORACLE) {
                    Vec g;
                    field(f,x,&g);
                    result-=weight*dot(g,d);
                } else if (method==FD || method==PROBE) {
                    result-=weight*probe(grid,cell(x),d,method==PROBE);
                }
                x=add(x,d);
            }
            depth++;
        }
        stats[0]+=depth;
        if ((uint64_t)depth>stats[1]) stats[1]=depth;
        double end=weight*field(f,x,NULL);
        out[i]=result+end;
        if (ideal) ideal[i]=replay+end;
    }
    return 0;
}
"""


def compile_kernel():
    with tempfile.TemporaryDirectory(prefix="cook02-") as tmp:
        so = Path(tmp)/"walk.so"
        subprocess.run(["clang","-O3","-shared","-fPIC","-std=c99","-ffp-contract=off",
                        "-x","c","-","-lm","-o",str(so)],input=KERNEL,text=True,check=True)
        lib = ctypes.CDLL(str(so))
    i,p,d = ctypes.c_int,ctypes.c_void_p,ctypes.c_double
    lib.verify.argtypes = [i,i,p,i,p,p,p,p]
    lib.verify.restype = None
    lib.walk.argtypes = [i,i,p,d,p,i,p,p,p,i,d,i,p,p,p]
    lib.walk.restype = i
    return lib


def walk(lib,method,d,p,k,f,grid,seed,n=N,limit=-1,diagnose=False):
    state = np.random.SeedSequence(seed).generate_state(4,dtype=np.uint64)
    pos = np.ascontiguousarray(p,dtype=np.float64)
    grid_type = np.float16 if method.endswith("h") else np.float64
    assert grid.dtype==grid_type and grid.flags.c_contiguous
    assert grid.size==4913*{"fd":3,"probe":8}.get(method,1)
    out = np.empty(n)
    stats = np.zeros(2,dtype=np.uint64)
    ideal = np.empty(n) if diagnose else None
    rc = lib.walk(METHODS.index(method),DOM.index(d),pos.ctypes.data,k,
                  f.terms.ctypes.data,len(f.terms),grid.ctypes.data,ICO.ctypes.data,
                  state.ctypes.data,n,EPS,limit,out.ctypes.data,
                  ideal.ctypes.data if diagnose else None,stats.ctypes.data)
    if rc:
        raise ArithmeticError((method,d,{1:"walk left domain",2:"depth exceeded"}[rc]))
    if method=="rq":
        out = (out[::2]+out[1::2])*.5
    return out,int(stats[0]),int(stats[1]),ideal


def crosscheck(lib):
    rng = np.random.default_rng([SEED,300])
    grid = rng.standard_normal((17,)*3)
    half = grid.astype(np.float16)
    def evaluate(d,f,x):
        points = np.ascontiguousarray(x.T)
        out = np.empty((len(points),7))
        lib.verify(len(points),DOM.index(d),f.terms.ctypes.data,len(f.terms),points.ctypes.data,
                   grid.ctypes.data,half.ctypes.data,out.ctypes.data)
        return out.T
    def check(a,b,tol):
        error = float(np.max(np.abs(a-b)))
        if not error<tol:
            raise ArithmeticError(("crosscheck",error,tol))
        return error
    f = source((0,0,1.25))
    x = rng.uniform(-1.2,1.2,(3,1000))
    sdf = {d:check(evaluate(d,f,x)[0],radius(d,x),1e-13) for d in DOM}
    inside = rng.uniform(-1,1,(3,1000))
    faces = rng.uniform(-1,1,(3,1000))
    j = np.arange(1000)
    faces[j%3,j] = np.where(j%2,1.,-1.)
    x = np.hstack((inside,faces,x,GRID))
    y = evaluate("cube",f,x)
    interpolation = {name:check(y[row],interp(g,(x+1)*8),1e-13)
                     for name,row,g in [("double",5,grid),("half",6,half.astype(float))]}
    fields = {}
    for name,d,p,k,f,*_ in cases():
        points = rng.uniform(-1,1,(3,10000))
        x = np.column_stack((points[:,radius(d,points)>EPS][:,:1000],p))
        assert x.shape==(3,1001)
        y = evaluate(d,f,x)
        fields[name] = dict(value=check(y[1],f(x),1e-12),gradient=check(y[2:5],f(x,True),1e-12))
    return dict(gate="PASS",sdf=sdf,sdf_samples=1000,fields=fields,field_samples=1001,
                interpolation=interpolation,interpolation_samples=2000+1000+GRID.shape[1])


def python_pilot(method,f,g,seed):
    # Preserve the original NumPy streams as a reference independent of C.
    n = 8192
    rng = np.random.default_rng(seed)
    x,y = np.zeros((3,n)),np.zeros(n)
    for _ in range(8):
        r = radius("cube",x)
        if method in ROT:
            m = int(method[:-1])
            mat = haar(rng,n)
            delta = (np.einsum("ijn,mj->imn",mat,ICO) if m==12 else mat[:,:m//2])*r
            points = np.concatenate((x[:,None,:]+delta,x[:,None,:]-delta),axis=1)
            vals = interp(g,(points+1)*8)
            y -= vals[0]-vals.mean(axis=0)
            x = points[:,0]
        else:
            u = rng.standard_normal((3,n))
            u /= norm(u)
            if method=="oracle":
                y -= dot(f(x,True),r*u)
            x += r*u
    return y+f(x)


def pilot(lib):
    result = []
    target = [[.322446,.060558,.046839,.001985,.000290],[.099281,.017769,.013333,.001542,.000809]]
    def variance_se(y):
        return ((y-y.mean())**2).std(ddof=1)/math.sqrt(y.size)
    for i,f in enumerate([source((0,0,1.25)),front(1.025,.085)]):
        g,meta = build("cube",0,f)
        rows = {}
        for j,method in enumerate(("vanilla","oracle","2d","6d","12d")):
            seed = [SEED,200+i,j]
            ref = python_pilot(method,f,g,seed)
            y,steps,depth,_ = walk(lib,method,"cube",(0,0,0),0,f,g,seed,8192,8)
            assert steps==8192*8 and depth==8
            z = (y.var(ddof=1)-ref.var(ddof=1))/math.hypot(variance_se(y),variance_se(ref))
            rows[method] = dict(variance=y.var(ddof=1),original=target[i][j],variance_se=variance_se(y),
                                python=ref.var(ddof=1),python_se=variance_se(ref),z=z)
        for key in ("variance","python"):
            assert np.all(np.diff([r[key] for r in rows.values()])<0), rows
        assert all(abs(r["z"])<4 for r in rows.values()), rows
        result.append(rows)
    return result


SDF_COST = dict(cube=6,cavity=19,bumpy=39,peanut=27)


def cost(method,nsteps,d,k,vc,gc,meta):
    # ALU-equivalent work, not device timing. Keep texture cost separable.
    m = int(method[:-1]) if method in ROT else 0
    taps = m or {"fd":3,"probe":8}.get(method,0)
    normals = 4*nsteps if m else 3*(nsteps-(N//2 if method=="rq" else 0))
    sdf = N+nsteps
    control = (49+13*m if m else {"oracle":gc+7,"fd":7,"probe":27}.get(method,0))
    alu = sdf*SDF_COST[d]+nsteps*(15+control+12*(k!=0))+N*(vc+2)+8*normals
    build_ops = 0
    if taps:
        build_ops = (meta["lu_ops"]+4913*SDF_COST[d]+meta["unknowns"]*60+
                     (4913-meta["unknowns"]+6*meta["unknowns"]-meta["nnz"]+meta["unknowns"])*vc+
                     meta["bisections"]*43*(SDF_COST[d]+10)+
                     4913*({"fd":6,"probe":29}.get(method,int(method.endswith("h")))))
    return dict(sdf=sdf, normals=normals, trilinear=taps*nsteps, alu=alu, build=build_ops)


def measure(lib, i, case):
    name,d,p,k,f,vc,gc = case
    point = np.asarray(p)[:,None]
    assert radius(d,point)[0]>EPS
    truth = float(f(point)[0])
    # Check all oracle implementations independently of the MC estimates.
    eye = np.eye(3)
    step = 1e-6
    grad = (f(point+eye*step)-f(point-eye*step))/(2*step)
    ge = float(norm(grad-f(point,True)[:,0])/(1+norm(grad)))
    assert ge<1e-7, (name,ge)
    g,meta = build(d,k,f)
    assert meta["residual"]<1e-7
    t = clock()
    half = g.astype(np.float16)
    quant = elapsed(t)
    assert half.nbytes==9826 and np.isfinite(half).all()
    coeff,linear,quad = probes(g)
    direct = {}
    for tag,cache in [("d",g),("h",half)]:
        t = clock()
        val = float(interp(cache.astype(float,copy=False),(point+1)*8)[0])
        wall,cpu = elapsed(t)
        direct[tag] = dict(value=val,bias=val-truth,mse=(val-truth)**2,lookup_s=wall,lookup_cpu_s=cpu)
    meta.update(quant_s=quant[0],quant_cpu_s=quant[1],gradient_s=linear[0],gradient_cpu_s=linear[1],
                quad_s=quad[0],quad_cpu_s=quad[1],bytes=half.nbytes,
                max_roundoff=float(abs(half-g).max()),direct=direct)
    rows,stress,references = {},{},{}
    order = np.random.default_rng([SEED,i,90]).permutation(len(METHODS))
    for j in order.tolist():
        method = METHODS[j]
        grid = {"fd":coeff[:3],"probe":coeff}.get(method,half if method.endswith("h") else g)
        build_times = np.zeros(2)
        if method in ROT or method in ("fd","probe"):
            build_times += (meta["seconds"],meta["cpu_s"])
        if method in ("fd","probe"):
            build_times += linear
        if method=="probe":
            build_times += quad
        if method.endswith("h"):
            build_times += quant
        seed = [SEED,i,j]
        t = clock()
        y,s,depth,_ = walk(lib,method,d,p,k,f,grid,seed)
        wall,cpu = elapsed(t)
        assert np.isfinite(y).all() and y.size==(N//2 if method=="rq" else N)
        if "jump" in name and method in ROT:
            references[method] = y
        var = y.var(ddof=1)
        se = np.sqrt(var/y.size)
        z = (y.mean()-truth)/se
        rows[method] = dict(seed=seed,units=y.size,mean=y.mean(),var=var,se=se,z=z,
                            p=erfc(abs(z)/np.sqrt(2)),path_var=var*N/y.size,
                            variance_rel_se=((y-y.mean())**2).std(ddof=1)/np.sqrt(y.size)/var,
                            steps=s,depth=depth,walk_s=wall,cpu_s=cpu,us_path=1e6*wall/N,
                            build_s=build_times[0],build_cpu_s=build_times[1],ops=cost(method,s,d,k,vc,gc,meta))
    for m,reference in references.items():
        t = clock()
        y,steps,depth,ideal = walk(lib,m,d,p,k,f,half if m.endswith("h") else g,rows[m]["seed"],diagnose=True)
        wall,cpu = elapsed(t)
        assert np.array_equal(y,reference) and steps==rows[m]["steps"] and depth==rows[m]["depth"]
        diff = y-ideal
        vi,ve,vt = ideal.var(ddof=1),diff.var(ddof=1),y.var(ddof=1)
        cov2 = 2*np.cov(ideal,diff)[0,1]
        assert np.isclose(vi+ve+cov2,vt,rtol=1e-11,atol=1e-15)
        stress[m] = dict(ideal=vi,error=ve,twice_cov=cov2,total=vt,ratio=ve/vi,
                         gate=verdict(ve<=vi),identical=True,wall_s=wall,cpu_s=cpu)
    return dict(name=name,domain=d,x=p,k=k,truth=truth,gradient_error=ge,build=meta,
                sharp=any(t in name for t in ("jump","sharp")),methods=rows,stress=stress)


def gm(seq):
    return float(np.exp(np.mean(np.log(list(seq)))))


def verdict(ok):
    return "PASS" if ok else "KILLED"


def summarize(data):
    cases_ = data["cases"]
    assert len(cases_)==36
    main = cases_[:32]
    groups = {"all":main,"Laplace":main[:16],"screened":main[16:],
              "sharp":[c for c in main if c["sharp"]],"jump":[c for c in main if c["stress"]],
              "irregular":[c for c in main if c["domain"]!="cube"]}
    groups.update({d:[c for c in main if c["domain"]==d] for d in DOM})
    assert len(groups["jump"])==2 and all(set(c["stress"])==set(ROT) for c in groups["jump"])
    assert [c["name"] for c in cases_]==[c[0] for c in cases()]
    groups["matched"] = cases_[32:]
    for c in cases_:
        assert set(c["methods"])==set(METHODS)
        rows = c["methods"]
        for m,r in rows.items():
            ops = r["ops"]
            r["variance_gain"] = rows["oracle"]["path_var"]/r["path_var"]
            r["mse_time"] = {}
            for q in QS:
                costs = {"wall":r["walk_s"]+r["build_s"]/q,
                         "cpu":r["cpu_s"]+r["build_cpu_s"]/q}
                for price in (1,8,32):
                    costs[f"ops{price}"] = ops["alu"]+price*ops["trilinear"]+ops["build"]/q
                r["mse_time"][str(q)] = {key:r["var"]/r["units"]*v for key,v in costs.items()}
        for m in ROT:
            row = rows[m]
            row["gain"] = {q:{key:{b:rows[b]["mse_time"][q][key]/v for b in BASE}
                              for key,v in costs.items()} for q,costs in row["mse_time"].items()}
    summary = {}
    for key,group in groups.items():
        stats = {}
        for m in METHODS:
            rows = [c["methods"][m] for c in group]
            z = np.array([r["z"] for r in rows])
            peak = max(abs(z))
            vr = gm(r["variance_gain"] for r in rows)
            stats[m] = dict(n=len(z),z=z.tolist(),p=[r["p"] for r in rows],mean_z=z.mean(),
                            sd_z=z.std(ddof=1),peak_z=peak, bias=verdict(peak<4),
                            vr=vr,variance=verdict(vr>10))
            if m not in ROT:
                continue
            stats[m]["efficiency"] = {}
            for q in map(str,QS):
                stats[m]["efficiency"][q] = {}
                for model in rows[0]["gain"][q]:
                    gain = [r["gain"][q][model] for r in rows]
                    fixed = {b:gm(g[b] for g in gain) for b in BASE}
                    best = gm(min(g.values()) for g in gain)
                    idx = min(range(len(group)),key=lambda i:min(gain[i].values()))
                    worst = min(gain[idx].values())
                    stats[m]["efficiency"][q][model] = dict(vs=fixed,best=best,worst=worst,
                        worst_field=group[idx]["name"],worst_baseline=min(gain[idx],key=gain[idx].get),
                        hits=sum(1 for g in gain if min(g.values())>=3),fixed_gate=verdict(min(fixed.values())>=3),
                        best_gate=verdict(best>=3),every_gate=verdict(worst>=3))
        summary[key] = stats
    data["summary"] = summary
    data["gates"] = {}
    for m in ROT:
        row = summary["all"][m]
        gates = {"bias":row["bias"],"variance":row["variance"]}
        for q,models in row["efficiency"].items():
            for model,v in models.items():
                gates[model+"_Q"+q] = v["every_gate"]
        gates["jump"] = verdict(all(c["stress"][m]["gate"]=="PASS" for c in groups["jump"]))
        # Also report the original wall and ops8 gates separately from CPU and sensitivity checks.
        required = ["bias","variance","jump"]+[f"{model}_Q{q}" for model in ("wall","cpu","ops8") for q in QS]
        gates["verdict"] = verdict(all(gates[g]=="PASS" for g in required))
        data["gates"][m] = gates
        print(m,gates["verdict"],"max |z|",row["peak_z"],"VR",row["vr"],
              "Q1024 CPU",row["efficiency"]["1024"]["cpu"],flush=True)
    data["verdict"] = verdict(any(g["verdict"]=="PASS" for g in data["gates"].values()))


def report(data):
    path = HERE.parent/"notes"/"COOK_02_ROTATIONAL_CV.md"
    summary = data["summary"]
    cases_ = data["cases"]
    main = cases_[:32]
    lines = ["# Cook 02 · One Walk, Twelve Predictions",""]
    add = lines.append
    def paragraph(s):
        lines.extend([s,""])
    def table(headers,rows):
        add("| "+" | ".join(headers)+" |")
        add("|"+"---|"*len(headers))
        for row in rows:
            add("| "+" | ".join(map(str,row))+" |")
        add("")
    def fmt(x):
        return f"{x:.6g}"
    def med(xs):
        return fmt(np.median(list(xs)))
    def eff(m,q,model,group="all"):
        return summary[group][m]["efficiency"][str(q)][model]
    paragraph(f'**{data["verdict"]}** · 36 cases × 11 methods × 65,536 paths = {36*11*N:,} paths, '
              f'plus {12*N:,} paired diagnostic paths. The primary gates use the 32 analytic fields. '
              'Four matched runs isolate geometry. The shell tolerance is 10⁻⁵.')
    for m in ("6h","12h"):
        r = summary["all"][m]
        cpu,wall = eff(m,1024,"cpu"),eff(m,1024,"wall")
        paragraph(f'**{m} · {data["gates"][m]["verdict"]}**. Geometric mean variance gain over the exact gradient '
                  f'was {fmt(r["vr"])}×. At Q=1,024 the gain over the best baseline on each field averaged '
                  f'{fmt(cpu["best"])}× by CPU and {fmt(wall["best"])}× by wall time. '
                  f'{cpu["hits"]}/32 fields cleared 3× by CPU and {wall["hits"]}/32 by wall time. '
                  f'The two jump error/ideal variance ratios were '
                  + " and ".join(fmt(c["stress"][m]["ratio"]) for c in main if c["stress"])+".")
    twelve = eff("12h",1024,"cpu")
    paragraph(f'At Q=1,024, 12h achieved {fmt(twelve["vs"]["rq"])}× against paired RQ and '
              f'{fmt(twelve["vs"]["oracle"])}× against the exact gradient by CPU time, but only '
              f'{fmt(twelve["vs"]["probe"])}× against the harmonic probe. The lowest CPU gain was '
              f'{fmt(twelve["worst"])}× on {twelve["worst_field"]} against {twelve["worst_baseline"]}. '
              f'On the two jumps, double storage still gave error/ideal ratios of '
              + " and ".join(fmt(c["stress"]["12d"]["ratio"]) for c in main if c["stress"])
              + '. Removing half rounding leaves the spatial error dominant.')
    paragraph("![Full 32-field walk results](../scripts/cook_02_rotational_cv_plate.png)")
    paragraph("## Gates across the 32 fields")
    paragraph("The bias screen requires every absolute z below 4. VR is the geometric mean of the exact-gradient variance divided by the candidate variance and must exceed 10. The jump gate requires cache-error variance no larger than ideal variance on both steps. Each time gate requires at least 3× against every baseline on every field, including build charges. All ratios above one favor the candidate.")
    rows = []
    for m in ROT:
        v,g = summary["all"][m],data["gates"][m]
        worst = main[int(np.argmax(np.abs(v["z"])))]["name"][:3]
        rows.append([m,fmt(v["mean_z"]),fmt(v["sd_z"]),worst,fmt(v["peak_z"]),fmt(min(v["p"])),
                     g["bias"],fmt(v["vr"]),g["variance"],g["jump"],g["verdict"]])
    table(["Cache","Mean z","SD z","Peak field","Max abs z","Min p","Bias","VR","VR gate","Jump","Verdict"],rows)
    table(["Group VR",*ROT],[[key,*[fmt(group[m]["vr"]) for m in ROT]] for key,group in summary.items()])
    paragraph("### Equal-time MSE")
    paragraph("Each fixed column is the geometric mean of baseline MSE × cost divided by candidate MSE × cost. Best takes the minimum over baselines before averaging. Hits counts fields clearing 3× against all five. Worst identifies the limiting field and baseline. Fixed and Best are additional summaries. The Every column decides the gate. The JSON also stores the absolute products for every field and method.")
    for model,title in [("wall","Wall time"),("cpu","Process CPU time"),("ops8","Work model at eight units per fetch")]:
        paragraph("#### "+title)
        rows = []
        for m in ROT:
            for q in QS:
                e = eff(m,q,model)
                rows.append([m,q,*[fmt(e["vs"][b]) for b in BASE],fmt(e["best"]),e["hits"],
                             fmt(e["worst"]),e["worst_field"][:3]+" "+e["worst_baseline"],
                             e["fixed_gate"],e["best_gate"],e["every_gate"]])
        table(["Cache","Q",*BASE,"Best","Hits","Worst","Limit","Fixed","Best gate","Every"],rows)
    paragraph("#### Sensitivity to trilinear fetch cost")
    rows = []
    for m in ROT:
        for q in QS:
            rows.append([m,q,*[fmt(eff(m,q,key)["best"])+" · "+eff(m,q,key)["every_gate"]
                               for key in ("ops1","ops8","ops32")]])
    table(["Cache","Q","Best / gate at 1","Best / gate at 8","Best / gate at 32"],rows)
    paragraph("The harmonic probe removes the locally estimated linear and traceless quadratic terms. Their spherical means vanish. A larger orbit can suppress additional degrees only to the extent that the grid predicts them. A variance gain must also cover the cost of the extra fetches, and an uncached competitor pays no solve cost at Q=1.")
    paragraph("### Discontinuous boundary replay")
    paragraph("Each replay reproduced the entire timed estimate vector bit for bit. On the same paths let I use analytic values at every vertex and D be the cached estimate minus I. The total variance is Var(I) + Var(D) + 2 Cov(I,D). D includes the FD solution, finite grid spacing, interpolation and rounding. The gate compares Var(D) to Var(I) directly. Replay cost is recorded separately.")
    rows = []
    for c in main:
        if c["stress"]:
            for m in ROT:
                t = c["stress"][m]
                rows.append([c["name"][:3],m,*[f"{t[k]:.9g}" for k in ("ideal","error","twice_cov","total","ratio")],t["gate"]])
    table(["Step","Cache","Ideal","Error","2 cov","Total","Error / ideal","Gate"],rows)
    paragraph("At depths 0.014 and 0.019 the angular front varies across a distance far smaller than the 0.125 cell width. Its transverse slope on the centerline grows as 1/(π depth), up to the screening factor. A fixed trilinear grid has bounded slope. In the variance formula below, the residual retains weight 1 − A even on degrees the orbit cancels perfectly. The double-grid replay tests whether removing half rounding resolves the problem.")
    paragraph("### Matched geometry")
    rows = []
    for c in cases_[32:]:
        rows.append([c["domain"],fmt(c["build"]["direct"]["h"]["mse"]),
                     *[fmt(c["methods"][m]["variance_gain"]) for m in ("6h","12h")],
                     *[fmt(min(c["methods"][m]["gain"]["1024"][key].values()))
                       for key in ("wall","cpu") for m in ("6h","12h")]])
    table(["Fixed L01","Half MSE","6 VR","12 VR","6 wall","12 wall","6 CPU","12 CPU"],rows)
    paragraph("Matched gains use the best baseline per geometry at Q=1,024. The half MSE column is the squared error of the direct biased lookup.")
    paragraph("### Timing and storage")
    paragraph("Medians over 32 fields in milliseconds. Each cached method pays assembly, cuts, boundary extension, factorization and solve. FD adds gradients, the probe adds gradients and quadratic coefficients, and half storage adds quantization. Reuse divides only build cost by Q. All walk costs include the random draws, lookups and terminal evaluations.")
    rows = []
    for m in METHODS:
        rr = [c["methods"][m] for c in main]
        rows.append([m,*[med(r[key]*1000 for r in rr) for key in ("build_s","build_cpu_s","walk_s","cpu_s")],
                     med(r["cpu_s"]/r["walk_s"] for r in rr)])
    table(["Method","Build wall","Build CPU","Walk wall","Walk CPU","CPU / wall"],rows)
    paragraph(f'The measured case loop took {data["suite_wall_s"]:.3f} s wall and {data["suite_cpu_s"]:.3f} s CPU, '
              f'including diagnostics and checkpoints. The initial one-minute host load was {data["load"][0]:.2f}. '
              'Wall time includes scheduling delays. Process CPU time excludes descheduling but remains sensitive to CPU frequency and memory contention. This is one shared-host run. '
              f'Peak benchmark process RSS was {data["peak_rss_bytes"]/1e6:.2f} MB before plotting.')
    paragraph(f'**Storage and cache checks · {data["cache_gate"]}**. Each finite half grid occupies 9,826 bytes against a 10,240-byte limit. '
              f'The largest linear solve residual was {max(c["build"]["residual"] for c in cases_):.6g}. '
              f'The largest relative gradient check error at step 10⁻⁶, normalized by one plus the finite-difference norm, was {max(c["gradient_error"] for c in cases_):.6g}. '
              f'Maximum rounding error was {max(c["build"]["max_roundoff"] for c in cases_):.6g}.')
    paragraph("## Verification before scoring")
    test = data["crosscheck"]
    paragraph(f'**C versus Python · {test["gate"]}**. Maximum absolute errors over 1,000 random SDF samples and 1,000 interior field samples plus each query follow. The interpolation test includes 1,000 interior, 1,000 face and 1,000 extended-box samples plus all 4,913 nodes. Half results use SciPy on the same rounded grid promoted to double.')
    table(["Test","Max absolute error","Strict limit"],
          [[d,fmt(v),"1e−13"] for d,v in test["sdf"].items()]+
          [[key,fmt(max(r[key] for r in test["fields"].values())),"1e−12"] for key in ("value","gradient")]+
          [[key+" trilinear",fmt(v),"1e−13"] for key,v in test["interpolation"].items()])
    paragraph(f'**Spectral variance · {data["theory_gate"]}**. Rational coefficients through degree 16 agree with the direct Legendre dot-product sum to {max(r["max_dot_error"] for r in data["spectral"].values()):.6g}. The first surviving degrees are 2, 3, 4 and 6. For each orbit, 131,072 Haar rotations and independent vertex indices test degrees 1–10 with zonal coefficients 1/√ℓ on z for u and 0.19(−1)^ℓ on x for the residual. Each energy is coefficient squared divided by 2ℓ+1. The discrepancy must be below four SE in magnitude.')
    table(["Orbit","Prediction","MC","SE","z"],[[m,*[fmt(r[key]) for key in ("prediction","mc","se","z")]] for m,r in data["spectral"].items()])
    paragraph(f'**C pilot · {data["pilot_gate"]}**. Both fields must reproduce the variance ordering and each C variance must be within four combined SE of the original Python implementation. Both use the cube center, maximal spheres, 8,192 paths, eight transitions and analytic continuation. The two RNGs are independent. **Historical numerical reproduction · CONDITIONAL**. The source omits the starting point, radius convention and seeds. Its quoted values differ from the center-start results.')
    table(["Field","Method","Source §3","Python","C","C − Python / combined SE"],
          [[name,m,*[fmt(r[k]) for k in ("original","python","variance","z")]]
           for name,pilot in zip(("Point","Front"),data["pilot"]) for m,r in pilot.items()])
    paragraph(r"""## What the estimator guarantees

Use normalized area measure. For a ball of radius $r$ centered at $x$, the spherical mean $M$ satisfies $M''+2M'/r=\kappa^2 M$, $M(0)=u(x)$ and $M'(0)=0$. Thus $W M(r)=u(x)$, where $W=t/\sinh t$, $t=\kappa r$, and $W(0)=1$. With fresh Haar $R$, set $Y_j=x+rRq_j$ and let $J$ be uniform. For **any fixed** cache, $v(Y_J)-\bar v$ has mean zero conditional on $R$. Accumulating this control gives

$$
\hat u=\Pi_N u(X_N)-\sum_{n<N}\Pi_{n+1}\big[v(X_{n+1})-\bar v_n\big],
\qquad \Pi_n=\prod_{i<n}W_i.
$$

The implementation always continues at vertex zero. For these transitive sets a right rotation permutes the vertices and takes any selected vertex to zero, so the joint law of the continued point and orbit mean is unchanged. Rotations use normalized 4D standard normals. The terminal value at the $10^{-5}$ shell is the analytic continuation, including for the jump. This removes projection bias exactly in the manufactured tests. A solver given only boundary data still needs a shell approximation.

Let $e=u-v$. With exact continuation the unweighted one-step variate is $\bar u+e(Y_J)-\bar e$. Its two terms are uncorrelated by conditioning on $R$. The addition theorem gives $\operatorname{Var}(\bar f)=\sum_{\ell>0}A_\ell E_\ell(f)$ with $E_\ell$ the squared normalized $L^2$ norm at degree $\ell$. Subtracting $\operatorname{Var}(\bar e)$ from $\operatorname{Var}(e(Y_J))$ gives the second term below.

$$
A_\ell=m^{-2}\sum_{i,j}P_\ell(q_i\cdot q_j),\quad
\operatorname{Var}(\hat u_{\rm step})=W^2\sum_{\ell>0}
\big[A_\ell E_\ell(u)+(1-A_\ell)E_\ell(e)\big].
$$

For the full walk, sum conditional step variances weighted by $\Pi_n^2$ in expectation, by martingale orthogonality. The pilot, symmetry argument and proposed gates come from [CODEX_02 §3](CODEX_02_NEW_FRONTIER_MATH_IDEAS.md#3-rotational-control-variates-for-pde-transport). The screened extension, matched geometry comparison and paired jump decomposition are tested here.

## Experiment

- Each of the 32 fields uses an off-center query and an independent stream per method, seeded by experiment, case and method indices. Four additional runs hold source and query fixed across domains. The JSON stores each stream seed, query, truth, measured time, step count, estimate, sample variance, SE, signed z and two-sided normal-tail p-value. These p-values are descriptive, especially for rare paths.
- The solid harmonics are $\Re(x+iy)^\ell$ for $\ell=3,\dots,7$. Differentiating exterior kernels gives dipoles and a quadrupole. Front fields use $1/2+\operatorname{atan2}((x+y)/\sqrt2-b,t-z)/\pi$. Multiplication by $\exp(\kappa(x-y)/\sqrt2)$ screens the field exactly because the new direction is orthogonal to both front coordinates. For $t=1,b=0$ the cube top face has a genuine step with midpoint convention on the jump. The other faces inherit the analytic trace.
- The cube and cavity use exact interior distances. The bumpy implicit function is $0.82+0.04\sin(4x)\sin(4y)\cos(4z)-|x|$ with the last norm taken on the position vector. The product's squared gradient in phase coordinates is at most one (the three terms are disjoint single-flip probabilities), hence divide by 1.16. The peanut is a polynomial smooth minimum of two ball distances, with convex gradient weights and a nonconvex waist.
- The seven-point Shortley–Weller solve uses off-diagonal magnitudes $2/[h_\pm(h_-+h_+)]$ per axis and adds $\kappa^2$ to the positive diagonal. Cut links use Dirichlet data. Exterior samples extend clamped boundary values. Trilinear interpolation is continuous with gradient jumps. Second-order accuracy is a smooth-data expectation, with no such guarantee across a jump or for the clamped extension. The half grid occupies **9,826 bytes**. The C kernel reads native `_Float16` or `double` values and interpolates in double. The direct lookup diagnostic alone uses SciPy with a double unpack.
- Oracle and FD controls subtract the weighted gradient dotted with the displacement. FD uses interpolated nodal central differences with one-sided edge stencils. The harmonic probe adds half the displacement quadratic form with the interpolated traceless FD Hessian. These are the degree-one and degree-two regular harmonic polynomials estimated from solved neighboring probes. Their spherical means vanish exactly, even for screened walks. This baseline implements local harmonic caching with the specified FD stencils.
- Randomized quadrature (RQ) pairs opposite first directions then continues independently. Its 65,536 leaves give 32,768 independent pair averages. For every method the equal-time score is $s^2(T_{\rm walk}+T_{\rm build}/Q)/n$ using independent units $n$. Lower is better. The direct biased lookup has deterministic squared error and is reported separately. The implementation randomizes method order per case. Q=64 and 1,024 project reuse of the same solve, keeping walk cost fixed.
- Work estimates use measured counts with 6/19/39/27 scalar equivalents per cube/cavity/bumpy/peanut distance, eight per normal, 15 per move, 12 for survival, field-specific analytic costs, $49+13m$ for orbit arithmetic, and 1/8/32 per trilinear fetch in the sensitivity sweep. The build includes stencil work, boundary evaluations, bisections, sparse LU outer-product counts from the factors, substitution and auxiliary preprocessing. These are explicit assumptions for a texture-capable device. They omit divergence and memory stalls and cannot establish GPU speed.""")
    paragraph("## Reproduction")
    paragraph("Run from the session scripts directory. The embedded C99 kernel is compiled once by clang at -O3 in a temporary directory. NumPy SeedSequence expands [2026122602, case index, method index] into the four xoshiro256** state words. Box–Muller pairs drive normalized directions and Haar quaternions. Method order is shuffled independently per case. Use `--resume` for a complete-case checkpoint or `--summarize` to regenerate the report and plate from the [measurements](../scripts/cook_02_results.json).")
    paragraph("""```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 uv run --with numpy --with scipy --with matplotlib python cook_02_rotational_cv.py
```""")
    path.write_text("\n".join(lines))


def plate(data):
    """Draw one supersampled panel at a time to bound peak memory."""
    from importlib.util import find_spec
    from PIL import Image, ImageDraw, ImageFont
    fonts = Path(find_spec("matplotlib").origin).parent/"mpl-data"/"fonts"/"ttf"
    ink,gray,red,rule = "#182F43","#486276","#B33B29","#D9E3EA"
    colors = {"2h":"#8998A7","6h":"#007C77","12h":"#5545B4"}
    main = data["cases"][:32]
    summary = data["summary"]["all"]
    page = Image.new("RGB",(1800,1200),"white")
    draw = ImageDraw.Draw(page)
    scale = 1
    def label(x,y,s,size=17,color=gray,bold=False,anchor="lm"):
        face = "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"
        draw.text((x*scale,y*scale),s,font=ImageFont.truetype(str(fonts/face),size*scale),
                  fill=color,anchor=anchor)
    def line(x,y,u,v,color=rule,width=1):
        draw.line((x*scale,y*scale,u*scale,v*scale),fill=color,width=scale*width)
    def dot_at(x,y,m,open_marker=False,r=6):
        draw.ellipse(((x-r)*scale,(y-r)*scale,(x+r)*scale,(y+r)*scale),
                     outline=colors[m],fill="white" if open_marker else colors[m],width=scale*2)
    label(74,63,"One walk, twelve predictions",45,ink,True)
    label(1726,61,data["verdict"],28,red,True,"rm")
    label(76,121,"32 analytic fields    /    65,536 paths per method    /    17³ half cache    /    Shared-host measurements",21)
    for j,m in enumerate(colors):
        dot_at(1325+140*j,121,m,r=7)
        label(1341+140*j,121,m[:-1]+" taps",19,ink)
    line(75,158,1725,158)
    def axis(lo,hi,ticks,gate):
        def y(v):
            return 367-256*math.log(v/lo)/math.log(hi/lo)
        for tick in ticks:
            yy = y(tick)
            if tick==gate:
                for x in range(85,798,13):
                    line(x,yy,x+8,yy,red,2)
            else:
                line(85,yy,798,yy,"#8497A6" if tick==1 else rule)
            label(73,yy,f"{tick:g}×",16,red if tick==gate else gray,tick==gate,"rm")
        return y
    def gain(m,model,q=1024):
        return summary[m]["efficiency"][str(q)][model]
    titles = ["A    Variance gain over the exact gradient","B    CPU-time gain by baseline",
              "C    Gain over the best baseline per field","D    Cache error at a boundary jump"]
    captions = ["The 10× gate applies to the geometric mean over all fields.",
                "Open circles show Q = 1. Filled circles show Q = 1,024.",
                "Each point is a geometric mean. The 3× gate applies to every field.",
                "Error variance divided by ideal variance. Values above 1× fail."]
    for i,title in enumerate(titles):
        scale = 2
        panel = Image.new("RGB",(820*scale,460*scale),"white")
        draw = ImageDraw.Draw(panel)
        label(10,26,title,24,ink,True)
        label(10,66,captions[i],17)
        if i==0:
            draw.rectangle((442*scale,108*scale,798*scale,367*scale),fill="#F1F5F9")
            y = axis(.2,4000,[1,10,100,1000],10)
            for n,c in enumerate(main):
                x = 96+22.25*n
                for off,m in zip((-7,0,7),colors):
                    dot_at(x+off,y(c["methods"][m]["variance_gain"]),m,r=4)
                if n%4==0 or n==31:
                    label(x,395,c["name"][:3],15,anchor="mm")
            label(264,432,"Laplace",17,ink,True,"mm")
            label(620,432,"Screened",17,ink,True,"mm")
        elif i==1:
            y = axis(.8,62,[1,3,10,30],3)
            for j,(b,name) in enumerate(zip(BASE,("Vanilla","Exact ∇","FD ∇","Harmonic","Paired RQ"))):
                x = 155+143*j
                label(x,395,name,17,anchor="mm")
                for m,off in [("6h",-21),("12h",21)]:
                    for q,delta in [(1,-9),(1024,9)]:
                        dot_at(x+off+delta,y(gain(m,"cpu",q)["vs"][b]),m,q==1,7)
            label(442,432,"Geometric means including cache construction",17,ink,anchor="mm")
        elif i==2:
            y = axis(.8,4.2,[1,1.5,2,3,4],3)
            for j,model in enumerate(("wall","cpu","ops8")):
                for k,q in enumerate(QS):
                    x = 120+240*j+80*k
                    label(x,395,str(q),16,anchor="mm")
                    for m,off in [("6h",-9),("12h",9)]:
                        dot_at(x+off,y(gain(m,model,q)["best"]),m)
                label(200+240*j,432,("Wall time","CPU time","Ops at 8 / fetch")[j],17,ink,True,"mm")
        else:
            y = axis(.65,700,[1,3,10,30,100,300],1)
            for j,c in enumerate((main[15],main[31])):
                for k,m in enumerate(colors):
                    x = 148+356*j+115*k
                    ratio = c["stress"][m]["ratio"]
                    line(x,y(1),x,y(ratio),colors[m],3)
                    dot_at(x,y(ratio),m)
                    label(x,y(ratio)-21,f"{ratio:.2f}×",17,colors[m],True,"mm")
                    label(x,395,m,16,anchor="mm")
                label(263+356*j,432,("L16 · Laplace","S16 · Screened")[j],17,ink,True,"mm")
        page.paste(panel.resize((820,460),Image.Resampling.LANCZOS),(65+850*(i%2),180+476*(i//2)))
        del draw,panel
    scale = 1
    draw = ImageDraw.Draw(page)
    line(75,1136,1725,1136)
    label(75,1167,"Red dashes mark thresholds. In B and C, gain is baseline MSE × cost divided by candidate MSE × cost. Q counts queries sharing one build.",19)
    page.save(HERE/"cook_02_rotational_cv_plate.png")


def rss_bytes():
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss*(1 if sys.platform=="darwin" else 1024)


def save(data):
    if "--summarize" not in sys.argv:
        data["peak_rss_bytes"] = max(data.get("peak_rss_bytes",0),rss_bytes())
    with OUT.open("w") as fp:
        json.dump(data,fp,allow_nan=False,indent=1)
        fp.write("\n")


def main():
    if sys.argv[1:]==["--plate"]:
        plate(json.loads(OUT.read_text()))
        print("Plot process peak RSS",rss_bytes(),flush=True)
        return
    if sys.argv[1:] not in ([],["--resume"],["--summarize"]):
        raise SystemExit("Use --resume or --summarize, or omit flags for a new run")
    threads = ("OPENBLAS_NUM_THREADS","OMP_NUM_THREADS","VECLIB_MAXIMUM_THREADS")
    assert all(os.getenv(k)=="1" for k in threads)
    if "--summarize" in sys.argv:
        data = json.loads(OUT.read_text())
    else:
        t = clock()
        lib = compile_kernel()
        compile_wall,compile_cpu = elapsed(t)
        checks = crosscheck(lib)
        print("Crosscheck PASS",checks["sdf"],checks["interpolation"],
              "field maxima",*[max(v[k] for v in checks["fields"].values()) for k in ("value","gradient")],
              flush=True)
        spectrum = spectral()
        assert all(abs(r["z"])<4 for r in spectrum.values())
        pilots = pilot(lib)
        print("Spectral PASS, pilot PASS",flush=True)
        if "--resume" in sys.argv:
            data = json.loads(OUT.read_text())
            assert data["crosscheck"]==checks and data["paths"]==N and data["epsilon"]==EPS
        else:
            data = dict(paths=N,epsilon=EPS,seed=SEED,python=platform.python_version(),platform=platform.platform(),
                        numpy=np.__version__,scipy=scipy.__version__,threads={k:os.getenv(k) for k in threads},
                        timing="shared host, independent randomized method order",load=os.getloadavg(),
                        sdf_cost=SDF_COST,compile_wall_s=compile_wall,compile_parent_cpu_s=compile_cpu,
                        crosscheck=checks,spectral=spectrum,pilot=pilots,theory_gate="PASS",pilot_gate="PASS",
                        pilot_historical="CONDITIONAL",cases=[],suite_wall_s=0.,suite_cpu_s=0.)
        for i,case in enumerate(cases()):
            if i<len(data["cases"]):
                continue
            t = clock()
            result = measure(lib,i,case)
            data["cases"].append(result)
            wall,cpu = elapsed(t)
            data["suite_wall_s"] += wall
            data["suite_cpu_s"] += cpu
            t = clock()
            save(data)
            checkpoint = elapsed(t)
            data["suite_wall_s"] += checkpoint[0]
            data["suite_cpu_s"] += checkpoint[1]
            print(i+1,case[0],f"{wall:.3f} wall {cpu:.3f} CPU",rss_bytes(),flush=True)
    assert data["theory_gate"]==data["pilot_gate"]==data["crosscheck"]["gate"]=="PASS"
    data["walk_status"] = "complete"
    data["cache_gate"] = verdict(all(c["build"]["bytes"]<10240 for c in data["cases"]))
    data["cache_audit"] = [dict(name=c["name"],domain=c["domain"],truth=c["truth"],
                                gradient_error=c["gradient_error"],bytes=c["build"]["bytes"],
                                residual=c["build"]["residual"],max_roundoff=c["build"]["max_roundoff"],
                                direct64=c["build"]["direct"]["d"]["value"],
                                direct16=c["build"]["direct"]["h"]["value"]) for c in data["cases"]]
    summarize(data)
    save(data)
    report(data)
    # Release the SciPy runtime before loading the plotting backend.
    os.execv(sys.executable,[sys.executable,__file__,"--plate"])


if __name__ == "__main__":
    main()
