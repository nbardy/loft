#!/usr/bin/env python3
"""Discover and import CC0 Poly Haven and permissively licensed GPUOpen textures."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen
from uuid import UUID
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
POLY = "https://api.polyhaven.com"
GPU = "https://api.matlib.gpuopen.com/api/"
USER_AGENT = "Loft CC0 material importer (fetch_cc0_packs.py; local asset import)"
GPU_LICENSES = {"cc0", "cc0-1.0", "apache-2.0", "mit", "mit public domain"}
POLY_CHANNELS = ("diffuse", "nor_gl", "rough", "displacement", "ao", "arm", "metal")


def request(url):
    if urlsplit(url).scheme != "https":
        raise ValueError(f"expected an HTTPS URL: {url}")
    return urlopen(Request(url, headers={"User-Agent": USER_AGENT}), timeout=60)


def read_json(url):
    with request(url) as response:
        return json.load(response)


def file_md5(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, lambda: hashlib.md5(usedforsecurity=False)).hexdigest()


def download(url, path, md5=None):
    if path.is_file() and (not md5 or file_md5(path) == md5):
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        staged = Path(temp.name)
    try:
        with request(url) as response, staged.open("wb") as output:
            shutil.copyfileobj(response, output)
        if md5 and file_md5(staged) != md5:
            raise ValueError(f"checksum mismatch: {url}")
        staged.replace(path)
    finally:
        staged.unlink(missing_ok=True)


def words(value):
    return re.findall(r"[a-z0-9]+", str(value).casefold())


def matches(query, *fields):
    terms = set(words(query))
    return bool(terms) and terms.issubset(word for field in fields for word in words(field))


def poly_catalog():
    return read_json(f"{POLY}/assets?t=textures")


def poly_maps(catalog, resolution):
    keys = {name.casefold(): maps for name, maps in catalog.items()}
    selected = {}
    for channel in POLY_CHANNELS:
        formats = keys.get(channel, {}).get(resolution, {})
        for ext in ("png", "jpg", "exr"):
            info = formats.get(ext)
            if info and info.get("url"):
                selected[channel] = (ext, info)
                break
    required = {"diffuse", "nor_gl"} | ({"rough"} if "arm" not in selected else set())
    if missing := required.difference(selected):
        raise ValueError(f"Poly Haven {resolution} is missing {', '.join(sorted(missing))}")
    # ARM is needed when any of its channels has no dedicated map.
    if {"ao", "rough", "metal"}.issubset(selected):
        selected.pop("arm", None)
    return selected


def gpu_materials(**params):
    url = GPU + "materials/?" + urlencode({"limit": 500, **params})
    while url:
        page = read_json(url)
        yield from page["results"]
        url = page.get("next")


def gpu_matches(query):
    return [
        material for material in gpu_materials(search=query)
        if material.get("packages") and material.get("license", "").casefold() in GPU_LICENSES
    ]


def gpu_resolve(query, package_id, resolution):
    if package_id:
        package_id = str(UUID(package_id))
        material = next((m for m in gpu_materials() if package_id in m.get("packages", ())), None)
        if material is None:
            raise ValueError(f"no published GPUOpen material lists package {package_id}")
        if material.get("license", "").casefold() not in GPU_LICENSES:
            raise ValueError(f"unsupported GPUOpen license: {material.get('license')!r}")
        return material, read_json(f"{GPU}packages/{package_id}/")

    candidates = gpu_matches(query)
    exact = [m for m in candidates if words(m["title"]) == words(query)]
    candidates = exact or candidates
    if len(candidates) != 1:
        titles = ", ".join(sorted(m["title"] for m in candidates)[:8]) or "none"
        raise ValueError(f"choose one GPUOpen material with --search or --package-id (matches: {titles})")
    material = candidates[0]
    with ThreadPoolExecutor(max_workers=4) as workers:
        packages = list(workers.map(read_json, (f"{GPU}packages/{i}/" for i in material["packages"])))
    for label in (f"{resolution} 8b", f"{resolution} 16b"):
        for package in packages:
            if package.get("label", "").casefold() == label and package.get("status") == "Verified":
                return material, package
    raise ValueError(f"{material['title']} has no verified {resolution} package")


def extract_package(path, destination):
    if destination.is_dir():
        return
    with TemporaryDirectory(dir=destination.parent) as temporary, ZipFile(path) as archive:
        staging = Path(temporary) / "package"
        staging.mkdir()
        for member in archive.infolist():
            name = PurePosixPath(member.filename)
            if (name.is_absolute() or ".." in name.parts or "\\" in member.filename
                    or stat.S_ISLNK(member.external_attr >> 16)):
                raise ValueError(f"unsafe entry in GPUOpen package: {member.filename!r}")
            archive.extract(member, staging)
        staging.replace(destination)


def gpu_texture_folder(document, destination, material_name):
    from PIL import Image
    from import_mtlx import connection, find_surface, mx, read_document
    from import_pbr_pack import discover, normalized_name

    material = read_document(document)
    _, surface = find_surface(material, material_name)
    prefix = normalized_name(document)
    texture_paths = {}
    for port in material.traverseTree():
        if port.getType() != "filename" or not port.getValueString():
            continue
        path = (document.parent / port.getValueString()).resolve()
        if not path.is_relative_to(document.parent.resolve()) or not path.is_file():
            raise ValueError(f"GPUOpen texture is missing from the document folder: {port.getValueString()}")
        stem = normalized_name(path)
        name = stem.removeprefix(prefix + "_") + path.suffix.lower()
        if name in texture_paths and texture_paths[name] != path:
            raise ValueError(f"ambiguous GPUOpen texture: {name}")
        texture_paths[name] = path

    selected = discover(texture_paths, "auto")
    if "albedo" not in selected:
        raise ValueError(f"{document.name} has no recognized base color texture")
    for channel, (name, dx) in selected.items():
        # Preserve the normal convention after removing the publisher's filename prefix.
        label = "nor_dx" if channel == "normal" and dx else channel
        (destination / (label + Path(name).suffix)).symlink_to(texture_paths[name])
    metal = surface.getInput("metalness")
    visited = set()
    # Static metallic materials often specify a constant in their graph.
    # Preserve that value in the texture path when there is no metallic map.
    while metal is not None and metal.getNamePath() not in visited and "metallic" not in selected:
        visited.add(metal.getNamePath())
        source, _ = connection(metal)
        if isinstance(source, mx.Output):
            metal = source
        elif source is not None and source.getCategory() == "constant":
            metal = source.getInput("value")
        else:
            if source is None and metal.getType() == "float" and metal.getValueString():
                value = round(255 * min(1., max(0., float(metal.getValueString()))))
                Image.new("L", (1, 1), value).save(destination / "metallic.png")
            break


def run_importer(script, *options):
    subprocess.run([sys.executable, str(ROOT / "tools" / script), *options], cwd=ROOT, check=True)


def run_pack(args, textures, bundle, name):
    options = [str(textures), "--out-dir", str(bundle), "--name", name,
               "--max-res", str(args.max_res)]
    if args.untile:
        options.append("--untile")
    run_importer("import_pbr_pack.py", *options)
    return [bundle / f"{name}_{scene}.loft" for scene in ("study", "lighting")]


def import_polyhaven(args):
    name = args.asset
    base = f"{POLY}/files/{name}"
    maps = poly_maps(read_json(base), args.res)
    raw = args.out_dir / "raw" / name / args.res
    bundle = args.out_dir / name
    for channel, (ext, info) in maps.items():
        download(info["url"], raw / f"{channel}.{ext}", info.get("md5"))
    # Stage only the selected channels, since the API can change formats over time.
    with TemporaryDirectory(dir=raw) as directory:
        stage = Path(directory)
        for channel, (ext, _) in maps.items():
            filename = f"{channel}.{ext}"
            (stage / filename).symlink_to(raw / filename)
        scenes = run_pack(args, stage, bundle, name)
    return bundle, scenes, {"asset": name, "license": "CC0-1.0", "resolution": args.res,
                            "source_url": f"https://polyhaven.com/a/{name}",
                            "maps": {channel: info for channel, (_, info) in maps.items()}}


def import_gpuopen(args):
    material, package = gpu_resolve(args.query, args.package_id, args.res)
    name = "_".join(words(Path(material["mtlx_filename"]).stem))
    if not name or not name[0].isalpha():
        name = "material_" + name
    raw = args.out_dir / "raw" / name / str(UUID(package["id"]))
    bundle = args.out_dir / name
    archive = raw / "package.zip"
    # A plain ETag from the live service is an MD5. Multipart ETags aren't.
    etag = package.get("etag", "")
    download(package["file_url"], archive, etag if re.fullmatch(r"[a-f0-9]{32}", etag) else None)
    root = raw / "package"
    extract_package(archive, root)
    documents = [p for p in root.rglob("*.mtlx") if p.name == material["mtlx_filename"]]
    if len(documents) != 1:
        raise ValueError(f"expected one {material['mtlx_filename']} in GPUOpen package")
    module = bundle / "materialx"
    selection = material.get("mtlx_material_name")
    options = ["--material", selection] if selection else []
    run_importer("import_mtlx.py", str(documents[0]), "--name", name, "--out-dir", str(module),
                 "--emit-scenes", *options)
    with TemporaryDirectory(dir=raw) as directory:
        stage = Path(directory)
        gpu_texture_folder(documents[0], stage, selection)
        scenes = run_pack(args, stage, bundle, name)
    scenes.extend(module / f"smoke_{name}_{scene}.loft" for scene in ("study", "lighting"))
    return bundle, scenes, {"asset": material["title"], "author": material["author"],
                            "license": material["license"], "package": package,
                            "source_url": f"https://matlib.gpuopen.com/main/materials/all?material={material['id']}"}


def search(source, query):
    if source == "polyhaven":
        for slug, meta in sorted(poly_catalog().items()):
            title = meta.get("name", slug)
            if matches(query, slug, title, meta.get("tags"), meta.get("categories")):
                print(f"{slug}\t{title}\tCC0-1.0")
    else:
        for meta in sorted(gpu_matches(query), key=lambda material: material["title"].casefold()):
            print(f"{meta['title']}\t{meta['author']}\t{meta['license']}")


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, choices=("polyhaven", "gpuopen"))
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--search", metavar="KEYWORD")
    mode.add_argument("--asset", metavar="SLUG")
    mode.add_argument("--query", metavar="KEYWORD")
    mode.add_argument("--package-id", metavar="UUID")
    parser.add_argument("--res", choices=("1k", "2k"), default="1k")
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--loft-bin", default=os.environ.get("LOFT_BIN", "loft"))
    parser.add_argument("--max-res", type=int, default=1024, help="packed table dimension cap")
    parser.add_argument("--untile", action=argparse.BooleanOptionalAction, default=True)
    args = parser.parse_args(argv)
    if args.search is None:
        if args.source == "polyhaven" and not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", args.asset or ""):
            parser.error("Poly Haven import requires --asset SLUG")
        if args.source == "gpuopen" and not (args.query or args.package_id):
            parser.error("GPUOpen import requires --query KEYWORD or --package-id UUID")
        if not args.out_dir:
            parser.error("import requires --out-dir")
        args.out_dir = args.out_dir.expanduser().resolve()
        if not 1 <= args.max_res <= 2048 or args.max_res & (args.max_res - 1):
            parser.error("--max-res must be a power of two from 1 to 2048")
    return args


def main(argv=None):
    args = parse_args(argv)
    try:
        if args.search is not None:
            search(args.source, args.search)
            return 0
        loft = shutil.which(args.loft_bin)
        if loft is None:
            raise ValueError("prebuilt loft executable not found; set LOFT_BIN or --loft-bin")
        importer = {"polyhaven": import_polyhaven, "gpuopen": import_gpuopen}[args.source]
        bundle, scenes, provenance = importer(args)
        for scene in scenes:
            subprocess.run([str(Path(loft).resolve()), "check", str(scene)], cwd=ROOT, check=True)
        (bundle / "source.json").write_text(json.dumps(provenance, indent=2) + "\n", encoding="utf-8")
        print(f"Verified {len(scenes)} scenes in {bundle}")
        return 0
    except (BadZipFile, KeyError, ModuleNotFoundError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"fetch_cc0_packs: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
