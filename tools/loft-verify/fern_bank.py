"""Score the raw Measurements table from scenes/fern_bank/verify."""
import math
import struct
import sys
from pathlib import Path

data = list(struct.iter_unpack("<8f", Path(sys.argv[1]).read_bytes()))
if len(data) != 106688:
    sys.exit(f"expected 106688 rows, got {len(data)}")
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


print("Four packed material ranges, every 11-bit texture address")
words = data[97472:105664]
check("packed position error m", max(abs(x) for row in words for x in row[:3]), 1.9e-5)
check("packed material tag error", max(abs(row[3]) for row in words), 0)
check("packed octahedral error", max(abs(x) for row in words for x in row[4:6]), 1.6e-5)
check("packed texture coordinate error", max(abs(x) for row in words for x in row[6:]), 8e-6)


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


def mean(values):
    values = list(values)
    return math.fsum(values) / len(values)


def fresnel(cosine, eta):
    # Independent angle form of the unpolarized dielectric equations.
    if cosine == 1:
        return ((eta-1)/(eta+1))**2
    a = math.acos(cosine)
    transmitted = eta * math.sin(a)
    if transmitted >= 1:
        return 1.
    b = math.asin(transmitted)
    return .5*((math.sin(a-b)/math.sin(a+b))**2 + (math.tan(a-b)/math.tan(a+b))**2)


def zero_direction(row):
    normal = unit((-row[1], 1., -row[2]))
    sun = (-.64, .60, .48)
    cosine = sum(x*y for x, y in zip(normal, sun))
    transmitted = math.sqrt(1 - (1 - cosine**2)/1.333**2)
    return [x/1.333 + (transmitted - cosine/1.333)*y for x, y in zip(sun, normal)]


print("First water crossings")
rays = data[105664:106688]
check("reference crossings absent", sum(r[5]<1 for r in rays), 0.)
check("grazing first hit m", abs(rays[0][0]-.44093265), 6e-6)
check("flat range error m", max(abs(r[0]-r[1]) for r in rays if r[4]==0), 2e-6)
check("vertical residual m", max(abs(r[2]) for r in rays), 6e-6)
# A ray can cross a narrow crest twice between adjacent search samples.
# Report branch selection separately from convergence on the chosen root.
for label, group in (("fold sweep", rays[:64]), ("air", rays[129::2]), ("underwater", rays[128::2])):
    missed = [r for r in group if r[6]>0 and r[0]>(r[1]+r[6])/2]
    width = max((r[6]-r[1] for r in missed), default=0.)
    peak = max((r[7] for r in missed), default=0.)
    print(f"{label} missed first {len(missed)}/{len(group)}, multiple entries {sum(r[5]>1 for r in group)}, "
          f"widest skipped interval {width*1000:.3f} mm, peak {peak*1e6:.2f} µm, "
          f"max range discrepancy {max(abs(r[0]-r[1]) for r in group)*1000:.3f} mm")
    check(label+" missed first crossings", len(missed), 0)
    single = [abs(r[0]-r[1]) for r in group if r[5]==1]
    if single:
        check(label+" single-entry p99 range error m", percentile(single, .99), 6e-6)


waves = data[42424:42936]
optics = data[73920:73984]
check("zero-footprint wave error", max(math.dist(r[:3], w[:3])
      for r, w in zip(optics, waves[256::4])), 2e-6)
check("one-metre wave residual", max(math.hypot(*r[4:7]) for r in optics), 0.)
for label, eta, j in (("air to water", 1/1.333, 3), ("water to air", 1.333, 7)):
    check(label+" Fresnel error", max(abs(r[j]-fresnel(i/63, eta))
          for i, r in enumerate(optics)), 4e-6)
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
    gain_mean = mean(gains)
    rms = math.sqrt(math.fsum((x-gain_mean)**2 for x in gains)/len(gains))
    print(f"Focus at {depth:g} m depth, {(3, 19)[block//3]} mm pixels, SD {rms:.5f}")
    check("plane intersection error m", max(abs(r[5]-depth) for r in rows), 2e-6)
    check("mean gain", gain_mean, 1.05, .95)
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

rays = data[67776:73920]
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


print("Stream sand")
sand = data[73984:74752:2]
normals = data[73985:74752:2]
check("sand components outside [0,1]", sum(not 0 <= v <= 1 for r in sand for v in r), 0.)
check("sand and film unit error", max(abs(math.hypot(*r[j:j+3])-1)
      for r in normals for j in (0, 4)), 2e-6)
check("sand and film facing", min(min(r[1], r[5]) for r in normals), 1.000002, .01)
for start in (0, 192):
    dry, exposed, submerged = (sand[start+k:start+k+64] for k in (0, 64, 128))
    check("dry saturation", max(r[4] for r in dry), 0.)
    check("submerged saturation", min(r[4] for r in submerged), 1., 1.)
    check("dry or submerged coat", max(r[5] for r in dry+submerged), 0.)
    check("exposed coat mean", mean(r[5] for r in exposed), .89, .30)
    check("exposed/dry mean green", mean(r[1] for r in exposed)/mean(r[1] for r in dry), .82, .12)
slopes = [mean((r[0]**2+r[2]**2)/r[1]**2 for r in normals[i:i+64]) for i in (0, 192)]
check("resolved dry mean square slope", slopes[0], 1., .003)
check("80 mm / 0.2 mm RMS slope", math.sqrt(slopes[1]/max(1e-12, slopes[0])), .75)
check("dry roughness change", mean(r[3] for r in sand[192:256])-mean(r[3] for r in sand[:64]), .20, -.015)
crystals = data[74752:74912]
check("largest crystal coverage", max(r[3] for r in crystals[4::5]), 1., .15)
check("crystal quadrant error", max(abs(r[j]-mean(t[j] for t in crystals[5*i:5*i+4]))
      for i, r in enumerate(crystals[4::5]) for j in range(8)), 2e-5)

poses = []
for start in (74912, 75168):
    print(f"Orchid at {(start-74912)/128:g} s")
    blocks = data[start:start+192]
    check("invalid orchid vertices", sum(r[0] for r in blocks), 0.)
    check("orchid normal error", max(r[1] for r in blocks), 2e-6)
    check("minimum triangle area m²", min(r[2] for r in blocks), .001, 1e-12)
    counts = [sum(r[k] for r in blocks) for k in (4, 5, 6, 7, 3)]
    check("organ vertex count error", math.dist(counts, (1152, 1080, 2880, 864, 576)), 0.)
    joints = data[start+192:start+256]
    poses.append(joints)
    rings = [r for r in joints if r[3] == 1]
    check("stalk rings", len(rings), 29, 29)
    check("ring seam error", max(max(r[4], r[5], abs(1-r[7])) for r in rings), 2e-6)
    check("scape radius error m", max(abs(r[6]-.0078*.32*(1-.574*k/16))
          for k, r in enumerate(joints[:17])), 1e-6)
    attachments = []
    for k, stations in enumerate(((5,6), (8,9), (11,12), (14,), (15,), (16,))):
        j = 17+9*k if k<4 else 53+3*(k-4)
        attachments.append(min(math.dist(joints[j][:3], joints[s][:3]) for s in stations))
        attachments.extend(math.dist(joints[j+1][:3], r[:3])
                           for r in joints[j+2:j+(8 if k<4 else 3)])
    check("stalk and flower attachment m", max(attachments), 2e-6)
    check("lip offsets outside 0.70–1.10 mm", sum(not .0007 <= math.dist(joints[j+1][:3], joints[j+8][:3])
          <= .0011 for j in range(17, 53, 9)), 0.)
    check("leaf base to scape m", max(math.dist(r[:3], joints[0][:3]) for r in joints[59:]), .0095)
check("fixed root drift m", max(math.dist(poses[0][i][:3], poses[1][i][:3])
      for i in (0,59,60,61,62,63)), 2e-6)
check("wind tip shift mm", 1000*math.dist(poses[0][16][:3], poses[1][16][:3]), 21., 5.)


def fade(x):
    t = max(0., min(1., x))
    return t*t*(3-2*t)


pigment = data[75424:75584]
check("orchid pigment outside [0,1]", sum(not 0 <= v <= 1 for r in pigment for v in r), 0.)
check("orchid reflectance plus transmission", max(r[j]+r[j+4] for r in pigment for j in range(3)), 1.)
fork = fade(.25/.51)
expected = []
for j in range(80):
    rim = fade((abs((j%16+.5)/8-1)-.758)/.242)
    expected.append((.044+.38*.956*.138, (.86-.32*fork)*.174+.41*fork*.125,
                     .34*.371*(1-rim), .317, .179)[j//16])
check("coarse vein coverage error", max(abs(r[7]-v) for r, v in zip(pigment[80:], expected)), 2e-6)
check("peak vein change", max(abs(a[7]-b[7]) for a, b in zip(pigment[:80], pigment[80:])), 1., .2)


def projected_cap(a, s, steps):
    # Integrate horizontal chords of the projected cap, independently
    # of the shader's contour integral. y = s sin(t) resolves the rim.
    if s == 0:
        return 0.
    alpha = math.acos(a)
    c = math.sqrt(1-s*s)
    area = 0.
    for i in range(steps):
        h = s*math.cos((i+.5)*math.pi/(2*steps))
        r = math.hypot(c, h)
        delta = math.acos(c/r)
        lo, hi = alpha-delta, min(math.pi/2, alpha+delta)
        if lo < hi:
            area += h*r*(math.sin(hi)-math.sin(lo))
    return area/steps


print("Sphere occlusion")
caps = [row[k:k+4] for row in data[75584:75648] for k in (0, 4)]
check("partial-horizon pairs", sum(a<s for a, s, _, _ in caps), 49, 49)
check("signed cap projection", max(abs(p-m-a*s*s) for a, s, p, m in caps), 4e-6)
check("tangent limit", max(max(abs(p-s**3), abs(m)) for a, s, p, m in caps if a==s), 2e-7)
errors = []
for a, s, p, m in caps:
    for cosine, value in ((a, p), (-a, m)):
        fine = projected_cap(cosine, s, 1024)
        errors.append((abs(fine-projected_cap(cosine, s, 512)), abs(fine-value)))
check("chord integration refinement", max(e[0] for e in errors), 1e-7)
check("occlusion error", max(e[1] for e in errors), 3e-6)


print("Ribbons and bamboo")
tissues = data[75648:75808]
check("tissue channels outside [0,1]", sum(not 0 <= x <= 1 for r in tissues for x in r), 0.)
check("reflectance plus transmission", max(r[j]+r[j+4] for r in tissues for j in range(3)), 1.)
check("back transmission mismatch", max(math.dist(r[4:7], tissues[i+16][4:7])
      for i, r in enumerate(tissues) if i%32<16), 0.)
check("culm transmission", max(max(r[4:7]) for r in tissues[64:96]), 0.)
check("culm wrap", max(math.dist(tissues[i],tissues[i+7]) for i in range(64,96,8)), 1e-5)
slopes = data[75808:75840]
check("underside rib slope error", max(math.dist(r[2:4], (1.25*r[0], 1.25*r[1])) for r in slopes), 2e-6)
check("resolved slope", max(math.hypot(*r[:2]) for r in slopes), .5, .12)
check("ribbon underside change", max(math.dist(r[4:], (0.,0.,0.,.028)) for r in slopes), 1e-6)
narrow = .181/2
check("filtered midrib coverage", math.dist((tissues[12][7],tissues[44][7]),
      (narrow+.49*.17*(1-narrow), .0505/2)), 2e-6)

still, bent = data[75840:83520:2], data[75841:83520:2]
check("invalid or changing vertex attributes", sum(r[3] for r in bent), 0.)
check("unit normal error", max(r[7] for r in bent), 2e-6)
check("minimum triangle area m²", min(r[7] for r in still), .001, 1e-12)
counts = [sum(r[3]==k for r in still) for k in range(17,22)]
check("organ cell count error", math.dist(counts, (768,768,1276,900,128)), 0.)


def centre(points):
    return tuple(map(mean, zip(*points)))


for start, cols, label, limits in ((0,2,"fan",(.0078,.0174)), (768,6,"rosette",(.070,.188))):
    links, arcs, widths, roots, tips = [], [], [], [], []
    for offset in range(start, start+768, 16*cols):
        paths = []
        lengths = []
        for pose in (still, bent):
            rows = pose[offset:offset+16*cols]
            mid = rows[cols//2::cols]
            path = [r[:3] for r in mid]+[mid[-1][4:7]]
            paths.append(path)
            lengths.extend(math.dist(a,b) for a,b in zip(path,path[1:]))
            arcs.append(sum(lengths[-16:]))
            widths.append(math.dist(rows[8*cols][:3],path[8])/max(arcs[-1],1e-9))
        links.append(max(lengths)-min(lengths))
        roots.extend(math.dist(a,b) for a,b in zip(paths[0][:2],paths[1][:2]))
        tips.append(math.dist(paths[0][-1],paths[1][-1]))
    check(label+" arc length outliers", sum(not .347 <= s <= .713 for s in arcs), 0.)
    check(label+" midrib link spread m", max(links), 2e-6)
    check(label+" half-width / arc outliers", sum(not limits[0] <= w <= limits[1] for w in widths), 0.)
    check(label+" anchored link drift m", max(roots), 0.)
    check(label+" peak tip motion m", max(tips), .72, .01)


def bamboo(rows):
    # First and last corners of each cell bracket one longitudinal edge.
    check("shared culm ring gap m", max(math.dist(rows[i][4:7], rows[i+10][:3]) for i in range(950)), 0.)
    rings = [[r[:3] for r in rows[j:j+10]] for j in range(0,960,10)]
    rings.append([r[4:7] for r in rows[950:960]])
    axis = list(map(centre, rings))
    radius = [mean(math.dist(c,p) for p in ring) for c, ring in zip(axis,rings)]
    check("cap closure m", max(math.dist(axis[k],rows[j][:3]) for k,j in ((0,960),(-1,965))), 2e-6)
    check("minimum collar / waist", min(radius[i+1]/radius[i+3] for i in range(0,96,6)), 2., 1.14)
    check("tip / heel radius", radius[-1]/radius[0], .064, .061)
    sockets = []
    for spray in range(1098,2304,201):
        for rank, (offset, steps) in enumerate(((0,7),(71,5),(136,5))):
            j = spray+offset
            twig = [centre(r[:3] for r in rows[j:j+3])]
            twig.extend(centre(r[4:7] for r in rows[k:k+3]) for k in range(j,j+3*steps,3))
            if rank==0:
                main = twig
            else:
                sockets.append(min(math.dist(twig[0],main[k]) for k in (2*rank,2*rank+1)))
            sockets.extend(math.dist(node,rows[j+3*steps+10*k+1][:3])
                           for k,node in enumerate(twig[-5:]))
    check("bamboo fork and leaf socket gap m", max(sockets), 3e-6)
    return axis


rest, gust = bamboo(still[1536:]), bamboo(bent[1536:])
tip = [b-a for a,b in zip(rest[-1],gust[-1])]
check("bamboo tip travel m", math.hypot(*tip), .161, .077)
check("quadratic wind profile m", max(math.dist(b, [x+(a[1]/5)**2*d for x,d in zip(a,tip)])
      for a,b in zip(rest,gust)), 3e-6)


def water_reference(ray, row, channel):
    # Clip by ray direction, then integrate the original product of
    # transmittances. No effective decay rate or endpoint factorization.
    depth, dy = ray[3], ray[7]
    sigma, down = ray[channel], ray[channel+4]
    start, end = row[3], row[7]
    enter = max(0., depth/dy) if dy < 0 else 0.
    leave = min(end, depth/dy) if dy > 0 else end
    if dy == 0 and depth < 0:
        return 1., 0.
    through = math.exp(-sigma*max(0., leave-enter))
    near = max(enter, start)
    if near >= leave or sigma == 0:
        return through, 0.
    n = 2048
    step = (leave-near)/n

    def sample(j):
        t = near+step*j
        weight = 1 if j in (0,n) else 2+2*(j%2)
        return weight*math.exp(-sigma*(t-enter))*math.exp(-down*(depth-dy*t))

    return through, sigma*step/3*math.fsum(sample(j) for j in range(n+1))


print("Water column")
columns = [data[i:i+4] for i in range(83520,83584,4)]
errors = []
for ray, *segments in columns:
    for r in segments:
        for c in range(3):
            trans, scatter = water_reference(ray, r, c)
            loss = abs(r[c+4]-scatter)
            errors.append((abs(r[c]-trans), loss, loss/max(scatter,1e-10)))
for j, (label, limit) in enumerate((("transmission", 2e-6), ("scatter", 2e-6), ("relative scatter", 1e-5))):
    check("column "+label+" error", max(e[j] for e in errors), limit)
check("endpoint dependence on split", max(math.dist(a[:3], c[:3]) for _,a,b,c in columns), 0.)
check("split segment error", max(abs(a[j]-b[j]-c[j]) for _,a,b,c in columns for j in (4,5,6)), 3e-6)
ray, whole = columns[8][:2]
check("matched exponent limit", max(abs(whole[j+4]-2*s*math.exp(-2*s)) for j,s in enumerate(ray[:3])), 2e-6)
whole = columns[12][1]
check("uniform source balance", max(abs(1-whole[j]-whole[j+4]) for j in range(3)), 2e-6)


print("River dace")
fish = [data[i:i+3456] for i in range(83584,97408,3456)]
check("dace normal error", max(abs(math.hypot(*v[4:7])-1) for pose in fish for v in pose), 2e-6)
check("dace tag mismatches", sum(v[3] != (23 if i<1728 else 25 if i<2088 else 24)
      for pose in fish for i,v in enumerate(pose)), 0.)
faults, areas, facing, tail = [], [], [], []
for pose in fish:
    for lo, hi, boundary in ((0,1728,0), (1728,2088,24), (2088,3456,162)):
        # Count every oriented edge exactly once. Only the outer eye and
        # fin rims should lack a reversed partner at the same coordinates.
        edges = {(pose[i][:3],pose[i-i%3+(i+1)%3][:3]) for i in range(lo,hi)}
        faults.append(hi-lo-len(edges)+abs(sum((b,a) not in edges for a,b in edges)-boundary))
    for j in range(0,3456,3):
        p, q, r = pose[j:j+3]
        x, y, z = (q[k]-p[k] for k in range(3))
        u, v, w = (r[k]-p[k] for k in range(3))
        face = (y*w-z*v, z*u-x*w, x*v-y*u)
        areas.append(math.hypot(*face)/2)
        if j<1728:
            facing.append(sum(a*b for a,b in zip(unit(face),centre(t[4:7] for t in (p,q,r)))))
    tail.append(mean(v[0] for v in pose[1680:1728:3]))
check("edge pairing faults", sum(faults), 0.)
check("minimum dace area m²", min(areas), .001, 1e-12)
check("minimum hull orientation", min(facing), 1.000002, .01)
check("snout amplitude mm", 1000*math.hypot(fish[0][0][0],fish[1][0][0]), .701, .699)
check("peduncle amplitude mm", 1000*math.hypot(*tail[:2]), 8.90, 7.87)
check("half-cycle antisymmetry m", max(abs(a+b) for a,b in zip(tail,tail[2:])), 2e-6)
check("fork depth mm", min(1000*(p[2489][2]-max(p[2453][2],p[2516][2])) for p in fish), 20., 4.)
variation = [max(v[7] for v in rows)-min(v[7] for v in rows) for rows in zip(*fish)]
check("flank blue shift through stroke", max(variation[:1728]), .3, .001)
check("eye and fin colour drift", max(variation[1728:]), 1e-6)

skin = data[97408:97472]
check("dace channels outside [0,1]", sum(not 0 <= x <= 1 for r in skin for x in r), 0.)
check("grazing flank blue shift", skin[18][2]-skin[2][2], .15, .03)
check("coarse fin transmission error", max(abs(r[4]-.217*.808*(1-.529*.203)) for r in skin[40:48]), 2e-6)
check("fin ray contrast", skin[33][4]-skin[32][4], .08, .05)
check("iris minus pupil red", skin[49][0]-skin[52][0], .34, .33)
check("coarse iris albedo spread", max(math.dist(r[:3],skin[56][:3]) for r in skin[56:]), 2e-6)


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
