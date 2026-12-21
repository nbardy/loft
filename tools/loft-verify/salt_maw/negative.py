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
            assert len(raw)==96 and struct.unpack_from("<f",raw,88)[0]==j
            assert struct.unpack_from("<f",raw,76)[0]==0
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


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("plan",type=Path)
    cli.add_argument("folder",type=Path)
    cli.add_argument("names",nargs="*")
    cli.add_argument("--check",action="store_true",help="Examine five frames from each shot")
    cli.add_argument("--luts",action="store_true")
    cli.add_argument("--first",type=int,default=0)
    cli.add_argument("--count",type=int)
    args = cli.parse_args()
    plan = json.loads(args.plan.read_text())
    folder = args.folder.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    receipt = folder/"plan.json"
    if receipt.exists() and json.loads(receipt.read_text())!=plan:
        raise ValueError("New cut needs a separate output folder")
    receipt.write_text(json.dumps(plan,indent=2)+"\n")
    size = plan["size"]
    shots = {q["name"]:q for q in plan["shots"]}
    with warm(folder, SCENE, size) as port:
        if args.luts:
            export_luts(port, folder,plan["live"])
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
