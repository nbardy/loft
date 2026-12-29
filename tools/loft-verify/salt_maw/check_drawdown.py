"""Check the coupled loose cover and the two vents against the working simulation.

Called from check_undercurrent.py. Volume is per cell in AirIssue and a column
height in Breach. A total-only check can miss both stale frames and double
spending at the earlier opening, so check every tick and every face.
"""
import numpy as np

from crossing import read


def _brush(tips, k, sites, y):
    a, b = tips[max(k-1, 0)//2], tips[(k+1)//2]
    crown = (a+b)*.5 if k % 2 else b
    axis = 12*(b-a)
    z, x = np.nonzero(sites)
    points = np.column_stack((.72*(x-31.5)-27, y, .72*(z-23.5)))
    # Independently reject every donor outside the swept bounds.
    near = ((points >= crown.min(0)-1.44) & (points <= crown.max(0)+1.44)).all(axis=1)
    d = points[near, None, :]-crown
    r = np.linalg.norm(d, axis=-1)
    shape = np.maximum(0., 1-(r/1.44)**2)
    score = (axis*d).sum(axis=2)/r.clip(min=.36)
    hit = np.zeros(len(points))
    hit[near] = (shape*score).max(axis=1).clip(min=0.)
    return hit


def _angular_bounds(ticks, jet, support, issue, frame, tips, lo, hi):
    # Each site contributes to eight sector centres. Keep distances
    # unwrapped across the seam and fold only the ledger indices.
    z, x = np.indices((48, 64))
    theta = 63.5 + 10.18591636*np.arctan2(
        .72*(z-23.5), -27 + .72*(x-31.5) - float(frame[8, 0]) + 1e-6)
    area_per_volume, _, depth, _ = frame[17].astype(float)
    lower = upper = 0.
    for row, k in enumerate(ticks - 1):
        bank = jet[k, ..., 3] > 0
        direct = np.zeros(bank.shape)
        direct[bank] = _brush(tips, k, bank, jet[k, bank, 2])
        load = np.maximum(support[k, ..., 2], .5*direct**2)
        sites = bank & (load > 0)
        angle = theta[sites, None]
        j = np.floor(angle).astype(int) + np.arange(-3, 5)
        s = .5 * np.abs(angle - j)
        psi = np.where(s < 1, 1/3 + s*s*(-.5 + .25*s), (2-s)**3/12)
        j %= 64
        erosion = support[k, sites, 3].astype(float)
        gain = (load[sites]/(9.81*depth)).clip(1., 64.)
        hit = -np.expm1(-direct[sites]/(24*.72))
        mobile = np.minimum(1., load[sites]/(9.81*2.35))
        w = (jet[k, sites, 3].astype(float)*mobile)[:, None]
        # Occupancy sets the captured fraction. Pressure only decides
        # which sites share that fraction. Quantize each link separately.
        occ = np.rint(8192*w*psi)
        q = np.rint(8192*w*gain[:, None]*psi)
        fill = np.minimum(2., np.bincount(j.ravel(), occ.ravel(), minlength=64)/7680)
        eta = fill * (1 - .25*fill)
        total = np.bincount(j.ravel(), q.ravel(), minlength=64)
        dose = .5 * issue[k//2, 0, :, 0] * eta / np.maximum(1., total)
        # Only completed surface motion and local erosion release fines.
        # A buried site's share cannot escape through a faster neighbour.
        rise = jet[k, sites, 2].astype(float) - jet[k-1, sites, 2]
        escape = -np.expm1(-(np.maximum(0., rise) + erosion)*24/.198)
        area = area_per_volume * (q*dose[j]).sum(axis=1) * (escape+hit*(1.-escape))
        # Each of the eight trilinear weights rounds by at most half
        # a unit. A nonnegative weight can at most double on rounding,
        # so tiny sources cannot add four whole units of slack each.
        units = area[:, None] * (1048576 / 16)
        lower += np.maximum(0., np.ceil(units*lo[row] - 4)).sum()
        peak = units*hi[row]
        upper += np.floor(np.minimum(2*peak, peak + 4)).sum()
    return lower / 1048576, upper / 1048576


def shed_volume(stamp, flights, latch):
    """Independent delayed dust from visible grains, in integer volume units."""
    delayed = (stamp[46, 0] > 0 and stamp[3, 3] > 6.5 and
               stamp[45, 1] > 0 and stamp[44, 1] == 0)
    if not delayed:
        return np.zeros(313, dtype="i8"), {}
    mask = latch[:, 3] > 0
    riding = flights[mask]
    units = np.rint(riding[:, 9].astype(float) * (1360/96)).astype("i8")
    first = riding[:, 8].astype(int)
    last = np.maximum(first, np.ceil(12*riding[:, 3]).astype(int)).clip(max=312)
    hist = lambda tick: np.bincount(tick, weights=units, minlength=313).astype("i8")
    change = hist(last) - hist(first)
    # Check spatial transfer as well. Clipped indices address the nearest
    # boundary cell of the closed tracer, irrespective of the landing grid.
    origin = stamp[0, :2]
    place = ((riding[:, [0, 2]] - origin) / stamp[0, 2] + np.array([32, 24], "f4"))
    x, y = np.floor(place).astype(int).T
    target = last * 3072 + 64*y.clip(0, 47) + x.clip(0, 63)
    chart = latch[mask]
    rim = chart[:, 0] >= 8000
    return change, dict(units=units, start=hist(first), target=target, rim=rim,
                        lag=riding[:, 3]-chart[:, 3], velocity=riding[:, 4:7])


def check_cover(source):
    # source() supplies every buffer at the same 24 Hz half step.
    # Frame 18 in the 1.25 s opening is inside the first wall failure.
    opening_tick = 48.5
    cover = source("Breach").reshape(145, 48, 64, 4).astype(float)
    trace = source("Aperture").reshape(-1, 4).astype(float)
    lip = trace[:626].reshape(313, 2, 4)
    spokes = trace[626:].reshape(313, 80, 4)
    footprint = sum((7 - abs(i)) * np.roll(spokes[..., :2], i, axis=1)
                    for i in range(-6, 7)) / 49
    issue = source("AirIssue").reshape(313, 2, 64, 4).astype(float)
    feed = source("AirFeed").reshape(313, 2, 64, 4).astype(float)
    released = source("Chambers", "<u4").reshape(313, -1)[:, -1].astype("i8")
    solid = source("ClodMass", "<u4").reshape(313, -1).sum(axis=1, dtype="i8")
    stamp = source("FlightStamp").reshape(-1, 4)
    lag, packets = shed_volume(stamp, source("Flights").reshape(-1, 12),
                               source("Sling").reshape(-1, 4))
    cell = .72
    dt = 1 / 24
    offset, east, south, eaten = np.moveaxis(cover, 3, 0)
    uptake = eaten.sum(axis=(1, 2)) * cell**2
    deficit = -offset.sum(axis=(1, 2)) * cell**2
    loss = np.diff(eaten, axis=0)
    # While unsupported only the upper layer can cross a surface
    # face. Its bottom is invariant under the subsequent face updates.
    roof = source("Roof").reshape(145, 48, 64, 4).astype(float)
    bottom = np.where(roof[1:, ..., 1] > 0, roof[1:, ..., 0], 0.)
    donor = np.clip(4.2 + offset[:-1] - loss - bottom, 0, 2.35)
    # Reconstruct each interface flux from the two published states.
    # A sign flip or reading a partly updated neighbour fails locally
    # even when the entire bed plus intake still adds up to zero.
    ex = east[1:, :, :-1]
    sz = south[1:, :-1]
    dx = np.where(ex > 0, donor[:, :, :-1], donor[:, :, 1:]) * ex * dt/cell
    dz = np.where(sz > 0, donor[:, :-1], donor[:, 1:]) * sz * dt/cell
    delta = -loss
    delta[:, :, :-1] -= dx
    delta[:, :, 1:] += dx
    delta[:, :-1] -= dz
    delta[:, 1:] += dz
    error = np.max(np.abs(np.diff(offset, axis=0) - delta))
    speed = np.max(np.abs(cover[..., 1:3]))
    # A triangular angular kernel followed by two causal one-pole
    # responses. Compare the entire field, including the azimuth seam.
    kernel = sum((6 - abs(i)) * np.roll(issue[..., :3], i, axis=2)
                 for i in range(-5, 6)) / 36
    predicted = np.zeros_like(feed)
    for i in range(313):
        prior = predicted[i-1]
        predicted[i, ..., :3] = prior[..., :3] + .41587 * (kernel[i] - prior[..., :3])
        predicted[i, ..., 3] = prior[..., 3] + .16570 * (predicted[i, ..., 0] - prior[..., 3])
    residual = np.max(np.abs(feed - predicted))
    per_tick = issue[..., 0].sum(axis=(1, 2)) * 4096
    active_ticks = np.flatnonzero(np.diff(uptake) > 1e-5)
    if not len(active_ticks):
        raise ValueError("The lip took no sand")
    # The projected near-field spray is neither a new mass source nor
    # arbitrary opacity. Each 24 Hz bin can spend at most its fraction
    # of the 12 Hz release. Account for partial emission, the two fades,
    # and integer rounding of 16x8 trilinear contributions per donor.
    jet = source("Compression").reshape(145, 48, 64, 4)
    scatter = source("Spindrift", "<u4")
    area = scatter.sum(dtype="i8") / 1048576
    ticks = np.arange(int(np.ceil(opening_tick)) - 36, int(np.ceil(opening_tick)) + 1)
    # For every temporal stratum, monotonicity bounds the shader's
    # random birth time. Clipped edge samples would violate this check
    # unless all early donors are inside the near-field grid.
    def smooth(t):
        t = np.clip(t, 0., 1.)
        return t*t*(3-2*t)
    start = (opening_tick - ticks[:, None] + np.arange(16)/16) / 24
    end = start + 1/(16*24)
    frame = source("AirFrame").reshape(-1, 4)
    material = frame[17]
    ramp = .008 if material[2] > 0 else .036
    lo = smooth(start/ramp) * smooth((1.5-end)/.88)
    hi = smooth(end/ramp) * smooth((1.5-start)/.88)
    if material[2] > 0:
        per_volume = float(material[0])
        support = source("Support").reshape(jet.shape)
        tips = source("SkinTrace").reshape(313, 109, 80, 4)[:, 104, :, :3].astype(float)
        lower, upper = _angular_bounds(ticks, jet, support, issue, frame, tips, lo, hi)
    else:
        rolling = material[1] > .5
        load = jet[ticks - int(rolling), ..., 3].astype(float)
        qualified = np.where(load >= .001, load, 0.)
        count = np.count_nonzero(qualified)
        # In the moving cover, the fine cloud born over interval k must
        # use the most recent charge complete at the start of that interval.
        source_tick = (ticks - 1) // 2 if rolling else (ticks + 1) // 2
        per_volume = float(material[0]) if rolling else .34
        dose = .5 * per_volume * issue[source_tick, 0, :, 0].sum(axis=1)
        budget = dose * qualified.sum(axis=(1, 2)) / np.maximum(60., load.sum(axis=(1, 2)))
        rounding = count * 64 / 1048576
        lower = budget @ lo.mean(axis=1) - rounding
        upper = budget @ hi.mean(axis=1) + rounding
    # Triangle-height queries must be monotone even outside the lens.
    shell = source("Shell").reshape(-1, 8)[150721:200322].reshape(193, 257, 8)
    gx, gz = shell[0, :, 0], shell[:, 0, 2]
    # Integrate the velocity currently available at fixed material
    # samples. This reports in-plane travel independently of vertical cut.
    eastward = east[1:49].sum(axis=0) + .5*east[49]
    southward = south[1:49].sum(axis=0) + .5*south[49]
    slide = .5 * dt * np.hypot(eastward+np.roll(eastward,1,axis=1),
                               southward+np.roll(southward,1,axis=0))
    deep = .5 * (offset[48]+offset[49]) < -.25
    trails = source("CrumbMotes").reshape(-1, 8)[:122880, 3]
    # Spending the same donor twice can produce a bright false streak
    # while leaving the bed mass test intact. Verify every interval.
    indices = source("IntakeIndex", "<u4").reshape(144, 3073)
    order, quota = [], []
    swept = source("FlightStamp").reshape(-1, 4)[45, 2] > .5
    for row, change in zip(indices, loss, strict=True):
        n = int(row[0])
        active = np.flatnonzero(change)
        keys = row[1:1+n]
        order.append(np.array_equal(keys & 4095, active))
        if n == 0:
            continue
        if not swept:
            quota.append(not (keys >> 12).any())
            continue
        # A one-bit change in a prefix can skip a whole band of
        # donor samples. Reconstruct budgets from the unencoded depths.
        w = np.clip(np.floor(change.ravel()[active]*32+.5), 1, 128).astype('i8')
        base = min(24, 7680//n)
        expected = (np.arange(n)+1)*base + w.cumsum()*(7680-n*base)//w.sum()
        quota.append(np.array_equal(keys >> 12, expected))
    checks = {
        "closed boundary": not (east[:, :, -1].any() or south[:, -1].any()),
        "donor bound": speed * dt / cell <= .187501 and offset.min() >= -4.20001,
        "cover flux per cell": error < 2e-5,
        "cover plus swallowed volume": np.max(abs(deficit - uptake)) < .01,
        "contact spray area": lower <= area <= upper and (area > 0 or per_volume == 0),
        "ordered terrain": np.all(np.diff(gx) > 0) and np.all(np.diff(gz) > 0),
        "advancing cover": deep.any() and np.median(slide[deep]) > .015,
        "one entry per draining cell": all(order),
        "strand allocation from withdrawn depth": all(quota),
        "closed strand budget": np.all(trails >= 0) and trails.sum() <= uptake[49],
        "one-way intake": loss.min() >= 0 and uptake[-1] > 0,
        "traced inner rim": np.all(lip[:, 0, 3] > 0) and np.allclose(
            np.linalg.norm(lip[:, 1, :3], axis=1), 1, atol=1e-5),
        "complete rim projection": np.all(spokes[..., 0] > 0) and np.allclose(
            spokes[..., 2:], footprint, atol=2e-5) and np.ptp(spokes[..., 1]) > .1,
        "loose volume in sectors": np.array_equal(per_tick, released - solid + lag),
        "two distinct banks": np.all(issue[..., 0].sum(axis=(0, 2)) > 0),
        "causal feed": residual < .00015 and (feed >= 0).all(),
    }
    result = dict(projected_area_m2=area, projected_min_m2=lower, projected_max_m2=upper,
                  cover_slide_m=np.median(slide[deep]) if deep.any() else 0.,
                  active_trails=np.count_nonzero(trails), strand_volume_m3=trails.sum(dtype=float),
                  intake_m3=uptake[-1], first_intake_s=dt*active_ticks[0],
                  end_intake_s=dt*(active_ticks[-1]+1), max_cover_error_m3=np.max(abs(deficit-uptake)),
                  peak_intake_m3_s=np.diff(uptake).max()/dt,
                  cover_cell_error_m=error, cover_min_m=offset.min(), cover_max_m=offset.max(),
                  fastest_edge_mps=speed, feed_residual=residual,
                  launch_loose_m3=issue[:, 0, :, 0].sum(), entry_loose_m3=issue[:, 1, :, 0].sum())
    if packets:
        # No new charge is allowed on withdrawal, including in a donor
        # cell shared with an impulse from an earlier release.
        cell = source("OnSkin", "<i4").reshape(313, 3072, 5)
        units = packets["units"]
        rows = packets["target"]
        withdrawn = np.diff(source("Chambers","<u4").reshape(313, 3072).astype("i8"),
                            axis=1, prepend=0)
        checks["held only from its donor"] = (np.array_equal(cell[:, :, 0].sum(axis=1), packets["start"])
                    and np.all(cell[:, :, 0] <= withdrawn) and np.all(cell[:, :, :2] >= 0))
        count = 313*3072
        total = np.bincount(rows, weights=units, minlength=count)
        checks["release location and tick"] = np.array_equal(cell[:, :, 1].ravel(), total)
        checks["causal hold"] = (np.all(lag.cumsum() <= 0) and lag.sum() == 0
                                 and np.all(packets["lag"] > 0))
        velocities = packets["velocity"][:, [0, 2, 1]]
        # Check all three fixed-point charges, allowing either rounding at
        # a half unit and one unit of floating point roundoff per packet.
        charge = velocities * (16*units[:, None]).astype("f4")
        measured = cell[:, :, 2:].reshape(-1, 3)
        active = np.bincount(rows, minlength=count)
        for i, axis in enumerate(("east", "south", "up")):
            expected = np.bincount(rows, weights=np.rint(charge[:, i]), minlength=count)
            checks[axis+" release momentum"] = np.all(abs(measured[:, i] - expected) <= active)
        result.update(held_packets=len(units), held_on_rim=np.count_nonzero(packets["rim"]),
                      held_m3=units.sum()/4096, peak_carried_m3=-lag.cumsum().min()/4096,
                      mean_hold_s=packets["lag"].sum(dtype=float)/max(1, len(units)))
    return {k: float(v) for k, v in result.items()}, {k: bool(v) for k, v in checks.items()}, uptake


def measure(port, live, folder):
    results, checks, intake = check_cover(lambda *args: read(port, *args, t=2.0208333))
    old = read(port, "Breach", t=2.0208333)
    near = read(port, "Spindrift", "<u4", t=2.0208333)
    empty = read(port, "Spindrift", "<u4", t=12.25)
    checks["no stale airborne cells"] = not empty.any()
    # A frame's strands must only spend the debit of their own source
    # interval. In a partial interval only elapsed material is available.
    bounded = True
    longest = 0.
    for tick in (48.5, 52.5, 56.5, 58.5):
        motes = read(port, "CrumbMotes", t=tick/24).reshape(-1, 8)[:122880]
        spent = motes[:, 3].reshape(16, 7680).sum(axis=1, dtype=float)
        rows = int(tick) - np.arange(16)
        due = np.diff(intake)[rows] * np.clip(tick - rows, 0, 1)
        cap = .32 * live.get("intake_dust", .44) * due
        bounded &= bool(np.all(spent <= cap + 1.e-6) and np.all(motes[:, 3] >= 0))
        chord = np.linalg.norm(motes[motes[:, 3] > 0, 4:7], axis=1)
        longest = max(longest, float(chord.max(initial=0)))
        if tick == 56.5:
            results["late_strand_volume_m3"] = float(spent.sum())
    results["max_strand_chord_m"] = longest
    checks["strand volume by donor interval"] = bounded
    checks["no chords across the opening"] = longest <= 1.50001
    checks["no duplicate grain tail"] = not read(
        port, "CrumbMotes", t=6.64).reshape(-1, 8)[:122880, 3].any()
    if live.get("jaw_relief", 0) > 0:
        # Only the opening stroke may change. A stale Rigging[10] or
        # advancing the whole action instead would both pass mass checks.
        def stroke(settings):
            return read(port, "Crossing", live=settings, t=2.0208333).reshape(313, 32)[:, 4:7]
        opened = stroke(live)
        original = stroke(live | {"jaw_relief": 0})
        passive = read(port, "Breach", t=2.0208333).reshape(145, 3072, 4)
        results["unassisted_intake_m3"] = float(passive[-1, :, 3].sum(dtype=float)*.72**2)
        diff = opened[:, 2]-original[:, 2]
        checks["jaw responds to unloading"] = bool(
            np.any(diff > 0) and np.all(diff >= 0) and np.all(opened[:, 2] <= 1))
        checks["path and closure invariant"] = (
            np.array_equal(opened[:, :2], original[:, :2]) and not diff[opened[:, 0] >= 13].any())
        checks["repeated stroke"] = np.array_equal(opened, stroke(live))
    # A positive intermediate setting must invalidate the cached cover.
    # A disabled pass may legitimately leave its storage untouched.
    weaker = read(port, "Breach", live=live | {"drawdown": .5*live["drawdown"]}, t=2.0208333)
    checks["forcing changed"] = not np.array_equal(old, weaker)
    no_roof = read(port, "FlightStamp", live=live | {"roof_depth_m": 0}, t=2.0208333)
    checks["cover requires a roof"] = no_roof.reshape(-1, 4)[45, 0] == 0
    # A warm seek through an earlier recipe must invalidate cached physics.
    disabled = read(port, "FlightStamp", live=live | {"drawdown": 0}, t=11).reshape(-1, 4)
    new = read(port, "Breach", live=live, t=2.0208333)
    checks["warm reactivation"] = disabled[45, 0] == 0 and np.array_equal(old, new)
    checks["same spray after seek"] = np.array_equal(near, read(port, "Spindrift", "<u4", t=2.0208333))
    if live.get("intake_dust", .44) > 0:
        checks["silt in front of mouth"] = results["active_trails"] > 0
    if live.get("clod_share", 0) == 0:
        checks["loose only"] = not read(port, "ClodMass", "<u4").any()
    np.savetxt(folder / "intake.csv", np.c_[np.arange(len(intake))/24, intake],
               delimiter=",", header="t_s,swallowed_m3", comments="", fmt="%.8f")
    return results, checks
