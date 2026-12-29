"""Generate only the local input tables and the paired RTX still jobs.

From the checkout root, run with --asset-root pointing to the GNM checkout.
The runner consumes out/expedition_8h_heads/manifest_lurtz.json directly.
"""
import argparse
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from bake_lurtz_tables import ROOT, TABLES, bake


def jobs():
    def shot(name, *, clay=0, yaw=0, pitch=0, crop=0, light=0, snarl=.74, native=False):
        params = dict(clay=clay, closeup=crop, light_mode=light, pitch=pitch, snarl=snarl, yaw=yaw)
        # The timing contract is 1024 square. Native detail pairs use
        # their own raster size and never enter the timing population.
        detail = native or crop != 0
        return dict(id=name, kind="repeat_render", subject="lurtz", angle=name,
                    out=name+".png", set=[f"{k}={v}" for k, v in params.items()],
                    size="4096x4096" if detail else "1024x1024", also_profile=not detail)

    for prefix, clay in (("clay", 1), ("daylight", 0)):
        for suffix, yaw in (("front", 0), ("45", 45), ("profile", 90)):
            # Isolate brow tension from the open mouth in frontal clay.
            yield shot(prefix+"_"+suffix, clay=clay, yaw=yaw, snarl=0 if clay and yaw == 0 else .74)
    yield shot("daylight_match_00m06s", yaw=15, pitch=-9, snarl=.82)
    yield shot("firelight_whitehand", light=1, yaw=-8, snarl=.38)
    yield shot("forest_shade_front", light=2, snarl=.55)
    yield shot("daylight_low_rim", pitch=-15, yaw=-24, snarl=1)
    yield shot("clay_low_rim", clay=1, pitch=-15, yaw=-24, snarl=1)
    yield shot("daylight_front_4k", native=True)
    yield shot("macro_snarl_lips_teeth", crop=1, pitch=-6, yaw=8, snarl=1)
    yield shot("macro_eye_brow_paint", crop=2, yaw=12)
    yield shot("macro_4k_hide_detail", crop=3, yaw=32)
    yield shot("macro_white_hand", crop=4, yaw=-8, light=1, snarl=.38)
    yield shot("macro_dreadlocks", crop=5, yaw=63)
    yield shot("macro_shoulder_armor", crop=6, yaw=23, pitch=14)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=ROOT)
    report = bake(parser.parse_args().asset_root)
    doc = dict(tag="lurtz_c5", geometry=report, table_dirs=[TABLES.relative_to(ROOT).as_posix()],
               defaults=dict(scene="scenes/lurtz_hero/main.loft", size="1024x1024",
                             variant="det-only", precision="f32", samples=1, time=0,
                             repeatability=True, warmup=30, frames=60, timeout_s=900),
               jobs=list(jobs()))
    path = ROOT / "out/expedition_8h_heads/manifest_lurtz.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, indent=2, allow_nan=False)+"\n")
    profiles = sum(j["also_profile"] for j in doc["jobs"])
    print(f"{path} ({len(doc['jobs'])} pairs, {profiles} profiles, {report['compressed_bytes']} compressed bytes)")


if __name__ == "__main__":
    main()
