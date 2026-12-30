"""Score lossless pairs from generate_wave1_manifest.py --cycle1 --check-rgba."""

import json
import math
import re
import struct
import sys

import numpy as np
from PIL import Image

from bake_bare_clay_5archetypes import OUTPUT, ROOT, digest, require
from fit_groom import RECIPES


Y = np.array([.2126, .7152, .0722])
MALAR = np.s_[416:576, 400:624]


def verify_receipt(directory, expected, wave="c1"):
    # A successful DELETE and a dry-run plan cannot certify a live batch.
    # Bind the plates, timings and lid data to the same manifest and rental.
    path = OUTPUT / f"manifest_{wave}.json"
    data = path.read_bytes()
    manifest = json.loads(data)
    require(manifest["jobs"] == expected and len(expected) == {"c1": 216, "p1": 55, "w1": 65}[wave]
            and sum(job["also_profile"] for job in expected) == 20, "stale portrait job settings")
    receipt = json.loads((directory / "spurt_receipt.json").read_text())
    # The external Wave 1 runner records the absolute manifest path and
    # file hashes only. Keep the diagnostic suite's digest mandatory.
    if wave == "w1" and "manifest_sha256" not in receipt:
        require(receipt["manifest"] == str(path), "Wave 1 receipt belongs to another checkout")
        print("Wave 1 receipt has no manifest digest, checking path and output hashes", file=sys.stderr)
    else:
        require(receipt.get("manifest_sha256") == digest(data), "RTX manifest digest mismatch")
    require(receipt["mode"] == "spurt_rtx" and receipt["exit_code"] == 0
            and receipt["tag"] == directory.resolve().name,
            "missing or mismatched RTX run")
    t = receipt["teardown"]
    require(t and t["verified_zero"] is True and t["active_count"] == t["burn_usd_per_hr"] == 0
            and t["remaining_active_ids"] == [] and t["errors"] == []
            and receipt["instance_id"] in t["destroyed_ids"], "unverified heads rental teardown")
    rows = {row["id"]: row for row in receipt["jobs"]}
    require(len(rows) == len(receipt["jobs"]) == len(expected)
            and rows.keys() == {job["id"] for job in expected}, "incomplete or duplicate RTX jobs")
    for job in expected:
        key = job["id"]
        row = rows[key]
        require(row["ok"] is True and row["rc"] == 0 and row["subject"] == job["subject"]
                and row["angle"] == job["angle"] and row["size"] == manifest["defaults"]["size"],
                f"{key} failed or mismatched on RTX")
        inspection = row["inspection"]
        require(inspection["transfer_sha256_ok"] is True and inspection["repeatability_ok"] is True
                and inspection["missing_files"] == [], f"{key} transfer or repeat failure")
        files = [job["out"], key+"_repeat.png"]
        if job["also_profile"]:
            files.append(key+"_profile.json")
        for name in files:
            require(digest((directory / name).read_bytes()) == inspection["files_sha256"][name],
                    f"{name} receipt digest mismatch")
    optical = (OUTPUT / "tables/SceneOpticalBuf.bin").read_bytes()
    require(digest(optical) == manifest["geometry"]["tables"]["SceneOpticalBuf"]["sha256"],
            "fitted lids differ from the RTX batch")
    return optical


def linear(path, roi=None):
    # The diagnostic shaders bypass development but still target sRGB.
    with Image.open(path) as image:
        rgb = np.asarray(image.convert("RGB"))
    if roi is not None:
        rgb = rgb[roi]
    c = rgb.astype(np.float32)/255
    return np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4)


def warm_passes(labels):
    # The CLI lists authored frame passes, including cached bakes. The
    # timestamp stream instead includes standalone compute and omits
    # every load/dirty pass after 30 frames at constant parameters.
    # Start from the 36-pass cached schedule (key_depth, rim_depth, and the
    # 12-pass UV transport chain are cached on dirty), and union any live
    # `on load` / `on dirty` declarations from the schedules so this stays in sync.
    cached = {
        "bake_skm_lut", "bake_cavity", "key_depth", "rim_depth",
        "dg_bake_np_lut", "dg_bake_album_lut", "dg_invalidate_bake",
        "dg_light_volume", "chart", "padding", "bake_tier2", "mip_tier2",
        "proxy", "bounds", "sekme", "irradiance", "topla", "isinim",
        "yay05_x", "yay05_y", "yay1_x", "yay1_y", "yay2_x", "yay2_y",
        "yay4_x", "yay4_y", "transport",
    }
    for rel in ("scenes/head_hero_v2/main.loft", "stdlib/groom/dual_groom_v2.loft"):
        schedule = ROOT / rel
        if schedule.is_file():
            cached.update(re.findall(
                r"^\s*pass\s+(\w+)\s+on\s+(?:load|dirty)\b", schedule.read_text(), re.M
            ))
    active = [name for name in labels if name not in cached]
    if "rig_eval" not in active:
        active.insert(0, "rig_eval")
    if "configure_groom" not in active and "dg_prepare_bake" in active:
        active.insert(active.index("dg_prepare_bake"), "configure_groom")
    return active


def profile(path, subject, angle, require_4080s=False):
    data = json.loads(path.read_text())
    adapter = data["adapter"]
    require("RTX" in adapter and "Vulkan" in adapter and data["contended"] is False,
            f"{path} requires an uncontended Vulkan RTX profile")
    if require_4080s:
        require(re.search(r"\bRTX\s+4080\s*S(?:UPER)?\b", adapter.upper()),
                f"{path} needs RTX 4080 SUPER, measured on {adapter}")
    times = np.asarray(data["gpu_frame_ms"])
    passes = warm_passes(data["passes"])
    samples = np.asarray(data["gpu_pass_ms"])
    require(len(times) == 60 and samples.shape == (len(times), len(passes))
            and np.isfinite(times).all() and (times > 0).all() and np.isfinite(samples).all()
            and np.allclose(samples.sum(axis=1), times) and len(data["frame_stamps"]) == len(times)
            and all(stamp["commands"] == len(passes) for stamp in data["frame_stamps"]),
            f"{path} invalid frame/pass census")
    sorted_times = np.sort(times)
    p50 = float(np.percentile(sorted_times, 50))
    # Nearest-rank p95 (57th sorted sample of 60).
    p95 = float(sorted_times[math.ceil(0.95 * len(sorted_times)) - 1])
    coils = subject == 1
    label = "dg_pose_coils" if coils else "dg_tile_raster"
    groom = np.median(samples[:, passes.index(label)])
    locks = np.median(samples[:, passes.index("dg_lock_surface")])
    fringe = np.median(samples[:, passes.index("dg_lock_fringe")])
    print(f"{path.stem} {adapter} p50={p50:.3f} p95={p95:.3f} {label}={groom:.3f} "
          f"dg_lock_surface={locks:.3f} dg_lock_fringe={fringe:.3f} ms", file=sys.stderr)
    require(locks > 0 and fringe > 0, f"{path} empty core or fringe draw")
    require(groom > (0. if coils else .15), f"{path} empty {label}")
    budget = 9.0 if subject in (3, 4) and angle == "profile" else 9.5
    require(p50 <= 9.0 and p95 < budget,
            f"{path} full-frame budget, nearest-rank p95={p95:.3f} must be below {budget:.1f} ms")


def eye_probes(name, portrait, normals, curves):
    # Evaluate each eye in its own nasal-to-temporal chart. The eye crop
    # frames only one globe, so both probes use the grain-free front plate.
    for side, rows in zip((-1, 1), curves.reshape(2, 4, 4)):
        center, span, upper, lower = rows
        pitch = (1500+68-center[2]-16.222)*24/(85*1024)
        cx = 512+center[0]/pitch
        cy = 512-(center[1]-278)/pitch
        roi = np.s_[int(cy)-24:int(cy)+24, int(cx)-40:int(cx)+40]
        y, x = np.mgrid[roi]
        x, y = side*(x+.5-cx)*pitch, (cy-y-.5)*pitch
        t = np.clip((x-span[0])/(span[1]-span[0]), 0, 1)
        b = np.stack(((1-t)**3, 3*(1-t)**2*t, 3*(1-t)*t*t, t**3), axis=-1)
        top, bottom = b@upper-y, y-b@lower
        inside = (top > .3) & (bottom > .3) & (t > 0) & (t < 1)
        for label, corner in (("nasal", t < .12), ("temporal", t > .88)):
            samples = normals[roi][inside & corner]
            require(len(samples) and (samples.max(axis=1) > 0).all(),
                    f"{name} eye {side} {label} canthus void")
        radius = np.hypot(x, y)
        iris = inside & (radius > 2.5) & (radius < 4.7)
        lum = portrait[roi]@Y
        high, low = lum[iris & (y > .2)], lum[iris & (y < -.2)]
        require(high.size and low.size and np.median(low) > 0, f"{name} eye {side} missing iris")
        peak = lum[inside & (radius < 5.2)].max()
        median = np.median(lum[iris])
        ratio = np.median(high)/np.median(low)
        require(median > 0 and peak >= 4*median and ratio >= .35,
                f"{name} eye {side} peak={peak:.4f} iris={median:.4f} upper/lower={ratio:.3f}")
        sclera = inside & (radius > 6.) & (radius < 8.5)
        margin = lum[sclera & (top < 1.)]
        middle = lum[sclera & (top > 1.8) & (bottom > 1.2)]
        require(margin.size and middle.size and np.median(middle) > 0, f"{name} eye {side} missing sclera")
        ao = np.median(margin)/np.median(middle)
        print(f"{name} eye {side} peak/iris={peak/median:.2f} upper/lower={ratio:.3f} "
              f"lid margin/middle={ao:.3f}", file=sys.stderr)
        require(.42 <= ao <= .78, f"{name} eye {side} lid margin/middle={ao:.3f}")


def clay_probes(s, read):
    for tier in (0, 1):
        active = (35324, 141296)[tier]+512*(s == 3)
        for step in range(3):
            flags = read(f"posed_{tier}_{step}").reshape(-1, 3)
            require((flags[:, 1] == 1).sum() == active and not flags[:, (0, 2)].any(),
                    f"s{s} tier={tier} t={.5*step} triangle, normal or lid failure")
    coarse, fine = (read(f"normals_{tier}") for tier in (0, 1))
    # Same front camera, pixels at forehead, nasolabial fold and scar.
    for zone, roi in (("forehead", np.s_[333:391, 459:565]),
                      ("nasolabial", np.s_[564:606, 568:597]),
                      ("malar", np.s_[481:548, 592:634])):
        a, b = 2*coarse[roi]-1, 2*fine[roi]-1
        cos = (a*b).sum(2)/(np.linalg.norm(a, axis=2)*np.linalg.norm(b, axis=2))
        deg = np.degrees(np.arccos(np.clip(cos, -1, 1)))
        require(np.percentile(deg, 95) <= 3.5, f"s{s} {zone} tier p95={np.percentile(deg, 95):.3f} deg")


def skin_probes(s, read):
    sweep = np.stack([read(f"yaw_{i}", MALAR)@Y for i in range(10)])
    levels = np.array([sweep[0].mean(), *[(read(f"zoom_{i}", MALAR)@Y).mean() for i in (0, 1, 2)]])
    require(levels.min() > 0, f"s{s} empty gloss plate")
    drift = np.ptp(levels)/levels[0]
    # Registered raster samples follow the same surface point. Remove
    # linear highlight motion and normalize the three-tap filter's power.
    flicker = np.sqrt(np.mean(np.diff(sweep, n=2, axis=0)**2)/6)/sweep.mean()
    print(f"s{s} gloss zoom={drift:.3%} yaw RMS={flicker:.3%}", file=sys.stderr)
    require(drift <= .02 and flicker <= .015, f"s{s} unstable gloss")
    if s == 1:
        widths = read("widths", MALAR)
        median, peak = np.percentile(widths[:, :, 2], [50, 95])
        # The b255e589 malar recipe used .285 and .56 base oil (now .48).
        control_width = .285*(.92-.27*np.clip(widths[:, :, 1]+.08, 0, 1))
        blocks = np.stack((widths[:, :, 0], control_width), axis=-1).reshape(10, 16, 14, 16, 2)
        spatial, control = np.median(blocks.std(axis=(1, 3)), axis=(0, 1))
        require(median > 0 and (peak-median)/median >= .45, f"s1 malar p50={median} p95={peak}")
        require(spatial > 0 and spatial >= 2.5*control, f"s1 width std={spatial} control={control}")


def groom_probes(s, read):
    groom = read("groom")
    # audit=3 publishes one little-endian integer per row. Check each
    # family independently so a populated crown cannot hide absent brows.
    counters = (groom[:48, :32, 0] > .5).astype(np.int64) @ (1 << np.arange(32))
    for kind, count in RECIPES[s]:
        base = 16+4*kind
        mass, requested, rejected, deposited = counters[base:base+4]
        require(mass > 0 and requested == deposited == count and rejected == 0,
                f"s{s} family {kind} mass={mass} requested={requested} rejected={rejected} deposited={deposited}")
    jaw, missing, failures, error = counters[11:15]
    require(jaw == (24, 0, 0, 36, 0)[s] and missing == failures == 0 and error <= 12000,
            f"s{s} jaws={jaw}, missing={missing}, family failures={failures}, maximum error={error} um")
    require(groom[0, 0, 2] == 0, f"s{s} empty groom, overflow, dropped segments or uncovered tiles")
    require(groom[1:, :, 2].any(), f"s{s} empty lock volume")
    # Wisps and brows can still cover pixels when the opaque draw fails.
    require((groom[150:310, 340:684, 1] > .9).any(), f"s{s} missing opaque crown")
    hair = groom[:, :, int(s == 1)]
    for region, roi in (("scalp", np.s_[150:310, 340:684]), ("brow", np.s_[372:425, 368:656])):
        require(hair[roi].any(), f"s{s} empty {region} coverage")
    for x in (435, 589):
        require(np.count_nonzero(hair[375:419, x-46:x+46] > .04) >= 32,
                f"s{s} missing brow at x={x}")
    if s in (0, 1, 3):
        require(np.count_nonzero(hair[655:725, 451:573] > .04) >= 64, f"s{s} missing chin coverage")
    # The live lash draw uses the ribbon layer for every subject. Test
    # each aperture separately so one mirrored eye cannot pass for two.
    for x in (435, 589):
        lashes = groom[430:464, x-29:x+29, 1]
        require(np.count_nonzero(lashes > .01) >= 12, f"s{s} missing lashes at x={x}")


def check_eyelid_diversity(optical, min_diff_mm=0.3):
    start, stride, count, width = struct.unpack_from("<4I", optical, 48)
    require((stride, count, width) == (16, 4, 4), "missing lid curves")
    curves = np.frombuffer(optical, "<f4", offset=16*start).reshape(5, 2, 2, 4, 4)
    w = np.array([1.0, 3.0, 3.0, 1.0]) / 8.0
    apertures = np.einsum("k,sek->se", w, curves[:, 0, :, 2] - curves[:, 0, :, 3])
    for s in range(5):
        print(f"s{s} neutral apertures: right={apertures[s, 0]:.3f} mm left={apertures[s, 1]:.3f} mm",
              file=sys.stderr)
    for a in range(5):
        for b in range(a + 1, 5):
            for eye, label in ((0, "right"), (1, "left")):
                diff = abs(float(apertures[a, eye] - apertures[b, eye]))
                require(diff >= min_diff_mm,
                        f"eyelid diversity failed: s{a}/s{b} {label} aperture diff {diff:.3f} mm < {min_diff_mm:.3f} mm")
    return apertures


def score(directory, optical, require_4080s=False):
    start, stride, count, width = struct.unpack_from("<4I", optical, 48)
    require((stride, count, width) == (16, 4, 4), "missing lid curves")
    curves = np.frombuffer(optical, "<f4", offset=16*start).reshape(5, 2, 8, 4)
    failures = []
    try:
        check_eyelid_diversity(optical)
    except (OSError, ValueError, KeyError, IndexError) as exc:
        failures.append(f"eyelid_diversity {exc}")
    for s in range(5):
        def read(label, roi=None):
            return linear(directory / f"s{s}_{label}.png", roi)

        # A timing miss must not hide a dead groom or an eye regression.
        checks = [(profile, (directory / f"s{s}_{angle}_profile.json", s, angle, require_4080s))
                  for angle in ("front", "three_quarter", "profile", "low_rim")]
        checks.extend([(groom_probes, (s, read)), (clay_probes, (s, read)),
                       (eye_probes, (f"s{s}", read("raw_front"), read("normals_1"), curves[s, 0])),
                       (skin_probes, (s, read))])
        for check, args in checks:
            try:
                check(*args)
            except (OSError, ValueError, KeyError, IndexError) as exc:
                failures.append(f"s{s} {check.__name__} {exc}")
    require(not failures, "\n".join(failures))
