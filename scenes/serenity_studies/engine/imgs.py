# Image helpers for render.cjs (Pillow; this ffmpeg has no libwebp). WebP quality 95.
#   imgs.py convert SRC OUT [width]
#   imgs.py sheet OUT CELLW COLS ROWLABELS... -- COLLABELS... -- FILES...     row-major grid, labels on each cell
#   imgs.py label SRC OUT MARKS_JSON WIDTH     numbered markers on the picture, the key in a panel on the right
import sys, json
from PIL import Image, ImageDraw, ImageFont
a = sys.argv[1:]
def font(size):
    for f in ['/System/Library/Fonts/Supplemental/Arial.ttf', '/System/Library/Fonts/Helvetica.ttc']:
        try: return ImageFont.truetype(f, size)
        except Exception: pass
    return ImageFont.load_default()
if a[0] == 'convert':
    im = Image.open(a[1]).convert('RGB')
    if len(a) > 3:
        w = int(a[3]); im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
    im.save(a[2], 'WEBP', quality=95)
elif a[0] == 'sheet':
    out, cw, cols = a[1], int(a[2]), int(a[3])
    s1 = a.index('--'); s2 = a.index('--', s1 + 1)
    rows, colsl, files = a[4:s1], a[s1 + 1:s2], a[s2 + 1:]
    ch = round(cw * 520 / 1200)
    sheet = Image.new('RGB', (cols * cw, len(rows) * ch), (17, 17, 17))
    d = ImageDraw.Draw(sheet); fn = font(15)
    for i, f in enumerate(files):
        c, r = i % cols, i // cols
        sheet.paste(Image.open(f).convert('RGB').resize((cw, ch), Image.LANCZOS), (c * cw, r * ch))
        t = f'{rows[r]}  {colsl[c]}'
        d.rectangle((c * cw + 3, r * ch + 3, c * cw + 9 + d.textlength(t, font=fn), r * ch + 22), fill=(0, 0, 0))
        d.text((c * cw + 6, r * ch + 4), t, fill=(255, 255, 255), font=fn)
    sheet.save(out, 'WEBP', quality=95)
elif a[0] == 'label':
    src, out, marks, width = a[1], a[2], json.loads(a[3]), int(a[4])
    im = Image.open(src).convert('RGB')
    k = width / im.width
    im = im.resize((width, round(im.height * k)), Image.LANCZOS)
    panel = 1150
    canvas = Image.new('RGB', (width + panel, im.height), (14, 14, 16))
    canvas.paste(im, (0, 0))
    d = ImageDraw.Draw(canvas); fm = font(30); ft = font(27)
    y = 30
    for i, m in enumerate(marks):
        neck = 'NECK' in m['text']
        col = (90, 220, 255) if neck else (255, 214, 90)
        x0, y0 = m['x'] * k, m['y'] * k
        r = 21
        d.ellipse((x0 - r, y0 - r, x0 + r, y0 + r), outline=col, width=4, fill=(0, 0, 0))
        n = str(i + 1)
        d.text((x0 - d.textlength(n, font=fm) / 2, y0 - 17), n, fill=col, font=fm)
        # the key, wrapped
        words, lines, line = m['text'].split(), [], ''
        for w in words:
            if d.textlength(line + ' ' + w, font=ft) > panel - 110: lines.append(line); line = w
            else: line = (line + ' ' + w).strip()
        lines.append(line)
        d.text((width + 24, y), n, fill=col, font=fm)
        for j, l in enumerate(lines):
            d.text((width + 74, y + 2 + 33 * j), l, fill=(230, 230, 230) if not neck else col, font=ft)
        y += 33 * len(lines) + 20
    canvas.save(out, 'WEBP', quality=95)
