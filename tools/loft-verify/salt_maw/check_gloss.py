# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Does a material gain or lose visible gloss when its texel footprint grows fourfold?"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

from sweep import post, warm


def sample(port, target, live, w, h):
    request = dict(out=target.name, live=live, size=f"{w}x{h}")
    result = post(port, "/render", request)
    if result["status"] != "ok" or result["metrics"]["warnings"]:
        raise RuntimeError(result)
    rgb = np.asarray(Image.open(target).convert("RGB")).astype("u4")
    value = ((rgb[..., 0] << 24) | (rgb[..., 1] << 16) | (rgb[..., 2] << 8)).view("f4")
    if value.shape != (h,w) or not np.isfinite(value).all() or value.min() < 0 or value.max() <= 0:
        raise ValueError(f"Invalid direct lobe in {target}")
    return value.astype(float)


def audit(folder, breaks):
    folder.mkdir(parents=True, exist_ok=True)
    plan = dict(detail=1, seed=19, flat=1, wet_sand=-1, crust=0, glaze=.78,
                scour=.97, carapace=.68, splits=1.51, papillae=.91, veins=.786,
                creases=.863, saliva=.94, cuticle_detail=1, fiber_breaks=breaks, channel=9)
    values = {}
    with warm(folder, "scenes/salt_maw/studio.loft", "1200x800") as port:
        for name, kind, m in (("hide", 0, -18.77), ("rim", 2, 9.88), ("lining", 1, 14.62)):
            for width in (1800, 6400):
                for light, rig in (("soft", 2), ("rake", 3)):
                    key = f"{name}-{width}-{light}"
                    case = plan | dict(specimen=kind, chart_m=m, width_mm=width, rig=rig)
                    x = sample(port, folder/f"{key}-large.png", case, 1200, 800)
                    y = sample(port, folder/f"{key}-small.png", case, 300, 200)
                    target = x.reshape(200, 4, 300, 4).mean(axis=(1,3))
                    values[key] = dict(reference=float(x.mean()), small=float(y.mean()),
                                       relative=float(y.mean()/x.mean()-1),
                                       rmse_over_rms=float(np.sqrt(((target-y)**2).mean()/(target**2).mean())))
                    print(key, '{relative:+.2%} {rmse_over_rms:.3f}'.format(**values[key]), flush=True)
    (folder/"gloss.json").write_text(json.dumps(values, indent=2)+"\n")
    return values


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--breaks", type=float, default=0, help="Strength of tapered fibres in the material")
    args = p.parse_args()
    audit(args.folder, args.breaks)
