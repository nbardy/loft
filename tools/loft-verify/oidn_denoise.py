#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Denoise linear RGB PFM beauty with matching albedo and signed-normal PFM guides."""

from array import array
import argparse
import ctypes
import math
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def pfm_info(path):
    """Return width, height, signed scale and data offset for a three-channel PFM."""
    with path.open("rb") as stream:
        def field():
            while line := stream.readline():
                line = line.partition(b"#")[0].strip()
                if line:
                    return line
            raise ValueError(f"{path} has an incomplete PFM header")

        if field() != b"PF":
            raise ValueError(f"{path} must be a three-channel float PFM")
        w, h = map(int, field().split())
        scale = float(field())
        offset = stream.tell()
        if w <= 0 or h <= 0 or not math.isfinite(scale) or scale == 0:
            raise ValueError(f"{path} has invalid PFM dimensions or scale")
        if path.stat().st_size != offset + w * h * 12:
            raise ValueError(f"{path} has the wrong number of float samples")
        return w, h, scale, offset


def cli_pfm(path, info, work):
    """Supply the CLI's little-endian, comment-free PFM dialect when needed."""
    w, h, scale, offset = info
    header = f"PF\n{w} {h}\n{-abs(scale)}\n".encode("ascii")
    with path.open("rb") as src:
        if path.suffix == ".pfm" and src.read(offset) == header:
            return path
        src.seek(offset)
        with work.open("wb") as dst:
            dst.write(header)
            while block := src.read(1 << 20):
                if scale > 0:
                    words = array("f")
                    words.frombytes(block)
                    words.byteswap()
                    block = words.tobytes()
                dst.write(block)
    return work


def python_filter(oidn, paths, infos, destination):
    import numpy as np

    images = {}
    w, h = infos[0][:2]
    for name, path, (_, _, scale, offset) in zip(("color", "albedo", "normal"), paths, infos):
        dtype = "<f4" if scale < 0 else ">f4"
        # PFM rows run bottom-up. All four arrays have that same orientation.
        pixels = np.fromfile(path, dtype=dtype, offset=offset).reshape(h, w, 3)
        images[name] = np.ascontiguousarray(pixels * abs(scale), dtype=np.float32)
    images["output"] = np.empty_like(images["color"])

    device = oidn.NewDevice(oidn.DEVICE_TYPE_CPU)
    filt = None
    try:
        oidn.CommitDevice(device)
        filt = oidn.NewFilter(device, "RT")
        for name, pixels in images.items():
            oidn.SetSharedFilterImage(filt, name, pixels, oidn.FORMAT_FLOAT3, w, h)
        if hasattr(oidn, "SetFilterBool"):
            oidn.SetFilterBool(filt, "hdr", True)
        else:
            # The released 0.2.1 wheel wraps OIDN 1.4 but omits its HDR setter.
            # Use the very library in which the wrapper allocated this filter.
            set_bool = oidn.__lib_oidn.oidnSetFilter1b
            set_bool.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_bool]
            set_bool.restype = None
            set_bool(filt, b"hdr", True)
        oidn.CommitFilter(filt)
        oidn.ExecuteFilter(filt)
        error = oidn.GetDeviceError(device)
        code, message = error if isinstance(error, tuple) else (error, "filter execution")
        if code:
            raise RuntimeError(f"OIDN error {code}: {message}")
        with destination.open("wb") as out:
            out.write(f"PF\n{w} {h}\n-1.0\n".encode("ascii"))
            images["output"].astype("<f4", copy=False).tofile(out)
    finally:
        if filt:
            oidn.ReleaseFilter(filt)
        oidn.ReleaseDevice(device)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("beauty", "albedo", "normal", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    paths = (args.beauty, args.albedo, args.normal)
    infos = [pfm_info(path) for path in paths]
    if any(info[:2] != infos[0][:2] for info in infos):
        raise ValueError("all input AOV dimensions must match")
    if args.output.suffix.lower() != ".pfm" or args.output.resolve() in {p.resolve() for p in paths}:
        raise ValueError("output must be a distinct .pfm file")

    with tempfile.TemporaryDirectory(dir=args.output.parent) as work:
        temporary = Path(work) / "beauty.pfm"
        if cli := shutil.which("oidnDenoise"):
            color, albedo, normal = [
                cli_pfm(path, info, Path(work) / f"input_{i}.pfm")
                for i, (path, info) in enumerate(zip(paths, infos))
            ]
            subprocess.run([cli, "--hdr", color, "--alb", albedo,
                            "--nrm", normal, "-o", temporary], check=True)
            backend = "oidnDenoise"
        else:
            try:
                import oidn
            except (ImportError, OSError) as exc:
                shutil.copyfile(args.beauty, temporary)
                backend = f"OIDN unavailable ({exc}), copied raw HDR beauty"
            else:
                python_filter(oidn, paths, infos, temporary)
                backend = "Python oidn"
        if pfm_info(temporary)[:2] != infos[0][:2]:
            raise ValueError("backend returned incorrect image dimensions")
        temporary.replace(args.output)
    print(f"{backend} -> {args.output}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, ImportError, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
