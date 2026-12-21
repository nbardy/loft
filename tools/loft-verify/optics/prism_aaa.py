"""Launch under agent-build --gpu-burst from the workspace root with uv run --with pillow."""
import argparse
import json
import math
import struct
import subprocess
from pathlib import Path

from PIL import Image

root = Path.home() / "git/loft"
loft = root / "target/lab/loft"
gallery = root / "out/optics_library_aaa"
scratch = Path("out/optics_aaa")
scene = Path("scenes/optics_aaa/prism")
gallery.mkdir(parents=True, exist_ok=True)
scratch.mkdir(parents=True, exist_ok=True)


def render(name, source, size):
    job = scratch / f"prism-{name}.loft"
    png = job.with_suffix(".png")
    job.write_text(source.replace('"spectrometer.wgsl"', f'"../../{scene}/spectrometer.wgsl"'))
    subprocess.run([loft, "render", job, "--size", size, "--out", png], check=True)
    return png


def fresnel(n1, n2, a, b):
    u, v = math.cos(a), math.cos(b)
    return 0.5 * (((n1*u-n2*v)/(n1*u+n2*v))**2 + ((n2*u-n1*v)/(n2*u+n1*v))**2)


def predicted_flux(nm):
    # Independent double precision integral over the slit height. No
    # dependence on the shader's accepted count, fixed-point scale or tent.
    n = 1.7847 + .7847/(25.76*1.909624625)*((1000/nm)**2-2.896629136)
    a = math.pi/3
    r = math.asin(math.sin(a)/n)
    b = a-r
    delta = math.asin(n*math.sin(b))
    energy = (1-fresnel(1,n,a,r))*(1-fresnel(n,1,b,delta))
    x = 2569.244/nm
    energy *= (x/4.965114)**5*142.3249/math.expm1(x)
    k = .00042 * math.sqrt(3)/math.cos(b)
    return energy * math.exp(-10*k)*math.sinh(k/2)/(k/2)


def measure():
    src = (scene / "measure.loft").read_text()
    results = []
    for nm, expected in [(450,82.4),(532,97.1),(650,108.3),(1,None),(2,None)]:
        img = Image.open(render(nm, src.replace("450u", f"{nm}u"), "32x512"))
        histogram = []
        for y in range(512):
            word = sum((img.getpixel((x,y))[0] > 127) << x for x in range(32))
            histogram.append(struct.unpack("<f", word.to_bytes(4, "little"))[0])
        total = sum(histogram)
        if nm == 2:
            assert total == 0
            continue
        x = [40+(i+.5)*80/512 for i in range(512)]
        center = sum(a*b for a,b in zip(x,histogram))/total
        sigma = math.sqrt(sum((a-center)**2*b for a,b in zip(x,histogram))/total)
        if nm == 1:
            assert sigma < 1, sigma
            fixed = sigma
            continue
        accepted = predicted_flux(nm)
        deposited = total/2**21
        err = abs(deposited/accepted-1)
        print(nm, center, accepted, deposited, err, flush=True)
        assert abs(center-expected) <= 1 and err <= .01
        results.append(dict(nm=nm, expected=expected, center=center, accepted=accepted,
                            deposited=deposited, error=err))
    (gallery/"prism.json").write_text(json.dumps(dict(rows=results, fixed_sigma=fixed,
                                                      closed_flux=total), indent=2)+"\n")


modes = ["aaa","caustic","reflection","transmission","indirect","fast","fixed"]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("modes", nargs="+", choices=modes+["measure"])
parser.add_argument("--size", default="1728x1296")
parser.add_argument("--spp", type=int, default=96)
args = parser.parse_args()
for name in args.modes:
    if name == "measure":
        measure()
        continue
    src = (scene / "main.loft").read_text()
    spp = 4 if name == "fast" else args.spp
    mode = modes.index(name) if name in modes[1:5] else 0
    src = src.replace("SPP: 96u", f"SPP: {spp}u").replace("MODE: 0u",f"MODE: {mode}u")
    if name == "fixed":
        src = src.replace("MONO: 0u","MONO: 1u")
    png = render(name, src, args.size)
    subprocess.run(["cwebp","-quiet","-q","95",png,"-o",gallery/f"prism-{name}.webp"],check=True)
