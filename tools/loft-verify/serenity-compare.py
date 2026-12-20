# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "pillow>=10.1"]
# ///
"""Compare matched fitted-flight captures without registration or resampling.

Run from the project root with uv run tools/loft-verify/serenity-compare.py.
Canvas getImageData() in capture.cjs stores RGBA bytes from the top left,
in the same row order as PNG. Measurements use display RGB, ignoring alpha.
"""
import argparse
import base64
import io
import json
import os
import re
import subprocess
from itertools import combinations
from pathlib import Path
from urllib.parse import quote

import numpy as np
from PIL import Image, ImageDraw, ImageFont

LABELS = ("A  Reference", "B  Native", "C  Browser")
# The 320 x 160 frame-492 windows in serenity-compression.cjs.
CROPS = {"Glass": (738, 366), "Hull": (1100, 216), "Pod": (1510, 622)}


def read(path, size):
    if path.suffix.lower() == ".rgba":
        data = path.read_bytes()
        if len(data) != size[0] * size[1] * 4:
            raise ValueError(f"{path} has {len(data)} bytes, expected RGBA8 at {size}")
        return Image.frombytes("RGBA", size, data).convert("RGB")
    with Image.open(path) as image:
        if image.size != size or image.mode not in ("RGB", "RGBA"):
            raise ValueError(f"{path} is {image.mode} {image.size}, expected RGB or RGBA at {size}")
        return image.convert("RGB")


def measure(a, b):
    diff = np.abs(a.astype(np.int16) - b)
    # Fit candidate gradients to reference gradients along both axes.
    # As in serenity-compression.cjs, start both differences at (1,1).
    # Work in tiles of rows so a full-frame comparison stays inexpensive.
    yy = yd = cc = cd = 0.
    for y in range(1, a.shape[0], 128):
        stop = min(y + 128, a.shape[0])
        for dy, dx in ((0, 1), (1, 0)):
            def gradient(image):
                rgb = image[y:stop, 1:].astype(np.float64)
                rgb -= image[y-dy:stop-dy, 1-dx:image.shape[1]-dx]
                r, g, blue = rgb.transpose(2, 0, 1)
                luma = .299*r + .587*g + .114*blue
                return luma, r-luma, blue-luma

            l, r, u = gradient(a)
            d, dr, du = gradient(b)
            yy += np.sum(l*l)
            yd += np.sum(l*d)
            cc += np.sum(r*r + u*u)
            cd += np.sum(r*dr + u*du)
    # A flat or monochrome reference cannot define the corresponding gain.
    return {"mae": round(float(diff.mean()), 6), "p95": float(np.percentile(diff, 95)),
            "Y": round(float(yd/yy), 6) if yy > 1e-18 else None,
            "C": round(float(cd/cc), 6) if cc > 1e-18 else None}


def sheet(images, boxes, full, path):
    # Full frames retain every source pixel. Double the native crops by
    # nearest neighbour before encoding to protect single-pixel chroma.
    cols = 1 if full else 3
    w, h = images[0].size if full else (640, 320)
    gap, header = 10, 48
    cells = [(part, box, label, img) for part, box in boxes.items()
             for label, img in zip(LABELS, images)]
    out = Image.new("RGB", (gap + cols*(w+gap), gap + len(cells)//cols*(h+header+gap)), "#10141a")
    draw = ImageDraw.Draw(out)
    font = ImageFont.load_default(size=24)
    for i, (part, box, label, img) in enumerate(cells):
        x, y = gap + i%cols*(w+gap), gap + i//cols*(h+gap+header)
        caption = f"{label}    {w} x {h}" if full else f"{label}    {part}    2x"
        draw.text((x+4, y+8), caption, fill="#edf3fd", font=font)
        tile = img if full else img.crop(box).resize((w, h), Image.Resampling.NEAREST)
        out.paste(tile, (x, y+header))
    out.save(path, quality=95)


def png_url(image):
    raw = io.BytesIO()
    image.save(raw, "PNG", compress_level=2)
    return "data:image/png;base64," + base64.b64encode(raw.getvalue()).decode("ascii")


def viewer(images, results):
    # Embed lossless pixels. The two layers share one scroll position.
    rows = []
    for pair, measures in results.items():
        for part, m in measures.items():
            gains = ["—" if m[k] is None else f"{100*m[k]:.2f}%" for k in ("Y", "C")]
            rows.append(f'<tr><td>{pair}</td><td>{part}</td><td>{m["mae"]:.4f}</td>'
                        f'<td>{m["p95"]:g}</td><td>{gains[0]}</td><td>{gains[1]}</td></tr>')
    return """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Fitted flight comparison</title>
<style>
body{margin:2%;background:#10141a;color:#e6edf7;font:16px system-ui}
header{display:flex;align-items:center;gap:14px;flex-wrap:wrap;margin-bottom:16px}
select,button{font:inherit;background:#243142;color:inherit;border:1px solid #64748b;padding:6px}
input{flex:1;min-width:120px}#port{overflow:auto;max-height:75vh}
#pair{position:relative;--cut:50%}img{display:block;width:100%}
#left{position:absolute;inset:0;clip-path:inset(0 calc(100% - var(--cut)) 0 0)}
#pair:after{content:"";position:absolute;inset:0 auto 0 var(--cut);border-left:1px solid white}
table{font-variant-numeric:tabular-nums;border-collapse:collapse}
td,th{padding:6px 12px;text-align:right;border-bottom:1px solid #354451}
</style><h1>Fitted flight</h1>
<header><select id="which" aria-label="Left and right captures">
<option>A Reference / B Native</option><option>A Reference / C Browser</option>
<option>B Native / C Browser</option></select>
<input id="split" type="range" min="0" max="100" value="50" aria-label="Divider">
<button id="zoom">Actual size</button></header>
<div id="port"><div id="pair"><img id="right" alt=""><img id="left" alt=""></div></div>
<p>MAE and p95 measure absolute RGB channel errors in 8-bit values. Y and C show how much
of the left image’s luma and chroma gradients the right image retains. A dash means
the left image has no measurable gradient.</p>
<table><thead><tr><th>Pair</th><th>Region</th><th>MAE</th><th>p95</th><th>Y</th><th>C</th></tr></thead>
<tbody>""" + "".join(rows) + """</tbody></table>
<script>
const images=""" + json.dumps([png_url(img) for img in images]) + """;
const el=id=>document.getElementById(id)
function swap(){
  const [a,b]=[[0,1],[0,2],[1,2]][el('which').selectedIndex]
  el('left').src=images[a];el('right').src=images[b]
}
el('which').onchange=swap
el('split').oninput=e=>el('pair').style.setProperty('--cut',e.target.value+'%')
el('zoom').onclick=()=>{
  const actual=!el('pair').style.width
  el('pair').style.width=actual?el('right').naturalWidth+'px':''
  el('zoom').textContent=actual?'Fit width':'Actual size'
}
swap()
</script></html>"""


def compare_flights(out):
    """Offline wipe of two shipped movies. Neither capture needs a local GPU bake."""
    gallery = Path("design_docs/screen_studies")
    page = gallery / "serenity-loft.html"

    def movie(html, label):
        stream = re.search(rb'<script type="application/octet-stream" id="av1">([A-Za-z0-9+/=]+)</script>', html)
        if not stream or base64.b64decode(stream[1][:16])[4:8] != b"ftyp":
            raise ValueError(f"{label} has no embedded MP4")
        return stream[1]

    baseline = "dcd726b1:" + page.as_posix()
    old = movie(subprocess.check_output(["git", "show", baseline]), baseline)
    release = page.read_bytes()
    new = movie(release, page)
    # The shot changes budget during the flight. Preserve the exposure
    # of the exact frame when going from a paused wipe to the 3D view.
    counts = re.search(rb'<script type="application/json" id="exposures">([^<]+)</script>', release)
    if counts is None:
        raise ValueError(f"{page} has no Cinema exposure record")
    samples = json.loads(counts[1])
    if not isinstance(samples, list) or len(samples) != 864 or any(type(n) is not int or n < 1 for n in samples):
        raise ValueError("Expected one positive sample count per frame")
    if old == new:
        raise ValueError("The two releases contain the same movie")
    out.mkdir(parents=True, exist_ok=True)
    target = out / "flight-compare.html"
    # The recordings travel with this file. The optional 3D and still links
    # point back into the checkout, including when --out is outside it.
    path = quote(Path(os.path.relpath(gallery, out)).as_posix()).encode()
    template = Path(__file__).with_suffix(".html").read_bytes()
    target.write_bytes(template.replace(b"@@GALLERY@@", path)
                       .replace(b"@@SAMPLES@@", json.dumps(samples).encode())
                       .replace(b"@@EARLIER@@", old).replace(b"@@REVISED@@", new))
    print(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flight", action="store_true",
                        help="compare the shipped movie to dcd726b1 without re-rendering")
    parser.add_argument("--reference", type=Path, default=Path("out/serenity-flight-1215/aa/final.rgba"))
    parser.add_argument("--out", type=Path, default=Path("out/fitted-loft"))
    parser.add_argument("--native", type=Path, help="defaults to native.png in --out")
    parser.add_argument("--browser", type=Path, help="defaults to browser.png in --out")
    parser.add_argument("--size", nargs=2, type=int, default=(2400, 1040), metavar=("WIDTH", "HEIGHT"))
    args = parser.parse_args()
    out, size = args.out, tuple(args.size)
    if args.flight:
        return compare_flights(out)
    paths = [args.reference, args.native or out/"native.png", args.browser or out/"browser.png"]
    images = [read(path, size) for path in paths]
    boxes = {"Frame": (0, 0, *size)}
    if size == (2400, 1040):
        boxes.update({part: (x, y, x+320, y+160) for part, (x, y) in CROPS.items()})
    pixels = [np.asarray(img) for img in images]
    results = {}
    for i, j in combinations(range(3), 2):
        pair = LABELS[i][0] + " / " + LABELS[j][0]
        results[pair] = {part: measure(pixels[i][y:t, x:s], pixels[j][y:t, x:s])
                         for part, (x, y, s, t) in boxes.items()}
    report = {"sources": dict(zip(LABELS, map(str, paths))), "boxes_xyxy": boxes,
              "metric": "Absolute RGB8 channel error and fitted Y/C gradient gains, left to right",
              "comparisons": results}
    out.mkdir(parents=True, exist_ok=True)
    (out/"comparison.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    sheet(images, {"Frame": boxes["Frame"]}, True, out/"comparison.webp")
    if len(boxes) > 1:
        sheet(images, {k: v for k, v in boxes.items() if k != "Frame"}, False, out/"crops.webp")
    (out/"compare.html").write_text(viewer(images, results), encoding="utf-8")
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
