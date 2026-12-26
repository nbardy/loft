"""Finite-strain lip predictor and exact directional constraint projection, mm.

Run with bash cpu.sh directional_flesh_v2.py [ablation|repair|all] [case ...].
A-E are binary64 scalar replays. F integrates one active impulse and solves
position constraints. See PROTOCOL.md for the two distinct opening targets.
"""
import argparse
import json
import sys
import time
from pathlib import Path
import numpy as np
from scipy import sparse as sp
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation
from scipy.optimize import minimize
from run_controls import HERE, LANE_B, PARTNER, CONTROLS, CASES, run_controls
from repair import repair_e22, _six
sys.dont_write_bytecode = True
sys.path.insert(0, str(LANE_B))
from geometry import Arch, dental_gap, cone_gap, edges, gradients, stencil, tet_matrix

OUT = HERE/"solutions"
BRIDGE = HERE/"bridge"
TOL = .003
PATCH = ("upper","lower","left","right","cheek")
clock = time.perf_counter
def norm(v):
    return np.linalg.norm(v,axis=-1)

def save(path,obj):
    def scalar(z):
        if isinstance(z,np.ndarray): return z.tolist()
        if isinstance(z,np.generic): return z.item()
        raise TypeError(type(z))
    path.write_text(json.dumps(obj,default=scalar,allow_nan=False,indent=2)+"\n")

def f32(tag,n=3):
    return np.fromfile(LANE_B/"fixtures"/tag,dtype="<f4").astype(float).reshape(-1,n)

def pair(p,a):
    return p[a[:,0]]-p[a[:,1]]

def disk_mesh():
    with np.load(PARTNER/"lip_flesh.npz") as f:
        B = stencil(f["at"],f["how"],len(f["open_"]))
        loc = np.full(17821,-1)
        loc[f["skin"]] = np.arange(len(f["skin"]))
        return B,loc,f["open_"],f["tets"],f["skin"]

def summary(x,r,t,patch):
    # Independent from the cofactor and sparse gradient formulas used in the solve.
    rv=np.linalg.det(edges(r,t))
    v=np.linalg.det(edges(x,t))
    j=v/rv
    assert rv.min()>0 and np.isfinite(j).all()
    err=100*(np.bincount(patch,v)/np.bincount(patch,rv)-1)
    return dict(inverted=int((j<=0).sum()),min_J=j.min(),max_patch_pct=abs(err).max(),
                patch_error_pct=err, J_quantiles=np.quantile(j,[.05,.5,.95]))

class Domain:
    def __init__(self):
        B,loc,O,T,_=disk_mesh()
        with np.load(LANE_B/"teacher/domain.npz") as f:
            self.ids,self.t,self.skin,self.tri,self.pairs,self.patch = (
                f[k] for k in ("global_nodes","tets","skin","tri","seam","patch"))
            assert np.array_equal(T[f["tet_ids"]],self.ids[self.t])
        self.O=O[self.ids]
        self.B=B[loc[self.skin]][:,self.ids].tocsr()
        assert np.allclose(self.B.sum(1),1)
        self.S=self.B[self.pairs[:,0]]-self.B[self.pairs[:,1]]
        I=sp.eye(len(self.skin),format="csr")
        self.C=sp.vstack((I,sum(I[i] for i in self.tri.T)/3),format="csr")
        self.H=self.C@self.B
        table=LANE_B/"tables/orc_17_lip_pucker"
        limits=np.fromfile(table/"Limits.bin",dtype="<f4")[:2].astype(int)
        dental=np.fromfile(table/"Dental.bin",dtype="<f4").reshape(-1,4)[:sum(limits),:3].astype(int)
        self.arch=np.split(dental,[limits[0]])

class Problem:
    def __init__(self,domain,name,pose):
        self.b=b=domain
        self.key=key=name+"_"+pose
        a=np.fromfile(CONTROLS/(key+".f64"),dtype="<f8")
        n=len(b.ids)
        self.r,self.pin,self.seed,*self.baselines=a[:24*n].reshape(8,n,3)
        self.held,self.fixed=a[24*n:].reshape(2,n).astype(bool)
        posed=f32(key+".posed")
        self.goal=self.r+f32(key+".nodes")[b.ids]-f32(name+".restnodes")[b.ids]
        self.p=posed[b.skin]
        self.shift=self.p-b.B@self.goal
        self.aperture=pair(self.p,b.pairs)
        self.physical=self.aperture.copy()
        self.physical[:,1]=np.maximum(self.physical[:,1],0)
        self.bounds=np.maximum(-.15-self.aperture[:,1],0)
        self.arches=[Arch(posed[t]) for t in b.arch]
        self.cones=[dict(A=A[:3],B=B[:3],rA=A[3],rB=B[3])
                    for A,B in f32(key+".limits",4).reshape(-1,2,4)]
        self.g,self.v=gradients(self.r,b.t)
        self.vol=np.bincount(b.patch,self.v)
        self.mass=np.bincount(b.t.ravel(),np.repeat(self.v/4,4),minlength=n)
        self.w=.85*self.mass+3*self.held+1.e-6
        # Same cell frame, bell and isochoric A as the scalar ring-only control.
        centers=b.O[b.t].mean(1)
        m=centers-centers.mean(0)
        axis=np.c_[-m[:,1]/144,m[:,0]/676,np.zeros(len(m))]
        axis=(edges(self.r,b.t)@np.linalg.inv(edges(b.O,b.t))@axis[...,None])[...,0]
        self.fiber=axis/norm(axis)[:,None]
        power={"lip_pucker":.23,"snarl":.06,"smile":.09}[pose]
        s=1-power*np.exp(-(np.hypot(m[:,0]/26,m[:,1]/12)-.8)**2/.48)
        M=s[:,None,None]*np.eye(3)+(s**-2-s)[:,None,None]*self.fiber[:,:,None]*self.fiber[:,None]
        assert abs(np.linalg.det(M)-1).max()<1e-10
        self.K=tet_matrix(b.t,self.v[:,None,None]*(self.g@M@self.g.transpose(0,2,1)),n)
        self.metric=np.maximum(self.w+self.K.diagonal(),.01)
        self.ref6=6*self.v
        self.free=~self.fixed.copy()
        # An immutable *flesh* stencil inside a tooth has no legal contact step.
        # Release its largest weight, keeping all rigid dental geometry unchanged.
        self.extra=[]
        self.max_affine=0.

    def surface(self,x):
        return self.b.B@x+self.shift

    def contacts(self,x,band=.3):
        p=self.b.C@self.surface(x)
        return (dental_gap(p,self.arches,band),cone_gap(p,self.cones))

    def score(self,x,rows):
        s=self.surface(x)
        gap=pair(s,self.b.pairs)
        raw=norm(gap-self.aperture)
        proj=norm(gap-self.physical)
        d,t=(max(0.,-g.min()) for g,n in rows)
        parts=dict(dental=d,tusk=t,lip_pair=max(0.,-gap[:,1].min()))
        v=_six(x,self.b.t)/6
        return dict(min_J=(v/self.v).min(),max_patch_pct=100*abs(np.bincount(self.b.patch,v)/self.vol-1).max(),
                    contact_mm=parts,max_contact_mm=max(parts.values()),opening_error_mm=raw.mean(),
                    projected_opening_mm=proj.mean(),max_projected_mm=proj.max(),
                    pose_rms_mm=np.sqrt(np.mean(norm(s-self.p)**2)))

    def release_blocked(self,rows):
        for gap,_ in rows:
            H=self.b.H[gap<0]
            for i in np.flatnonzero(abs(H)@self.free.astype(float)<1e-9):
                a=H.getrow(i)
                k=a.indices[abs(a.data).argmax()]
                if not self.free[k]:
                    self.free[k]=True
                    self.extra.append(int(self.b.ids[k]))

    def elastic_step(self,x,d,B,j):
        # Directional Newton predictor for tr(F A^-2 F^T)/2 - log J
        # + 5(J-1)^2/2, plus the same pose tether as C–E.
        grad=self.K@(x@d)+self.w*((x-self.pin)@d)+B.T@(self.v*(5*(j-1)-1/j))
        H=self.K+sp.diags(self.w)+B.T@sp.diags(self.v*(5+j**-2))@B
        free=self.free
        q=np.zeros(len(x))
        q[free]=sp.linalg.spsolve(H[free][:,free].tocsc(),-grad[free])
        return q

    def direction(self,x,d,rows,predict):
        b=self.b
        v,G=_six(x,b.t,True)
        j=v/self.ref6
        D=(G@d)/self.ref6[:,None]
        B=stencil(b.t,D,len(x))
        q0=self.elastic_step(x,d,B,j) if predict else np.zeros(len(x))
        # q = W y. Five exact patch rows and a compliant 51-row aperture
        # constraint. Low compliance improves the conditioning of nearly
        # dependent skin stencils. Reapply the outstanding debt each sweep.
        W=self.free/np.sqrt(self.metric)
        L=np.bincount((b.patch[:,None]*len(x)+b.t).ravel(),(self.v[:,None]*D).ravel(),
                      minlength=5*len(x)).reshape(5,-1)
        residual=(self.physical-pair(self.surface(x),b.pairs))@d
        E=np.vstack((L,b.S.toarray()))*W
        length=norm(E)
        if min(length)<1e-13:
            raise ArithmeticError("Unreachable aperture or patch")
        E/=length[:,None]
        debt=np.r_[self.vol-np.bincount(b.patch,v/6),residual]/length
        mat=E@E.T
        # Fixed compliance damps the smallest seam singular modes even when
        # all obstacles have cleared. Tighten as the *vector* debt vanishes.
        peak=norm(self.physical-pair(self.surface(x),b.pairs)).max()
        compliance=.004 if predict else np.clip(.002*peak,4e-5,.004)
        mat[5:,5:]+=np.eye(len(residual))*compliance
        U=E.T@np.linalg.inv(mat)
        def null(a): return a-U@(E@a)
        y0=null(q0*np.sqrt(self.metric))+U@debt
        # The working set contains exact determinant halfspaces and moving
        # tangent planes. Always recompute the real signed distances at sweep end.
        mats=[B]
        lower=[np.minimum(.04,j*.5+.014)-j]
        for gap,N in rows:
            c=N@d
            near=(gap<.25)&(abs(c)>.16)
            if not near.any(): continue
            mats.append(b.H[near].multiply(c[near,None]))
            r=.012-gap[near]
            lower.append(np.where(r>0,r*c[near]**2,r))
        A=sp.vstack(mats,format="csr")
        A.data*=W[A.indices]
        rhs=np.concatenate(lower)
        scales=np.sqrt(np.asarray(A.multiply(A).sum(1)).ravel())
        y=y0
        active=np.zeros(len(rhs),bool)
        nit=0
        for _ in range(10):
            bad=(A@y<rhs-1e-9)&(scales>1e-11)
            if not (bad&~active).any(): break
            active|=bad
            k=np.flatnonzero(active)
            R=A[k].multiply(1/scales[k,None]).tocsr()
            RT=R.T.tocsr()
            lack=rhs[k]/scales[k]-R@y0
            eps=np.where(k<len(j),1e-8,.002)
            def dual(lam):
                g=R@null(RT@lam)+eps*lam
                return lam@(.5*g-lack),g-lack
            fit=minimize(dual,np.zeros(len(k)),method="L-BFGS-B",jac=True,
                         bounds=[(0.,None)]*len(k),options=dict(maxiter=180,ftol=1e-13,gtol=1e-9))
            nit+=fit.nit
            y=y0+null(RT@fit.x)
        q=W*y
        dj=B@q
        # Exact directional fraction to the boundary, also for overrelaxation.
        fall=dj<0
        cap=np.min((j[fall]-np.minimum(.008,.3*j[fall]))/(-dj[fall]),initial=1.65)
        # Minimize the projected seam/plane error on the safe line. Once
        # feasible, Lq=0 means extrapolation preserves all five patch sums.
        step=min(cap,1.)
        if not predict and max(abs(debt[:5]))<1e-8 and cap>1.:
            dy=b.S@q
            first=residual@dy
            second=dy@dy
            nc=len(rhs)-len(j)
            if nc:
                want=rhs[len(j):]
                got=(A@y)[len(j):]
                pos=(want>0)&(got>0)
                first+=want[pos]@got[pos]
                second+=got[pos]@got[pos]
                # Never extend through a previously satisfied support plane.
                block=(got<0)&(want<=got)
                cap=min(cap,np.min(want[block]/got[block],initial=cap))
            if second>1.e-19:
                step=np.clip(first/second,1.,cap)
        change=(step*q)[:,None]*d
        x+=change
        new=_six(x,b.t)/self.ref6
        err=max(abs(new-j-step*dj))
        if not (err<2e-8 and new.min()>0):
            raise ArithmeticError("Lost determinant affinity or orientation")
        self.max_affine=max(self.max_affine,err)
        moved=b.H@change
        for gap,N in rows:
            gap+=np.einsum("ij,ij->i",moved,N)
        return dict(alpha=step,active=int(active.sum()),dual_iterations=nit,compliance=compliance,
                    max_step_mm=abs(step*q).max(),affine_error=err,min_J=new.min())

    def frame(self,i,rows):
        # Start with opening, protrusion, lateral. Aim later sweeps at the
        # worst obstacle, rotating the remaining pair by the golden angle.
        if i==0: return np.eye(3)[[1,2,0]]
        g,N=min(rows,key=lambda z:z[0].min())
        rot=Rotation.from_rotvec(np.array([1.,2.,3.])*(2.399963*i/np.sqrt(14))).as_matrix()
        if g.min()>=-.001: return rot
        d=N[g.argmin()]
        d=d/np.linalg.norm(d)
        u=np.cross(d,rot[np.argmin(abs(rot@d))])
        u/=np.linalg.norm(u)
        return np.array([d,u,np.cross(d,u)])

    def solve(self):
        x=self.seed.copy()
        history=[]
        rows=self.contacts(x)
        start=clock()
        initial=self.score(x,rows)
        for i in range(25):
            old=x.copy()
            self.release_blocked(rows)
            frame=self.frame(i,rows)
            assert abs(frame@frame.T-np.eye(3)).max()<1e-10
            steps=[self.direction(x,d,rows,i==0) for d in frame]
            rows=self.contacts(x)
            state=self.score(x,rows)
            move=norm(x-old).max()
            full=max(state["max_projected_mm"],state["max_contact_mm"])
            history.append(dict(sweep=i+1,last_step_mm=move,full_residual_mm=full,
                                directions=frame,steps=steps,wall_s=clock()-start,**state))
            if move<TOL and state["max_patch_pct"]<1e-7 and full<TOL: break
        # A new triad can expose a false stop from a clipped last cycle.
        probe=x.copy()
        # A half turn about the triad's diagonal mixes all three axes.
        # Reusing the worst normal here could repeat a previous search axis.
        fresh=(np.full((3,3),2/3)-np.eye(3))@frame
        trial=[self.direction(probe,d,rows,False) for d in fresh]
        probe_motion=max(r["max_step_mm"] for r in trial)
        independent=summary(x,self.r,self.b.t,self.b.patch)
        assert abs(independent["min_J"]-state["min_J"])<2e-8
        assert np.array_equal(x[~self.free],self.seed[~self.free])
        return x,dict(**independent,**{k:v for k,v in state.items() if k not in independent},
                      initial=initial,sweeps=len(history),history=history,
                      last_step_mm=move,full_residual_mm=full,max_affine_error=self.max_affine,
                      extra_contact_releases=self.extra,probe_max_step_mm=probe_motion,
                      probe_basis=fresh,probe_steps=trial,
                      converged=bool(move<TOL and state["max_patch_pct"]<1e-7 and
                                     full<TOL and probe_motion<TOL))

def ablation(names):
    run_controls(names)
    OUT.mkdir(exist_ok=True)
    dom=Domain()
    for name,pose in CASES:
        key=name+"_"+pose
        if names and key not in names and name not in names: continue
        print("Solving",key)
        data=json.loads((CONTROLS/(key+".json")).read_text())
        start=clock()
        p=Problem(dom,name,pose)
        x,result=p.solve()
        result["wall_s"]=clock()-start
        data["results"]["F"]=result
        data["opening_bound_mm"]=p.bounds.mean()
        data["crossed_pairs"]=int((p.aperture[:,1]<0).sum())
        data["target_projection_mm"]=norm(p.physical-p.aperture).mean()
        for id,z in zip("ABCDE",p.baselines):
            r=data["results"][id]
            r["projected_opening_mm"]=norm(pair(p.surface(z),dom.pairs)-p.physical).mean()
            assert abs(norm(pair(p.surface(z),dom.pairs)-p.aperture).mean()-r["opening_error_mm"])<1e-8
        np.savez(OUT/(key+".npz"),x=x,rest=p.r,seed=p.seed,shift=p.shift,
                 target=p.aperture,projected=p.physical,goal=p.p,free=p.free)
        save(OUT/(key+".json"),data)
        print(key,*(f"{k}={result[k]:.6g}" for k in
              ("min_J","max_patch_pct","max_contact_mm","opening_error_mm","projected_opening_mm",
               "full_residual_mm","last_step_mm","probe_max_step_mm","sweeps","wall_s")))

def partner_patches(T):
    # Extend Lane B's anatomical rule over the full carrier. Classify in
    # rest-independent template space, before the partner's rest-volume mask.
    with np.load(HERE.parents[1]/"character-weights/gnm_head.npz") as g:
        groups=dict(zip(g["vertex_group_names"].astype(str),g["vertex_groups"].astype(bool)))
        v=g["template_vertex_positions"].astype(float)*1000
    mask=groups["upper_lip"]|groups["lower_lip"]
    # Lane B labels the closed template (carrier.R), not the open meshing pose.
    with np.load(PARTNER/"lip_flesh.npz") as f:
        center=f["rest"][T].mean(1)
    dist,k=cKDTree(v[mask]).query(center)
    patch=np.where(groups["upper_lip"][mask][k],0,1)
    patch[center[:,0]<-19]=2
    patch[center[:,0]>19]=3
    patch[dist>9]=4
    with np.load(LANE_B/"teacher/domain.npz") as f:
        assert np.array_equal(patch[f["tet_ids"]],f["patch"])
    return patch

def bridge(names):
    from partner_audit import dental_state
    BRIDGE.mkdir(exist_ok=True)
    B,loc,O,T,skin=disk_mesh()
    patches=partner_patches(T)
    for path in sorted((HERE/"e22").glob("*.npz")):
        if names and path.stem not in names: continue
        with np.load(path) as f:
            X,R0,tet,held,edge,pairs,flesh,target,hot=(f[k] for k in
                ("X","R0","tet","held","edge","pairs","flesh","target","hot"))
            chosen=_six(R0,T)>6e-3
            assert np.array_equal(T[chosen],tet)
            patch=patches[chosen]
            ids=loc[pairs]
            assert ids.min()>=0
            S=B[ids[:,0]]-B[ids[:,1]]
            before=pair(flesh,pairs)
            err=norm(target-before).mean()
            probes=dental_state(path.stem,f,B,loc)
            start=clock()
            x,meta=repair_e22(X,R0,tet,held,edge,patch,S,target-before,hot,*probes)
            wall=clock()-start
            after=flesh.copy()
            after[skin]+=B@(x-X)
            actual=pair(after,pairs)
            assert norm(actual-before-S@(x-X)).max()<1.e-9
            hvol=_six(R0,tet)[hot].sum()
            result=dict(case=path.stem,nodes=len(X),tets=len(tet),
                        excluded_by_e22_rest_rule=int((~chosen).sum()),
                        archive_max_mm=f["archive_max_mm"].item(),e22_wall_s=f["wall_s"].item(),
                        e22_sha256=f["e22_sha256"].item(),e22_rounds=int(f["it"])+1,
                        before=summary(X,R0,tet,patch),after=summary(x,R0,tet,patch),
                        hot_before_pct=100*(_six(X,tet)[hot].sum()/hvol-1),
                        hot_after_pct=100*(_six(x,tet)[hot].sum()/hvol-1),
                        opening_before_mm=err,opening_after_mm=norm(actual-target).mean(),
                        opening_drift_mm=norm(actual-before).mean(),pairs=len(pairs),
                        peak_skin_motion_mm=norm(after-flesh).max(),wall_s=wall,**meta)
            print(path.stem,result["before"]["inverted"],"->",result["after"]["inverted"],
                  "J",result["after"]["min_J"],"vol %",result["after"]["max_patch_pct"],
                  "opening",result["opening_after_mm"],"drift",result["opening_drift_mm"],"s",wall)
            np.savez(BRIDGE/path.name,x=x,flesh=after,patch=patch)
            save(BRIDGE/(path.stem+".json"),result)

if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("mode",choices=["ablation","repair","all"],nargs="?",default="all")
    cli.add_argument("names",nargs="*")
    args=cli.parse_args()
    if args.mode in ("ablation","all"): ablation(args.names)
    if args.mode in ("repair","all"): bridge(args.names)
