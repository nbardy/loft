"""Sheets, crops, metrics and index.html for the planet study. study.cjs calls this
with plan.json; every input is a cached lossless PNG."""
import html, json, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

plan = json.load(open(sys.argv[1]))
OUT = plan['out']
variants = plan['variants']
frames = {(j['variant'], j['graph'], round(j['time'], 4), j['size']): j['file'] for j in plan['jobs']}
SMALL, LARGE = plan['small'], plan['large']
os.makedirs(f'{OUT}/crops', exist_ok=True)
os.makedirs(f'{OUT}/big', exist_ok=True)


def frame(name, graph, t, size):
    return frames.get((name, graph, round(t, 4), size))


def load(f):
    return np.asarray(Image.open(f).convert('RGB'), dtype=np.float32) / 255.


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


def sheet(out, rows):
    """rows: [[(variant, file, caption) per column]]; each cell gets its own label band."""
    w, h, band = 1200, 520, 64
    F, f = font(26), font(19)
    cols = max(len(r) for r in rows)
    img = Image.new('RGB', (w * cols, (h + band) * len(rows)), (12, 14, 16))
    d = ImageDraw.Draw(img)
    for r, row in enumerate(rows):
        y = r * (h + band)
        for c, (v, file, caption) in enumerate(row):
            x = c * w
            d.text((x + 14, y + 6), f"{v['id']} {v['name']}", font=F, fill=(240, 220, 150))
            for i, line in enumerate(wrap(d, v['what'], f, w - 250)[:2]):
                d.text((x + 230, y + 6 + 24 * i), line, font=f, fill=(200, 205, 210))
            if file:
                img.paste(Image.open(file).convert('RGB').resize((w, h)), (x, y + band))
            d.text((x + w - 150, y + band + 8), caption, font=f, fill=(255, 255, 255))
    img.save(out, quality=95)


live = [v for v in variants if frame(v['name'], 'shot', 10.25, SMALL)]
# Round 2 leads the page: the original beside the three new variants.
LEAD = ['original', 'soft', 'final', 'crisp', 'charted']
live = sorted(live, key=lambda v: (LEAD.index(v['name']) if v['name'] in LEAD else len(LEAD), v['id']))
# Round 2 (planet-round2) builds its own page with page2.py; only metrics are needed here.
if not plan.get('metricsOnly'):
    cell = lambda v, g, t, cap: (v, frame(v['name'], g, t, SMALL), cap)
    sheet(f'{OUT}/sheet-10.25.webp', [[cell(v, 'shot', 10.25, '10.25 s') for v in live[i:i + 2]] for i in range(0, len(live), 2)])
    sheet(f'{OUT}/sheet-7-12.webp', [[cell(v, 'shot', 7, '7.0 s'), cell(v, 'shot', 12, '12.0 s')] for v in live])
    sheet(f'{OUT}/sheet-5-8.5.webp', [[cell(v, 'shot', 5, '5.0 s'), cell(v, 'shot', 8.5, '8.5 s')] for v in live])
    sheet(f'{OUT}/sheet-planet-only.webp', [[cell(v, 'bare', 10.25, 'no ship, 10.25 s') for v in live[i:i + 2]] for i in range(0, len(live), 2)])

    # Magnified crop: a 2400x1040 planet-only render, upper-left planet, shown at 1:1 (2x the film scale).
    for v in live:
        f = frame(v['name'], 'bare', 10.25, LARGE)
        if f:
            Image.open(f).convert('RGB').crop((60, 40, 1060, 470)).save(f"{OUT}/crops/{v['name']}.webp", quality=95)
    # Left half of the 2400x1040 frame, original beside each lead variant.
    for other in ('final', 'soft'):
        fo, ff = frame('original', 'shot', 10.25, LARGE), frame(other, 'shot', 10.25, LARGE)
        if fo and ff:
            side = Image.new('RGB', (2400, 1040))
            side.paste(Image.open(fo).convert('RGB').crop((0, 0, 1200, 1040)), (0, 0))
            side.paste(Image.open(ff).convert('RGB').crop((0, 0, 1200, 1040)), (1200, 0))
            ImageDraw.Draw(side).text((20, 16), 'original', font=font(30), fill=(255, 230, 150))
            ImageDraw.Draw(side).text((1220, 16), other, font=font(30), fill=(255, 230, 150))
            side.save(f'{OUT}/side-original-{other}-2400.webp', quality=95)
    for name in plan['big']:
        Image.open(frame(name, 'shot', 10.25, LARGE)).convert('RGB').save(f'{OUT}/big/{name}.webp', quality=95)

# ---------------------------------------------------------------- measurements
def lin(c):
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def lum(img):
    return img @ np.array([.2126, .7152, .0722], np.float32)


def dilate(m, r):
    out = m.copy()
    for _ in range(r):
        p = np.pad(out, 1)
        out = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
    return out


def box(a, r):
    c = np.pad(a, ((r + 1, r), (r + 1, r)), mode='edge').cumsum(0).cumsum(1)
    k = 2 * r + 1
    return (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)


def bilinear(img, xy):
    x, y = xy[..., 0], xy[..., 1]
    ok = np.isfinite(x)
    x, y = np.where(ok, x, 0), np.where(ok, y, 0)
    x0, y0 = np.clip(np.floor(x).astype(int), 0, img.shape[1] - 2), np.clip(np.floor(y).astype(int), 0, img.shape[0] - 2)
    fx, fy = x - x0, y - y0
    v = (img[y0, x0] * (1 - fx) * (1 - fy) + img[y0, x0 + 1] * fx * (1 - fy)
         + img[y0 + 1, x0] * (1 - fx) * fy + img[y0 + 1, x0 + 1] * fx * fy)
    return v, ok


metrics = {}
w, h = map(int, SMALL.split('x'))
planet = np.isfinite(np.fromfile(plan['mask'], np.float32).reshape(h, w, 2)[..., 0])
shot0, bare0 = frame('original', 'shot', 10.25, SMALL), frame('original', 'bare', 10.25, SMALL)
if shot0 and bare0:
    hull = dilate(np.abs(lum(load(shot0)) - lum(load(bare0))) > .03, 2)
    region = planet & ~hull
    band = dilate(hull, 12) & ~dilate(hull, 3) & planet
    for v in live:
        s = frame(v['name'], 'shot', 10.25, SMALL)
        Y = lum(lin(load(s)))
        Yp = lum(load(s))
        detail = Yp - box(Yp, 4)
        metrics.setdefault(v['name'], {}).update(
            mean=float(Y[region].mean()),
            p5=float(np.percentile(Y[region], 5)),
            band_mean=float(Y[band].mean()),
            band_detail=float(np.sqrt((detail[band] ** 2).mean()) * 255))
    for v in live:
        m, o = metrics[v['name']], metrics['original']
        m['p5_ratio'] = m['p5'] / o['p5']
        m['mean_ratio'] = m['mean'] / o['mean']
        m['band_detail_ratio'] = m['band_detail'] / o['band_detail']

# High-frequency energy, 2-8 px at 2400x1040 (box(1) minus box(4) of sRGB luminance), over the
# open planet in the no-ship render: planet with limb > .02, away from the hull by 24 px.
W2, H2 = map(int, LARGE.split('x'))
shot2, bare2 = frame('original', 'shot', 10.25, LARGE), frame('original', 'bare', 10.25, LARGE)
if shot2 and bare2:
    planet2 = np.isfinite(np.fromfile(plan['maskLarge'], np.float32).reshape(H2, W2, 2)[..., 0])
    open2 = planet2 & ~dilate(np.abs(lum(load(shot2)) - lum(load(bare2))) > .03, 24)
    for v in live:
        b = frame(v['name'], 'bare', 10.25, LARGE)
        Y = lum(load(b))
        hf = box(Y, 1) - box(Y, 4)
        metrics[v['name']]['hf'] = float(np.sqrt((hf[open2] ** 2).mean()) * 255)
    for v in live:
        metrics[v['name']]['hf_ratio'] = metrics[v['name']]['hf'] / metrics['original']['hf']

# Camera-compensated frame-to-frame residual: warp frame k+1 onto frame k through the
# ground point each pixel sees, and take the RMS of what is left (sRGB, 0-255).
for wp in plan['warps']:
    W, H = map(int, wp['size'].split('x'))
    xy = np.fromfile(wp['file'], np.float32).reshape(H, W, 2)
    t0, t1 = wp['t'] + wp['k'] * plan['step'], wp['t'] + (wp['k'] + 1) * plan['step']
    for v in live:
        a, b = frame(v['name'], 'bare', t0, wp['size']), frame(v['name'], 'bare', t1, wp['size'])
        if not (a and b and os.path.exists(a) and os.path.exists(b)):
            continue
        A, B = lum(load(a)), lum(load(b))
        Bw, ok = bilinear(B, xy)
        r = (A - Bw)[ok] * 255
        key = f"residual_{wp['t']:g}s_{wp['size']}"
        metrics.setdefault(v['name'], {}).setdefault(key, []).append(float(np.sqrt((r ** 2).mean())))
for m in metrics.values():
    for k in [k for k in m if k.startswith('residual_')]:
        m[k] = sum(m[k]) / len(m[k])
for name, m in metrics.items():
    for k in [k for k in m if k.startswith('residual_')]:
        m[k + '_ratio'] = m[k] / metrics['original'][k]
cost = f'{OUT}/cost.json'
if os.path.exists(cost):
    for name, c in json.load(open(cost)).items():
        metrics.setdefault(name, {}).update(c)
json.dump(metrics, open(f'{OUT}/metrics.json', 'w'), indent=1)

if not plan.get('metricsOnly'):
    # ---------------------------------------------------------------- page
    def rel(p):
        return os.path.relpath(p, OUT)


    clips = {c['name']: c['mp4'] for c in plan['clips']}
    notes = open(f'{OUT}/notes.html').read() if os.path.exists(f'{OUT}/notes.html') else ''
    rows = []
    for v in live:
        m = metrics.get(v['name'], {})
        nums = ' · '.join(f'{k} {m[k]:.3g}' for k in ('mean_ratio', 'p5_ratio', 'hf_ratio', 'band_detail_ratio', 'residual_7s_1200x520_ratio',
                                                        'residual_10s_1200x520_ratio', 'residual_10s_2400x1040_ratio', 'frame_ms') if k in m)
        clip = f'<video src="{rel(clips[v["name"]])}" controls loop muted playsinline></video>' if v['name'] in clips else ''
        rows.append(f'<section><h3>{v["id"]} {html.escape(v["name"])}</h3><p>{html.escape(v["what"])}</p>{clip}'
                    f'<p class=m>{nums}</p></section>')
    crops = ''.join(f'<figure><img src="crops/{v["name"]}.webp"><figcaption>{v["id"]} {v["name"]}</figcaption></figure>' for v in live)
    bigs = ''.join(f'<figure><img src="big/{n}.webp"><figcaption>{n}, 2400x1040, 10.25 s</figcaption></figure>' for n in plan['big'])
    open(f'{OUT}/index.html', 'w').write(f'''<!doctype html><meta charset=utf-8><title>Planet study</title>
    <style>body{{background:#0d0f11;color:#d6dadd;font:15px/1.45 system-ui;margin:24px;max-width:1500px}}
    video,img{{width:100%;display:block}}section{{display:inline-block;width:49%;vertical-align:top;margin:0 0 18px}}
    section+section{{margin-left:1%}}h3{{margin:4px 0;color:#efd99a}}.m{{color:#8fa;font:12px ui-monospace}}
    figure{{margin:0 0 14px}}figcaption{{color:#aaa}}</style>
    <h1>Planet: a little more detail</h1>{notes}
    <h2>Original against soft and final, 2400x1040, 10.25 s (left half of the frame)</h2>
    <figure><img src="side-original-soft-2400.webp"></figure>
    <figure><img src="side-original-final-2400.webp"></figure>
    <h2>Clips, 6.0 to 12.0 s (round 2 first)</h2>{''.join(rows)}
    <h2>Sheets</h2><figure><img src="sheet-10.25.webp"><figcaption>Every variant at 10.25 s</figcaption></figure>
    <figure><img src="sheet-7-12.webp"><figcaption>7.0 and 12.0 s</figcaption></figure>
    <figure><img src="sheet-5-8.5.webp"><figcaption>5.0 and 8.5 s</figcaption></figure>
    <figure><img src="sheet-planet-only.webp"><figcaption>Planet without the ship (study-only graph), 10.25 s</figcaption></figure>
    <h2>Magnified planet, 2400x1040 planet-only render at 1:1</h2>{crops}
    <h2>Top two at 2400x1040</h2>{bigs}
    <p><a href="metrics.json">metrics.json</a></p>''')
    print('wrote', OUT)
