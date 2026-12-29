"""Check the moving jaw and the contents of the aperture in Salt Maw."""
import numpy as np

from crossing import read
from sweep import warm


def shallow_crossings(folder):
    with warm(folder, "tools/loft-verify/salt_maw/contact.loft", "32x16") as port:
        hits = read(port, "Contacts", t=0.)
        clipped = read(port, "Coverage", t=0.).reshape(3, 4)
    expected = [[2., .25, .125, 0.], [1., .50, .125, 3.], [1., .75, .125, 3.]]
    if not np.array_equal(clipped, expected):
        raise AssertionError(f"Partial triangle or shadow mismatch {clipped}")
    # The tapered edge grows at 0.1 m/interval. Project the particle
    # onto its outer normal to predict the side contact independently.
    t,h = hits[4:6]
    normal = np.sqrt(1.-(.1*t)**2)
    # Solve gravity against the translating tip independently. The
    # earlier of two roots matters for a moving obstacle.
    sag = 9.81/(8*144)
    entry = .5*(1-np.sqrt(1-.007/sag))
    returning = 12*(.1+np.sqrt(.1**2+2*9.81*.00002))/9.81
    return (np.allclose(hits[:4], 1./30, atol=.0001) and hits[6]>1
            and hits[8]>1 and abs(hits[10]-entry)<.0001 and hits[11]>.9999
            and abs(hits[12]-returning)<.0001 and abs(hits[13]-.5)<.0001 and hits[14]>1
            and 0 < t < 1 and abs(.2*(1-t)*normal-.05*(1+t))<.00006
            and abs(h-.5-.1*t*.2*(1-t)/normal)<.0001)



def at_tip(stroke, reach, cover, depth, roof):
    """Independently compute the sensor location and its **previous** load."""
    s = stroke[:, 4] + .47*reach
    a = np.arctan(stroke[:, 0])
    d = np.minimum(-s, np.maximum(0, 1.155-a)/.037)
    x = stroke[:, 18] + (np.sin(a)-np.sin(a+.037*d))/.037 + (s+d)*np.cos(a+.037*d)
    cell = (x+27)/.72 + 31.5
    enabled = (s < 0) & (cell > -1) & (cell < 64)
    ticks = np.maximum(np.arange(len(s))-1, 0) * 2
    if roof is not None:
        # Integrate cell loads in float64, using the previous uncoupled
        # state. Reading the corrected bed would introduce a causal loop.
        active = (s < 0) & (depth > 0) & (ticks > 0)
        t = np.minimum(144, ticks[active])
        over = depth[active, None, None]
        dx = .72*(np.arange(64)-31.5)-27.-x[active, None, None]
        dz = .72*(np.arange(48)-23.5)[:, None]
        h = np.sqrt(1.44+.691375*over**2)
        weights = (.72**2*1.5/np.pi)*h**3/(h*h+dx*dx+dz*dz)**2.5
        # Across a gap only the remaining lower slab is load-bearing.
        change = np.maximum(-over, np.where(roof[t,...,1] > 0,
            np.minimum(cover[t,...,0], roof[t,...,0]-4.2), cover[t,...,0]))
        prediction = np.zeros_like(s)
        prediction[active] = np.maximum(-depth[active], (change*weights).sum(axis=(1,2)))
        return prediction
    i = np.clip(np.floor(cell).astype(int), -1, 63)
    delta = cover[np.minimum(144,ticks), 23:25, :, 0].mean(axis=1)
    delta = np.pad(delta, ((0,0),(1,1)))
    row = np.arange(len(s))
    prediction = delta[row, i+1] + (cell-i)*(delta[row, i+2]-delta[row, i+1])
    return np.where(enabled, prediction, 0.)


def measure(port, live):
    """Measure a matched zero-coupling control, the solved scene and a tooth removal."""
    t = 1.25 + 28.5/24
    def table(name, settings=live, time=t):
        return read(port, name, t=time, live=settings).reshape(-1, 4)

    off = live | {"bite_response": 0}
    control = table("Crossing", off).reshape(313, 32).astype(float)
    predicted = table("Breach", off).reshape(145, 48, 64, 4).astype(float)
    moving = (live.get("swept_bite", 0) > .5 and live.get("lift_depth_m", 0) > 0
              and live["drawdown"] > 0 and live.get("action", 7) > 6.5)
    roof = table("Roof", off).reshape(145, 48, 64, 4).astype(float) if moving else None
    mask0 = read(port, "BedCut", live=off, t=t)
    first = table("BiteLoad").astype(float)
    x = table("Crossing").reshape(313, 32)
    bed = table("Breach")
    load = at_tip(control, live["reach"], predicted, first[:, 0], roof)
    h = first[:, 0] + first[:, 1]*live["bite_response"]*live["drawdown"]
    u = np.clip(h/live["roof_depth_m"], 0., 1.)
    relief = live["jaw_relief"]*live["drawdown"]*(1-u*u*(3-2*u))
    free = np.clip((control[:, 4]+8.)/21., 0., 1.)
    free = free*free*(3-2*free)
    check = np.where(first[:, 0] > 0., free+relief*(1-free), control[:, 6])
    error = np.max(abs(check-x[:, 6]))
    gain = first[:, 3]-first[:, 2]
    results = dict(peak_extra_gape=float(gain.max()), peak_response_tick=int(gain.argmax()),
                   extra_reach_m=float(.53*live["reach"]*gain.max()),
                   max_sensor_error_m=float(np.max(abs(load-first[:, 1]))),
                   max_gape_error=float(error),
                   reference_intake_m3=float(predicted[-1,:,:,3].sum()*.72**2))
    checks = {
        "completed cover drives next stroke": results["max_sensor_error_m"] < .0002,
        "load transfer to jaw": error < 2.e-6 and gain.max() > .01,
        "control and solved jaw agree with receipt": np.array_equal(first[:, 2], control[:, 6])
            and np.array_equal(first[:, 3], x[:, 6]),
        "same crossing except opening": np.array_equal(np.delete(x, 6, axis=1),
                                                        np.delete(control, 6, axis=1)),
        "unchanged closure": not gain[control[:,4] >= 13].any(),
        "sand changes with jaw": not np.array_equal(predicted.ravel(), bed.ravel()),
    }
    # Five chart sections per tooth coincide with every second rendered
    # ring. Check actual world positions before trusting a count of hits.
    path = table("ToothPath").reshape(81,144,5,4)
    errors = []
    for tick in [24, 28, 31]:
        nodes = read(port, "Shell", t=tick/12).reshape(-1,8)[139057:150721]
        sections = nodes.reshape(144, 9, 9, 8)[:, ::2, :, :3]
        centre = .5*(sections[:,:,2]+sections[:,:,6])
        errors.append(np.max(np.linalg.norm(centre-path[tick,:,:,:3], axis=-1)))
    results["max_fang_offset_m"] = float(max(errors))
    checks["collision follows rendered enamel"] = max(errors)<.01
    # The most recent impact of either endpoint is stored per strand.
    # Count occupied slots, never sum these as independent particles.
    hits = table("ToothHits")
    motes = table("CrumbMotes").reshape(-1,8)[:len(hits)]
    mask = read(port,"BedCut",t=t)
    caught = hits[:,0]>0
    live_hit = caught & (motes[:,3]>0)
    results.update(strands_with_hit=int(caught.sum()), emitting_hit_strands=int(live_hit.sum()),
                   fangs_touched=len(np.unique(hits[caught,0])), inside_vertices=int((mask<0).sum()))
    checks["aperture excludes ground"] = mask0.min()>0 and (mask<0).sum()>100
    checks["moving fangs intercept visible packets"] = live_hit.sum()>100
    checks["normal restitution in tooth frame"] = (
        caught.any() and (hits[caught,2]>0).all() and (hits[caught,1]<=t).all()
        and np.allclose(hits[caught,3], .075*hits[caught,2], atol=1.e-5))
    area = read(port, "ColumnArea", "<u4", t=t).reshape(128, -1).astype(float)/65536
    depth = read(port, "SandDepth", t=t).reshape(128, -1)
    error = abs(depth-(np.cumsum(area,axis=0)-.5*area)).max()
    results.update(stream_peak_tau=float(depth.max()), max_depth_error=float(error))
    checks["light integrates to slab centre"] = error<.0002 and depth.max()>.1
    # Reproject the exposed strands independently. Integrating a
    # duplicated area buffer would also give the right prefix sum.
    active = motes[motes[:,3]>0].astype(float)
    if live.get("release_gap_m", 0) > 0 and moving and live["bite_response"] >= 1:
        # The supported sheet still owns this mass. Its projected light
        # must nevertheless be included in the same column operator.
        cap = table("AirGrains").reshape(-1,8)[147456:]
        cap = cap[(cap[:,3]>0) & (cap[:,7]<0)].astype(float)
        active = np.concatenate((active, cap))
        results["overhang_particles"] = len(cap)
    sun, alt = live["sun"], live["altitude"]
    key = np.array([np.cos(sun)*np.cos(alt), np.sin(alt), -np.sin(sun)*np.cos(alt)])
    side = np.cross([0,1,0], key)
    side /= np.linalg.norm(side)
    axes = np.array([side, np.cross(key,side), -key])
    centre = [-27, live["jump.height_m"]-4, 0]
    factor = 14.6*live["opacity"]*live["dust"]*live["ejecta"]*live["grain_depth"]/1.34
    quanta = np.rint(262144*active[:,3]*factor)
    expected = 0.
    for f in (.125,.375,.625,.875):
        grid = 63.5+4*(active[:,:3]-f*active[:,4:7]-centre) @ axes.T
        expected += quanta[((grid>=0)&(grid<127)).all(axis=1)].sum()
    error = abs(area.sum()*65536-expected)/max(1.,expected)
    results["stream_projection_error"] = float(error)
    checks["grains attenuate sun once"] = expected>0 and error < 2.e-4
    bare = live | {"fang_m":0}
    no_hits = table("ToothHits", bare)
    free = table("CrumbMotes", bare).reshape(-1,8)[:len(hits)]
    same = table("Breach", bare)
    delta = free[:,:3]-motes[:,:3]
    other = delta-free[:,4:7]+motes[:,4:7]
    distance = np.maximum(np.linalg.norm(delta,axis=1), np.linalg.norm(other,axis=1))
    results["deflected_strands"] = int((live_hit & (distance>.01)).sum())
    checks["removing fangs changes flight only"] = (
        not no_hits.any() and np.array_equal(bed,same) and results["deflected_strands"]>50)
    checks["no tooth history after exit"] = not table("ToothHits",time=11.).any()
    checks["frame independent contact"] = (np.array_equal(hits,table("ToothHits"))
        and np.array_equal(motes,table("CrumbMotes").reshape(-1,8)[:len(hits)]))
    if moving:
        # A moving contact used to cross onto a different trajectory
        # between shutter endpoints around tick 61.5.
        a = table("CrumbMotes", live | {"shutter": 46/8640}, 1.25+31.5/24).reshape(-1,8)[:len(hits)]
        span = np.linalg.norm(a[a[:,3]>0,4:7], axis=1)
        results["longest_opening_chord_m"] = float(span.max(initial=0.))
        checks["same release at both shutter ends"] = len(span)>0 and span.max()<.6
    return results, checks
