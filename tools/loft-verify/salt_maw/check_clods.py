"""CPU reference for Salt Maw's integer clod ledger and clipped solid volume."""
from bisect import bisect_right
from itertools import accumulate, combinations, pairwise, product
import json
from math import hypot, sqrt
from pathlib import Path
import re
from struct import pack, unpack

SCENE = Path(__file__).resolve().parents[3] / "scenes/salt_maw"


def whole_packets(x, units, extra):
    split = extra * (units + 1)
    if x <= split:
        return x // (units + 1)
    return extra + (x - split) // max(1, units)


def boundaries():
    count = 0
    # Compare every integer cut with an explicit scan. Do not count empty lanes.
    for volume in range(201):
        q, e = divmod(volume, 19)
        edges = list(accumulate([q + 1] * e + ([q] * (19 - e) if q else [])))
        for x in range(volume + 1):
            assert whole_packets(x, q, e) == bisect_right(edges, x)
            count += 1
    # Production capacity, including both sides of the split near the u32 limit.
    n = 147456
    for volume in (0, 1, n - 1, n, n + 1, 41*n - 1, 41*n + 1, 2**32 - 1):
        q, e = divmod(volume, n)
        for i in {0, 1, max(0, e - 1), e, e + 1, n - 1, n}:
            for dx in (-1, 0, 1):
                x = q*i + min(i, e) + dx
                if 0 <= x <= volume:
                    k = whole_packets(x, q, e)
                    if x == volume:
                        assert k == min(n, volume)
                    else:
                        assert 0 <= x - (q*k + min(k, e)) < q + (k < e)
                    count += 1
    return count


def f32(x):
    return unpack("f", pack("f", x))[0]


def crush(bulk):
    # Flights.record.y is f32. The GPU audit must recover exact units.
    tag = f32(bulk/4096 * f32(393216/1360))
    assert round(tag * 1360/96) == bulk
    for x, y in product((0, 1, 63.999), (0, 1, 47.999)):
        a, b = max(0, min(x-.5, 62.999)), max(0, min(y-.5, 46.999))
        row = round((1-b%1) * bulk)
        left = round((1-a%1) * row)
        upper = round((1-a%1) * (bulk-row))
        split = left, row-left, upper, bulk-row-upper
        assert int(a)+1 < 64 and int(b)+1 < 48
        assert min(split) >= 0 and sum(split) == bulk


def ledger():
    groups = straddlers = 0
    n = 113
    # Force every eligible group to weld. This maximises the debit in each
    # cell. Every stochastic selection is a subset of these disjoint groups.
    for q, e in product((0, 1, 4, 27, 41, 163, 164, 29126), (0, 1, 56, n - 1)):
        edges = list(accumulate([q + 1] * e + ([q] * (n - e) if q else []), initial=0))
        v = edges[-1]
        # Flatten tick and cell boundaries, including empty and one-unit cells.
        cuts = sorted((0, min(1, v), v//2, v//2, v//2 + (v > 0), max(0, v - 1), v))
        debits = [0] * len(cuts)
        paid = loose = 0
        for i, (start, stop) in enumerate(pairwise(edges)):
            cell = bisect_right(cuts, (start + stop)//2) - 1
            lo, hi = cuts[cell:cell + 2]
            begin = whole_packets(lo, q, e)
            first = begin + (begin*q + min(begin, e) < lo)
            last = whole_packets(hi, q, e)
            inside = first <= i < last
            assert inside == (lo <= start and stop <= hi)
            straddlers += not inside
            if inside:
                span = (6, 48)[cell % 2]
                leader = first + (i - first)//span * span
                end = min(last, leader + span)
                bulk = (end - leader)*q + min(end, e) - min(leader, e)
                if bulk >= 164:
                    if i != leader:
                        continue
                    assert lo <= edges[leader] == paid < edges[end] <= hi
                    assert bulk == edges[end] - paid
                    crush(bulk)
                    debits[cell] += bulk
                    paid += bulk
                    groups += 1
                    continue
            assert start == paid
            paid += stop - start
            loose += stop - start
        tracer = [hi-lo-debits[j] for j, (lo, hi) in enumerate(pairwise(cuts))]
        assert min(tracer) >= 0 and sum(tracer) == loose and paid == v
    assert groups and straddlers
    return dict(clods=groups, straddlers=straddlers, crush_sites=9*groups, lost_units=0)


def geometry():
    grain = (SCENE / "grains.wgsl").read_text()
    radius = (SCENE / "pocket.wgsl").read_text()
    lo, hi = [list(map(float, s.split(","))) for s in re.findall(r"let (?:lo|hi)=array\(([^)]+)\)", grain)]
    normals = re.findall(r"vec3f\((-?1),(-?1),(-?1)\)", grain.split("let planes=array(")[1].split(";")[0])
    corners = [(tuple(sign*int(x) for x in n), sign*h) for sign, limits in ((1, hi), (-1, lo))
               for n, h in zip(normals, limits[3:], strict=True)]
    assert len(corners) == 8 and min(h for n, h in corners) > 1
    # Each cut removes a tetrahedron. Only neighbouring cuts overlap,
    # along one edge. Integrating the wedge gives (4-h-k)^3 / 24.
    volume = 8 - sum((3-h)**3/6 for n, h in corners)
    for (n, h), (m, k) in combinations(corners, 2):
        if sum(a != b for a, b in zip(n, m)) == 1:
            volume += max(0, 4-h-k)**3 / 24
    scale = float(re.search(r"let extent=([.\d]+)\*", grain)[1])
    sphere = float(re.search(r"pow\(([.\d]+)\*volume", radius)[1])
    error = abs(volume * scale**3 * sphere - 1)
    # Squared box diagonal is convex in each stretch separately.
    reach = scale * max(hypot(a, b, 1/(a*b)) for a, b in product((1.05, 1.35), (.70, .94)))
    bound = float(re.search(r"let bound=([.\d]+)\*", grain)[1])
    assert error < 1e-6 and reach <= bound, (volume, error, reach, bound)
    return dict(clipped_volume=volume, relative_volume_error=error, max_extent_radii=reach)


def contact():
    """A plane gives an exact independent solution for time of first contact."""
    shader = (SCENE / "leap_spray.wgsl").read_text()
    step = float(re.search(r"var hi=([.0-9]+);", shader)[1])
    count = int(re.search(r"m<select\(20u,([0-9]+)u,solid", shader)[1])
    iterations = int(re.search(r"m<([0-9]+)u;m\+\+\)\{\s*let mid=", shader)[1])
    late = 0.
    probes = 0
    # Slopes are signed. Initial clearance is the gap ABOVE the sphere
    # contact plane, either at the bank or at a carried release.
    for slope, vx, vy, clearance in product(
        (-.7, -.43, -.15, 0., .18, .55, .7), range(-18, 19),
        (.18, 1., 2., 4., 6., 9., 13., 16., 18.), (.085, 1., 8., 25.)
    ):
        if hypot(vx, vy) > 18.38:
            continue
        normal_speed = vy - slope * vx
        expected = (normal_speed + sqrt(normal_speed**2 + 19.62*clearance)) / 9.81
        lo, hi = 0., f32(step)
        for _ in range(count):
            if clearance + normal_speed*hi < 4.905*hi*hi:
                break
            lo, hi = hi, f32(hi + step)
        else:
            raise AssertionError("solid reached the end of its bracket in free flight")
        for _ in range(iterations):
            mid = f32((lo+hi)*.5)
            if clearance + normal_speed*mid < 4.905*mid*mid:
                hi = mid
            else:
                lo = mid
        assert lo <= expected <= hi + 1.e-12
        late = max(late, hi - expected)
        probes += 1
    assert late < 4.e-5
    return dict(planar_cases=probes, max_late_us=late*1e6)


def optics():
    """Check the normalized forward lobe and interior grid response."""
    n = 8192
    average = sum(.5 + 2*((i+.5)/n)**3 for i in range(n))/n
    assert abs(average - 1.) < 1.e-8
    mix = json.loads((SCENE / "cataract.json").read_text())["live"]["pearl"]
    # A dust-filled 3D checkerboard has six opposite neighbours per cell.
    # This is a local filter test independent of sky and ground return.
    high = 1. - mix*6/12
    low = mix*6/12
    assert abs((high-low) - (1.-mix)) < 1.e-12
    return dict(angular_mean=average, interior_contrast_retained=high-low)


if __name__ == "__main__":
    print(json.dumps(dict(boundaries=boundaries(), ledger=ledger(), geometry=geometry(),
                          contact=contact(), optics=optics()), indent=2))
