"""Generated lists for bruiser.loft: the terraces' trees (headland.ts `broadleaf` on terraces.ts groves) and its sea
growth (lib/growth.ts recipes placed by terraces.ts), as rounded cones in the Bruiser's body frame.

    uv run python scenes/reefback_lineup/reefback_gen.py --emit-loft   # rewrite the block between the markers

preview_bruiser_stilt.py imports `trees()`, `growth()` and `STACK_LEAN` so the CPU mirror reads the same lists. Hashes
are evaluated here in float64 (lib/growth.ts `chance`) and pasted as numbers, so the GPU never evaluates sin(4e4)."""
import math
import pathlib
import sys

TAU = 2.0 * math.pi
UP = (0.0, 1.0, 0.0)


def chance(seed):
    x = math.sin(seed * 127.1 + 311.7) * 43758.5453
    return x - math.floor(x)


def plus(a, b, k=1.0):
    return (a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k)


def unit(a):
    l = math.sqrt(a[0] ** 2 + a[1] ** 2 + a[2] ** 2)
    return (a[0] / l, a[1] / l, a[2] / l)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def rad(d):
    return d * math.pi / 180.0


# ---- the island's surface (bruiser.loft br_rim_y / br_hull_pt), body frame: island u = (b.x + 2.43, b.y, 0.9556 b.z) ----
def rim_y(x):
    t = min(max((x - -4.42) / (-1.12 - -4.42), 0.0), 1.0)
    s = t * t * (3.0 - 2.0 * t)
    return -0.85 + (-0.1875 - -0.85) * s


def body_of(u):
    return (u[0] - 2.43, u[1], u[2] / 0.9556)


def facing(G, bear):
    """A site on the hull at G (0 crown, 0.42 cap edge, 1 rim) and an island bearing: point and outward normal."""
    if G < 0.42:
        rho = G / 0.42 * 2.365
        x, z = rho * math.cos(bear), rho * math.sin(bear)
        yr = rim_y(x - 2.43)
        k = min(rho, 2.365) / 2.365
        y = 3.6 - 0.2 * (3.6 - yr) * k * k
        return body_of((x, y, z)), UP
    tc = min(max((G - 0.42) / 0.58, 0.0), 1.0)
    r = 4.3 * (0.55 + 0.45 * tc)
    x, z = r * math.cos(bear), r * math.sin(bear)
    yr = rim_y(x - 2.43)
    y = yr + (0.8 - 0.8 * tc) * (3.6 - yr)
    slope = 1.935 / (0.8 * (3.6 - yr))  # the cliff's radius falls 1.935 over its height: the normal leans up by that
    out = unit((math.cos(bear), slope, math.sin(bear) / 0.9556))
    return body_of((x, y, z)), out


# ---- lib/growth.ts, ported ----
def across(site):
    at, out = site
    level = math.hypot(out[0], out[2]) > 1e-3
    side = unit(cross(UP, out)) if level else (1.0, 0.0, 0.0)
    return side, unit(cross(out, side))


def barnacles(site, size, seed, count):
    side, rise = across(site)
    res = []
    for j in range(count):
        turn = TAU * (j / max(count - 1, 1) + 0.37 * chance(seed + j))
        far = 0.0 if j == 0 else size * (0.42 + 0.3 * chance(seed * 3 + j))
        r = size * (0.3 if j == 0 else 0.14 + 0.1 * chance(seed * 5 + j))
        root = plus(plus(plus(site[0], side, math.cos(turn) * far), rise, math.sin(turn) * far), site[1], -0.35 * r)
        lean = unit(plus(plus(plus(site[1], UP, 0.45), side, 0.5 * (chance(seed * 7 + j) - 0.5)), rise, 0.5 * (chance(seed * 11 + j) - 0.5)))
        axis = unit((lean[0], max(lean[1], 0.12), lean[2]))
        res.append(("barnacle", root, plus(root, axis, 1.15 * r), r, 0.42 * r))
    return res


def mussels(site, size, seed, count):
    side, rise = across(site)
    res = []
    for j in range(count):
        f = 0.0 if count == 1 else (j / (count - 1)) * 2 - 1
        long = size * (0.36 + 0.12 * chance(seed + j)) * (1 - 0.25 * abs(f))
        way = unit(plus(plus(plus(site[1], UP, 0.5), side, 1.1 * f), rise, 0.25 * (chance(seed * 3 + j) - 0.3)))
        root = plus(plus(site[0], side, 0.16 * size * f), site[1], -0.04 * size)
        res.append(("mussel", root, plus(root, way, long), 0.07 * size, 0.3 * long))
    return res


def coral(site, size, seed):
    side, rise = across(site)
    stem = unit(plus(site[1], UP, 0.7))
    top = plus(site[0], stem, 0.42 * size)
    twig = lambda a, way, long, ra, rb: ("coral", a, plus(a, way, long), ra, rb)
    res = [twig(plus(site[0], site[1], -0.08 * size), stem, 0.5 * size, 0.13 * size, 0.105 * size)]
    for k in (-1, 0, 1):
        way = unit(plus(plus(stem, side, 0.85 * k + 0.3 * (chance(seed + k + 5) - 0.5)), rise, 0.5 * (chance(seed + k + 9) - 0.5)))
        long = size * (0.5 - 0.08 * abs(k))
        end = plus(top, way, long)
        res.append(twig(top, way, long, 0.1 * size, 0.085 * size))
        for q in (-1, 1):
            res.append(twig(end, unit(plus(plus(way, side, 0.55 * q), UP, 0.35)), size * (0.26 + 0.1 * chance(seed + k * 3 + q)), 0.075 * size, 0.095 * size))
    return res


def fan(site, size, seed):
    side, _ = across(site)
    stem = unit(plus(site[1], UP, 0.9))
    root = plus(site[0], site[1], -0.05 * size)
    res = []
    for k in (-2, -1, 0, 1, 2):
        lean = 0.42 * k + 0.1 * (chance(seed + k + 3) - 0.5)
        way = unit(plus(stem, side, math.tan(lean)))
        long = size * (0.95 - 0.09 * abs(k))
        fork = plus(root, way, 0.6 * long)
        res.append(("coral", root, plus(root, way, 0.62 * long), 0.06 * size, 0.045 * size))
        for q in (-1, 1):
            res.append(("coral", fork, plus(fork, unit(plus(way, side, 0.32 * q)), 0.42 * long), 0.048 * size, 0.036 * size))
    return res


def kelp(site, size, seed, strands):
    side, rise = across(site)
    res = []
    for j in range(strands):
        f = 0.0 if strands == 1 else (j / (strands - 1)) * 2 - 1
        long = size * (0.9 + 0.5 * chance(seed + j))
        salt = chance(seed * 3 + j)
        knots = [plus(plus(plus(site[0], side, size * (0.28 * f + 0.16 * math.sin(1.9 * k + 6 * salt) * (1 if k > 0 else 0))), rise, -(k / 3) * long), site[1], 0.04 * size * (k + 1)) for k in range(4)]
        for k in range(3):
            res.append(("kelp", knots[k], knots[k + 1], size * (0.105 - 0.02 * k), size * (0.085 - 0.02 * k)))
    return res


def sprout(m, site, size, seed):
    kind = m[0]
    if kind == "barnacles":
        return barnacles(site, size, seed, m[1])
    if kind == "mussels":
        return mussels(site, size, seed, m[1])
    if kind == "coral":
        return coral(site, size, seed)
    if kind == "fan":
        return fan(site, size, seed)
    return kelp(site, size, seed, m[1])


# (motif, many, spread, size, sits)
RECIPES = {
    "seam": [(("barnacles", 6), 1, 0.55, 1.1, "middle"), (("mussels", 5), 1, 0.45, 1.1, "middle"), (("coral",), 1, 0.35, 0.85, "high"), (("kelp", 3), 1, 0.3, 1.2, "low")],
    "reef": [(("coral",), 1, 0.4, 0.9, "middle"), (("fan",), 1, 0.5, 1.1, "high"), (("mussels", 5), 1, 0.35, 0.9, "low"), (("barnacles", 4), 1, 0.7, 0.8, "middle")],
    "crust": [(("barnacles", 6), 2, 0.6, 1.05, "middle"), (("mussels", 3), 1, 0.3, 0.8, "low")],
    "bead": [(("barnacles", 4), 1, 0.0, 1.1, "middle")],
}
LIFT = {"low": -0.45, "middle": 0.0, "high": 0.4}


def cluster(recipe, site, size, seed):
    side, rise = across(site)
    res = []
    for i, (motif, many, spread, psize, sits) in enumerate(recipe):
        for j in range(max(1, round(many))):
            s = seed * 17 + i * 5 + j * 3
            turn = TAU * chance(s)
            far = spread * size * (0.5 + 0.5 * chance(s + 1))
            at = plus(plus(site[0], side, math.cos(turn) * far), rise, math.sin(turn) * far * 0.6 + LIFT[sits] * size * spread * 1.6)
            res += sprout(motif, (at, site[1]), size * psize * (0.85 + 0.3 * chance(s + 2)), s)
    return res


def run(curve, recipe, clusters, size, seed, thin=0.55, crowd=1.7, rests=1):
    gaps = []
    for g in range(rests):
        a = 0.25 + (0.75 * (g + 0.3 * chance(seed + g))) / rests
        gaps.append((a, a + 0.1 + 0.1 * chance(seed + g + 7)))
    res = []
    for k in range(clusters):
        even = 0.0 if clusters == 1 else (k + 0.35 * (chance(seed * 3 + k) - 0.5)) / (clusters - 1)
        raw = min(max(even, 0.0), 1.0) ** crowd
        gap = next((gp for gp in gaps if gp[0] < raw < gp[1]), None)
        t = raw if gap is None else gap[0] - 0.02 * k
        res += cluster(recipe, curve(max(t, 0.0)), size * (1 - thin * t), seed * 31 + k)
    return res


# numbers.ts terraces.plates [root bearing, sweep, half-width, tip G, thick] (degrees) in bruiser.loft's order.
PLATES = {"broad0": (34, 30, 36, 0.43), "broad1": (158, 34, 38, 0.42), "broad2": (272, 30, 33, 0.44),
          "blade0": (96, 18, 15, 0.56), "blade1": (212, 20, 12, 0.6), "blade2": (330, 24, 17, 0.54)}


def seam(a, b, high):
    fa, fb = PLATES[a], PLATES[b]

    def curve(t):
        G = 0.985 - t * (0.985 - high)
        s = max((1 - G) / (1 - (fa[3] + fb[3]) / 2), 0.0)
        gap = ((rad(fb[0]) - rad(fa[0])) % TAU + TAU) % TAU
        return facing(G, rad(fa[0]) + gap / 2 - rad((fa[1] + fb[1]) / 2) * s)
    return curve


def tip_of(name):
    r, sw, _, tip = PLATES[name]
    return facing(tip + 0.03, rad(r) - rad(sw) * 0.94)


# The light's foot in the body frame (bruiser.loft BrTowerFoot) on its mound (top 0.3 above the foot), the point's bearing.
FOOT = (-8.692, -0.85, -1.488)
MOUND_Y = -0.55
PB = rad(192.0)


def on_mound(far, toward, drop):
    return ((FOOT[0] + math.cos(toward) * far, MOUND_Y - drop, FOOT[2] + math.sin(toward) * far),
            unit((math.cos(toward) * 0.7, 0.7, math.sin(toward) * 0.7)))


def growth():
    g = []
    for k in range(3):
        g += cluster(RECIPES["crust"], on_mound(0.64 * 1.2, PB + 0.4 + k * 2.1, 0.12), 1.15 if k == 0 else 0.85, 500 + k)
    g += cluster(RECIPES["seam"], on_mound(1.3, PB - 0.9, 0.42), 1.3, 510)
    g += run(seam("broad0", "blade0", 0.62), RECIPES["seam"], 2, 1.35, 21, rests=0)
    g += run(seam("blade0", "broad1", 0.66), RECIPES["seam"], 2, 1.2, 22, thin=0.6, rests=0)
    g += run(seam("blade1", "broad2", 0.68), RECIPES["seam"], 1, 1.05, 23)
    g += run(seam("broad2", "blade2", 0.66), RECIPES["seam"], 1, 1.15, 24)
    # The shelf (bruiser.loft br_rock's shelf, top 0.62 over its middle): a reef at the tallest stack's foot.
    g += cluster(RECIPES["reef"], ((-5.0, -0.97, 4.6), UP), 1.2, 30)
    for k, name in enumerate(("broad0", "broad1", "broad2")):
        g += cluster(RECIPES["bead"], tip_of(name), 0.85, 40 + k)
    return g


# numbers.ts terraces.groves [G, bearing, trees]; headland.ts `broadleaf`.
GROVES = [(0.26, -60.0, 5), (0.3, 40.0, 4)]


def trees():
    """Each tree: trunk (a, b, ra, rb) and three crowns (centre, radius, lined)."""
    res = []
    for g, (G, bearing, count) in enumerate(GROVES):
        for k in range(count):
            turn = (k / count) * TAU + g
            far = 0.0 if k == 0 else 0.085
            foot, _ = facing(max(G + far * math.cos(turn), 0.04), rad(bearing) + (far * 5.5 * math.sin(turn)) / max(G * 4, 0.6))
            h = 1.15 + 0.4 * chance(g * 7 + k)
            salt = 40 + g * 10 + k
            lean = (0.25 * (chance(salt) - 0.5), 0.25 * (chance(salt + 1) - 0.5))
            top = (foot[0] + lean[0] * h, foot[1] + h, foot[2] + lean[1] * h)
            crowns = []
            for j, (dx, dy, dz, r) in enumerate(((0, 0.35, 0, 0.75), (0.45, 0.05, 0.3, 0.55), (-0.4, 0.1, -0.35, 0.6))):
                crowns.append(((top[0] + dx, top[1] + dy, top[2] + dz), r * h * 0.45, chance(salt * 3 + j) >= 0.5))
            res.append(((foot[0], foot[1] - 0.3, foot[2]), top, 0.16, 0.1, crowns))
    return res


# The stacks' leans (terraces.ts: 0.16 (hash(200 + k) - 0.5)).
STACK_LEAN = [0.16 * (chance(200 + k) - 0.5) for k in range(3)]


def _v(p):
    return f"[{p[0]:.4f}, {p[1]:.4f}, {p[2]:.4f}]"


def emit_loft():
    out = []
    for k, l in enumerate(STACK_LEAN):
        out.append(f"const BrLean{k} = {l:.4f}")
    tr = trees()
    out.append("# Nine broadleaf trees: a leaning trunk (round cone 0.16 to 0.1, 0.3 into the turf) and three crown blobs.")
    out.append("fn br_trunks[S](b: p3@S, o: p3@S) -> f {")
    out.append("  var d = 1e5")
    for a, bb, ra, rb, _ in tr:
        out.append(f"  d = min(d, round_cone(b, o + {_v(a)}, o + {_v(bb)}, {ra}, {rb}))")
    out.append("  d\n}")
    for name, want in (("br_crowns", None), ("br_crowns_lined", True)):
        out.append(f"fn {name}[S](b: p3@S, o: p3@S) -> f {{")
        out.append("  var d = 1e5")
        for *_, crowns in tr:
            for c, r, lined in crowns:
                if want is None or lined:
                    out.append(f"  d = min(d, sphere(b - (o + {_v(c)}), {r:.4f}))")
        out.append("  d\n}")
    gr = growth()
    for kind, fname in (("barnacle", "br_barnacles"), ("mussel", "br_mussels"), ("coral", "br_corals"), ("kelp", "br_kelp")):
        items = [s for s in gr if s[0] == kind]
        out.append(f"# {len(items)} {kind} cones.")
        out.append(f"fn {fname}[S](b: p3@S, o: p3@S) -> f {{")
        out.append("  var d = 1e5")
        for _, a, bb, ra, rb in items:
            out.append(f"  d = min(d, round_cone(b, o + {_v(a)}, o + {_v(bb)}, {ra:.4f}, {rb:.4f}))")
        out.append("  d\n}")
    out.append("fn br_growth[S](b: p3@S, o: p3@S) -> f = min(min(br_barnacles(b, o), br_mussels(b, o)), min(br_corals(b, o), br_kelp(b, o)))")
    return "\n".join(out)


if __name__ == "__main__":
    if "--emit-loft" in sys.argv:
        path = pathlib.Path(__file__).with_name("bruiser.loft")
        src = path.read_text()
        a = src.index("# BEGIN generated")
        a = src.index("\n", a) + 1
        b = src.index("# END generated")
        path.write_text(src[:a] + emit_loft() + "\n" + src[b:])
        print(f"wrote {len(growth())} growth cones, {len(trees())} trees")
