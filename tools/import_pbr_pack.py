#!/usr/bin/env python3
"""Import one repeatable PBR exemplar into a prebuilt Loft's authored tables."""
import argparse
import json
import math
from pathlib import Path
import re
from statistics import NormalDist
import struct
import subprocess
import sys
from contextlib import contextmanager
from tempfile import NamedTemporaryFile, TemporaryDirectory
from zipfile import ZipFile

import numpy as np
from PIL import Image

IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".tif", ".tiff", ".webp", ".tga", ".bmp", ".exr"}
CHANNELS = {
    "albedo": ("base_color", "basecolor", "albedo", "diffuse", "diff", "color", "colour", "col"),
    "normal": ("normal_gl", "nor_gl", "normal_dx", "nor_dx", "normal_opengl", "normal_directx",
               "normal", "normals", "nrm", "nor"),
    "roughness": ("roughness", "rough"),
    "gloss": ("smoothness", "glossiness", "gloss"),
    "metallic": ("metallic", "metalness", "metal"),
    "ao": ("ambient_occlusion", "ambientocclusion", "occlusion", "ao"),
    "height": ("displacement", "disp", "height", "bump"),
    "opacity": ("opacity", "alpha", "cutout"),
    "thickness": ("thickness", "translucency", "transmission"),
    "coat": ("clear_coat", "clearcoat", "coat"),
    "arm": ("ao_rough_metal", "occlusion_roughness_metallic", "arm", "orm", "aorm", "occlusionroughnessmetallic"),
    "rma": ("rma", "roughnessmetallicao"),
    "mask": ("maskmap", "mask_map"),
}
PATTERNS = sorted(
    [(key, alias, re.compile(rf"(?:^|_){alias}(?:_|$)"))
     for key, aliases in CHANNELS.items() for alias in aliases],
    key=lambda item: -len(item[1]),
)
NORMAL = NormalDist()
Z_BINS = np.array([NORMAL.cdf(z) for z in np.linspace(-3, 3, 256)])


def normalized_name(path):
    stem = re.sub(r"([a-z])([A-Z])", r"\1_\2", Path(path).stem)
    return re.sub(r"[^a-z0-9]+", "_", stem.lower()).strip("_")


@contextmanager
def source_files(path):
    if path.is_dir():
        yield sorted(str(p.relative_to(path)) for p in path.rglob("*") if p.is_file()), lambda name: (path / name).open("rb")
    elif path.is_file() and path.suffix.lower() == ".zip":
        with ZipFile(path) as archive:
            yield sorted(i.filename for i in archive.infolist() if not i.is_dir()), archive.open
    else:
        raise ValueError("input must be a texture directory or ZIP archive")


def discover(names, normal_convention):
    found = {}
    for name in names:
        if Path(name).suffix.lower() not in IMAGE_EXTENSIONS or any(
            part.startswith((".", "__MACOSX")) for part in Path(name).parts
        ):
            continue
        stem = normalized_name(name)
        for key, alias, pattern in PATTERNS:
            if not pattern.search(stem):
                continue
            dx = bool(re.search(r"(?:^|_)(?:dx|directx|direct_x)(?:_|$)", stem))
            gl = bool(re.search(r"(?:^|_)(?:gl|opengl|open_gl)(?:_|$)", stem))
            preferred = "gl" if normal_convention == "auto" else normal_convention
            normal_rank = 2 if (gl and preferred == "gl") or (dx and preferred == "dx") else int(not (dx or gl))
            res = re.findall(r"(?:^|_)([0-9]+)k(?:_|$)", stem)
            rank = (normal_rank if key == "normal" else 0, int(res[-1]) if res else 0, -CHANNELS[key].index(alias))
            found.setdefault(key, []).append((rank, name, dx))
            break
    result = {}
    for key, candidates in found.items():
        candidates.sort(reverse=True)
        if len(candidates) > 1 and candidates[0][0] == candidates[1][0]:
            raise ValueError(f"ambiguous {key}: {candidates[0][1]} and {candidates[1][1]}; supply one material")
        _, name, dx = candidates[0]
        result[key] = (name, dx)
    if not result:
        raise ValueError("no recognized PBR maps")
    return result


def read_image(source, suffix):
    if suffix == ".exr":
        import OpenEXR
        with NamedTemporaryFile(suffix=".exr") as tmp:
            tmp.write(source.read())
            tmp.flush()
            with OpenEXR.File(tmp.name) as image:
                channels = image.channels()
                if "RGBA" in channels:
                    return channels["RGBA"].pixels.astype(np.float32)
                if "RGB" in channels:
                    return channels["RGB"].pixels.astype(np.float32)
                if len(channels) == 1:
                    return next(iter(channels.values())).pixels.astype(np.float32)[..., None]
                raise ValueError("EXR needs RGB, RGBA, or one scalar channel")
    with Image.open(source) as image:
        if image.mode in {"I;16", "I;16B", "I;16L", "I;16N", "I", "F"}:
            samples = np.asarray(image, dtype=np.float32)[..., None]
            if image.mode != "F":
                samples /= 65535.
            return samples
        if image.mode == "L":
            return np.asarray(image, dtype=np.float32)[..., None] / 255.
        mode = "RGBA" if "A" in image.getbands() or "transparency" in image.info else "RGB"
        return np.asarray(image.convert(mode), dtype=np.float32) / 255.


def srgb_to_linear(x):
    return np.where(x <= .04045, x / 12.92, ((x + .055) / 1.055) ** 2.4)


def linear_to_srgb(x):
    return np.where(x <= .0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - .055)


def resize(x, size):
    if x.shape[1::-1] == size:
        return x
    filter_ = Image.Resampling.BOX if all(old >= new for old, new in zip(x.shape[1::-1], size)) else Image.Resampling.BILINEAR
    return np.stack([np.asarray(Image.fromarray(c.copy()).resize(size, filter_))
                     for c in np.moveaxis(x, -1, 0)], axis=-1)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-8)


def load_material(selected, open_image, args):
    images = {}
    for key, (name, _) in selected.items():
        suffix = Path(name).suffix.lower()
        with open_image(name) as source:
            samples = read_image(source, suffix)
        if not np.isfinite(samples).all():
            raise ValueError(f"non-finite samples in {name}")
        samples = np.clip(samples, 0, 1)
        if key == "albedo":
            rgb = samples[..., :3] if samples.shape[-1] >= 3 else np.repeat(samples, 3, axis=-1)
            images[key] = rgb if args.linear_albedo or suffix == ".exr" else srgb_to_linear(rgb)
            if samples.shape[-1] == 4 and "opacity" not in selected:
                images["opacity"] = samples[..., 3:4]
        elif key == "normal":
            if samples.shape[-1] < 3:
                raise ValueError("normal map must be RGB")
            # PNG byte 128 is neutral. Symmetric signed XY avoids a flat-map bias.
            normal = samples[..., :3]*2 - 1
            neutral = np.isclose(samples[..., :2], 128/255, atol=1e-6)
            normal[..., :2] = np.where(neutral, 0, normal[..., :2])
            if args.normal_convention == "dx" or (args.normal_convention == "auto" and selected[key][1]):
                normal[..., 1] *= -1
            normal[..., 2] = np.maximum(normal[..., 2], 1e-6)
            images[key] = unit(normal)
        else:
            images[key] = samples if key in {"arm", "rma", "mask"} else samples[..., :1]

    for packed, channels in (
        ("arm", ("ao", "roughness", "metallic")),
        ("rma", ("roughness", "metallic", "ao")),
        ("mask", ("metallic", "ao", None, "gloss")),
    ):
        if packed in images:
            data = images.pop(packed)
            if data.shape[-1] < len(channels):
                raise ValueError(f"{packed} requires {len(channels)} channels")
            for index, name in enumerate(channels):
                if name is not None and name not in selected:
                    images.setdefault(name, data[..., index:index+1])
    if "roughness" not in selected and "gloss" in images and ("gloss" in selected or "roughness" not in images):
        images["roughness"] = 1-images["gloss"]
    images.pop("gloss", None)

    anchor = next(images[key] for key in ("albedo", "normal", "height", "roughness", "metallic",
                                         "ao", "opacity", "thickness", "coat") if key in images)
    size = tuple(min(args.max_res, 1 << (n-1).bit_length()) for n in anchor.shape[1::-1])
    for key, value in {
        "albedo": (.5,.5,.5), "opacity": (1,), "normal": (0,0,1), "height": (.5,),
        "roughness": (.5,), "metallic": (0,), "ao": (1,), "thickness": (1,), "coat": (0,),
    }.items():
        if key in images:
            images[key] = resize(images[key], size)
        else:
            images[key] = np.broadcast_to(np.array(value, dtype=np.float32), (*size[::-1],len(value)))
    # Retain the full averaged normal vector across the whole mip chain.
    # Filtering corrected roughness or unit normals again loses the moments.
    images["roughness"] = images["roughness"] ** 4
    return {key: value[::-1] for key, value in images.items()}, size


def quantize(x):
    return np.rint(np.clip(x, 0, 1)*255).astype(np.uint8)


def color_histogram(rgb):
    gaussian = np.zeros((*rgb.shape[:2], 4), dtype=np.uint8)
    inverse = np.zeros((256, 4), dtype=np.uint8)
    for c in range(3):
        hist = np.bincount(rgb[..., c].ravel(), minlength=256)
        support = np.flatnonzero(hist)
        cdf_center = (np.cumsum(hist)-.5*hist)/hist.sum()
        z = np.array([NORMAL.inv_cdf(cdf_center[v]) for v in support])
        index = np.zeros(256, dtype=np.uint8)
        index[support] = quantize(z/6+.5)
        gaussian[..., c] = index[rgb[..., c]]
        inverse[:, c] = np.rint(np.interp(Z_BINS, cdf_center[support], support)).astype(np.uint8)
    return gaussian, inverse


def mip_rows(maps):
    inverse_luts = []
    while True:
        h, w = maps["height"].shape[:2]
        rows = np.zeros((h, w, 4, 4), dtype=np.uint8)
        rows[..., 0, :3] = quantize(linear_to_srgb(maps["albedo"]))
        rows[..., 0, 3:] = quantize(maps["opacity"])
        n = maps["normal"]
        rows[..., 1, :2] = np.rint(np.clip(unit(n)[..., :2], -1, 1)*127+128).astype(np.uint8)
        length = np.linalg.norm(n, axis=-1, keepdims=True)
        variance = (1 - np.minimum(length, 1)) / np.maximum(length, .001)
        rows[..., 1, 2:] = quantize(np.concatenate(
            (maps["height"], np.minimum(1, maps["roughness"]+variance)**.25), axis=-1))
        rows[..., 2, :] = quantize(np.concatenate(
            [maps[c] for c in ("metallic", "ao", "thickness", "coat")], axis=-1))
        rows[..., 3, :], inverse = color_histogram(rows[..., 0, :3])
        inverse_luts.append(inverse)
        yield rows.tobytes()
        if (w, h) == (1, 1):
            break
        size = max(1, w//2), max(1, h//2)
        maps = {key: resize(value, size) for key, value in maps.items()}
    for inverse in inverse_luts:
        rows = np.zeros((256, 4, 4), dtype=np.uint8)
        rows[:, 3, :] = inverse
        yield rows.tobytes()


def write_graph(path, scenes, header, texels, height_mm):
    """Stream explicit u32 words accepted by the prebuilt loft-tools JSON ABI."""
    out = scenes[0].parent
    with path.open("w") as f:
        f.write('{"scene":'+json.dumps(str(scenes[0]))+',"out_dir":'+json.dumps(str(out))+',"steps":[')
        for index, (scene, tag) in enumerate(zip(scenes, ("study", "lighting"))):
            if index:
                f.write(",")
            step = {"id": tag, "tool": "render", "gate": True, "scene": str(scene)}
            args = {"out": f"{scene.stem}.webp", "size": [640,640], "set": {"pack_height_mm": height_mm}}
            f.write(json.dumps(step)[:-1]+',"args":'+json.dumps(args)[:-1]+',"tables":{')
            f.write('"PbrPackHeaderTable":'+json.dumps([{"u32": n} for n in header[:4]]+list(header[4:])))
            f.write(',"PbrPackTexels":[')
            with texels.open("rb") as data:
                first = True
                while block := data.read(65536):
                    if not first:
                        f.write(",")
                    f.write(",".join('{"u32":%d}' % word for (word,) in struct.iter_unpack("<I", block)))
                    first = False
            f.write("]}}}")
        f.write("]}\n")


def add_pack_options(parser):
    parser.add_argument("--name")
    parser.add_argument("--tile-mm", type=float, default=500)
    parser.add_argument("--height-mm", type=float, default=12)
    parser.add_argument("--thickness-mm", type=float, default=0)
    parser.add_argument("--sss-weight", type=float)
    parser.add_argument("--sss-color", type=float, nargs=3, default=(.58,.76,.39))
    parser.add_argument("--sss-radius-mm", type=float, default=1)
    parser.add_argument("--normal-convention", choices=("auto","gl","dx"), default="auto")
    parser.add_argument("--untile", action="store_true")
    parser.add_argument("--linear-albedo", action="store_true")
    parser.add_argument("--max-res", type=int, default=1024, help="power-of-two dimension cap for JSON uploads")


def import_pack(args):
    args.out_dir = args.out_dir.resolve()
    name = args.name or normalized_name(args.input) or "material"
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]*", name):
        raise ValueError("--name must use letters, digits, hyphens or underscores")
    if not (1 <= args.max_res <= 2048 and not args.max_res & (args.max_res-1)):
        raise ValueError("--max-res must be a power of two from 1 to 2048")
    weight = args.sss_weight if args.sss_weight is not None else float(args.thickness_mm > 0)
    bounded = [(args.tile_mm, 1e-6, 1e9), (args.height_mm, 0, 10000),
               (args.thickness_mm, 0, 1e6), (args.sss_radius_mm, .001, 1e6)]
    bounded.extend((x, 0, 1) for x in (*args.sss_color, weight))
    if any(not lo <= x <= hi for x, lo, hi in bounded):
        raise ValueError("invalid physical scale or SSS setting")
    with source_files(args.input) as (names, open_image):
        selected = discover(names, args.normal_convention)
        maps, (w,h) = load_material(selected, open_image, args)
    out = args.out_dir
    out.mkdir(parents=True, exist_ok=True)
    levels = max(w,h).bit_length()
    header = (w,h,levels,int(args.untile),args.tile_mm,args.height_mm,args.thickness_mm,weight,
              *args.sss_color,args.sss_radius_mm)
    graph = out/f"{name}_render.json"
    with TemporaryDirectory(prefix=f".{name}-", dir=out) as tmp:
        stage = Path(tmp)
        header_file = stage/f"{name}_header.bin"
        header_file.write_bytes(struct.pack("<4I8f", *header))
        texels = stage/f"{name}_texels.bin"
        with texels.open("wb") as f:
            for rows in mip_rows(maps):
                f.write(rows)
        capacity = texels.stat().st_size // 16
        scenes = []
        for tag, schedule in (("study", "pbr_pack_studio"), ("lighting", "pbr_pack_lighting")):
            path = out/f"{name}_{tag}.loft"
            (stage/path.name).write_text(
                f"use stdlib::materials::pbr_pack::{{{schedule}}}\n\nschedule ImportedPack {{\n  {schedule}({capacity})\n}}\n")
            scenes.append(path)
        write_graph(stage/graph.name, scenes, header, texels, args.height_mm)
        for path in (header_file, texels, *scenes, graph):
            (stage/path.name).replace(out/path.name)
    print(f"{name}: {w}×{h}, {levels} mips, {capacity} rows\n{graph}")
    return graph


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    add_pack_options(parser)
    args = parser.parse_args()
    try:
        import_pack(args)
    except ModuleNotFoundError as e:
        if e.name != "OpenEXR":
            raise
        return subprocess.call(["uv","run","--no-project","--with","pillow","--with","numpy",
                                "--with","openexr","python",__file__,*sys.argv[1:]], cwd=Path.cwd())
    except (OSError, ValueError) as e:
        parser.error(str(e))
    return 0


if __name__ == "__main__":
    sys.exit(main())
