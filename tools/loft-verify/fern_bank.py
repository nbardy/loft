"""Score the raw Measurements table from scenes/fern_bank/verify."""
import math
import struct
import sys
from pathlib import Path

rows = list(struct.iter_unpack("<8f", Path(sys.argv[1]).read_bytes()))
if len(rows) != 4380:
    sys.exit(f"expected 4380 rows, got {len(rows)}")
bad = [i for i, row in enumerate(rows) if not all(map(math.isfinite, row))]
if bad:
    sys.exit(f"{len(bad)} nonfinite rows, first at {bad[0]}")
print(f"{len(rows)} finite rows")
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


check("axial mip max RGBA error", max(abs(x-y) for i in range(256)
      for x, y in zip(rows[i], ray_mean(i))), 2e-7)
lifts = [1000 * (rows[i+1][4] - rows[i][4]) for i in range(0, 256, 2)]
check("calcite lift min mm", min(lifts), 3.60002, 3.59998)
check("calcite lift max mm", max(lifts), 3.60002, 3.59998)
check("cavity error", max(abs(r[5] - (.5 + .5*(i % 2))) for i, r in enumerate(rows[:256])), 2e-6)
check("karst unit error", max(abs(r[7]-1) for r in rows[:256]), 2e-6)
check("bedrock unit error", max(abs(math.hypot(*r[4:7])-1) for r in rows[256:]), 2e-6)

# Each face lists u-, u+, v-, v+. Reverse the partner where the axes disagree.
pairs = [(0,19,-1), (1,11,1), (2,7,1), (3,15,-1), (20,18,1), (21,10,-1),
         (22,14,-1), (23,6,1), (4,17,1), (5,8,1), (9,12,1), (13,16,1)]
edges = [rows[i:i+81] for i in range(256, 2200, 81)]
for label, k in (("position m", 0), ("normal", 4)):
    check("edge gap " + label, max(math.dist(a[k:k+3], b[k:k+3]) for i, j, d in pairs
          for a, b in zip(edges[i], edges[j][::d])), 2e-7)

errors = []
for i in range(2200, 3224, 4):
    anchor, a, b, c = rows[i:i+4]
    if i % 8 == 4:
        b, c = c, b
    expected = [(x + 4*y + 3*z) / 8 for x, y, z in zip(a, b, c)]
    errors.append((math.dist(anchor[:3], expected[:3]), math.dist(anchor[4:7], unit(expected[4:7]))))
check("anchor position m", max(e[0] for e in errors), 2e-6)
check("anchor normal", max(e[1] for e in errors), 3e-5)

angles = []
for i in range(3224, 4376, 9):
    fine = stencil(*rows[i+1:i+5])
    coarse = stencil(*rows[i+5:i+9])
    if degrees(fine, coarse) <= .1:
        angles.append(degrees(rows[i][4:7], fine))
check("converged stencils", len(angles), 128, 120)
check("max normal degrees", max(angles, default=math.inf), .25)

rounded, cleaved, eroded, lip = rows[-4:]
check("front profile error mm", 1000 * math.dist([r[2] for r in rows[-4:-1]], [.63, .64940577, .46143519]), .02)
check("recess mm", 1000 * (cleaved[2] - eroded[2]), 187.99, 187.95)
check("seam distance m", abs(eroded[3]), 2e-7)
check("empty slot", eroded[7], 1., .99999)
check("lip normal y", lip[5], -.6, -1.)
sys.exit(bool(failures))
