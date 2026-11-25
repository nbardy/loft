"""Head close-ups of the three forms: uv run --no-project --with numpy --with pillow headprev.py OUT.png"""
import sys
import numpy as np
from PIL import Image
import preview as pv

out = sys.argv[1]
pose = dict(nod=0.3, turn=0.15, tilt=0.08, hd=1.0)
rows = []
for form in (0, 1, 2):
    imgs = pv.head_close(form, pose['nod'], pose['turn'], pose['tilt'], pose['hd'], res=0.0035)
    tiles = []
    for first in imgs:
        mask = first >= 0
        z = np.where(mask, first.astype(np.float32), 0)
        gy, gx = np.gradient(z)
        shade = np.clip(0.6 - 0.25 * gx + 0.25 * gy, 0.1, 1.0)
        img = np.where(mask, shade, 0.93)
        img = img.T[::-1]
        tiles.append(Image.fromarray((img * 255).astype(np.uint8)).resize((360, 360)))
    rows.append(tiles)
W = 360 * 3
sheet = Image.new('L', (W, 360 * 3), 255)
for r, tiles in enumerate(rows):
    for c, t in enumerate(tiles):
        sheet.paste(t, (c * 360, r * 360))
sheet.save(out)
