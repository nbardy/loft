"""Assemble the screening room with working local links and a self-contained copy."""
import argparse
import base64
import csv
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED


PAPERS=["Umber","Sienna","Salt","Cinder","Oasis","Camera","Silver","Azurite"]
LABELS=["Dune","Jaws","Flight","Contact","Grip","Plates","Wake","Return"]


def entry_plot(root, rows, hit):
    """Compare the actual head motion across the same two seconds of sand."""
    with (root/"spillway/meter07/fossil.csv").open() as f:
        previous=list(csv.DictReader(f))
    curves=[]
    for label,color,poses in [("Sienna","#c88d71",previous),("Oasis","#9ed9cc",rows)]:
        points=[]
        speeds=[]
        for a,b in zip(poses,poses[1:]):
            t=float(b["t"])-hit
            if 0<t<=2:
                speed=12*(float(b["station"])-float(a["station"]))
                speeds.append(speed)
                points.append(f"{60+340*t:.2f},{190-speed*5.5:.2f}")
        curves.append(f'<polyline points="{" ".join(points)}" stroke="{color}" fill="none" stroke-width="3"/>'
                      f'<text x="{60+len(curves)*300}" y="265" fill="{color}">{label} minimum  {min(speeds):+.1f} m/s</text>')
    return f"""<figure><figcaption>Head speed through the first two seconds of contact</figcaption>
<svg viewBox="0 0 790 286" width="100%" role="img" aria-label="The earlier take briefly reverses. In Oasis the head keeps moving forward." fill="#cbb79e" font-family="monospace" font-size="16">
<path d="M60 80H740 M60 135H740 M60 25V218 M400 25V218 M740 25V218" stroke="#51423b" fill="none"/>
<path d="M60 190H740" stroke="#b5967c"/><text x="24" y="85">20</text><text x="24" y="140">10</text><text x="34" y="195">0</text>
<text x="60" y="233">Touch</text><text x="386" y="233">1 s</text><text x="712" y="233">2 s</text>
{"".join(curves)}</svg></figure>"""


def print_room(root,undertow=False):
    folder="undertow" if undertow else "flight"
    results=root/folder
    master=results/("Undertow.mp4" if undertow else "The-Crossing.mp4")
    plan=json.loads((results/"crossing.json").read_text())
    title=plan["title"].split(" · ")[-1]
    frames=sum(q["frames"] for q in plan["shots"])
    grade="Oasis" if undertow else "Sienna"
    shots=json.loads((results/"cuts.json").read_text())
    verify=json.loads((results/"verification.json").read_text())
    assert len(shots)==len(LABELS) and sum(q["count"] for q in shots)==frames
    assert verify["streams"][0]["nb_frames"]==str(frames) and verify["streams"][0]["codec_name"]=="av1"
    assert json.loads((results/"crossing-check.json").read_text())["pass"]
    ledger=results/"meter" if undertow else root/"spillway/meter07"
    with (ledger/"fossil.csv").open() as table:
        rows=list(csv.DictReader(table))
        samples=[[round(float(q[key]),5) for key in ("omega","mps","cut")] for q in rows]
    if undertow:
        # Include pre-spin and carry. The motor-only ledger reads zero
        # during the fastest part of entry. Use centred pose differences.
        for i,q in enumerate(rows):
            lo,hi=max(0,i-1),min(len(rows)-1,i+1)
            def velocity(key):
                return (float(rows[hi][key])-float(rows[lo][key]))*12/(hi-lo)
            samples[i]=[round(velocity("roll"),5),round(velocity("station"),5),
                        round(float(q["seat"])+float(q["cut"]),5)]
    assert len(samples)==313
    bundle=results/"Salt-Maw-LUTs.zip"
    strength="100%" if undertow else "97.3%"
    with ZipFile(bundle,"w",compression=ZIP_DEFLATED) as z:
        for name in PAPERS:
            cube=root/"grades"/(name+".cube")
            cube_lines=cube.read_text().strip().splitlines()
            assert "LUT_3D_SIZE 33" in cube_lines and len(cube_lines)==4+33**3
            z.write(cube,cube.name)
        z.writestr("Readme.txt",f"Salt Maw / {title}\n\nThese 33-point RGB .cube files expect developed display RGB in [0,1]. Apply after tone mapping to the full scene, before grain and diffusion. Camera is the identity. The film uses {grade} at {strength}. The colour wall compares all eight at full strength.\n")
    template=Path(__file__).with_name("flight.html").read_text()
    for portable,out in [(False,folder+".html"), (True,"Fossil-"+folder.title()+".html")]:
        def link(path,media):
            if not path.is_file():
                raise FileNotFoundError(path)
            if not portable:
                return path.relative_to(root).as_posix()
            return "data:"+media+";base64,"+base64.b64encode(path.read_bytes()).decode()
        def photo(path):
            return link(path,"image/webp")
        items=[]
        for q,label in zip(shots,LABELS,strict=True):
            pic=photo(results/(q["name"]+".webp"))
            items.append(f'<button type="button"><img src="{pic}" alt=""><span>{label}</span><span class="time">{q["at"]:05.2f} s</span></button>')
        papers=[]
        for k,name in enumerate(PAPERS):
            src=link(root/"grades"/(name+".cube"),"application/octet-stream")
            papers.append(f'<figure><div class="paper" style="--row:{100*k/7:.8f}%" role="img" aria-label="{name} print"></div><figcaption>{name}<a download="{name}.cube" href="{src}">.cube ↓</a></figcaption></figure>')
        stages=["Dune","Jaw","Arc","Strike","Screw","Wake"]
        choose="".join(f'<button type="button" aria-pressed="{str(i==4).lower()}">{name}</button>' for i,name in enumerate(stages))
        wide=link(results/"wide.mp4","video/mp4")
        comparison=f'<details><summary>Uncut wide take &nbsp; / &nbsp; {5 if undertow else 24} seconds</summary><video controls preload="none" playsinline poster="{photo(results/"wide-poster.webp")}" src="{wide}" aria-label="Uncut wide-angle motion study"></video><p>A silent timing study from one moving camera, playing at scene speed.</p></details>'
        if not undertow:
            torque=photo(root/"resistance/torque.webp")
            tests=f'<details><summary>Same instant, six drives</summary><p>Read across from impact to burial. From top to bottom the rows show the chosen spiral, a rigid body, a locked motor, reverse, circular rings and a smooth back.</p><a href="{torque}" download="control-sheet.webp"><img loading="lazy" src="{torque}" alt="Six matched motion tests in the sand"></a></details>'
        trail="""<section id="archive"><div class="kicker">03 &nbsp; / &nbsp; From the studio</div>
<div class="ends"><h2>Before the cut</h2><p>The selected portrait was L5. The light stayed low. The question was how to get those carved plates to bite, lift a load of sand and come back into the light.</p></div>
<div class="pair"><a href="screw.html#profile-L5"><img loading="lazy" src="fossil/sunward-poster.webp" alt="Fossil in the original Sunward light"></a>
<div><a href="flight-studies.html#prints-B5"><img loading="lazy" src="flight/firstlight.webp" alt="Four frames from the new crossing"></a>
<p>Compare the 612 camera, light and motion studies. Select any frame to see its settings or save it as a Loft render.</p>
<div class="actions"><a class="primary" href="flight-studies.html">All 612 views ↗</a><a href="screw.html#profile-L5">Original L5 ↗</a><a href="gallery.html">Early work ↗</a><a href="trail.html">Full history ↗</a><a href="NORTH_STAR.md">Art direction ↗</a></div></div></div></section>"""
        if undertow:
            readings=json.loads((ledger/"checks.json").read_text())["rows"][0]
            tests=entry_plot(root, rows, readings["hit_s"])
            if not portable:
                tests+='<a href="flight.html">Compare the earlier Sienna landing ↗</a>'
            motion=dict(HEADING="Through the dune",RPM="Body rotation",DISTANCE="Since contact",
                INTRO="Watch the nose as it crosses the sand line. The first metre disappears in a fraction of a second. The spiral keeps turning as the dune closes behind it.",
                DESCRIPTION=f"Momentum carries Fossil {readings['carry_1s_m']:.2f} metres in the first second. The ribs add traction as they enter. The readings track the head along its curved path, including both contributions.",
                TIMING="The edit slows the open jaw. From the dive through the last trace of dust, the shots follow one continuous stretch of scene time.")
        else:
            motion=dict(HEADING="When the screw catches",RPM="Drive speed",DISTANCE="Distance drilled",
                INTRO="The jaw lands first. A second passes before the ridges find enough purchase to pull the body through. Play or scrub the film to follow the drive.",
                DESCRIPTION="Three left-handed ridges wrap around the body. With perfect grip, one turn would carry it 14.4 metres. At 24 rpm, the sand slips and the worm advances about 3.6 metres per second at scene second ten.",
                TIMING="The edit holds the open mouth in slow motion and skips ahead twice during the burrow.")
        vals=dict(**motion,TITLE=title,FILENAME=master.name,GRADE=grade,SECONDS=f"{frames/plan['fps']:.2f}",RES=plan["size"].replace("x"," × "),
                  SOURCE='' if portable else f'<a href="{folder}/frames/">Lossless frames ↗</a>', NAV='' if portable else '<a href="#archive">History</a>',
                  TRAIL='' if portable else trail, VIDEO=link(master,"video/mp4"),CLIP="#" if portable else master.relative_to(root).as_posix(),
                  POSTER=photo(results/("crown.webp" if undertow else "sunward.webp")),PLAN=link(results/"crossing.json","application/json"),
                  SHOTS="".join(items),DATA=link(ledger/"fossil.csv","text/csv"),CASES=link(ledger/"matrix.csv","text/csv"),
                  TORQUE=tests,WIDE=comparison,CHOOSE=choose,WALL=photo(root/"equinox/prints.webp"),PAPERS="".join(papers),
                  LUTS=link(bundle,"application/zip"),CUTS=json.dumps(shots),SAMPLES=json.dumps(samples))
        page=template
        for name,value in vals.items():
            page=page.replace("%%"+name+"%%",value)
        assert "%%" not in page
        (root/out).write_text(page)
        print(out,len(page))


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("--undertow",action="store_true")
    args=parser.parse_args()
    print_room(args.root,args.undertow)
