"""Sample the two fixed implicit fields into oriented patches once, before scene build.

The body of field() is taken from the starter's actual trace expression. The tiny
translator below deliberately supports only the arithmetic used by these fixtures.
"""
import re
import numpy as np
from surface import adapter

def vec(*xs):
    return np.stack(np.broadcast_arrays(*xs),axis=-1)

def field_function(src, animal):
    text=adapter(src,animal).split('fn field(p: p3@World) -> f {')[1].split('\n}')[0]
    lines=[]
    for line in text.strip().splitlines():
        s=line.strip().replace('let ','').replace('@World','').replace('.xyz','')
        s=s.replace('[','vec(').replace(']',')')
        s=re.sub(r'([a-z_]+)\.([xyz])',lambda m:f"{m[1]}[...,{'xyz'.index(m[2])}]",s)
        lines.append('    '+('' if '=' in s else 'return ')+s)
    length=lambda d: np.linalg.norm(d,axis=-1)
    def smin(a,b,k):
        return np.minimum(a,b)-np.maximum(k-np.abs(a-b),0)**2/(4*k)
    def rbox(q,c,h,r):
        d=abs(q-c)-h+r
        return length(np.maximum(d,0))+np.minimum(d.max(axis=-1),0)-r
    env=dict(min=np.minimum,max=np.maximum,length=length,vec=vec,smin=smin,
             smax=lambda a,b,k:-smin(-a,-b,k),rbox=rbox,
             el=lambda q,c,r:(length((q-c)/r)-1)*min(r))
    exec('def field(p):\n'+'\n'.join(lines),env)
    return env['field']

def chart(src,animal):
    field=field_function(src,animal)
    nu,nv=36,40
    u,v=np.meshgrid((np.arange(nu)+0.5)/nu,(np.arange(nv)+0.5)*2*np.pi/nv,indexing='ij')
    def sample(u,v):
        x=(.225+.4476*u) if animal else (-.09995+.35990*u)
        z=np.clip((x-(.26 if animal else .055))/(.26 if animal else .105),0,1)
        cy=((-0.032+.093*z*z*(3-2*z)) if animal else (.11-.04*z*z*(3-2*z)))
        lo=np.zeros_like(x)
        hi=lo+.16
        for _ in range(16):
            mid=(hi+lo)*.5
            outside=field(vec(x,cy+mid*np.cos(v),mid*np.sin(v)))>0
            lo,hi=np.where(outside,lo,mid),np.where(outside,mid,hi)
        return vec(x,cy+lo*np.cos(v),lo*np.sin(v))
    root=sample(u,v)
    dx=sample(u+.5/nu,v)-sample(u-.5/nu,v)
    dv=sample(u,v+np.pi/nv)-sample(u,v-np.pi/nv)
    area=np.linalg.norm(np.cross(dv,dx),axis=-1)
    active=(area>1e-8)&(root[:,:,1]>-.008)&(abs(field(root))<.0003)
    if animal:
        active &= root[:,:,0]<.668
        for side in (-1,1):
            active &= np.linalg.norm(root-[.6034,.0717,side*.0469],axis=-1)>.0105
    def fmt(v):
        return '['+','.join(format(x,'.7f') for x in v)+']'
    calls=[]
    for i,j in zip(*np.where(active)):
        p=root[i,j]
        calls.append(f'  patch({fmt(p)}@World,{fmt(dx[i,j])},{fmt(dv[i,j])},flow,density,wet,span,gauge,bundle,{i*nv+j+1}.0,pigment({fmt(p)}))')
    return '\n'.join(calls)

def module(src,animal):
    tint=('let bib = 1.0-smoothstep(0.016,0.052,p.y-0.12*(p.x-0.52))\n  mix([0.125,0.082,0.056],[0.34,0.30,0.24],bib)' if animal else '[0.14,0.09,0.057]')
    return ('use self::fur::{patch}\nfn pigment(p: rgb) -> rgb {\n  '+tint+
            '\n}\npub build fn pelt(flow: rgb, density: f, wet: f, span: f, gauge: f, bundle: u) {\n'+chart(src,animal)+'\n}\n')
