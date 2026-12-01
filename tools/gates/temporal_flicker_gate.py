#!/usr/bin/env python3
"""Temporal stability gates (P0-P3) for any rendered PNG sequence or video.

Generalised from loft_race_app/tools/verify_temporal_flicker.py. All measurements are on
native-resolution Rec.601 luma in 0..255 steps, per region of interest (whole frame by default).

  P0 static_mad       --mode static: worst mean |f[t] - f[t-1]|. A locked camera on a still scene
                      should change nothing, so any MAD is noise, TAA crawl or shimmer.
  P1 pan_mad_jitter   --mode pan: a steady pan changes every frame by about the same amount, so
                      worst |MAD[t] - median(MAD[t-2..t+2])| isolates pops from motion.
  P2 pixel_alternation  fraction of pixels whose frame-to-frame difference flips sign, above
                      --pixel-threshold, for --alternation-run consecutive frame triples
                      (A-B-A-B...). Motion reverses a pixel at most briefly; sustained high-frequency
                      flipping is shimmer, z-fighting or unstable sampling, even when a block mean hides it.
  P3 block_flicker    32x32 macro-block mean luma A-B-A reversals: score = min(|b-a|, |b-c|) above
                      --block-threshold. Catches whole-surface pops (shadow acne flashes, LOD swaps).

A --reference sequence with identical timing (for example the same camera path rendered by the
approved build) cancels motion: P0/P1 use the excess of the candidate's MAD over the reference's,
P2 runs on the per-pixel residual and P3 counts only the excess over the reference's block score. --cuts restarts every history at camera cuts.

Exit status: 0 all gates pass, 1 a gate failed, 2 bad input. `--self-test` checks the detectors on
synthetic clips (a clean pan passes, checkerboard and block flicker fail) and exits 0 on success.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np

GATES = ("P0_static_mad", "P1_pan_mad_jitter", "P2_pixel_alternation", "P3_block_flicker")


def luma(rgb):
    """Rec.601 luma in 0..255 floats from an HxWx3 uint8 array (or pass grey through)."""
    if rgb.ndim == 2:
        return rgb.astype(np.float32)
    rgb = rgb[..., :3].astype(np.float32)
    return rgb @ np.array([0.299, 0.587, 0.114], np.float32)


def png_frames(directory):
    from PIL import Image  # Only needed for PNG directories.
    paths = sorted(directory.glob("*.png"))
    if not paths:
        raise ValueError(f"no PNG frames in {directory}")
    for path in paths:
        with Image.open(path) as image:
            yield luma(np.asarray(image.convert("RGB")))


def video_frames(path):
    probe = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
        "-of", "json", str(path)]))["streams"][0]
    w, h = probe["width"], probe["height"]
    with subprocess.Popen(["ffmpeg", "-v", "error", "-i", str(path), "-map", "0:v:0", "-fps_mode", "passthrough",
                           "-pix_fmt", "gray", "-f", "rawvideo", "-"], stdout=subprocess.PIPE) as proc:
        for raw in iter(lambda: proc.stdout.read(w * h), b""):
            if len(raw) != w * h:
                raise ValueError("truncated raw frame")
            yield np.frombuffer(raw, np.uint8).reshape(h, w).astype(np.float32)
        if proc.wait():
            raise ValueError(f"ffmpeg failed on {path}")


def open_frames(path):
    if not path.exists():
        raise ValueError(f"{path} does not exist")
    return png_frames(path) if path.is_dir() else video_frames(path)


def block_means(frame, block):
    h, w = frame.shape
    ys, xs = np.arange(0, h, block), np.arange(0, w, block)
    sums = np.add.reduceat(np.add.reduceat(frame, ys, axis=0), xs, axis=1)
    # Edge blocks are short; divide by their true area so every pixel votes equally.
    return sums / (np.minimum(block, h - ys)[:, None] * np.minimum(block, w - xs))


def reversal(a, b, c):
    """A-B-A score: how far b sticks out from both neighbours in the same direction."""
    up, down = b - a, b - c
    return np.where(np.sign(up) == np.sign(down), np.minimum(np.abs(up), np.abs(down)), 0.0)


class Region:
    """One ROI's running statistics."""

    def __init__(self, name, box, args):
        self.name, self.box, self.args = name, box, args
        self.mads, self.alternating_fraction, self.block_events = [], 0.0, []
        self.reset()

    def reset(self):
        self.history, self.ref_history, self.residuals, self.blocks, self.run = [], [], [], [], None

    def crop(self, frame):
        x0, y0, x1, y1 = self.box
        return frame[y0:y1, x0:x1]

    def push(self, index, frame, reference):
        a = self.args
        f = self.crop(frame)
        r = self.crop(reference) if reference is not None else None
        if self.history:
            mad = float(np.abs(f - self.history[-1]).mean())
            if r is not None:
                # Motion the approved clip shares is not flicker: keep only the excess MAD.
                mad -= float(np.abs(r - self.ref_history[-1]).mean())
            self.mads.append((index, mad))
        self.history = (self.history + [f])[-3:]
        self.ref_history = (self.ref_history + [r])[-3:]
        signal = f - r if r is not None else f
        self.residuals = (self.residuals + [signal])[-3:]
        blocks = np.stack([block_means(f, a.block)] + ([block_means(r, a.block)] if r is not None else []))
        self.blocks = (self.blocks + [blocks])[-3:]
        if len(self.residuals) == 3:
            flipped = reversal(*self.residuals) > a.pixel_threshold
            self.run = np.where(flipped, (self.run if self.run is not None else 0) + 1, 0)
            sustained = float((self.run >= a.alternation_run).mean())
            self.alternating_fraction = max(self.alternating_fraction, sustained)
            scores = reversal(*self.blocks)
            excess = scores[0] - (scores[1] if reference is not None else 0.0)
            for y, x in zip(*np.where(excess > a.block_threshold)):
                bx, by = self.box[0] + x * a.block, self.box[1] + y * a.block
                self.block_events.append(dict(frame=index - 1, x0=int(bx), y0=int(by), score=round(float(excess[y, x]), 3)))

    def report(self):
        a = self.args
        mad = np.array([m for _, m in self.mads]) if self.mads else np.zeros(0)
        gates = {}
        if a.mode == "static":
            worst = float(mad.max()) if mad.size else 0.0
            gates["P0_static_mad"] = dict(value=round(worst, 4), budget=a.static_mad, passed=worst <= a.static_mad)
        else:
            jitter = 0.0
            for i in range(mad.size):
                window = mad[max(0, i - 2):i + 3]
                jitter = max(jitter, float(abs(mad[i] - np.median(window))))
            gates["P1_pan_mad_jitter"] = dict(value=round(jitter, 4), budget=a.pan_jitter, passed=jitter <= a.pan_jitter)
        gates["P2_pixel_alternation"] = dict(value=self.alternating_fraction, budget=a.pixel_budget,
                                             passed=self.alternating_fraction <= a.pixel_budget)
        gates["P3_block_flicker"] = dict(value=len(self.block_events), budget=0, passed=not self.block_events,
                                         first_events=self.block_events[:20])
        return dict(region=self.name, box=list(self.box), frames=len(self.mads) + 1, gates=gates,
                    passed=all(g["passed"] for g in gates.values()))


def run_gate(frames, args, reference=None):
    """Score an iterable of luma frames (HxW float arrays). Returns the summary dict."""
    references = iter(reference) if reference is not None else None
    regions, shape, n, cuts = None, None, 0, set(args.cuts or [])
    for index, frame in enumerate(frames):
        ref = None
        if references is not None:
            ref = next(references, None)
            if ref is None or ref.shape != frame.shape:
                raise ValueError("reference length or resolution differs")
        if regions is None:
            shape = frame.shape
            h, w = shape
            boxes = [("frame", (0, 0, w, h))] + [(f"roi{i}", tuple(box)) for i, box in enumerate(args.roi or [])]
            for name, (x0, y0, x1, y1) in boxes:
                if not (0 <= x0 < x1 <= w and 0 <= y0 < y1 <= h):
                    raise ValueError(f"{name} {x0, y0, x1, y1} outside {w}x{h}")
            regions = [Region(name, box, args) for name, box in boxes]
        elif frame.shape != shape:
            raise ValueError(f"frame {index} is {frame.shape}, expected {shape}")
        if index in cuts:
            for region in regions:
                region.reset()  # Triples never span a camera cut.
        for region in regions:
            region.push(index, frame, ref)
        n = index + 1
    if references is not None and next(references, None) is not None:
        raise ValueError("reference is longer than the candidate")
    if n < 3:
        raise ValueError(f"need at least 3 frames, decoded {n}")
    reports = [region.report() for region in regions]
    return dict(frames=n, width=shape[1], height=shape[0], mode=args.mode, reference=reference is not None,
                regions=reports, passed=all(r["passed"] for r in reports))


def defaults(**overrides):
    args = parser().parse_args(["--self-test"])
    for key, value in overrides.items():
        setattr(args, key, value)
    return args


def synthetic(n=24, size=(96, 128), speed=0.75, checker=False, pulse=False, still=False):
    """Smooth textured pan. `checker` toggles the parity of an 8 px checkerboard filling one 32x32
    block every frame (its block mean is constant, so only P2 can see it); `pulse` brightens one
    other 32x32 block for a single frame out of every six (a pop: P1 and P3)."""
    h, w = size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    for t in range(n):
        x = xx + (0.0 if still else speed * t)
        frame = 128 + 50 * np.sin(x * 2 * np.pi / 64) * np.cos(yy * 2 * np.pi / 80)
        if checker:
            cells = ((xx[32:64, 64:96] // 8 + yy[32:64, 64:96] // 8 + t) % 2) * 2 - 1
            frame[32:64, 64:96] = 128 + 40 * cells
        if pulse and t % 6 == 3:
            frame[64:96, 0:32] += 24
        yield np.round(frame).astype(np.float32)


def self_test():
    cases = [
        ("clean pan", dict(), dict(), {g: True for g in ("P1_pan_mad_jitter", "P2_pixel_alternation", "P3_block_flicker")}),
        ("checkerboard shimmer", dict(checker=True), dict(), {"P2_pixel_alternation": False, "P3_block_flicker": True}),
        ("block pulse", dict(pulse=True), dict(), {"P1_pan_mad_jitter": False, "P3_block_flicker": False}),
        ("static still", dict(still=True), dict(mode="static"), {"P0_static_mad": True, "P2_pixel_alternation": True, "P3_block_flicker": True}),
        ("static shimmer", dict(still=True, checker=True), dict(mode="static"), {"P0_static_mad": False, "P2_pixel_alternation": False}),
    ]
    failures = []
    for name, clip, overrides, expected in cases:
        summary = run_gate(synthetic(**clip), defaults(**overrides))
        gates = summary["regions"][0]["gates"]
        got = {gate: gates[gate]["passed"] for gate in expected}
        status = "ok" if got == expected else "MISMATCH"
        print(f"{status:8} {name:22} " + " ".join(f"{g}={gates[g]['value']!r:.12}" for g in gates))
        if got != expected:
            failures.append((name, expected, got))
    # A reference with the same pulse cancels it: only new flicker counts.
    pulse_ref = run_gate(synthetic(pulse=True), defaults(), reference=list(synthetic(pulse=True)))
    if not pulse_ref["passed"]:
        failures.append(("reference cancels shared flicker", True, pulse_ref["regions"][0]["gates"]))
    # An ROI restricted to the clean half ignores the shimmer patch.
    roi = run_gate(synthetic(checker=True), defaults(roi=[[0, 48, 64, 96]]))
    if roi["regions"][0]["passed"] or not roi["regions"][1]["passed"]:
        failures.append(("roi isolation", "frame fails, roi passes", [r["passed"] for r in roi["regions"]]))
    for failure in failures:
        print("FAIL", *failure)
    print("self-test", "FAIL" if failures else "PASS")
    return 1 if failures else 0


def parser():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("input", nargs="?", type=Path, help="directory of PNG frames (sorted by name) or a video file")
    p.add_argument("--reference", type=Path, help="identically timed approved clip; motion it shares is not flicker")
    p.add_argument("--mode", choices=("pan", "static"), default="pan", help="static runs P0, pan runs P1")
    p.add_argument("--cuts", type=lambda s: [int(i) for i in s.split(",") if i], default=[], help="frame indices of camera cuts")
    p.add_argument("--roi", type=int, nargs=4, action="append", metavar=("X0", "Y0", "X1", "Y1"),
                   help="also gate this half-open pixel box; repeatable")
    p.add_argument("--static-mad", type=float, default=0.5, help="P0 budget, mean luma steps per frame")
    p.add_argument("--pan-jitter", type=float, default=1.0, help="P1 budget, luma steps")
    p.add_argument("--pixel-threshold", type=float, default=12.0, help="P2 per-pixel reversal threshold, luma steps")
    p.add_argument("--alternation-run", type=int, default=3, help="P2 consecutive reversals that count as sustained")
    p.add_argument("--pixel-budget", type=float, default=0.001, help="P2 budget, fraction of region pixels")
    p.add_argument("--block", type=int, default=32, help="P3 macro-block side in pixels")
    p.add_argument("--block-threshold", type=float, default=2.0, help="P3 block-mean reversal threshold, luma steps")
    p.add_argument("--out", type=Path, help="write summary.json here")
    p.add_argument("--self-test", action="store_true", help="run the synthetic detector checks and exit")
    return p


def main():
    p = parser()
    args = p.parse_args()
    if args.self_test:
        return self_test()
    if args.input is None:
        p.error("input is required unless --self-test")
    try:
        reference = open_frames(args.reference) if args.reference else None
        summary = run_gate(open_frames(args.input), args, reference)
    except (ValueError, OSError, subprocess.CalledProcessError) as err:
        print(f"temporal_flicker_gate: {err}", file=sys.stderr)
        return 2
    summary["input"] = str(args.input)
    text = json.dumps(summary, indent=2)
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / "summary.json").write_text(text + "\n")
    print(text)
    return 0 if summary["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
