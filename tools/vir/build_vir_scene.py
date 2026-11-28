# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.4.2", "pillow==12.1.1"]
# ///
"""Build the VIR Grand Course and a fictional GT car as self-contained glTF 2.0 GLBs."""

import argparse
from collections import defaultdict
from dataclasses import dataclass
from io import BytesIO
import hashlib
import json
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image, ImageDraw, ImageFont


DEFAULT_SOURCE = Path.home() / "git/car_self_driving/projects/tracks/vir"
GRID = 4.0
TILE = 400
TILE_STEPS = int(TILE / GRID)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-20)


def loft(xyz):
    """The proper rotation from source east/north/up to Loft's Y-up frame."""
    return xyz[..., [0, 2, 1]] * (1, 1, -1)


@dataclass
class Surface:
    pos: np.ndarray
    uv: np.ndarray
    faces: np.ndarray
    normal: np.ndarray | None = None


def grid_faces(rows, columns):
    grid = np.arange(rows * columns, dtype=np.uint32).reshape(rows, columns)
    a, b = grid[:-1, :-1], grid[:-1, 1:]
    c, d = grid[1:, :-1], grid[1:, 1:]
    return np.stack((a, c, b, b, c, d), axis=-1).reshape(-1, 3)


def surface(pos, uv=None, *, flip=False, faces=None, closed=False):
    rows, columns = pos.shape[:2]
    if uv is None:
        u, v = np.meshgrid(np.linspace(0, 1, columns), np.linspace(0, 1, rows))
        uv = np.stack((u, v), axis=-1)
    faces = grid_faces(rows, columns) if faces is None else faces
    if flip:
        faces = faces[:, ::-1]
    p = np.asarray(pos, dtype=np.float64).reshape(-1, 3)
    # Revolved poles and a disappearing ribbon extension have coincident corners.
    # Remove those faces before accumulating normals, never normalize a zero face.
    a, b, c = p[faces].transpose(1, 0, 2)
    faces = faces[np.linalg.norm(np.cross(b - a, c - a), axis=1) > 1e-12]
    if not len(faces):
        raise ValueError("surface contains no nondegenerate triangles")
    a, b, c = p[faces].transpose(1, 0, 2)
    normals = np.zeros_like(p)
    cross = np.cross(b - a, c - a)
    for corner in faces.T:
        np.add.at(normals, corner, cross)
    if closed:
        normals[:columns] += normals[-columns:]
        normals[-columns:] = normals[:columns]
    # A material can select a subset of the strip. Compact its unused vertices.
    live, indices = np.unique(faces.ravel(), return_inverse=True)
    return Surface(p[live], uv.reshape(-1, 2)[live], indices.reshape(-1, 3), unit(normals[live]))


class Glb:
    def __init__(self):
        self.doc = {
            "asset": {"version": "2.0", "generator": "Loft VIR scene builder"},
            "scene": 0, "scenes": [{"nodes": []}], "nodes": [], "meshes": [],
            "materials": [], "accessors": [], "bufferViews": [],
        }
        self.bin = bytearray()
        self.triangles = 0

    def append(self, collection, row):
        rows = self.doc.setdefault(collection, [])
        rows.append(row)
        return len(rows) - 1

    def view(self, data, **options):
        self.bin.extend(b"\0" * (-len(self.bin) % 4))
        index = self.append("bufferViews", {
            "buffer": 0, "byteOffset": len(self.bin), "byteLength": len(data), **options,
        })
        self.bin.extend(data)
        return index

    def accessor(self, data, kind, component, target, bounds=False):
        view = self.view(data.tobytes(), target=target)
        row = {"bufferView": view, "componentType": component, "count": len(data), "type": kind}
        if bounds:
            row.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())
        return self.append("accessors", row)

    def texture(self, data, mime, name):
        image = self.append("images", {"bufferView": self.view(data), "mimeType": mime, "name": name})
        if "samplers" not in self.doc:
            self.append("samplers", {"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071})
        return self.append("textures", {"source": image, "sampler": 0})

    def material(self, name, color, roughness, metallic=0.0, *,
                 texture=None, coat=None, glass=None, emission=None):
        pbr = {"baseColorFactor": list(color) if len(color) == 4 else [*color, 1.0],
               "metallicFactor": metallic, "roughnessFactor": roughness}
        row = {"name": name, "pbrMetallicRoughness": pbr}
        extensions = {}
        if texture is not None:
            pbr["baseColorTexture"] = {"index": texture}
        if coat is not None:
            extensions["KHR_materials_clearcoat"] = {"clearcoatFactor": coat[0], "clearcoatRoughnessFactor": coat[1]}
        if glass is not None:
            row["alphaMode"] = "BLEND"
            extensions["KHR_materials_transmission"] = {"transmissionFactor": glass}
            extensions["KHR_materials_ior"] = {"ior": 1.52}
        if emission is not None:
            color, strength = emission
            row["emissiveFactor"] = list(color)
            extensions["KHR_materials_emissive_strength"] = {"emissiveStrength": strength}
        if extensions:
            row["extensions"] = extensions
            self.doc["extensionsUsed"] = sorted(set(self.doc.get("extensionsUsed", [])) | extensions.keys())
        return self.append("materials", row)

    def mesh(self, name, groups, *, translation=None, parent=None):
        primitives = []
        for material, parts in groups.items():
            positions = np.concatenate([p.pos for p in parts]).astype("<f4")
            normals = np.concatenate([p.normal for p in parts]).astype("<f4")
            uv = np.concatenate([p.uv for p in parts]).astype("<f4")
            offsets = np.cumsum([0] + [len(p.pos) for p in parts[:-1]])
            faces = np.concatenate([p.faces + offset for p, offset in zip(parts, offsets)]).ravel()
            indices = faces.astype("<u2" if len(positions) <= 65535 else "<u4")
            if not all(np.isfinite(v).all() for v in (positions, normals, uv)):
                raise ValueError(f"{name}: nonfinite vertex attributes")
            if not np.allclose(np.linalg.norm(normals, axis=1), 1, atol=2e-5):
                raise ValueError(f"{name}: normals must be unit length")
            primitives.append({
                "attributes": {
                    "POSITION": self.accessor(positions, "VEC3", 5126, 34962, True),
                    "NORMAL": self.accessor(normals, "VEC3", 5126, 34962),
                    "TEXCOORD_0": self.accessor(uv, "VEC2", 5126, 34962),
                },
                "indices": self.accessor(indices, "SCALAR", 5123 if indices.itemsize == 2 else 5125, 34963),
                "material": material,
            })
            self.triangles += len(indices) // 3
        mesh = self.append("meshes", {"name": name, "primitives": primitives})
        node = {"name": name, "mesh": mesh}
        if translation is not None:
            node["translation"] = list(translation)
        index = self.append("nodes", node)
        if parent is None:
            self.doc["scenes"][0]["nodes"].append(index)
        else:
            self.doc["nodes"][parent].setdefault("children", []).append(index)
        return index

    def write(self, path):
        self.doc["buffers"] = [{"byteLength": len(self.bin)}]
        doc = json.dumps(self.doc, ensure_ascii=True, separators=(",", ":"), allow_nan=False).encode()
        doc += b" " * (-len(doc) % 4)
        self.bin.extend(b"\0" * (-len(self.bin) % 4))
        with path.open("wb") as out:
            out.write(struct.pack("<4sII", b"glTF", 2, 28 + len(doc) + len(self.bin)))
            out.write(struct.pack("<I4s", len(doc), b"JSON"))
            out.write(doc)
            out.write(struct.pack("<I4s", len(self.bin), b"BIN\0"))
            out.write(self.bin)
        return {"triangles": self.triangles, "materials": len(self.doc["materials"]), "bytes": path.stat().st_size}


@dataclass
class Ribbon:
    st: np.ndarray
    asphalt: np.ndarray
    origin: np.ndarray

    def __post_init__(self):
        delta = np.roll(self.st[:, :2], -1, axis=0) - self.st[:, :2]
        self.lengths = np.linalg.norm(delta, axis=1)
        if np.any(self.lengths < 1e-4):
            raise ValueError("degenerate road segment")
        self.total = self.lengths.sum()
        self.s = np.r_[0, np.cumsum(self.lengths)]
        self.fwd = unit(delta)
        self.left = self.fwd[:, ::-1] * (-1, 1)
        previous = np.roll(self.fwd, 1, axis=0)
        cross = previous[:, 0] * self.fwd[:, 1] - previous[:, 1] * self.fwd[:, 0]
        cosine = np.sum(previous * self.fwd, axis=1)
        self.turn = np.arctan2(cross, cosine)
        self.miter = self.left + self.fwd * np.tan(self.turn[:, None] * 0.5)

    def xyz(self, offsets, lifts=0.0):
        xy = self.st[:, None, :2] + offsets[..., None] * self.miter[:, None, :]
        z = self.st[:, 2, None] + offsets * self.st[:, 5, None] + lifts
        return np.dstack((xy, z))

    def strip(self, offsets, lifts=0.0, *, mask=None, flip=False):
        pos = loft(self.xyz(offsets, lifts) - self.origin)
        pos = np.concatenate((pos, pos[:1]))
        d = np.concatenate((offsets, offsets[:1]))
        uv = np.stack((np.broadcast_to(self.s[:, None], d.shape) / 8.0, d / 8.0), axis=-1)
        faces = grid_faces(*pos.shape[:2])
        if mask is not None:
            faces = faces[np.repeat(mask, 2 * (offsets.shape[1] - 1))]
        return surface(pos, uv, faces=faces, flip=flip, closed=True)

    def camera(self, s, lateral, back, height, ahead, fov):
        i = min(int(np.searchsorted(self.s, s, side="right") - 1), len(self.st) - 1)
        t = (s - self.s[i]) / self.lengths[i]
        j = (i + 1) % len(self.st)
        p = self.st[i, :3] * (1 - t) + self.st[j, :3] * t
        eye = p + np.r_[self.left[i] * lateral - self.fwd[i] * back, height]
        target = p + np.r_[self.fwd[i] * ahead, 0.65]
        return {"station": i, "chainage_m": s, "eye": loft(eye - self.origin).tolist(),
                "target": loft(target - self.origin).tolist(), "up": [0, 1, 0], "fov_y_degrees": fov}

    def sample(self, s, offset=0.0, lift=0.0):
        """Periodic banked ribbon samples, including negative start/finish chainage."""
        s = np.asarray(s) % self.total
        i = np.searchsorted(self.s, s, side="right") - 1
        t = (s - self.s[i]) / self.lengths[i]
        j = (i + 1) % len(self.st)
        row = self.st[i] * (1 - t[..., None]) + self.st[j] * t[..., None]
        lateral = self.miter[i] * (1 - t[..., None]) + self.miter[j] * t[..., None]
        return np.concatenate((row[..., :2] + np.asarray(offset)[..., None] * lateral,
                               (row[..., 2] + offset * row[..., 5] + lift)[..., None]), axis=-1)


def load_ribbon(source):
    data = json.loads((source / "vir_grand_v2.json").read_text())
    v1 = json.loads((source / "vir_grand.json").read_text())
    st = np.asarray(data["stations"], dtype=float)
    old = np.asarray(v1["stations"], dtype=float)
    if (data["format"] != "road-ribbon-v1" or data["units"] != "m" or st.shape != old.shape
            or st.ndim != 2 or st.shape[1] != 6 or not np.isfinite(st).all()
            or not np.array_equal(st[:, [0, 1, 2, 5]], old[:, [0, 1, 2, 5]])
            or not np.all((old[:, 3:5] > 0) & (old[:, 3:5] <= st[:, 3:5]))):
        raise ValueError("the v1 asphalt widths and v2 legal band must reference the same valid metre stations")
    datum = re.search(r"E ([\d.]+) m, N ([\d.]+) m; z = NAVD88 \(GEOID12B\) height minus ([\d.]+) m", data["source"])
    if datum is None:
        raise ValueError("road source is missing the UTM/NAVD88 offset")
    origin = (st[:, :3].min(axis=0) + st[:, :3].max(axis=0)) * 0.5
    return Ribbon(st, old[:, 3:5], origin), data, np.array(datum.groups(), dtype=float)


def ground_height(ground, points):
    first, z, valid = ground
    xy = points[:, :2] / GRID - first
    cell = np.floor(xy).astype(int)
    inside = ((cell >= 0) & (cell < np.array(z.shape[::-1]) - 1)).all(axis=1)
    x, y = np.clip(cell, 0, np.array(z.shape[::-1]) - 2).T
    u, v = (xy - np.floor(xy)).T
    a, b, c, d = z[y, x], z[y, x + 1], z[y + 1, x], z[y + 1, x + 1]
    ok = inside & valid[y, x] & valid[y, x + 1] & valid[y + 1, x] & valid[y + 1, x + 1]
    # Use the terrain mesh's diagonal so shoulders and posts hit its triangles.
    near = a + u * (b - a) + v * (c - a)
    far = d + (1 - u) * (c - d) + (1 - v) * (b - d)
    return np.where(ok, np.where(u + v <= 1, near, far), points[:, 2] - 0.75)


def build_road(glb, road, ground):
    asphalt = glb.material("Lidar asphalt", (0.065, 0.069, 0.071), 0.86)
    paved = glb.material("Paved legal runoff", (0.12, 0.12, 0.115), 0.78)
    shoulder = glb.material("Weathered gravel runoff", (0.22, 0.19, 0.15), 0.94)
    red = glb.material("Curb signal red", (0.63, 0.023, 0.018), 0.45)
    white = glb.material("Curb and timing line white", (0.82, 0.81, 0.74), 0.55)

    left, right = road.asphalt.T
    centre = np.zeros_like(left)
    road_groups = {asphalt: [road.strip(np.column_stack((-right, -0.5 * right, centre, 0.5 * left, left)))]}
    curbs = defaultdict(list)
    for sign, column in ((1, 3), (-1, 4)):
        edge = road.asphalt[:, column - 3]
        limit = road.st[:, column]
        # A legal extension can be exactly zero. Keep just the faces with nonzero area.
        off = sign * np.column_stack((edge, limit))
        span = limit - edge
        # Only one triangle survives at an end where the two cross-section vertices coincide.
        faces = grid_faces(len(edge) + 1, 2)
        faces = faces[np.column_stack((span > 0, np.roll(span, -1) > 0)).ravel()]
        if len(faces):
            pos = loft(road.xyz(off) - road.origin)
            uv = np.column_stack((np.repeat(road.s / 8.0, 2), np.append(off, off[:1], axis=0).ravel() / 8.0))
            road_groups.setdefault(paved, []).append(surface(np.append(pos, pos[:1], axis=0), uv,
                faces=faces, flip=sign < 0, closed=True))
        # Authored rumble strips sit above the banked edge and gravel, with positive
        # clearance even when v1 and v2 widths coincide. They do not change the road.
        width = np.full_like(span, 0.86)
        curvature = road.turn / (0.5 * (road.lengths + np.roll(road.lengths, 1)))
        eligible = (curvature * sign > 0.0045) | (curvature * sign < -0.018)
        mask = eligible & np.roll(eligible, -1)
        curb = sign * (edge[:, None] + width[:, None] * np.array([0.02, 0.26, 0.8, 0.98]))
        lift = np.broadcast_to([0.012, 0.055, 0.045, 0.012], curb.shape)
        stripe = (np.floor(0.5 * (road.s[1:] + road.s[:-1]) / 2.4).astype(int) % 2) == 0
        for color, select in ((red, stripe), (white, ~stripe)):
            active = mask & select
            if active.any():
                curbs[color].append(road.strip(curb, lift, mask=active, flip=sign < 0))

        # Extend the gravel from the legal edge down to the measured ground.
        off = sign * np.column_stack((limit, limit + 1.5, limit + 2.2))
        outer = road.xyz(off[:, -1:])[:, 0]
        drop = ground_height(ground, outer) - outer[:, 2]
        lift = np.column_stack((centre, centre - 0.10, drop))
        road_groups.setdefault(shoulder, []).append(road.strip(off, lift, flip=sign < 0))

    # Timing paint bridges the periodic seam. Both sections use the road's bank.
    start = road.xyz(np.column_stack((-right, left)))[0]
    paint = np.stack((start, start + np.r_[road.fwd[0] * 0.42, (road.st[1, 2] - road.st[0, 2]) *
                     0.42 / road.lengths[0]]))
    paint[:, :, 2] += 0.012
    curbs[white].append(surface(loft(paint - road.origin)))

    glb.mesh("VIR Grand Course pavement", road_groups)
    glb.mesh("Kerbs and timing line", curbs)


def ground_grid(source, road, datum_z, tiles):
    """Grid class-2 ground in the same local XY frame as the road. Fill only a short halo."""
    tile_xy = np.array([xy for xy, _ in tiles])
    first = tile_xy.min(axis=0) * TILE_STEPS
    last = (tile_xy.max(axis=0) + 1) * TILE_STEPS
    shape = tuple((last - first + 1)[::-1])
    with np.load(source / "data/points_grand.npz") as cloud:
        ground = cloud["cls"] == 2
        points = np.column_stack([cloud[k][ground] for k in ("x", "y", "z")])
    inside = np.isfinite(points).all(axis=1)
    points = points[inside]
    cells = np.rint(points[:, :2] / GRID).astype(np.int64) - first
    height = points[:, 2] - datum_z
    inside = ((cells >= 0) & (cells < np.array(shape[::-1]))).all(axis=1)
    index = cells[inside, 1] * shape[1] + cells[inside, 0]
    count = np.bincount(index, minlength=np.prod(shape)).reshape(shape)
    z = np.bincount(index, weights=height[inside], minlength=np.prod(shape)).reshape(shape) / np.maximum(count, 1)
    valid = count > 0
    for _ in range(3):
        zz = np.pad(z, 1)
        vv = np.pad(valid, 1)
        total = zz[:-2, 1:-1] + zz[2:, 1:-1] + zz[1:-1, :-2] + zz[1:-1, 2:]
        n = (vv[:-2, 1:-1].astype(np.uint8) + vv[2:, 1:-1] + vv[1:-1, :-2] + vv[1:-1, 2:])
        fill = (~valid) & (n > 0)
        z[fill] = total[fill] / n[fill]
        valid |= fill

    # Remove ground protrusions through the surveyed ribbon. The clamp fades into measured ground
    # outside the shoulders. Work on shared grid vertices so adjacent ortho tiles stay continuous.
    for i, row in enumerate(road.st):
        j = (i + 1) % len(road.st)
        end = road.st[j]
        radius = max(row[3], row[4], end[3], end[4]) + 2.2 + 2.0 * GRID
        lo = np.maximum(np.floor((np.minimum(row[:2], end[:2]) - radius) / GRID).astype(int) - first, 0)
        hi = np.minimum(np.ceil((np.maximum(row[:2], end[:2]) + radius) / GRID).astype(int) - first + 1, shape[::-1])
        xs = (np.arange(lo[0], hi[0]) + first[0]) * GRID - row[0]
        ys = (np.arange(lo[1], hi[1]) + first[1]) * GRID - row[1]
        x, y = np.meshgrid(xs, ys)
        along = x * road.fwd[i, 0] + y * road.fwd[i, 1]
        lateral = x * road.left[i, 0] + y * road.left[i, 1]
        t = np.clip(along / road.lengths[i], 0, 1)
        widths = row[3:5] + t[..., None] * (end[3:5] - row[3:5])
        edge = np.where(lateral >= 0, widths[..., 0], widths[..., 1]) + 2.2
        outside = np.hypot(np.maximum(np.abs(lateral) - edge, 0), along - t * road.lengths[i])
        bed = row[2] + (end[2] - row[2]) * t + (row[5] + (end[5] - row[5]) * t) * lateral - 0.52
        zone = z[lo[1]:hi[1], lo[0]:hi[0]]
        fade = 1.0 - np.clip((outside - GRID) / GRID, 0, 1)
        zone[:] = np.minimum(zone, bed + (1.0 - fade) * np.maximum(zone - bed, 0))
    return first, z, valid


def ortho_tiles(source, road):
    tiles = []
    for path in sorted((source / "data/vgin").glob("tile_*.png")):
        match = re.fullmatch(r"tile_(-?\d+)_(-?\d+)\.png", path.name)
        if match:
            tiles.append((tuple(map(int, match.groups())), path))
    if not tiles:
        raise ValueError("no cached VGIN ortho tiles")
    covered = {xy for xy, _ in tiles}
    required = set(map(tuple, np.floor(road.st[:, :2] / TILE).astype(int)))
    if missing := required - covered:
        raise ValueError(f"missing VGIN tiles on the course: {sorted(missing)}")
    return tiles


def grade_ortho(photo):
    """A fixed albedo grade, with a feathered chroma mask rather than tile normalization."""
    rgb = np.asarray(photo, dtype=np.float32) / 255.0
    r, g, b = rgb.transpose(2, 0, 1)
    saturation = (r - b) / np.maximum(r, 0.01)
    warm = (np.clip((r - g) / 0.045, 0, 1) * np.clip((g - b) / 0.08, 0, 1)
            * np.clip((saturation - 0.18) / 0.10, 0, 1)
            * np.clip((0.60 - saturation) / 0.20, 0, 1)
            * np.clip((0.94 - r) / 0.16, 0, 1))
    # Neutral pavement/roofs retain their chromaticity. No per-tile exposure means
    # a pixel receives the same grade on either side of a georeferenced tile seam.
    base = 0.64 * rgb + 0.015 * (1 - rgb)
    base += 0.075 * (rgb - 0.5) * (1 - np.abs(2 * rgb - 1))
    luma = base @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    meadow = luma[..., None] * np.array([0.66, 0.92, 0.52], dtype=np.float32)
    graded = np.rint(np.clip(base * (1 - warm[..., None]) + meadow * warm[..., None], 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(graded), float(warm.mean())


def build_terrain(glb, road, tiles, ground):
    first, z, valid = ground
    # Differentiate once before splitting tiles so normals agree across texture seams.
    pad = np.pad(z, 1, mode="edge")
    has = np.pad(valid, 1, mode="edge")
    west, east = has[1:-1, :-2], has[1:-1, 2:]
    south, north = has[:-2, 1:-1], has[2:, 1:-1]
    dx = (np.where(east, pad[1:-1, 2:], z) - np.where(west, pad[1:-1, :-2], z)) / (GRID * np.maximum(west.astype(int) + east, 1))
    dy = (np.where(north, pad[2:, 1:-1], z) - np.where(south, pad[:-2, 1:-1], z)) / (GRID * np.maximum(south.astype(int) + north, 1))
    normal = unit(np.stack((-dx, np.ones_like(z), dy), axis=-1))
    groups = {}
    stats = []
    faces = grid_faces(TILE_STEPS + 1, TILE_STEPS + 1)
    ramp = np.linspace(0, 1, TILE_STEPS + 1)
    u, south_to_north = np.meshgrid(ramp, ramp)
    uv = np.stack((u, 1.0 - south_to_north), axis=-1).reshape(-1, 2)
    for (ix, iy), path in tiles:
        gx, gy = np.array((ix, iy)) * TILE_STEPS - first
        window = np.s_[gy:gy + TILE_STEPS + 1, gx:gx + TILE_STEPS + 1]
        live = valid[window].ravel()[faces].all(axis=1)
        if not live.any():
            continue
        points = np.stack(((u + ix) * TILE, (south_to_north + iy) * TILE, z[window]), axis=-1)
        used, indices = np.unique(faces[live].ravel(), return_inverse=True)
        terrain = Surface(loft(points.reshape(-1, 3)[used] - road.origin), uv[used],
                          indices.reshape(-1, 3)[:, ::-1], normal[window].reshape(-1, 3)[used])
        with Image.open(path) as image:
            if image.size != (2000, 2000):
                raise ValueError(f"expected a full georeferenced VGIN tile: {path}")
            photo = image.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS)
        original = np.asarray(photo).mean(axis=(0, 1))
        photo, grass_fraction = grade_ortho(photo)
        encoded = BytesIO()
        photo.save(encoded, format="JPEG", quality=90, subsampling=0)
        # Report the actual decoded embedded image, including JPEG quantization.
        with Image.open(BytesIO(encoded.getvalue())) as decoded:
            pixels = np.asarray(decoded)
            stats.append({"tile": [ix, iy], "source_mean_rgb": original.tolist(),
                          "graded_mean_rgb": pixels.mean(axis=(0, 1)).tolist(),
                          "graded_p05_p95_rgb": np.percentile(pixels, [5, 95], axis=(0, 1)).tolist(),
                          "grass_mask_mean": grass_fraction})
        name = f"VGIN ortho {ix},{iy}"
        texture = glb.texture(encoded.getvalue(), "image/jpeg", name)
        groups[glb.material(name, (1.0, 1.0, 1.0), 0.96, texture=texture)] = [terrain]
    if not groups:
        raise ValueError("no lidar terrain overlaps cached VGIN imagery")
    glb.mesh("VIR lidar terrain and VGIN orthoimagery", groups)
    return {"tiles": stats, "mean_rgb": np.mean([v["graded_mean_rgb"] for v in stats], axis=0).tolist()}


def road_clearance(road, xy):
    """Exact segment distance; check every branch of the Grand Course, not just a station."""
    distance, clearance = [], []
    for points in np.array_split(xy, max(1, int(np.ceil(len(xy) / 192)))):
        delta = points[:, None, :] - road.st[None, :, :2]
        along = np.clip(np.sum(delta * road.fwd, axis=-1), 0, road.lengths)
        lateral = np.sum(delta * road.left, axis=-1)
        d = np.linalg.norm(delta - along[..., None] * road.fwd, axis=-1)
        t = along / road.lengths
        widths = road.st[:, 3:5][None] * (1 - t[..., None]) + np.roll(road.st[:, 3:5], -1, axis=0)[None] * t[..., None]
        edge = np.where(lateral >= 0, widths[..., 0], widths[..., 1]) + 2.2
        distance.append(d.min(axis=1))
        clearance.append((d - edge).min(axis=1))
    return np.concatenate(distance), np.concatenate(clearance)


def build_trees(glb, source, road, ground, datum_z):
    """p90 unclassified returns minus class-2 ground, followed by deterministic peak thinning."""
    with np.load(source / "data/points.npz") as cloud:
        cls = cloud["cls"]
        points = np.column_stack([cloud[k] for k in ("x", "y", "z")])
    if not np.isfinite(points).all():
        raise ValueError("nonfinite source LiDAR point")
    cell = np.floor(points[:, :2] / GRID).astype(np.int64)
    first, last = cell.min(axis=0), cell.max(axis=0)
    shape = tuple((last - first + 1)[::-1])
    index = (cell[:, 1] - first[1]) * shape[1] + cell[:, 0] - first[0]
    g = cls == 2
    count = np.bincount(index[g], minlength=np.prod(shape)).reshape(shape)
    height = np.bincount(index[g], weights=points[g, 2], minlength=np.prod(shape)).reshape(shape) / np.maximum(count, 1)
    valid = count > 0
    for _ in range(3):
        hh, vv = np.pad(height, 1), np.pad(valid, 1)
        total = hh[:-2, 1:-1] + hh[2:, 1:-1] + hh[1:-1, :-2] + hh[1:-1, 2:]
        n = vv[:-2, 1:-1].astype(int) + vv[2:, 1:-1] + vv[1:-1, :-2] + vv[1:-1, 2:]
        fill = ~valid & (n > 0)
        height[fill] = total[fill] / n[fill]
        valid |= fill
    above = cls == 1
    order = np.lexsort((points[above, 2], index[above]))
    ids, z = index[above][order], points[above, 2][order]
    cells, starts, counts = np.unique(ids, return_index=True, return_counts=True)
    def percentile(q):
        rank = (counts - 1) * q
        lo = np.floor(rank).astype(int)
        return z[starts + lo] * (1 - rank + lo) + z[starts + np.ceil(rank).astype(int)] * (rank - lo)
    p90, p10 = percentile(0.9), percentile(0.1)
    canopy_h = p90 - height.ravel()[cells]
    # Class 1 is unclassified, not a vegetation label. Reject unsupported spikes,
    # implausible heights and flat elevated patches (likely roof/bridge returns).
    eligible = (valid.ravel()[cells] & (counts >= 6) & (canopy_h > 3) & (canopy_h < 42)
                & (p90 - p10 > 1.25))
    support = np.zeros(shape, dtype=bool)
    support.ravel()[cells[eligible]] = True
    pad = np.pad(support, 1)
    neighbors = sum(pad[y:y + shape[0], x:x + shape[1]].astype(int) for y in range(3) for x in range(3))
    eligible &= neighbors.ravel()[cells] >= 3
    cells, canopy_h = cells[eligible], canopy_h[eligible]
    coords = np.column_stack((cells % shape[1], cells // shape[1])) + first
    xy = (coords + 0.5) * GRID
    distance, clearance = road_clearance(road, xy)
    radius = np.clip(canopy_h * 0.23, 1.8, 5.8)
    safe = (distance <= 220) & (clearance >= 5 + 1.3 * radius)
    candidates = np.flatnonzero(safe)
    # Tallest crowns win locally; the hash grid makes suppression independent of
    # input file order and costs only nearby comparisons. No invented off-cloud trees.
    candidates = candidates[np.lexsort((cells[candidates], -canopy_h[candidates]))]
    occupied = defaultdict(list)
    selected = []
    for i in candidates:
        key = tuple(np.floor(xy[i] / 16).astype(int))
        spacing = 11.0 if distance[i] < 28 else 3.8
        close = [j for y in range(key[1] - 1, key[1] + 2) for x in range(key[0] - 1, key[0] + 2)
                 for j in occupied[(x, y)]]
        if any(np.linalg.norm(xy[i] - xy[j]) < max(spacing, 11.0 if distance[j] < 28 else 3.8) for j in close):
            continue
        selected.append(i)
        occupied[key].append(i)
    # Retain a geographically distributed sample if a denser future cache is supplied.
    selected.sort(key=lambda i: int(cells[i]))
    if len(selected) > 1600:
        selected = [selected[i] for i in np.linspace(0, len(selected) - 1, 1600).astype(int)]
    trunk = glb.material("tree_trunk", (0.082, 0.048, 0.026), 0.96)
    # 2D canopy tint texture: U = species hue variation, V = vertical crown AO (0=sunlit top, 1=shaded underside).
    u_ramp = np.linspace([175, 228, 138], [242, 224, 168], 64, dtype=np.float32)
    v_ao = np.linspace(1.12, 0.42, 16, dtype=np.float32)[:, None, None]
    palette = np.clip(u_ramp[None] * v_ao, 0, 255).astype(np.uint8)
    stream = BytesIO()
    Image.fromarray(palette).save(stream, format="PNG")
    tint = glb.texture(stream.getvalue(), "image/png", "Canopy hue and AO gradient")
    leaf = [glb.material("Virginia oak maple foliage", (0.052, 0.135, 0.026), 0.90, texture=tint),
            glb.material("Virginia pine foliage", (0.026, 0.092, 0.038), 0.92, texture=tint)]
    groups = defaultdict(list)
    records = []
    for i in selected:
        gx, gy = map(int, coords[i])
        rng = np.random.default_rng(((gx & 0xffffffff) << 32) | (gy & 0xffffffff))
        h, r = float(canopy_h[i]), float(radius[i])
        base_z = float(height.ravel()[cells[i]] - datum_z)
        p = loft(np.r_[xy[i], base_z] - road.origin)
        terrain_y = ground_height(ground, np.array([[*xy[i], base_z]]))[0] - road.origin[2]
        # Sink the trunk to both measured surfaces; do not float above the terrain grid.
        p[1] = min(p[1], terrain_y) - 0.15
        lean = np.array([rng.uniform(-0.04, 0.04) * h, 0.0, rng.uniform(-0.04, 0.04) * h])
        trunk_r = min(0.32, h * 0.015)
        groups[trunk].append(tube(p, p + (0, h * 0.62, 0) + lean, trunk_r, 6, taper=0.52))
        conifer = rng.random() < 0.30
        hue = rng.uniform(.04, .96)
        clusters = 5 if not conifer else 4
        for layer in range(clusters):
            if conifer:
                frac = layer / max(clusters - 1, 1)
                scale_xz = r * (1.05 - 0.62 * frac)
                scale_y = h * (0.20 - 0.03 * frac)
                center = p + lean * (0.5 + 0.5 * frac) + (
                    rng.uniform(-0.10, 0.10) * r, h * (0.34 + 0.50 * frac), rng.uniform(-0.10, 0.10) * r)
            else:
                az = rng.uniform(0, 2 * np.pi) if layer > 0 else 0.0
                off_r = (0.0 if layer == 0 else rng.uniform(0.32, 0.58) * r)
                lift = (0.76 if layer == 0 else rng.uniform(0.46, 0.72)) * h
                scale_xz = r * (0.86 if layer == 0 else rng.uniform(0.54, 0.76))
                scale_y = h * (0.24 if layer == 0 else rng.uniform(0.16, 0.22))
                center = p + lean + (np.cos(az) * off_r, lift, np.sin(az) * off_r)
            foliage = crown(center, (scale_xz, scale_y, scale_xz), rng)
            # Map vertex height within the tree crown to V in [0.05 (top sunlit), 0.95 (underside shadow)].
            rel_y = np.clip((foliage.pos[:, 1] - (p[1] + h * 0.28)) / max(h * 0.72, 1.0), 0.0, 1.0)
            foliage.uv[:, 0] = np.clip(hue + rng.uniform(-0.06, 0.06), 0.02, 0.98)
            foliage.uv[:, 1] = 0.95 - 0.90 * rel_y
            groups[leaf[int(conifer)]].append(foliage)
        records.append({"cell": [gx, gy], "source_xyz_m": [*xy[i].tolist(), base_z],
                        "canopy_height_m": h, "crown_radius_m": r,
                        "road_edge_clearance_m": float(clearance[i]), "track_distance_m": float(distance[i])})
    if not records:
        raise ValueError("no supported trackside canopy found in points.npz")
    before = glb.triangles
    glb.mesh("USGS LiDAR Virginia treelines", groups)
    return {"count": len(records), "triangles": glb.triangles - before, "primitives": len(groups),
            "source_class1_points": int(above.sum()), "supported_cells": len(cells), "trees": records}


def build_furniture(glb, road, ground):
    steel = glb.material("Armco galvanized steel", (0.42, 0.46, 0.49), 0.38, 0.72)
    concrete = glb.material("Pit wall weathered concrete", (0.34, 0.34, 0.31), 0.9)
    black = glb.material("Safety tire charcoal rubber", (0.022, 0.023, 0.024), 0.88)
    red = glb.material("Safety band red", (0.51, 0.025, 0.018), 0.76)
    white = glb.material("Safety band white", (0.63, 0.64, 0.59), 0.80)
    green = glb.material("Timing start lights", (0.018, 0.28, 0.04), 0.3, emission=((0.03, 1.0, 0.09), 1.6))
    groups = defaultdict(list)
    def place(s, d, h=0):
        return loft(road.sample(s, d, h) - road.origin)
    def edge(s, sign):
        return sign * np.interp(np.asarray(s) % road.total, road.s, np.r_[road.st[:, 3 if sign > 0 else 4], road.st[0, 3 if sign > 0 else 4]])
    rail_m, posts = 0, 0
    for lo, hi, sign in ((-200, 680, 1), (270, 660, -1), (-220, -130, -1),
                         (1650, 1850, -1), (2700, 2950, 1), (5480, 5740, 1), (6020, 6260, -1)):
        s = np.linspace(lo, hi, int(np.ceil((hi - lo) / 2)) + 1)
        d = edge(s, sign) + sign * 3.3
        xyz = road.sample(s, d)
        floor = ground_height(ground, xyz)
        # Closed W-beam section: both sides and thin folded edges are real geometry.
        corrugation = np.array([0, .10, .02, .10, 0, -.025, .075, -.005, .075, -.025, 0])
        heights = np.array([.40, .52, .66, .80, .94, .94, .80, .66, .52, .40, .40])
        cross = []
        for lateral, h in zip(corrugation, heights):
            p = road.sample(s, d + sign * lateral)
            p[:, 2] = floor + h
            cross.append(loft(p - road.origin))
        groups[steel].append(surface(np.stack(cross, axis=1), flip=sign < 0))
        for station in np.arange(lo, hi + 0.01, 4):
            d0 = edge(station, sign) + sign * 3.43
            p0 = road.sample(station, d0)
            p0[2] = ground_height(ground, p0[None])[0] + 0.47
            p = loft(p0 - road.origin)
            tangent = unit(place(station + .1, d0) - place(station - .1, d0))
            side = unit(np.cross((0, 1, 0), tangent))
            basis = np.stack((side, (0, 1, 0), tangent))
            groups[steel].append(box(p, (.035, 1.10, .15), basis))
            for t in (-.065, .065):
                groups[steel].append(box(p + tangent * t, (.14, 1.10, .025), basis))
            posts += 1
        rail_m += hi - lo
    # Right side, across the periodic seam. Keep the Jersey base clear of the gravel.
    s = np.linspace(-120, 260, 191)
    d = edge(s, -1) - 2.65
    wall = np.array([[-.32, .0], [-.32, .19], [-.13, .50], [-.10, 1.05],
                     [.10, 1.05], [.13, .50], [.32, .19], [.32, .0], [-.32, .0]])
    groups[concrete].append(surface(np.stack([place(s, d + x, h) for x, h in wall], axis=1)))
    for station in np.arange(-120, 260.1, 4):
        offset = edge(station, -1) - 2.65
        groups[steel].append(tube(place(station, offset, .90), place(station, offset, 3.05), .032, 6))
    for h in (1.15, 1.55, 1.95, 2.35, 2.75, 3.05):
        line = place(s, d, h)
        for a, b in zip(line[:-1], line[1:]):
            groups[steel].append(tube(a, b, .009, 4))
    # Three-high tire stacks at selected braking zones. Rounded ring cross-sections
    # leave real holes; colored middle tires provide safety banding without decals.
    for station, sign in ((455, 1), (2840, 1), (5680, 1), (6180, -1)):
        for k in range(16):
            ss = station + (k - 7.5) * .68
            dd = edge(ss, sign) + sign * 4.1
            point = road.sample(ss, dd)
            point[2] = ground_height(ground, point[None])[0]
            p = loft(point - road.origin)
            for level in range(3):
                tire = turned([(-.12, .19), (-.12, .29), (-.08, .34), (.08, .34), (.12, .29), (.12, .19), (-.12, .19)], 1, 12)
                basis = np.array([[0, 1, 0], [1, 0, 0], [0, 0, -1]])
                groups[(red if k % 6 < 3 else white) if level == 1 else black].append(
                    transform(tire, basis, p + (0, .12 + level * .25, 0)))
    before = glb.triangles
    glb.mesh("Armco pit wall fence and tire stacks", groups)
    barriers = glb.triangles - before

    # An authored timing bridge, not a claim that LiDAR identified its structure.
    bridge = defaultdict(list)
    width = max(road.st[0, 3:5]) + 4.2
    for sign in (-1, 1):
        foot = road.sample(0, sign * width)
        foot[2] = min(foot[2], ground_height(ground, foot[None])[0]) - .15
        bridge[steel].append(tube(loft(foot - road.origin), place(0, sign * width, 6.6), .15, 8))
        for longitudinal in (-.55, .55):
            bridge[steel].append(tube(place(longitudinal, -width, 5.65), place(longitudinal, width, 5.65), .09, 8))
            bridge[steel].append(tube(place(longitudinal, -width, 6.6), place(longitudinal, width, 6.6), .09, 8))
    for a, b in zip(np.linspace(-width, width, 15)[:-1], np.linspace(-width, width, 15)[1:]):
        for ss in (-.55, .55):
            bridge[steel].append(tube(place(ss, a, 5.65), place(ss, b, 6.6), .055, 6))
        bridge[steel].append(tube(place(-.55, a, 6.6), place(.55, a, 6.6), .055, 6))
    sign_image = Image.new("RGB", (1024, 128), (17, 32, 26))
    draw = ImageDraw.Draw(sign_image)
    draw.text((512, 61), "VIR  |  START / FINISH", fill=(223, 232, 208), font=ImageFont.load_default(size=64), anchor="mm")
    stream = BytesIO()
    sign_image.save(stream, format="PNG")
    board = glb.material("VIR timing bridge board", (1, 1, 1), .62, texture=glb.texture(stream.getvalue(), "image/png", "VIR timing board"))
    for ss, flip in ((-.59, True), (.59, False)):
        panel = np.array([[place(ss, -4, 6.45), place(ss, 4, 6.45)], [place(ss, -4, 5.75), place(ss, 4, 5.75)]])
        # Reversing the winding does not reverse lettering. The upstream face
        # needs mirrored U coordinates to read correctly from the driving cameras.
        uv = np.array([[[1, 0], [0, 0]], [[1, 1], [0, 1]]]) if flip else None
        bridge[board].append(surface(panel, uv, flip=flip))
    for d0 in np.linspace(-1.2, 1.2, 5):
        bridge[black].append(ellipsoid(place(0, d0, 5.40), (.17, .17, .17), 12, 6))
        for ss in (-.14, .14):
            bridge[green].append(ellipsoid(place(ss, d0, 5.40), (.11, .11, .11), 12, 6))
    before = glb.triangles
    glb.mesh("VIR start finish timing bridge", bridge)
    return {"barrier_triangles": barriers, "gantry_triangles": glb.triangles - before,
            "armco_length_m": rail_m, "armco_posts": posts, "post_spacing_m": 4}


def box(center, size, basis=None):
    axes = np.eye(3) if basis is None else basis
    half = np.asarray(size) * 0.5
    parts = []
    for axis in range(3):
        u, v = (axis + 1) % 3, (axis + 2) % 3
        x = axes[u] * half[u]
        for sign in (-1, 1):
            p = np.asarray(center) + axes[axis] * half[axis] * sign
            y = axes[v] * half[v] * -sign
            parts.append(surface(np.array([[p - x - y, p + x - y], [p - x + y, p + x + y]])))
    return Surface(np.concatenate([p.pos for p in parts]), np.concatenate([p.uv for p in parts]),
                   np.concatenate([p.faces + 4 * i for i, p in enumerate(parts)]),
                   np.concatenate([p.normal for p in parts]))


def beam(start, end, width, thickness, reference=(1, 0, 0)):
    a, b = np.array(start), np.array(end)
    axis = unit(b - a)
    edge = unit(np.cross(reference, axis))
    face = np.cross(axis, edge)
    return box((a + b) * 0.5, (np.linalg.norm(b - a), width, thickness), np.stack((axis, edge, face)))


def transform(part, basis, translation):
    return Surface(part.pos @ basis + translation, part.uv, part.faces, part.normal @ basis)


def tube(start, end, radius, sides=10, taper=1.0):
    a, b = np.asarray(start), np.asarray(end)
    axis = unit(b - a)
    reference = np.eye(3)[np.argmin(np.abs(axis))]
    u = unit(np.cross(axis, reference))
    v = np.cross(axis, u)
    angle = np.linspace(0, 2 * np.pi, sides + 1)
    radial = np.cos(angle)[:, None] * u + np.sin(angle)[:, None] * v
    return surface(np.stack((a + radius * radial, b + radius * taper * radial)), flip=True)


def ellipsoid(center, scale, segments=24, rings=12):
    theta, phi = np.meshgrid(np.linspace(0, 2 * np.pi, segments + 1), np.linspace(0, np.pi, rings + 1), indexing="ij")
    p = np.stack((np.cos(theta) * np.sin(phi), np.cos(phi), np.sin(theta) * np.sin(phi)), axis=-1)
    result = surface(p * scale + center, closed=True)
    result.normal = unit((result.pos - center) / np.square(scale))
    return result


def crown(center, scale, rng):
    golden = (1 + np.sqrt(5)) / 2
    verts = list(unit(np.array([[-1,golden,0],[1,golden,0],[-1,-golden,0],[1,-golden,0],
                  [0,-1,golden],[0,1,golden],[0,-1,-golden],[0,1,-golden],
                  [golden,0,-1],[golden,0,1],[-golden,0,-1],[-golden,0,1]], dtype=float)))
    base_faces = [[0,11,5],[0,5,1],[0,1,7],[0,7,10],[0,10,11],[1,5,9],[5,11,4],
                  [11,10,2],[10,7,6],[7,1,8],[3,9,4],[3,4,2],[3,2,6],[3,6,8],
                  [3,8,9],[4,9,5],[2,4,11],[6,2,10],[8,6,7],[9,8,1]]
    mid_cache = {}
    def midpoint(a, b):
        key = (a, b) if a < b else (b, a)
        if key not in mid_cache:
            m = verts[a] + verts[b]
            m /= np.linalg.norm(m)
            mid_cache[key] = len(verts)
            verts.append(m)
        return mid_cache[key]
    faces = []
    for a, b, c in base_faces:
        ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
        faces.extend([[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]])
    p = np.asarray(verts, dtype=float)
    angle = rng.uniform(0, 2 * np.pi)
    rotation = np.array([[np.cos(angle),0,np.sin(angle)],[0,1,0],[-np.sin(angle),0,np.cos(angle)]])
    p = p @ rotation
    # Organic multi-harmonic leafy silhouette displacement (zero flat hexagon facets).
    phase = rng.uniform(0, 2 * np.pi, 3)
    lobe = (1.0 + 0.14 * np.sin(3.0 * p[:, 0] + phase[0]) * np.cos(3.0 * p[:, 2] + phase[1])
            + 0.10 * np.sin(5.0 * p[:, 1] + phase[2])
            + rng.uniform(-0.07, 0.07, len(p)))
    # Slightly flatten underside so crowns sit naturally over boughs.
    lobe *= np.where(p[:, 1] < -0.25, 0.86, 1.0)
    p = p * lobe[:, None]
    return surface((p * scale + center)[None], faces=np.asarray(faces))


def spline(x, keys, values):
    """Shape-preserving cubic Hermite interpolation; extrema cannot overshoot body dimensions."""
    keys, values = np.asarray(keys), np.asarray(values)
    secant = np.diff(values) / np.diff(keys)
    tangent = np.r_[secant[0], (secant[:-1] + secant[1:]) * .5, secant[-1]]
    tangent[1:-1] = np.where(secant[:-1] * secant[1:] > 0, tangent[1:-1], 0)
    for i, slope in enumerate(secant):
        if abs(slope) < 1e-12:
            tangent[i:i + 2] = 0
        else:
            magnitude = np.hypot(tangent[i] / slope, tangent[i + 1] / slope)
            if magnitude > 3:
                tangent[i:i + 2] *= 3 / magnitude
    i = np.clip(np.searchsorted(keys, x, side="right") - 1, 0, len(keys) - 2)
    span = keys[i + 1] - keys[i]
    t = np.clip((x - keys[i]) / span, 0, 1)
    return ((2*t**3 - 3*t**2 + 1)*values[i] + (t**3 - 2*t**2 + t)*span*tangent[i]
            + (-2*t**3 + 3*t**2)*values[i+1] + (t**3 - t**2)*span*tangent[i+1])


def transverse(z, half_width, height, crown_height, columns=33, rows=25):
    zz = np.linspace(z[0], z[-1], rows)
    u = np.linspace(-1, 1, columns)
    x = np.outer(spline(zz, z, half_width), u)
    y = spline(zz, z, height)[:, None] - np.outer(spline(zz, z, crown_height), u ** 2)
    return surface(np.stack((x, y, np.broadcast_to(zz[:, None], x.shape)), axis=-1))


def body_points(z, u):
    keys = [-2.28,-2.13,-1.75,-1.34,-.85,-.25,.35,.88,1.38,1.78,2.08,2.28]
    width = spline(z, keys, [.79,.94,.995,1.01,.94,.87,.89,.94,1.005,.98,.91,.76])
    fender = spline(z, keys, [.49,.61,.77,.82,.74,.64,.66,.72,.80,.73,.58,.43])
    deck = spline(z, keys, [.48,.57,.65,.69,.69,.67,.68,.65,.57,.53,.49,.41])
    dist = np.minimum(abs(z - 1.38), abs(z + 1.34))
    arch = .34 + np.sqrt(np.maximum(0, .382**2 - dist**2))
    sill = np.where(dist < .382, arch, .135)
    # Tight wheel arches descend along the circle to axle height. The short lower
    # transition follows the tire opening instead of pulling an entire side slab up.
    transition = np.clip((.415 - dist) / .033, 0, 1)
    sill = .135 + (sill - .135) * transition
    values = np.stack((deck + .035*np.exp(-((z-1.4)/.65)**2), deck, deck-.008,
                       deck*.40 + fender*.60, fender, fender-.026,
                       fender*.48 + sill*.52, sill), axis=1)
    au = np.abs(u)
    y = np.stack([spline(au, [0,.28,.58,.75,.87,.94,.985,1], v) for v in values])
    x = np.outer(width, u)
    waist = .075*np.exp(-((z+.05)/.72)**2)
    x -= np.outer(waist, np.sign(u)*np.clip((au-.88)/.12, 0, 1)**2)
    return np.stack((x, y, np.broadcast_to(z[:, None], x.shape)), axis=-1)


def body_shell():
    z = np.unique(np.r_[np.linspace(-2.28, 2.28, 129), -1.34, 1.38])
    u = np.linspace(-1, 1, 57)
    points = body_points(z, u)
    faces = grid_faces(len(z), len(u))
    midpoint = points.reshape(-1, 3)[faces].mean(axis=1)
    # A real cockpit opening: an opaque deck under the glazing would hide the seats.
    hole = ((midpoint[:, 2] > -1.04) & (midpoint[:, 2] < .86) & (abs(midpoint[:, 0]) < .69))
    shell = [surface(points, faces=faces[~hole])]
    for i in (0, -1):
        top = points[i]
        sections = []
        for t in np.linspace(0, 1, 9):
            p = top.copy()
            p[:, 1] = .115 + (top[:, 1] - .115)*t
            p[:, 0] *= .90 + .10*np.sin(t*np.pi/2)
            p[:, 2] += (-1 if i == 0 else 1)*.035*np.sin(t*np.pi)
            sections.append(p)
        shell.append(surface(np.stack(sections), flip=i == -1))
    return shell


def side_window(sign):
    t, h = np.meshgrid(np.linspace(0, 1, 21), np.linspace(0, 1, 11), indexing="ij")
    x = sign*((.708 + .025*np.sin(np.pi*t))*(1-h) + (.482 + .035*np.sin(np.pi*t))*h + .025*np.sin(np.pi*h))
    y = .68 + h*(.427 + .016*np.sin(np.pi*t))
    z = (1-h)*(-1.04 + 1.90*t) + h*(-.43 + .64*t)
    return np.stack((x, y, z), axis=-1)


def turned(profile, side, segments=40):
    """Revolve an axial (x, radius) profile about the wheel's own origin."""
    angle = np.linspace(0, 2 * np.pi, segments + 1)
    x, radius = np.asarray(profile).T
    pos = np.stack((np.broadcast_to(x * side, (len(angle), len(x))),
                    np.outer(np.cos(angle), radius), np.outer(np.sin(angle), radius)), axis=-1)
    pos[-1] = pos[0]
    return surface(pos, flip=side < 0, closed=True)


def carbon_texture(glb):
    y, x = np.indices((256, 256))
    warp = ((x // 8 + y // 8) % 4) < 2
    fiber = np.where(warp, x, y)
    lift = (np.where(warp, y, x) % 8 - 3.5) ** 2
    gray = np.clip(77 - 1.6 * lift + 8 * np.cos(fiber * np.pi / 2) + np.where(warp, 5, -7), 0, 255)
    rgb = (gray[..., None] * np.array([0.95, 1.0, 1.055])).astype(np.uint8)
    encoded = BytesIO()
    Image.fromarray(rgb).save(encoded, format="PNG")
    return glb.texture(encoded.getvalue(), "image/png", "2x2 twill carbon fiber")


def build_car(glb):
    paint = glb.material("Deep petrol metallic paint", (.012,.20,.235), .26, .72, coat=(1,.085))
    carbon = glb.material("2x2 twill carbon fiber", (.30,.30,.30), .37, .30,
                          texture=carbon_texture(glb), coat=(.3,.23))
    trim = glb.material("Satin black ducts and seals", (.012,.015,.018), .52)
    cabin = glb.material("Cockpit alcantara", (.025,.028,.031), .91)
    rubber = glb.material("Racing slick rubber", (.018,.019,.020), .55)
    alloy = glb.material("Forged Y spoke alloy", (.38,.41,.44), .22, .90)
    rotor = glb.material("Slotted ventilated steel rotors", (.28,.29,.30), .35, .86)
    caliper = glb.material("Six piston red brake calipers", (.60,.025,.012), .31, .30)
    lock = glb.material("Anodized gold center lock", (.54,.27,.045), .26, .85)
    glass = glb.material("Tinted cockpit glazing", (.46,.67,.69,.13), .035, glass=.92)
    lens = glb.material("Clear lamp lenses", (.91,.96,1,.06), .024, glass=.97)
    led = glb.material("White LED projectors and DRLs", (.65,.77,.89), .22, emission=((.63,.81,1),7))
    tail = glb.material("Red LED blades and rain light", (.6,.015,.009), .25, emission=((1,.024,.009),4.5))
    harness = glb.material("Orange six point harness", (.80,.15,.013), .77)
    groups = defaultdict(list)
    groups[paint].extend(body_shell())
    groups[paint].append(transverse([-.44,-.25,-.05,.21], [.482,.515,.52,.493],
                                    [1.145,1.168,1.17,1.142], [.038,.045,.045,.035]))
    wind = transverse([.21,.35,.56,.73,.87], [.493,.54,.61,.67,.708],
                      [1.142,1.064,.903,.77,.697], [.035,.045,.052,.038,.017], rows=33)
    rear = transverse([-1.16,-.96,-.73,-.56,-.44], [.66,.63,.58,.53,.482],
                      [.712,.79,.94,1.065,1.145], [.018,.032,.044,.043,.038])
    groups[glass].extend([wind, rear])
    # Swept seals and pillars trace the actual glass, rather than a rectangular frame.
    for sign in (-1, 1):
        points = side_window(sign)
        groups[glass].append(surface(points, flip=sign > 0))
        for edge in (points[0], points[-1], points[:,0], points[:,-1]):
            for a, b in zip(edge[:-1], edge[1:]):
                groups[trim].append(tube(a, b, .014, 6))
        for t in (0, -1):
            path = points[t].copy()
            path[:,0] += sign*.015
            for a, b in zip(path[:-1], path[1:]):
                groups[paint].append(tube(a, b, .023, 8))
        b_pillar = points[7]
        for a, b in zip(b_pillar[:-1], b_pillar[1:]):
            groups[trim].append(tube(a, b, .016, 6))
    for part, columns in ((wind,33), (rear,33)):
        for line in (part.pos[:columns], part.pos[-columns:]):
            for a, b in zip(line[:-1], line[1:]):
                groups[trim].append(tube(a, b, .012, 6))

    # A thin contoured splitter and floor, 75 mm above the contact patch.
    groups[carbon].append(transverse([-2.28,-1.9,0,1.9,2.325], [.84,.94,.84,.99,.86],
                                     [.105,.085,.075,.083,.10], [0,0,0,.006,.012], columns=25, rows=17))
    groups[carbon].append(transverse([1.91,2.12,2.325], [.99,.98,.86], [.115,.10,.10], [.004,.005,.012], rows=9))
    groups[trim].append(ellipsoid((0,.285,2.302), (.56,.112,.027), 24, 8))
    groups[trim].append(ellipsoid((0,.39,-2.309), (.69,.135,.026), 24, 8))
    for x in np.linspace(-.49,.49,17):
        groups[carbon].append(beam((x,.21,2.326),(x,.36,2.315),.011,.014))
    for x in np.linspace(-.63,.63,23):
        groups[alloy].append(tube((x,.30,-2.332),(x,.47,-2.332),.004,4))
    for y in (.32,.365,.41,.455):
        groups[trim].append(tube((-.63,y,-2.336),(.63,y,-2.336),.005,4))
    # Diffuser rises toward the tail; four deep strakes expose the expansion tunnels.
    groups[carbon].append(transverse([-2.325,-2.1,-1.72], [.82,.79,.70], [.25,.16,.083], [.005,.01,0], rows=13, columns=25))
    for x in (-.63,-.21,.21,.63):
        groups[carbon].append(beam((x,.11,-1.73),(x,.22,-2.325),.15,.018,(0,1,0)))
    groups[tail].append(box((0,.405,-2.345),(.10,.075,.018)))

    # Sculpted airfoil: pressure/suction surfaces meet along a rounded leading edge.
    xx, t = np.meshgrid(np.linspace(-.97,.97,41), np.linspace(0,1,17), indexing="ij")
    for sign in (-1, 1):
        zz = -1.85 - .45*t + .025*(xx/.97)**2
        yy = 1.095 + .055*t + sign*.030*np.sin(np.pi*t)**.75 + .014*(xx/.97)**2
        groups[carbon].append(surface(np.stack((xx,yy,zz),axis=-1),flip=sign<0))
    for sign in (-1,1):
        groups[carbon].append(ellipsoid((sign*.976,1.12,-2.07),(.022,.105,.245),15,6))
        # Swan necks wrap over the leading edge, leaving the wing underside clear.
        path = [(sign*.49,.60,-1.91),(sign*.49,.90,-1.77),(sign*.49,1.185,-1.79),(sign*.49,1.185,-2.03),(sign*.49,1.13,-2.10)]
        for a, b in zip(path[:-1],path[1:]):
            groups[carbon].append(beam(a,b,.045,.065,(1,0,0)))
        # Side skirt, splitter endplate and twin swept dive planes.
        groups[carbon].append(ellipsoid((sign*.90,.145,-.03),(.085,.045,.91),18,6))
        groups[carbon].append(ellipsoid((sign*.965,.17,2.02),(.018,.095,.22),12,6))
        for y,z in ((.28,2.08),(.385,1.98)):
            groups[carbon].append(surface(np.array([[(sign*.87,y,z+.13),(sign*1.005,y+.025,z+.035)],
                                                    [(sign*.91,y+.015,z-.10),(sign*1.01,y+.055,z-.16)]]),flip=sign<0))
        # Radiator throat follows the waist into the rear haunch. Black recessed
        # surfaces and three curved vanes give the opening depth at grazing angles.
        throat = np.array([[(sign*.898,.27,-.72),(sign*.84,.26,-.20)],
                           [(sign*.937,.64,-.82),(sign*.867,.56,-.18)]])
        groups[trim].append(surface(throat,flip=sign<0))
        for t0 in (.15,.45,.75):
            groups[carbon].append(beam((sign*(.904+.025*t0),.30+.28*t0,-.75),
                                      (sign*(.85+.012*t0),.29+.23*t0,-.23),.023,.025,(0,1,0)))
        # Door shutline and flush handle add scale without changing the smooth panels.
        path = [(sign*.91,.64,.73),(sign*.88,.31,.60),(sign*.87,.24,-.30),(sign*.93,.63,-.78)]
        for a,b in zip(path[:-1],path[1:]):
            groups[trim].append(tube(a,b,.003,5))
        groups[trim].append(ellipsoid((sign*.902,.62,-.39),(.012,.018,.085),12,4))
        # Streamlined mirrors on slender stalks, below the roof silhouette.
        groups[carbon].append(tube((sign*.70,.76,.57),(sign*.95,.84,.53),.018,10))
        groups[paint].append(ellipsoid((sign*.977,.85,.52),(.11,.047,.115),18,8))
        groups[alloy].append(ellipsoid((sign*.979,.848,.422),(.076,.028,.008),12,6))

        # Hood extraction wells sampled from the curved deck; louvers follow its slope.
        for x in (.31,.47):
            for k in range(7):
                z = 1.14+k*.073
                deck_y = float(body_points(np.array([z]),np.array([sign*x/.97]))[0,0,1])
                groups[trim].append(ellipsoid((sign*x,deck_y+.003,z),(.058,.010,.031),9,4))
                groups[carbon].append(beam((sign*(x-.048),deck_y+.012,z-.017),
                                          (sign*(x+.048),deck_y+.012,z-.017),.011,.015,(0,0,1)))
        # Headlight buckets are low swept lenses over the fender, not bumper boxes.
        za = np.linspace(1.87,2.20,13)
        ua = sign*np.linspace(.63,.91,9)
        pos = body_points(za,ua)
        pos[:,:,1] += .009
        groups[trim].append(surface(pos,flip=sign<0))
        cover = pos.copy();cover[:,:,1] += .026
        groups[lens].append(surface(cover,flip=sign<0))
        for z0 in (1.955,2.075):
            p0 = body_points(np.array([z0]),np.array([sign*.765]))[0,0]+(0,.022,0)
            groups[alloy].append(ellipsoid(p0,(.055,.014,.044),12,6))
            groups[led].append(ellipsoid(p0+(0,.011,.005),(.037,.007,.031),12,4))
        for col in (0,-1):
            line=pos[:,col].copy();line[:,1]+=.018
            for a,b in zip(line[:-1],line[1:]):
                groups[led].append(tube(a,b,.0065,6))
        for h in (.485,.535):
            groups[tail].append(tube((sign*.36,h,-2.309),(sign*.80,h+.012,-2.278),.012,8))
        # Polished exhaust sleeves retain an actual dark open center.
        exhaust=turned([(-.075,.047),(.065,.047),(.075,.042),(.075,.032),(-.05,.032)],1,32)
        basis=np.array([[0,0,-1],[0,1,0],[1,0,0]])
        groups[alloy].append(transform(exhaust,basis,(sign*.43,.27,-2.27)))
        groups[trim].append(ellipsoid((sign*.43,.27,-2.30),(.030,.030,.006),12,6))

    # Louvred fastback hatch and a compact roof intake.
    for z0 in np.linspace(-1.10,-.64,7):
        w=float(spline(z0,[-1.16,-.96,-.73,-.56,-.44],[.66,.63,.58,.53,.482]))
        h=float(spline(z0,[-1.16,-.96,-.73,-.56,-.44],[.712,.79,.94,1.065,1.145]))
        groups[carbon].append(transverse([z0-.014,z0+.014],[w*.80,w*.80],[h+.012,h+.012],[.027,.027],rows=2,columns=17))
    groups[paint].append(ellipsoid((0,1.164,-.08),(.145,.045,.25),18,8))
    groups[trim].append(ellipsoid((0,1.178,.14),(.105,.024,.011),15,6))
    groups[trim].append(tube((-.09,.715,.83),(.25,.978,.48),.007,8))
    groups[trim].append(tube((.09,.827,.68),(.39,1.025,.40),.011,8))

    # Open cockpit tub, bolstered seats and all six harness straps per seat.
    groups[cabin].append(box((0,.27,-.10),(1.28,.12,1.63)))
    groups[cabin].append(ellipsoid((0,.685,.53),(.65,.105,.22),24,9))
    groups[carbon].append(ellipsoid((.31,.77,.49),(.23,.09,.14),18,8))
    groups[carbon].append(box((.31,.765,.375),(.20,.09,.015)))
    for sign in (-1,1):
        x=sign*.31
        groups[cabin].extend([ellipsoid((x,.40,-.26),(.195,.07,.235),18,9),
                              ellipsoid((x,.68,-.48),(.19,.30,.075),18,9),
                              ellipsoid((x,.96,-.48),(.16,.12,.065),15,8)])
        for flank in (-1,1):
            groups[cabin].append(ellipsoid((x+flank*.16,.59,-.35),(.055,.20,.14),12,8))
            groups[cabin].append(ellipsoid((x+flank*.14,.93,-.42),(.065,.065,.10),12,6))
            groups[harness].append(beam((x+flank*.065,.94,-.401),(x+flank*.055,.47,-.15),.038,.012,(0,0,1)))
            groups[harness].append(beam((x+flank*.18,.45,-.31),(x,.465,-.14),.038,.012,(0,0,1)))
            groups[harness].append(beam((x+flank*.045,.41,-.02),(x,.465,-.14),.030,.010,(0,0,1)))
        groups[alloy].append(ellipsoid((x,.477,-.14),(.026,.013,.026),9,6))
    cage=[((-.58,.31,-.68),(-.46,1.075,-.51)),((-.46,1.075,-.51),(.46,1.075,-.51)),
          ((.46,1.075,-.51),(.58,.31,-.68)),((-.58,.31,-.68),(.46,1.075,-.51)),
          ((.58,.31,-.68),(-.46,1.075,-.51))]
    for sign in (-1,1):
        cage.extend([((sign*.46,1.075,-.51),(sign*.46,1.075,.18)),
                     ((sign*.46,1.075,.18),(sign*.65,.45,.78)),
                     ((sign*.57,.40,-.59),(sign*.65,.45,.78))])
    for a,b in cage:
        groups[alloy].append(tube(a,b,.018,10))
    groups[trim].append(tube((.31,.56,.46),(.31,.75,.21),.026,12))
    wheel_path=[(-.14,-.05),(-.17,.035),(-.12,.085),(-.055,.055),(.055,.055),(.12,.085),(.17,.035),(.14,-.05),(.08,-.065),(-.08,-.065),(-.14,-.05)]
    for (x,y),(xx,yy) in zip(wheel_path[:-1],wheel_path[1:]):
        groups[trim].append(tube((.31+x,.75+y,.205),(.31+xx,.75+yy,.205),.016,10))
    groups[carbon].append(ellipsoid((.31,.75,.205),(.10,.05,.018),15,6))
    for x in (.255,.365):
        groups[harness].append(ellipsoid((x,.77,.182),(.009,.009,.005),8,4))

    wheels=[]
    for axle,z in (("f",1.38),("r",-1.34)):
        for side,sign in (("l",1),("r",-1)):
            x=sign*.86
            pivot=(x,.34,z)
            width=.305 if axle=="f" else .325
            # An opaque concave wheel-house liner closes the inboard daylight path.
            angle=np.linspace(-.18,np.pi+.18,37)
            lateral=np.linspace(.66,1.008,7)*sign
            pos=np.stack((np.broadcast_to(lateral,(len(angle),len(lateral))),
                          np.broadcast_to((.34+.373*np.sin(angle))[:,None],(len(angle),len(lateral))),
                          np.broadcast_to((z+.373*np.cos(angle))[:,None],(len(angle),len(lateral)))),axis=-1)
            groups[trim].append(surface(pos,flip=sign<0))
            groups[trim].append(ellipsoid((sign*.675,.37,z),(.015,.36,.365),18,9))
            groups[caliper].append(ellipsoid((x+sign*.067,.39,z-.171),(.048,.115,.058),15,9))
            for yy in (.325,.39,.455):
                groups[alloy].append(ellipsoid((x+sign*.114,yy,z-.177),(.008,.022,.025),9,6))
            wheels.append((f"wheel_{axle}{side}",sign,pivot,width))
    parent=glb.mesh("chassis",groups)
    for name,sign,pivot,width in wheels:
        wheel=defaultdict(list)
        half=width/2
        profile=[(-half*.88,.237),(-half,.265),(-half,.299),(-half*.87,.325),
                 (-half*.66,.338),(-half*.40,.34),(half*.40,.34),(half*.66,.338),
                 (half*.87,.325),(half,.299),(half,.265),(half*.88,.237)]
        wheel[rubber].append(turned(profile,sign,64))
        wheel[alloy].append(turned([(-half*.85,.233),(-half*.85,.244),(half*.77,.244),
                                    (half*.96,.253),(half*1.01,.249),(half*1.01,.238),
                                    (half*.86,.228),(half*.63,.218)],sign,64))
        wheel[alloy].append(turned([(.015,.044),(.074,.070),(.105,.064),(.12,.041),(.12,.012)],sign,48))
        wheel[lock].append(turned([(.116,.012),(.116,.036),(.137,.036),(.145,.026),(.145,.012)],sign,12))
        wheel[rotor].append(turned([(.022,.055),(.022,.204),(.041,.204),(.041,.055),(.022,.055)],sign,64))
        for angle in np.arange(10)*2*np.pi/10:
            def spoke(radius,angle,depth):
                return (sign*depth,radius*np.cos(angle),radius*np.sin(angle))
            root=spoke(.060,angle,.108)
            fork=spoke(.153,angle+.055*sign,.086)
            wheel[alloy].append(beam(root,fork,.022,.017))
            for branch in (-1,1):
                wheel[alloy].append(beam(fork,spoke(.235,angle+branch*.105,.123),.016,.016))
        for angle in np.arange(24)*2*np.pi/24:
            a,b=angle,angle+.13
            wheel[trim].append(beam((sign*.0415,.142*np.cos(a),.142*np.sin(a)),
                                    (sign*.0415,.194*np.cos(b),.194*np.sin(b)),.003,.002))
            wheel[trim].append(beam((sign*.025,.2045*np.cos(a),.2045*np.sin(a)),
                                    (sign*.038,.2045*np.cos(a),.2045*np.sin(a)),.007,.003,(0,1,0)))
        glb.mesh(name,wheel,translation=pivot,parent=parent)
    return {"wheel_nodes":[v[0] for v in wheels],"wheelbase_m":2.72,"track_width_m":1.72,
            "tire_radius_m":.34,"front_tire_width_m":.305,"rear_tire_width_m":.325,
            "ground_clearance_m":.075,"calipers_parent":"chassis"}


def validate_glb(path, *, car=False):
    """Read back the emitted glTF subset, including buffer ranges and geometric invariants."""
    raw = path.read_bytes()
    if struct.unpack_from("<4sII", raw) != (b"glTF", 2, len(raw)):
        raise ValueError(f"{path}: invalid GLB header")
    size, kind = struct.unpack_from("<I4s", raw, 12)
    if kind != b"JSON" or size % 4:
        raise ValueError("invalid GLB JSON chunk")
    doc = json.loads(raw[20:20 + size])
    bin_size, kind = struct.unpack_from("<I4s", raw, 20 + size)
    binary = raw[28 + size:]
    if kind != b"BIN\0" or bin_size != len(binary) or bin_size % 4 or doc["asset"]["version"] != "2.0":
        raise ValueError("invalid GLB binary chunk or version")
    if not 0 <= len(binary) - doc["buffers"][0]["byteLength"] <= 3:
        raise ValueError("invalid buffer padding")
    arrays = []
    for view in doc["bufferViews"]:
        if view["buffer"] != 0 or view["byteOffset"] % 4 or view["byteOffset"] + view["byteLength"] > doc["buffers"][0]["byteLength"]:
            raise ValueError("invalid buffer view")
    for accessor in doc["accessors"]:
        view = doc["bufferViews"][accessor["bufferView"]]
        dtype = np.dtype({5126:"<f4",5123:"<u2",5125:"<u4"}[accessor["componentType"]])
        columns = {"SCALAR":1,"VEC2":2,"VEC3":3}[accessor["type"]]
        count = accessor["count"]
        if count <= 0 or count * columns * dtype.itemsize != view["byteLength"]:
            raise ValueError("invalid accessor count or range")
        values = np.frombuffer(binary, dtype=dtype, count=count * columns, offset=view["byteOffset"]).reshape(count, columns)
        if not np.isfinite(values).all():
            raise ValueError("nonfinite accessor")
        if "min" in accessor and not (np.array_equal(values.min(axis=0),accessor["min"]) and np.array_equal(values.max(axis=0),accessor["max"])):
            raise ValueError("incorrect position bounds")
        arrays.append(values)
    triangles, primitives = 0, 0
    for mesh in doc["meshes"]:
        for primitive in mesh["primitives"]:
            attributes = primitive["attributes"]
            p, n, uv = [arrays[attributes[key]] for key in ("POSITION","NORMAL","TEXCOORD_0")]
            ix = arrays[primitive["indices"]].ravel()
            if len(p) != len(n) or len(p) != len(uv) or len(ix) % 3 or ix.max() >= len(p):
                raise ValueError("invalid primitive indices or attributes")
            if not np.allclose(np.linalg.norm(n,axis=1),1,atol=2e-5):
                raise ValueError("nonunit saved normals")
            a,b,c = p[ix.reshape(-1,3)].astype(float).transpose(1,0,2)
            if np.any(np.linalg.norm(np.cross(b-a,c-a),axis=1) <= 1e-12):
                raise ValueError(f"{mesh['name']}: degenerate saved triangle")
            if not 0 <= primitive["material"] < len(doc["materials"]):
                raise ValueError("invalid material reference")
            triangles += len(ix)//3
            primitives += 1
    for texture in doc.get("textures",[]):
        if not 0 <= texture["source"] < len(doc["images"]):
            raise ValueError("invalid texture reference")
    for item in doc.get("images",[]):
        view=doc["bufferViews"][item["bufferView"]]
        with Image.open(BytesIO(binary[view["byteOffset"]:view["byteOffset"]+view["byteLength"]])) as image:
            image.verify()
    visited=set()
    def visit(index):
        if not 0 <= index < len(doc["nodes"]) or index in visited:
            raise ValueError("cyclic, shared or invalid scene node")
        visited.add(index)
        node=doc["nodes"][index]
        if not 0 <= node["mesh"] < len(doc["meshes"]) or not np.isfinite(node.get("translation",[0,0,0])).all():
            raise ValueError("invalid mesh node")
        for child in node.get("children",[]):
            visit(child)
    for index in doc["scenes"][doc["scene"]]["nodes"]:
        visit(index)
    if len(visited) != len(doc["nodes"]):
        raise ValueError("unreachable mesh node")
    if car:
        # renderer.rs imports this exact WHEELS contract from track.rs.
        contract = (Path(__file__).resolve().parents[1] / "loft-vir/src/track.rs").read_text()
        match = re.search(r'pub const WHEELS:.*?= \[(.*?)\];',contract)
        if match is None:
            raise ValueError("cannot locate loft-vir wheel contract")
        expected = re.findall(r'"(wheel_\w+)"',match[1])
        wheels=[node for node in doc["nodes"] if node["name"].startswith("wheel_")]
        if [node["name"] for node in wheels] != expected:
            raise ValueError("wheel node names disagree with loft-vir")
        for node in wheels:
            mesh=doc["meshes"][node["mesh"]]
            p=np.concatenate([arrays[v["attributes"]["POSITION"]] for v in mesh["primitives"]])
            if abs(p[:,1].min()+node["translation"][1]) > 1e-6 or abs(node["translation"][0]) != .86:
                raise ValueError("wheel contact patch or track width is incorrect")
            if any("caliper" in doc["materials"][v["material"]]["name"].lower() for v in mesh["primitives"]):
                raise ValueError("caliper must not spin with wheel")
        required={"KHR_materials_clearcoat","KHR_materials_transmission","KHR_materials_ior","KHR_materials_emissive_strength"}
        if not required.issubset(doc["extensionsUsed"]) or not 35000 <= triangles <= 65000:
            raise ValueError(f"car extensions or triangle budget invalid: {triangles}")
    return {"triangles":triangles,"primitives":primitives,"nodes":len(visited),"sha256":hashlib.sha256(raw).hexdigest()}


def build_assets(source, out):
    out.mkdir(parents=True, exist_ok=True)
    road, data, datum = load_ribbon(source)
    track = Glb()
    track.doc["asset"]["extras"] = {"source": data["source"], "orthoCredit": "Virginia Geographic Information Network (VGIN), VBMP"}
    tiles = ortho_tiles(source, road)
    ground = ground_grid(source, road, datum[2], tiles)
    build_road(track, road, ground)
    pavement_tris = track.triangles
    terrain = build_terrain(track, road, tiles, ground)
    furniture = build_furniture(track, road, ground)
    trees = build_trees(track, source, road, ground, datum[2])
    car = Glb()
    car_details = build_car(car)

    start = road.camera(0.0, -1.4, 9.0, 2.4, 30.0, 56.0)
    bookmarks = [
        {"name": "Start/Finish straight", **road.camera(0.0, 9.0, 14.0, 7.0, 24.0, 51.0)},
        {"name": "Horseshoe", **road.camera(410.0, 13.0, 9.0, 7.0, 16.0, 55.0)},
        {"name": "Climbing Esses", **road.camera(2010.0, -11.0, 15.0, 6.5, 27.0, 59.0)},
        {"name": "Oak Tree", **road.camera(2815.0, 10.0, 10.0, 6.0, 16.0, 55.0)},
        {"name": "Roller Coaster", **road.camera(5620.0, 9.0, 14.0, 7.0, 23.0, 58.0)},
    ]
    meta = {
        "track": data["name"], "station_count": len(road.st), "lap_length_m": road.total,
        "source_frame": "NAD83 / UTM 17N (EPSG:26917) and NAVD88 (GEOID12B), metres",
        "source_datum_enh_m": datum.tolist(),
        "origin_source_xyz_m": road.origin.tolist(),
        "origin_absolute_enh_m": (road.origin + datum).tolist(),
        "mapping": "[x - origin.x, z - origin.z, -(y - origin.y)]",
        "start_finish_camera": start, "bookmarks": bookmarks,
        "environment": {"pavement_curb_triangles":pavement_tris,"trees":trees,"furniture":furniture,"vgin":terrain},
        "car": car_details,
        "authorship": "Road/terrain/ortho are surveyed; tree placements derive from unclassified LiDAR canopy proxies. Species, safety furniture, timing bridge and fictional GT3 are authored, not surveyed inventories.",
    }
    meta["assets"] = {}
    for asset, name in ((track, "vir_track.glb"), (car, "gt_car.glb")):
        stats = asset.write(out / name)
        stats.update(validate_glb(out / name, car=name == "gt_car.glb"))
        meta["assets"][name] = stats
        print(f"{name}: {stats['triangles']:,} triangles, {stats['materials']} materials, {stats['bytes']:,} bytes")
    print(f"Trees: {trees['count']:,}, {trees['triangles']:,} triangles, {trees['primitives']} primitives")
    print(f"Barriers: {furniture['barrier_triangles']:,} triangles, gantry: {furniture['gantry_triangles']:,}; {furniture['armco_posts']} I-posts at 4 m")
    print(f"VGIN embedded mean sRGB: {np.round(terrain['mean_rgb'], 2).tolist()}")
    print("Validated glTF 2.0 structure, finite bounds/attributes, unit normals, nondegenerate triangles and loft-vir wheel contract")
    (out / "vir_meta.json").write_text(json.dumps(meta, indent=2, allow_nan=False) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE, help="VIR source checkout directory")
    parser.add_argument("--out", type=Path, required=True, help="destination directory")
    parser.add_argument("--verify-determinism", action="store_true", help="rebuild in a temporary directory and compare all three output files byte for byte")
    args = parser.parse_args()
    build_assets(args.source, args.out)
    if args.verify_determinism:
        with TemporaryDirectory(prefix="vir-determinism-") as temp:
            build_assets(args.source, Path(temp))
            for name in ("vir_track.glb","gt_car.glb","vir_meta.json"):
                if (args.out/name).read_bytes() != (Path(temp)/name).read_bytes():
                    raise ValueError(f"nondeterministic output: {name}")
        print("Determinism: all GLBs and metadata are byte-identical across two builds")


if __name__ == "__main__":
    main()
