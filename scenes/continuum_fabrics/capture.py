#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Capture the authored Loft study. The reference photographs are used only in composition."""
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LOFT = ROOT / "target/lab/loft"
TOOLS = ROOT / "target/lab/loft-tools"
SCENE = HERE / "main.loft"
FABRICS = (
    ("silk", "Silk satin", "Long filament floats"),
    ("linen", "Slubbed linen", "Irregular flax bundles"),
    ("denim", "Indigo denim", "3/1 diagonal twill"),
    ("velvet", "Plush velvet", "Cut pile and grazing sheen"),
    ("wool", "Wool herringbone", "Reversed twill and plied yarn"),
)
WINDOWS = (6, 24, 96, 480, 1800)
STANDARD_WINDOWS = (12, 6000)
CROPS = ((.51,.47), (.46,.60), (.65,.46), (.47,.31), (.47,.55))
PAPER, INK, SUB, RULE = "#eeebe4", "#202b2a", "#495655", "#bfc4b9"


@contextmanager
def server(work, size="360x240"):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Run render batches with agent-build")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def post(route, payload):
        url = f"http://127.0.0.1:{port}/{route}"
        request = Request(url, json.dumps(payload).encode(), {"Content-Type": "application/json"})
        try:
            with urlopen(request, timeout=420) as response:
                reply = json.load(response)
        except HTTPError as exc:
            raise RuntimeError(exc.read().decode()) from exc
        if reply.get("error") or reply.get("status") == "fail":
            raise RuntimeError(reply)
        return reply

    with subprocess.Popen([TOOLS, "serve", SCENE, "--size", size, "--port", str(port),
                           "--out-dir", work, "--idle-timeout", "160"],
                          cwd=ROOT, stdout=subprocess.PIPE, text=True,
                           env=dict(os.environ, WGPU_BACKEND="metal")) as proc:
        try:
            ready = proc.stdout.readline()
            if not ready or not json.loads(ready).get("ready"):
                raise RuntimeError(f"Loft server failed to start: {ready}")
            yield post
        finally:
            if proc.poll() is None:
                try:
                    post("quit", {})
                    proc.wait(timeout=20)
                finally:
                    if proc.poll() is None:
                        proc.terminate()


def shot_specs(index, preview):
    if preview:
        for width in (6, 24, 1800):
            yield f"scale-{width}", "330x220", dict(specimen=0, window_mm=width, samples=12)
        yield "solo", "360x250", dict(specimen=2, rig=int(index==3), samples=16)
        return
    yield "film", "580x400", dict(specimen=1, rig=0, samples=64)
    yield "rake", "520x360", dict(specimen=1, rig=1, samples=64)
    yield "solo", "580x400", dict(specimen=2, rig=int(index==3), samples=64)
    for width in (*WINDOWS, *STANDARD_WINDOWS):
        yield f"scale-{width}", "420x280", dict(specimen=0, window_mm=width, samples=64)
    for seed in (2, 3):
        yield f"seed-{seed}", "360x240", dict(specimen=0, window_mm=480, seed=seed, samples=24)
    for channel in (1,2,3):
        yield f"aov-{channel}", "580x400", dict(specimen=1, channel=channel)
        yield f"micro-{channel}", "420x280", dict(specimen=0, window_mm=6, channel=channel)
    yield "seam", "96x64", dict(channel=4)


def complete_readback(path, size):
    if not path.is_file():
        return False
    width, height = map(int,size.split("x"))
    with Image.open(path) as image:
        # Both paint modes write opaque alpha, including valid black audit masks.
        return (image.size == (width,height) and image.mode == "RGBA"
                and image.getchannel("A").getextrema() == (255,255))


def shot(post, work, name, size, live):
    def render(out, controls):
        request = dict(out=out, size=size, t=1.25, live=controls)
        timestamp_retries = 0
        readback_retries = 0
        for attempt in range(3):
            try:
                reply = post("render", request)
            except RuntimeError as error:
                if "unusable required timestamps" not in str(error) or attempt==2:
                    raise
                timestamp_retries += 1
                print(f"{out}: repeating capture after rejected GPU timestamps", flush=True)
                continue
            if complete_readback(work/out,size):
                break
            if attempt==2:
                raise ValueError(f"Incomplete render attachment in {out}")
            readback_retries += 1
            print(f"{out}: repeating capture after incomplete RGBA readback", flush=True)
        metrics = reply["metrics"]
        if any("live param" in warning for warning in metrics.get("warnings", [])):
            raise RuntimeError(metrics["warnings"])
        return metrics, timestamp_retries, readback_retries

    started = time.monotonic()
    image = name + ".png"
    # Serve retains live values at a fixed resolution across render requests.
    m, beauty_ticks, beauty_readback = render(image, dict(live, audit_hdr=0))
    audit_name = name + "-audit.png"
    _, audit_ticks, audit_readback = render(audit_name, dict(live, audit_hdr=1))
    width, height = map(int,size.split("x"))
    with Image.open(work/audit_name) as check:
        if check.size != (width,height):
            raise ValueError(f"Bad audit dimensions on {name}")
        rgb = check.convert("RGB")
        colors = rgb.getcolors(8)
        if colors is None or any(set(color)-{0,255} for _,color in colors):
            raise ValueError(f"Bad HDR audit mask on {name}")
        bad, once, twice = (sum(count for count,c in colors if c[i]==255) for i in range(3))
    if bad:
        raise ValueError(f"{name} contains {bad} nonfinite HDR pixels")
    result = dict(size=size, live=dict(live, audit_hdr=0), audit=audit_name,
                  timestamp_retries=beauty_ticks+audit_ticks,
                  readback_retries=beauty_readback+audit_readback,
                  horizontal_mm_per_pixel=live["window_mm"]/width if live["specimen"]==0 else None,
                  gpu_ms=m["gpu_ms"], pass_ms=m["pass_ms"],
                  wall_s=time.monotonic()-started, nonfinite_hdr_pixels=bad,
                  pixels_with_one_or_more_continuations=once, pixels_with_two_continuations=twice)
    if live["channel"]==4:
        with Image.open(work/image) as im:
            peaks = [high for _,high in im.convert("RGB").getextrema()]
        if max(peaks)==255:
            raise ValueError(f"{name} exceeded a seam threshold: {peaks}")
        # Quantized SDR readback is used only for the normalized seam diagnostic.
        result["seam_upper_bounds"] = dict(
            linear_rgb_norm=(peaks[0]+.5)/255000,
            one_minus_normal_dot=(peaks[1]+.5)/25500000,
            roughness_abs=(peaks[2]+.5)/255000,
        )
    return result


def render_sources():
    material = ROOT/"stdlib/materials"
    files = [*HERE.glob("*.loft"), *HERE.glob("*.wgsl"),
             *material.glob("continuum_fabrics*"), *material.glob("continuum.*"),
             material/"continuum_reduce.wgsl", material/"openpbr.wgsl", material/"dfg_lut.wgsl",
             material/"woven_cloth.wgsl", ROOT/"scenes/monolith_golem/studio_lights.wgsl"]
    return {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted(files)}


def capture(out, indices, preview):
    work = out/("before" if preview else "frames")
    work.mkdir(parents=True, exist_ok=True)
    allocation = dict(gpu_percent=int(os.environ["AGENT_BUILD_GPU_PCT"]),
                      gate_status=subprocess.check_output(["agent-build","--status"], text=True))
    sources = render_sources()
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    pending = {}
    batches = {}
    for index in indices:
        key = FABRICS[index][0]
        metadata = work/(key+".json")
        batch = json.loads(metadata.read_text()) if metadata.exists() else {}
        if batch and batch.get("render_source_sha256") != sources:
            raise ValueError(f"{metadata} contains frames from a different shader revision")
        frames = batch.get("frames", {})
        batches[key] = dict(frames=frames, render_source_sha256=sources, render_source_commit=commit)
        for section,size,overrides in shot_specs(index,preview):
            name = f"{key}-{section}"
            live = dict(fabric=index,seed=1,specimen=1,rig=0,channel=0,samples=32,wear=.45,window_mm=480)
            live.update(overrides)
            previous = frames.get(name)
            if (previous and previous["size"] == size and previous["live"] == dict(live, audit_hdr=0)
                    and complete_readback(work/(name+".png"),size)
                    and complete_readback(work/previous["audit"],size)):
                continue
            pending.setdefault(size, []).append((key,name,live))

    # Keep one warm server at each target size. Reallocating the render targets
    # mid-session produced repeated all-zero Metal timestamp readbacks.
    for size, requests in pending.items():
        with server(work,size) as post:
            for key,name,live in requests:
                print(name, flush=True)
                batch = batches[key]
                batch["frames"][name] = dict(shot(post,work,name,size,live),allocation=allocation)
                metadata = work/(key+".json")
                next_metadata = metadata.with_suffix(".tmp")
                next_metadata.write_text(json.dumps(batch,indent=2)+"\n")
                next_metadata.replace(metadata)


def verify(out):
    work = out/"verification"
    work.mkdir(parents=True,exist_ok=True)
    profile_path = work/"profile.json"
    subprocess.run([LOFT,"profile",SCENE,"--size","80x60","--warmup","0","--frames","3","--json",
                    profile_path],cwd=ROOT,check=True,env=dict(os.environ,WGPU_BACKEND="metal"))
    profile = json.loads(profile_path.read_text())
    if "Metal" not in profile["adapter"]:
        raise ValueError(f"Fabric verification requires Metal, got {profile['adapter']}")
    count = profile["passes"].index("continuum_publish")+1
    result = dict(adapter=profile["adapter"], contention_free_timing=False,
                  profiler_contended=profile["contended"],
                  allocation_percent=int(os.environ["AGENT_BUILD_GPU_PCT"]),
                  frame_count=3, resolution="80x60",
                  bake_ms=[sum(times[:count]) for times in profile["gpu_pass_ms"]],
                  frame_p95_ms=sorted(profile["gpu_frame_ms"])[-1])
    with server(work) as post:
        states = []
        for index,(seed,wear,recipe,expected) in enumerate((
            (1,.20,0,(1,1,1)), (1,.80,0,(1,1,1)),
            (2,.80,0,(2,2,1)), (2,.80,1,(3,2,1)),
        )):
            name = f"state-{index}.png"
            post("render",dict(out=name,size="64x32",t=1.25,
                 live=dict(fabric=recipe,seed=seed,wear=wear,channel=5,audit_hdr=0)))
            with Image.open(work/name) as image:
                actual = image.convert("RGB").getpixel((32,16))
            if actual!=expected:
                raise ValueError(f"Expected generation/seed/ready {expected}, observed {actual}")
            states.append(dict(seed=seed,wear=wear,fabric=recipe,generation_seed_ready=actual))

        response = []
        for wear in (.20,.80):
            name = f"live-wear-{wear}.png"
            post("render",dict(out=name,size="360x240",t=1.25,
                 live=dict(fabric=0,seed=1,wear=wear,channel=3,specimen=0,window_mm=480,audit_hdr=0)))
            with Image.open(work/name) as image:
                response.append(hashlib.sha256(image.convert("RGB").tobytes()).hexdigest())
        if response[0]==response[1]:
            raise ValueError("Live wear failed to affect roughness")
    result["live_edit"] = dict(states=states,roughness_sha256=response)
    result["render_source_sha256"] = render_sources()
    (work/"result.json").write_text(json.dumps(result,indent=2)+"\n")


def frame(work, name):
    with Image.open(work/(name+".png")) as im:
        return im.convert("RGB")


def font(size, serif=False):
    path = Path("/System/Library/Fonts/Supplemental")/("Georgia.ttf" if serif else "Arial.ttf")
    if path.exists():
        return ImageFont.truetype(path,size)
    return ImageFont.truetype("DejaVuSerif.ttf" if serif else "DejaVuSans.ttf",size)


class Sheet:
    def __init__(self, width, height, title, intro):
        self.im = Image.new("RGB",(width,height),PAPER)
        self.d = ImageDraw.Draw(self.im)
        self.y = 156
        self.d.text((42,30),title,font=font(63,True),fill=INK)
        self.d.text((45,112),intro,font=font(24),fill=SUB)

    def heading(self, title):
        y = self.y
        self.d.line((42,y,self.im.width-42,y),fill=RULE,width=2)
        self.d.text((42,y+14),title,font=font(32,True),fill=INK)
        self.y += 66

    def row(self, images, labels, height, centers=None, contain=False, label_size=22):
        gap = 14
        w = (self.im.width-84-gap*(len(images)-1))//len(images)
        for i,(image,label) in enumerate(zip(images,labels,strict=True)):
            x = 42+i*(w+gap)
            if contain:
                cell = Image.new("RGB",(w,height),"#202527")
                tile = ImageOps.contain(image,(w,height))
                cell.paste(tile,((w-tile.width)//2,(height-tile.height)//2))
            else:
                cell = ImageOps.fit(image,(w,height),centering=centers[i] if centers else (.5,.5))
            self.im.paste(cell,(x,self.y))
            self.d.text((x,self.y+height+8),label,font=font(label_size),fill=SUB)
        self.y += height+43

    def save(self,path):
        self.im.crop((0,0,self.im.width,self.y+8)).save(path,"WEBP",quality=95,method=6)


def fold_spectrum(image, window_mm):
    # Undo display encoding and the studio presentation curve. Quantization
    # makes this a diagnostic of the saved beauty, not a raw HDR measurement.
    x = np.asarray(image, dtype=np.float64)/255
    linear = np.where(x <= .04045, x/12.92, ((x+.055)/1.055)**2.4)
    a, b = 2.51-2.43*linear, .59*linear-.03
    radiance = (b+np.sqrt(b*b+4*a*.14*linear))/(2*a*.64)
    luminance = radiance @ np.array([.2126,.7152,.0722])
    h, w = luminance.shape
    margin_y, margin_x = h//20, w//20
    luminance = luminance[margin_y:h-margin_y,margin_x:w-margin_x]
    h, w = luminance.shape
    taper = np.hanning(h)[:,None]*np.hanning(w)[None,:]
    signal = taper*(luminance-np.average(luminance,weights=taper))
    power = abs(np.fft.fftshift(np.fft.fft2(signal)))**2
    pitch_mm = window_mm/image.width
    u = np.fft.fftshift(np.fft.fftfreq(w,pitch_mm))[None,:]
    v = np.fft.fftshift(np.fft.fftfreq(h,pitch_mm))[:,None]
    radial = np.hypot(u,v)
    meso = (radial>=1/250)&(radial<=1/30)
    power[h//2,w//2] = 0
    energy = power[meso].sum()/max(power.sum(), 1e-30)

    peak = meso.copy()
    for dy,dx in ((0,1),(0,-1),(1,0),(-1,0),(1,1),(1,-1),(-1,1),(-1,-1)):
        peak &= power>=np.roll(power,(dy,dx),axis=(0,1))
    crest = 0.
    strongest = None
    for y,x in np.argwhere(peak & ((u>0) | ((u==0) & (v>0)))):
        # Exclude the Hann skirt of both conjugate bins. Compare with neighboring
        # bins at a similar wavelength, independent of fold orientation.
        band = np.abs(radial-radial[y,x])<=2./(min(h,w)*pitch_mm)
        for sign in (-1,1):
            band &= (abs(u-sign*u[0,x])>2./(w*pitch_mm)) | (abs(v-sign*v[y,0])>2./(h*pitch_mm))
        local = power[band & (radial>0)]
        if local.size:
            ratio = power[y,x]/max(np.median(local),1e-30)
            if ratio>crest:
                crest = ratio
                strongest = 1./radial[y,x]
    return dict(meso_30_to_250_mm_energy_fraction=float(energy), max_local_peak_ratio=float(crest),
                strongest_peak_wavelength_mm=None if strongest is None else float(strongest))


def reference_images(refs):
    sources = json.loads((refs/"sources.json").read_text())
    photos = {}
    for key, source in sources.items():
        path = refs/source["filename"]
        if hashlib.sha256(path.read_bytes()).hexdigest() != source["sha256"]:
            raise ValueError(f"Reference checksum mismatch: {path}")
        with Image.open(path) as image:
            photos[key] = ImageOps.exif_transpose(image).convert("RGB")
    return sources, photos


def compose(out, preview, base, refs):
    work = out/("before" if preview else "frames")
    keys = [key for key, _, _ in FABRICS]
    names = [name for _, name, _ in FABRICS]

    def row(view):
        return [frame(work, f"{key}-{view}") for key in keys]

    if preview:
        sheet = Sheet(1810, 1500, "Fabric proof", "Round 2  /  Native Metal  /  12–16 samples")
        for view, heading in (("solo", "Draped swatch"), ("scale-1800", "1,800 mm"),
                              ("scale-24", "24 mm"), ("scale-6", "6 mm")):
            sheet.heading(heading)
            sheet.row(row(view), names, 216, contain=True)
        sheet.save(work/"proof.webp")
        return

    batches = {k: json.loads((work/(k+".json")).read_text()) for k in keys}
    sources_now = render_sources()
    for index,key in enumerate(keys):
        expected = {f"{key}-{name}" for name,_,_ in shot_specs(index, False)}
        if set(batches[key]["frames"]) != expected or batches[key]["render_source_sha256"] != sources_now:
            raise ValueError(f"Final capture for {key} is incomplete or from a different shader revision")
    all_frames = [item for batch in batches.values() for item in batch["frames"].values()]
    if any(item["nonfinite_hdr_pixels"] for item in all_frames):
        raise ValueError("Final capture contains non-finite HDR pixels")
    for batch in batches.values():
        for name,item in batch["frames"].items():
            for path in (work/(name+".png"),work/item["audit"]):
                if not complete_readback(path,item["size"]):
                    raise ValueError(f"Incomplete render attachment in {path}")
    changes = subprocess.check_output(["git", "diff", "--numstat", base, "--", "crates/"], cwd=ROOT, text=True)
    if changes:
        raise ValueError(f"Rust core changed:\n{changes}")
    moment_log = out/"verification/moment-metal.log"
    moment_text = moment_log.read_text()
    if moment_text.splitlines()[-1] != "PASS":
        raise ValueError("Metal moment gate did not pass")
    verification = json.loads((out/"verification/result.json").read_text())
    if verification["render_source_sha256"] != sources_now:
        raise ValueError("Fabric live-edit verification came from a different shader revision")
    fold_diagnostics = {
        key:{str(width):fold_spectrum(frame(work,f"{key}-scale-{width}"),width) for width in (480,1800)}
        for key in keys
    }

    sources, photos = reference_images(refs)
    renders = out/"renders"
    renders.mkdir(exist_ok=True)
    hero = Sheet(3180, 5500, "Continuum fabrics", "Round 2  /  Loft multi-bounce HDR  /  Apple M4 Metal")
    hero.heading("Five fabrics and their frozen Unsplash references")
    hero.row(row("solo"), names, 418, contain=True)
    hero.row([photos[k] for k in keys],
             ["Unsplash  ·  "+sources[k]["photographer"].replace(" 📷","") for k in keys],
             418, centers=CROPS)
    hero.heading("Anchored zoom  ·  Same rest-space centre, seed and Film Studio rig")
    for width in reversed(WINDOWS):
        hero.row(row(f"scale-{width}"), [f"{width:,} mm"]*5, 278, contain=True)
    hero.heading("Film Studio  ·  Draped swatch and shader ball")
    hero.row(row("film"), names, 390, contain=True)
    hero.heading("Grazing Rake  ·  Draped swatch and shader ball")
    hero.row(row("rake"), names, 390, contain=True)
    # ImageOps.fit trims only the surplus along the long edge. Record the
    # corresponding float rectangle in native, orientation-corrected pixels.
    cell_width = (hero.im.width-84-14*4)//5
    reference_crops = {}
    for key, (cx, cy) in zip(keys, CROPS, strict=True):
        w, h = photos[key].size
        scale = min(w/cell_width,h/418)
        crop_w, crop_h = cell_width*scale,418*scale
        left, top = (w-crop_w)*cx,(h-crop_h)*cy
        reference_crops[key] = [left,top,left+crop_w,top+crop_h]
    hero_path = renders/"fabrics_round2_hero_sheet.webp"
    hero.save(hero_path)

    aov = Sheet(3020, 5350, "Fabric material channels",
                "Matched Film Studio geometry and anchored 6 mm crops")
    for key, name, cue in FABRICS:
        views = ("aov-1", "aov-2", "aov-3", "film")
        labels = ("Albedo", "World normal", "Perceptual roughness", "Beauty")
        aov.heading(name+"  ·  "+cue)
        aov.row([frame(work, f"{key}-{view}") for view in views], labels, 345, contain=True)
        views = ("micro-1", "micro-2", "micro-3", "scale-6")
        aov.row([frame(work, f"{key}-{view}") for view in views],
                ["6 mm  ·  "+label for label in labels], 280, contain=True)
    aov_path = renders/"fabrics_round2_aov_sheet.webp"
    aov.save(aov_path)

    metrics = dict(
        fold_spectrum=dict(method="Inverse sRGB and studio curve, central 90%, Hann window",
                           minimum_meso_energy_fraction=.65, maximum_peak_ratio=12.,
                           physical_windows_mm=fold_diagnostics),
        engine="multi_bounce_hdr", nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in all_frames),
        audited_hdr_pixels=sum(int(f["size"].split("x")[0])*int(f["size"].split("x")[1]) for f in all_frames),
        lossless_frames=len(all_frames), opaque_validated_readbacks=2*len(all_frames), references=sources,
        reference_crop_xyxy_px=reference_crops,
        source_commit=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        verification=verification,
        moment_verify=dict(status="pass", log=str(moment_log.relative_to(out)),
                           frames=[json.loads(line) for line in moment_text.splitlines() if line.startswith("{")]),
        crates_changed_loc=0, baseline_commit=base, persistent_bank_bytes=174762*20+48,
        anchored_windows_mm=WINDOWS, standard_additional_windows_mm=STANDARD_WINDOWS,
        batches=batches,
        outputs={p.name: dict(sha256=hashlib.sha256(p.read_bytes()).hexdigest(), bytes=p.stat().st_size)
                 for p in (hero_path,aov_path)},
    )
    (renders/"metrics.json").write_text(json.dumps(metrics, indent=2)+"\n")


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--fabric", type=int, choices=range(len(FABRICS)), action="append")
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--compose", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("--refs", type=Path, help="Directory containing the frozen JPEGs and sources.json")
    parser.add_argument("--base", help="Starting revision for the zero-core-diff check")
    args = parser.parse_args()
    destination = args.output.resolve()
    if args.compose:
        if not args.preview and not (args.base and args.refs):
            parser.error("Final composition needs --base and --refs")
        compose(destination, args.preview, args.base, args.refs)
    elif args.verify:
        verify(destination)
    else:
        capture(destination, args.fabric if args.fabric is not None else range(len(FABRICS)), args.preview)
