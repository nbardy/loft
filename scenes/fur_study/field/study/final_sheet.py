"""Assemble the two fixed-camera comparisons from a scored beauty round."""
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from measure import cache

rnd = sys.argv[1]
meta = Path.home() / 'git/loft/out/meta'
photo = Image.open(meta/'refs/otter/05.jpg').convert('RGB')
out = meta/'fur/field'
sheet = Image.new('RGB',(1600,650),(15,15,15))
draw = ImageDraw.Draw(sheet)
for i,name in enumerate([None,'a_otter','d_otter_wet','d_otter_dry',None,'b_ball','c_ball_wet','c_ball_dry']):
    x,y=(i%4)*400,(i//4)*325
    if name:
        src = cache(root/rnd/(name+'.loft'))
        ms = json.loads((src/'timing.json').read_text())['frame_gpu_p95_ms']
        img = Image.open(src/'frame_000.png').convert('RGB')
        label = {'a_otter':'Otter4 base','b_ball':'Bare ball'}.get(name,' '.join(reversed(name.split('_')[1:])).capitalize())
        label += f'   {ms:.1f} ms'
    else:
        img = photo.copy() if i==0 else photo.crop((470,305,715,405))
        label = 'Photo 05' if i==0 else 'Photo 05   cheek detail'
    img.thumbnail((397,300),Image.Resampling.LANCZOS)
    if i==4:
        img=img.resize((397,162),Image.Resampling.LANCZOS)
    sheet.paste(img,(x+(397-img.width)//2,y+20+(300-img.height)//2))
    draw.text((x+5,y+4),label,fill='white')
sheet.save(out/'view/final.webp',quality=95)
