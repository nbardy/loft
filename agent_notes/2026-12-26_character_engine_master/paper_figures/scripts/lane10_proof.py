"""Draw the Lane 10 scientific figure directly from the saved facet benchmark."""
from functools import cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageColor, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
W, H, SS = 3000, 2150, 2
INK, MUTED, RULE, PAPER = '#162e3d', '#506570', '#ccd7d9', '#fdfdfb'
OURS, BLIND, PROXY, DIFFUSE = '#007667', '#b45319', '#585592', '#8b4e63'
FAMILIES = ('Pore', 'Wrinkle', 'Hide', 'Bronze')
LABELS = ('Skin pore', 'Deep wrinkle', 'Hide fissure', 'Bronze dimple')
MATERIALS = ('#c57c62', '#88728a', '#587d69', '#ad7535')


@cache
def font(size, style):
    apple, linux = {
        'text': ('Arial.ttf', 'DejaVuSans.ttf'),
        'bold': ('Arial Bold.ttf', 'DejaVuSans-Bold.ttf'),
        'serif': ('Georgia.ttf', 'DejaVuSerif.ttf'),
    }[style]
    for filepath in (Path('/System/Library/Fonts/Supplemental') / apple,
                     Path('/usr/share/fonts/truetype/dejavu') / linux,
                     Path('C:/Windows/Fonts') / apple.replace('Arial Bold', 'arialbd')):
        if filepath.is_file():
            return ImageFont.truetype(str(filepath), size * SS)
    raise FileNotFoundError(f'Figure requires {apple} or {linux}')


def text(x, y, value, size=25, color=INK, style='text', anchor='lm', width=None):
    s = str(value)
    face = font(size, style)
    if width and face.getlength(s) > width * SS:
        face = font(int(size * SS * width / face.getlength(s)), style)
    draw.text((round(x * SS), round(y * SS)), s, font=face, anchor=anchor, fill=color)


def line(x, y, x2, y2, color=RULE, weight=1.5):
    draw.line(tuple(round(a * SS) for a in (x, y, x2, y2)), fill=color, width=round(weight * SS))


def box(x, y, x2, y2, color):
    draw.rectangle(tuple(round(a * SS) for a in (x, y, x2, y2)), fill=color)


def dot(x, y, color, r=6):
    draw.ellipse(tuple(round(a * SS) for a in (x-r, y-r, x+r, y+r)), fill=color)


def heading(x, y, letter, title, width):
    text(x, y, letter, 36, OURS, 'bold')
    text(x+52, y, title, 35, INK, 'bold', width=width-52)


def ticks(peak, count=5):
    """Use the same linear scale for all marks in a comparison."""
    base = 10.0 ** np.floor(np.log10(max(peak, 1e-10) / count))
    step = next(b * base for b in (1, 2, 2.5, 5, 10) if count*b*base >= peak)
    return step * np.arange(max(1, int(np.ceil(peak/step))) + 1)


def number(v):
    return '0' if v == 0 else f'{v:.2e}'.replace('e-0', 'e-').replace('e+0', 'e+')


def mesh(tri, x, y, width, height, tint):
    """Orthographic depth test on actual facets, including self-occluded necks."""
    width, height = width * SS, height * SS
    xy = tri[:, :, :2].reshape(-1, 2)
    # Align the long axis, then turn the view slightly off-axis to show curvature.
    axis = np.linalg.eigh(np.cov(xy.T))[1][:, -1]
    angle = np.arctan2(axis[1], axis[0]) + .24
    c, s = np.cos(angle), np.sin(angle)
    u, v = np.cos(.91), np.sin(.91)
    projected = tri @ np.array([[c, s, 0], [s*v, -c*v, -u], [s*u, -c*u, v]]).T
    lo, hi = (op(projected[:, :, :2], axis=(0, 1)) for op in (np.min, np.max))
    projected[:, :, :2] -= (lo+hi)/2
    projected *= np.min((np.array([width, height])-4) / (hi-lo))
    projected[:, :, :2] += (width/2, height/2)
    rgb = np.full((height, width, 3), ImageColor.getrgb(PAPER), dtype=np.uint8)
    depth = np.full((height, width), -np.inf)
    base = np.array(ImageColor.getrgb(tint), dtype=float)
    for facet, p in zip(tri, projected):
        x0, y0 = np.floor(p[:, :2].min(0)).astype(int)
        x1, y1 = np.ceil(p[:, :2].max(0)).astype(int)
        a, b, d = p[0], p[1]-p[0], p[2]-p[0]
        normal = np.cross(b, d)
        det = normal[2]
        if abs(det) < 1e-9:
            continue
        normal /= np.copysign(np.linalg.norm(normal), det)
        yy, xx = np.ogrid[y0:y1, x0:x1]
        xx, yy = xx+.5-a[0], yy+.5-a[1]
        j = (xx*d[1]-yy*d[0]) / det
        k = (yy*b[0]-xx*b[1]) / det
        i = 1-j-k
        z = a[2] + j*b[2] + k*d[2]
        old = depth[y0:y1, x0:x1]
        mask = (i >= 0) & (j >= 0) & (k >= 0) & (z > old)
        old[mask] = z[mask]
        # Subtle linework keeps each input triangle identifiable at print size.
        lengths = np.linalg.norm(np.diff(p[[1, 2, 0, 1], :2], axis=0), axis=1)
        margin = abs(det) * np.minimum(np.minimum(i/lengths[0], j/lengths[1]), k/lengths[2])
        edge = .64 + .36 * np.clip(margin[mask]/(1.25*SS), 0, 1)
        light = max(0., normal @ [-.44, -.65, .62])
        cavity = np.clip(facet[:, 2].mean()/tri[:, :, 2].min(), 0, 1)
        shade = base*(.60 + .53*light) + 55*light**3
        shade *= 1-.42*cavity
        rgb[y0:y1, x0:x1][mask] = np.clip(edge[:, None]*shade, 0, 255)
    canvas.paste(Image.fromarray(rgb), (round(x*SS), round(y*SS)))


def section(tri, x, y, width, height, color):
    """Intersect the actual mesh near its deepest vertex, preserving x:z scale."""
    xy = tri[:, :, :2].reshape(-1, 2)
    _, axes = np.linalg.eigh(np.cov(xy.T))
    horiz = tri[:, :, :2] @ axes[:, -1]
    side = tri[:, :, :2] @ axes[:, 0]
    # Avoid a plane exactly through a vertex, where duplicate edges are ambiguous.
    side -= side.ravel()[tri[:, :, 2].argmin()] + np.ptp(side)*1e-7
    section_xy = np.stack([horiz, -tri[:, :, 2]], axis=-1)
    cuts = []
    for pts, level in zip(section_xy, side):
        ids = np.flatnonzero((level < 0) != (np.roll(level, -1) < 0))
        if len(ids) == 2:
            other = (ids+1) % 3
            t = (level[ids] / (level[ids] - level[other]))[:, None]
            cuts.append(pts[ids] + t*(pts[other]-pts[ids]))
    cuts = np.array(cuts)
    span = np.ptp(cuts[:, :, 0])
    depth = np.max(cuts[:, :, 1])
    scale = min(width/span, height/depth)
    cuts[:, :, 0] -= cuts[:, :, 0].min() + span/2
    cuts = cuts*scale + [x, y]
    line(x-width/2, y, x+width/2, y, RULE, 1.5)
    for p, q in cuts:
        line(*p, *q, color, 3.8)


def geometries(data):
    heading(90, 232, 'A', 'Triangulated cavity walls', 1650)
    text(90, 281, 'Representative meshes and true-aspect sections near their deepest points. Each view has its own scale.',
         25, MUTED, width=1660)
    for j, (name, color) in enumerate(zip(LABELS, MATERIALS)):
        x = 295 + 424*j
        tri = data[f'tri{j}']
        mesh(tri, x-185, 313, 370, 239, color)
        section(tri, x, 577, 324, 98, color)
        text(x, 716, name, 28, INK, 'bold', 'mm')
        text(x, 752, f'{len(tri):,} triangles', 23, MUTED, anchor='mm')


def directions(data):
    heading(1850, 232, 'B', 'Unequal angular ports', 1050)
    text(1850, 281, 'The same cosine-weighted bins collect incoming and outgoing flux.', 25, MUTED, width=1060)
    cx, cy, radius = 2060, 499, 173
    edges = np.array([-45, 45, 180, 315])
    w = data['w']
    if not np.allclose(w, np.array([6, 9, 9, 10, 15, 15])/64):
        raise ValueError('Directional diagram needs the six specified aperture weights.')
    for band, r in ((1, radius), (0, radius*np.sqrt(.375))):
        bbox = tuple(round(q*SS) for q in (cx-r, cy-r, cx+r, cy+r))
        for j in range(3):
            draw.pieslice(bbox, -int(edges[j+1]), -int(edges[j]),
                          fill=('#256e71', '#b6dcd3')[band], outline=PAPER, width=3*SS)
    for i in range(6):
        j = i % 3
        a = np.deg2rad(.5*(edges[j]+edges[j+1]))
        r = (64, 139)[i//3]
        text(cx+r*np.cos(a), cy-r*np.sin(a), i+1, 27, PAPER if i < 3 else INK, 'bold', 'mm')
    text(cx, 716, 'Projected hemisphere', 26, INK, 'bold', 'mm')
    text(cx, 752, 'Radial split at sin² θ = 3/8', 23, MUTED, anchor='mm')
    # Raw symmetric powers are reciprocal. Dividing each row by its own
    # unequal port weight would conceal that symmetry in the plot.
    S = 100 * data['S'].mean(axis=(0, 1))
    x0, y0, step = 2416, 342, 55
    for i in range(6):
        text(x0-23, y0+(i+.5)*step, i+1, 21, MUTED, 'bold', 'mm')
        text(x0+(i+.5)*step, y0-20, i+1, 21, MUTED, 'bold', 'mm')
        for j in range(6):
            x, y = x0+j*step, y0+i*step
            f = S[i, j] / S.max()
            rgb = np.rint((1-f)*np.array([238, 246, 242])+f*np.array([14, 89, 91]))
            box(x+1, y+1, x+step-1, y+step-1, tuple(map(int, rgb)))
            text(x+step/2, y+step/2, f'{S[i,j]:.2f}', 19, INK if f < .54 else PAPER, 'bold', 'mm', 51)
    mid = x0+3*step
    text(mid, 716, 'Mean reciprocal power', 26, INK, 'bold', 'mm')
    text(mid, 752, 'Full facets, % of unit aperture flux', 23, MUTED, anchor='mm')


def comparison(data):
    heading(90, 847, 'C', 'Error against full facet transport', 1650)
    text(90, 898, 'Maximum absolute transfer error per edit, in percentage points (pp). Dots show means. Caps show the 95th percentile.',
         24, MUTED, width=1660)
    methods = [('blind', 'Blind', BLIND), ('heitz', 'Heitz-style', PROXY), ('error', 'Packed', OURS)]
    groups = [data['family'] == name for name in FAMILIES] + [np.ones(48, dtype=bool)]
    values = np.array([[(data[key][sel].mean(), np.percentile(data[key][sel], 95))
                        for key, _, _ in methods] for sel in groups])
    scale = ticks(values.max(), 6)
    xpos = lambda v: 330 + 875*v/scale[-1]
    box(80, 1303, 1755, 1385, '#ecf4f0')
    text(90, 954, 'Cavity', 24, MUTED, 'bold')
    for v in scale:
        x = xpos(v)
        text(x, 954, f'{v:g}', 22, MUTED, anchor='mm')
        line(x, 978, x, 1384)
    for j, (_, name, color) in enumerate(methods):
        text(1350+163*j, 954, name, 24, color, 'bold', 'mm', 154)
    for i, label in enumerate((*LABELS, 'All edits')):
        y = 1018 + i*81
        text(90, y, label, 26, INK, 'bold' if i == 4 else 'text', width=218)
        for j, (_, _, color) in enumerate(methods):
            mean, p95 = values[i, j]
            yp = y+(j-1)*20
            start, end = xpos(mean), xpos(p95)
            line(start, yp, end, yp, color, 3)
            line(end, yp-6, end, yp+6, color, 3)
            dot(start, yp, color, 6.8)
            text(1350+163*j, y, f'{mean:.3f}', 25, color, 'bold' if i == 4 else 'text', 'mm')
    blind, proxy, ours = values[-1, :, 0]
    text(90, 1424, f'Mean error ratios    /    Blind ÷ packed   {blind/ours:.2f}×        Heitz-style ÷ packed   {proxy/ours:.2f}×',
         25, INK, 'bold', width=1180)
    text(1747, 1424, 'Table gives means in pp', 23, MUTED, anchor='rm', width=420)


def gloss(data):
    heading(1850, 847, 'D', 'Sensitivity to the glossy wall model', 1050)
    text(1850, 898, 'Each pair shows one cavity averaged across 32 edits against its glossy reference.', 24, MUTED, width=1060)
    order = np.argsort(data['f0'], kind='stable')
    a, b = (data[key].mean(1)[order] for key in ('no_gloss', 'error'))
    for x, color, name in [(1860, DIFFUSE, 'Diffuse only'), (2100, OURS, 'Packed glossy')]:
        dot(x, 950, color, 7)
        text(x+18, 950, name, 24, color, 'bold')
    text(2905, 950, 'Mean error (pp)', 23, MUTED, anchor='rm')
    scale = ticks(max(a.max(), b.max()))
    ypos = lambda v: 1320 - 332*v/scale[-1]
    for v in scale:
        y = ypos(v)
        text(1920, y, f'{v:g}', 22, MUTED, anchor='rm')
        line(1940, y, 2902, y)
    for k, x in enumerate(np.linspace(1954, 2888, len(order))):
        ya, yb = ypos(a[k]), ypos(b[k])
        line(x, ya, x, yb, '#9aacb1', 2.6)
        dot(x, ya, DIFFUSE, 6.6)
        dot(x, yb, OURS, 6.6)
        if k in (0, 9, 19, 28, 38, 47):
            text(x, 1356, f"{data['f0'][order[k]]:.3f}", 22, MUTED, anchor='mm')
    text(1850, 1424, 'Cavities sorted by Fresnel F0', 25, INK, 'bold', width=560)
    text(2905, 1424, f"GGX α   {data['alpha'].min():.2f} – {data['alpha'].max():.2f}", 24, MUTED, anchor='rm')


def bounds(data):
    heading(90, 1519, 'E', 'Certificate for each recoloring', 1070)
    error, cert = data['error'].ravel(), data['cert'].ravel()
    n = int((error-cert > 1e-9).sum())
    text(90, 1570, f'{n:,} of {len(error):,} errors exceed their bound by more than 1e-9 pp.', 24, MUTED, width=1050)
    xx, yy = ticks(cert.max(), 6), ticks(error.max(), 4)
    xpos = lambda v: 178 + 890*v/xx[-1]
    ypos = lambda v: 1915 - 253*v/yy[-1]
    text(90, 1619, 'Observed error (pp)', 23, MUTED, 'bold')
    for tick in yy:
        y = ypos(tick)
        text(157, y, f'{tick:g}', 21, MUTED, anchor='rm')
        line(178, y, 1068, y)
    for tick in xx:
        x = xpos(tick)
        text(x, 1947, f'{tick:g}', 21, MUTED, anchor='mm')
        line(x, 1662, x, 1915)
    # The axes use different display units per pixel. Draw equality in data space.
    top = min(xx[-1], yy[-1])
    line(xpos(0), ypos(0), xpos(top), ypos(top), BLIND, 3.2)
    line(760, 1619, 812, 1619, BLIND, 3.2)
    text(828, 1619, 'Error = bound', 23, BLIND, 'bold')
    for x, y in zip(xpos(cert), ypos(error)):
        dot(x, y, OURS, 3.4)
    text(623, 1999, 'Certified upper bound (pp)', 24, INK, 'bold', 'mm')


def audit(data):
    heading(1175, 1519, 'F', 'Numerical audit', 820)
    text(1175, 1570, 'Maximum absolute defects across 48 meshes.', 24, MUTED, width=805)
    items = [('Reciprocity, raw power', number(data['sym'].max())),
             ('Decoded row balance', number(data['row'].max())),
             ('White furnace, relative', number(data['white'].max())),
             ('Negative diagonals', f"{int(data['negative'].sum()):,}"),
             ('Edits bounded at 2.5 pp', f"{int((data['cert'] <= 2.5).sum()):,} / {data['cert'].size:,}")]
    for i, (name, value) in enumerate(items):
        y = 1648 + i*71
        line(1175, y-36, 1977, y-36)
        text(1175, y, name, 26, INK, width=525)
        text(1977, y, value, 28, OURS, 'bold', 'rm', 257)
    text(1175, 2001, 'White-furnace tolerance   1e-4', 23, MUTED)


def payload():
    heading(2070, 1519, 'G', 'Packed transport', 840)
    text(2070, 1570, 'Nine groups, six ports and 114 half-precision values.', 24, MUTED, width=837)
    parts = [('Group exchange', 72, '#285168'),
             ('Directional coupling', 108, OURS),
             ('Group areas', 18, '#b47b29'),
             ('Direct glossy paths', 30, PROXY)]
    x = 2070
    for _, size, color in parts:
        end = x+840*size/228
        box(x, 1613, end-2, 1660, color)
        x = end
    for i, (label, size, color) in enumerate(parts):
        y = 1707 + 62*i
        box(2070, y-9, 2088, y+9, color)
        text(2115, y, label, 26)
        text(2908, y, f'{size} B', 26, INK, 'bold', 'rm')
    line(2070, 1937, 2910, 1937, INK, 2)
    text(2070, 1990, 'Per cavity', 30, INK, 'bold')
    text(2908, 1990, '228 B', 43, OURS, 'bold', 'rm')


def main():
    global canvas, draw
    canvas = Image.new('RGB', (W*SS, H*SS), PAPER)
    draw = ImageDraw.Draw(canvas)
    with np.load(HERE / 'case_scores.npz', allow_pickle=False) as archive:
        data = {k: archive[k] for k in ('family', 'S', 'w', 'f0', 'alpha', 'error', 'blind', 'heitz',
                                        'cert', 'no_gloss', 'white', 'sym', 'row', 'negative',
                                        'tri0', 'tri1', 'tri2', 'tri3')}
    assert data['S'].shape == (48, 32, 6, 6)
    assert np.array_equal(data['family'], np.repeat(FAMILIES, 12))
    text(90, 54, 'APPEARANCE     /     DISCRETE 3D TRANSPORT', 23, OURS, 'bold')
    text(90, 125, 'Directional light in recolorable micro-cavities', 66, INK, 'serif', width=2020)
    text(2910, 66, '48 cavities  ×  32 pigment edits', 31, INK, 'bold', 'rm', 760)
    text(2910, 124, '1,536 transfer matrices per method', 27, MUTED, anchor='rm', width=760)
    for y in (182, 796, 1469, 2051):
        line(90, y, 2910, y, INK if y in (182, 2051) else RULE, 2)
    geometries(data)
    directions(data)
    comparison(data)
    gloss(data)
    bounds(data)
    audit(data)
    payload()
    text(90, 2096, 'Discrete angular quadrature   ·   Fixed GGX / Schlick walls   ·   The Heitz-style baseline is a height-independent multiple-scattering proxy.',
         23, MUTED, width=2210)
    text(2910, 2096, 'CPU evidence   /   GPU timing pending', 23, INK, 'bold', 'rm', 570)
    canvas.resize((W, H), Image.Resampling.LANCZOS).save(
        HERE / 'cavity_3d_glossy_proof.webp', quality=95, method=6)


if __name__ == '__main__':
    main()
