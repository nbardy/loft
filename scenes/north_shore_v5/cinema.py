"""Capture one persistent Loft exposure and run the project's OIDN HDR filter.

uv run --with pillow --with numpy scenes/north_shore_v5/cinema.py WORK --spp 16
Set PATH to include oidnDenoise. Use --crop for the native reference window.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import numpy as np
from PIL import Image, ImageCms

SCENE = Path(__file__).resolve().parent
DEFAULT_BIN = Path.home() / "git/_wt/loft-v1-rc/target/lab/loft-tools"


def capture(work, binary, size, spp, batch, crop):
    steps = []

    def frame(name, samples, plane):
        steps.append(dict(id=name, tool="render", after=[steps[-1]["id"]] if steps else [],
                          args=dict(size=size, t=0, out="exposure.png" if samples else f"{name}.png", live=dict(
                              studio_batch=samples, aov_plane=plane, crop_window=int(crop)))))

    for offset in range(0, spp, batch):
        frame(f"sample_{offset:03}", min(batch, spp-offset), 0)
    for plane in range(1, 8):
        frame(f"plane_{plane}", 0, plane)
    graph = work / "capture.json"
    graph.write_text(json.dumps(dict(scene=str(SCENE / "main_4k.loft"), out_dir=str(work), steps=steps)))
    with (work / "capture.log").open("w") as log:
        subprocess.run([binary, "run", graph], stdout=log, check=True)


def write_pfm(path, rgb):
    h, w, _ = rgb.shape
    with path.open("wb") as f:
        f.write(f"PF\n{w} {h}\n-1.0\n".encode())
        np.asarray(rgb[::-1], dtype="<f4").tofile(f)


def read_pfm(path):
    with path.open("rb") as f:
        assert f.readline().strip() == b"PF"
        w, h = map(int, f.readline().split())
        scale = float(f.readline())
        return (np.fromfile(f, dtype="<f4" if scale < 0 else ">f4")
                .reshape(h, w, 3)[::-1] * abs(scale))


def extract(work, pfm_dir):
    for k, name in enumerate(("beauty", "albedo", "normal")):
        lo, hi = [np.asarray(Image.open(work / f"plane_{j}.png").convert("RGB"),
                             dtype=np.uint16) for j in (2*k+1, 2*k+2)]
        aov = (lo | (hi << 8)).view(np.float16).astype(np.float32)
        if not np.isfinite(aov).all() or np.max(aov) == 0:
            raise ValueError(f"Invalid {name} samples")
        if name == "normal" and np.max(np.abs(aov)) > 1.001:
            raise ValueError("Normal readback exceeds unit length")
        write_pfm(pfm_dir / f"{name}.pfm", aov)


def display(c):
    # Same linear AgX, saturation and print density as film.loft. Apply the
    # display transfer once, after OIDN has finished in scene-linear radiance.
    inset = np.array([[.842479,.042328,.042375],[.078433,.878468,.078434],
                      [.079223,.079166,.879142]], dtype=np.float32)
    outset = np.array([[1.196880,-.052897,-.052971],[-.098020,1.151904,-.098042],
                       [-.099030,-.098961,1.151073]], dtype=np.float32)
    x = np.clip((np.log2(np.maximum(c*1.76 @ inset, 1e-8))+12.47393)/16.5, 0, 1)
    y = (((((15.5*x-40.14)*x+31.96)*x-6.868)*x+.4298)*x+.1191)*x-.00232
    rgb = np.clip(np.maximum(y @ outset, 0)**2.2, 0, 1)
    lum = (rgb @ np.array([.2126,.7152,.0722], dtype=np.float32))[...,None]
    density = np.maximum(.00001, lum)**.113
    t = np.clip((lum*density-.018)/.170, 0, 1)
    toe = .64+.38*t*t*(3-2*t)
    rgb = np.clip((lum+(rgb-lum)*1.05)*density*toe, 0, 1)
    srgb = np.where(rgb <= .0031308, 12.92*rgb, 1.055*rgb**(1/2.4)-.055)
    return Image.fromarray(np.round(srgb*255).astype(np.uint8))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("work", type=Path)
    p.add_argument("--loft-tools", type=Path, default=DEFAULT_BIN)
    p.add_argument("--spp", type=int, default=16)
    p.add_argument("--batch", type=int, default=2)
    p.add_argument("--size", default="2560x1440")
    p.add_argument("--crop", action="store_true")
    p.add_argument("--png", action="store_true", help="Save denoised.png instead of default denoised.webp (q95)")
    p.add_argument("--keep-intermediates", action="store_true", help="Keep raw plane_*.png and *.pfm OIDN buffers")
    args = p.parse_args()
    if not 1 <= args.batch <= 32 or not 1 <= args.spp <= 256:
        p.error("batch must be 1..32 and spp 1..256 (Sobol sequence length)")
    if shutil.which("oidnDenoise") is None:
        p.error("Place oidnDenoise on PATH for the guided HDR pass")
    work = args.work.resolve()
    work.mkdir(exist_ok=True, parents=True)
    size = "1200x1200" if args.crop else args.size
    try:
        w, h = map(int, size.split("x"))
        if min(w, h) <= 0 or w*h > 8294400:
            raise ValueError
    except ValueError:
        p.error("size must be WxH with at most 8,294,400 film pixels")
    start = time.monotonic()
    capture(work, args.loft_tools, size, args.spp, args.batch, args.crop)
    captured = time.monotonic()
    try:
        # Verify the GPU accumulator itself, including pixels outside the focal crop.
        counts = np.asarray(Image.open(work / "plane_7.png").convert("RGB"), dtype=np.uint16)
        observed = counts[...,0] | (counts[...,1] << 8)
        if not np.all(observed == args.spp):
            raise ValueError(f"Expected {args.spp} spp, got {np.unique(observed)}")
        with tempfile.TemporaryDirectory(prefix="oidn_") as tmp:
            pfm_dir = work if args.keep_intermediates else Path(tmp)
            extract(work, pfm_dir)
            subprocess.run([sys.executable, SCENE.parents[1] / "tools/loft-verify/oidn_denoise.py",
                            *(pfm_dir / f"{n}.pfm" for n in ("beauty","albedo","normal","denoised"))], check=True)
            final = display(read_pfm(pfm_dir / "denoised.pfm"))
    finally:
        if not args.keep_intermediates:
            for j in range(1, 8):
                (work / f"plane_{j}.png").unlink(missing_ok=True)
            (work / "exposure.png").unlink(missing_ok=True)
    icc = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    if args.png:
        final.save(work / "denoised.png", icc_profile=icc)
    else:
        final.save(work / "denoised.webp", quality=95, icc_profile=icc)
    elapsed = time.monotonic()-start
    (work / "timing.json").write_text(json.dumps(dict(width=w, height=h, spp=int(observed.min()),
        capture_seconds=captured-start, total_seconds=elapsed, guided_oidn=True), indent=2))
    print(f"{size}, {args.spp} spp; capture {captured-start:.2f}s, total {time.monotonic()-start:.2f}s")


if __name__ == "__main__":
    main()
