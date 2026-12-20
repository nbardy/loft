"""Round 3 page (planet-round3): the cloud over alpine without a grid. The photographs, the grid diagnosis and its
measure before and after, clips (alpine first, copied from round 2), a 7 / 10.25 / 12 s sheet, the usual measures,
the hull check, and 2400 stills beside the cloud photographs. study.cjs calls this after publish.py."""
import html, json, os, shutil, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import grid  # noqa: E402

plan = json.load(open(sys.argv[1]))
OUT = plan['out']
SMALL, LARGE = plan['small'], plan['large']
frames = {(j['variant'], j['graph'], round(j['time'], 4), j['size']): j['file'] for j in plan['jobs']}
frame = lambda n, g, t, s: frames.get((n, g, round(t, 4), s))
byname = {v['name']: v for v in plan['variants']}
ORDER = ['alpine', 'clean', 'cells', 'calm', 'flow']
live = [byname[n] for n in ORDER if frame(n, 'shot', 10.25, SMALL)]
REF = os.path.join(os.path.dirname(OUT), 'planet-round2', 'reference')
TIMES = [7, 10.25, 12]
for d in ('clips', 'big', 'pairs', 'grid'):
    os.makedirs(f'{OUT}/{d}', exist_ok=True)


def font(size):
    for f in ('/System/Library/Fonts/Supplemental/Arial.ttf', '/System/Library/Fonts/Helvetica.ttc'):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def strip(names, H, out):
    ims = [Image.open(f'{REF}/{n}').convert('RGB') for n in names]
    ims = [r.resize((round(r.width * H / r.height), H), Image.LANCZOS) for r in ims]
    s = Image.new('RGB', (sum(r.width for r in ims) + 12 * (len(ims) - 1), H), (13, 15, 17))
    x = 0
    for r in ims:
        s.paste(r, (x, 0))
        x += r.width + 12
    s.save(out, quality=95)


strip(['earth-day.webp', 'earth-night-a22.jpg', 'earth-night-a09.jpg'], 380, f'{OUT}/photographs.webp')
CLOUDS = ['cloud-open-cells', 'cloud-closed-cells', 'cloud-streets', 'cloud-front', 'cloud-cirrus', 'cloud-cyclone', 'cloud-popcorn', 'cloud-oblique']
strip([c + '.webp' for c in CLOUDS[:4]], 360, f'{OUT}/clouds-a.webp')
strip([c + '.webp' for c in CLOUDS[4:]], 360, f'{OUT}/clouds-b.webp')

# ---- the grid: cloud-only renders, measured by tile, before (alpine and its parts) and after
GRID = [('cloud-alpine', 'alpine (before)'), ('cloud-body', 'its body, psCloud'), ('cloud-wisps', 'its wisp weave'),
        ('cloud-calm', 'calm'), ('cloud-flow', 'flow'), ('cloud-cells', 'cells'), ('cloud-mix', 'mix')]
floor, blob = grid.isotropic_floor(1), grid.isotropic_floor(2, True)
gm = {}
F = font(30)
for name, label in GRID:
    row = []
    for t in TIMES:
        f = frame(name, 'bare', t, LARGE)
        if not f:
            continue
        Y = grid.lum(f)
        tiles = grid.measure(Y)
        a = np.array([[x[2], x[3]] for x in tiles])
        gm.setdefault(name, {})[f'{t:g}'] = {'H90': float(np.median(a[:, 0])), 'SG': float(np.median(a[:, 1])), 'tiles': len(tiles)}
        # 100% crop with each tile's A4 above the blob floor shown as a red frame, 3x contrast.
        img = np.clip(np.stack([Y] * 3, -1) * 3, 0, 1)
        for y, x, a4, _ in tiles:
            k = float(np.clip((a4 - blob[0]) / .3, 0, 1))
            if k > 0:
                img[y:y + 4, x:x + 256] = img[y + 252:y + 256, x:x + 256] = [k, 0, 0]
                img[y:y + 256, x:x + 4] = img[y:y + 256, x + 252:x + 256] = [k, 0, 0]
        row.append(Image.fromarray((img[:520, :1200] * 255).astype(np.uint8)))
    if row:
        s = Image.new('RGB', (1200 * len(row) + 8 * (len(row) - 1), 520))
        for i, r in enumerate(row):
            s.paste(r, (i * 1208, 0))
        ImageDraw.Draw(s).text((14, 10), label, font=F, fill=(255, 220, 120))
        s.save(f'{OUT}/grid/{name}.webp', quality=95)

# ---- sheet: one row per variant, 7 / 10.25 / 12 s
w, h, band = 1200, 520, 64
f19, f26 = font(19), font(26)
img = Image.new('RGB', (w * 3, (h + band) * len(live)), (12, 14, 16))
d = ImageDraw.Draw(img)
for r, v in enumerate(live):
    y = r * (h + band)
    d.text((14, y + 6), f"{v['id']} {v['name']}", font=f26, fill=(240, 220, 150))
    d.text((230, y + 6), v['what'][:230], font=f19, fill=(200, 205, 210))
    for c, t in enumerate(TIMES):
        fl = frame(v['name'], 'shot', t, SMALL)
        if fl:
            img.paste(Image.open(fl).convert('RGB'), (c * w, y + band))
        d.text((c * w + w - 110, y + band + 8), f'{t:g} s', font=f19, fill=(255, 255, 255))
img.save(f'{OUT}/sheet.webp', quality=95)
img.resize((1600, round(img.height * 1600 / img.width)), Image.LANCZOS).save(f'{OUT}/sheet-1600.webp', quality=95)

# ---- hull check, as in round 2
load = lambda fl: np.asarray(Image.open(fl).convert('RGB'), dtype=np.int16)
metrics = json.load(open(f'{OUT}/metrics.json'))
O, B = load(frame('original', 'shot', 10.25, SMALL)), load(frame('original', 'bare', 10.25, SMALL))
ship = np.abs(O - B).max(-1) > 8
for v in live:
    V, VB = load(frame(v['name'], 'shot', 10.25, SMALL)), load(frame(v['name'], 'bare', 10.25, SMALL))
    ds, db = np.abs(V - O).max(-1), np.abs(VB - B).max(-1)
    still = ship & (db <= 1)
    metrics.setdefault(v['name'], {}).update(hull_pixels=int(ship.sum()), hull_equal=float((ds[ship] == 0).mean()),
                                             hull_excess=int(((ds > db + 3) & ship).sum()),
                                             hull_still_max=int(ds[still].max()) if still.any() else 0)
metrics['grid'] = {'floor_fine': floor, 'floor_blobs': blob, **gm}
json.dump(metrics, open(f'{OUT}/metrics.json', 'w'), indent=1)

# ---- clips: alpine's from round 2, the rest from this round
clips = {}
r2 = os.path.join(os.path.dirname(OUT), 'planet-round2', 'clips', 'alpine.mp4')
if os.path.exists(r2):
    shutil.copyfile(r2, f'{OUT}/clips/alpine.mp4')
    clips['alpine'] = 'clips/alpine.mp4'
for c in plan['clips']:
    shutil.copyfile(c['mp4'], f"{OUT}/clips/{c['name']}.mp4")
    clips[c['name']] = f"clips/{c['name']}.mp4"

# ---- big stills and pairs beside the cloud photographs
bigs = []
for name in plan['big']:
    for t in (10.25, 12):
        fl = frame(name, 'shot', t, LARGE)
        if fl:
            Image.open(fl).convert('RGB').save(f'{OUT}/big/{name}-{t:g}.webp', quality=95)
            bigs.append((name, t))
pairs = []
for i, p in enumerate(json.load(open(os.path.join(HERE, 'pairs3.json')))):
    fl = frame(p['variant'], 'shot', p['time'], LARGE)
    if not fl:
        continue
    a = Image.open(fl).convert('RGB').crop(tuple(p['box']))
    b = Image.open(f"{REF}/{p['photo']}").convert('RGB').crop(tuple(p['photo_box']))
    b = b.resize((round(b.width * a.height / b.height), a.height), Image.LANCZOS)
    pair = Image.new('RGB', (a.width + b.width + 12, a.height), (13, 15, 17))
    pair.paste(a, (0, 0))
    pair.paste(b, (a.width + 12, 0))
    pair.save(f'{OUT}/pairs/{i}.webp', quality=95)
    pairs.append((i, p))


# ---- page
def ratio(m, k, base):
    return f"{m[k] / metrics[base][k]:.2f}" if k in m and k in metrics.get(base, {}) else '–'


gh = ''.join(f'<th>H90 {t:g} s</th>' for t in TIMES) + ''.join(f'<th>SG {t:g} s</th>' for t in TIMES)
grows = f'<tr><td>isotropic blobs (control)</td>{"".join(f"<td>{blob[0]:.3f}</td>" for _ in TIMES)}{"".join(f"<td>{blob[1]:.2f}</td>" for _ in TIMES)}</tr>'
for name, label in GRID:
    g = gm.get(name, {})
    grows += (f'<tr><td>{html.escape(label)}</td>' + ''.join(f"<td>{g[f'{t:g}']['H90']:.3f}</td>" if f'{t:g}' in g else '<td>–</td>' for t in TIMES)
              + ''.join(f"<td>{g[f'{t:g}']['SG']:.2f}</td>" if f'{t:g}' in g else '<td>–</td>' for t in TIMES) + '</tr>')
KEYS = [('mean', 'mean'), ('p5', 'darkest 5%'), ('hf', 'fine detail (2400)'), ('band_detail', 'detail next to hull'),
        ('residual_7s_1200x520', 'motion 7 s 1200'), ('residual_7s_2400x1040', 'motion 7 s 2400'),
        ('residual_10s_1200x520', 'motion 10 s 1200'), ('residual_10s_2400x1040', 'motion 10 s 2400')]
head = ''.join(f'<th>{html.escape(t)}</th>' for _, t in KEYS)
rows = ''
for v in live:
    m = metrics.get(v['name'], {})
    cells = ''.join(f'<td>{ratio(m, k, "original")} / {ratio(m, k, "soft")} / {ratio(m, k, "alpine")}</td>' for k, _ in KEYS)
    hullc = (f"{100 * m['hull_equal']:.0f}% equal; {m['hull_excess']} px beyond the planet behind; max {m['hull_still_max']} where it is unchanged"
             if 'hull_equal' in m else '–')
    cost = f"{m['planet_only_ms']:.1f}" if 'planet_only_ms' in m else '–'
    rows += f'<tr><td>{v["id"]} {html.escape(v["name"])}</td>{cells}<td>{hullc}</td><td>{cost}</td></tr>'
sections = ''.join(f'<section><h3>{v["id"]} {html.escape(v["name"])}</h3><p>{html.escape(v["what"])}</p>'
                   + (f'<video src="{clips[v["name"]]}" controls loop muted playsinline></video>' if v['name'] in clips else '')
                   + '</section>' for v in live)
grids = ''.join(f'<figure><img src="grid/{n}.webp"></figure>' for n, _ in GRID if os.path.exists(f'{OUT}/grid/{n}.webp'))
notes = open(os.path.join(HERE, 'notes3.html')).read()
big_html = ''.join(f'<figure><img src="big/{n}-{t:g}.webp"><figcaption>{n}, 2400x1040, {t:g} s</figcaption></figure>' for n, t in bigs)
pair_html = ''.join(f'<figure><img src="pairs/{i}.webp"><figcaption>{html.escape(p["caption"])}</figcaption></figure>' for i, p in pairs)
open(f'{OUT}/index.html', 'w').write(f'''<!doctype html><meta charset=utf-8><title>Planet study, round 3: cloud without a grid</title>
<style>body{{background:#0d0f11;color:#d6dadd;font:15px/1.45 system-ui;margin:24px;max-width:1600px}}
video,img{{width:100%;display:block}}section{{display:inline-block;width:49%;vertical-align:top;margin:0 0 18px}}
section:nth-of-type(2n){{margin-left:1%}}h3{{margin:4px 0;color:#efd99a}}figure{{margin:0 0 14px}}figcaption{{color:#aaa}}
table{{border-collapse:collapse;font:12px ui-monospace}}td,th{{border:1px solid #333;padding:3px 6px;text-align:right}}
th{{color:#efd99a;font-weight:normal}}td:first-child{{text-align:left}}</style>
<h1>Planet, round 3: the cloud over alpine, without the grid</h1>
<figure><img src="photographs.webp"><figcaption>The owner's photographs.</figcaption></figure>
<figure><img src="clouds-a.webp"><img src="clouds-b.webp"><figcaption>Cloud from orbit (NASA; see ../planet-round2/reference/SOURCES.md):
open cells · closed cells · streets · a front / a cirrus arc · a hurricane · popcorn convection (ISS) · an oblique field (ISS). Structure only.</figcaption></figure>
{notes}
<h2>The grid, measured</h2>
<p>First, the film's own view: cloud opacity alone, planet-only at 2400 wide, in 256 px tiles. H90: the weaker of the two edge-orientation
peaks 90° apart over the diagonals. SG: the same on the spectrum. Isotropic ≈ 1, streaks &lt; 1, a grid ≫ 1 (controls: grid 1.56 / 49.5,
streaks 0.41 / 0.32). Every layer reads as streaks here: the oblique view foreshortens everything and the lattice period
exceeds a tile, so <b>this view cannot see the grid</b>. The table is kept as evidence of that. The working measure is the
top-down periodicity in the notes above.</p>
<table><tr><th>cloud layer</th>{gh}</tr>{grows}</table>
<p>Crops at 100%, contrast ×3, 7 / 10.25 / 12 s; a red frame marks a tile by how far its A4 is above the isotropic-blob control.</p>{grids}
<h2>Clips, 6 to 12 s (alpine is round 2's, copied)</h2>{sections}
<h2>Sheet: 7.0, 10.25 and 12.0 s</h2><figure><img src="sheet.webp"></figure>
<h2>Measures at 10.25 s, as ratios to the original / soft / alpine</h2>
<table><tr><th>variant</th>{head}<th>hull pixels vs original</th><th>planet-only GPU ms (contended)</th></tr>{rows}</table>
<h2>2400x1040 stills</h2>{big_html}
<h2>100% crops beside cloud from orbit</h2>{pair_html}
<p><a href="metrics.json">metrics.json</a></p>''')
print('wrote', OUT)
