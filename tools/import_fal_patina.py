#!/usr/bin/env python3
"""Import one fal PATINA material into Loft's mipmapped PBR pack."""
import argparse
import base64
import http.client
from importlib.util import find_spec
from io import BytesIO
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parents[1]
MAP_FILES = {
    "basecolor": "basecolor.png",
    "normal": "normal_gl.png",
    "roughness": "roughness.png",
    "metalness": "metallic.png",
    "height": "height.png",
}
MAP_ALIASES = {**{name: name for name in MAP_FILES}, "albedo": "basecolor",
               "metallic": "metalness", "displacement": "height"}
VARIATION_PROMPT = "Create a seamless variation of the reference material."


def http_url(value):
    if not isinstance(value, str) or any(char.isspace() for char in value):
        return None
    try:
        url = urlsplit(value)
        if url.scheme in ("http", "https") and url.hostname and url.username is None:
            return url.scheme, url.hostname, url.port or (443 if url.scheme == "https" else 80)
    except ValueError:
        pass
    return None


def image_url(value):
    if http_url(value):
        return value
    if "://" in value:
        raise ValueError("--image URL must be HTTP(S) without credentials")
    data = Path(value).expanduser().read_bytes()
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        mime = "image/png"
    elif data.startswith(b"\xff\xd8\xff"):
        mime = "image/jpeg"
    else:
        raise ValueError("--image must be a local PNG or JPEG, or an HTTP(S) URL")
    return f"data:{mime};base64,{base64.b64encode(data).decode('ascii')}"


def patina_request(args):
    payload = {"maps": list(MAP_FILES), "output_format": "png"}
    if args.image:
        payload["image_url"] = image_url(args.image)
        if not args.seamless:
            return "fal-ai/patina", payload
    payload["prompt"] = args.prompt if args.prompt is not None else VARIATION_PROMPT
    return "fal-ai/patina/material", payload


def fetch(url, operation, *, key=None, payload=None, timeout=30):
    request = Request(url, data=json.dumps(payload).encode() if payload is not None else None)
    if payload is not None:
        request.add_header("Content-Type", "application/json")
    if key is not None:
        # urllib redirects must never forward the queue credential.
        request.add_unredirected_header("Authorization", f"Key {key}")
    try:
        with urlopen(request, timeout=timeout) as response:
            return response.read()
    except HTTPError as error:
        error.close()
        raise ValueError(f"{operation} returned HTTP {error.code}") from None
    except (URLError, OSError, http.client.HTTPException):
        raise ValueError(f"{operation} failed or timed out") from None


def run_queue(url, payload, key, timeout):
    deadline = time.monotonic() + timeout
    origin = http_url(url)

    def queue_json(target, operation, body=None):
        if http_url(target) != origin:
            raise ValueError(f"{operation} requires a URL on the configured queue origin")
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise ValueError("PATINA queue timed out")
        data = fetch(target, operation, key=key, payload=body, timeout=min(30, remaining))
        if time.monotonic() >= deadline:
            raise ValueError("PATINA queue timed out")
        try:
            result = json.loads(data)
        except (UnicodeError, json.JSONDecodeError):
            raise ValueError(f"{operation} returned invalid JSON") from None
        if not isinstance(result, dict):
            raise ValueError(f"{operation} did not return a JSON object")
        return result

    job = queue_json(url, "PATINA submission", payload)
    status_url = job.get("status_url")
    response_url = job.get("response_url")
    progress = job
    delay = 0.5
    while True:
        status = progress.get("status")
        if progress.get("error") or status in ("FAILED", "CANCELED", "CANCELLED"):
            raise ValueError("PATINA queue request failed")
        if status == "COMPLETED":
            print("PATINA queue: COMPLETED", file=sys.stderr, flush=True)
            result = queue_json(progress.get("response_url") or response_url, "PATINA result")
            if result.get("error"):
                raise ValueError("PATINA result reported a failed request")
            return job.get("request_id"), result
        if status not in ("IN_QUEUE", "IN_PROGRESS") and not (progress is job and status is None):
            raise ValueError("PATINA queue returned an unknown status")
        print("PATINA queue: " + ("IN_PROGRESS" if status == "IN_PROGRESS" else "IN_QUEUE"),
              file=sys.stderr, flush=True)
        time.sleep(max(0, min(delay, deadline - time.monotonic())))
        delay = min(delay * 2, 8)
        progress = queue_json(status_url, "PATINA status")


def map_urls(result):
    if "maps" in result:
        maps = result["maps"]
    elif "images" in result:
        images = result["images"]
        if not isinstance(images, list) or not all(isinstance(image, dict) for image in images):
            raise ValueError("PATINA images must be a list of image objects")
        # fal includes an untagged preview texture alongside the tagged maps.
        maps = [(image.get("map_type"), image) for image in images]
    else:
        maps = result

    if isinstance(maps, dict):
        maps = maps.items()
    elif "maps" in result:
        raise ValueError("PATINA maps must be an object")
    urls = {}
    for label, image in maps:
        if not isinstance(label, str):
            continue
        channel = MAP_ALIASES.get(re.sub(r"[ _-]", "", label.lower()))
        if channel is None:
            continue
        if channel in urls:
            raise ValueError(f"PATINA returned multiple {channel} maps for a single material")
        url = image.get("url") if isinstance(image, dict) else image
        if not http_url(url):
            raise ValueError(f"PATINA returned an invalid {channel} map URL")
        urls[channel] = url
    if missing := MAP_FILES.keys() - urls.keys():
        raise ValueError(f"PATINA response is missing maps: {', '.join(sorted(missing))}")
    return urls


def download_maps(stage, urls, key):
    from PIL import Image

    size = None
    credential = key.encode()
    for channel, filename in MAP_FILES.items():
        data = fetch(urls[channel], f"PATINA {channel} download")
        if credential in data:
            raise ValueError(f"PATINA {channel} download contains the queue credential")
        try:
            with Image.open(BytesIO(data)) as image:
                image.load()
                if size is not None and image.size != size:
                    raise ValueError(f"PATINA {channel} dimensions differ from basecolor")
                size = image.size
                path = stage / filename
                # Retain PNG samples and bit depth, including 16-bit scalar maps.
                if image.format == "PNG":
                    path.write_bytes(data)
                else:
                    image.info.clear()
                    image.save(path, format="PNG")
        except (OSError, Image.DecompressionBombError) as error:
            raise ValueError(f"could not save PATINA {channel} as PNG: {error}") from None


def import_material(args, endpoint, payload, key, redact):
    request_id, result = run_queue(f"{args.api_base}/{endpoint}", payload, key, args.timeout)
    urls = map_urls(result)
    # Redact reflected credentials before JSON escaping, including in returned URLs.
    meta = {
        "endpoint": endpoint,
        "prompt": payload.get("prompt"),
        "request_id": request_id,
        "seed": result.get("seed"),
        "map_urls": {channel: redact(url) for channel, url in urls.items()},
    }
    for field in ("request_id", "seed", "prompt"):
        value = meta[field]
        if isinstance(value, str):
            meta[field] = redact(value)
        elif not isinstance(value, int):
            meta[field] = None

    env = os.environ.copy()
    env.pop("FAL_KEY", None)

    def run_tool(command, operation):
        completed = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True)
        if completed.stdout:
            print(redact(completed.stdout), end="", flush=True)
        if completed.stderr:
            print(redact(completed.stderr), end="", file=sys.stderr, flush=True)
        if completed.returncode:
            raise ValueError(f"{operation} exited with status {completed.returncode}")

    out = args.out_dir.resolve()
    raw = out / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=f".{args.name}-", dir=raw) as directory:
        stage = Path(directory)
        download_maps(stage, urls, key)
        (stage / "patina_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        run_tool([
            sys.executable, str(ROOT / "tools/import_pbr_pack.py"), str(stage),
            "--out-dir", str(out), "--name", args.name, "--tile-mm", str(args.tile_mm),
            "--height-mm", str(args.height_mm), "--thickness-mm", str(args.thickness_mm),
            "--normal-convention", args.normal_convention, "--max-res", str(args.max_size),
            "--untile",
        ], "Loft PBR import")
        destination = raw / args.name
        destination.mkdir(exist_ok=True)
        for filename in (*MAP_FILES.values(), "patina_meta.json"):
            (stage / filename).replace(destination / filename)

    loft_bin = os.environ.get("LOFT_BIN")
    sibling = ROOT.parent / "loft-v1-rc/target/lab/loft"
    if loft_bin or sibling.is_file():
        executable = str(Path(loft_bin).expanduser().resolve()) if loft_bin else str(sibling)
        for tag in ("study", "lighting"):
            run_tool([executable, "check", str(out / f"{args.name}_{tag}.loft")], "Loft check")
    else:
        print("Set LOFT_BIN to validate the generated scenes with loft check.", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompt", help="material description or reference variation prompt")
    parser.add_argument("--image", help="local PNG/JPEG or an HTTP(S) URL")
    parser.add_argument("--seamless", action="store_true", help="generate a variation of --image")
    parser.add_argument("--out-dir", type=Path, default=Path("out/patina"))
    parser.add_argument("--name", default="patina")
    parser.add_argument("--tile-mm", type=float, default=500)
    parser.add_argument("--height-mm", type=float, default=12)
    parser.add_argument("--thickness-mm", type=float, default=0)
    parser.add_argument("--normal-convention", choices=("auto", "gl", "dx"), default="auto")
    parser.add_argument("--untile", action="store_true", dest=argparse.SUPPRESS,
                        help="enable Loft stochastic sampling (already enabled)")
    parser.add_argument("--max-size", type=int, default=1024, help="power-of-two cap for packed dimensions")
    parser.add_argument("--api-base", default="https://queue.fal.run")
    parser.add_argument("--timeout", type=float, default=600, help="queue deadline in seconds")
    parser.add_argument("--dry-run", action="store_true", help="print the endpoint and JSON request")
    args = parser.parse_args()
    key = os.environ.get("FAL_KEY")

    def redact(message):
        return message.replace(key, "[REDACTED]") if key else message

    if not args.dry_run and not key:
        print("FAL_KEY is required for a live PATINA request. Run export FAL_KEY=... with your fal API key.",
              file=sys.stderr)
        print("Use --dry-run to inspect the request without a key.", file=sys.stderr)
        return 2
    try:
        if not args.dry_run and any(not 33 <= ord(char) <= 126 for char in key):
            raise ValueError("FAL_KEY must contain only printable ASCII without spaces")
        if args.prompt is not None and not args.prompt.strip():
            raise ValueError("--prompt must contain a material description")
        if not (args.prompt or args.image):
            raise ValueError("supply --prompt or --image")
        if args.seamless and not args.image:
            raise ValueError("--seamless requires --image")
        if args.image and args.prompt and not args.seamless:
            raise ValueError("--prompt with --image requires --seamless")
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]*", args.name):
            raise ValueError("--name must use letters, digits, hyphens or underscores")
        if not (1 <= args.max_size <= 2048 and not args.max_size & (args.max_size - 1)):
            raise ValueError("--max-size must be a power of two from 1 to 2048")
        if not (1e-6 <= args.tile_mm <= 1e9 and 0 <= args.height_mm <= 10000
                and 0 <= args.thickness_mm <= 1e6):
            raise ValueError("invalid --tile-mm, --height-mm or --thickness-mm")
        if not (math.isfinite(args.timeout) and args.timeout > 0):
            raise ValueError("--timeout must be a positive number of seconds")
        args.api_base = args.api_base.rstrip("/")
        if not http_url(args.api_base) or any(char in args.api_base for char in "?#"):
            raise ValueError("--api-base must be an HTTP(S) URL without credentials, query or fragment")
        endpoint, payload = patina_request(args)
        if args.dry_run:
            print(redact(f"{args.api_base}/{endpoint}"))
            print(redact(json.dumps(payload, indent=2)))
        else:
            if any(find_spec(module) is None for module in ("PIL", "numpy")):
                raise ValueError("run with uv run --no-project --with pillow --with numpy python")
            import_material(args, endpoint, payload, key, redact)
    except (OSError, ValueError, ImportError) as error:
        print(redact(f"PATINA import: {error}"), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
