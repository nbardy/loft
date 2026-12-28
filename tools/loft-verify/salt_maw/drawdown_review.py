"""Assemble the local screening page and standalone copy from the negative."""
from pathlib import Path
from base64 import b64encode
from html import escape
import argparse
import csv
import json
import subprocess

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("folder", type=Path)
cli.add_argument("--matched", type=Path, help="Matched low-angle face and crossing frames")
cli.add_argument("--previous", type=Path, help="Cataract negative for comparison")
cli.add_argument("--portrait", type=Path, help="Supersampled portrait from this cut")
args = cli.parse_args()
root = args.folder.resolve()
plan = json.loads((root/"frames/plan.json").read_text())
report = json.loads((root/"verification.json").read_text())
if not all(report["checks"].values()):
    raise ValueError("Unverified cut")
results = report["results"]
frames = root/"frames"
out = root/"stills"
out.mkdir(exist_ok=True)
opening, face, cross = plan["shots"]
fps = plan["fps"]
with (root/"intake.csv").open() as f:
    measurements = list(csv.DictReader(f))
volume = [float(v["swallowed_m3"]) for v in measurements]


def ink(frame):
    tick = (opening["start"]+(frame+.5)/fps)*24
    i = min(int(tick), len(volume)-2)
    return round(volume[i]+(volume[i+1]-volume[i])*(tick-i), 1)


def webp(file, tag):
    name = out/(tag+".webp")
    subprocess.run(["cwebp", "-q", "95", "-quiet", str(file), "-o", str(name)], check=True)
    return name


def path_for(shot, i, folder=frames):
    return folder/f"{shot['name']}-{i:04}.png"


sequence = [webp(path_for(opening, i), f"rim-{i:02}") for i in range(opening['frames'])]
portrait = webp(args.portrait or path_for(face, 53-opening["frames"]), "sunward")
wide = webp(path_for(cross, 41), "both-banks")
comparisons = []
if args.matched and args.previous:
    for prefix, frame, title in [
            ("face", 18, "The first slip"),
            ("face", 22, "First contact"),
            ("face", 26, "The release"),
            ("face", 53, "The high curl"),
            ("cross", 64, "Re-entry"),
            ("cross", 165, "The last plates")]:
        name = f"{prefix}-{frame:04}"
        before = webp(args.previous/(name+".png"), name+"-before")
        after = webp(args.matched/(name+".png"), name+"-after")
        comparisons.append((title, before, after, frame+(72 if prefix=="cross" else 0)))
clocks = [ink(i) for i in range(opening["frames"])]
previous_grade = root.parent/"cataract.html"
player = root/"Drawdown.mp4"


def publish(portable):
    def address(file):
        if not portable:
            return escape(file.relative_to(root.parent).as_posix(), quote=True)
        mime = "video/mp4" if file.suffix == ".mp4" else "image/webp"
        return f"data:{mime};base64," + b64encode(file.read_bytes()).decode()

    def anchor(path, label):
        return f'<a href="{escape(path)}">{label}</a>'

    links = ""
    if not portable:
        links = " &nbsp; ".join([anchor(address(player), "Film ↗"),
                               anchor(address(root/"frames/plan.json"), "Loft settings"),
                               anchor(address(root/"verification.json"), "Checks")])
        if previous_grade.exists():
            links += " &nbsp; " + anchor("cataract.html", "Cataract ↗")
    same = ""
    if comparisons:
        same = """<section><header><h2>The same instant</h2>
        <p>Left is Cataract. Right is Drawdown from the original camera.
        These stills keep the lens and clock fixed, including where the new edit cuts closer.</p></header>"""
        for title, old, new, frame in comparisons:
            same += f"""<figure><figcaption>{title} <span>{(frame+.5)/fps:.2f} s</span></figcaption>
            <div class="twins"><img loading="lazy" src="{address(old)}" alt="Cataract at {title}">
            <img loading="lazy" src="{address(new)}" alt="Drawdown at {title}"></div></figure>"""
        same += "</section>"
    settings = dict(opening=opening["frames"], fps=fps, values=clocks,
                    frames=[address(f) for f in sequence])
    body = f"""<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Drawdown · Salt Maw</title>
<style>
*{{box-sizing:border-box}}html{{color-scheme:dark;--gold:#ffb375;--pale:#ffecd5;background:#120f0e;color:var(--pale)}}
body{{margin:0 auto;max-width:1840px;padding:0 3.4vw 5rem;font:clamp(16px,1.22vw,20px)/1.48 system-ui,sans-serif}}
nav,.bar,figcaption{{display:flex;gap:1em;align-items:center;justify-content:space-between;flex-wrap:wrap}}
nav{{padding:1.2em 0;border-bottom:1px solid #55382c}}
nav,figcaption,.bar,footer,.key,output,button{{font:500 clamp(12px,1vw,16px)/1.4 ui-monospace,monospace}}
nav strong,.key{{text-transform:uppercase;letter-spacing:.105em;color:var(--gold)}}
nav a,footer a{{color:#ebceac;text-underline-offset:.25em}}
header{{display:grid;grid-template-columns:1.05fr 1fr;align-items:end;column-gap:3vw;padding:1.5em 0 1.4em}}
h1,h2{{font:400 clamp(50px,6.2vw,110px)/.99 Georgia,serif;letter-spacing:-.045em;margin:0}}
h2{{font-size:clamp(40px,4.5vw,80px)}}
p{{margin:.4em 0 0;color:#d0bca7;max-width:64ch}}
video,img{{display:block;width:100%;aspect-ratio:2/1;object-fit:contain;min-width:0;height:auto;background:#0d0b0a}}
button{{color:var(--pale);border:1px solid #644735;border-radius:.28em;background:none;padding:.56em .85em;cursor:pointer}}
button:hover,button:focus-visible{{border-color:var(--gold);background:#35221a}}
section{{margin-top:3em;border-top:1px solid #55382c}}figure{{margin:1em 0 2em}}
figcaption{{margin-bottom:.6em;color:#e6bb91}}.bar{{padding:.95em 0;color:#e5c5a6}}
.cues{{display:flex;gap:.5em;flex-wrap:wrap}}.twins{{display:grid;grid-template-columns:1fr 1fr;gap:.45em}}
input{{cursor:ew-resize;width:100%;margin:1em 0 0;accent-color:var(--gold)}}
output{{color:var(--gold)}}footer{{margin-top:3em;color:#cead94}}
@media(max-width:760px){{header,.twins{{grid-template-columns:1fr;gap:.6em}}section{{margin-top:1.7em}}}}
</style><body>
<nav><strong>Loft &nbsp; / &nbsp; Salt Maw</strong><span>{links}</span></nav>
<header><h1>Drawdown</h1><div><div class="key">Oasis &nbsp; / &nbsp; {plan['size']} &nbsp; / &nbsp; 24 fps</div>
<p>Watch the sand slide toward the dark cut in the dune. The first pale spray breaks around the rising lip.</p></div></header>
<video id="film" controls playsinline preload="metadata" poster="{address(portrait)}" src="{address(player)}"></video>
<div class="bar"><div class="cues"><button data-time="0">Start</button><button data-time=".63">Collapse</button>
<button data-time="2.229">High curl</button><button data-time="4.92">Re-entry</button>
<button data-time="8.76">Tail</button></div><span>14.5 s &nbsp; / &nbsp; Stereo</span></div>
<section><header><h2>The first second</h2><p>Drag through the opening one frame at a time. The counter tracks the loose surface layer as it passes through the inner rim.</p></header>
<img id="still" alt="Close view of the collapsing dune">
<input id="frame" type="range" min="0" value="22" step="1" max="{len(sequence)-1}" aria-label="Opening frame">
<div class="bar"><span id="where"></span><output id="readout" for="frame"></output>
<div class="cues"><button id="prev" aria-label="Previous frame">←</button>
<button id="next" aria-label="Next frame">→</button></div></div></section>
{same}
<section><header><h2>Under the arch</h2>
<p>The body passes through both banks at 25.2 m/s. Heavy sand falls along the slopes while the finer plume drifts through the backlight.</p></header>
<img loading="lazy" alt="The arc above the second sandbank" src="{address(wide)}"></section>
<footer>Loft · {len(report['checks'])} checks &nbsp; / &nbsp; {results['intake_m3']:.2f} m³ swallowed &nbsp; / &nbsp;
{-results['cover_min_m']:.2f} m maximum drop in the loose cover
<p>Sand moves between surface columns under gravity, friction and pressure from the rim. The cloud combines moving parcels with a reconstructed fine dust volume. It approximates the air flow.</p></footer>
<script>
const shot={json.dumps(settings)};
const byId=id=>document.getElementById(id);
const frame=byId('frame'),film=byId('film');
function show(i){{
  frame.value=i;
  const k=+frame.value;
  byId('still').src=shot.frames[k];
  byId('where').textContent='Frame '+String(k+1).padStart(2,'0')+' / '+shot.opening+'   ·   '+((k+.5)/shot.fps).toFixed(3)+' s';
  byId('readout').textContent=shot.values[k].toFixed(1)+' m³ swallowed';
}}
frame.oninput=()=>show(frame.value);
byId('prev').onclick=()=>show(+frame.value-1);
byId('next').onclick=()=>show(+frame.value+1);
for(const el of document.querySelectorAll('[data-time]'))el.onclick=()=>{{
  film.currentTime=+el.dataset.time;film.play().catch(()=>film.controls=true)
}};
show(frame.value);
</script></body></html>"""
    dest = root/"Drawdown-review.html" if portable else root.parent/(root.name+".html")
    dest.write_text(body)


publish(False)
publish(True)
