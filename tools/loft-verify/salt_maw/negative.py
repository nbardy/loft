"""Expose a cut through one warm Loft graph. Render passes own the image, lens and motion."""
import argparse
from contextlib import closing
import http.client
import json
from pathlib import Path
import struct

from sweep import SCENE, post, warm


def buffer(port, table, **params):
    with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=280)) as c:
        c.request("POST", "/dump", json.dumps(dict(table=table, format="raw", **params)),
                  {"Content-Type": "application/json"})
        r = c.getresponse()
        data = r.read()
        if r.status != 200 or data.startswith(b'{"error"'):
            raise RuntimeError((table, data[:300]))
        return data


def export_luts(port, folder, p):
    for k, name in enumerate(("Sienna", "Salt", "Cinder", "Oasis"), 14):
        words = buffer(port, "Grade", t=3, live=p | {"stock":k}, skip_render=True)
        assert len(words)==4*33**3
        with (folder/(name+".cube")).open("w") as f:
            f.write(f'TITLE "Salt Maw / {name}"\nLUT_3D_SIZE 33\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n')
            for (q,) in struct.iter_unpack("<I", words):
                assert q < 1<<30
                f.write(" ".join(f"{((q>>j)&1023)/1023:.8f}" for j in (0,10,20))+"\n")


def export_skin(folder, live):
    """Unlit Continuum transfer maps, in metres on the 192 m mantle."""
    if live["action"] != 7 or live.get("cuticle_detail", 0) <= 0:
        raise ValueError("The packed chart is for a Saltwind crossing with cuticle detail")
    settings = dict(seed=live["seed"], cuticle_detail=live["cuticle_detail"],
                    fiber_breaks=live.get("fiber_breaks", 0), papillae=live.get("papillae", .91),
                    veins=live.get("veins", .786), creases=live.get("creases", .863),
                    saliva=live.get("saliva", .94))
    size = "2048x4096"
    with warm(folder, "scenes/salt_maw/studio.loft", size) as port:
        for ch, name in enumerate(("Colour", "Normal", "Surface"), 10):
            file = f"{name}.png"
            answer = post(port, "/render", dict(size=size, out=file, live=settings | dict(channel=ch)))
            if answer["status"] != "ok" or answer["metrics"]["warnings"] or not (folder / file).exists():
                raise RuntimeError((name, answer))
            print("Baked", file, flush=True)


def expose(port, folder, live, shot, i, size, count, view):
    name = f"{shot['name']}-{i:04}"
    target = folder/(name+".png")
    if target.exists() and target.read_bytes()[-8:]==bytes.fromhex("49454e44ae426082"):
        return
    step = (shot["end"]-shot["start"])/shot["frames"]
    centre = shot["start"]+(i+.5)*step
    duration = step*shot["shutter_deg"]/360
    live = live | shot["lens"] | dict(samples=count,subpixel=int(count>1),shutter=duration/count)
    for j in range(1,count+1):
        t = centre+((j-.5)/count-.5)*duration
        p = dict(t=t, live=live | {"subframe":j})
        if j<count:
            raw = buffer(port,"ViewFrame",omit_pass="print_frame",**p)
            # A failed subframe must never be accumulated into the next
            # exposure, even when Python assertions have been disabled.
            if len(raw)!=96:
                raise RuntimeError(f"{name} {j}/{count} at {t:g} s, incomplete camera ({len(raw)} bytes)")
            view_frame=struct.unpack("<24f",raw)
            if view_frame[22]!=j or view_frame[19]!=0:
                raise RuntimeError(f"{name} {j}/{count} at {t:g} s, camera readback {view_frame}")
        else:
            r = post(port,"/render",dict(size=size,out=target.name,**p))
            if r["status"]!="ok" or r["metrics"]["warnings"] or not target.exists():
                raise RuntimeError((name,r))
            m = r["metrics"]
            with (folder/"log.jsonl").open("a") as f:
                f.write(json.dumps(dict(name=name,t=centre,samples=count,ms=r.get("elapsed_ms"),
                                        views=m.get("views")))+"\n")
            if i%8==0 or view:
                print(name,round(centre,4),count,flush=True)


def export_pose(port, folder, plan, frame):
    """The shutter centre, including the bank's signed clearance and final world camera."""
    i = frame
    for shot in plan["shots"]:
        if i < shot["frames"]:
            t = shot["start"]+(i+.5)*(shot["end"]-shot["start"])/shot["frames"]
            live = plan["live"] | shot["lens"] | dict(samples=1, subpixel=0, subframe=1)
            for name in ("Shell", "BedCut", "ViewFrame"):
                data = buffer(port, name, live=live, t=t)
                (folder / f"{name}-{frame}.bin").write_bytes(data)
            return
        i -= shot["frames"]
    raise ValueError(f"Frame {frame} beyond end of film")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("plan",type=Path)
    cli.add_argument("folder",type=Path)
    cli.add_argument("names",nargs="*")
    cli.add_argument("--check",action="store_true",help="Examine five frames from each shot")
    cli.add_argument("--luts",action="store_true")
    cli.add_argument("--first",type=int,default=0)
    cli.add_argument("--count",type=int)
    cli.add_argument("--pose", type=int, nargs="+",
                     help="Export meshes, bank clearance and cameras at these zero-based film frames")
    cli.add_argument("--skin", action="store_true", help="Bake packed Continuum maps for the posed mantle")
    args = cli.parse_args()
    if args.skin and not args.pose:
        cli.error("--skin needs --pose")
    if args.pose and (args.names or args.check or args.first or args.count or min(args.pose)<0):
        cli.error("Use --pose with absolute frame numbers and no shot selection")
    plan = json.loads(args.plan.read_text())
    folder = args.folder.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    receipt = folder/"plan.json"
    if receipt.exists() and json.loads(receipt.read_text())!=plan:
        raise ValueError("New cut needs a separate output folder")
    receipt.write_text(json.dumps(plan,indent=2)+"\n")
    if args.skin:
        export_skin(folder, plan["live"])
    size = plan["size"]
    shots = {q["name"]:q for q in plan["shots"]}
    with warm(folder, SCENE, size) as port:
        if args.luts:
            export_luts(port, folder,plan["live"])
        if args.pose:
            for frame in args.pose:
                export_pose(port, folder, plan, frame)
            return
        for name in args.names or shots:
            q = shots[name]
            n = q["frames"]
            if not q["lens"].keys() <= plan["live"].keys():
                raise ValueError("Pin all lens defaults")
            indices = [round((n-1)*u/4) for u in range(5)] if args.check else range(
                args.first,min(n,args.first+args.count) if args.count else n)
            for i in indices:
                expose(port,folder,plan["live"],q,i,size,q["samples"],args.check)


if __name__=="__main__":
    main()
