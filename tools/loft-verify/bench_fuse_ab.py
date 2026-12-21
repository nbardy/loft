#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""A/B pass-count, RGBA pixel-parity, and Metal GPU timing harness for Loft `fuse { |> }`.

Zero required pip dependencies (uses a minimal stdlib zlib+struct 8-bit PNG decoder with
automatic Pillow fallback for interlaced/16-bit/indexed PNGs).
"""

from __future__ import annotations

import argparse
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path
from typing import Any

DEFAULT_SCENES = [
    "scenes/smoke_fuse_dag.loft",
    "scenes/smoke_fuse_post.loft",
    "scenes/serenity_studies/cinema_looks/cinema_fused.loft",
]

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _decode_png_stdlib(path: Path) -> tuple[int, int, bytes]:
    """Decode an 8-bit non-interlaced grayscale/RGB/RGBA PNG into flat RGBA8 bytes."""
    data = path.read_bytes()
    if len(data) < 8 or data[:8] != PNG_SIGNATURE:
        raise ValueError(f"{path}: invalid PNG signature")

    pos = 8
    width = height = bit_depth = color_type = compression = filt = interlace = None
    idat_chunks: list[bytes] = []

    while pos + 8 <= len(data):
        length = struct.unpack_from(">I", data, pos)[0]
        ctype = data[pos + 4 : pos + 8]
        pos += 8
        chunk = data[pos : pos + length]
        if len(chunk) != length:
            raise ValueError(f"{path}: truncated PNG chunk {ctype!r}")
        pos += length + 4  # skip CRC32

        if ctype == b"IHDR":
            width, height, bit_depth, color_type, compression, filt, interlace = (
                struct.unpack(">IIBBBBB", chunk)
            )
        elif ctype == b"IDAT":
            idat_chunks.append(chunk)
        elif ctype == b"IEND":
            break

    if width is None or height is None:
        raise ValueError(f"{path}: missing IHDR chunk")
    if bit_depth != 8 or compression != 0 or filt != 0 or interlace != 0:
        raise NotImplementedError(
            f"{path}: unsupported PNG format (bit_depth={bit_depth}, interlace={interlace})"
        )

    channels_by_type = {0: 1, 2: 3, 4: 2, 6: 4}
    if color_type not in channels_by_type:
        raise NotImplementedError(f"{path}: unsupported PNG color_type={color_type}")
    bpp = channels_by_type[color_type]

    raw = zlib.decompress(b"".join(idat_chunks))
    stride = width * bpp
    expected = height * (1 + stride)
    if len(raw) != expected:
        raise ValueError(f"{path}: unexpected decompressed PNG size {len(raw)} != {expected}")

    out = bytearray(height * stride)
    prev = bytearray(stride)
    src = 0
    dst = 0
    for _ in range(height):
        ftype = raw[src]
        src += 1
        row = bytearray(raw[src : src + stride])
        src += stride

        if ftype == 0:
            pass
        elif ftype == 1:  # Sub
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif ftype == 2:  # Up
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(bpp):
                row[i] = (row[i] + (prev[i] >> 1)) & 0xFF
            for i in range(bpp, stride):
                row[i] = (row[i] + ((row[i - bpp] + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(bpp):
                row[i] = (row[i] + _paeth(0, prev[i], 0)) & 0xFF
            for i in range(bpp, stride):
                row[i] = (row[i] + _paeth(row[i - bpp], prev[i], prev[i - bpp])) & 0xFF
        else:
            raise ValueError(f"{path}: invalid PNG filter type {ftype}")

        out[dst : dst + stride] = row
        prev = row
        dst += stride

    if color_type == 6:
        return width, height, bytes(out)

    rgba = bytearray(width * height * 4)
    if color_type == 2:  # RGB -> RGBA
        rgba[0::4] = out[0::3]
        rgba[1::4] = out[1::3]
        rgba[2::4] = out[2::3]
        rgba[3::4] = b"\xff" * (width * height)
    elif color_type == 0:  # Gray -> RGBA
        rgba[0::4] = out
        rgba[1::4] = out
        rgba[2::4] = out
        rgba[3::4] = b"\xff" * (width * height)
    else:  # Gray+Alpha -> RGBA
        g = out[0::2]
        rgba[0::4] = g
        rgba[1::4] = g
        rgba[2::4] = g
        rgba[3::4] = out[1::2]
    return width, height, bytes(rgba)


def decode_png_rgba(path: Path) -> tuple[int, int, bytes]:
    """Decode PNG to (width, height, rgba8_bytes), falling back to Pillow if needed."""
    try:
        return _decode_png_stdlib(path)
    except NotImplementedError:
        try:
            from PIL import Image  # type: ignore[import-not-found]
        except ImportError as exc:
            raise RuntimeError(
                f"{path}: PNG format requires Pillow, which is not installed"
            ) from exc
        with Image.open(path) as img:
            rgba = img.convert("RGBA")
            return rgba.width, rgba.height, rgba.tobytes()


def compare_rgba(path_a: Path, path_b: Path) -> dict[str, Any]:
    """Compute max_abs_diff, mean_abs_diff, and exact pixel match % between two PNGs."""
    wa, ha, ba = decode_png_rgba(path_a)
    wb, hb, bb = decode_png_rgba(path_b)
    if (wa, ha) != (wb, hb):
        raise ValueError(f"image size mismatch: {wa}x{ha} vs {wb}x{hb}")

    n_pixels = wa * ha
    if n_pixels == 0:
        return {
            "width": wa,
            "height": ha,
            "max_abs_diff": 0,
            "mean_abs_diff": 0.0,
            "pct_exact_match": 100.0,
        }

    if ba == bb:
        return {
            "width": wa,
            "height": ha,
            "max_abs_diff": 0,
            "mean_abs_diff": 0.0,
            "pct_exact_match": 100.0,
        }

    max_diff = 0
    sum_diff = 0
    exact_pixels = 0
    mv_a = memoryview(ba)
    mv_b = memoryview(bb)
    for off in range(0, len(ba), 4):
        dr = abs(mv_a[off] - mv_b[off])
        dg = abs(mv_a[off + 1] - mv_b[off + 1])
        db = abs(mv_a[off + 2] - mv_b[off + 2])
        da = abs(mv_a[off + 3] - mv_b[off + 3])
        if dr == 0 and dg == 0 and db == 0 and da == 0:
            exact_pixels += 1
            continue
        pmax = dr if dr >= dg else dg
        if db > pmax:
            pmax = db
        if da > pmax:
            pmax = da
        if pmax > max_diff:
            max_diff = pmax
        sum_diff += dr + dg + db + da

    return {
        "width": wa,
        "height": ha,
        "max_abs_diff": max_diff,
        "mean_abs_diff": round(sum_diff / (n_pixels * 4), 6),
        "pct_exact_match": round(100.0 * exact_pixels / n_pixels, 4),
    }


def percentile_nearest_rank(values: list[float], p: float) -> float:
    """Nearest-rank percentile matching `loft_cli::percentile_nearest_rank`."""
    if not values:
        return 0.0
    s = sorted(values)
    idx = max(0, math.ceil(p * len(s)) - 1)
    return float(s[min(idx, len(s) - 1)])


def _run_cmd(cmd: list[str], label: str) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(cmd, text=True, capture_output=True)
    if proc.returncode != 0:
        err = (proc.stderr or proc.stdout).strip()
        tail = "\n".join(err.splitlines()[-12:])
        raise RuntimeError(f"{label} failed (exit {proc.returncode}): {' '.join(cmd)}\n{tail}")
    return proc


def _parse_json_output(text: str, label: str) -> dict[str, Any]:
    raw = text.strip()
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        for line in reversed(raw.splitlines()):
            line = line.strip()
            if line.startswith("{") and line.endswith("}"):
                return json.loads(line)
        raise RuntimeError(f"{label}: could not parse JSON output:\n{raw[-600:]}")


def run_check(loft_bin: str, scene: str, no_fuse: bool) -> dict[str, Any]:
    cmd = [loft_bin, "check", "--json", "--offline"]
    if no_fuse:
        cmd.append("--no-fuse")
    cmd.append(scene)
    mode = "no-fuse" if no_fuse else "fused"
    proc = _run_cmd(cmd, f"check[{mode}] {scene}")
    payload = _parse_json_output(proc.stdout, f"check[{mode}] {scene}")
    passes = payload.get("l0_static", {}).get("passes", [])
    return {
        "ok": bool(payload.get("ok", False)),
        "pass_count": len(passes),
        "passes": [p.get("label", "") for p in passes],
        "elapsed_ms": payload.get("elapsed_ms"),
    }


def run_profile(
    loft_bin: str,
    scene: str,
    size: str,
    frames: int,
    warmup: int,
    out_json: Path,
    no_fuse: bool,
) -> dict[str, Any]:
    cmd = [loft_bin, "profile"]
    if no_fuse:
        cmd.append("--no-fuse")
    cmd.extend([scene, "--size", size, "--frames", str(frames), "--warmup", str(warmup), "--json", str(out_json)])
    mode = "no-fuse" if no_fuse else "fused"
    _run_cmd(cmd, f"profile[{mode}] {scene}")
    payload = json.loads(out_json.read_text())
    frame_ms = [float(x) for x in payload.get("gpu_frame_ms", [])]
    return {
        "adapter": payload.get("adapter", "unknown"),
        "contended": bool(payload.get("contended", False)),
        "pass_count": len(payload.get("passes", [])),
        "p50_ms": round(percentile_nearest_rank(frame_ms, 0.50), 4),
        "p95_ms": round(percentile_nearest_rank(frame_ms, 0.95), 4),
        "load_control_before_p50_ms": payload.get("load_control_before_p50_ms"),
        "load_control_after_p50_ms": payload.get("load_control_after_p50_ms"),
    }


def parse_size(raw: str) -> str:
    parts = raw.lower().split("x")
    if len(parts) != 2:
        raise argparse.ArgumentTypeError("--size must be WxH (e.g. 1280x720)")
    try:
        w, h = int(parts[0]), int(parts[1])
    except ValueError as exc:
        raise argparse.ArgumentTypeError("--size must contain integers") from exc
    if w <= 0 or h <= 0:
        raise argparse.ArgumentTypeError("--size dimensions must be positive")
    return f"{w}x{h}"


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="A/B pass-count, RGBA pixel-parity, and GPU timing benchmark for Loft `fuse { |> }`."
    )
    p.add_argument("--loft", default="target/lab/loft", help="Path to loft CLI binary (default: target/lab/loft)")
    p.add_argument("--scenes", nargs="+", default=DEFAULT_SCENES, help="Scene .loft files to benchmark")
    p.add_argument("--size", type=parse_size, default="1280x720", help="Render/profile size WxH (default: 1280x720)")
    p.add_argument("--frames", type=int, default=60, help="Measured frames per profile run (default: 60)")
    p.add_argument("--warmup", type=int, default=20, help="Warmup frames per profile run (default: 20)")
    p.add_argument("--max-pixel-diff", type=int, default=2, help="Max allowed u8 channel abs diff (default: 2)")
    p.add_argument("--out-json", type=Path, default=None, help="Optional path for structured JSON summary")
    p.add_argument("--check-only", action="store_true", help="Run only offline check --json pass-count A/B")
    args = p.parse_args(argv)
    if args.frames < 1:
        p.error("--frames must be >= 1")
    if args.warmup < 0:
        p.error("--warmup must be >= 0")
    if args.max_pixel_diff < 0:
        p.error("--max-pixel-diff must be >= 0")
    return args


def _fmt_ms(val: float | None) -> str:
    return "-" if val is None else f"{val:.3f}"


def print_markdown(results: list[dict[str, Any]], check_only: bool) -> None:
    if check_only:
        print("| Scene | Fused Passes | No-Fuse Passes | Reduction | Status |")
        print("|---|---:|---:|---:|---|")
        for r in results:
            fp = r["fused_passes"]
            np_ = r["no_fuse_passes"]
            red = f"-{np_ - fp} ({100.0 * (np_ - fp) / max(np_, 1):.0f}%)"
            status = "PASS" if r["ok"] else "FAIL"
            print(f"| `{r['scene']}` | {fp} | {np_} | {red} | {status} |")
        return

    adapters = sorted({r.get("adapter", "unknown") for r in results if r.get("adapter")})
    if adapters:
        print(f"Adapter: {', '.join(adapters)}")
        print()
    print(
        "| Scene | Passes (F/NF) | Max Diff | Mean Diff | Exact % | "
        "Fused p50/p95 (ms) | No-Fuse p50/p95 (ms) | Speedup | Contended | Status |"
    )
    print("|---|---:|---:|---:|---:|---:|---:|---:|---|---|")
    for r in results:
        passes = f"{r['fused_passes']}/{r['no_fuse_passes']}"
        par = r.get("parity", {})
        pf = r.get("fused_profile", {})
        pn = r.get("no_fuse_profile", {})
        sp = r.get("speedup_p50")
        sp_s = f"{sp:.2f}x" if isinstance(sp, (int, float)) else "-"
        cont = "YES" if r.get("contended") else "no"
        status = "PASS" if r["ok"] else "FAIL"
        print(
            f"| `{r['scene']}` | {passes} | {par.get('max_abs_diff', '-')} | "
            f"{par.get('mean_abs_diff', '-')} | {par.get('pct_exact_match', '-')}% | "
            f"{_fmt_ms(pf.get('p50_ms'))}/{_fmt_ms(pf.get('p95_ms'))} | "
            f"{_fmt_ms(pn.get('p50_ms'))}/{_fmt_ms(pn.get('p95_ms'))} | "
            f"{sp_s} | {cont} | {status} |"
        )


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    results: list[dict[str, Any]] = []
    all_ok = True

    with tempfile.TemporaryDirectory(prefix="loft_fuse_ab_") as tmp_dir:
        tmp = Path(tmp_dir)
        for idx, scene in enumerate(args.scenes):
            stem = f"{idx}_{Path(scene).stem}"
            entry: dict[str, Any] = {"scene": scene, "ok": False, "errors": []}
            try:
                fused_chk = run_check(args.loft, scene, no_fuse=False)
                nofuse_chk = run_check(args.loft, scene, no_fuse=True)
                entry["fused_check"] = fused_chk
                entry["no_fuse_check"] = nofuse_chk
                entry["fused_passes"] = fused_chk["pass_count"]
                entry["no_fuse_passes"] = nofuse_chk["pass_count"]

                if not fused_chk["ok"]:
                    entry["errors"].append("fused check reported ok=false")
                if not nofuse_chk["ok"]:
                    entry["errors"].append("no-fuse check reported ok=false")
                if fused_chk["pass_count"] >= nofuse_chk["pass_count"]:
                    entry["errors"].append(
                        f"expected fused_passes ({fused_chk['pass_count']}) < no_fuse_passes ({nofuse_chk['pass_count']})"
                    )

                if not args.check_only:
                    fused_png = tmp / f"{stem}_fused.png"
                    nofuse_png = tmp / f"{stem}_nofuse.png"
                    _run_cmd(
                        [args.loft, "render", scene, "--size", args.size, "--out", str(fused_png)],
                        f"render[fused] {scene}",
                    )
                    _run_cmd(
                        [args.loft, "render", "--no-fuse", scene, "--size", args.size, "--out", str(nofuse_png)],
                        f"render[no-fuse] {scene}",
                    )
                    parity = compare_rgba(fused_png, nofuse_png)
                    entry["parity"] = parity
                    if parity["max_abs_diff"] > args.max_pixel_diff:
                        entry["errors"].append(
                            f"max_abs_diff ({parity['max_abs_diff']}) > --max-pixel-diff ({args.max_pixel_diff})"
                        )

                    fused_prof = run_profile(
                        args.loft, scene, args.size, args.frames, args.warmup, tmp / f"{stem}_fused.json", no_fuse=False
                    )
                    nofuse_prof = run_profile(
                        args.loft, scene, args.size, args.frames, args.warmup, tmp / f"{stem}_nofuse.json", no_fuse=True
                    )
                    entry["fused_profile"] = fused_prof
                    entry["no_fuse_profile"] = nofuse_prof
                    entry["adapter"] = fused_prof["adapter"]
                    entry["contended"] = fused_prof["contended"] or nofuse_prof["contended"]
                    if fused_prof["p50_ms"] > 0.0:
                        entry["speedup_p50"] = round(nofuse_prof["p50_ms"] / fused_prof["p50_ms"], 4)
                    else:
                        entry["speedup_p50"] = None

                entry["ok"] = len(entry["errors"]) == 0
            except Exception as exc:
                entry["errors"].append(str(exc))
                entry["ok"] = False

            all_ok = all_ok and entry["ok"]
            results.append(entry)

    print_markdown(results, args.check_only)
    for r in results:
        for msg in r["errors"]:
            print(f"ERROR [{r['scene']}]: {msg}", file=sys.stderr)

    if args.out_json is not None:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        summary = {
            "ok": all_ok,
            "loft": args.loft,
            "size": args.size,
            "frames": args.frames,
            "warmup": args.warmup,
            "max_pixel_diff": args.max_pixel_diff,
            "check_only": args.check_only,
            "cwd": os.getcwd(),
            "scenes": results,
        }
        args.out_json.write_text(json.dumps(summary, indent=2) + "\n")

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
