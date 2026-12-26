"""Build a local screening page from the saved Loft cut and its audio receipt."""
from pathlib import Path
from math import asinh, atan, cos, hypot, sin, sqrt, tan
import json
import shutil
import subprocess
import sys

folder = Path(sys.argv[1]).resolve()
scene = Path('scenes/salt_maw')
plan = json.loads((scene/'undercurrent.json').read_text())
live = plan['live']
fps = plan['fps']
start = plan['shots'][0]['start']
speed, angle, height = (live['jump.'+x] for x in ['mps', 'pitch_rad', 'height_m'])
b = tan(angle)
k = 9.81/(speed*cos(angle))**2

# In section, the two wings in scarp.wgsl vanish. The curve uses material
# distance from the launch collar, including the buried approach.
def bed(x):
    p, q = height+.27*(x+32), height-.615*(x+32)
    h = .5*(p+q-hypot(2, p-q))
    return .35+.5*(h+hypot(h, 1))


def primitive(m):
    return .5*(m*hypot(1, m)+asinh(m))


def arc(s):
    m = 0
    target = primitive(b)-s*k
    for _ in range(8):
        m -= (primitive(m)-target)/hypot(1, m)
    x = (b-m)/k
    return x-24, bed(-24)+x*(b-.5*k*x), atan(m)


lo, hi = 1., 155.
for _ in range(40):
    mid = (lo+hi)/2
    x, y, _ = arc(mid)
    if y > bed(x):
        lo = mid
    else:
        hi = mid
span = (lo+hi)/2
assert abs(span-107.83277) < .002, span


def point(s):
    if s < 0:
        d = min(-s, (1.155-angle)/.037)
        a = angle+.037*d
        return (-24-(sin(a)-sin(angle))/.037+(s+d)*cos(a),
                bed(-24)+(cos(a)-cos(angle))/.037+(s+d)*sin(a))
    x, y, a = arc(min(s, span))
    return x+max(0, s-span)*cos(a), y+max(0, s-span)*sin(a)


def path(points):
    return 'M'+' '.join(f'{5*(x+94):.2f},{335-5*y:.2f}' for x, y in points)


def webp(src, target):
    dst = folder/target
    if not dst.exists() or dst.stat().st_mtime < src.stat().st_mtime:
        subprocess.run(['cwebp', '-quiet', '-q', '95', str(src), '-o', str(dst)], check=True)


shutil.copyfile(scene/'undercurrent.json', folder/'settings.json')
shutil.copyfile('docs/showcase/salt_maw_breach.webp', folder/'portrait.webp')
audio = 'Undercurrent' if (folder/'audio/Undercurrent.json').exists() else 'rehearsal'
receipt = json.loads((folder/f'audio/{audio}.json').read_text())
movie = (folder/'Undercurrent.mp4').exists()
cues = receipt['scene_s']
events = ''.join(f'<button data-seek="{cues[key]-start:.4f}"><small>{cues[key]-start:05.2f} s</small>{label}</button>'
                 for key, label in [('lift', 'Sand lifts'), ('open', 'Jaws open'), ('hit', 'First contact'),
                                    ('reentry', 'Collar enters'), ('tail_leaves', 'Tail clears ridge'), ('tail_enters', 'Tail slips under')])
marks = [-80, -40, 0, 40, 80, 120]
grid = ''.join(f'<path d="M{5*(x+94)} 38v405" stroke="#ffc797" opacity=".12"/><text x="{5*(x+94)}" y="468">{x} m</text>' for x in marks)
sand = path((x, bed(x)) for x in range(-94, 148))
line = path(point(i/2) for i in range(-500, 740))
report = ''
if (folder/'reference.json').exists():
    sample = json.loads((folder/'reference.json').read_text())['lee']
    report = f'''<aside><b>Equation check &nbsp; / &nbsp; 1.50 s</b><p>On a uniform lee slope, a cubic metre released from rest travels {sample['stencil_m'][0]:.2f} m downhill in 18 steps. The suspended fraction falls to {100*sample['volume']:.1f}%. On flat ground the centre stays still. These are independent calculations on ideal slopes.</p>
    <a href="undercurrent/reference.json">Read the scalar results ↗</a></aside>'''
verification = folder/'verification.json'
if verification.exists():
    data = json.loads(verification.read_text())
    r = data['results']
    if all(data['checks'].values()):
        report += f"""<aside><b>Loft readback &nbsp; / &nbsp; {len(data['checks'])} checks passed</b>
        <p>The moving spine ranged from {r['min_chord_mps']:.3f} to {r['max_chord_mps']:.3f} m/s.
        The neck turned at most {r['neck_rpm']:.4f} rpm. Of {r['lift_m3']:,.1f} m³ launched,
        the bank tracer peaked at {r['peak_tracer_m3']:,.1f} m³.
        Maximum volume error was {r['drift_relative']:.2e} of the total release.</p>
        <a href="undercurrent/verification.json">Read the measurements ↗</a></aside>"""
pairs = []
for name, i, label in [('face', 53, 'Throat'), ('cross', 0, 'Shoulder'), ('cross', 40, 'Dive'),
                       ('cross', 64, 'Entry'), ('cross', 91, 'Arch'), ('cross', 165, 'Wake'), ('cross', 224, 'Tail')]:
    tag = f'{name}{i}'
    src = folder/'frames'/f'{name}-{i:04}.png'
    old = folder/'control'/f'{tag}-0000.png'
    if src.exists() and old.exists():
        webp(src, tag+'.webp')
        webp(old, tag+'-old.webp')
        pairs.append((tag, label))
comparison = ''
if pairs:
    controls = ''.join(f'<button data-pair="{tag}">{label}</button>' for tag, label in pairs)
    tag = pairs[0][0]
    comparison = f"""<section><small>Inward &nbsp; / &nbsp; Undercurrent</small><h2>Follow the edge of the sand</h2>
    <p>Drag across the frame. Both sides use the same lens, exposure and film stock. Watch the shadow at the foot of the plume, then the enamel in the throat.</p>
    <div class="row">{controls}</div><div id="stage"><img id="after" src="undercurrent/{tag}.webp" alt="Undercurrent"><img id="before" src="undercurrent/{tag}-old.webp" alt="Inward"><i></i><input id="wipe" type="range" min="0" max="100" value="45" aria-label="Fraction showing Inward"></div>
    <div class="bar"><small>Inward</small><small>Undercurrent</small></div></section>"""
hero = ''
if (folder/'hero/face53-0000.png').exists():
    webp(folder/'hero/face53-0000.png', 'Crest.webp')
    hero = '<section><a href="undercurrent/Crest.webp"><img src="undercurrent/Crest.webp" alt="Close view of the jaws and illuminated plume"></a><small>Plate I &nbsp; / &nbsp; The illuminated crest &nbsp; · &nbsp; full resolution ↗</small></section>'
source = f'undercurrent/audio/{audio}.wav'
player = ('<video id="clock" controls playsinline preload="metadata" poster="undercurrent/face53.webp" src="undercurrent/Undercurrent.mp4"></video>' if movie else
          f'<audio id="clock" controls preload="auto" src="{source}"></audio>')
state = ('Loft · 1440 × 720 · 24 fps' if movie else
         'Motion diagram · stereo rehearsal' if audio == 'rehearsal' else 'Motion diagram · stereo mix')
sound = ('Sand cues are estimated for this rehearsal.' if audio == 'rehearsal' else
         'Recorded release and landing volumes drive the synthesized hiss of sand.')
notes = '<a href="undercurrent/history.md">Branch inventory ↗</a>' if (folder/'history.md').exists() else ''
archive = ''
if (folder.parent.parent.parent/'site/studies/salt-maw.html').is_file():
    archive = '<a href="../../site/studies/salt-maw.html">Early portraits &amp; film ↗</a>'
page = f"""<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Salt Maw / Undercurrent</title><style>
*{{box-sizing:border-box}}body{{margin:0 auto;width:min(92%,1360px);background:#140f11;color:#ffeed8;font:18px/1.55 system-ui,sans-serif;padding:2rem 0 5rem}}
header,.row,.bar,footer{{display:flex;align-items:center;gap:1rem;flex-wrap:wrap;justify-content:space-between}}
small,b,footer,.bar{{font:500 clamp(11px,1vw,14px)/1.5 ui-monospace,monospace;text-transform:uppercase;letter-spacing:.09em;color:#efa46d}}
h1,h2{{font:normal clamp(3.3rem,9vw,9rem)/.95 Georgia,serif;letter-spacing:-.062em;margin:.26em 0 .38em}}
h2{{font-size:clamp(2rem,5vw,4.6rem)}}p{{color:#dac4b1;max-width:72ch;margin:1rem 0 1.7rem}}section,footer{{margin-top:3.1rem;border-top:1px solid #674437;padding-top:1.6rem}}
img,video,svg,audio{{display:block;width:100%;margin:0 auto 1rem}}audio{{color-scheme:dark}}video{{max-height:76vh;background:#080604}}svg{{margin:0}}
text{{fill:#e7c0a0;font:15px ui-monospace,monospace;text-anchor:middle}}.row{{gap:5px;margin:1rem 0}}button{{background:#281c1b;color:#ffedd5;cursor:pointer;padding:.8rem;flex:1 1 105px;border:0;text-align:left;font:inherit;font-size:15px}}
button small{{display:block}}button:hover,button[aria-pressed=true]{{background:#673927}}a{{color:#efab77;text-underline-offset:.25em}}
aside,article{{display:grid;grid-template-columns:minmax(220px,1fr) 2fr;gap:2rem;margin-top:2.3rem;align-items:start}}aside p{{margin:0}}aside a{{grid-column:2}}.bar{{margin:.8rem 0}}
#stage{{--edge:45%;position:relative}}#stage img{{margin:0}}#before,#stage input,#stage i{{position:absolute;inset:0}}#before{{clip-path:inset(0 calc(100% - var(--edge)) 0 0)}}#stage i{{left:var(--edge);width:1px;background:ivory}}#stage input{{cursor:ew-resize;opacity:0;width:100%;height:100%;margin:0}}#stage:focus-within{{outline:1px solid #f0b27c}}
@media(max-width:690px){{article,aside{{display:block}}aside p{{margin:1rem 0}}body{{font-size:16px}}}}
</style>
<header><small>Salt Maw &nbsp; / &nbsp; Fossil · Oasis</small><small>{state} &nbsp; · &nbsp; 14.5 s</small></header>
<h1>Undercurrent</h1>{player}
<div class="bar"><span>Longitudinal section · analytic path</span><output id="time">00.00 s</output></div>
<svg viewBox="0 0 1200 490" role="img" aria-label="Cross section of the worm following a constant-speed path between banks">
<defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#702e29"/><stop offset=".47" stop-color="#d07946"/><stop offset=".78" stop-color="#ffdca1"/></linearGradient>
<linearGradient id="soil" x2="0" y2="1"><stop stop-color="#904527"/><stop offset="1" stop-color="#251721"/></linearGradient>
<path id="track" d="{line}" pathLength="619.5"/><path id="land" d="{sand}V490H0Z"/></defs>
<rect width="1200" height="490" fill="url(#sky)"/><use href="#land" fill="url(#soil)"/>
<g stroke="#e78e56" stroke-width="1" fill="none" opacity=".26">{"".join(f'<use href="#land" transform="translate(0 {i})"/>' for i in (9,23,45,78,124,190))}</g>
{grid}<path d="{sand}" stroke="#ffd79e" fill="none" stroke-width="2"/>
<g fill="none"><use href="#track" stroke="#ffdeac" stroke-dasharray="1.4 1.2" opacity=".5"/>
<g id="motion" stroke-dashoffset="-29.02"><use href="#track" stroke="#170f16" stroke-width="49" stroke-dasharray="192 800"/>
<use href="#track" stroke="#612f2d" stroke-width="38" stroke-dasharray="192 800"/>
<use href="#track" stroke="#eb975f" stroke-width="2" stroke-dasharray="192 800"/>
<use href="#track" stroke="#fed59b" stroke-width="45" stroke-dasharray="1.6 800" stroke-dashoffset="-219.42" id="collar"/></g></g>
<g fill="#fff1d0"><circle cx="350" cy="{335-5*bed(-24)}" r="5"/><circle cx="{5*(arc(span)[0]+94)}" cy="{335-5*arc(span)[1]}" r="5"/></g>
<text x="147" y="74" style="fill:#ffe0bc">01 / LAUNCH</text><text x="1038" y="237" style="fill:#592b21">02 / RECEIVER</text></svg>
<div class="row">{events}</div>
<p>Press play or jump to a cue. The ivory band marks the collar. The 192 m spine keeps moving at 25.2 m/s through both banks. The section shows the centreline and the original dune profile. {sound}</p>
{hero}{comparison}
<section><small>Transport &nbsp; / &nbsp; 12 Hz</small><h2>Where the dust lands</h2>
<p>Each release feeds a shallow current over the changing slope. Gravity and wind carry it between cells. The lighting pass traces sunlight down through the cloud to the sand and measures how much reflected light makes it back up.</p>{report}</section>
<section><article><div><img src="undercurrent/portrait.webp" alt="Earlier vertical breach"><small>Archive · early breach</small></div><div><small>From the Loft branches</small><h2>Keep the light on the ridge</h2>
<p>The early portrait set the colours. Inward gave the jaws their five rows of hooks. Undercurrent keeps the upper plume and tests a new source of motion for the low sand. A wet mineral surface catches a dim red reflection inside the mouth.</p>
<p>The physics work in Live DM suggested separating the material that leaves the dune from the material that stays. This crossing supplies its own release history.</p>{archive}</div></article></section>
<footer><a href="undercurrent/settings.json">Loft settings ↗</a><a href="{source}">Stereo WAV ↗</a>{notes}<a href="undercurrent/audio/{audio}.json">Cue sheet ↗</a></footer>
<script>
const player=document.querySelector('#clock'), motion=document.querySelector('#motion'), time=document.querySelector('#time');
function show(){{
 const t=player.currentTime, s=25.2*(t+1.25-2.4);
 motion.setAttribute('stroke-dashoffset',-(250+s-192));
 document.querySelector('#collar').setAttribute('stroke-dashoffset',-(250+s-1.6));
 time.textContent=t.toFixed(2).padStart(5,'0')+' s  /  14.50 s';
}}
function tick(){{show(); if(!player.paused&&!player.ended) requestAnimationFrame(tick)}}
player.addEventListener('play',tick); player.addEventListener('seeked',show); player.addEventListener('timeupdate',show); show();
for(const el of document.querySelectorAll('[data-seek]'))el.onclick=()=>{{player.currentTime=Number(el.dataset.seek);show()}};
const buttons=document.querySelectorAll('[data-pair]');
for(const el of buttons)el.onclick=()=>{{
 for(const item of buttons)item.setAttribute('aria-pressed',item===el);
 const base='undercurrent/'+el.dataset.pair;
 document.querySelector('#before').src=base+'-old.webp';document.querySelector('#after').src=base+'.webp';
}};
if(buttons.length){{buttons[0].click(); document.querySelector('#wipe').oninput=e=>document.querySelector('#stage').style.setProperty('--edge',e.target.value+'%')}}
</script></html>"""
target = folder.parent/'undercurrent.html'
target.with_suffix('.pending').write_text(page)
target.with_suffix('.pending').replace(target)
print(target, state)
