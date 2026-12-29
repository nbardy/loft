"""Render the 18 second Fern Bank sequence with loft-tools serve. No image processing."""
from argparse import ArgumentParser
from math import cos, pi, radians, sin
from pathlib import Path
from subprocess import PIPE, Popen
from tempfile import TemporaryDirectory
from time import monotonic, sleep
from urllib.error import HTTPError
from urllib.request import urlopen
import json
import re
import shutil
import socket

# Name, duration in frames, scene time in seconds, playback rate, camera endpoints.
# Each pose is eye xyz in metres, yaw and pitch in degrees, focal length in mm,
# subject distance in metres and pupil diameter in mm. Time is independent of travel.
CUTS = (
    ("Approach", 108, 0, 0.78,
     (0.779, 1.548, 4.645, 3.12, -2.741, 22.341, 7.79, 5.8),
     (0.454, 1.297, 3.005, 2.32, -2.434, 22.341, 6.483, 5.8)),
    ("Cataract", 72, 3.51, 0.57,
     (-0.146, 0.862, -3.175, 6.167, -3.918, 43.5, 7.46, 8.1),
     (-0.019, 0.562, -3.836, 7.227, -4.44, 43.5, 6.826, 8.1)),
    ("Dace", 96, 1.41, 0.68,
     # Enter downstream of the ribbon grass. The old path let a
     # 23 mm near crossing obscure a third of the shot for several frames.
     (-0.146, -0.478, -1.236, -94.51, -7.32, 26.84, 0.584, 3.2),
     (-0.159, -0.405, -1.503, -116.8, -3.37, 28.12, 0.633, 3.2)),
    ("Window", 72, 4.13, 0.54,
     (0.295, -0.243, -0.132, 8.11, -31.12, 20, 2.36, 0.84),
     (0.213, -0.156, -0.339, 2.861, -55.48, 20, 2.74, 0.84)),
    ("Return", 84, 5.75, 0.78,
     (0.262, 0.182, -0.163, 3.79, -28.4, 20, 4.42, 4.8),
     (0.098, 0.736, -0.735, 2.89, -6.42, 20, 4.64, 4.8)),
)
FPS = 24
TOTAL = sum(c[1] for c in CUTS)


def frame(index):
    for shot, count, start, rate, first, last in CUTS:
        if index >= count:
            index -= count
            continue
        t = index / (count - 1)
        # Keep moving into and out of each cut. The slowest speed is 50.6% of mean.
        u = t - .494 * sin(2 * pi * t) / (2 * pi)
        x, y, z, yaw, pitch, mm, focus, diameter = (
            a + u * (b - a) for a, b in zip(first, last)
        )
        a, b = radians(yaw), radians(pitch)
        axes = dict(subject=5, width=36 * focus / mm, yaw=yaw, pitch=pitch,
                    focal_mm=mm, aperture_mm=diameter, season_s=start + rate * index / FPS,
                    aim_x=x-focus*sin(a)*cos(b), aim_y=y-focus*sin(b), aim_z=z-focus*cos(a)*cos(b))
        # A separate, lower sun for the fish portrait opens the silver flank to camera.
        if shot == "Dace":
            axes.update(sun_yaw=19, sun_pitch=47.162, sky=1.382)
        return shot, axes
    raise IndexError(index)


def stage(folder, samples):
    """Expand just the five eye passes for the server, which lacks CLI --repeat."""
    scene = Path(__file__).resolve().parent
    dest = folder / "scenes" / scene.name
    dest.mkdir(parents=True)
    (folder / "stdlib").symlink_to(scene.parents[1] / "stdlib", target_is_directory=True)
    for source in scene.glob("*.wgsl"):
        shutil.copyfile(source, dest / source.name)
    text = (scene / "main.loft").read_text()
    # Render attachments clear on first write. Sharing depth on the second
    # lens sample keeps stale silhouettes. Each ray needs a fresh target.
    depth = "target NearZ: depth32f view"
    lo = text.index("  pass open_sample ")
    hi = text.index("  pass film ")
    block = text[lo:hi]
    if text.count(depth) != 1 or block.count("NearZ]") != 1 or block.count("NearZ,") != 1:
        raise ValueError("Expected a single NearZ declaration, writer and reader")
    passes = []
    depths = []
    for i in range(samples):
        depths.append(f"target NearZ_{i}: depth32f view")
        body = re.sub(r"^  pass (\w+) ", rf"  pass \1_{i} ", block, flags=re.M)
        body = body.replace("NearZ]", f"NearZ_{i}]").replace("NearZ,", f"NearZ_{i} as NearZ,")
        passes.append(body)
    script = text[:lo].replace(depth, "\n".join(depths)) + "".join(passes) + text[hi:]
    path = dest / "main.loft"
    path.write_text(script)
    return path


def capture(args, path):
    defaults = {k: float(v) for k, v in re.findall(
        r"^param (\w+): f = ([\d.\-]+) ", path.read_text(), re.M
    )}
    args.out.mkdir(exist_ok=True, parents=True)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def send(route, obj):
        try:
            with urlopen(f"http://127.0.0.1:{port}/{route}", json.dumps(obj).encode(), timeout=90) as r:
                return json.load(r)
        except HTTPError as err:
            raise RuntimeError(err.read()[:2048]) from err

    command = [args.bin, "serve", path, "--size", args.size, "--port", str(port),
               "--out-dir", args.out.resolve(), "--idle-timeout", "90"]
    with Popen(command, stdout=PIPE) as server:
        try:
            if not json.loads(server.stdout.readline()).get("ready"):
                raise RuntimeError("loft-tools did not start")
            for i in range(args.first, args.end):
                shot, axes = frame(i)
                # Each eye ray covers one stratum of the output pixel.
                # Leave all shadow and reflection chart footprints intact.
                axes["pixel_width"] = args.samples ** -.5
                # Reset every live input on every frame, including across cuts.
                if axes.keys() - defaults.keys():
                    raise ValueError(axes.keys() - defaults.keys())
                name = f"f{i:04d}.png"
                params = dict(size=args.size, out=name, live=defaults | axes)
                begin = monotonic()
                result = send("render", params)
                log = dict(input=params, output=result, shot=shot, samples=args.samples)
                (args.out / (name + ".json")).write_text(json.dumps(log, indent=2))
                metrics = result["metrics"]
                if not metrics["finite_ok"] or metrics["non_finite_hits"] or result.get("warnings"):
                    raise ValueError(f"Inspect {name}.json")
                if not (args.out / name).is_file():
                    raise FileNotFoundError(name)
                print(shot, i, flush=True)
                # Keep average demand within the declared cooperative share.
                budget = metrics["gpu_ms"] / (10 * args.gpu_percent)
                sleep(max(0., budget - (monotonic() - begin)))
        finally:
            if server.poll() is None:
                send("quit", {})


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("--out", required=True, type=Path)
    cli.add_argument("--bin", type=Path, default=Path("target/lab/loft-tools"))
    cli.add_argument("--size", default="1280x720")
    cli.add_argument("--first", type=int, default=0)
    cli.add_argument("--end", type=int, default=TOTAL, help="exclusive frame index")
    cli.add_argument("--samples", type=int, default=9)
    cli.add_argument("--gpu-percent", type=int, default=45)
    args = cli.parse_args()
    if not 0 <= args.first < args.end <= TOTAL:
        cli.error(f"require 0 <= first < end <= {TOTAL}")
    if not 1 <= args.gpu_percent <= 100 or not 1 <= args.samples <= 33:
        cli.error("GPU share must be 1–100 and samples 1–33")
    with TemporaryDirectory(prefix="fern-bank-") as directory:
        capture(args, stage(Path(directory), args.samples))
