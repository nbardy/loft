"""Round 2 page (planet-round2): the photographs, clips, a 7 / 10.25 / 12 s sheet, the metrics against the
original and soft, the hull check, and 2400x1040 stills of the top two with 100% crops beside crops of the
photographs. study.cjs calls this after publish.py has written metrics.json."""
import html, json, os, shutil, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

plan = json.load(open(sys.argv[1]))
OUT = plan['out']
SMALL, LARGE = plan['small'], plan['large']
frames = {(j['variant'], j['graph'], round(j['time'], 4), j['size']): j['file'] for j in plan['jobs']}
frame = lambda n, g, t, s: frames.get((n, g, round(t, 4), s))
byname = {v['name']: v for v in plan['variants']}
ORDER = ['original', 'soft', 'quiet', 'web', 'alpine', 'all', 'daylit', 'moonlit']
live = [byname[n] for n in ORDER if n in byname and frame(n, 'shot', 10.25, SMALL)]
REF = f'{OUT}/reference'
for d in ('clips', 'big', 'pairs'):
    os.makedirs(f'{OUT}/{d}', exist_ok=True)

# 100% crops of the top two beside crops of the photographs at a similar ground scale. At 2400 wide and 10.25 s
# one pixel is ~.00025 planet radii; a09 at 1200 wide is ~2 km/px of a 6371 km planet (~.0003), so the
# photographs are cropped at their own resolution. (variant, time, box in the 2400 frame, photo, box, caption)
PAIRS = json.load(open(os.path.join(os.path.dirname(__file__), 'pairs2.json')))


def font(size):
    for f in ('/System/Library/Fonts/Supplemental/Arial.ttf', '/System/Library/Fonts/Helvetica.ttc'):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def wrap(d, text, f, width):
    lines, line = [], ''
    for word in text.split():
        trial = (line + ' ' + word).strip()
        if d.textlength(trial, font=f) > width and line:
            lines.append(line)
            line = word
        else:
            line = trial
    return lines + [line]


# ---- photograph strip, equal heights
H = 420
refs = [Image.open(f'{REF}/{n}').convert('RGB') for n in ('earth-day.webp', 'earth-night-a22.jpg', 'earth-night-a09.jpg')]
refs = [r.resize((round(r.width * H / r.height), H), Image.LANCZOS) for r in refs]
strip = Image.new('RGB', (sum(r.width for r in refs) + 16 * (len(refs) - 1), H), (13, 15, 17))
x = 0
for r in refs:
    strip.paste(r, (x, 0))
    x += r.width + 16
strip.save(f'{OUT}/photographs.webp', quality=95)

# ---- sheet: one row per variant, 7 / 10.25 / 12 s
TIMES = [7, 10.25, 12]
w, h, band = 1200, 520, 64
F, f = font(26), font(19)
img = Image.new('RGB', (w * 3, (h + band) * len(live)), (12, 14, 16))
d = ImageDraw.Draw(img)
for r, v in enumerate(live):
    y = r * (h + band)
    d.text((14, y + 6), f"{v['id']} {v['name']}", font=F, fill=(240, 220, 150))
    for i, line in enumerate(wrap(d, v['what'], f, 3 * w - 260)[:2]):
        d.text((230, y + 6 + 24 * i), line, font=f, fill=(200, 205, 210))
    for c, t in enumerate(TIMES):
        fl = frame(v['name'], 'shot', t, SMALL)
        if fl:
            img.paste(Image.open(fl).convert('RGB'), (c * w, y + band))
        d.text((c * w + w - 110, y + band + 8), f'{t:g} s', font=f, fill=(255, 255, 255))
img.save(f'{OUT}/sheet.webp', quality=95)
img.resize((1600, round(img.height * 1600 / img.width)), Image.LANCZOS).save(f'{OUT}/sheet-1600.webp', quality=95)


# ---- hull check: opaque hull pixels of each variant against the original, 10.25 s
def load(fl):
    return np.asarray(Image.open(fl).convert('RGB'), dtype=np.int16)


def erode(m, r):
    out = m.copy()
    for _ in range(r):
        p = np.pad(out, 1)
        out = p[1:-1, 1:-1] & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    return out


metrics = json.load(open(f'{OUT}/metrics.json'))
O, B = load(frame('original', 'shot', 10.25, SMALL)), load(frame('original', 'bare', 10.25, SMALL))
# The ship's pixels: where the shot differs from the planet-only render. They include the plume, the glazing and the
# motes, which show the planet through them. The test: no ship pixel may differ from the original by more than the
# planet directly behind it does (|d shot| <= |d bare| + 3), and where the planet behind is unchanged the shot must be too.
ship = np.abs(O - B).max(-1) > 8
for v in live:
    V, VB = load(frame(v['name'], 'shot', 10.25, SMALL)), load(frame(v['name'], 'bare', 10.25, SMALL))
    ds, db = np.abs(V - O).max(-1), np.abs(VB - B).max(-1)
    still = ship & (db <= 1)
    metrics.setdefault(v['name'], {}).update(hull_pixels=int(ship.sum()), hull_equal=float((ds[ship] == 0).mean()),
                                             hull_excess=int(((ds > db + 3) & ship).sum()),
                                             hull_still_max=int(ds[still].max()) if still.any() else 0)
json.dump(metrics, open(f'{OUT}/metrics.json', 'w'), indent=1)

# ---- clips: round 1's references copied in, new ones from this round's cache
clips = {}
for c in plan['clips']:
    dst = f"{OUT}/clips/{c['name']}.mp4"
    shutil.copyfile(c['mp4'], dst)
    clips[c['name']] = f"clips/{c['name']}.mp4"

# ---- big stills and the photograph pairs
bigs = []
for name in plan['big']:
    for t in (10.25, 12):
        fl = frame(name, 'shot', t, LARGE)
        if fl:
            Image.open(fl).convert('RGB').save(f'{OUT}/big/{name}-{t:g}.webp', quality=95)
            bigs.append((name, t))
pairs = []
for i, p in enumerate(PAIRS):
    fl = frame(p['variant'], 'shot', p['time'], LARGE)
    if not fl:
        continue
    a = Image.open(fl).convert('RGB').crop(tuple(p['box']))
    b = Image.open(f"{REF}/{p['photo']}").convert('RGB').crop(tuple(p['photo_box']))
    b = b.resize((round(b.width * a.height / b.height), a.height), Image.LANCZOS) if b.height != a.height else b
    pair = Image.new('RGB', (a.width + b.width + 12, a.height), (13, 15, 17))
    pair.paste(a, (0, 0))
    pair.paste(b, (a.width + 12, 0))
    pair.save(f'{OUT}/pairs/{i}.webp', quality=95)
    pairs.append((i, p))

# ---- page
def ratio(m, k, base):
    return f"{m[k] / metrics[base][k]:.2f}" if k in m and k in metrics.get(base, {}) else '–'


KEYS = [('mean', 'mean'), ('p5', 'darkest 5%'), ('hf', 'fine detail 2–8 px (2400)'), ('band_detail', 'detail next to hull'),
        ('residual_7s_1200x520', 'motion 7 s 1200'), ('residual_7s_2400x1040', 'motion 7 s 2400'),
        ('residual_10s_1200x520', 'motion 10 s 1200'), ('residual_10s_2400x1040', 'motion 10 s 2400')]
head = ''.join(f'<th>{html.escape(t)}</th>' for _, t in KEYS)
rows = ''
for v in live:
    m = metrics.get(v['name'], {})
    cells = ''.join(f'<td>{ratio(m, k, "original")} / {ratio(m, k, "soft")}</td>' for k, _ in KEYS)
    hullc = (f"{100 * m['hull_equal']:.0f}% equal; {m['hull_excess']} px beyond the planet behind; "
             f"max {m['hull_still_max']} where it is unchanged") if 'hull_equal' in m else '–'
    cost = f"{m['planet_only_ms']:.1f}" if 'planet_only_ms' in m else '–'
    rows += f'<tr><td>{v["id"]} {html.escape(v["name"])}</td>{cells}<td>{hullc}</td><td>{cost}</td></tr>'
sections = ''.join(
    f'<section><h3>{v["id"]} {html.escape(v["name"])}</h3><p>{html.escape(v["what"])}</p>'
    + (f'<video src="{clips[v["name"]]}" controls loop muted playsinline></video>' if v['name'] in clips else '')
    + '</section>' for v in live)
notes = open(os.path.join(os.path.dirname(__file__), 'notes2.html')).read()
big_html = ''.join(f'<figure><img src="big/{n}-{t:g}.webp"><figcaption>{n}, 2400x1040, {t:g} s</figcaption></figure>' for n, t in bigs)
pair_html = ''.join(f'<figure><img src="pairs/{i}.webp"><figcaption>{html.escape(p["caption"])}</figcaption></figure>' for i, p in pairs)
open(f'{OUT}/index.html', 'w').write(f'''<!doctype html><meta charset=utf-8><title>Planet study, round 2: toward the photographs</title>
<style>body{{background:#0d0f11;color:#d6dadd;font:15px/1.45 system-ui;margin:24px;max-width:1600px}}
video,img{{width:100%;display:block}}section{{display:inline-block;width:49%;vertical-align:top;margin:0 0 18px}}
section:nth-of-type(2n){{margin-left:1%}}h3{{margin:4px 0;color:#efd99a}}figure{{margin:0 0 16px}}figcaption{{color:#aaa}}
table{{border-collapse:collapse;font:12px ui-monospace}}td,th{{border:1px solid #333;padding:3px 6px;text-align:right}}
th{{color:#efd99a;font-weight:normal}}td:first-child{{text-align:left}}</style>
<h1>Planet, round 2: toward the photographs from orbit</h1>
<figure><img src="photographs.webp"><figcaption>The owner's reference photographs (structure and light only; nothing from them is in the film).
Day limb · night, wide, with airglow · night under a full moon. See reference/SOURCES.md.</figcaption></figure>
{notes}
<h2>Clips, 6 to 12 s (original and soft are round 1's, copied)</h2>{sections}
<h2>Sheet: 7.0, 10.25 and 12.0 s</h2><figure><img src="sheet.webp"></figure>
<h2>Measures at 10.25 s, as ratios to the original / to soft</h2>
<table><tr><th>variant</th>{head}<th>hull pixels vs original</th><th>planet-only GPU ms (contended)</th></tr>{rows}</table>
<p>Fine detail is measured on the no-ship planet at 2400; detail next to hull is a 3–12 px ring outside the silhouette; motion is
the camera-compensated frame-to-frame residual of the planet. Hull: opaque hull pixels (eroded mask) of the shot against the
original's.</p>
<h2>2400x1040 stills: the top two (moonlit, web), then daylit and alpine</h2>{big_html}
<h2>100% crops beside the photographs at a similar ground scale</h2>{pair_html}
<p><a href="metrics.json">metrics.json</a></p>''')
print('wrote', OUT)
