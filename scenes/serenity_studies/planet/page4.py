"""Round 4 page (planet-round4): moonlit, the owner's default, against moonlit-clean (moonlit with round 3's grid-free
snow and cloud). Clips, a 7 / 10.25 / 12 s sheet, 100% crops at 12 s, the airglow-and-lights difference at 10.25 s,
the lattice measure, the usual measures and the hull check. study.cjs calls this after publish.py."""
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
A, B = 'moonlit', 'moonlit-clean'
TIMES = [7, 10.25, 12]
for d in ('clips', 'crops'):
    os.makedirs(f'{OUT}/{d}', exist_ok=True)
font = lambda s: ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', s)
rgb = lambda f: np.asarray(Image.open(f).convert('RGB'), dtype=np.float64)

# ---- sheet: moonlit above moonlit-clean, 7 / 10.25 / 12 s
w, h, band = 1200, 520, 50
img = Image.new('RGB', (3 * w, 2 * (h + band)), (12, 14, 16))
d = ImageDraw.Draw(img)
for r, n in enumerate((A, B)):
    y = r * (h + band)
    d.text((14, y + 10), f"{byname[n]['id']} {n}: {byname[n]['what'][:150]}", font=font(22), fill=(240, 220, 150))
    for c, t in enumerate(TIMES):
        img.paste(Image.open(frame(n, 'shot', t, SMALL)).convert('RGB'), (c * w, y + band))
        d.text((c * w + w - 90, y + band + 8), f'{t:g} s', font=font(20), fill=(255, 255, 255))
img.save(f'{OUT}/sheet.webp', quality=95)

# ---- 100% crops at 12 s (planet-only, 2400): where round 2 showed leopard-spot snow
for n in (A, B):
    Image.open(frame(n, 'bare', 12, LARGE)).convert('RGB').crop((0, 520, 1200, 1040)).save(f'{OUT}/crops/{n}-12.webp', quality=95)

# ---- airglow, limb and lights unchanged? 10.25 s planet-only at 1200, three masks
metrics = json.load(open(f'{OUT}/metrics.json'))
W, H = map(int, SMALL.split('x'))
disc = np.isfinite(np.fromfile(plan['mask'], np.float32).reshape(H, W, 2)[..., 0])
Ma, Mb = rgb(frame(A, 'bare', 10.25, SMALL)), rgb(frame(B, 'bare', 10.25, SMALL))
D = np.abs(Ma - Mb).max(-1)
ca = rgb(frame('cloud-moonlit', 'bare', 10.25, SMALL))[..., 1] / 255
cb = rgb(frame('cloud-moonclean', 'bare', 10.25, SMALL))[..., 1] / 255
lights = disc & (Ma[..., 0] - Ma[..., 2] > 20) & (Ma.mean(-1) > 40)
clear = lights & (ca < .005) & (cb < .005)
# The disc mask stops at limb .02 rad, ~33 px inside the true edge at 10.25 s, so the rim between is still
# cloud-covered planet; with the blur, the sky, the haze and the airglow (~70 px out) are tested from 45 px out.
# Measured by distance: 12-30 px off the mask differ by 14-19 levels (cloud), 45 px and beyond by <= 1.
from scipy import ndimage
off = ndimage.distance_transform_edt(~disc) >= 45
check = {'off_disc_px': int(off.sum()), 'off_disc_max': float(D[off].max()), 'off_disc_mean': float(D[off].mean()),
         'lights_px': int(lights.sum()), 'lights_mean': float(D[lights].mean()) if lights.any() else 0.,
         'lights_clear_px': int(clear.sum()), 'lights_clear_max': float(D[clear].max()) if clear.any() else 0.,
         'lights_clear_mean': float(D[clear].mean()) if clear.any() else 0.}
vis = np.zeros((H, W, 3), np.uint8)
vis[..., 0] = np.clip(D * 4, 0, 255)
vis[..., 1] = (lights * 70).astype(np.uint8)
vis[..., 2] = (off * 50).astype(np.uint8)
Image.fromarray(vis).save(f'{OUT}/diff-10.25.webp', quality=95)

# ---- lattice: cloud layers top-down (chart), snow on a window centred on it (film view, 12 s)
lat = {}
for n in ('cloud-moonlit', 'cloud-moonclean'):
    f = frame(n, 'chart', 10.25, LARGE)
    if f:
        lat[n] = grid.periodicity(grid.lum(f))
for n in ('snow-alpine', 'snow-bent'):
    f = frame(n, 'bare', 12, LARGE)
    if f:
        Y = grid.lum(f)
        ys, xs = np.nonzero(Y > .5 * np.percentile(Y, 99.5))
        cy, cx = int(np.median(ys)), int(np.median(xs))
        y0, x0 = max(0, min(Y.shape[0] - 512, cy - 256)), max(0, min(Y.shape[1] - 1024, cx - 512))
        pad = np.zeros((1024, 1024))
        pad[:512] = Y[y0:y0 + 512, x0:x0 + 1024]
        lat[n] = grid.periodicity(pad)
cover = {}
for n in ('cloud-moonlit', 'cloud-moonclean'):
    f = frame(n, 'chart', 10.25, LARGE)
    if f:
        c = rgb(f)[..., 1] / 255
        cover[n] = float(np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4).mean())

# ---- hull check, as before
load = lambda fl: np.asarray(Image.open(fl).convert('RGB'), dtype=np.int16)
O, OB = load(frame('original', 'shot', 10.25, SMALL)), load(frame('original', 'bare', 10.25, SMALL))
ship = np.abs(O - OB).max(-1) > 8
for n in (A, B):
    V, VB = load(frame(n, 'shot', 10.25, SMALL)), load(frame(n, 'bare', 10.25, SMALL))
    ds, db = np.abs(V - O).max(-1), np.abs(VB - OB).max(-1)
    still = ship & (db <= 1)
    metrics[n].update(hull_excess=int(((ds > db + 3) & ship).sum()), hull_still_max=int(ds[still].max()))
metrics['round4'] = {'check': check, 'lattice': lat, 'cloud_cover_chart': cover}
json.dump(metrics, open(f'{OUT}/metrics.json', 'w'), indent=1)

# ---- clips
clips = {}
r2 = os.path.join(os.path.dirname(OUT), 'planet-round2', 'clips', 'moonlit.mp4')
if os.path.exists(r2):
    shutil.copyfile(r2, f'{OUT}/clips/moonlit.mp4')
    clips[A] = 'clips/moonlit.mp4'
for c in plan['clips']:
    shutil.copyfile(c['mp4'], f"{OUT}/clips/{c['name']}.mp4")
    clips[c['name']] = f"clips/{c['name']}.mp4"
for n in plan['big']:
    f = frame(n, 'shot', 10.25, LARGE)
    if f:
        Image.open(f).convert('RGB').save(f'{OUT}/{n}-10.25-2400.webp', quality=95)

# ---- page
fmt = lambda v: f'{v:.3g}' if isinstance(v, float) else str(v)
ratio = lambda m, k, base: f"{m[k] / metrics[base][k]:.2f}" if k in m and k in metrics.get(base, {}) else '–'
KEYS = [('mean', 'mean'), ('p5', 'darkest 5%'), ('hf', 'fine detail (2400)'), ('band_detail', 'detail next to hull'),
        ('residual_7s_1200x520', 'motion 7 s 1200'), ('residual_10s_1200x520', 'motion 10 s 1200')]
rows = ''.join(f'<tr><td>{n}</td>' + ''.join(f'<td>{ratio(metrics[n], k, "original")} / {ratio(metrics[n], k, A)}</td>' for k, _ in KEYS)
               + f"<td>{metrics[n]['hull_excess']} px beyond the planet behind; max {metrics[n]['hull_still_max']} where unchanged</td></tr>" for n in (A, B))
vids = ''.join(f'<section><h3>{n}</h3><video src="{clips[n]}" controls loop muted playsinline></video></section>' for n in (A, B) if n in clips)
notes = open(os.path.join(HERE, 'notes4.html')).read()
big = ''.join(f'<figure><img src="{n}-10.25-2400.webp"><figcaption>{n}, 2400x1040, 10.25 s</figcaption></figure>' for n in plan['big'])
open(f'{OUT}/index.html', 'w').write(f'''<!doctype html><meta charset=utf-8><title>Planet, round 4: moonlit without the grid</title>
<style>body{{background:#0d0f11;color:#d6dadd;font:15px/1.45 system-ui;margin:24px;max-width:1600px}}
video,img{{width:100%;display:block}}section{{display:inline-block;width:49%;vertical-align:top}}section+section{{margin-left:1%}}
h3{{margin:4px 0;color:#efd99a}}figure{{margin:0 0 14px}}figcaption{{color:#aaa}}
table{{border-collapse:collapse;font:12px ui-monospace}}td,th{{border:1px solid #333;padding:3px 6px;text-align:right}}
th{{color:#efd99a;font-weight:normal}}td:first-child{{text-align:left}}</style>
<h1>Planet, round 4: moonlit (the default) without the grid</h1>{notes}
<h2>Clips, 6 to 12 s (moonlit is round 2's, copied)</h2>{vids}
<h2>Sheet: 7.0, 10.25 and 12.0 s</h2><figure><img src="sheet.webp"></figure>
<h2>Snow at 12 s, 100% at 2400 (planet only)</h2>
<figure><img src="crops/moonlit-12.webp"><figcaption>moonlit: round 2's leopard-spot snow, holes in rows</figcaption></figure>
<figure><img src="crops/moonlit-clean-12.webp"><figcaption>moonlit-clean</figcaption></figure>
<h2>Airglow, limb and lights against moonlit, 10.25 s</h2>
<figure><img src="diff-10.25.webp"><figcaption>Red: |difference| ×4. Blue: more than 45 px off the inner disc, 12 px past the true edge (sky, haze, airglow). Green: the lights.</figcaption></figure>
<table><tr><th>region</th><th>pixels</th><th>max |Δ| (sRGB)</th><th>mean |Δ|</th></tr>
<tr><td>sky, haze and airglow, more than 45 px off the inner disc (12 px past the edge)</td><td>{check['off_disc_px']}</td><td>{check['off_disc_max']:.0f}</td><td>{check['off_disc_mean']:.3f}</td></tr>
<tr><td>lights, where both cloud layers are clear</td><td>{check['lights_clear_px']}</td><td>{check['lights_clear_max']:.0f}</td><td>{check['lights_clear_mean']:.3f}</td></tr>
<tr><td>all lights (includes changed cloud above them)</td><td>{check['lights_px']}</td><td>–</td><td>{check['lights_mean']:.2f}</td></tr></table>
<h2>Lattice (autocorrelation periodicity; noise 0–0.065, a lattice 0.47)</h2>
<table><tr><th>layer</th><th>periodicity</th></tr>{''.join(f'<tr><td>{k}</td><td>{v:.3f}</td></tr>' for k, v in lat.items())}</table>
<p>Cloud cover, top-down mean linear grey: {', '.join(f'{k} {v:.4f}' for k, v in cover.items())}.</p>
<h2>Measures at 10.25 s, as ratios to the original / to moonlit</h2>
<table><tr><th>variant</th>{''.join(f'<th>{t}</th>' for _, t in KEYS)}<th>ship</th></tr>{rows}</table>
{big}<p><a href="metrics.json">metrics.json</a></p>''')
print('wrote', OUT, json.dumps(metrics['round4']))
