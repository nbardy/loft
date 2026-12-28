"""Reject a retimed cut, or a bright prediction block across a dark shot boundary."""
from pathlib import Path
import json
import subprocess
import sys

movie, frames = map(Path, sys.argv[1:3])
plan = json.loads((frames/"plan.json").read_text())
shots = {s["name"]: s for s in plan["shots"]}
names = sys.argv[3:]
# The 96 Hz replay also screens at 24 fps.
fps = 24
width, height = map(int, plan["size"].split("x"))
cols, rows = width//64, height//64
n = cols*rows


def luminance(*args, source=False):
    # Compare the same range and matrix. Area-filter before quantising
    # the means so individual highlights and grain cannot fail the cut.
    transform = "scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int," if source else ""
    transform += f"format=yuv420p10le,extractplanes=y,scale={cols}:{rows}:flags=area,format=gray"
    return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-threads", "1",
                                    *args, "-filter_threads", "1", "-vf", transform, "-an",
                                    "-fps_mode", "passthrough", "-threads", "1", "-f", "rawvideo", "-"])


info = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
    "-show_entries", "frame=pts_time,key_frame", "-of", "json", movie]))["frames"]
decoded = luminance("-i", movie)
pos = 0
for name in names:
    count = shots[name]["frames"]
    if not all(f["key_frame"] for f in info[pos:pos+count]):
        raise ValueError(f"Found a predicted picture in {name}")
    reference = luminance("-framerate", str(fps), "-i", frames/f"{name}-%04d.png", source=True)
    chunk = decoded[pos*n:(pos+count)*n]
    if len(reference) != count*n or len(chunk) != count*n:
        raise ValueError(f"Short print or wrong frame count at {name}")
    errors = [abs(a-b) for a, b in zip(reference, chunk, strict=True)]
    worst = max(errors)
    i = errors.index(worst)
    print(f"{name} · {count} frames, largest 64 px tile error {worst}/255 at frame {i//n}")
    if worst > 5:
        raise ValueError(f"Check {name} frame {i//n}, tile {(i%cols, (i%n)//cols)}")
    pos += count
if len(info) != pos or any(abs(float(f["pts_time"])-i/fps) > .0001 for i, f in enumerate(info)):
    raise ValueError("Unexpected frame count or retimed shot")
