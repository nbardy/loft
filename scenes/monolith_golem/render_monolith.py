#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Capture the Round 1 camera study and check the native HDR results."""

import argparse
from contextlib import contextmanager
import json
from pathlib import Path
import shutil
import socket
import subprocess
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from PIL import Image, ImageChops, ImageDraw, ImageFont

SCENE = Path(__file__).resolve().parent
ROOT = SCENE.parents[1]
QUARTER = 7.31
VIEWS = [
    {"label": "Front", "t": 0},
    {"label": "Hero 3/4", "t": QUARTER},
    {"label": "Profile", "t": 2},
    {"label": "2.5× Face / Shoulder PBR Close-Up", "t": QUARTER, "crop": [.292, .176, .692, .576]},
]


@contextmanager
def studio(binary, output, wait_minutes, *, scene=SCENE / "main.loft", gpu=("--gpu",)):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    if shutil.which("agent-build") is None:
        raise RuntimeError("agent-build is required to serialize native GPU work")
    command = [
        "agent-build", *gpu, "--max-wait", str(wait_minutes), "--",
        binary, "serve", scene,
        "--port", str(port), "--size", "512x512", "--out-dir", output, "--idle-timeout", "60",
    ]

    def post(endpoint, payload=None):
        data = json.dumps(payload or {}, separators=(",", ":")).encode()
        request = Request(
            f"http://127.0.0.1:{port}/{endpoint}", data,
            headers={"Content-Type": "application/json"}, method="POST",
        )
        try:
            with urlopen(request, timeout=120) as response:
                result = json.load(response)
        except HTTPError as error:
            raise RuntimeError(f"{endpoint}: {error.read().decode()}") from error
        if result.get("error") or result.get("status") == "fail":
            raise RuntimeError(result)
        return result

    with subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE, text=True) as proc:
        ready = None
        try:
            for line in proc.stdout:
                print(line.rstrip(), flush=True)
                if line.startswith("{") and json.loads(line).get("ready"):
                    ready = json.loads(line)
                    break
            else:
                raise RuntimeError(f"loft-tools exited before startup ({proc.wait()})")
            post.ready = ready
            yield post
        finally:
            if proc.poll() is None:
                try:
                    if ready:
                        post("quit")
                        proc.wait(timeout=10)
                finally:
                    if proc.poll() is None:
                        proc.terminate()


def capture(post, out, **view):
    result = post("render", {
        "out": out, "size": "512x512", "t": QUARTER, "live": {"audit_hdr": 0}, **view,
    })
    if result.get("status") != "ok":
        raise RuntimeError(result)
    return result["metrics"]


def image(path):
    with Image.open(path) as source:
        return source.convert("RGB")


def peak_histogram(picture):
    r, g, b = picture.split()
    return ImageChops.lighter(ImageChops.lighter(r, g), b).histogram()


def save_webp(picture, path):
    picture.save(path, "WEBP", quality=95, method=6)


def label_sheet(picture):
    draw = ImageDraw.Draw(picture)
    font = ImageFont.load_default(size=20)
    for index, view in enumerate(VIEWS):
        x = index % 2 * (picture.width // 2) + 8
        y = index // 2 * (picture.height // 2) + 8
        label = view["label"]
        width = draw.textlength(label, font=font)
        draw.rectangle((x, y, x+width+16, y+32), fill=(23, 28, 34))
        draw.text((x+8, y+4), label, fill=(234, 238, 238), font=font)


def compare(reference, hero, output):
    # The original Quarter view is the lower-left cell of the supplied 2×2 plate.
    cell = reference.width // 2
    quarter = reference.crop((0, cell, cell, 2*cell))
    quarter = quarter.resize(hero.size, Image.Resampling.LANCZOS)
    panel = Image.new("RGB", (hero.width*2, hero.height+54), (23, 28, 34))
    panel.paste(quarter, (0, 54))
    panel.paste(hero, (hero.width, 54))
    draw = ImageDraw.Draw(panel)
    font = ImageFont.load_default(size=24)
    draw.text((20, 15), "Round 1 quarter", fill=(234, 238, 238), font=font)
    draw.text((hero.width+20, 15), "CC0 PBR stone", fill=(234, 238, 238), font=font)
    save_webp(panel, output)


def silhouette_match(reference, clay):
    # Exclude the original label before comparing lossless clay foreground masks.
    size = clay.width
    box = (0, 37, size, size)
    masks = []
    for picture in (reference.crop((0, 0, size, size)), clay):
        bg = Image.new("RGB", picture.size, picture.getpixel((size-1, 0)))
        delta = ImageChops.difference(picture, bg).convert("L").crop(box)
        masks.append(delta.point(lambda value: 255 if value > 15 else 0))
    union = ImageChops.lighter(*masks).histogram()[255]
    intersection = ImageChops.darker(*masks).histogram()[255]
    return {"intersection": intersection, "union": union, "iou": intersection/union}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loft-tools", required=True, type=Path)
    parser.add_argument("--pack", required=True, type=Path, help="rock_pitted_mossy_render.json")
    parser.add_argument("--reference", required=True, type=Path, help="step01_concept_r1.png")
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--gpu-wait-minutes", type=int, default=10)
    args = parser.parse_args()

    tables = json.loads(args.pack.read_text())["steps"][0]["args"]["tables"]
    expected_words = {"PbrPackHeaderTable": 12, "PbrPackTexels": 358740}
    for table, words in expected_words.items():
        if len(tables[table]) != words:
            raise ValueError(f"{table} must contain {words} 32-bit words")
    strokes = json.loads((SCENE / "strokes.json").read_text())
    out = args.out_dir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    report = {}

    with TemporaryDirectory(prefix="monolith-", dir=out) as tmp:
        work = Path(tmp)
        with studio(args.loft_tools.resolve(), work, args.gpu_wait_minutes) as post:
            report["fallback"] = capture(post, "fallback.png")
            capture(post, "audit_fallback.png", live={"audit_hdr": 1})
            report["uploads"] = [post("table", strokes)]
            for table in expected_words:
                report["uploads"].append(post("table", {"table": table, "words": tables[table], "replace": True}))
            capture(post, "clay.png", clay=True)
            report["hero"] = capture(post, "hero.png", size="1024x1024")
            report["sheet"] = capture(post, "views.png", sheet=VIEWS, cols=2)
            capture(post, "audit_hero.png", size="1024x1024", live={"audit_hdr": 1})
            capture(post, "audit_sheet.png", sheet=VIEWS, cols=2, live={"audit_hdr": 1})

        reference = image(args.reference)
        hero = image(work / "hero.png")
        sheet = image(work / "views.png")
        fallback = image(work / "fallback.png")
        report["round1_clay_silhouette"] = silhouette_match(reference, image(work / "clay.png"))
        report["clipped_pixels_252_or_above"] = {
            "hero": sum(peak_histogram(hero)[252:]),
            "sheet": sum(peak_histogram(sheet)[252:]),
            "fallback": sum(peak_histogram(fallback)[252:]),
        }
        report["nonfinite_hdr_pixels"] = {
            name: sum(peak_histogram(image(work / f"audit_{name}.png"))[1:])
            for name in ("hero", "sheet", "fallback")
        }
        save_webp(hero, out / "monolith_hero.webp")
        label_sheet(sheet)
        save_webp(sheet, out / "monolith_sheet.webp")
        compare(reference, hero, out / "monolith_before_after.webp")
        save_webp(hero.convert("L").resize((256, 256), Image.Resampling.LANCZOS), out / "monolith_gray_25pct.webp")

    (out / "monolith_metrics.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    if any(report["nonfinite_hdr_pixels"].values()) or any(report["clipped_pixels_252_or_above"].values()):
        raise SystemExit("HDR or highlight check failed")


if __name__ == "__main__":
    main()
