"""From repository root under agent-build --gpu-share. Keep diagnostic PNGs lossless."""

import os
import subprocess
import sys
from pathlib import Path

out = Path("out/optics_library")
out.mkdir(parents=True, exist_ok=True)
loft = os.getenv("LOFT", str(Path.home() / "git/loft/target/lab/loft"))
scenes = Path("scenes/optics_library")


def render(scene, name, size, *flags):
    subprocess.run(
        [loft, "render", scene, "--size", size, "--out", out / (name + ".png"), *flags], check=True
    )


def plate(name, size, spp):
    path = scenes / (name + ".loft")
    text = path.read_text().replace("SAMPLES: 16u", f"SAMPLES: {spp}u")
    for side in ("a", "b"):
        data = text
        if side == "a":
            for key in ["DISPERSION_ON", "REFRACT_ON"]:
                data = data.replace(key + ": 1u", key + ": 0u")
            data = data.replace("AA_STRENGTH: 1.0", "AA_STRENGTH: 0.0").replace(
                "FROST_DENSITY: 2.5", "FROST_DENSITY: 0.0"
            )
            for fn in ["render_serenity_optics", "render_metal_edges"]:
                data = data.replace(fn + ",", fn + "_control,")
            if name != "prism_lens":
                data = (
                    data.replace("gain: 0.42", "gain: 0.0")
                    .replace("gain: 0.22", "gain: 0.0")
                    .replace("gain: 0.18", "gain: 0.0")
                )
            data = data.replace("light_wrap_gain: 0.25", "light_wrap_gain: 0.0")
        variant = out / (name + "-" + side + ".loft")
        variant.write_text(data.replace('use wgsl "', 'use wgsl "../../scenes/optics_library/'))
        render(variant, variant.stem, size)
        if name == "glass_pane_raster" and side == "b":
            dark = out / "dark-rod.loft"
            dark.write_text(variant.read_text().replace("vertices: 48,", "vertices: 48, ROD_GAIN: 0.0,"))
            render(dark, "dark-rod", size)
        if name == "light_wrap_oracle":
            render(variant, variant.stem + "-unfused", size, "--no-fuse")
            if side == "a":
                legacy = out / "legacy.loft"
                legacy.write_text(
                    variant.read_text()
                    .replace(
                        "use stdlib::post::light_wrap::{light_wrap_linear, post_pipeline_fused_wrap_linear}",
                        "use stdlib::post::light_wrap::{light_wrap_linear}\nuse stdlib::post::pipeline_fused::{post_pipeline_fused}",
                    )
                    .replace("post_pipeline_fused_wrap_linear(", "post_pipeline_fused(")
                    .replace("    Guide,\n    exposure", "    exposure")
                    .replace(
                        "    light_wrap_gain: 0.0,\n    wrap_depth_thresh: 0.12,\n    wrap_thresh: 0.15,\n",
                        "",
                    )
                )
                render(legacy, "legacy", size)


if __name__ == "__main__":
    for name in sys.argv[1:]:
        if name == "furnace":
            render("tools/loft-verify/optics/furnace.loft", name, "32x36")
        elif name == "smoke":
            for mode in ("fused", "unfused"):
                render(
                    "scenes/smoke_fuse_post.loft",
                    mode,
                    "385x217",
                    *(["--no-fuse"] if mode == "unfused" else []),
                )
        else:
            plate(name, os.getenv("SIZE", "960x540"), int(os.getenv("SPP", "48")))
