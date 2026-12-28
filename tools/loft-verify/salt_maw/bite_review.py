"""Build the contact study from the previous and current Loft negatives."""
from base64 import b64encode
import argparse
import csv
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("folder", type=Path)
parser.add_argument("previous", type=Path)
args = parser.parse_args()
root = args.folder.resolve()
prior = args.previous.resolve()
out = root / "plates"
out.mkdir(exist_ok=True)
report = json.loads((root/"verification.json").read_text())
results = report["results"]
if not all(report["checks"].values()):
    raise ValueError("Unverified take")
plans = [json.loads((p/"frames/plan.json").read_text()) for p in (prior,root)]
old, new = plans
for key in ("start", "end", "frames", "samples", "lens", "shutter_deg"):
    if old["shots"][0][key] != new["shots"][0][key]:
        raise ValueError(f"Unmatched opening {key}")


def fixed_controls(plan):
    return {k:v for k,v in plan["live"].items() if k not in {"bite_response", "intake_dust"}}


if fixed_controls(new) != fixed_controls(old) or old["live"].get("bite_response",0) != 0:
    raise ValueError("A non-contact control has changed")
if old["size"] != new["size"]:
    raise ValueError("Compare at equal resolution")
indices = list(range(12,29))


def uptake(folder):
    # Exposures lie halfway between 24 Hz ledger entries. Read the
    # change over the actual interval even on a zero-flow frame.
    with (folder/"intake.csv").open() as source:
        samples = list(csv.DictReader(source))
    values = []
    for i in indices:
        start = new["shots"][0]["start"]+i/24
        a,b = samples[round(24*start):round(24*start)+2]
        if abs(float(a["t_s"])-start)>1e-6 or abs(float(b["t_s"])-start-1/24)>1e-6:
            raise ValueError("Sand clock differs from the film")
        low,high = float(a["swallowed_m3"]),float(b["swallowed_m3"])
        values.append([round((low+high)/2,1),round((high-low)*24)])
    return values


uptake_curves = [uptake(prior), uptake(root)]


def still(folder, i, prefix):
    frame = folder / "frames" / f"rim-{i:04d}.png"
    image = out/f"{prefix}-{i}.webp"
    subprocess.run(["cwebp","-quiet","-q","95",str(frame),"-o",str(image)], check=True)
    return image


def embed(file):
    mime = "video/mp4" if file.suffix==".mp4" else "image/webp"
    return f'data:{mime};base64,' + b64encode(file.read_bytes()).decode()

pictures = [[embed(still(p,i,tag)) for p,tag in [(prior,"before"), (root,"after")]] for i in indices]
movie = root/"Ingestion.mp4"
stage = '''<!DOCTYPE html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Salt Maw · Ingestion</title>
<style>
:root{color-scheme:dark;--gold:#f8ac70;--cream:#ffe8ca;--line:#564234}
*{box-sizing:border-box}body{max-width:1520px;margin:0 auto;background:#130f0d;color:var(--cream);padding:clamp(16px,3vw,55px);font:17px/1.55 system-ui}
header,nav,.bar{display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap}
header{border-bottom:1px solid var(--line);padding-bottom:12px}
h1,h2{font:normal clamp(40px,6.7vw,108px)/1 Georgia;margin:22px 0;letter-spacing:-.045em}
h2{font-size:clamp(36px,4vw,60px)}
p{color:#d9c3b0;margin:.5em 0 1em;max-width:68ch}
code,b,small,button,output,a{font:14px/1.5 ui-monospace,monospace}
code,small{color:var(--gold);letter-spacing:.1em;text-transform:uppercase}
video,.pair{display:block;width:100%;background:#090806;aspect-ratio:2}
section{margin-top:42px;padding-top:24px;border-top:1px solid var(--line)}
button,a{padding:9px 14px;border:1px solid var(--line);border-radius:3px;color:var(--cream);cursor:pointer;background:none;text-decoration:none}
button:hover,a:hover{border-color:var(--gold)}
button[aria-pressed=true]{background:var(--cream);color:#18120b}
nav{gap:7px;margin:12px 0}.pair{position:relative;overflow:hidden;cursor:ew-resize;touch-action:pan-y}
.pair img{position:absolute;inset:0;width:100%;height:100%;pointer-events:none}
#seam{position:absolute;top:0;left:50%;bottom:0;width:1px;background:var(--cream);pointer-events:none}
#seam:after{content:'↔';position:absolute;top:50%;left:0;background:var(--cream);padding:0 5px;border-radius:4px;color:#22140b;transform:translate(-50%,-50%)}
input{accent-color:var(--gold);flex:1;min-width:100px}
.stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:16px;margin:25px 0}
.stats div{border-top:1px solid var(--line);padding:14px 0;color:#cfb79c}
strong{font:normal 39px/1.35 Georgia;display:block;color:var(--cream)}
.ledger{display:grid;grid-template-columns:max-content minmax(45px,1fr) max-content;align-items:center;gap:8px 16px;color:#d9c3b0;font:14px/1.5 ui-monospace,monospace}
.ledger div{background:#38271e;height:7px}.ledger i{display:block;background:#b3947b;height:100%}
#currentBar{background:var(--gold)}
@media(max-width:580px){.ledger{font-size:12px;gap:6px}.ledger output{font-size:11px}}
footer{padding:20px 0} .bar{margin:12px 0}
</style>
<header><code>Salt Maw &nbsp; / &nbsp; Loft</code><small>Oasis &nbsp; · &nbsp; 24 fps</small></header>
<h1>Ingestion</h1>
<p>The dune buckles between the three lips. Follow the sheet of sand into the dark as the teeth rise through it.</p>
<video id="movie" playsinline autoplay controls loop muted preload="auto"></video>
<div class="bar"><nav id="speeds"><button data-rate="1">Real time</button><button data-rate=".5">Half speed</button><button data-rate=".25">Quarter speed</button></nav>
<a download="Ingestion.mp4" id="save">Save film ↓</a></div>
<section><small>01 &nbsp; / &nbsp; First contact</small><h2>Inside the bite</h2>
<p>Drag across the image to compare the same instant. Move through the opening with the slider or the arrow keys.</p>
<div class="bar"><nav id="views"><button data-position="1">Previous</button><button data-position=".5">Split</button><button data-position="0">Current</button></nav><output id="time"></output></div>
<div class="pair" id="pair"><img id="after" alt="Current mouth with falling sand"><img id="before" alt="Previous early opening"><div id="seam"></div></div>
<div class="bar"><button id="prev" aria-label="Previous frame">←</button><input type="range" min="12" max="28" value="23" id="frame" aria-label="Frame"><button id="next" aria-label="Next frame">→</button></div>
<nav id="moments"><button data-i="17">Collapse</button><button data-i="20">Lift</button><button data-i="23">Split</button><button data-i="28">Fangs</button></nav>
<p>How much sand has passed into the mouth? Each bar shows the total so far. The rate covers the selected frame.</p>
<div class="ledger">Previous<div><i id="previousBar"></i></div><output id="previousFlow"></output>
Current<div><i id="currentBar"></i></div><output id="currentFlow"></output></div>
</section>
<section><small>02 &nbsp; / &nbsp; Measured in Loft</small><h2>What moved</h2>
<div class="stats">STATS</div>
<p>At 1.19 seconds, FANGS teeth registered contact. Removing the teeth changed the paths of DEFLECT streams by more than a centimetre. This count includes streams behind the lips.</p>
<p>The last completed sand step changes the pressure on the folded tip. The jaw opens farther as the layer gives way. Loft then solves the sand again with that new opening.</p>
<p>Both takes use the same camera and Oasis grade. The new take also raises the visibility of the sand streams. This changes their appearance and shadow. The intake readings come from the bed simulation.</p>
<p>Grains can ride the rolled lip, slide and scatter off moving teeth. The sand intercepts sunlight on its way to the jaw. The body follows the same path in both takes. The teeth use tapered collision shapes and the airborne cloud remains a reconstruction.</p>
</section><footer><code>Salt Maw &nbsp; / &nbsp; Ingestion</code></footer>
<script>
const pairs=PAIRS, curves=CURVES;
const $=id=>document.getElementById(id), movie=$('movie'), pair=$('pair'), slider=$('frame');
movie.src=$('save').href=@FILM@; movie.poster=pairs[11][1];
function select(group,attr,value){for(const b of $(group).children)b.setAttribute('aria-pressed',Number(b.dataset[attr])===value)}
function rate(x){movie.playbackRate=x;select('speeds','rate',x)}
function view(x){
 $('before').style.clipPath='inset(0 '+(100*(1-x))+'% 0 0)';
 $('seam').style.left=(100*x)+'%'; $('seam').hidden=x===0||x===1;
 select('views','position',x)
}
function show(i){
 slider.value=i; i=Number(slider.value); const [a,b]=pairs[i-12];
 $('before').src=a; $('after').src=b;
 $('time').textContent=((i+.5)/24).toFixed(3)+' s   /   frame '+(i+1)+' of 29';
 const maximum=Math.max(...curves.flat().map(q=>q[0]));
 for(const [n,key] of ['previous','current'].entries()){
   const [m,r]=curves[n][i-12];
   $(key+'Bar').style.width=100*m/maximum+'%';
   $(key+'Flow').textContent=m.toFixed(1)+' m³  ·  '+r+' m³/s'
 }
 select('moments','i',i)
}
for(const b of $('speeds').children)b.onclick=()=>{rate(+b.dataset.rate);movie.play()};
for(const b of $('views').children)b.onclick=()=>view(+b.dataset.position);
for(const b of $('moments').children)b.onclick=()=>show(+b.dataset.i);
function split(e){const r=pair.getBoundingClientRect();view(Math.min(1,Math.max(0,(e.clientX-r.left)/r.width)))}
pair.onpointerdown=e=>{pair.setPointerCapture(e.pointerId);split(e)};
pair.onpointermove=e=>{if(pair.hasPointerCapture(e.pointerId))split(e)};
slider.oninput=()=>show(+slider.value);
$('next').onclick=()=>show(+slider.value+1);$('prev').onclick=()=>show(+slider.value-1);
document.onkeydown=e=>{if(e.target===slider||e.target===movie)return;
 if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();show(+slider.value+(e.key==='ArrowRight'?1:-1))}};
show(23);view(0);rate(1);
</script></html>'''
stats = [(f'{100*results["extra_reach_m"]:.0f} cm','extra reach as load falls'),
         (f'{results["intake_m3"]:.1f} m³','loose sand taken from the bed'),
         (f'{results["reference_intake_m3"]:.1f} m³','previous loose intake'),
         (f'{results["min_mps"]:.1f} m/s','forward speed')]
stage = stage.replace("FANGS", str(results["fangs_touched"])).replace("DEFLECT", str(results["deflected_strands"]))
html = stage.replace("STATS", "".join(f"<div><strong>{v}</strong>{name}</div>" for v,name in stats))
(root/"Ingestion.html").write_text(html.replace("CURVES",json.dumps(uptake_curves)).replace("PAIRS",json.dumps(pictures)).replace("@FILM@",json.dumps(embed(movie))))
