"""Build an offline screening page and a portable copy with every image embedded."""
from pathlib import Path
from base64 import b64encode
from html import escape
import argparse
import csv
import json
import subprocess

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("folder", type=Path)
cli.add_argument("--matched", type=Path, help="Same-camera exposures, with plan.json")
cli.add_argument("--previous", type=Path, help="Cataract negative for comparison")
cli.add_argument("--portrait", type=Path, help="Supersampled portrait from this cut")
args = cli.parse_args()
root = args.folder.resolve()
frames = root/"frames"
plan = json.loads((frames/"plan.json").read_text())
report = json.loads((root/"verification.json").read_text())
if not report["checks"] or not all(report["checks"].values()):
    raise ValueError("Unverified cut")
results = report["results"]
out = root/"stills"
out.mkdir(exist_ok=True)
opening, face, cross = plan["shots"]
fps = plan["fps"]
with (root/"intake.csv").open() as f:
    volume = [float(v["swallowed_m3"]) for v in csv.DictReader(f)]


def ink(frame):
    tick = (opening["start"]+(frame+.5)/fps)*24
    i = int(tick)
    return volume[i]+(volume[i+1]-volume[i])*(tick-i)


def webp(file, tag):
    name = out/(tag+".webp")
    subprocess.run(["cwebp", "-q", "95", "-quiet", str(file), "-o", str(name)], check=True)
    return name


def frame_path(shot, i):
    return frames/f"{shot['name']}-{i:04}.png"


sequence = [webp(frame_path(opening, i), f"rim-{i:02}") for i in range(opening["frames"])]
portrait = webp(args.portrait or frame_path(face, 53-opening["frames"]), "sunward")
player = root/"Drawdown.mp4"
replay = root/"First-contact.mp4"
if not player.is_file():
    raise ValueError(f"Missing film at {player}")
if bool(args.matched) != bool(args.previous):
    cli.error("Supply both camera folders to build a comparison")
comparisons = []
if args.matched:
    old = json.loads((args.previous/"plan.json").read_text())
    new = json.loads((args.matched/"plan.json").read_text())
    if any(old[k] != new[k] for k in ("shots", "fps", "size")) or plan["live"] != new["live"]:
        raise ValueError("Comparison requires matching cameras, time, resolution and current settings")
    for prefix, frame, title in [
            ("face", 18, "The first slip"),
            ("face", 22, "First contact"),
            ("face", 26, "Release"),
            ("face", 53, "The high curl"),
            ("cross", 64, "Re-entry"),
            ("cross", 165, "The last plates")]:
        name = f"{prefix}-{frame:04}"
        before = webp(args.previous/(name+".png"), name+"-before")
        after = webp(args.matched/(name+".png"), name+"-after")
        shot = next(q for q in new["shots"] if q["name"] == prefix)
        clock = shot["start"]-opening["start"]+(frame+.5)/fps
        comparisons.append((title, before, after, clock))
plates = []
if args.portrait:
    hero = args.portrait.parent
    if json.loads((hero/"plan.json").read_text())["live"] != plan["live"]:
        raise ValueError("Portrait and film settings differ")
    for name, label, i in [
            ("cut", "Inside the slip face", 18), ("intake", "Aperture", 22),
            ("return", "Sand between the teeth", 27), ("porcelain", "The high curl", 53),
            ("arc", "Above the basin", 113), ("impact", "The far bank", 136)]:
        picture = portrait if name == "porcelain" else webp(hero/f"{name}-0000.png", name)
        plates.append((picture, label, (i+.5)/fps))
else:
    plates.append((webp(frame_path(cross, 41), "both-banks"), "Above the basin", 113.5/fps))

clocks = [round(ink(i), 2) for i in range(len(sequence))]
chart = " ".join(f"{i*10},{100-95*v/volume[-1]:.2f}" for i, v in enumerate(clocks))
peak = max(range(len(volume)-1), key=lambda i: volume[i+1]-volume[i])
peak_clock = (peak+.5)/24-opening["start"]


def publish(portable):
    def address(file):
        if not portable:
            return escape(file.relative_to(root.parent).as_posix(), quote=True)
        mime = "video/mp4" if file.suffix == ".mp4" else "image/webp"
        return f"data:{mime};base64," + b64encode(file.read_bytes()).decode()

    links = []
    if not portable:
        links = [f'<a href="{address(file)}">{label}</a>' for file, label in [
            (player, "Film ↗"), (root/"Drawdown-review.html", "Portable copy"),
            (frames/"plan.json", "Loft settings"), (root/"verification.json", "Checks"),
            (root.parent/"drawdown.html", "Early print"), (root.parent/"cataract.html", "Cataract")
        ] if file.name == "Drawdown-review.html" or (file.exists() and file != root.parent/(root.name+".html"))]
    same = ""
    if comparisons:
        same = """<section id="comparison"><header><h2>The same instant</h2>
        <p>Cataract on the left, Drawdown on the right. Both use the original camera at the same time and resolution.
        Select a frame to inspect it at full size.</p></header>"""
        for title, old_image, new_image, clock in comparisons:
            same += f"""<figure><figcaption>{title} <span>{clock:.3f} s</span></figcaption>
            <div class="twins"><button class="plate"><img loading="lazy" src="{address(old_image)}" alt="Cataract · {title}"></button>
            <button class="plate"><img loading="lazy" src="{address(new_image)}" alt="Drawdown · {title}"></button></div></figure>"""
        same += "</section>"
    slow = ""
    if replay.exists():
        slow = f"""<section><header><h2>In the slip face</h2>
        <div><div class="key">Quarter speed &nbsp; / &nbsp; Silent</div>
        <p>Watch the loose layer fold inward. Loft sampled this view 96 times per second of motion.
        The bed updates at 24 Hz between the measured mouth poses.</p></div></header>
        <video controls playsinline muted loop preload="metadata" poster="{address(sequence[22])}" src="{address(replay)}"></video></section>"""
    plates_html = "".join(f"""<figure><figcaption>{label} <span>{clock:.3f} s</span></figcaption>
        <button class="plate"><img loading="lazy" src="{address(file)}" alt="{label}"></button></figure>"""
        for file, label, clock in plates)
    settings = dict(fps=fps, values=clocks, frames=[address(f) for f in sequence])
    body = f"""<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Drawdown · Salt Maw</title>
<style>
*{{box-sizing:border-box}}html{{color-scheme:dark;--gold:#ffb375;--pale:#ffecd5;background:#120f0e;color:var(--pale)}}
body{{margin:0 auto;max-width:1840px;padding:0 3.4vw 5rem;font:clamp(16px,1.22vw,20px)/1.48 system-ui,sans-serif}}
nav,.bar,figcaption,.links{{display:flex;gap:1em;align-items:center;justify-content:space-between;flex-wrap:wrap}}
nav{{padding:1.2em 0;border-bottom:1px solid #55382c}}
nav,figcaption,.bar,footer,.key,output,button{{font:500 clamp(12px,1vw,16px)/1.4 ui-monospace,monospace}}
nav strong,.key{{text-transform:uppercase;letter-spacing:.105em;color:var(--gold)}}
a{{color:#ebceac;text-underline-offset:.25em}}
header{{display:grid;grid-template-columns:1.05fr 1fr;align-items:end;column-gap:3vw;padding:1.5em 0 1.4em}}
h1,h2{{font:400 clamp(50px,6.2vw,110px)/.99 Georgia,serif;letter-spacing:-.045em;margin:0}}
h2{{font-size:clamp(40px,4.5vw,80px)}}
p{{margin:.4em 0 0;color:#d0bca7;max-width:64ch}}
video,img{{display:block;width:100%;aspect-ratio:2/1;object-fit:contain;min-width:0;height:auto;background:#0d0b0a}}
video{{max-height:74svh}}
button{{color:var(--pale);border:1px solid #644735;border-radius:.28em;background:none;padding:.56em .85em;cursor:pointer}}
button:hover,button:focus-visible{{border-color:var(--gold);background:#35221a}}
.plate{{display:block;border:0;padding:0;width:100%;cursor:zoom-in}}
.plate:hover,.plate:focus-visible{{outline:1px solid var(--gold);outline-offset:.15em}}
section{{margin-top:3em;border-top:1px solid #55382c}}figure{{margin:0 0 2em;min-width:0}}
figcaption{{margin-bottom:.6em;color:#e6bb91}}.bar{{padding:.95em 0;color:#e5c5a6}}
.cues{{display:flex;gap:.5em;flex-wrap:wrap}}.twins{{display:grid;grid-template-columns:1fr 1fr;gap:.65em}}
input{{cursor:ew-resize;width:100%;margin:.75em 0 0;accent-color:var(--gold)}}
output{{color:var(--gold)}}footer{{margin-top:3em;color:#cead94}}
.take{{display:grid;grid-template-columns:2.2fr 1fr;gap:2vw;align-items:center}}
.take svg{{width:100%;margin:1em 0 .2em;background:#211814;border-bottom:1px solid #684931}}
.readout{{min-width:0}}.readout output{{font-size:clamp(22px,2.1vw,39px)}}
dialog{{color:var(--pale);padding:.65em;width:max-content;max-width:99vw;background:#120f0e;border:1px solid #72472f}}
dialog::backdrop{{background:#090504ed}}dialog img{{width:auto;max-width:96vw;max-height:82vh;cursor:zoom-in}}
dialog img.large{{width:auto;max-width:none;max-height:none;cursor:zoom-out}}
dialog .bar{{position:sticky;left:0;top:0;padding:.3em 0 .6em;background:#120f0e}}
@media(max-width:850px){{header,.twins,.take{{grid-template-columns:1fr;gap:.75em}}section{{margin-top:1.7em}}.take svg{{max-height:89px}}}}
</style><body>
<nav><strong>Loft &nbsp; / &nbsp; Salt Maw</strong><span class="links">{' '.join(links)}</span></nav>
<header><h1>Drawdown</h1><div><div class="key">Oasis &nbsp; / &nbsp; {plan['size'].replace('x',' × ')} &nbsp; / &nbsp; 24 fps</div>
<p>Watch the sand slip into the mouth before the three valves break the crest. The first pale curl follows the far shoulder.</p></div></header>
<video id="film" controls playsinline preload="metadata" poster="{address(portrait)}" src="{address(player)}"></video>
<div class="bar"><div class="cues"><button data-time="0">Start</button><button data-time=".63">Collapse</button>
<button data-time="2.229">High curl</button><button data-time="4.92">Re-entry</button>
<button data-time="8.76">Tail</button></div><span>14.5 s &nbsp; / &nbsp; 1× &nbsp; / &nbsp; Stereo</span></div>
{slow}
<section><header><h2>The first second</h2><p>Scrub the opening. The curve tracks the amount of loose sand that has crossed the inner rim. Flow peaks at {peak_clock:.2f} seconds.</p></header>
<div class="take"><div><button class="plate"><img id="still" alt="The falling layer"></button>
<input id="frame" type="range" min="0" value="22" step="1" max="{len(sequence)-1}" aria-label="Opening frame"></div>
<div class="readout"><div class="key">Loose sand swallowed</div><output id="readout" for="frame"></output>
<svg viewBox="0 0 {(len(sequence)-1)*10} 100" preserveAspectRatio="none" role="img" aria-label="Cumulative intake in cubic metres">
<polyline points="{chart}" fill="none" stroke="#efb685" stroke-width="1.55"/>
<path id="cursor" d="M0 0 V100" stroke="#ffecd5" stroke-width="1"/></svg>
<div class="bar"><span id="where"></span><div class="cues"><button id="prev" aria-label="Previous frame">←</button>
<button id="next" aria-label="Next frame">→</button></div></div>
<p>Peak flow &nbsp; {results['peak_intake_m3_s']:.1f} m³/s<br>Deepest cut in the loose layer &nbsp; {-results['cover_min_m']:.2f} m</p></div></div></section>
<section><header><h2>Contact prints</h2>
<p>Follow the stream along the inner lip, then across the basin. Open a print and select it again for a pixel-level view.</p></header>
<div class="{'twins' if len(plates)>1 else ''}">{plates_html}</div></section>
{same}
<footer>Loft · {len(report['checks'])} checks &nbsp; / &nbsp; {results['intake_m3']:.2f} m³ swallowed &nbsp; / &nbsp; 25.2 m/s along the arc
<p>The body follows a prescribed path. Gravity, friction and rim pressure move the loose sand.
The cloud combines moving grains with a reconstruction of finer airborne dust. The intake counter covers only the surface layer.</p></footer>
<dialog id="viewer"><div class="bar"><span id="caption"></span><button id="close">Close ×</button></div><img id="detail" alt=""></dialog>
<script>
const shot={json.dumps(settings)};
const byId=id=>document.getElementById(id);
const frame=byId('frame'),film=byId('film'),viewer=byId('viewer'),detail=byId('detail');
function show(i){{
  frame.value=i;
  const k=+frame.value;
  byId('still').src=shot.frames[k];
  byId('where').textContent='Frame '+String(k+1).padStart(2,'0')+' / '+shot.frames.length+'   ·   '+((k+.5)/shot.fps).toFixed(3)+' s';
  byId('readout').textContent=shot.values[k].toFixed(2)+' m³';
  byId('cursor').setAttribute('transform','translate('+10*k+' 0)');
}}
frame.oninput=()=>show(frame.value);
byId('prev').onclick=()=>show(+frame.value-1);
byId('next').onclick=()=>show(+frame.value+1);
for(const el of document.querySelectorAll('[data-time]'))el.onclick=()=>{{
  film.currentTime=+el.dataset.time;film.play().catch(()=>film.controls=true)
}};
for(const el of document.querySelectorAll('.plate'))el.onclick=()=>{{
  const source=el.querySelector('img');
  detail.src=source.src;detail.alt=source.alt;detail.className='';
  byId('caption').textContent=source.alt;
  viewer.showModal();viewer.scrollTo(0,0)
}};
detail.onclick=()=>detail.classList.toggle('large');
byId('close').onclick=()=>viewer.close();
viewer.onclick=e=>{{if(e.target===viewer)viewer.close()}};
show(frame.value);
</script></body></html>"""
    dest = root/"Drawdown-review.html" if portable else root.parent/(root.name+".html")
    dest.write_text(body)


publish(True)
publish(False)
