#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow"]
# ///
"""Capture with tools/gpu_lock.sh and --loft PATH. Omit --loft to score saved PNGs."""
import argparse
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image

SCENE = Path(__file__).resolve().parents[2] / "scenes/fern_bank/main.loft"
W, H = 960, 540
COMMON = dict(subject=5, form=3, finish=3, growth=4, seed=17, water_y=0, season_s=0, fill=-1,
              stop=0, sun_yaw=-93, sun_pitch=75, sun_power=1, directionality=1, channel=0,
              leaf_light=1, surface_waves=1, shoal=1, silt=1, openings=1, bounce=1, sky=1.382,
              air=1, relief=1, aperture_mm=0, cuticle=1, moss_fibre=1)
BANK = dict(COMMON, width=12.55271, yaw=2.802, pitch=-2.671, focal_mm=22.341,
            aim_x=.3546, aim_y=1.87502, aim_z=-3.32123)
SWIM = dict(COMMON, width=5.382, yaw=5.4, pitch=-47.5, focal_mm=20,
            aim_x=.0299, aim_y=2.02446, aim_z=-2.17105)
LEAF = dict(BANK, channel=18)
SHORE = dict(COMMON, width=8.352, yaw=2.89, pitch=-6.42, focal_mm=20,
             aim_x=-.13448, aim_y=1.25483, aim_z=-5.34004, sun_yaw=-56,
             sun_pitch=72.84, sky=1.32, air=1.332, openings=1.181,
             season_s=8.4475, aperture_mm=4.8, channel=16)
SHOTS = {
    "filter/master": BANK, "filter/opaque": dict(BANK, leaf_light=0),
    "filter/through": LEAF, "filter/zero": dict(LEAF, leaf_light=0),
    "filter/none": dict(LEAF, sun_power=0), "filter/bare": dict(LEAF, growth=0),
    "filter/restored": BANK, "shore/ids": SHORE,
    "shafts/tir": dict(SWIM, channel=19, surface_waves=0),
    "shafts/moving": dict(SWIM, channel=19),
    "shafts/hemisphere": dict(SWIM, channel=20), "shafts/reflection": dict(SWIM, channel=17),
}


def capture(loft, out):
    for shot, controls in SHOTS.items():
        png = out / (shot+".png")
        png.parent.mkdir(parents=True, exist_ok=True)
        live = [arg for k,v in controls.items() for arg in ("--live", f"{k}={v}")]
        size = "1536x864" if shot == "shore/ids" else f"{W}x{H}"
        subprocess.run([loft, "render", SCENE, "--size", size, "--time", "0",
                        "--samples", "1", "--out", png, *live], check=True)


def read(folder, name, size=(W,H)):
    path = folder / (name+".png")
    with Image.open(path, formats=["PNG"]) as image:
        if image.size != size or image.mode not in ("RGB", "RGBA"):
            raise SystemExit(f"Expected {size} RGB or RGBA at {path}")
        return np.asarray(image.convert("RGB"))


def require(ok, message):
    if not ok:
        raise SystemExit("FAIL  "+message)


def shoreline(folder):
    # Divergent underwater lighting used to clear the position and flat ID
    # in 52 fragments of this view. The surface still had a finite colour.
    image = read(folder, "ids", (1536,864))
    tag = image[...,0]
    hit = image[...,1:].any(axis=2)
    missing = np.count_nonzero(hit & (tag == 0))
    fallen = np.count_nonzero((tag == 215) & hit)
    print(f"Shoreline {hit.sum()} hits, {fallen} wet or floating leaf pixels, {missing} missing IDs")
    require(hit.mean() > .9 and fallen > 100, "shoreline probe lacks visible leaf area")
    require(missing == 0, "nonzero range has no material ID")


def filtered(folder):
    for name in ("zero", "none", "bare"):
        count = np.count_nonzero(read(folder, name))
        print(f"{name} nonzero channels {count}")
        require(count == 0, name+" must be black")
    master = read(folder, "master")
    require(np.array_equal(master, read(folder, "restored")), "restored RGB differs from master")
    # The display curve is applied to each output. Compare in display
    # codes without assuming that channel 18 adds linearly to the beauty.
    delta = master.astype(np.float64)-read(folder, "opaque")
    through = read(folder, "through")
    coverage = np.mean(through.any(axis=2))
    rms = np.sqrt(np.mean(delta**2))
    gain = delta.mean(axis=(0,1))
    print(f"Restored RGB exact. Through coverage {coverage:.3%}, mean RGB {through.mean((0,1)).round(3)}")
    print(f"Master minus opaque RGB {gain.round(3)}, RMS {rms:.3f} codes")
    print("Luma change p01/50/99", np.percentile(delta @ [.2126,.7152,.0722], [1,50,99]).round(3))
    require(.02 < coverage < .8, "missing or frame-wide transmitted light")
    require(rms > .25 and gain[1] > max(0., gain[0], gain[2]), "missing green shift in beauty")


def interface(folder):
    flat, moving = read(folder, "tir"), read(folder, "moving")
    valid, observed = flat[...,2] > 127, flat[...,0] > 127
    wet, waves = moving[...,2] > 127, moving[...,0] > 127
    require(np.mean(valid & wet) > .95, "insufficient common water interface")
    # A pinhole with a 36 mm horizontal sensor. Yaw cancels against
    # the vertical normal, leaving only pitch and pixel-centre offsets.
    scale = 36 / (W*SWIM["focal_mm"])
    u = (np.arange(W)+.5-W/2)*scale
    v = (H/2-np.arange(H)[:,None]-.5)*scale
    pitch = np.deg2rad(SWIM["pitch"])
    c = (np.cos(pitch)*v-np.sin(pitch))/np.sqrt(1+u*u+v*v)
    eta = 1.333
    angle, critical = np.rad2deg(np.arccos(c)), np.rad2deg(np.arcsin(1/eta))
    mismatch = np.count_nonzero(valid & (observed != (angle >= critical)))
    print(f"Flat interface {valid.sum()} rays, critical {critical:.6f}°, TIR mismatches {mismatch}")
    require(mismatch == 0, "flat total internal reflection mask")
    print(f"Last transmitted {angle[valid & ~observed].max():.6f}°, first TIR {angle[valid & observed].min():.6f}°")
    t = np.sqrt(np.maximum(0., 1-eta**2*(1-c*c)))
    rs, rp = (eta*c-t)/(eta*c+t), (c-eta*t)/(c+eta*t)
    f = .5*(rs**2+rp**2)
    encoded = np.rint(255*np.where(f < .0031308, 12.92*f, 1.055*f**(1/2.4)-.055))
    error = np.abs(encoded-flat[...,1])[valid]
    motion = np.mean(valid & wet & (observed != waves))
    print(f"Fresnel max {error.max():g}, RMS {np.sqrt(np.mean(error**2)):.4f} codes. Mask change {motion:.3%}")
    require(error.max() <= 1, "water-to-air Fresnel exceeds one sRGB code")
    require(.005 < motion < .10, "waves should move the TIR boundary locally")

    for name, expected, clear in (("hemisphere", wet & ~waves, 0), ("reflection", wet, 1)):
        image = read(folder, name)
        mask = image[...,2] > 127
        require(np.array_equal(mask, expected), name+" query mask disagrees with wave Fresnel")
        hit = mask & (image[...,clear] < 15)
        require(hit.any(), name+" has no geometry")
        s = image[...,1-clear][hit]/255.
        residual = np.where(s < .04045, s/12.92, ((s+.055)/1.055)**2.4)
        print(f"{name} {mask.sum()} queries, geometry {hit.sum()/mask.sum():.2%}, "
              f"radial residual p50/90/95/99 {np.percentile(residual,[50,90,95,99]).round(5)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loft", type=Path, help="prebuilt render CLI, omit for offline scoring")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if args.loft:
        capture(args.loft, args.out)
    filtered(args.out / "filter")
    interface(args.out / "shafts")
    shoreline(args.out / "shore")
