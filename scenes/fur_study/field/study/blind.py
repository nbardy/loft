"""Show both fixed cameras without look labels. Emit the key to a separate file."""
from pathlib import Path
import secrets
import sys
from PIL import Image, ImageDraw

out = Path.home() / 'git/loft/out/meta/fur/field'
round_dir = out / sys.argv[1]
files = [round_dir / (name+'.webp') for name in sys.argv[2:]]
if len(files) != 4:
    raise ValueError("supply two otters followed by two balls")
rng = secrets.SystemRandom()
pairs = [files[:2],files[2:]]
for pair in pairs:
    rng.shuffle(pair)
photo = Image.open(out.parent.parent/'refs/otter/05.jpg').convert('RGB')
sheet = Image.new('RGB',(1600,690),(18,18,18))
sheet.paste(photo.resize((490,322)),(20,24))
d = ImageDraw.Draw(sheet)
d.text((20,4),'Photo 05',fill='white')
key = []
for row,pair in enumerate(pairs):
    for col, path in enumerate(pair):
        name = chr(65 + row*2 + col)
        shot = Image.open(path).convert('RGB').resize((448,336),Image.Resampling.LANCZOS)
        x,y=590+col*495,row*345
        sheet.paste(shot,(x,y+8))
        d.text((x-22,y+10),name,fill='white')
        key.append(f'{name} {path.stem}')
sheet.save(out/'view/blind.webp', quality=95)
(out/'blind-key.txt').write_text('\n'.join(key)+'\n')
