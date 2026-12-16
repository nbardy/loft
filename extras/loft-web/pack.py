"""Embed a standard Loft scene and WebGPU inspector into a single HTML file."""
import argparse
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path

SOURCE = Path(__file__).resolve().parent


def url(data, mime="text/javascript"):
    return f"data:{mime};base64,{b64encode(data).decode('ascii')}"


def embed(source, name, data, mime="text/javascript"):
    # Replace only known URLs. Encode every input, even the manifest, so a
    # table name or shader comment can never terminate a script in the page.
    if source.count(name) != 1:
        raise ValueError(f"expected one inspector URL for {name}")
    return source.replace(name, url(data, mime))


def pack(bundle):
    data = bundle.read_bytes()
    manifest = bundle.with_suffix(".json").read_bytes()
    plan = json.loads(manifest)
    if sha256(data).hexdigest() != plan["sha256"]:
        raise ValueError("manifest and Loft bundle do not match")
    frame = plan.get("frame")
    if not frame or "target" not in frame or len(frame["variants"]) != int(bool(frame["shadowSize"])):
        raise ValueError("expected a standard Loft camera, rebuild with --manifest or provide a custom host")

    viewer = embed((SOURCE / "viewer.mjs").read_text(), "./orbit.mjs", (SOURCE / "orbit.mjs").read_bytes())
    page = embed((SOURCE / "index.html").read_text(), "./viewer.mjs", viewer.encode())
    page = embed(page, "loft_web.js", (bundle.parent / "loft_web.js").read_bytes())
    page = embed(page, "loft_web_bg.wasm", (bundle.parent / "loft_web_bg.wasm").read_bytes(), "application/wasm")
    page = embed(page, "view.json", manifest, "application/json")
    return embed(page, "view.loftb", data, "application/octet-stream")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path, help=".loftb beside its .json, loft_web.js and loft_web_bg.wasm")
    parser.add_argument("output", type=Path, help="destination .html file")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html" or args.bundle.suffix != ".loftb":
        parser.error("expected a .loftb input and .html output")
    try:
        args.output.write_text(pack(args.bundle), encoding="utf-8")
    except (OSError, ValueError, KeyError) as error:
        parser.error(str(error))
