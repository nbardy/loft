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


def packed_edge(plain, cap, available, packed):
    """A duplicated edge debit can pass the mesh checks if grains pay it too."""
    xyz = plain.reshape(193, 257, 8)[49:145:2, 25:153:2, :3].astype(float)
    drop = cap[:, 3].reshape(48, 64).astype(float)
    y = xyz[..., 1] - drop
    stock = np.maximum(0., available.astype(float) - cap[:, 0]).reshape(y.shape)
    # Visit each undirected edge once. The GPU visits both directions
    # separately, so a one-sided limit would create or destroy volume.
    edges = [(np.s_[:, :-1], np.s_[:, 1:], .125),
             (np.s_[:-1, :], np.s_[1:, :], .125),
             (np.s_[:-1, :-1], np.s_[1:, 1:], .0625),
             (np.s_[:-1, 1:], np.s_[1:, :-1], .0625)]
    face = np.zeros_like(y)
    for a, b, _ in edges:
        distance = np.linalg.norm((xyz[a]-xyz[b])[..., ::2], axis=-1)
        height = y[a]-y[b]
        side = drop[b]-drop[a]
        face[a] = np.maximum(face[a], np.minimum(side, height-.62*distance))
        face[b] = np.maximum(face[b], np.minimum(-side, -height-.62*distance))
    raw = np.minimum(.5*face, stock)
    room = stock-raw
    expected = raw.copy()
    for a, b, weight in edges:
        t = np.clip(np.maximum(drop[a], drop[b])/(.62*.72), 0., 1.)
        flux = weight*(1.-t)**2*(1.+2.*t)*np.clip(raw[b]-raw[a], -room[b], room[a])
        expected[a] += flux
        expected[b] -= flux
    actual = packed.reshape(y.shape).astype(float)
    return float(abs(actual-expected).max()), float(.72**2*abs(actual.sum()-raw.sum()))


def suspension(port, live, roof, bed, offset):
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
    max_age = max_drop = max_error = peak = packed_peak = total_peak = 0.
    missing = overdraft = buried = below = falling_count = 0
    integral_error = solid_error = local_error = worst = returned = 0.
    edge_error = edge_volume = 0.
    for frame in (16, 17, 18, 19, 20, 21, 22, 23, 24, 26, 28, 30):
        k = frame+30
        t = (k+.5)*dt
        # A dump without rasterisation would miss the shadow pass.
        words = buffer(port, "Caps", t=t, live=live)
        cap, toe = np.frombuffer(words, "<f4").reshape(2, 3072, 4)
        # A packed edge is optical geometry, never falling mass. Check
        # both against the same finite column and the compact index.
        all_layers = cap+toe
        available = np.maximum(0., 4.2+.5*(offset[k]+offset[k+1]))
        bad = ((all_layers[:, 0] > available+2e-5) | (cap[:, 0] < 0)
               | (cap[:, 3]+1e-5 < cap[:, 0]) | (toe[:, 0] < 0)
               | (toe[:, 0] != toe[:, 3]) | (toe[:, 2] != 0)
               | ~np.isfinite(all_layers).all(axis=1))
        overdraft += int(np.count_nonzero(bad))
        compact = read(port, "CapCells", "<u4")
        expected_cells = np.flatnonzero(np.r_[cap[:, 0], toe[:, 0]] > 0)
        listed = compact[1:1+int(compact[0])]
        missing += int(not np.array_equal(np.sort(listed), expected_cells))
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
        expected = .72**2*all_layers[:, 0].sum(dtype=float)
        peak = max(peak, .72**2*float(cap[:, 0].sum(dtype=float)))
        packed_peak = max(packed_peak, .72**2*float(toe[:, 0].sum(dtype=float)))
        total_peak = max(total_peak, float(amount))
        max_error = max(max_error, float(abs(amount-expected)/max(.001, expected)))
        if volume:
            light = read(port, "IntakeLight", "<u4").reshape(-1, 2)
            eye = light[:, 1].view("<f4")
            sun = read(port, "ColumnArea", "<u4").astype("f")/16384.*np.float32(live["intake_volume"])
            pixels += int(np.count_nonzero(eye))
            # Empty cells still carry light blocked by upstream
            # grains. Include those gaps in the comparison.
            packed = light[:, 0]
            code = packed >> 16
            path = np.ldexp(1.+(code & 1023)/1024, (code >> 10).astype(int)-24)
            path[code == 0] = 0.
            depth = read(port, "SandDepth").astype(float)
            incident = packed & 65535
            bad = (~np.isfinite(path) | (abs(path-depth) > .00049*depth + 3e-8)
                   | (sun != eye) | ((eye == 0) & (incident != 0)))
            mismatch += int(np.count_nonzero(bad))

        # Verify every vertex, including transition knots and empty
        # neighbours, against an unparted replay at the same instant.
        mesh = slice(150721, 200322)
        cut = read(port, "BedCut").reshape(193,257).astype(float)
        before = read(port, "Shell").reshape(-1, 8)[mesh]
        plain = read(port, "Shell", t=t, live=live | {"release_gap_m": 0}).reshape(-1, 8)[mesh]
        point, total = packed_edge(plain, cap, available, toe[:, 0])
        edge_error = max(edge_error, point)
        edge_volume = max(edge_volume, total)
        # Integrate the actual triangles on both sides of each diagonal.
        # A correct nodal replay can still lose mass at a change of pitch.
        mesh_pos = before.reshape(193, 257, 8).astype(float)
        dx = np.diff(mesh_pos[0, :, 0])
        dz = np.diff(mesh_pos[:, 0, 2])
        assert np.all(dx > 0) and np.all(dz > 0), "ground folds over"
        area = np.outer(dz, dx)/6
        height = (plain[:, [1, 6]].astype(float)-before[:, [1, 6]]).reshape(193,257,2)
        delta = height[:-1, :-1]+height[1:, 1:]+2*(height[1:, :-1]+height[:-1, 1:])
        void, debit = (delta*area[..., None]).sum(axis=(0,1))
        integral_error = max(integral_error, abs(void-.72**2*all_layers[:, 3].sum(dtype=float)))
        solid_error = max(solid_error, abs(debit-amount))
        # Directly test the visible packed samples against the deformed
        # triangles. A full column-height sum misses buried parcels.
        n = min(256, 73728//max(1, len(listed)))
        at = np.repeat(listed >= 3072, n)
        points = grains[:len(at), :3].astype(float)
        x, y, z = points.T
        i = np.searchsorted(mesh_pos[0, :, 0], x)-1
        j = np.searchsorted(mesh_pos[:, 0, 2], z)-1
        u = (x-mesh_pos[j, i, 0])/dx[i]
        v = (z-mesh_pos[j, i, 2])/dz[j]
        a, b = mesh_pos[j, i, 1], mesh_pos[j, i+1, 1]
        c, d = mesh_pos[j+1, i, 1], mesh_pos[j+1, i+1, 1]
        ground = np.where(u+v <= 1, a+(b-a)*u+(c-a)*v, d+(c-d)*(1-u)+(b-d)*(1-v))
        # In the bore there is no surface for a falling parcel to hit.
        # Interpolate the same signed clip as the raster and ray passes.
        e, f, g, h = cut[j, i], cut[j, i+1], cut[j+1, i], cut[j+1, i+1]
        retained = np.where(u+v <= 1, e+(f-e)*u+(g-e)*v, h+(g-h)*(1-u)+(f-h)*(1-v))
        penetrates = y < ground-5e-5
        buried += int((at & penetrates).sum())
        below += int((~at & (retained > 0) & penetrates).sum())
        falling_count += int((~at & (retained > 0)).sum())
        site = (plain[:, [0, 2]].astype(float)+[27, 0])/.72+[31.5, 23.5]
        # Replay every link on the half knots. The plain surface uses
        # linear weights. At an integer coordinate the quadratic basis
        # borrows from neighbours on that axis, at a half it does not.
        # Compare BOTH rows against the geometry, including the void.
        k2 = np.rint(2*site).astype(int)
        inside = (k2 >= [-2,-2]).all(axis=1) & (k2 <= [128,96]).all(axis=1)
        q = k2[inside]/2
        grid = np.floor(q+.5).astype(int)
        half = (k2[inside] % 2) != 0
        stock = np.column_stack((available, .5*(roof[k,:,1]+roof[k+1,:,1])))
        paid = np.column_stack((all_layers[:,0], cap[:,3]-cap[:,0])).astype(float)
        stock = np.vstack((stock, [4.2,0.]))
        paid = np.vstack((paid, [0.,0.]))
        left = np.zeros_like(q)
        expect = np.zeros_like(q)
        average = np.zeros_like(q)

        def index(ij):
            x, z = ij.T
            return np.where((x>=0)&(x<64)&(z>=0)&(z<48), x+64*z, 3072)

        for corner in (np.indices((3,3)).reshape(2,-1).T-1):
            neighbour = grid+corner
            a, b = index(np.where(half, neighbour, grid)), index(neighbour)
            r = abs(q-neighbour)
            weight = np.where(r==0, .75, np.where(r==.5, .5, np.where(r==1, .125, 0))).prod(axis=1)[:, None]
            average += weight*paid[b]
            # Antisymmetric excess returned to the original donor.
            flux = np.maximum(0.,paid[a]-stock[b])-np.maximum(0.,paid[b]-stock[a])
            expect += weight*(paid[b]+flux)
            left += weight*stock[a]
        actual = height.reshape(-1,2)[inside]
        sensed = np.column_stack((actual[:,1],actual[:,0]-actual[:,1]))
        local_error = max(local_error, float(np.max(sensed-left)), float(np.max(-sensed)))
        worst = max(worst, float((average-left)[:,0].max()))
        returned = max(returned, float(.36**2*np.maximum(0.,(average-expect)[:,0]).sum()))
        max_drop = max(max_drop, float(abs(sensed-expect).max()),
                       float(abs(height.reshape(-1,2)[~inside]).max()))

    report = dict(local_overdraft_m=local_error, old_overdraft_m=worst, returned_m3=returned,
                  edge_error_m=edge_error, edge_volume_error_m3=edge_volume,
                  release_samples=samples, release_age_error_s=max_age, floor_error_m=max_drop,
                  premature_cells=premature, peak_suspended_m3=peak, peak_packed_m3=packed_peak,
                  peak_rendered_m3=total_peak, overdrawn_cells=overdraft, bad_cell_lists=missing,
                  suspension_error=max_error, buried_packed=buried,
                  buried_falling=below, falling_above_bed=falling_count,
                  mesh_volume_error_m3=float(integral_error), mesh_debit_error_m3=float(solid_error))
    checks = {"release clock": samples > 0 and not premature and max_age < 2.e-5,
              "detached mass": peak > 0 and max_error < 1.e-6,
              "packed and falling layers fit bed": packed_peak > 0 and not overdraft,
              "each donor listed once": not missing,
              "retained bed": max_drop < 2.e-5,
              "retained solid and air fit local stock": local_error < 2.e-5,
              "packed bank shares both sides of an edge": edge_error < 2.e-5,
              "redistribution preserves packed volume": edge_volume < .001,
              "packed grains rest on triangles": not buried,
              "falling grains clear retained triangles": not below and falling_count > 0,
              "integrated mesh displacement": bool(integral_error < .001),
              "mineral debit equals parcel volume": bool(solid_error < .001)}
    if volume:
        report.update(intake_voxels=pixels, inconsistent_voxels=mismatch)
        checks["same extinction for eye and sun"] = pixels > 0 and not mismatch
    return report, checks


def seek(port, live):
    """A disabled dust layer must have the same past as an enabled one."""
    t = 2.4375
    active = live | dict(subframe=1, samples=1)
    off = active | dict(air_transport=0, bank_dust=0, shoulder_dust=0)
    half = active | dict(air_transport=.5)

    def probe(start):
        # Write both vents and SunDust at a known time. Only the primer changes.
        ref = read(port, "AirFrame", t=start, live=active).reshape(-1, 4)
        target = read(port, "AirFrame", t=t, live=off).reshape(-1, 4)
        if not (ref[10, 2] > .5 and ref[2, 3] > 0 and target[2, 3] > 0 and target[13, 2] > 0):
            raise ValueError("Need Tide with active dust, drawdown and suspended grains")
        toes = read(port, "BankRoll").reshape(-1, 4)[:25600, 2:]
        # Restore the active gains at the exact 0.5 threshold. Packed density
        # reaches the lens and is independent of the skipped raster shadow map.
        haze = read(port, "HazeField", "<u4", t=t, live=half).reshape(-1, 2)
        density = haze[983041:4259841, 0].astype("<u2")
        return ref[8:10], target[8:10], toes, density

    try:
        a, x, p, m = probe(t)
        b, y, q, n = probe(4.125)
    finally:
        read(port, "AirFrame", t=t, live=live)
    return (dict(vent_age_error_s=float(abs(y[:, 2]-a[:, 2]).max()),
                 changed_toe_columns=int(np.count_nonzero((p != q).any(axis=1))),
                 changed_density_voxels=int(np.count_nonzero(m != n))),
            {"distinct vent ages": not np.array_equal(a[:, 2], b[:, 2]),
             "zero-gain vents follow target": np.array_equal(a, x) and np.array_equal(a, y),
             "zero-gain toe follows target": np.array_equal(p, q),
             "half transport seek": bool(m.any()) and np.array_equal(m, n)})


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
            offset = first["Breach"].reshape(145, 3072, 4)[..., 0].astype(float)
            extra, checked = suspension(port, live, roof, base+moving[..., 0], offset)
            info.update(extra)
            tests.update(checked)
            if live.get("dust_coat", 1.776) > 0:
                import check_film
                extra, checked = check_film.measure(port, live)
                info.update(extra)
                tests.update(checked)

            if (live.get("air_transport", 0) > .5 and live.get("dust_light", 0) > 0
                    and max(live.get("bank_dust", 0), live.get("shoulder_dust", 0)) > 0):
                extra, checked = seek(port, live)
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
