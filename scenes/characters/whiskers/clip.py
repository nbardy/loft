"""Render a 2 s, 30 fps clip of a scene, encode SVT-AV1, and make a six-frame sheet. One GPU job.

    python3 clip.py SCENE.loft NAME [FRAMES]

Frames go to ~/git/loft/out/meta/boss/whiskers/clips/NAME/frames/ (lossless PNG), the clip to
clips/NAME.mp4, the six evenly spaced frames to clips/NAME_six.webp. Time of frame k is k/30 s.
The job is taken through agent-build --gpu (short) unless already inside it."""
import os, subprocess, sys, json
from pathlib import Path

LOFT = Path.home() / "git/loft"
BIN = LOFT / "target/release/loft"
OUT = LOFT / "out/meta/boss/whiskers/clips"
scene, name = Path(sys.argv[1]).resolve(), sys.argv[2]
frames = int(sys.argv[3]) if len(sys.argv) > 3 else 60

if not os.environ.get("CLIP_IN_SLOT"):
    os.environ["CLIP_IN_SLOT"] = "1"
    cmd = [str(Path.home() / ".local/bin/agent-build"), "--gpu", "--max-wait", "90", "--max-minutes", "5",
           f"whiskers clip {name}: {frames} frames of {scene.name}", sys.executable, *sys.argv]
    sys.exit(subprocess.run(cmd).returncode)

from PIL import Image  # noqa: E402

fr = OUT / name / "frames"
fr.mkdir(parents=True, exist_ok=True)
r = subprocess.run([str(BIN), "clip", str(scene), "--out", str(fr), "--size", "960x720", "--frames", str(frames), "--fps", "30",
                    "--start", "0", "--aov", "beauty", "--json", str(OUT / name / "timing.json"),
                    "--max-build-ms", "60000", "--max-frame-ms", "3000"], cwd=scene.parent, capture_output=True, text=True)
print((r.stdout + r.stderr)[-600:])
pngs = sorted(fr.glob("frame_*.png"))
if not pngs:
    sys.exit("no frames")
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "30", "-i", str(fr / "frame_%03d.png"), "-c:v", "libsvtav1",
                "-preset", "10", "-crf", "42", "-pix_fmt", "yuv420p", str(OUT / f"{name}.mp4")], check=True)
idx = [round(i * (len(pngs) - 1) / 5) for i in range(6)]
W, H = 640, 480
sheet = Image.new("RGB", (3 * W, 2 * H))
for k, i in enumerate(idx):
    im = Image.open(pngs[i]).convert("RGB").resize((W, H), Image.Resampling.LANCZOS)
    sheet.paste(im, ((k % 3) * W, (k // 3) * H))
sheet.save(OUT / f"{name}_six.webp", quality=95)
print("frames at", [f"{i / 30:.2f}s" for i in idx])
print("mp4", OUT / f"{name}.mp4")
print("six", OUT / f"{name}_six.webp")
