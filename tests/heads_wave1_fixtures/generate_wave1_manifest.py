"""Create the offline inputs for spurt_rtx_runner.py, without running any jobs.

uv run --offline --with numpy tests/heads_wave1_fixtures/generate_wave1_manifest.py --cycle1
uv run --offline --with numpy --with pillow tests/heads_wave1_fixtures/generate_wave1_manifest.py --cycle1 --check-rgba PATH_TO_RENDER_DIRECTORY
Append --require-4080s to verify all 20 GPU timings against the Super target.
"""

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scenes/head_hero_v2"))
from bake_bare_clay_5archetypes import ABI, OUTPUT, ROOT, SUBJECTS, bake, digest, require


def jobs(phase=False, cycle=False):
    def shot(s, name, *, clay=0, angle=0, yaw=0, crop=0, expr=0, profile=False, tier=1, raw=False, audit=0):
        subject, age = SUBJECTS[s]
        label = f"s{s}_{name}"
        # PNGs here are lossless diff inputs only. They are never bound as textures.
        params = dict(age=age, angle=angle, audit=audit, clay=clay, closeup=crop, expr=expr,
                      grain=0 if raw or audit else .85, rig=int(clay), style=0, subject=s,
                      tier_mode=tier, unsharp=0 if raw or audit else .26, yaw_offset=yaw)
        return dict(id=label, kind="repeat_render", subject=subject, angle=name, out=label+".png",
                    set=[f"{k}={v}" for k, v in params.items()], also_profile=profile)

    phase = phase or cycle
    for s in range(5):
        for yaw in (0, 35, 75):
            yield shot(s, f"clay_{yaw}", clay=1, yaw=yaw)
        if not phase:
            yield shot(s, "clay_expression", clay=1, yaw=20, expr=1)
    # The shared lens starts at 22° and 82°. Test the actual 45°
    # and 90° silhouettes without changing other lens consumers.
    views = (("front", 0), ("three_quarter", 23), ("profile", 8), ("low_rim", 0))
    for s in range(5):
        for angle, (name, yaw) in enumerate(views):
            yield shot(s, name, angle=angle, yaw=yaw, profile=True)
        for crop, name in enumerate(("eye", "hairline", "oral"), 1):
            yield shot(s, name, crop=crop, expr=int(phase and crop==3))
        if phase:
            yield shot(s, "skin", crop=4)
        else:
            yield shot(s, "oral_expression", crop=3, expr=1)
    if not phase:
        for s in range(5):
            yield shot(s, "groom", audit=3)
    if not cycle:
        return
    for s in range(5):
        for crop, name in enumerate(("front", "eye", "hairline", "oral", "skin")):
            yield shot(s, "raw_"+name, crop=crop, expr=int(crop==3), raw=True)
        for yaw in (0, 35, 75):
            yield shot(s, f"coarse_{yaw}", clay=1, tier=0, yaw=yaw)
        for tier in (0, 1):
            yield shot(s, f"expression_{tier}", clay=1, tier=tier, yaw=20, expr=1)
            yield shot(s, f"normals_{tier}", clay=1, tier=tier, audit=4)
            for step in range(3):
                yield shot(s, f"posed_{tier}_{step}", clay=1, tier=tier, expr=.5*step, audit=5)
        yield shot(s, "groom", audit=3)
        for crop in (0, 1, 2):
            yield shot(s, f"zoom_{crop}", crop=crop, audit=1)
        # yaw_0 also supplies the fourth (malar) footprint for the zoom gate.
        for step in range(10):
            yield shot(s, f"yaw_{step}", crop=4, yaw=.5*step, audit=1)
    yield shot(1, "widths", crop=4, audit=2)


def check_rgba(directory, phase=False, cycle=False, require_4080s=False):
    from PIL import Image

    expected = list(jobs(phase, cycle))
    if cycle or require_4080s:
        from check_cycle1 import profile, score, verify_receipt
        wave = "c1" if cycle else "p1" if phase else "w1"
        optical = verify_receipt(directory, expected, wave)

    def pixels(path):
        with Image.open(path) as image:
            require(image.size == (1024, 1024), f"wrong size: {path}")
            return image.convert("RGBA").tobytes()

    hashes = {}
    for job in expected:
        path = directory / job["out"]
        raw = pixels(path)
        other = pixels(path.with_name(path.stem+"_repeat.png"))
        checksum = digest(raw)
        require(checksum == digest(other), f"RGBA mismatch: {path}")
        if "clay=1" in job["set"] and "audit=0" in job["set"]:
            require(raw[::4] == raw[1::4] == raw[2::4], f"non-neutral clay: {path}")
            require(min(raw[::4]) < max(raw[::4]), f"empty clay plate: {path}")
        if not phase and not cycle and job["angle"] == "groom":
            from check_cycle1 import groom_probes, linear
            groom_probes(int(job["id"][1]), lambda label: linear(path))
        if require_4080s and not cycle and job["also_profile"]:
            params = dict(setting.split("=", 1) for setting in job["set"])
            profile(directory / (job["id"]+"_profile.json"), int(params["subject"]), job["angle"], True)
        # A passing triangle map is identical across poses by construction.
        if "audit=5" not in job["set"]:
            require(checksum not in hashes.values(), f"duplicate view or inactive control: {path}")
        hashes[job["id"]] = checksum
    if cycle:
        score(directory, optical, require_4080s)
    print(json.dumps(hashes, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=ROOT)
    parser.add_argument("--check-rgba", type=Path, metavar="DIRECTORY")
    parser.add_argument("--require-4080s", action="store_true", help="require uncontended RTX 4080 SUPER profiles with --check-rgba")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--phase1", action="store_true", help="55 native Phase 1 reference views")
    mode.add_argument("--cycle1", action="store_true", help="Phase 1 plus paired raw and numerical RTX probes")
    args = parser.parse_args()
    if args.require_4080s and not args.check_rgba:
        parser.error("--require-4080s needs --check-rgba DIRECTORY")
    if args.check_rgba:
        check_rgba(args.check_rgba, args.phase1, args.cycle1, args.require_4080s)
        return
    report = bake(args.asset_root)
    wave = "c1" if args.cycle1 else "p1" if args.phase1 else "w1"
    doc = dict(tag="heads_"+wave, subject_abi_version=ABI, geometry=report,
               table_dirs=["out/expedition_8h_heads/tables"],
               defaults=dict(scene="scenes/head_hero_v2/main.loft", size="1024x1024",
                             variant="det-only", precision="f32", samples=1, time=0,
                             repeatability=True, warmup=30, frames=60, timeout_s=900),
               jobs=list(jobs(args.phase1, args.cycle1)))
    path = OUTPUT / f"manifest_{wave}.json"
    path.write_text(json.dumps(doc, indent=2, allow_nan=False)+"\n")
    print(f"{path} ({len(doc['jobs'])} jobs, Tier 1 minimum {report['frontal_no_ears']['minimum_mm']:.4f} mm)")


if __name__ == "__main__":
    main()
