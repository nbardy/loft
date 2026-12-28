"""Score the raw Measurements table from scenes/fern_bank/verify."""
import math
import struct
import sys
from pathlib import Path

data = list(struct.iter_unpack("<8f", Path(sys.argv[1]).read_bytes()))
if len(data) != 73920:
    sys.exit(f"expected 73920 rows, got {len(data)}")
bad = [i for i, row in enumerate(data) if not all(map(math.isfinite, row))]
if bad:
    sys.exit(f"{len(bad)} nonfinite rows, first at {bad[0]}")
print(f"{len(data)} finite rows")
failures = []


def check(label, value, high, low=0.):
    passed = low <= value <= high
    print(f"{'ok' if passed else 'FAIL'}  {label} = {value:.8g}  [{low:g}, {high:g}]")
    if not passed:
        failures.append(label)


def ray_mean(mask):
    # Follow all 24 directed rays and return the first occupied child's RGBA.
    hits = []
    for stride in (1, 2, 4):
        for start in range(8):
            for i in (start, start ^ stride):
                if mask & (1 << i):
                    hits.append((i & 1, (i >> 1) & 1, i >> 2, 1))
                    break
    return [sum(hit[c] for hit in hits) / 24 for c in range(4)]


def unit(v):
    size = math.hypot(*v)
    if not size:
        sys.exit("degenerate normal or position stencil")
    return tuple(x / size for x in v)


def stencil(a, b, c, d):
    x, y, z = (a[i] - b[i] for i in range(3))
    u, v, w = (c[i] - d[i] for i in range(3))
    return unit((y*w-z*v, z*u-x*w, x*v-y*u))


def degrees(a, b):
    return math.degrees(2 * math.asin(min(1., math.dist(a, b) / 2)))


def lambert(x, y, z):
    # Cosine convolution acts diagonally on degrees 0, 1, 2.
    linear = .36*x - .22*y + .25*z
    quad = .31*(x*x-z*z) - .28*(y*y-z*z) + .18*x*y - .36*y*z + .22*z*x
    return .75, .65 + 2*linear/3, 1 + quad/4


def check_anchors(rows, tolerance):
    errors = []
    for i in range(0, len(rows), 4):
        anchor, a, b, c = rows[i:i+4]
        if i % 8 == 4:
            b, c = c, b
        expected = [(x + 4*y + 3*z) / 8 for x, y, z in zip(a, b, c)]
        errors.append((math.dist(anchor[:3], expected[:3]), math.dist(anchor[4:7], unit(expected[4:7]))))
    check("anchor position m", max(e[0] for e in errors), tolerance)
    check("anchor normal", max(e[1] for e in errors), 3e-5)


def percentile(values, q):
    ordered = sorted(values)
    return ordered[round(q * (len(ordered) - 1))]


def zero_direction(row):
    normal = unit((-row[1], 1., -row[2]))
    sun = (-.64, .60, .48)
    cosine = sum(x*y for x, y in zip(normal, sun))
    transmitted = math.sqrt(1 - (1 - cosine**2)/1.333**2)
    return [x/1.333 + (transmitted - cosine/1.333)*y for x, y in zip(sun, normal)]


waves = data[42424:42936]
for label, rows in (("straight", waves[:256]), ("curved", waves[256:])):
    errors = [math.dist(r[1:3], r[4:6]) for r in rows]
    check(f"{label} wave slope max error", max(errors), .00025)
    check(f"{label} wave slope RMS error", math.hypot(*errors)/16, .00005)
check("peak current-induced slope change", max(math.dist(a[1:3], b[1:3])
      for a, b in zip(waves[:256], waves[256:])), .7, .016)

focus = data[42936:67768]
check("submerged unit direction error", max(abs(math.hypot(*r[:3])-1) for r in focus), 2e-6)
check("entry displacement error m", max(math.dist(r[4:7], [r[3]*v for v in r[:3]])
      for r in focus), 3e-6)
check("path length error m", max(abs(r[3]-math.hypot(*r[4:7])) for r in focus), 3e-6)
check("zero-depth Snell error", max(math.dist(zero_direction(w), r[:3])
      for w, r in zip(waves[256:], focus[:256])), 3e-6)
check("zero-depth gain error", max(abs(r[7]-1.) for r in focus[:256]), 2e-6)
check("zero-depth path m", max(abs(r[3]) for r in focus[:256]), 2e-6)
check("gain outside cubic bound", sum(not .05686 <= r[7] <= 5.05640 for r in focus), 0)
for block in range(6):
    depth = (.08, .35, 1.10)[block % 3]
    start = 256+block*4096
    rows = focus[start:start+4096]
    gains = [r[7] for r in rows]
    mean = math.fsum(gains)/len(gains)
    rms = math.sqrt(math.fsum((x-mean)**2 for x in gains)/len(gains))
    print(f"Focus at {depth:g} m depth, {(3, 19)[block//3]} mm pixels, SD {rms:.5f}")
    check("plane intersection error m", max(abs(r[5]-depth) for r in rows), 2e-6)
    check("mean gain", mean, 1.05, .95)
    if block==1:
        check("resolved gain SD", rms, .60, .10)

# Independent ballistic prediction in world metres and seconds.
scale = .436/.72
initial = .43*math.sqrt(scale)
ages = [(math.sqrt(initial**2+19.62*(2.56-y))-initial)/9.81
        for y in (2.56, 2.40, 1.92, 1.44, .96, .48, .08, 0.)]
speed = .732/ages[-1]
impact = math.hypot(speed, initial+9.81*ages[-1])
axis = data[67768:67776]
print(f"Ballistic prediction {ages[-1]:.6f} s, impact {impact:.5f} m/s")
check("flight and age error s", max(max(abs(r[0]-ages[-1]), abs(r[3]-t))
      for r, t in zip(axis, ages)), 2e-6)
check("speed error m/s", max(math.dist(r[1:3], (speed, impact)) for r in axis), 4e-6)
check("centreline error m", max(math.dist(r[4:7],
      (-.91, 2.56-initial*t-4.905*t*t, -11.50+speed*t)) for r, t in zip(axis, ages)), 3e-6)

rays = data[67776:]
check("negative extinction samples", sum(r[4]<0 for r in rays), 0)
for block, pixel in enumerate((3, 19)):
    losses = []
    print(f"Fall at {pixel} mm pixels, Y m | loss p10 p50 p90 | curtain Z m | ballistic Z m")
    for band, point in enumerate(axis[1:7]):
        start = 3072*block+512*band
        rows = rays[start:start+512]
        loss = [-math.expm1(-sum(r[:3])) for r in rows]
        total = math.fsum(r[0] for r in rows)
        centre = -11.5+math.fsum(r[3] for r in rows)/total if total>0 else math.inf
        levels = " ".join(f"{percentile(loss, q):.3f}" for q in (.1, .5, .9))
        print(f"  {point[5]:.2f} | {levels} | {centre:.4f} | {point[6]:.4f}")
        check("curtain centroid shift m", abs(centre-point[6]), .15)
        if band<4:  # Omit the rebound and vapour above the impact.
            losses.extend(loss)
    check("body loss p50", percentile(losses, .5), .85, .35)
    check("body loss p90", percentile(losses, .9), .97)
    check("body loss p90-p10", percentile(losses, .9)-percentile(losses, .1), 1., .25)
    jitter = [abs(math.exp(-r[5])-math.exp(-r[6])) for r in rays[3072*block:3072*(block+1)]]
    print(f"  Shifted 64-step loss difference p95 = {percentile(jitter, .95):.5g}")


for seed, offset in ((17, 41528), (17+184*641, 41976)):
    print(f"Bridge key {seed}")
    strips = data[offset:offset+192]
    check("nonfinite vertices", sum(r[0] for r in strips), 0.)
    check("vertex unit error", max(r[1] for r in strips), 2e-6)
    check("paired edge position or normal gap", max(r[2] for r in strips), 0.)
    check("minimum area m² (caps signed)", min(r[3] for r in strips), .02, 1e-8)
    check_anchors(data[offset+192:offset+448], 8e-6)
    # Across the full depth, each half reports its farthest incursion towards X=0.
    for j, (level, low, high) in enumerate(((0., 1.10, 1.70), (.6, .83, 1.52), (.9, .23, 1.02)), 4):
        west = max(r[j] for k, r in enumerate(strips) if k % 96 < 48)
        east = -max(r[j] for k, r in enumerate(strips) if k % 96 >= 48)
        check(f"clear width at Y={level:g} m", east-west, high, low)
    check("clear height at X=0.18 m", -max(r[7] for r in strips), 1.42, .96)

grain, data = data[8760:41528], data[:8760]
check("field gradient error", max(math.dist(r[1:4], r[4:7]) for r in grain), .0025)
for i, expected in enumerate((.16035353, .58471454, .58471454, .58471454)):
    moment = math.fsum(r[i]**2 for r in grain)/len(grain)
    check(f"field {'fxyz'[i]} mean square", moment, expected*1.04, expected*.96)

check("axial mip max RGBA error", max(abs(x-y) for i in range(256)
      for x, y in zip(data[i], ray_mean(i))), 2e-7)
lifts = [1000 * (data[i+1][4] - data[i][4]) for i in range(0, 256, 2)]
check("calcite lift min mm", min(lifts), 3.60002, 3.59998)
check("calcite lift max mm", max(lifts), 3.60002, 3.59998)
check("cavity error", max(abs(r[5] - (.5 + .5*(i % 2))) for i, r in enumerate(data[:256])), 2e-6)
check("karst unit error", max(abs(r[7]-1) for r in data[:256]), 2e-6)

light, crust, film = data[4380:4428], data[4428:4556], data[4556:4636]
check("sector unit error", max(abs(r[3]-1) for r in light), 2e-6)
check("irradiance mean error", max(r[7] for r in light), 2e-6)
check("Lambert RGB error", max(math.dist(r[4:7], lambert(*r[:3])) for r in light), 3e-6)
check("crust gradient scaled error", max(math.dist(r[:3], r[4:7])/max(1., math.hypot(*r[:3]))
      for r in crust), .012)
check("crust peak slope", max(math.hypot(*r[:3]) for r in crust), 24., .1)
check("unresolved crust", max(math.hypot(*r[:4]) for r in crust if r[7] >= .046), 0.)
check("film normal error", max(abs(math.hypot(*r[:3])-1) for r in film), 2e-6)
check("film facing", min(r[7] for r in film), 1.000002, .01)
check("film roughness range", sum(not 0 < r[3] <= 1 for r in film), 0.)
check("film coverage span", max(r[6] for r in film) - min(r[6] for r in film), 1., .6)
# Quintic interpolation of [-1,1] values bounds the streak derivative by 2*15/8 per axis.
check("film residual slope", max(r[4] for r in film), .00081*3.75*math.hypot(23, 3.2, 18.3)+1e-5)

# Each face lists u-, u+, v-, v+. Reverse the partner where the axes disagree.
pairs = [(0,19,-1), (1,11,1), (2,7,1), (3,15,-1), (20,18,1), (21,10,-1),
         (22,14,-1), (23,6,1), (4,17,1), (5,8,1), (9,12,1), (13,16,1)]
for form, rows in enumerate((data[:4380], data[4380:]), 2):
    print(f"Form {form}")
    check("bedrock unit error", max(abs(math.hypot(*r[4:7])-1) for r in rows[256:]), 2e-6)
    edges = [rows[i:i+81] for i in range(256, 2200, 81)]
    for label, k in (("position m", 0), ("normal", 4)):
        check("edge gap " + label, max(math.dist(a[k:k+3], b[k:k+3]) for i, j, d in pairs
              for a, b in zip(edges[i], edges[j][::d])), 2e-7)

    check_anchors(rows[2200:3224], 2e-6)

    angles = []
    for i in range(3224, 4376, 9):
        fine = stencil(*rows[i+1:i+5])
        coarse = stencil(*rows[i+5:i+9])
        if degrees(fine, coarse) > .1:
            continue
        if form == 3:
            # Both symmetric stencils can converge to the average across a sharp lip.
            p, east, west, north, south = rows[i:i+5]
            if degrees(stencil(east, p, north, p), stencil(p, west, p, south)) > .5:
                continue
        angles.append(degrees(rows[i][4:7], fine))
    check("converged stencils", len(angles), 128, 120 if form == 2 else 70)
    check("max normal degrees", max(angles, default=math.inf), .25)

rounded, cleaved, eroded, lip = data[4376:4380]
check("front profile error mm", 1000 * math.dist([rounded[2], cleaved[2], eroded[2]], [.63, .64940577, .46143519]), .02)
check("recess mm", 1000 * (cleaved[2] - eroded[2]), 187.99, 187.95)
check("seam distance m", abs(eroded[3]), 2e-7)
check("empty slot", eroded[7], 1., .99999)
check("lip normal y", lip[5], -.6, -1.)
lower, slot, upper, shoulder = data[-4:]
check("broken seam distance m", abs(slot[3]), 2e-7)
check("broken empty slot", slot[7], 1., .99999)
check("broken centre z mm", 1000*slot[2], 594.346, 594.306)
check("broken recess %", 100*(1-slot[2]/.68443543), 16., 5.)
check("lower flank normal y", lower[5], 1., .1)
check("upper flank normal y", upper[5], -.1, -1.)
check("shoulder projection mm", 1000*(shoulder[2]-slot[2]), 180., 10.)
sys.exit(bool(failures))
