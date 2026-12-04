#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Render the studio and HDR Monolith under agent-build, then typeset the proof sheets."""
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MONOLITH = HERE.parent / "monolith_golem"
LOFT = ROOT / "target/lab/loft"
TOOLS = ROOT / "target/lab/loft-tools"
FINISH = ["Tumbled / Fractured", "Obsidian Veil", "Chiseled Basalt–Obsidian"]


@contextmanager
def server(scene, work):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("The capture server needs an agent-build GPU allocation")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def post(route, payload):
        req = Request(f"http://127.0.0.1:{port}/{route}", json.dumps(payload).encode(),
                      {"Content-Type": "application/json"})
        try:
            with urlopen(req, timeout=420) as response:
                reply = json.load(response)
        except HTTPError as exc:
            raise RuntimeError(exc.read().decode()) from exc
        if reply.get("error") or reply.get("status") == "fail":
            raise RuntimeError(reply)
        return reply

    with subprocess.Popen([TOOLS, "serve", scene/"main.loft", "--size", "512x512",
                           "--port", str(port), "--out-dir", work, "--idle-timeout", "150"],
                          stdout=subprocess.PIPE, text=True) as proc:
        try:
            ready = proc.stdout.readline()
            if not ready or not json.loads(ready)["ready"]:
                raise RuntimeError(f"Studio failed to start: {ready}")
            yield post
        finally:
            if proc.poll() is None:
                try:
                    post("quit", {})
                finally:
                    proc.wait(timeout=20)


def render(post, name, size, live):
    started = time.monotonic()
    reply = post("render", {"out": name+".png", "size": size, "t": 7.31, "live": live})
    m = reply["metrics"]
    if any("live param" in w for w in m.get("warnings", [])):
        raise RuntimeError(m["warnings"])
    return dict(size=size, live=live, gpu_ms=m["gpu_ms"], wall_s=time.monotonic()-started,
                pass_ms=m["pass_ms"], warnings=m.get("warnings", {}))


def batch(work, group):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Run GPU batches through agent-build")
    result = dict(gpu_percent=int(os.environ["AGENT_BUILD_GPU_PCT"]),
                  allocation="exclusive" if os.environ["AGENT_BUILD_GPU_PCT"] == "100" else "shared",
                  gate_status=subprocess.check_output(["agent-build", "--status"], text=True),
                  frames={}, nonfinite_hdr_pixels={})
    scene = HERE if group == "studio" else MONOLITH
    if group == "studio":
        # No warmup: frame zero deposits and reduces, the remaining frames
        # guard the same passes. Time the complete ordered bake on both paths.
        profile = work/"profile.json"
        subprocess.run([LOFT, "profile", scene/"main.loft", "--size", "512x320",
                        "--warmup", "0", "--frames", "3", "--json", profile], check=True)
        raw = json.loads(profile.read_text())
        bake_end = raw["passes"].index("continuum_publish")+1
        result["profile"] = {k: raw[k] for k in (
            "adapter", "precision", "contended", "load_control_before_p50_ms",
            "load_control_after_p50_ms", "passes", "gpu_frame_ms", "gpu_pass_ms")}
        result["profile"]["bake_dirty_ms"], *result["profile"]["bake_clean_ms"] = [
            sum(row[:bake_end]) for row in raw["gpu_pass_ms"]]
    with server(scene, work) as post:
        def shot(name, size, live):
            print(name, flush=True)
            result["frames"][name] = render(post, name, size, dict(live, audit_hdr=0))
            render(post, "audit", size, dict(live, audit_hdr=1))
            with Image.open(work/"audit.png") as im:
                rgb = im.convert("RGB")
                # Audit output is binary black/magenta. Reject a missing audit.
                counts = rgb.getcolors(2)
                if counts is None or any(c not in ((0,0,0),(255,0,255)) for _, c in counts):
                    raise ValueError(f"{name} did not return an HDR audit mask")
                bad = sum(count for count, c in counts if c == (255,0,255))
                result["nonfinite_hdr_pixels"][name] = bad
                if bad:
                    raise ValueError(f"{name} contains {bad} nonfinite HDR pixels")
        if group == "studio":
            for v in (0,1):
                for w in (12,96,480,1800,10000):
                    shot(f"slab-{v}-{w}", "640x400", dict(specimen=0,rig=0,channel=0,variant=v,seed=1,window_mm=w,anchored=0))
            for w in (1800,480,96,24,6):
                shot(f"zoom-{w}", "640x400", dict(specimen=0,rig=0,channel=0,variant=0,seed=1,window_mm=w,anchored=1))
            for seed in (2,3):
                shot(f"history-{seed}", "640x400", dict(specimen=0,rig=0,channel=0,variant=0,seed=seed,window_mm=480,anchored=0))
            for v in range(3):
                for rig in (0,1):
                    shot(f"studio-{v}-{rig}", "720x450", dict(specimen=1,rig=rig,channel=0,variant=v,seed=1))
            for channel in (1,2,3):
                shot(f"aov-{channel}", "720x450", dict(specimen=1,rig=0,channel=channel,variant=0,seed=1))
            # In the second history a healed vein meets the open shoulder chip,
            # leaving a polished land beside it for comparison with the photograph.
            shot("specimen", "864x540", dict(specimen=2,rig=0,channel=0,variant=0,seed=2))
            for v in range(3):
                render(post, "occupancy", "800x640",
                       dict(specimen=0,channel=4,variant=v,seed=1,window_mm=10000,audit_hdr=0))
                with Image.open(work/"occupancy.png") as im:
                    wear, quiet, phase = im.convert("RGB").split()
                    pixels = im.width*im.height
                    def fraction(mask):
                        return mask.histogram()[255]/pixels
                    result.setdefault("area_fraction_10m_slab", {})[FINISH[v]] = {
                        "scar_wear_above_0.12": fraction(wear), "quiet_roughness_at_most_0.085": fraction(quiet),
                        "facies_above_0.35": fraction(phase)}
                    if v == 0:
                        # Classify large impact flanks first so their polished remnants
                        # cannot be counted twice. The middle tier is the remaining land.
                        quiet_glass = ImageChops.subtract(quiet, wear)
                        result["interest_fraction_10m_slab"] = dict(impact=fraction(wear),
                            quiet=fraction(quiet_glass), medium=1.-fraction(wear)-fraction(quiet_glass))
            render(post,"facet","720x450",dict(specimen=1,channel=5,variant=0,seed=1))
            with Image.open(work/"facet.png") as im:
                red, green, _ = im.convert("RGB").split()
                area = red.histogram()[255]
                quiet = green.histogram()[255]
                result["camera_facing_block_facet"] = dict(pixels=area, quiet_pixels=quiet,
                                                            quiet_fraction=quiet/area)
                if quiet < .5*area:
                    raise ValueError(f"Quiet glass covers {quiet/area:.1%} of the block face: {result['interest_fraction_10m_slab']}")
        else:
            post("table", json.loads((MONOLITH/"strokes.json").read_text()))
            for preset in (0,5):
                shot(f"fallback-{preset}", "288x288",dict(material_preset=preset,obsidian_variant=0))
            for v in range(3):
                shot(f"hero-{v}", "1400x1400", dict(material_preset=6,variant=v,seed=1,samples_per_pixel=32))
    (work/f"{group}.json").write_text(json.dumps(result, indent=2)+"\n")


PAPER, INK, SUB, RULE = "#eeede7", "#19201e", "#4d5b57", "#c6c9c0"
FONTS = Path("/System/Library/Fonts/Supplemental")


def font(size, serif=False):
    face = "Georgia.ttf" if serif else "Arial.ttf"
    return ImageFont.truetype(str(FONTS/face) if (FONTS/face).exists() else
                              ("DejaVuSerif.ttf" if serif else "DejaVuSans.ttf"), size)


class Sheet:
    def __init__(self, width, height, title, caption):
        self.im = Image.new("RGB", (width,height), PAPER)
        self.d = ImageDraw.Draw(self.im)
        self.y = 38
        self.d.text((42,self.y), title, font=font(62,True), fill=INK)
        self.d.text((44,122), caption, font=font(25), fill=SUB)
        self.y = 180

    def heading(self, title):
        self.d.line((42,self.y,self.im.width-42,self.y),fill=RULE,width=2)
        self.d.text((42,self.y+17), title,font=font(34,True),fill=INK)
        self.y += 76

    def row(self, images, labels, height):
        margin, gap = 42, 14
        w = (self.im.width-2*margin-gap*(len(images)-1))//len(images)
        cells = []
        for i, (im,label) in enumerate(zip(images,labels,strict=True)):
            x = margin+i*(w+gap)
            cell = ImageOps.fit(im,(w,height),method=Image.Resampling.LANCZOS)
            self.im.paste(cell,(x,self.y))
            cells.append((x,self.y,x+w,self.y+height))
            self.d.text((x+1,self.y+height+9),label,font=font(25),fill=SUB)
        self.y += height+60
        return cells

    def save(self, path):
        self.im.crop((0,0,self.im.width,self.y+10)).save(path,"WEBP",quality=95,method=6)


def compose(work, out, photo, baseline=None):
    def read(name):
        with Image.open(work/f"{name}.png") as im:
            return im.convert("RGB")
    hero = Sheet(1728,3000,"Obsidian on the Monolith",
                 "Loft Continuum  /  Three finishes in the multi-bounce HDR studio")
    portraits = [read(f"hero-{i}") for i in range(3)]
    full = hero.row(portraits,FINISH,536)
    hero.heading("Face and shoulder  ·  2.5×")
    def crop_port(p):
        return p.crop(tuple(round(v*p.width) for v in (.292,.176,.692,.576)))
    face = hero.row([crop_port(p) for p in portraits],FINISH,536)
    hero.heading("Tumbled volcanic glass")
    with Image.open(photo) as ref:
        hero.row([ref.convert("RGB"),read("specimen")],
                 ["Reference photograph","Continuum specimen  /  Film Studio"],475)
    hero_path = out/("obsidian_monolith_3way_v12.webp" if baseline else "obsidian_monolith_3way_sheet.webp")
    hero.save(hero_path)

    master = Sheet(2224,5200,"Obsidian across scales","Loft Continuum  /  Physical windows in rest-space metres")
    windows = [12,96,480,1800,10000]
    def mm(w):
        return "10 m" if w==10000 else f"{w:,} mm"
    master.heading("Multi-scale  ·  Tumbled / Fractured")
    master.row([read(f"slab-0-{w}") for w in windows],list(map(mm,windows)),260)
    master.heading("Multi-scale  ·  Obsidian Veil")
    master.row([read(f"slab-1-{w}") for w in windows],list(map(mm,windows)),260)
    master.heading("Fracture histories  ·  480 mm")
    master.row([read("slab-0-480"),read("history-2"),read("history-3")],["Seed 1","Seed 2","Seed 3"],435)
    master.heading("Anchored zoom  ·  Healed seam at the impact flank")
    zoom = [1800,480,96,24,6]
    master.row([read(f"zoom-{w}") for w in zoom],list(map(mm,zoom)),260)
    for rig, label in enumerate(["Film Studio","Grazing Rake"]):
        master.heading(f"Sphere and beveled block  ·  {label}")
        cells = master.row([read(f"studio-{v}-{rig}") for v in range(3)],FINISH,435)
        if rig == 0:
            blocks = cells
    master.heading("PBR breakdown  ·  Tumbled / Fractured")
    master.row([read(f"aov-{i}") for i in range(1,4)]+[read("studio-0-0")],
               ["Albedo","World normal","Roughness","Beauty"],326)
    master_path = out/("obsidian_continuum_master_v12.webp" if baseline else "obsidian_continuum_master_sheet.webp")
    master.save(master_path)
    paths = [hero_path,master_path]
    if baseline:
        individual = out/"individual"
        individual.mkdir(exist_ok=True)
        for portrait, name in zip(portraits,("tumbled","veil","basalt_obsidian"),strict=True):
            path = individual/f"monolith_{name}.webp"
            portrait.save(path,"WEBP",quality=95,method=6)
            paths.append(path)

        # Crop both encoded voting plates using the compositor's actual cell
        # rectangles. This keeps framing, downsampling and WebP generation equal.
        pair = Sheet(2278,3200,"Obsidian finish comparison",
                     "Loft Continuum  /  Matched camera, lighting and exposure")
        labels = ["Veil  /  v1.1","Veil  /  v1.2","Basalt–Obsidian  /  v1.1","Basalt–Obsidian  /  v1.2"]
        for heading,boxes,previous,current in [
            ("Monolith",full,"monolith_3way",hero_path),
            ("Face and shoulder  ·  2.5×",face,"monolith_3way",hero_path),
            ("Beveled block  ·  Film Studio",blocks,"master_sheet",master_path),
        ]:
            pair.heading(heading)
            images = []
            with Image.open(baseline/f"continuum_obsidian_v11_{previous}.webp") as old, Image.open(current) as new:
                if old.size != new.size:
                    raise ValueError(f"Plate dimensions differ: {old.size} and {new.size}")
                for x,y,right,bottom in boxes[1:]:
                    if previous=="master_sheet":
                        # Anchor the square on the table so the block keeps its contact shadow.
                        x += round(.495*(right-x))
                        y = bottom-(right-x)
                    images.extend(im.crop((x,y,right,bottom)) for im in (old,new))
            pair.row(images,labels,536)
        path = out/"obsidian_v11_vs_v12_pairwise.webp"
        pair.save(path)
        paths.append(path)
    return paths


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference",required=True,type=Path)
    parser.add_argument("--baseline",type=Path,help="directory with the archived v1.1 voting sheets; emit the v1.2 pairwise set")
    parser.add_argument("--out",required=True,type=Path)
    parser.add_argument("--shared",action="store_true",help="request a bounded 50% visual capture")
    parser.add_argument("--work",type=Path,help="retain lossless frames and native timestamps")
    parser.add_argument("--batch",choices=("studio","monolith"),help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.batch:
        batch(args.work,args.batch)
        return
    out = args.out.resolve()
    out.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory(prefix="continuum-obsidian-") as tmp:
        work = args.work.resolve() if args.work else Path(tmp)
        work.mkdir(parents=True,exist_ok=True)
        checks = {}
        for source in [ROOT/"stdlib/materials/continuum_obsidian.loft",HERE/"main.loft",MONOLITH/"main.loft"]:
            checks[str(source.relative_to(ROOT))] = subprocess.check_output([LOFT,"check",source],text=True)
        layout = json.loads(subprocess.check_output([TOOLS,"inspect",HERE/"main.loft","--json"]))
        tables = layout["gpu_tables"]
        metrics = dict(loft_check=checks,tables=tables,
                       persistent_bytes=sum(row["capacity"]*row["stride_bytes"] for row in tables))
        if args.baseline:
            metrics["baseline_sheets_sha256"] = {
                name: hashlib.sha256((args.baseline/name).read_bytes()).hexdigest()
                for name in ("continuum_obsidian_v11_monolith_3way.webp","continuum_obsidian_v11_master_sheet.webp")
            }
        for group in ("studio","monolith"):
            gate = ["--gpu-burst","--gpu-util","50","--max-minutes","5","Obsidian visual capture"] if args.shared else ["--gpu"]
            subprocess.run(["agent-build",*gate,"--max-wait","10","--",sys.executable,__file__,
                            *sys.argv[1:],"--batch",group,"--work",work],check=True,
                           env=dict(os.environ, WGPU_BACKEND="metal",
                                    **({"AGENT_BUILD_MIN_FREE_PCT":"20"} if args.shared else {})))
            metrics[group] = json.loads((work/f"{group}.json").read_text())
        paths = compose(work,out,args.reference,args.baseline)
        metrics["nonfinite_hdr_pixels"] = sum(sum(metrics[g]["nonfinite_hdr_pixels"].values())
                                               for g in ("studio","monolith"))
        metrics["audited_hdr_pixels"] = 0
        for group in ("studio","monolith"):
            for name in metrics[group]["nonfinite_hdr_pixels"]:
                width, height = map(int,metrics[group]["frames"][name]["size"].split("x"))
                metrics["audited_hdr_pixels"] += width*height
        metrics["sheets"] = {}
        for path in paths:
            name = str(path.relative_to(out))
            with Image.open(path) as sheet:
                metrics["sheets"][name] = dict(size=sheet.size,sha256=hashlib.sha256(path.read_bytes()).hexdigest())
        (out/"metrics.json").write_text(json.dumps(metrics,indent=2)+"\n")


if __name__=="__main__":
    main()
