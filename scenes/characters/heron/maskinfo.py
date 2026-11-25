"""For mask scenes (black figure on white paper, no water): bbox, height:width, and a 200 px contact strip.
usage: uv run --no-project --with pillow --with numpy python maskinfo.py rNN name1 name2 ... -> out/meta/boss/heron/rNN/masks_200.webp"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image
root = Path.home() / "git/loft/out/meta/boss/heron"
rnd, names = sys.argv[1], sys.argv[2:]
tiles = []
for n in names:
    im = Image.open(root / rnd / f"{n}.webp").convert("L")
    a = np.asarray(im) / 255.0
    m = a < 0.5
    # The hanging bell and its cord are a separate block more than 40 rows below the foot: measure the figure only.
    wid = m.sum(axis=1)
    rows = np.where(wid >= 10)[0]
    end = rows[0]
    for r in rows[1:]:
        if r - end > 40:
            break
        end = r
    m = m.copy(); m[end + 1:, :] = False
    ys, xs = np.where(m)
    if len(xs) == 0:
        print(n, "empty"); continue
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    w, h = x1 - x0 + 1, y1 - y0 + 1
    print(f"{n}: bbox {w}x{h} px, h/w {h / w:.2f}, fill {m[y0:y1+1, x0:x1+1].mean():.2f}")
    k = 200 / im.width
    small = im.resize((200, round(im.height * k)), Image.Resampling.BOX).point(lambda v: 0 if v < 128 else 255)
    tiles.append(small)
if tiles:
    H = max(t.height for t in tiles)
    strip = Image.new("L", (200 * len(tiles) + 4 * (len(tiles) - 1), H), 128)
    for i, t in enumerate(tiles):
        strip.paste(t, (i * 204, 0))
    strip.save(root / rnd / "masks_200.webp", quality=95)
    print("strip", root / rnd / "masks_200.webp")
