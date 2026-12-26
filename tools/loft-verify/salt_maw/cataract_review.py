"""Publish Salt Maw review plates. Run from the repo root with the cut's output folder."""
from base64 import b64encode
from html import escape
import json
from math import degrees, sqrt
from pathlib import Path
import shutil
import subprocess
import sys


def arc():
    # A reproducible example independent of camera, map and renderer.
    # Start 8.5 cm above contact, take the positive root of y(t) = -0.28 x(t).
    vx, vy, slope, g, radius = 9.2, 9.9, .28, 9.81, .32
    approach = vy+slope*vx
    t_hit = (approach+sqrt(approach**2+2*g*.085))/g
    omega = 2.5*.09*vx/radius
    scale = 36
    def xy(t):
        return 60+scale*vx*t, 243-scale*(vy*t-.5*g*t*t)
    dx, dy = xy(t_hit)
    path = ' '.join('%.2f,%.2f' % xy(t_hit*k/80) for k in range(81))
    graphic = f"""<svg class="plot" role="img" aria-label="Example ballistic clod on a slope under gravity" viewBox="0 0 1050 560">
    <path d="M0 241L1050 535V560H0Z" fill="#382620"/>
    <path d="M0 241L1050 535" stroke="#a37454" fill="none" stroke-width="2"/>
    <polyline points="{path}" stroke="#efac6c" stroke-width="1.8" stroke-dasharray="4 5" fill="none"/>
    <g fill="#edd3b2" font-size="20" font-family="monospace">
    <text x="60" y="312">0.00 s</text><text x="395" y="28" text-anchor="middle">+{vy**2/(2*g):.2f} m</text>
    <text x="{dx-12:.0f}" y="{dy-82:.0f}">{t_hit:.2f} s</text>
    <text x="471" y="257" text-anchor="middle">{vx*t_hit:.2f} m</text>
    </g><path d="M60 225 V211 H{dx:.0f} V225" stroke="#8a6750" fill="none"/>"""
    for k in range(13):
        t=k*t_hit/12
        x,y=xy(t)
        graphic+=f'<g transform="translate({x:.2f},{y:.2f}) rotate({degrees(omega*t):.2f})"><path fill="#e8ab71" d="M-11 -5 L-3 -12 L9 -8 L13 4 L5 11 L-9 8Z"/><path fill="#a45a35" d="M-11 -5L2 -2L5 11L-9 8Z"/></g>'
    return graphic+'</svg>'


CSS = """
*{box-sizing:border-box}html{background:#120f10;color:#f6e5ce;color-scheme:dark}
body{max-width:2000px;margin:auto;padding:0 3.8vw 4vw;font:clamp(16px,1.18vw,22px)/1.5 system-ui,sans-serif}
nav,footer,figcaption,.row{display:flex;align-items:baseline;justify-content:space-between;gap:.9em 2em;flex-wrap:wrap}
nav,footer,small,.tag,summary,.label{font:normal .76em/1.55 ui-monospace,monospace;letter-spacing:.09em;text-transform:uppercase;color:#efa971}
nav,footer{padding:2em 0;border-bottom:1px solid #534037}a{color:inherit;text-underline-offset:5px}
a:hover{color:#fff7e6}h1,h2,h3{margin:0;font:normal clamp(48px,6.8vw,124px)/1 Georgia,serif;letter-spacing:-.055em}
h1{font-size:clamp(78px,12.4vw,220px)}h3{font-size:clamp(32px,3.2vw,70px)}
header{margin:3vw 0 2vw}p{max-width:49ch;margin:.5em 0 1em;color:#cdbba8}
img,video,svg{display:block;width:100%;height:auto}figure{margin:0 0 3em}figcaption{margin:1.3em 0}
small{display:block;margin-bottom:.8em}section{margin:4em 0 2em}
.duo,.notes{display:grid;grid-template-columns:1fr 1fr;gap:1vw}.notes{align-items:center;gap:5vw}
.duo img{margin:.5em 0 1.5em}.plot{background:#1f1918;border:1px solid #543c2d}
summary{cursor:pointer;padding:1em 0;border-top:1px solid #534037}
pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:.82em;color:#dac8af}
footer{border-top:1px solid #534037;border-bottom:0;margin-top:3em}
@media(max-width:850px){.duo,.notes{grid-template-columns:1fr}figure{margin-bottom:2em}header{margin:2em 0}body{padding:0 4vw}section{margin:2em 0}}
"""


def publish(folder):
    source=Path("scenes/salt_maw/cataract.json")
    plan=json.loads(source.read_text())
    folder.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(source,folder/"settings.json")
    def webp(p):
        dest=folder/(p.parent.name+'-'+p.stem+'.webp')
        if not dest.exists() or dest.stat().st_mtime<p.stat().st_mtime:
            subprocess.run(["cwebp","-quiet","-q","95",str(p),"-o",str(dest)],check=True)
        return dest
    def link(p):
        return escape(str(p.relative_to(folder.parent)),quote=True)
    def embedded(p,typ):
        return 'data:'+typ+';base64,'+b64encode(p.read_bytes()).decode()
    angles=[
      ('Cataract','Break the crust','A dark jaw cuts through the first spill. Keep the high curl white gold. Let the heavier pieces fall clear of the sunlit dust so we can follow them back to the bank.'),
      ('Throat','Inside the valves','Let the thin lips catch the sun. The longest hooks lean back along the palate, leaving a deep dark channel between them. The fine striations follow the folds.'),
      ('Dive','Across the gap','The body carries its speed into the far slope. The second bank breaks while the first cloud is still aloft. Look for a clear strip of sky beneath the arch.')]
    test=folder/'clods.json'
    report=folder/'verification.json'
    hero=folder/'hero/face53-0000.png'
    film=folder/'Cataract.mp4'
    for portable in (False, True):
        media=''
        if not portable:
            if film.exists():
                media+=f'<small>Loft film · 14.5 s · 24 fps</small><video controls preload="metadata" src="{link(film)}"></video>'
            if hero.exists():
                media+=f'<small>Loft · 3200 × 1600 · six exposures</small><a href="{link(webp(hero))}"><img alt="Rendered portrait" src="{link(webp(hero))}"></a>'
            for shot,frames in zip(plan["shots"], [[53],[0,40,64,91,165,224]],strict=True):
                name=shot['name']
                for i in frames:
                    before=folder/f'control/{name}{i}-0000.png'
                    after=folder/f'frames/{name}-{i:04}.png'
                    if before.exists() and after.exists():
                        t=shot['start']+(i+.5)/plan['fps']
                        media+=f'<div class="label">Loft &nbsp; / &nbsp; {name} · {t:.3f} s</div><div class="duo">'
                        for p,label in [(before,'Seven controls off'),(after,'Cataract')]:
                            href=link(webp(p))
                            media+=f'<div><small>{label}</small><a href="{href}"><img loading="lazy" alt="{name} {label}" src="{href}"></a></div>'
                        media+='</div>'
        title='Art direction' if portable else 'Shot review'
        text=f"""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Cataract · Salt Maw</title><style>{CSS}</style><body>
        <nav><span>Salt Maw &nbsp; / &nbsp; {title}</span><span>Oasis &nbsp; · &nbsp; 2.00 ∶ 1</span></nav>
        <header class="row"><h1>Cataract</h1><p>A 192 metre body, two breaking dunes and a wake that hangs in the air long after the head has gone under.</p></header>"""
        if media:
            text+='<section>'+media+'</section>'
        elif not portable:
            text+='<p class="tag">Loft captures pending</p>'
        for i,(name,heading,note) in enumerate(angles,1):
            p=folder/(name+'-concept.webp')
            if p.exists():
                src=embedded(p,'image/webp') if portable else link(p)
                pic=f'<img src="{src}" alt="{heading} — AI art direction study">'
                if not portable:
                    pic=f'<a href="{src}">{pic}</a>'
                text+=f'<figure><small>0{i} / 03 &nbsp; · &nbsp; AI concept art &nbsp; · &nbsp; visual target</small>{pic}<figcaption><h2>{heading}</h2><p>{note}</p></figcaption></figure>'
        text+=f"""<section class="notes">{arc()}<div><small>Mechanics &nbsp; / &nbsp; analytical example</small>
        <h3>What falls first</h3><p>A clod launched at 9.2 m/s across and 9.9 m/s up clears a 28% downhill grade. Each mark advances the same amount of time. Gravity bends the flight and the off-centre impulse sets the spin.</p>
        <p>Here the clod radius is 32 cm and it clears the surface by 8.5 cm at release. The scene tests each trajectory against the local bank and distributes the crushed sand on contact. Clods pass through each other.</p></div></section>"""
        if test.exists():
            data=json.loads(test.read_text())
            ledger=data['ledger']
            text+=f"""<section class="row"><div><small>CPU reference &nbsp; / &nbsp; synthetic release</small>
            <h3>{ledger['lost_units']} units lost</h3></div><p>{data['boundaries']:,} boundary probes · {ledger['clods']} clods · {ledger['crush_sites']:,} deposit sites. The contact solver also ran against {data["contact"]["planar_cases"]:,} exact solutions on slopes. The largest delay was {data["contact"]["max_late_us"]:.1f} μs. All figures are independent of the GPU.</p></section>"""
        for p,heading in [(test,'CPU measurements'),(report,'Loft graph checks'),(folder/'settings.json','Loft scene settings')]:
            if p.exists():
                target=embedded(p,'application/json') if portable else link(p)
                text+=f'<details><summary>{heading}</summary><a href="{target}" download="{p.name}">Download JSON</a><pre>{escape(p.read_text())}</pre></details>'
        text+='<footer><span>Salt Maw &nbsp; / &nbsp; Cataract</span>'
        if not portable:
            if (folder.parent/'undercurrent.html').exists():
                text+='<a href="undercurrent.html">Earlier study · Undercurrent</a>'
            text+='<a download href="Salt-Maw-Cataract.html">Portable concept sheet ↓</a>'
        text+='</footer></body></html>'
        dest=folder.parent/('Salt-Maw-Cataract.html' if portable else 'cataract.html')
        dest.write_text(text)


if __name__=='__main__':
    publish(Path(sys.argv[1]).resolve())
