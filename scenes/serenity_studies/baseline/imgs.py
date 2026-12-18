# Image helpers for report.cjs (Pillow; ffmpeg here has no libwebp). WebP quality 95.
#   imgs.py convert SRC OUT [x y w h] [width]     optional crop, then resize to width (lanczos)
#   imgs.py sheet OUT CELLW COLS LABELS... -- PAIRS...   each pair is ORIG BASE; original above baseline per time
import sys
from PIL import Image, ImageDraw
a = sys.argv[1:]
if a[0] == 'convert':
    im = Image.open(a[1]).convert('RGB')
    rest = [int(float(x)) for x in a[3:]]
    if len(rest) >= 4:
        x, y, w, h = rest[:4]; im = im.crop((x, y, x + w, y + h)); rest = rest[4:]
    if rest:
        im = im.resize((rest[0], round(im.height * rest[0] / im.width)), Image.LANCZOS)
    im.save(a[2], 'WEBP', quality=95)
elif a[0] == 'sheet':
    out, cw, cols = a[1], int(a[2]), int(a[3])
    sep = a.index('--'); labels = a[4:sep]; files = a[sep + 1:]
    pairs = list(zip(files[0::2], files[1::2]))
    ch = round(cw * 520 / 1200)
    rows = -(-len(pairs) // cols)
    sheet = Image.new('RGB', (cols * cw, rows * 2 * ch), (17, 17, 17))
    d = ImageDraw.Draw(sheet)
    for i, (o, b) in enumerate(pairs):
        c, r = i % cols, i // cols
        for k, f in enumerate((o, b)):
            im = Image.new('RGB', (cw, ch), (30, 30, 30)) if f == 'none' else Image.open(f).convert('RGB').resize((cw, ch), Image.LANCZOS)
            sheet.paste(im, (c * cw, (r * 2 + k) * ch))
            d.text((c * cw + 6, (r * 2 + k) * ch + 4), f"{labels[i]} {'original' if k == 0 else 'baseline'}", fill=(255, 255, 255))
    sheet.save(out, 'WEBP', quality=95)
