"""Recreate Cook 01 geometry, pack half exchange, certify, score actual WGSL lowering."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from numpy.linalg import solve
from wgsl_cpu import evaluate

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
TABLES = HERE/'tables'
SCRIPTS = ROOT/'agent_notes/2026-12-26_frontier_theory_session/scripts'
sys.path.insert(0,str(SCRIPTS))
import cook_01_cavity_operator as cook
from cook_01_cavity_operator import largest, pp, stats

TRI = np.triu_indices(8,1)
LIMIT = 2.5
TOL = 1e-9  # pp, numerical audit tolerance only
STEPS = 6
GROUP = ['coarse','half_drift','shader_vs_half','shader_vs_coarse','shader_vs_fine',
         'best_blind','mixed','scalar','single','cook_bound','half_bound','shader_bound',
         'drift_bound','identity_error','entry_excess','half_entry_excess','relative_white']
FIELD = ['flat_vs_fine','Delta_intra','original_coarse','shader_vs_fine','via_sum',
         'direct','certified','entry_excess','intra_excess','max_deviation','rms_deviation']
PAINTS = ('arithmetic','harmonic')


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def project(A,Q,Z):
    """Nearest feasible f16 areas at fixed nearest f16 inter-group/port exchanges."""
    raw = np.r_[Q[TRI],Z.ravel(),A].astype('<f2')
    if not np.isfinite(raw).all() or raw.min()<0:
        raise ValueError('invalid half-precision scale')
    # Every half is an integer multiple of 2^-24. The additions here are
    # exact in binary64. Clip the *area lattice*, never a decoded diagonal.
    g = np.zeros((8,8))
    g[TRI] = raw[:28]
    g += g.T.copy()
    z = raw[28:60].astype(float).reshape(8,4)
    degree = g.sum(1)+z.sum(1)
    floor = degree.astype('<f2')
    low = floor.astype(float)<degree
    floor[low] = np.nextafter(floor[low],np.float16(np.inf))
    raw[60:] = np.maximum(raw[60:],floor)
    a = raw[60:].astype(float)
    if not np.isfinite(a).all() or a.min()<=0:
        raise ValueError('no positive finite area at this scale')
    np.fill_diagonal(g,a-degree)
    assert g.min()>=0 and np.array_equal(g.sum(1)+z.sum(1),a)
    # Reject a graph disconnected from all ports by underflow.
    reached = z.sum(1)>0
    for _ in range(7):
        reached |= (g[:,reached]>0).any(1)
    if not reached.all() or (z.sum(0)==0).any():
        raise ValueError('half underflow disconnected the cavity or erased a port')
    assert raw.nbytes==136
    return raw.view('<u4'),a,g,z


def box(diag):
    """PSD defect with diagonal <= diag has these entrywise absolute bounds."""
    d = np.maximum(diag,0.)
    return np.sqrt(np.outer(d,d))


def reduced_certificate(a,G,B,P,A,Q,Z,W):
    # Cook's baked 20x20 Gram. This payload lives only at the authoring site.
    D = np.column_stack((B,(np.diag(a)-G)@P,a[:,None]*P))
    K = D.T@W@D

    def bound(r,Y):
        C = np.vstack((np.eye(4),-Y,-(1/r-1)[:,None]*Y))
        return box(np.diag(C.T@K@C))
    return bound


def enclosure(a,G,B,W,rho,X):
    """Fine S is in [center-radius,center+radius], no fine paint solve."""
    # Six sweeps are only for sharpness. The proof works for any X.
    for _ in range(STEPS):
        X = (rho/a)[:,None]*(B+G@X)
    R = B+G@X-(a/rho)[:,None]*X
    lower = B.T@X+X.T@R
    lower = (lower+lower.T)/2
    e = np.maximum(0., np.sum(R*(W@R),axis=0))
    # H >= diag(escape + absorption). This bound improves on the white
    # inverse for highly absorptive patches. Use the actual row slack.
    slack = a/rho-G.sum(1)
    if slack.min()>0:
        e = np.minimum(e,np.sum(R**2/slack[:,None],axis=0))
    rad = box(e)
    np.fill_diagonal(rad,e/2)
    return lower+np.diag(e/2),rad,X,np.abs(W)@np.abs(R)


def variation(a,G,B,W,rho,flat,X0):
    """Signed enclosure difference plus a vanishing resolvent bound."""
    c0,u0,x0,e0 = enclosure(a,G,B,W,flat,X0)
    c,u,x,e = enclosure(a,G,B,W,rho,X0)
    diff = abs(c-c0)+u+u0
    # H(rho)^-1 <= H(1)^-1 entrywise by the M-matrix comparison principle.
    # Exact signed D is critical for opposite pigment shifts within a group.
    d = a*(1/flat-1/rho)
    v = abs(x0.T@(d[:,None]*x))
    v += e0.T@(abs(d)[:,None]*(abs(x)+e)) + abs(x0).T@(abs(d)[:,None]*e)
    return np.minimum(diff,v),c,u


def group_edits(a,G,B,P,A,Q,Z,aq,gq,zq,edits,outputs,bound):
    w = B.sum(0)
    rows,returns = [],[]
    for r,sh in zip(edits,outputs):
        rho = P@r
        S = B.T@solve(np.diag(a/rho)-G,B)
        H = np.diag(A/r)-Q
        Hq = np.diag(aq/r)-gq
        Y,Yq = solve(H,Z),solve(Hq,zq)
        Sc,Sq = Z.T@Y,zq.T@Yq
        dz = zq-Z
        # Exact reduced perturbation identity. Preserve cancellations of
        # the two port terms with the operator term before taking abs().
        shift = dz.T@Yq+Y.T@dz-Y.T@(Hq-H)@Yq
        old = bound(r,Y)
        # Positive semidefinite compression error has a one-sided diagonal.
        # Intersect [0,M_ii] with the signed shifts by bounding both endpoints.
        def total(change):
            m = old+abs(change)
            np.fill_diagonal(m,np.maximum(abs(change.diagonal()),abs((old-change).diagonal())))
            return m
        hcert = total(shift)
        cert = total(shift+(sh-Sq))
        wm,kc,one,_,_ = cook.blind(a,B.sum(1),B,rho,w)
        e1,e2 = pp(S-wm,w),pp(S-kc,w)
        blind = wm if e1<=e2 else kc
        rows.append([pp(S-Sc,w),pp(Sq-Sc,w),pp(sh-Sq,w),pp(sh-Sc,w),pp(sh-S,w),
                     min(e1,e2),e1,e2,pp(S-one,w),pp(old,w),pp(hcert,w),pp(cert,w),
                     pp(abs(shift),w),pp(Sq-Sc-shift,w),
                     np.max(100*(abs(S-sh)-cert)/w[:,None]),
                     np.max(100*(abs(S-Sq)-hcert)/w[:,None]),
                     largest(sh.sum(1)/w-1) if np.all(r==1) else 0.])
        # Percent of incoming uniform power returned, and the flat-area reference.
        returns.append([100*(a@rho/a.sum()),*[100*M.sum()/w.sum() for M in (S,sh,blind,wm,kc,one)]])
    return np.array(rows),np.array(returns)


def stress(a,G,B,P,A,Q,Z,W,rhos,edits,outputs,bound):
    w = B.sum(0)
    rows = []
    for rho,r,sh in zip(rhos,edits,outputs):
        flat = P@r
        Y = solve(np.diag(A/r)-Q,Z)
        Sc = Z.T@Y
        intra,c,u = variation(a,G,B,W,rho,flat,P@Y)
        additive = intra+bound(r,Y)+abs(sh-Sc)
        direct = abs(c-sh)+u
        cert = np.minimum(additive,direct)
        # The two fine solves below are scorer-only. The bound above never
        # uses the edited fine solution or its output error.
        S = B.T@solve(np.diag(a/rho)-G,B)
        S0 = B.T@solve(np.diag(a/flat)-G,B)
        rows.append([pp(S-S0,w),pp(intra,w),pp(S-Sc,w),pp(S-sh,w),pp(additive,w),
                     pp(direct,w),pp(cert,w),np.max(100*(abs(S-sh)-cert)/w[:,None]),
                     np.max(100*(abs(S-S0)-intra)/w[:,None]),
                     largest(rho-flat),np.sqrt(a@(rho-flat)**2/a.sum())])
    return np.array(rows)


def score(c,j,ref,keys):
    a,G,B,coords,info,_ = cook.geometry(c,j)
    assert (ref['family'],ref['case'],ref['seed'])==(cook.CLASSES[c],j,cook.SEED+25*c+j)
    assert info['facets']==ref['facets'] and largest(B.sum(0)-ref['ports'])<1e-12
    P = np.eye(8)[ref['group']]
    A,Q,Z = P.T@a,P.T@G@P,P.T@B
    _,old,_ = cook.quantize(A,Q,Z)
    packed,aq,gq,zq = project(A,Q,Z)
    W = solve(np.diag(a)-G,np.eye(len(a)))
    assert W.min()>-1e-12
    bound = reduced_certificate(a,G,B,P,A,Q,Z,W)
    rhos = np.array(list(cook.continuous(coords)))
    base = np.array(cook.paints(coords,a,P,ref['seed']))
    arithmetic = ((rhos*a)@P)/A
    harmonic = A/((a/rhos)@P)
    edits = np.vstack([base,arithmetic,harmonic])
    payload = np.tile(packed,(len(edits),1))
    shader = evaluate(payload,edits)
    assert np.array_equal(shader,shader.transpose(0,2,1)) and shader.min()>=0
    assert np.array_equal(shader,evaluate(payload,edits))
    result = shader.astype(float)
    group,returns = group_edits(a,G,B,P,A,Q,Z,aq,gq,zq,base,result[:64],bound)
    extra = np.array([stress(a,G,B,P,A,Q,Z,W,rhos,r,out,bound)
                      for r,out in ((arithmetic,result[64:72]),(harmonic,result[72:]))])
    saved = np.array(ref['scores'])
    original_diff = max(largest(group[:,GROUP.index(k)]-saved[:,keys.index(prev)])
                        for k,prev in [('coarse','error'),('best_blind','best'),('cook_bound','bound')])
    stress_diff = largest(extra[::-1,:,FIELD.index('original_coarse')].T-np.array(ref['stress']))
    white = zq.T@solve(np.diag(aq)-gq,zq)
    w,wq = B.sum(0),zq.sum(0)
    check = dict(family=ref['family'],case=j,dim=info['dimension'],seed=ref['seed'],
                 defect_before=int((old.diagonal()<0).sum()),defect_after=int((gq.diagonal()<0).sum()),
                 old_min=float(old.diagonal().min()),new_min=float(gq.diagonal().min()),
                 area_raises=int(sum(aq>A.astype('<f2').astype(float))),
                 area_shift=largest(aq-A),row=largest(gq.sum(1)+zq.sum(1)-aq),
                 white_half_decoded=largest(white.sum(1)-wq),white_half_original=largest(white.sum(1)-w),
                 white_shader_decoded=largest(result[0].sum(1)-wq),white_shader_original=largest(result[0].sum(1)-w),
                 white_shader_relative_decoded=largest(result[0].sum(1)/wq-1),
                 white_shader_relative_original=largest(result[0].sum(1)/w-1),
                 cook_replay_max_pp=original_diff,continuous_replay_max_pp=stress_diff)
    return (packed,group,extra,returns,check,np.stack([old.diagonal(),gq.diagonal()]),
            edits,shader,w,wq)


def group_summary(data):
    x = dict(zip(GROUP,data.reshape(-1,len(GROUP)).T))
    result = {name:stats(v) for name,v in x.items()}
    result.update(n=len(x['coarse']),passes=int(sum(x['shader_vs_fine']<=LIMIT)),
                  within_005=int(sum(x['shader_vs_coarse']<.05)),
                  certified=int(sum(x['shader_bound']<=LIMIT)),half_certified=int(sum(x['half_bound']<=LIMIT)),
                  violations=int(sum(x['entry_excess']>TOL)),half_violations=int(sum(x['half_entry_excess']>TOL)),
                  false_accepts=int(sum((x['shader_vs_fine']>LIMIT)&(x['shader_bound']<=LIMIT))))
    result['gain']={q:result['best_blind'][q]/result['shader_vs_fine'][q] for q in ('mean','p95')}
    return result


def continuous_summary(data):
    x = dict(zip(FIELD,data.reshape(-1,len(FIELD)).T))
    result = {name:stats(v) for name,v in x.items()}
    result.update(n=len(x['certified']),passes=int(sum(x['shader_vs_fine']<=LIMIT)),
                  original_passes=int(sum(x['original_coarse']<=LIMIT)),certified_count=int(sum(x['certified']<=LIMIT)),
                  additive_count=int(sum(x['via_sum']<=LIMIT)),violations=int(sum(x['entry_excess']>TOL)),
                  intra_violations=int(sum(x['intra_excess']>TOL)),
                  false_accepts=int(sum((x['shader_vs_fine']>LIMIT)&(x['certified']<=LIMIT))))
    result['intra_ratio']=stats(x['Delta_intra']/x['flat_vs_fine'])
    return result


def main():
    path = SCRIPTS/'cook_01_results.json'
    saved = json.loads(path.read_text())
    assert saved['fields']==list(cook.FIELDS) and saved['stress_fields']==['harmonic','arithmetic']
    assert len(saved['geometries'])==100
    # Trigger compilation before the geometry passes; no hand-transcribed math.
    results = []
    for i,ref in enumerate(saved['geometries']):
        results.append(score(*divmod(i,25),ref,saved['fields']))
        if i%10==9:
            print(f'{i+1} of 100 geometries scored')
    packed,group,fields,returns,info,diags,edits,shader,w,wq = map(np.array,zip(*results))
    assert group.shape==(100,64,len(GROUP)) and fields.shape==(100,2,8,len(FIELD))
    assert np.isfinite(group).all() and np.isfinite(fields).all()
    assert packed.dtype==np.dtype('<u4') and packed.nbytes==13600
    info = info.tolist()
    maxima = {k:max(g[k] for g in info) for k in list(info[0])[8:]}
    projection = dict(rows=800,negative_before=int((diags[:,0]<0).sum()),
                      negative_after=int((diags[:,1]<0).sum()),min_before=float(diags[:,0].min()),
                      min_after=float(diags[:,1].min()),areas_raised=sum(g['area_raises'] for g in info),
                      zero_after=int((diags[:,1]==0).sum()),maxima=maxima)
    summary = group_summary(group)
    families = {}
    for c,name in enumerate(cook.CLASSES):
        ix = slice(25*c,25*c+25)
        family = group_summary(group[ix])
        # Cook edits 21..23 are the short/mid/long bands of the same skin paint.
        # Show the middle band across all profiles, with a blind *transfer* winner.
        family['edit_22_return_percent'] = dict(zip(
            ['flat','fine','shader','better_blind','well_mixed','scalar','single'],
            map(float,returns[ix,22].mean(0))))
        families[name] = family
    variation_stats = {name:continuous_summary(fields[:,i]) for i,name in enumerate(PAINTS)}
    wgsl = HERE/'micro_cavity_136b.wgsl'
    check = json.loads(subprocess.check_output([str(ROOT/'target/lab/loft'),'wgsl-check','--forbid-holes',
                                               '--json',str(wgsl)],cwd=ROOT))
    assert check['ok'] and check['checked']==1
    (TABLES/'wgsl_check.json').write_text(json.dumps(check,indent=2)+'\n')
    packed.tofile(TABLES/'cavities_136b.bin')
    np.savez_compressed(TABLES/'case_scores.npz',group=group,group_columns=GROUP,
        continuous=fields,continuous_columns=FIELD,paints=PAINTS,diagonal_before_after=diags,
        returned_percent=returns,return_columns=['flat','fine','shader','better_blind','well_mixed','scalar','single'],
        rho=edits,shader_S=shader,w=w,decoded_w=wq)
    (TABLES/'geometry_audit.json').write_text(json.dumps(info,separators=(',',':'),allow_nan=False)+'\n')
    tool = dict(naga=subprocess.check_output(['naga','--version'],text=True).strip(),
                clang=subprocess.check_output(['clang++','--version'],text=True).splitlines()[0],
                backend='Naga WGSL to MSL translated body compiled as strict CPU C++20, no GPU',
                numpy=np.__version__,wgsl_check=check,repeat_bitwise=True)
    gates = dict(replay=max(maxima['cook_replay_max_pp'],maxima['continuous_replay_max_pp'])<1e-7,
        reproduce_negatives=projection['negative_before']==212,nonnegative=projection['negative_after']==0,
        conservation=maxima['row']==0,
        furnace_absolute=max(maxima[k] for k in ('white_shader_original','white_half_original',
            'white_shader_decoded','white_half_decoded'))<1e-4,
        shader_parity=summary['within_005']==6400,identity=summary['identity_error']['max']<TOL,
        certified=summary['violations']==summary['half_violations']==summary['false_accepts']==0,
        continuous=all(g['intra_violations']==g['violations']==g['false_accepts']==0 for g in variation_stats.values()))
    files = [path,Path(cook.__file__),wgsl,HERE/'micro_cavity_136b.metal',HERE/'wgsl_cpu.cpp',
             HERE/'wgsl_cpu.py',TABLES/'cavities_136b.bin']
    out = dict(precision=tool,inputs={p.name:sha(p) for p in files},bytes_per_cavity=136,
               numerical_tolerance_pp=TOL,screen_pp=LIMIT,steps=STEPS,projection=projection,
               groupwise=summary,continuous=variation_stats,families=families,gates=gates)
    (TABLES/'cavity_metrics.json').write_text(json.dumps(out,indent=2,allow_nan=False)+'\n')
    print(json.dumps(dict(projection=projection,groupwise=summary,continuous=variation_stats,gates=gates),indent=2))
    assert all(gates.values()), gates


if __name__ == '__main__':
    main()
