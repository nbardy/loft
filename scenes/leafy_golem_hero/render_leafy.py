#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "orjson==3.11.4", "Pillow==12.0.0"]
# ///
"""Transcode the bespoke sculpt and render the authored Loft schedule on Metal."""

import argparse
import hashlib
import math
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import numpy as np
import orjson
from PIL import Image, ImageCms

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
BRAIN = Path.home() / ".gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d"
BIN = ROOT.parent / "loft-v102-integrate/target/lab"
VIEWS = {
    "hero": (25, 6, (-.01, -.18, 1.79), 6.96),
    "closeup": (15, 3, (.54, -1.88, 2.50), 3.29),
}
PACKS = ("rock_pitted_mossy", "rough_linen", "leaves_forest_ground")
TABLE_WIDTHS = {"Vertices": 7, "Triangles": 3, "PbrPackHeaderTable": 12, "PbrPackTexels": 4, "StormLut": 1}
PACK_BYTES = 89685 * 16


def finite(a, path):
    if not np.isfinite(a).all():
        raise ValueError(f"Non-finite values in {path}")
    return a


def read_mesh(path):
    with path.open("rb") as stream:
        nv, nf = map(int, np.fromfile(stream, "<i4", 2))
        vertices = finite(np.fromfile(stream, "<f4", nv * 9).reshape(nv, 9), path)
        triangles = np.fromfile(stream, "<i4", nf * 4).reshape(nf, 4)
        if stream.read(1):
            raise ValueError(f"Unexpected data after triangle table in {path}")
    if nv <= 0 or nf <= 0 or np.any(triangles[:, :3] < 0) or triangles[:, :3].max() >= nv:
        raise ValueError(f"Invalid geometry indices in {path}")
    if not np.array_equal(np.unique(triangles[:, 3]), np.arange(19)):
        raise ValueError(f"Unexpected material assignments in {path}")
    charts_path = Path(f"{path}.surface")
    chart = finite(np.fromfile(charts_path, "<f4").reshape(nv, 7), charts_path)
    return vertices, triangles, chart


def append_pads(vertices, faces, chart):
    rng = np.random.default_rng(37161)
    # Root the dais clusters on its top courses, around the hand and sickle.
    # The lower colonies sit on the waterline of the imported bog mesh.
    colonies = [
        (-1.78,-1.64,.035,4,.16), (-.93,-2.00,.041,6,.19),
        (-.16,-2.46,.040,4,.13), (1.02,-2.11,.041,4,.15),
        (2.29,-.95,.027,6,.17), (2.27,.52,.030,5,.15),
        (1.38,1.72,.025,3,.15), (-2.21,.33,.025,4,.16),
        (-3.01,-.92,-.714,9,.17), (1.35,-3.1,-.713,6,.18),
        (3.33,-.29,-.714,7,.18), (-2.79,2.37,-.714,6,.16),
    ]
    v, f, c = [vertices], [faces], [chart]
    pad_form = []
    n = len(vertices)
    count = 0
    for cx, cy, cz, quantity, scale in colonies:
        for j in range(quantity):
            angle = j*2.39996323
            offset = scale*.85*math.sqrt(j)
            center = np.array([cx+offset*np.cos(angle),cy+offset*np.sin(angle),cz+rng.uniform(0,.014)])
            radius = scale*rng.uniform(.45,1.)
            angle = rng.uniform(-np.pi,np.pi)
            theta = np.linspace(.19,2*np.pi-.19,23)
            waviness = 1.+.052*np.sin(5*theta+angle)+.027*np.sin(9*theta)
            rim = np.column_stack((np.cos(theta+angle),.84*np.sin(theta+angle),
                                   .06+.065*np.sin(3*theta+angle)))*waviness[:,None]
            origin = np.array([-.12*np.cos(angle),-.12*np.sin(angle),.07])
            positions = np.concatenate(([center],center+radius*(origin+rim*.51),center+radius*rim))
            path = np.arange(len(theta)-1)
            inner = path+1
            outer = inner+len(theta)
            idx = np.concatenate((np.column_stack((path*0,inner,inner+1)),
                                  np.column_stack((inner,outer,outer+1)),
                                  np.column_stack((inner,outer+1,inner+1))))
            sides = positions[idx]
            face_normals = np.cross(sides[:,1]-sides[:,0],sides[:,2]-sides[:,0])
            normal = np.zeros_like(positions)
            for corner in idx.T:
                np.add.at(normal,corner,face_normals)
            normal /= np.linalg.norm(normal,axis=1,keepdims=True)
            tint = np.array([.153,.198,.053])*rng.uniform(.55,1.43)
            pigment = np.broadcast_to(tint,positions.shape).copy()
            pigment[1+len(theta):] *= rng.uniform(.78,1.18,(len(theta),1))
            v.append(np.column_stack((positions,normal,pigment)))
            f.append(np.column_stack((idx+n,np.full(len(idx),19))))
            sheet = np.zeros((len(positions),7),"<f4")
            cs, sn = np.cos(angle), np.sin(angle)
            sheet[:,3:5] = (positions-center)[:,:2] @ [[cs,-sn],[sn,cs]]
            sheet[:,4] /= .84
            sheet[:,5] = rng.uniform(.37,.90)
            sheet[1:1+len(theta),6] = np.minimum(1.,np.linalg.norm(sheet[1:1+len(theta),3:5],axis=1)/radius)
            sheet[1+len(theta):,6] = 1.
            c.append(sheet)
            pad_form.extend([1./radius]*len(sheet))
            n += len(positions)
            count += 1
    return (np.vstack(v).astype("<f4"),np.vstack(f).astype("<i4"),
            np.vstack(c).astype("<f4"),np.asarray(pad_form,dtype="<f4"),count)


def foliage_charts(faces, chart):
    # The export keeps each independent blade/tube in a contiguous vertex range.
    # A prefix max/suffix min finds boundaries even where cap triangles repeat.
    leaves = faces[np.isin(faces[:,3],(4,5)),:3]
    lo, hi = leaves.min(1), leaves.max(1)
    starts = np.r_[0, np.flatnonzero(np.maximum.accumulate(hi)[:-1] <
                                     np.minimum.accumulate(lo[::-1])[::-1][1:])+1]
    first = np.minimum.reduceat(lo,starts)
    stop = np.maximum.reduceat(hi,starts)+1
    i = np.arange(len(chart))
    group = np.minimum(np.searchsorted(stop,i,side="right"),len(stop)-1)
    inside = (i >= first[group]) & (i < stop[group])
    span = np.zeros(len(stop),np.float32)
    widths = span.copy()
    np.maximum.at(span,group[inside],chart[inside,4])
    np.maximum.at(widths,group[inside],abs(chart[inside,3]))
    reciprocal = 1./np.maximum(.01,span[group[inside]])
    tiny = (widths < .024) | ((span < .17) & (widths < .034))
    form = np.zeros(len(chart),np.float32)
    form[inside] = np.where(tiny[group[inside]],-reciprocal,reciprocal)
    chart[inside,4] = np.clip(chart[inside,4]*reciprocal,0,1)
    chart[inside,6] = np.copysign(np.minimum(1.,abs(chart[inside,6])),chart[inside,3])
    return form,len(starts),int(np.count_nonzero(tiny))


def oct_encode(n):
    n = n/np.maximum(1.e-12,np.abs(n).sum(1,keepdims=True))
    uv = np.where(n[:,2:3] >= 0,n[:,:2],(1-abs(n[:,1::-1]))*np.where(n[:,:2] >= 0,1,-1))
    bits = np.rint(uv*32767).astype("<i2").view("<u2").astype("<u4")
    return bits[:,0] | (bits[:,1] << 16)


def storm_lut():
    # Same 65-cube log input and Storm-Amber print curve as the approved look.
    stops = np.expm1(np.linspace(0,np.log(385.),65))/12
    v = np.stack(np.meshgrid(stops,stops,stops,indexing="ij"),axis=-1)
    y = v @ [ .2126,.7152,.0722 ]
    v *= 1.04*np.array([1.06,1.015,.94])
    v *= 1.+np.exp(-y/.17)[...,None]*np.array([-.19,.04,.16])
    v *= 1.+(y/(y+.62))[...,None]*np.array([.073,.009,-.057])
    v *= np.exp2(.46*np.tanh(.87*np.log2((y+.006)/.17)))[...,None]
    peak = .02+v.max(-1)
    olive = np.clip(3.1*(v[...,1]-v[...,2])/peak,0,1)*np.clip(3*(v[...,1]-v[...,0])/peak+.36,0,1)
    v += (.11*olive)[...,None]*((v @ [.22,.69,.09])[...,None]-v)
    vmax = np.max(v,axis=-1,keepdims=True)

    def film(x):
        return x*(x+.028)/(x*(x+.54)+.052)

    density = .977*(.76*film(v)+.24*v*film(vmax)/np.maximum(vmax,1e-12))
    srgb = np.where(density <= .0031308,12.92*density,1.055*density**(1/2.4)-.055)
    rgb = np.rint(1023*(1.1+252.7*srgb)/255).astype("<u4")
    return rgb[...,0] | (rgb[...,1] << 10) | (rgb[...,2] << 20)


def prepare(source, packs, stage):
    path = source/"workspace/.build/polish/marsh.mesh"
    v, f, charts = read_mesh(path)
    source_faces, source_vertices = len(f),len(v)
    v, f, charts, pad_form, pads = append_pads(v,f,charts)
    if len(v) > 2010000 or len(f) > 3168000:
        raise ValueError("Mesh exceeds the Loft draw table capacities")
    form, blades, fine_blades = foliage_charts(f,charts)
    form[source_vertices:] = pad_form
    # Blades store reciprocal length and pads reciprocal radius. The other
    # finishes keep their original surface UVs and curvature.
    words = np.zeros((len(v),7),"<u4")
    words[:,:3] = v[:,:3].view("<u4")
    words[:,3] = oct_encode(v[:,3:6])
    rgba = np.rint(np.clip(np.column_stack((v[:,6:9],charts[:,5])),0,1)*255).astype("u1")
    words[:,4] = rgba.copy(order="C").view("<u4")[:,0]
    pairs = (charts[:,3:5]/4.,np.column_stack((charts[:,6],form/128.)))
    for j, a in enumerate(pairs,5):
        if np.max(abs(a)) > 1.:
            raise ValueError("Surface coordinates exceed the signed 16-bit chart range")
        words[:,j] = np.rint(a*32767).astype("<i2",order="C").view("<u4")[:,0]
    words.tofile(stage/"Vertices.bin")
    caster = ~np.isin(f[:,3],(9,10,11,17,19))
    order = np.concatenate((np.flatnonzero(caster),np.flatnonzero(~caster)))
    triangles = f[order,:3].astype("<u4")
    triangles[:,0] |= f[order,3].astype("<u4") << 21
    triangles.tofile(stage/"Triangles.bin")

    with (stage/"PbrPackTexels.bin").open("wb") as table:
        for name in PACKS:
            prefix = packs/name/name
            header = Path(f"{prefix}_header.bin").read_bytes()
            payload = Path(f"{prefix}_texels.bin").read_bytes()
            if len(header) != 48 or list(np.frombuffer(header,"<u4",4)[:3]) != [256,256,9] or len(payload) != PACK_BYTES:
                raise ValueError(f"Incorrect mip layout for {prefix}")
            if name == PACKS[0]:
                (stage/"PbrPackHeaderTable.bin").write_bytes(header)
            table.write(payload)
    storm_lut().tofile(stage/"StormLut.bin")
    metrics = {
        "source_vertices": source_vertices, "source_triangles": source_faces,
        "vertices": len(v), "triangles": len(f), "shadow_triangles": int(caster.sum()),
        "foliage_blade_and_fibre_charts": blades, "fine_foliage_charts": fine_blades,
        "lily_pads": pads, "table_bytes": sum(p.stat().st_size for p in stage.glob("*.bin")),
    }
    (stage/"geometry.json").write_bytes(orjson.dumps(metrics,option=orjson.OPT_INDENT_2))
    print(orjson.dumps(metrics).decode(),flush=True)


def camera(view, metrics):
    az, el, target, span = VIEWS[view]
    az, el = np.radians([az,el])
    backward = np.array([np.sin(az)*np.cos(el),-np.cos(az)*np.cos(el),np.sin(el)])
    right = np.cross(-backward,[0,0,1])
    right /= np.linalg.norm(right)
    up = np.cross(backward,right)
    eye = np.asarray(target)+14.*backward
    focus = np.dot(eye-np.array([.42,-2.01,3.10]),backward) if view == "hero" else 14.
    aperture = .054 if view == "hero" else .032
    return [
        *map(float,eye),0.,
        *map(float,right),aperture, *map(float,up),float(focus),
        *map(float,-backward),span/28.,
        {"u32":metrics["triangles"]},{"u32":metrics["shadow_triangles"]},0.,0.,
    ]


def request(port, endpoint, data=None):
    payload = None if data is None else orjson.dumps(data)
    req = Request(f"http://127.0.0.1:{port}/{endpoint}",data=payload,headers={"Content-Type":"application/json"})
    try:
        with urlopen(req,timeout=180) as response:
            return orjson.loads(response.read())
    except HTTPError as error:
        raise RuntimeError(f"Loft {endpoint}: {error.read().decode()}") from error


def upload(port, stage):
    for name, width in TABLE_WIDTHS.items():
        table = np.memmap(stage/f"{name}.bin",dtype="<u4",mode="r").reshape(-1,width)
        # A single JSON graph would retain 26 million serde values. Chunk uploads
        # preserve bit patterns and byte offsets while bounding host memory.
        batch_rows = max(1,196608//width)
        for start in range(0,len(table),batch_rows):
            batch = table[start:start+batch_rows]
            if name == "Vertices":
                xyz = batch[:,:3].view("<f4").tolist()
                attrs = batch[:,3:].tolist()
                words = [p+[{"u32":x} for x in attr] for p,attr in zip(xyz,attrs,strict=True)]
            else:
                words = [{"u32":x} for x in batch.ravel().tolist()]
            result = request(port,"table",{"table":name,"offset":start*width*4,"rows":words})
            if result.get("bytes") != batch.nbytes or not result.get("instances"):
                raise RuntimeError(f"Incomplete table upload for {name}: {result}")
        print(f"Uploaded {name} ({table.nbytes:,} bytes)",flush=True)


def capture(binary, stage, size):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Metal capture requires the agent-build GPU slot")
    metrics = orjson.loads((stage/"geometry.json").read_bytes())
    with socket.socket() as sock:
        sock.bind(("127.0.0.1",0))
        port = sock.getsockname()[1]
    log_path = stage/"loft.log"
    displays = subprocess.check_output(["system_profiler","-json","SPDisplaysDataType"])
    metrics["metal_adapters"] = [item["sppci_model"] for item in orjson.loads(displays)["SPDisplaysDataType"]]
    metrics["backend"] = "Metal"
    with log_path.open("wb") as log, subprocess.Popen(
        [binary,"serve",HERE/"main.loft","--port",str(port),"--size",f"{size}x{size}",
         "--out-dir",stage,"--idle-timeout","240"],stdout=log,stderr=subprocess.STDOUT,cwd=ROOT,env={**os.environ,"WGPU_BACKEND":"metal"},
    ) as server:
        try:
            deadline = time.monotonic()+120
            while True:
                if server.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError(log_path.read_text())
                try:
                    request(port,"health")
                    break
                except URLError:
                    time.sleep(.10)
            upload(port,stage)
            for view in VIEWS:
                request(port,"table",{"table":"Lens","rows":camera(view,metrics)})
                result = request(port,"render",{"size":[size,size],"out":f"{view}.png"})
                if result["status"] not in ("ok","warn") or not (stage/f"{view}.png").is_file():
                    raise RuntimeError(f"Loft did not produce {view}: {result}")
                (stage/f"{view}.json").write_bytes(orjson.dumps(result,option=orjson.OPT_INDENT_2))
                print(view,orjson.dumps(result.get("metrics")).decode(),flush=True)
            request(port,"quit",{})
            if server.wait(timeout=10):
                raise RuntimeError(log_path.read_text())
            (stage/"geometry.json").write_bytes(orjson.dumps(metrics,option=orjson.OPT_INDENT_2))
        finally:
            if server.poll() is None:
                server.terminate()
                server.wait(timeout=10)


def deliver(stage, source, output, size):
    output.mkdir(parents=True,exist_ok=True)
    profile = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    metrics = orjson.loads((stage/"geometry.json").read_bytes())
    metrics["capture_size"] = [size,size]
    metrics["delivery_size"] = [1024,1024]
    metrics["internal_size"] = [2*size,2*size]
    metrics["views"] = {}

    def save(image, name):
        path = output/name
        image.save(path,format="WEBP",quality=95,method=6,icc_profile=profile)
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream,"sha256").hexdigest()
        return {"path":str(path),"size":list(image.size),"bytes":path.stat().st_size,"sha256":digest}

    frames = {}
    for view in VIEWS:
        with Image.open(stage/f"{view}.png") as image:
            frame = image.convert("RGB").resize((1024,1024),Image.Resampling.LANCZOS)
        frames[view] = frame
        result = orjson.loads((stage/f"{view}.json").read_bytes())
        metrics["views"][view] = {**save(frame,f"leafy_{view}.webp"),"loft":result["metrics"]}
    joined = Image.new("RGB",(2048,1024))
    with Image.open(source/"share_hero_1024.webp") as reference:
        if reference.size != (1024,1024):
            raise ValueError("Expected the 1024-square bespoke hero reference")
        joined.paste(reference.convert("RGB"),(0,0))
    joined.paste(frames["hero"],(1024,0))
    metrics["comparison"] = save(joined,"leafy_vs_bespoke.webp")
    (output/"leafy_metrics.json").write_bytes(orjson.dumps(metrics,option=orjson.OPT_INDENT_2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source",type=Path,default=BRAIN/"golem_share_hero")
    parser.add_argument("--packs",type=Path,default=BRAIN/"scratch/cc0_aaa_showcase/packs")
    parser.add_argument("--output",type=Path,default=BRAIN/"scratch/hero_leafy_golem")
    parser.add_argument("--bin-dir",type=Path,default=BIN)
    parser.add_argument("--size",type=int,default=1536,help="Square resolved Metal size (each internal axis is twice this)")
    parser.add_argument("--max-wait",type=int,default=10,help="Minutes to wait for the exclusive GPU slot")
    parser.add_argument("--prepared",type=Path,help="Write and verify the input tables without rendering")
    parser.add_argument("--capture-only",type=Path,help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.size < 64 or args.size % 2:
        parser.error("--size requires an even integer of at least 64")
    binary = args.bin_dir.resolve()/"loft-tools"
    if args.capture_only:
        capture(binary,args.capture_only,args.size)
        return
    subprocess.run([args.bin_dir.resolve()/"loft","check","--offline",HERE/"main.loft"],cwd=ROOT,check=True)
    if args.prepared:
        args.prepared.mkdir(parents=True,exist_ok=True)
        prepare(args.source,args.packs,args.prepared)
        return
    # No GPU slot is held during transcoding, WebP encoding or visual review.
    with tempfile.TemporaryDirectory(prefix="loft-leafy-") as temp:
        stage = Path(temp)
        prepare(args.source,args.packs,stage)
        if not Path.home().joinpath(".local/bin/agent-build").is_file():
            raise RuntimeError("The render requires the shared agent-build GPU lock")
        subprocess.run([Path.home()/".local/bin/agent-build","--gpu","--cpu","40",
                        "--max-wait",str(args.max_wait),sys.executable,__file__,"--capture-only",stage,
                        "--bin-dir",args.bin_dir.resolve(),"--size",str(args.size)],cwd=ROOT,check=True)
        deliver(stage,args.source,args.output.resolve(),args.size)


if __name__ == "__main__":
    main()
