# Analysis and page for the ember study. Called by studies.cjs:
#   compose.py census census.json   neighbour statistics against radius
#   compose.py page manifest.json   strips, sheets, stills and index.html
import sys, json, html, os
import numpy as np

FONT = '/System/Library/Fonts/Helvetica.ttc'


def census(path):
    rows = json.load(open(path))
    radii = [.04, .05, .06, .07, .075, .08, .09, .10, .11, .13, .15]
    for row in rows:
        a = np.array(row['flies'], dtype=np.float64)
        inside = a[a[:, 3] == 0]
        p = inside[:, :3]; r = np.hypot(p[:, 0], p[:, 1]); n = len(p)
        d = np.sqrt(((p[:, None, :] - p[None, :, :])**2).sum(-1)); np.fill_diagonal(d, 9)
        out = (r[None, :] - r[:, None]) > .004
        # Radius as a share of the wall at each fly's station (swarm.wgsl locate).
        u = np.clip((-p[:, 2] - 1.354) / .845, 0, 1); share = r / (.433 - .075 * u - .264 * u * u)
        inner = share < .33; rim = share > .66
        print(f"{row.get('name', 'original')} t={row['t']} s chamber flies {n}, r quartiles {np.percentile(r, [25, 50, 75]).round(3)},"
              f" inner third {inner.mean():.2f}, outer third {rim.mean():.2f}")
        if 'radius' in row:
            near = (d < row['radius']).sum(1)
            print(f"  neighbours at its radius {row['radius']}: inner third {near[inner].mean():.1f}, outer third {near[rim].mean():.1f}")
        for R in radii:
            adj = d < R
            outward = adj & out
            reached = r < .059
            frontier = reached.copy()
            while frontier.any():
                nxt = outward[frontier].any(0) & ~reached
                reached |= nxt; frontier = nxt
            outer = r > np.median(r)
            print(f"  R={R:.3f} mean neighbours {adj.sum(1).mean():5.2f} outward {outward.sum(1).mean():5.2f}"
                  f" reached {reached.mean():.2f} outer-half reached {reached[outer].mean():.2f}"
                  f" max r {r[reached].max() if reached.any() else 0:.3f}")


# ---- probe series -------------------------------------------------------------
RING = .0225


def series(path):
    s = json.load(open(path))
    lead = s['lead']
    t = (np.arange(len(s['series']['heat'])) + 1 - lead) / 96.
    rings = np.array(s['rings'], dtype=np.float64)
    return t, {k: np.array(v, dtype=np.float64) for k, v in s['series'].items()}, rings


def at(t, values, when):
    return float(values[int(np.argmin(np.abs(t - when)))])


def fronts(t, f, rings, t0, t1):
    """Each pilot fire in [t0,t1): the time each ring peaks after it, a fitted
    front speed and the outermost ring that clearly brightened."""
    out = []
    fires = np.nonzero((f['fire'] > 0) & (t >= t0) & (t < t1))[0]
    for i in fires:
        before = rings[max(0, i - 24):i].mean(0) + 1e-4
        window = rings[i:i + 240]
        peak = window.max(0)
        when = window.argmax(0) / 96.
        lit = peak > 2.5 * before + .02
        ks = np.nonzero(lit)[0]
        speed = None
        if len(ks) >= 3:
            r = (ks + .5) * RING
            slope = np.polyfit(when[ks], r, 1)[0]
            speed = float(slope) if slope > 0 else None
        reach = float((ks.max() + 1) * RING) if len(ks) else 0.
        out.append({'t': float(t[i]), 'speed': speed, 'reach': reach,
                    'arrive': float(t[i] + when[ks].max()) if len(ks) else None})
    return out


def strip(t, f, rings, t0, t1, width):
    """Kymograph: time to the right, radius downward (axis at the top).
    Each ring is normalised by its own 99th percentile in the window."""
    from PIL import Image, ImageDraw, ImageFont
    sel = (t >= t0) & (t < t1)
    g = rings[sel][:, :14].T  # rings to r = .315, where the chamber's flies live
    # Normalise each ring to itself, but never by less than a quarter of the
    # brightest ring, so sparse outer rings do not turn noise into signal.
    p = np.percentile(g, 99, axis=1, keepdims=True)
    g = g / (np.maximum(p, .25 * p.max()) + 1e-4)
    g = np.clip(g, 0, 1) ** .6
    cmap = np.stack([np.clip(3 * g, 0, 1), np.clip(3 * g - 1, 0, 1), np.clip(3 * g - 2, 0, 1)], -1)
    img = Image.fromarray((cmap * 255).astype(np.uint8)).resize((width, 16 * 6), Image.NEAREST)
    canvas = Image.new('RGB', (width, 16 * 6 + 46), (16, 16, 16))
    canvas.paste(img, (0, 0))
    d = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(FONT, 11)
    total = f['glow'][sel]
    total = total / (total.max() + 1e-6)
    xs = np.linspace(0, width - 1, len(total))
    d.line(list(zip(xs, 16 * 6 + 30 - 26 * total)), fill=(255, 170, 60), width=1)
    for s in range(int(np.ceil(t0)), int(t1) + 1):
        x = (s - t0) / (t1 - t0) * (width - 1)
        d.line([(x, 0), (x, 16 * 6 + 31)], fill=(90, 90, 90) if s else (140, 140, 140), width=1)
        d.text((x + 2, 16 * 6 + 32), f'{s} s', fill=(200, 200, 200), font=font)
    fire = np.nonzero((f['fire'][sel] > 0))[0]
    for i in fire:
        x = i / max(1, sel.sum() - 1) * (width - 1)
        d.polygon([(x - 4, 0), (x + 4, 0), (x, 7)], fill=(120, 200, 255))
    return canvas


# ---- images -------------------------------------------------------------------
def load(path):
    from PIL import Image
    return Image.open(path).convert('RGB')


def save_webp(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, 'WEBP', quality=95, method=6)
    return path


def text_block(draw, xy, lines, font, fill=(230, 230, 230), width=34):
    import textwrap
    x, y = xy
    for i, line in enumerate(lines):
        for part in textwrap.wrap(line, width):
            draw.text((x, y), part, fill=fill if i == 0 else (170, 170, 170), font=font)
            y += font.size + 3
        y += 4


def brightest_window(img, w, h):
    a = np.asarray(img, dtype=np.float32).sum(-1)
    H, W = a.shape
    ii = a.cumsum(0).cumsum(1)
    ii = np.pad(ii, ((1, 0), (1, 0)))
    s = ii[h:, w:] - ii[:-h, w:] - ii[h:, :-w] + ii[:-h, :-w]
    # Keep away from the frame edge.
    s[:20, :] = 0; s[:, :20] = 0
    y, x = np.unravel_index(np.argmax(s), s.shape)
    return int(x), int(y)


def page(path):
    from PIL import Image, ImageDraw, ImageFont
    m = json.load(open(path))
    out = m['out']
    font = ImageFont.truetype(FONT, 15)
    small = ImageFont.truetype(FONT, 12)
    vs = m['variants']
    orig = next(v for v in vs if v['name'] == 'original')
    ot, of, _ = series(orig['probe']) if 'probe' in orig else (None, None, None)
    rel = lambda p: os.path.relpath(p, out)

    # Timing: strips, filmstrips, numbers, sheet.
    timing_rows = []
    for v in vs:
        if v['kind'] not in ('timing', 'pick') or 'probe' not in v:
            continue
        t, f, rings = series(v['probe'])
        t1 = 8 if v['kind'] == 'pick' else 5
        v['strip'] = save_webp(strip(t, f, rings, 0, t1, 96 * t1), f"{out}/strips/{v['name']}.webp")
        v['fronts'] = fronts(t, f, rings, -.5, t1)
        if of is not None:
            v['drive'] = {k: [round(at(t, f[k], s) - at(ot, of[k], s), 4) for s in (7, 10, 13)] for k in ('heat', 'opening', 'pressure')}
            v['drive_abs'] = {k: [round(at(t, f[k], s), 4) for s in (7, 10, 13)] for k in ('heat', 'opening', 'pressure')}
        v['live'] = [int(at(t, f['live'], s)) for s in (0, 1, 2, 4)]
        if v['kind'] == 'timing':
            timing_rows.append(v)

    tw, th = 180, 78
    if timing_rows:
        label_w, strip_w = 250, 480
        W = label_w + tw * len(m['strip']) + strip_w + 10
        rows_h = th + 64
        sheet = Image.new('RGB', (W, 30 + rows_h * len(timing_rows)), (8, 8, 8))
        d = ImageDraw.Draw(sheet)
        for j, s in enumerate(m['strip']):
            d.text((label_w + j * tw + 4, 8), f'{s:g} s', fill=(200, 200, 200), font=font)
        d.text((label_w + tw * len(m['strip']) + 10, 8), 'ring brightness: axis at top, wall at bottom', fill=(200, 200, 200), font=small)
        d.text((8, 8), 'thumbnails brightened 2x', fill=(150, 150, 150), font=small)
        for i, v in enumerate(timing_rows):
            y = 30 + i * rows_h
            text_block(d, (8, y), [v['name'], v['line']], small, width=40)
            for j, s in enumerate(m['strip']):
                key = f'{s:.4f}'
                if key in v['frames']:
                    thumb = load(v['frames'][key]).resize((tw, th), Image.LANCZOS)
                    sheet.paste(thumb.point(lambda c: min(255, 2 * c)), (label_w + j * tw, y))
            st = load(v['strip']).resize((strip_w, int(load(v['strip']).height * strip_w / load(v['strip']).width)), Image.LANCZOS)
            sheet.paste(st, (label_w + tw * len(m['strip']) + 10, y))
        save_webp(sheet, f'{out}/sheets/timing.webp')

    # Looks: full still, magnified crop, handoff and both exterior views.
    look_rows = [v for v in vs if v['kind'] in ('ref', 'look') and v.get('stills')]
    if look_rows:
        base = next((v for v in look_rows if v['look'] == 0), look_rows[0])
        first = base['stills'].get(str(m['stills'][0]))
        cw, ch = 200, 100
        cx, cy = brightest_window(load(first), cw, ch) if first else (500, 200)
        crop_times = [s for s in m['stills'] if s < 5]
        for v in look_rows:
            v['images'] = {}
            for s, p in v['stills'].items():
                v['images'][s] = rel(save_webp(load(p), f"{out}/stills/{v['name']}-{s}.webp"))
            # A 3x crop at every chamber still (before 5 s); the first keeps the name 'crop'.
            for i, s in enumerate(crop_times):
                if first and str(s) in v['stills']:
                    key = 'crop' if i == 0 else f'crop-{s}'
                    crop = load(v['stills'][str(s)]).crop((cx, cy, cx + cw, cy + ch)).resize((cw * 3, ch * 3), Image.NEAREST)
                    v['images'][key] = rel(save_webp(crop, f"{out}/stills/{v['name']}-{key}.webp"))
            if '10.25' in v['stills']:
                # The trail leaves the nozzle toward the left edge at 10.25 s.
                trail = load(v['stills']['10.25']).crop((0, 140, 360, 320)).resize((720, 360), Image.NEAREST)
                v['images']['trail'] = rel(save_webp(trail, f"{out}/stills/{v['name']}-trail.webp"))
        label_w, sw, sh = 230, 360, 156
        crop_cols = ['crop'] + [f'crop-{s}' for s in crop_times[1:]]
        cols = crop_cols + [str(s) for s in m['stills']] + ['trail']
        W = label_w + sw * len(cols)
        rows_h = sh + 12
        sheet = Image.new('RGB', (W, 30 + rows_h * len(look_rows)), (8, 8, 8))
        d = ImageDraw.Draw(sheet)
        heads = [f'{s} s, 3x crop' for s in crop_times] + [f'{s} s' for s in m['stills']] + ['10.25 s trail, 2x crop']
        for j, h in enumerate(heads):
            d.text((label_w + j * sw + 4, 8), h, fill=(200, 200, 200), font=font)
        for i, v in enumerate(look_rows):
            y = 30 + i * rows_h
            text_block(d, (8, y), [v['name'], v['line']], small, width=36)
            for j, c in enumerate(cols):
                if c in v['images']:
                    img = load(os.path.join(out, v['images'][c]))
                    if c == 'trail':
                        img = img.resize((sw, sh), Image.LANCZOS)
                    elif c.startswith('crop'):
                        img = img.resize((sw, int(sw * ch / cw)), Image.LANCZOS).crop((0, 0, sw, sh))
                    else:
                        img = img.resize((sw, sh), Image.LANCZOS)
                    sheet.paste(img, (label_w + j * sw, y))
        save_webp(sheet, f'{out}/sheets/looks.webp')

    write_html(m, vs, out, rel)


def fmt_drive(v):
    if 'drive' not in v:
        return ''
    cells = []
    for k in ('heat', 'opening', 'pressure'):
        cells.append(' / '.join(f'{x:+.3f}' for x in v['drive'][k]))
    return '<td>' + '</td><td>'.join(cells) + '</td>'


def fmt_fronts(v):
    parts = []
    for fr in v.get('fronts', []):
        sp = f"{fr['speed']:.2f} u/s" if fr['speed'] else 'no front'
        parts.append(f"{fr['t']:.2f} s: {sp}, reach r {fr['reach']:.2f}")
    return '<br>'.join(parts) or 'no pilot fire'


def write_html(m, vs, out, rel):
    e = html.escape
    def clip(v):
        if 'clip' not in v:
            return f'<p class=miss><b>{e(v["name"])}</b>: no clip rendered this round; stills and close-up below. {e(v["line"])}</p>'
        strip = f'<img class=strip src="{rel(v["strip"])}" alt="ring brightness against time">' if 'strip' in v else ''
        return (f'<figure><video src="{rel(v["clip"])}" autoplay loop muted playsinline controls></video>{strip}'
                f'<figcaption><b>{e(v["name"])}</b> {e(v["line"])}</figcaption></figure>')
    # A variant with no frames at all belongs to another output folder.
    timing = [v for v in vs if v['kind'] == 'timing' and v.get('clip')]
    # A look with stills but no clip (not rendered this round) still gets its stills and a note.
    looks = [v for v in vs if v['kind'] in ('ref', 'look') and (v.get('frames') or v.get('images'))]
    pick = [v for v in vs if v['kind'] == 'pick' and v.get('clip')]
    rows = ''.join(f'<tr><td>{e(v["name"])}</td><td>{fmt_fronts(v)}</td><td>{" / ".join(map(str, v.get("live", [])))}</td>{fmt_drive(v)}</tr>' for v in timing + pick)
    stills = ''
    for v in looks:
        imgs = ''.join(f'<a href="{p}"><img src="{p}" alt="{e(v["name"])} {k}"></a>' for k, p in v.get('images', {}).items())
        stills += f'<h3>{e(v["name"])}</h3><p>{e(v["line"])}</p><div class=row>{imgs}</div>'
    def section(title, items):
        return f'<h2>{title}</h2>' + ''.join(clip(v) for v in items) if items else ''
    refs = [v for v in looks if v['kind'] == 'ref']
    if m.get('intro'):
        intro = f'<h1>{e(m["title"])}</h1><p>{e(m["intro"])}</p>'
    elif refs:
        intro = ('<h1>Embers, round 2: the spitter, the droplet and the smoky coal merged</h1><p>The opening, 0 to 5 s, on the '
                 f'{e(m.get("lookTiming",""))} timing. First the round 1 looks they come from, copied; then the merges. '
                 'Below: stills at 3.9 s (with a 3x crop of the chamber), the hand-off at 5.6 s and the exterior trail at 10.25 and 13.1 s.</p>')
    else:
        intro = ('<h1>Embers: firefly timing and five ember looks</h1><p>The opening of the Serenity film, 0 to 5 s. Under each '
                 'timing clip: ring brightness against time, axis at the top, glass at the bottom, each ring normalised to itself; '
                 'blue marks are pilot fires, the orange line is total chamber glow. A front that travels is a diagonal; the '
                 'shallower, the slower.</p>')
    sheets = ''.join(f'<p><a href="sheets/{k}.webp"><img src="sheets/{k}.webp" alt="{k} sheet"></a></p>'
                     for k, items in (('timing', timing), ('looks', looks)) if items)
    numbers = (f'<h2>Numbers</h2><table><tr><th>variant</th><th>pilot fires: fitted front speed, outermost lit ring</th>'
               f'<th>live flies at 0/1/2/4 s</th><th>Δheat at 7/10/13 s</th><th>Δopening</th><th>Δpressure</th></tr>{rows}</table>'
               if rows else '')
    # Close-ups: any images placed in out/closeups (larger renders of a few embers).
    cdir = os.path.join(out, 'closeups')
    shots = sorted(f for f in os.listdir(cdir) if f.endswith('.webp')) if os.path.isdir(cdir) else []
    closeups = ('<h2>Close-ups</h2>' + ''.join(f'<figure><a href="closeups/{f}"><img src="closeups/{f}" alt="{e(f)}"></a>'
                f'<figcaption>{e(f[:-5])}</figcaption></figure>' for f in shots)) if shots else ''
    doc = f'''<!doctype html><meta charset=utf-8><title>Serenity study: embers</title>
<style>body{{background:#0b0b0b;color:#ddd;font:14px/1.45 -apple-system,Helvetica,sans-serif;margin:24px;max-width:1500px}}
figure{{display:inline-block;margin:0 14px 22px 0;width:600px;vertical-align:top}}video{{width:600px;background:#000}}
.strip{{width:600px;display:block}}figcaption{{color:#bbb}}img{{max-width:100%}}.row img{{width:290px;margin:2px}}
table{{border-collapse:collapse}}td,th{{border-bottom:1px solid #333;padding:4px 10px;vertical-align:top;text-align:left}}
.miss{{color:#a66}}a{{color:#9cf}}</style>
{intro}
{section('Pick', pick)}
{section('A. Timing', timing)}
{section(f'B. Ember looks (on the {e(m.get("lookTiming",""))} timing)', looks)}
{closeups}<h2>Sheets</h2>{sheets}
{numbers}
<h2>Look stills</h2>{stills}
'''
    open(f'{out}/index.html', 'w').write(doc)
    json.dump([{k: v.get(k) for k in ('name', 'fronts', 'drive', 'drive_abs', 'live')} for v in vs if v['kind'] != 'look'],
              open(f'{out}/numbers.json', 'w'), indent=1)
    print(f'{out}/index.html')


if __name__ == '__main__':
    {'census': census, 'page': page}[sys.argv[1]](sys.argv[2])
