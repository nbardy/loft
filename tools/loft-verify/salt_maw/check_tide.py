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


def support(cover, roof):
    depth = 4.2 + cover[..., 0]
    floor, gap, speed, release = np.moveaxis(roof, -1, 0)
    debit = np.diff(cover[..., 3], axis=0)
    dt = 1 / 24
    free = dt * (speed[:-1] + .5 * 9.81 * dt)
    close = debit - np.diff(gap, axis=0)
    # In a continuing free fall, support cannot move faster than gravity
    # permits. The first new cut can start part way through this tick.
    continuing = (gap[:-1] > free + .0001) & (gap[1:] > 0)
    error = np.abs(close - free)[continuing].max(initial=0)
    acc = np.abs(np.diff(speed, axis=0) - dt*9.81)[continuing].max(initial=0)
    falling = (gap > .001) & (depth-floor > .001)
    tests = {
        "bounded lower slab": floor.min() >= 0 and (depth - floor).min() > -1.e-5,
        "nonnegative open depth": gap.min() >= 0 and speed.min() >= 0,
        "gap growth requires withdrawal": close.min() > -.00001,
        "continuous fall under gravity": continuing.any() and max(error, acc) < 1.e-5,
        "centroid inside source layer": (
            release.min() > -.0001 and (release[1:] - depth[:-1] - gap[:-1]).max() < .0001),
        "hanging layer clears": falling.any() and not gap[-1].any(),
        "charge coincides with a release": not np.any((debit > .00001) & (release[1:] <= 0)),
    }
    report = dict(peak_gap_m=float(gap.max()), peak_falling_speed_mps=float(speed.max()),
                  free_fall_error_m=float(error),
                  sustained_falls=int(continuing.sum()),
                  peak_hanging_volume_m3=float((falling*(depth-floor)).sum(axis=1).max()*.72**2),
                  peak_empty_volume_m3=float(gap.sum(axis=1).max()*.72**2))
    return report, tests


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
        extra, checked = support(first["Breach"].reshape(145, 3072, 4).astype(float), roof)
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
