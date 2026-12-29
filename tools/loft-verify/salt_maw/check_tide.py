"""Catch cross-time borrowing, reused voids and unsupported height changes."""
import numpy as np
from crossing import read


def parcels(issued, cells, counted, stops, flights, litres):
    # A packet is a sample of a volume, not a unit of mass. Decode the
    # independently packed float weight before comparing any prefix.
    quantum = max(1, round(litres * 4.096))
    desired = (cells + quantum - 1) // quantum
    requests = np.cumsum(desired.sum(axis=1))
    barrier = len(flights) - 32 * (312 - np.arange(313))
    denied = np.maximum.accumulate(np.maximum(requests - barrier, 0))
    expected = requests - denied
    used = int(stops[-1])
    active = flights[:used]
    actual = np.rint(active[:, 9].astype(float) * 1360 / 96).astype('i8')
    totals = np.diff(issued, prepend=0)
    by_time = np.bincount(active[:, 8].astype(int), weights=actual, minlength=313)
    errors = np.cumsum(by_time) - issued
    checks = {
        "no emission at t=0": issued[0] == stops[0] == 0,
        "exact charge per interval": not errors.any(),
        "source budget at every tick": np.array_equal(totals, cells.sum(axis=1)),
        "donor prefix": np.array_equal(counted, desired.cumsum(axis=1)),
        "time prefix with reserved slots": np.array_equal(stops, expected),
        "live sample count": (actual > 0).all() and not flights[used:].any(),
        "every active tick has samples": np.array_equal(
            np.diff(stops, prepend=0) > 0, totals > 0),
    }
    # The film needs every donor resolved. Detect a coarser fallback even
    # when all time prefixes still reconcile.
    checks["no spatial fallback in this take"] = denied[-1] == 0
    if checks["no spatial fallback in this take"]:
        donors = np.flatnonzero(cells)
        start = np.cumsum(desired.ravel()[donors]) - desired.ravel()[donors]
        recovered = np.add.reduceat(actual, start)
        checks["no borrowing from the next donor"] = (
            np.array_equal(recovered, cells.ravel()[donors]) and
            np.array_equal(active[start, 8], donors // 3072) and
            actual.max() <= quantum)
    results = dict(parcel_count=used, peak_units=int(actual.max(initial=0)),
                   max_prefix_error_units=int(abs(errors).max()),
                   active_donors=int(np.count_nonzero(cells)),
                   coalesced_slots=int(denied[-1]))
    return results, checks


def foundation(history, region, strength):
    """The coarse substrate at the 24 Hz column centres, in metres."""
    x, z = np.meshgrid((np.arange(64)-31.5)*.72-27, (np.arange(48)-23.5)*.72)
    a = (x.ravel()-region[0])/region[2]+31.5
    b = (z.ravel()-region[1])/region[2]+23.5
    i, j = np.floor(a).astype(int), np.floor(b).astype(int)
    # Pad by one empty cell at the edge. Anything beyond remains empty.
    rough = np.pad(history.reshape(313, 48, 64, 2)[:73, ..., 0].astype(float),
                   ((0, 0), (1, 1), (1, 1)))
    surface = np.zeros((73, 3072))
    for dx in (0, 1):
        for dz in (0, 1):
            cell = rough[:, (1+j+dz).clip(0, 49), (1+i+dx).clip(0, 65)]
            surface += cell*(1-abs(a-i-dx))*(1-abs(b-j-dz))
    half = np.empty((145, 3072))
    half[::2] = surface
    half[1::2] = .5*(surface[:-1]+surface[1:])
    return strength*half


def support(cover, roof, moving=None, layer=0., base=None):
    depth = 4.2 + cover[..., 0]
    floor, gap, speed, release = np.moveaxis(roof, -1, 0)
    debit = np.diff(cover[..., 3], axis=0)
    dt = 1 / 24
    lift = np.zeros_like(gap)
    report, tests = {}, {}
    if layer > 0:
        height, v, pressure, erosion = np.moveaxis(moving, -1, 0)
        lift = height + base
        v1 = v[:-1] + dt*(pressure[1:]/max(.72, layer)-9.81)
        step = height[:-1] + .5*dt*(v[:-1]+v1)
        err_h = np.abs(height[1:]-step.clip(min=0)).max()
        # A height within rounding tolerance of zero can legitimately
        # be classed as a landing or as the final instant above ground.
        err_v = np.abs(v[1:]-np.where(height[1:] > 0, v1, 0)).max()
        tests.update({
            'stationary initial substrate': not moving[0].any(),
            'finite nonnegative height and load': np.isfinite(moving).all()
                and min(height.min(), pressure.min()) >= 0,
            'exposed sand charged once': erosion.min() >= 0 and erosion.max() > 0
                and (erosion[1:] - debit).max() < 1.e-5,
            'heave balances pressure and weight': max(err_h, err_v) < 1.e-5,
            'no rebound at rest': not v[height == 0].any(),
        })
        report.update(exposed_m3=float(erosion.sum()*.72**2),
                      peak_lift_m=float(height.max()), peak_rise_mps=float(v.max()),
                      peak_pressure_per_density=float(pressure.max()),
                      heave_step_error_m=float(err_h), heave_speed_error_mps=float(err_v))
    # Measure gravity in world space. A rising substrate consumes
    # empty space and a descending one may open it without a new cut.
    drift = np.diff(lift, axis=0)
    free = dt * (speed[:-1] + .5 * 9.81 * dt) + drift
    close = debit - np.diff(gap, axis=0)
    continuing = (gap[:-1] > np.maximum(free, 0.) + .0001) & (gap[1:] > 0)
    # On a continuing fall only a top-connected cut can lower the
    # surface faster than gravity. It cannot exceed this tick's charge.
    vent = close - free
    expected = erosion[1:] if layer > 0 else np.clip(vent, 0., debit)
    error = np.abs(vent-expected)[continuing].max(initial=0)
    acc = np.abs(np.diff(speed, axis=0) - dt*9.81)[continuing].max(initial=0)
    falling = (gap > .001) & (depth-floor > .001)
    tests.update({
        "bounded lower slab": floor.min() >= 0 and (depth - floor).min() > -1.e-5,
        "nonnegative open depth": gap.min() >= 0,
        "no void without a hanging slab": np.all(depth[gap > 0] > floor[gap > 0]),
        "no motion error on undisturbed falls": (
            np.abs(vent[continuing & (debit == 0)]).max(initial=0) < 1.e-5),
        "zero speed when supported": not speed[gap == 0].any(),
        "gap growth explained by motion or withdrawal":
            (close - np.where(gap[:-1] > 0, np.minimum(0., free), 0.)).min() > -.00001,
        "continuous fall under gravity": continuing.any() and max(error, acc) < 1.e-5,
        "centroid inside source layer": (
            release.min() > -.0001 and
            (release[1:] - depth[:-1] - np.where(gap[:-1] > 0,
                np.maximum(0., gap[:-1]-free), 0.)).max() < .0001),
        "hanging layer clears": falling.any() and not gap[-1].any(),
        "charge coincides with a release": not np.any((debit > .00001) & (release[1:] <= 0)),
    })
    report.update(peak_gap_m=float(gap.max()), peak_falling_speed_mps=float(speed.max()),
                  free_fall_error_m=float(error),
                  sustained_falls=int(continuing.sum()),
                  in_flight_surface_loss_m3=float(vent[continuing].clip(min=0).sum()*.72**2),
                  unsupported_empty_sites=int(((depth-floor <= 0) & (gap > 0)).sum()),
                  peak_hanging_volume_m3=float((falling*(depth-floor)).sum(axis=1).max()*.72**2),
                  peak_empty_volume_m3=float(gap.sum(axis=1).max()*.72**2))
    return report, tests


def suspension(port, live, roof, bed):
    """Detect premature opening, missing floor displacement and inconsistent extinction."""
    from negative import buffer

    # Independently locate the most recent loss of support. A gap
    # can close and open again within one solver interval.
    dt = 1/24
    lift = np.diff(bed, axis=0)/dt
    h, v = roof[:-1, :, 1], roof[:-1, :, 2]+lift
    impact = np.where(h > 0, (np.sqrt(v*v+19.62*h)-v)/9.81, 0)
    elapsed = ((roof[1:, :, 2]+lift)/9.81).clip(0, dt)
    restart = (impact <= dt) & (roof[1:, :, 1] > 0)
    birth = np.maximum(dt-elapsed, impact)+dt*np.arange(len(v))[:, None]
    last = np.maximum.accumulate(np.where(restart, birth, -10.), axis=0)
    volume = live.get("intake_volume", 0) > 0 and live.get("channel", 0) == 0
    mismatch = samples = pixels = premature = 0
    max_age = max_drop = max_error = peak = 0.
    for frame in (17, 19, 21, 22, 28):
        k = frame+30
        t = (k+.5)*dt
        # A dump without rasterisation would miss the shadow pass.
        words = buffer(port, "Caps", t=t, live=live)
        cap = np.frombuffer(words, "<f4").reshape(3072, 4)
        flowing = cap[:, 0] > 0
        age = read(port, "CapFlow").reshape(-1, 4)[:, 0]
        start = np.where(impact[k] > .5*dt, last[k-1], last[k])
        premature += int(np.count_nonzero(flowing & (start > t)))
        samples += int(flowing.sum())
        max_age = max(max_age, float(abs(t-start-age)[flowing].max(initial=0)))

        # Each active donor must pay exactly 0.72² times its failed
        # thickness, even if the parcel count per cell changes.
        grains = read(port, "AirGrains").reshape(-1, 8)[147456:]
        amount = -grains[:, 7].clip(max=0).sum(dtype=float)
        expected = .72**2*cap[:, 0].sum(dtype=float)
        peak = max(peak, float(amount))
        max_error = max(max_error, float(abs(amount-expected)/max(.001, expected)))
        if volume:
            light = read(port, "IntakeLight", "<u4").reshape(-1, 2)
            eye = light[:, 1].view("<f4")
            sun = read(port, "ColumnArea", "<u4").astype("f")/16384.
            pixels += int(np.count_nonzero(eye))
            mismatch += int(np.count_nonzero((sun != eye) | ((light[:, 0] != 0) != (eye > 0))))

        # Verify every vertex, including transition knots and empty
        # neighbours, against an unparted replay at the same instant.
        mesh = slice(150721, 200322)
        before = read(port, "Shell").reshape(-1, 8)[mesh]
        plain = read(port, "Shell", t=t, live=live | {"release_gap_m": 0}).reshape(-1, 8)[mesh]
        site = (plain[:, [0, 2]].astype(float)+[27, 0])/.72+[31.5, 23.5]
        grid = np.floor(site).astype(int)
        drop = np.zeros(len(plain))
        for corner in ([0, 0], [0, 1], [1, 0], [1, 1]):
            i, j = (grid+corner).T
            ok = (i >= 0) & (i < 64) & (j >= 0) & (j < 48)
            weights = np.prod(1-abs(site[ok]-grid[ok]-corner), axis=1)
            drop[ok] += weights*cap[i[ok]+64*j[ok], 3]
        max_drop = max(max_drop, float(abs(plain[:, 1]-before[:, 1]-drop).max()))

    report = dict(release_samples=samples, release_age_error_s=max_age, floor_error_m=max_drop,
                  premature_cells=premature, peak_suspended_m3=peak, suspension_error=max_error)
    checks = {"release clock": samples > 0 and not premature and max_age < 2.e-5,
              "detached mass": peak > 0 and max_error < 1.e-6,
              "retained bed": max_drop < 2.e-5}
    if volume:
        report.update(intake_voxels=pixels, inconsistent_voxels=mismatch)
        checks["same extinction for eye and sun"] = pixels > 0 and not mismatch
    return report, checks


def measure(port, live):
    def sample(table, columns, dtype="<f4", params=live):
        return read(port, table, dtype, t=2.4375, live=params).reshape(-1, columns)

    def launch(params):
        return {key: sample(key, n, params=params) for key, n in
                (("Flights", 12), ("Sling", 4), ("Breach", 4), ("SandPatch", 2))}

    first = launch(live)
    chambers = sample("Chambers", 3072, "<u4").astype('i8')
    info, tests = parcels(sample("Issued", 1, "<u4").ravel().astype('i8'),
                          np.diff(chambers, axis=1, prepend=0), sample("Parcels", 3072, "<u4"),
                          sample("Released", 1, "<u4").ravel().astype('i8'),
                          first["Flights"], live["parcel_l"])
    if live.get("swept_bite", 0) > .5:
        roof = sample("Roof", 4).reshape(145, 3072, 4).astype(float)
        layer = live.get("lift_depth_m", 0)
        moving = base = None
        if layer > 0:
            moving = sample("Support", 4).reshape(145, 3072, 4).astype(float)
            base = foundation(first["SandPatch"], sample("FlightStamp", 4)[0], live["drawdown"])
        extra, checked = support(first["Breach"].reshape(145, 3072, 4).astype(float), roof,
                                 moving, layer, base)
        info.update(extra)
        tests.update(checked)

        if (layer > 0 and live.get("release_gap_m", 0) > 0 and live["action"] > 6.5
                and live.get("intake_dust", 0) > 0 and live.get("bite_response", 0)*live["drawdown"] >= 1):
            extra, checked = suspension(port, live, roof, base+moving[..., 0])
            info.update(extra)
            tests.update(checked)

    # Replay the SAME launch with a different impact. A global sampler
    # used to change the first spray despite identical early impulses.
    counter = live | {"jump.percussion": 0 if live["jump.percussion"] else .047}
    second = launch(counter)
    count = [int(((v["Flights"][:, 8] <= 29) & (v["Flights"][:, 9] > 0)).sum())
             for v in (first, second)]
    info["opening_samples"] = count[0]
    tests["impact perturbation effective"] = not np.array_equal(
        first["SandPatch"][80*3072:], second["SandPatch"][80*3072:])
    tests["launch sample count independent of landing"] = count[0] == count[1] > 0
    for key, n in (("Flights", count[0]), ("Sling", count[0]),
                   ("Breach", 60*3072), ("SandPatch", 30*3072)):
        tests[f"early {key} independent of landing"] = np.array_equal(first[key][:n], second[key][:n])
    tests["forcing cache restores release"] = np.array_equal(first["Flights"], sample("Flights", 12))
    return info, tests
