"""Assemble the screening room with working local links and a self-contained copy."""
import argparse
import base64
import csv
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED


PAPERS=["Umber","Sienna","Salt","Cinder","Oasis","Camera","Silver","Azurite"]
LABELS=["Dune","Jaws","Flight","Contact","Grip","Plates","Wake","Return"]


def print_room(root):
    results=root/"flight"
    master=results/"The-Crossing.mp4"
    shots=json.loads((results/"cuts.json").read_text())
    verify=json.loads((results/"verification.json").read_text())
    assert len(shots)==len(LABELS) and sum(q["count"] for q in shots)==462
    assert verify["streams"][0]["nb_frames"]=="462" and verify["streams"][0]["codec_name"]=="av1"
    assert json.loads((results/"crossing-check.json").read_text())["pass"]
    ledger=root/"spillway/meter07"
    with (ledger/"fossil.csv").open() as table:
        samples=[[round(float(q[key]),5) for key in ("omega","mps","cut")] for q in csv.DictReader(table)]
    assert len(samples)==313
    bundle=results/"Salt-Maw-LUTs.zip"
    with ZipFile(bundle,"w",compression=ZIP_DEFLATED) as z:
        for name in PAPERS:
            cube=root/"grades"/(name+".cube")
            rows=cube.read_text().strip().splitlines()
            assert "LUT_3D_SIZE 33" in rows and len(rows)==4+33**3
            z.write(cube,cube.name)
        z.writestr("Readme.txt","Salt Maw / The Crossing\n\nThese 33-point RGB .cube files expect developed display RGB in [0,1]. Apply after tone mapping to the full scene, before grain and diffusion. Camera is the identity. The film uses Sienna at 97.3%. The colour wall compares all eight at full strength.\n")
    template=Path(__file__).with_name("flight.html").read_text()
    for portable,out in [(False,"flight.html"), (True,"Fossil-Flight.html")]:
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
        comparison=f'<details><summary>Uncut wide take &nbsp; / &nbsp; 24 seconds</summary><video controls preload="none" playsinline poster="{photo(results/"wide-poster.webp")}" src="{wide}" aria-label="Uncut wide-angle motion study"></video><p>A silent timing study from one moving camera, playing at scene speed.</p></details>'
        torque=photo(root/"resistance/torque.webp")
        tests=f'<details><summary>Same instant, six drives</summary><p>Read across from impact to burial. From top to bottom the rows show the chosen spiral, a rigid body, a locked motor, reverse, circular rings and a smooth back.</p><a href="{torque}" download="control-sheet.webp"><img loading="lazy" src="{torque}" alt="Six matched motion tests in the sand"></a></details>'
        trail="""<section id="archive"><div class="kicker">03 &nbsp; / &nbsp; From the studio</div>
<div class="ends"><h2>Before the cut</h2><p>The selected portrait was L5. The light stayed low. The question was how to get those carved plates to bite, lift a load of sand and come back into the light.</p></div>
<div class="pair"><a href="screw.html#profile-L5"><img loading="lazy" src="fossil/sunward-poster.webp" alt="Fossil in the original Sunward light"></a>
<div><a href="flight-studies.html#prints-B5"><img loading="lazy" src="flight/firstlight.webp" alt="Four frames from the new crossing"></a>
<p>Compare the 612 camera, light and motion studies. Select any frame to see its settings or save it as a Loft render.</p>
<div class="actions"><a class="primary" href="flight-studies.html">All 612 views ↗</a><a href="screw.html#profile-L5">Original L5 ↗</a><a href="gallery.html">Early work ↗</a><a href="trail.html">Full history ↗</a><a href="NORTH_STAR.md">Art direction ↗</a></div></div></div></section>"""
        vals=dict(SOURCE='' if portable else '<a href="flight/frames/">Lossless frames ↗</a>', NAV='' if portable else '<a href="#archive">History</a>',
                  TRAIL='' if portable else trail, VIDEO=link(master,"video/mp4"),CLIP="#" if portable else master.relative_to(root).as_posix(),
                  POSTER=photo(results/"sunward.webp"),PLAN=link(results/"crossing.json","application/json"),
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
    print_room(parser.parse_args().root)
