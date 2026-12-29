"""Create the offline inputs for spurt_rtx_runner.py, without running any jobs.

uv run --offline --with numpy tests/heads_wave1_fixtures/generate_wave1_manifest.py
uv run --offline --with numpy --with pillow tests/heads_wave1_fixtures/generate_wave1_manifest.py --check-rgba PATH_TO_RENDER_DIRECTORY
"""

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scenes/head_hero_v2"))
from bake_bare_clay_5archetypes import ABI, OUTPUT, ROOT, SUBJECTS, bake, digest, require


def jobs(phase=False):
    def shot(s, name, *, clay=0, angle=0, yaw=0, crop=0, expr=0, profile=False):
        subject, age = SUBJECTS[s]
        label = f"s{s}_{name}"
        # PNGs here are lossless diff inputs only. They are never bound as textures.
        params = dict(age=age, angle=angle, clay=clay, closeup=crop, expr=expr,
                      rig=int(clay), style=0, subject=s, tier_mode=1, yaw_offset=yaw)
        return dict(id=label, kind="repeat_render", subject=subject, angle=name, out=label+".png",
                    set=[f"{k}={v}" for k, v in params.items()], also_profile=profile)

    for s in range(5):
        for yaw in (0, 35, 75):
            yield shot(s, f"clay_{yaw}", clay=1, yaw=yaw)
        if not phase:
            yield shot(s, "clay_expression", clay=1, yaw=20, expr=1)
    for s in range(5):
        for angle, name in enumerate(("front", "three_quarter", "profile", "low_rim")):
            yield shot(s, name, angle=angle, profile=True)
        for crop, name in enumerate(("eye", "hairline", "oral"), 1):
            yield shot(s, name, crop=crop, expr=int(phase and crop==3))
        if phase:
            yield shot(s, "skin", crop=4)
        else:
            yield shot(s, "oral_expression", crop=3, expr=1)


def check_rgba(directory, phase=False):
    from PIL import Image

    def pixels(path):
        with Image.open(path) as image:
            require(image.size == (1024, 1024), f"wrong size: {path}")
            return image.convert("RGBA").tobytes()

    hashes = {}
    for job in jobs(phase):
        path = directory / job["out"]
        raw = pixels(path)
        other = pixels(path.with_name(path.stem+"_repeat.png"))
        checksum = digest(raw)
        require(checksum == digest(other), f"RGBA mismatch: {path}")
        if "clay=1" in job["set"]:
            require(raw[::4] == raw[1::4] == raw[2::4], f"non-neutral clay: {path}")
            require(min(raw[::4]) < max(raw[::4]), f"empty clay plate: {path}")
        require(checksum not in hashes.values(), f"duplicate view or inactive control: {path}")
        hashes[job["id"]] = checksum
    print(json.dumps(hashes, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=ROOT)
    parser.add_argument("--check-rgba", type=Path, metavar="DIRECTORY")
    parser.add_argument("--phase1", action="store_true", help="55 native Phase 1 reference views")
    args = parser.parse_args()
    if args.check_rgba:
        check_rgba(args.check_rgba, args.phase1)
        return
    report = bake(args.asset_root)
    wave = "p1" if args.phase1 else "w1"
    doc = dict(tag="heads_"+wave, subject_abi_version=ABI, geometry=report,
               table_dirs=["out/expedition_8h_heads/tables"],
               defaults=dict(scene="scenes/head_hero_v2/main.loft", size="1024x1024",
                             variant="det-only", precision="f32", samples=1, time=0,
                             repeatability=True, warmup=30, frames=60, timeout_s=900),
               jobs=list(jobs(args.phase1)))
    path = OUTPUT / f"manifest_{wave}.json"
    path.write_text(json.dumps(doc, indent=2, allow_nan=False)+"\n")
    print(f"{path} ({len(doc['jobs'])} jobs, Tier 1 minimum {report['frontal_no_ears']['minimum_mm']:.4f} mm)")


if __name__ == "__main__":
    main()
