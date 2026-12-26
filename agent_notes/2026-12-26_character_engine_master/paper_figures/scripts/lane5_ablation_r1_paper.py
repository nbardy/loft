"""Re-score the saved states, then generate tables, trace data and the R1 plate."""
import csv
import hashlib
import json
import platform
import subprocess
import sys
from pathlib import Path
import numpy as np
import scipy
from directional_flesh_v2 import (CASES,HERE,LANE_B,PARTNER,OUT,BRIDGE,TOL,Domain,Problem,
                                  summary,norm,pair,disk_mesh,save,cone_gap,dental_gap,partner_patches)
from repair import _six

LABELS=dict(A="Penalty", B="Anchor cover", C="Directional volume", D="Volume + contact",
            E="Volume + ring", F="Active projection")
ids=list(LABELS)
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def verify(saved,score):
    assert saved["inverted"]==score["inverted"]
    for k in ("min_J","max_patch_pct","patch_error_pct"):
        assert np.allclose(saved[k],score[k],rtol=0,atol=1e-8), (k,saved[k],score[k])

def table(name,rows):
    with (HERE/name).open("w",newline="") as f:
        out=csv.DictWriter(f,fieldnames=list(rows[0]))
        out.writeheader()
        out.writerows(rows)

def read(path):
    return json.loads(path.read_text())

def latex(summary,rep):
    """A two-column manuscript insert, using booktabs."""
    lines=[r"""% Requires \usepackage{booktabs}.
\begin{table*}[t]
\centering\small
\caption{Lip projection on five identities and three expressions. Inversions count
cells. The other gate columns count passing cases out of 15. Joint uses the
original opening vectors. The projected reference clamps only negative
heights to zero. Contact is evaluated at vertices, centroids and seam pairs.}
\label{tab:r1-ablation}
\begin{tabular}{@{}llrrrrrrrr@{}}
\toprule
 & Method & Inverted & Min.\ $J$ & Volume & Contact & Opening & Joint & Projected & Sweeps \\
\midrule"""]
    for m,r in summary.items():
        steps=(f"{r['min_sweeps']}--{r['max_sweeps']}" if r["min_sweeps"]!=r["max_sweeps"]
               else str(r["max_sweeps"]))
        lines.append(f"{m} & {LABELS[m]} & {r['inverted_tets']:,} & {r['min_J']:.4f} & "
                     f"{r['volume_pass']} & {r['contact_pass']} & {r['opening_pass']} & "
                     f"{r['joint_raw']} & {r['projected_pass']} & {steps} "+r"\\")
    lines.append(r"""\bottomrule
\end{tabular}
\end{table*}

\begin{table}[t]
\centering\small
\caption{Independent Run 6 replay with the original 84 opening pairs.
The contact and opening gates use the partner's definitions.}
\label{tab:r1-bridge}
\begin{tabular}{@{}lrr@{}}
\toprule
 & Input & Repaired \\
\midrule""")
    for label,a,b in [
        ("Inverted cells",rep["before_inversions"],rep["after_inversions"]),
        ("Positive cases",rep["positive_before"],rep["positive_after"]),
        ("Five patch passes",rep["volume_before"],rep["volume_after"]),
        ("Activated region passes",rep["hot_before"],rep["hot_pass"]),
        ("Contact passes",rep["contact_before_pass"],rep["contact_after_pass"]),
        ("Surface flips",rep["surface_flips_before"],rep["surface_flips_after"])]:
        lines.append(f"{label} & {a} & {b} "+r"\\")
    lines.append(r"""\bottomrule
\end{tabular}
\end{table}""")
    (HERE/"tables_r1.tex").write_text("\n".join(lines)+"\n")

def aggregate(rows):
    def values(k): return np.array([r[k] for r in rows])
    positive=values("min_J")>0
    volume=values("max_patch_pct")<1
    contact=values("max_contact_mm")<.15
    raw=values("opening_error_mm")<=1
    projected=values("projected_opening_mm")<=1
    stopped=(values("last_step_mm")<TOL)&(values("max_patch_pct")<1e-7)
    return dict(inverted_tets=values("inverted").sum(),positive_cases=positive.sum(),
                min_J=values("min_J").min(),volume_pass=volume.sum(),max_patch_pct=values("max_patch_pct").max(),
                contact_pass=contact.sum(),max_contact_mm=values("max_contact_mm").max(),
                opening_pass=raw.sum(),mean_opening_mm=values("opening_error_mm").mean(),
                max_opening_mm=values("opening_error_mm").max(),projected_pass=projected.sum(),
                max_projected_mean_mm=values("projected_opening_mm").max(),
                joint_raw=(positive&volume&contact&raw).sum(),joint_projected=(positive&volume&contact&projected).sum(),
                step_and_volume_pass=stopped.sum(),worst_step_mm=values("last_step_mm").max(),
                min_sweeps=values("sweeps").min(),max_sweeps=values("sweeps").max(),
                median_wall_s=np.median(values("wall_s")),
                max_wall_s=values("wall_s").max(),sum_wall_s=values("wall_s").sum())

def interior(problem,x):
    # Separate stress test. Eighth-grid triangle interiors and three edge midpoints.
    tri=problem.surface(x)[problem.b.tri]
    bary=[(i/8,j/8,(8-i-j)/8) for i in range(1,8) for j in range(1,8-i)]
    probes=np.vstack((bary,(1-np.eye(3))*.5))
    p=(probes@tri).reshape(-1,3)
    cusp=cone_gap(p,problem.cones)[0]
    return dict(probes=len(p),tusk_mm=max(0.,-cusp.min()),
                dental_mm=max(0.,-min(dental_gap(q,problem.arches)[0].min()
                                       for q in np.array_split(p,12))))

def span_certificate(p,x,free,f):
    """Test surjectivity of the three patch maps on the aperture kernel."""
    b=p.b
    triad=np.array(f["history"][-1]["directions"])
    mixes=np.array(f["probe_basis"])@triad.T
    mixed=mixes[np.argmax(np.min(abs(mixes),axis=1))]
    S=b.S[:,free].toarray()
    _,sv,V=np.linalg.svd(S,full_matrices=False)
    V=V[sv>sv[0]*1e-11]
    vol,G=_six(x,b.t,True)
    blocks=[]
    for d in triad:
        rows=np.bincount((len(x)*b.patch[:,None]+b.t).ravel(),(G@d).ravel(),
                         minlength=5*len(x)).reshape(5,-1)[:,free]
        blocks.append(rows-(rows@V.T)@V)
    M=np.vstack(blocks)
    M/=norm(M)[:,None]
    sig=np.linalg.svd(M,compute_uv=False)
    rank=int((sig>sig[0]*1e-10).sum())
    # A right inverse is an explicit witness, independent of the motion test.
    W=M.T@np.linalg.inv(M@M.T)
    error=abs(M@W-np.eye(15)).max()
    leak=abs(S@W).max()
    passed=rank==15 and min(abs(mixed))>1e-6 and error<1e-8 and leak<1e-8
    # A separate force diagnostic prevents confusing feasibility with stationarity.
    j=vol/p.ref6
    P=p.v*(5*(j-1)-1/j)/p.ref6
    grad=p.K@x+p.w[:,None]*(x-p.pin)
    for i in range(3):
        grad[:,i]+=np.bincount(b.t.ravel(),(P[:,None]*G[:,:,i]).ravel(),minlength=len(x))
    r=grad[free]@triad.T
    r-=V.T@(V@r)
    L=np.hstack(blocks)
    residual=r.T.ravel()
    residual-=L.T@np.linalg.solve(L@L.T,L@residual)
    return dict(free_nodes=int(free.sum()),seam_rank=len(V),joint_patch_rank=rank,
                normalized_sigma_min=sig[-1],normalized_condition=sig[0]/sig[-1],
                mixed_components=mixed,right_inverse_error=error,seam_leakage=leak,
                spans_equality_tangent=bool(passed),positive_J_slack=bool(j.min()>0),
                strict_sample_slack=bool(f["max_contact_mm"]<.15),
                equality_tangent_force_l2=float(np.linalg.norm(residual)),
                free_force_l2=float(np.linalg.norm(grad[free])))

def lane_b():
    dom=Domain()
    records=[]
    plots=[]
    tab=[]
    traces=[]
    for name,pose in CASES:
        tag=name+"_"+pose
        case=read(OUT/(tag+".json"))
        p=Problem(dom,name,pose)
        with np.load(OUT/(tag+".npz")) as file:
            x=file["x"]
            free=file["free"]
            assert np.array_equal(file["rest"],p.r)
            assert np.array_equal(file["target"],p.aperture)
        # Recompute the certificate from raw float32 template poses in float64.
        raw=np.fromfile(LANE_B/"fixtures"/(tag+".posed"),"<f4").astype(float).reshape(-1,3)
        y=pair(raw[dom.skin],dom.pairs)[:,1]
        bound=sum(max(-.15-float(g),0.) for g in y)/len(y)
        assert abs(case["opening_bound_mm"]-bound)<1e-10
        assert np.array_equal(y,p.aperture[:,1])
        if name.startswith("orc") and pose=="lip_pucker":
            plots.append((name,raw[dom.skin[dom.pairs],0].mean(1),y,pair(p.surface(x),dom.pairs)[:,1]))
        for m,z in zip(ids,p.baselines+[x]):
            v=case["results"][m]
            verify(v,summary(z,p.r,dom.t,dom.patch))
            score=p.score(z,p.contacts(z,0.))
            for k in ("opening_error_mm","projected_opening_mm","max_contact_mm"):
                assert abs(v[k]-score[k])<1e-7,(tag,m,k,v[k],score[k])
            if v["max_contact_mm"]<.15: assert v["opening_error_mm"]>=bound-1e-9
            assert len(v["history"])==v["sweeps"]
            v["pose_rms_mm"]=score["pose_rms_mm"]
            tab.append(dict(case=tag,variant=m,bound_mm=bound,**{k:v[k] for k in
                  ("inverted","min_J","max_patch_pct","max_contact_mm","opening_error_mm",
                   "projected_opening_mm","last_step_mm","sweeps","wall_s","pose_rms_mm")}))
            for h in v["history"]:
                traces.append(dict(case=tag,variant=m,**{k:h.get(k) for k in
                    ("sweep","last_step_mm","min_J","max_patch_pct","max_contact_mm",
                     "opening_error_mm","projected_opening_mm","full_residual_mm","wall_s")}))
        f=case["results"]["F"]
        signed,_=_six(x,dom.t,True)
        f["held_inverted"]=int(((signed<=0)&(~free)[dom.t].all(1)).sum())
        f["span"]=span_certificate(p,x,free,f)
        f["interior_check"]=interior(p,x)
        assert all(s["min_J"]>0 for h in f["history"] for s in h["steps"])
        case["archived_ring_contact"]=read(LANE_B/"scalar"/(tag+".json"))["results"]["ring_contact"]
        case["sha256"]={suffix:sha(LANE_B/"fixtures"/(tag+"."+suffix))
                        for suffix in ("posed","nodes","limits")}
        case["sha256"]["F_nodes_archive"]=sha(OUT/(tag+".npz"))
        print("Verified",tag)
        records.append(case)
    table("cases_r1.csv",tab)
    table("convergence_r1.csv",traces)
    result={m:aggregate([c["results"][m] for c in records]) for m in ids}
    table("ablation_r1.csv",[dict(variant=m,method=LABELS[m],**row) for m,row in result.items()])
    return records,result,plots

def partner():
    from partner_audit import surface_audit
    B,loc,O,T,skin=disk_mesh()
    patches=partner_patches(T)
    np.savez_compressed(HERE/"patch_ids_r1.npz",patch=patches.astype("u1"),
                        mesh_sha256=sha(PARTNER/"lip_flesh.npz"))
    rows=[]
    tab=[]
    for name in ("Human","Elf","Orc 1","Orc 2","Orc 3"):
        for pose in ("pucker 1","snarl 1.5","compress_face 1"):
            tag=name+" "+pose
            r=read(BRIDGE/(tag+".json"))
            with np.load(HERE/"e22"/(tag+".npz")) as a,np.load(BRIDGE/(tag+".npz")) as b:
                t=a["tet"]
                use=np.linalg.det(a["R0"][T[:,1:]]-a["R0"][T[:,:1]])>6e-3
                assert np.array_equal(T[use],t) and np.array_equal(patches[use],b["patch"])
                edge=np.flatnonzero(a["edge"])
                r["edge_released_ids"]=np.intersect1d(edge,r["released_ids"])
                assert len(r["edge_released_ids"])==r["edge_released"]
                verify(r["before"],summary(a["X"],a["R0"],t,b["patch"]))
                verify(r["after"],summary(b["x"],a["R0"],t,b["patch"]))
                assert r["e22_sha256"]==sha(PARTNER/"e22.py")
                assert norm(a["copied"][skin]+B@(b["x"]-a["N1"])-b["flesh"][skin]).max()<1e-9
                u=pair(b["flesh"],a["pairs"])
                assert abs(norm(u-pair(a["flesh"],a["pairs"])).mean()-r["opening_drift_mm"])<1e-9
                assert abs(norm(u-a["target"]).mean()-r["opening_after_mm"])<1e-9
                h=t[a["hot"]]
                ref=np.linalg.det(a["R0"][h[:,1:]]-a["R0"][h[:,:1]]).sum()
                vol=np.linalg.det(b["x"][h[:,1:]]-b["x"][h[:,:1]]).sum()
                assert abs(100*(vol/ref-1)-r["hot_after_pct"])<1e-8
                # Additional dental rows share the protection matrix. Only
                # the independent final measurement uses precisely 84 pairs.
                if r["dental_sample_ids"]:
                    for step in r["history"]:
                        step["protected_row_drift_mm"]=step.pop("opening_drift_mm")
                        step["protected_target_error_mm"]=step.pop("seam_target_error_mm")
                r["partner_samples"]=surface_audit(tag,a,b["flesh"])
                print(tag, r["partner_samples"])
            r["input_sha256"]=sha(HERE/"e22"/(tag+".npz"))
            r["output_sha256"]=sha(BRIDGE/(tag+".npz"))
            rows.append(r)
            tab.append(dict(case=tag,tets=r["tets"],initial_inversions=r["before"]["inverted"],
                      repaired_inversions=r["after"]["inverted"],min_J=r["after"]["min_J"],
                      contact_before_mm=r["partner_samples"]["before"]["max_mm"],
                      contact_after_mm=r["partner_samples"]["after"]["max_mm"],
                      surface_flips_before=r["partner_samples"]["before"]["surface_flips"],
                      surface_flips_after=r["partner_samples"]["after"]["surface_flips"],
                      peak_skin_motion_mm=r["peak_skin_motion_mm"],
                      patch_before_pct=r["before"]["max_patch_pct"],patch_after_pct=r["after"]["max_patch_pct"],
                      **{k:r[k] for k in ("opening_before_mm","opening_after_mm","opening_drift_mm",
                      "released","edge_released","wall_s","e22_wall_s","hot_before_pct","hot_after_pct")}))
    table("repair_r1.csv",tab)
    def values(k): return np.array([r[k] for r in tab])
    agg=dict(cases=len(tab),before_inversions=values("initial_inversions").sum(),
             positive_before=(values("initial_inversions")==0).sum(),
             positive_after=(values("repaired_inversions")==0).sum(),
             volume_before=(values("patch_before_pct")<1.).sum(),
             volume_after=(values("patch_after_pct")<1.).sum(),
             hot_before=(abs(values("hot_before_pct"))<1.).sum(),
             after_inversions=values("repaired_inversions").sum(),min_J=values("min_J").min(),
             max_patch_pct=values("patch_after_pct").max(),max_opening_mm=values("opening_after_mm").max(),
             max_drift_mm=values("opening_drift_mm").max(),opening_pass=(values("opening_after_mm")<=.5).sum(),
             drift_pass=(values("opening_drift_mm")<=.5).sum(),hot_pass=(abs(values("hot_after_pct"))<1.).sum(),
             contact_before_pass=(values("contact_before_mm")<.15).sum(),
             contact_after_pass=(values("contact_after_mm")<.15).sum(),
             max_contact_after_mm=values("contact_after_mm").max(),
             surface_flips_before=values("surface_flips_before").sum(),
             surface_flips_after=values("surface_flips_after").sum(),
             peak_skin_motion_mm=values("peak_skin_motion_mm").max(),
             max_hot_pct=abs(values("hot_after_pct")).max(),releases=values("released").sum(),
             edge_releases=values("edge_released").sum(),median_wall_s=np.median(values("wall_s")),
             max_wall_s=values("wall_s").max(),archive_max_mm=max(r["archive_max_mm"] for r in rows))
    return rows,agg

def main():
    rows,summary_table,curves=lane_b()
    partners,rep=partner()
    impossible=[c["case"] for c in rows if c["opening_bound_mm"]>=1.]
    assert len(impossible)==3
    F=[r["results"]["F"] for r in rows]
    stats=dict(converged=sum(r["converged"] for r in F),
               tangent_span_pass=sum(r["span"]["spans_equality_tangent"] for r in F),
               normalized_sigma_min=min(r["span"]["normalized_sigma_min"] for r in F),
               max_right_inverse_error=max(r["span"]["right_inverse_error"] for r in F),
               max_probe_mm=max(r["probe_max_step_mm"] for r in F),
               max_residual_mm=max(r["full_residual_mm"] for r in F),
               max_affine_error=max(r["max_affine_error"] for r in F),
               extra_releases=sum(len(r["extra_contact_releases"]) for r in F),
               min_accepted_J=min(s["min_J"] for r in F for h in r["history"] for s in h["steps"]),
               dense_sample_pass=sum(max(r["interior_check"][k] for k in ("tusk_mm","dental_mm"))<.15
                                     and r["max_contact_mm"]<.15 for r in F),
               worst_interior_mm=max(max(r["interior_check"][k] for k in ("tusk_mm","dental_mm")) for r in F),
               extrapolated_steps=sum(s["alpha"]>1+1e-8 for r in F for h in r["history"] for s in h["steps"]))
    metrics=dict(benchmark=dict(nodes=1439,tets=5338,skin=754,pairs=51,units="mm",patches=5,
                        target="raw Lane B 3D pair vectors",secondary="clip only negative target heights to zero",
                        contact="dental, round-cone and pair samples; triangle stress check separate",
                        residual="max nodal motion per complete sweep",max_step_mm_exclusive=.003,
                        max_relative_volume_exclusive=1e-9,
                        F_convergence="motion and volume plus max projected vector error, penetration and new triad probe <0.003 mm",
                        F_scope="one active elastic predictor then positional projection, not quasistatic equilibrium",
                        gates=dict(min_J_exclusive=0,volume_pct_exclusive=1,contact_mm_exclusive=.15,
                        raw_opening_mm_inclusive=1,required_cases=14,sweeps_inclusive=25)),
                 proof=dict(incompatible=impossible,joint_ceiling=15-len(impossible),marginal_sum_ceiling=30-len(impossible),
                          lower_bound="mean(max(-0.15 - target_y,0)) per case given contact <0.15 mm"),
                 environment=dict(cpu=platform.machine(),os=platform.platform(),python=sys.version,numpy=np.__version__,
                                  scipy=scipy.__version__,node=subprocess.check_output(["node","--version"],text=True).strip(),
                                  timing="perf_counter or performance.now; one CPU core, shared host, includes per-sweep diagnostics. A-E setup separate, C-F reuse B and its seed. F includes model setup and probe. Repair excludes e22 and scoring."),
                 inputs={path.name:sha(path) for path in (LANE_B/"teacher/domain.npz",LANE_B/"replay.mjs",
                         PARTNER/"lip_flesh.npz",PARTNER/"lip_pairs.npz",PARTNER/"e22.py",PARTNER/"e20.py")},
                 variants=LABELS,summary=summary_table,projection=stats,cases=rows,
                 repair=dict(benchmark="e22 Run 6, partner retained cells and own pair target, mm",
                             summary=rep,cases=partners))
    save(HERE/"metrics_r1.json",metrics)
    latex(summary_table,rep)
    print(json.dumps(json.loads((HERE/"metrics_r1.json").read_text())["projection"]))
    print(rep)
    from figure import draw
    draw(metrics,curves)
if __name__=="__main__":
    main()
