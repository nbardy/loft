# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.4.2", "pillow==12.1.1"]
# ///
"""Build the VIR Grand Course and a fictional GT car as self-contained glTF 2.0 GLBs."""

import argparse
from collections import defaultdict
from dataclasses import dataclass
from io import BytesIO
import json
from pathlib import Path
import re
import struct

import numpy as np
from PIL import Image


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
    x, y = np.floor(xy).astype(int).T
    u, v = (xy - np.floor(xy)).T
    a, b, c, d = z[y, x], z[y, x + 1], z[y + 1, x], z[y + 1, x + 1]
    ok = valid[y, x] & valid[y, x + 1] & valid[y + 1, x] & valid[y + 1, x + 1]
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
    steel = glb.material("Galvanized barrier", (0.4, 0.44, 0.47), 0.49, 0.76)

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
        # Narrow sculpted curbs on the inside of turns, constrained to the measured paved band.
        width = np.clip(span - 0.045, 0.08, 0.50)
        curvature = road.turn / (0.5 * (road.lengths + np.roll(road.lengths, 1)))
        eligible = (curvature * sign > 0.0075) & (span > 0.22)
        mask = eligible & np.roll(eligible, -1)
        curb = sign * (edge[:, None] + width[:, None] * np.array([0.02, 0.26, 0.8, 0.98]))
        lift = np.broadcast_to([0.008, 0.045, 0.040, 0.008], curb.shape)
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
    rails = []
    # Authored safety furniture at selected outside bends, inset from neighboring track branches.
    s = road.s[:-1]
    for lo, hi, sign in ((325, 470, 1), (1680, 1780, 1), (2725, 2850, 1), (5500, 5700, 1), (6070, 6220, -1)):
        edge = road.st[:, 3 if sign > 0 else 4]
        d = sign * (edge + 3.1)
        shape = np.column_stack((d, d + sign * 0.07, d + sign * 0.16, d + sign * 0.16, d))
        mask = (s >= lo) & (road.s[1:] <= hi)
        if not mask.any():
            continue
        rails.append(road.strip(shape, np.array([0.38, 0.66, 0.67, 0.33, 0.38]), mask=mask, flip=sign > 0))
        post = road.xyz(d[:, None])[:, 0]
        selected = np.flatnonzero(mask)
        phase = np.floor(s[selected] / 4.8)
        posts = post[selected[np.r_[True, np.diff(phase) > 0]]]
        feet = np.minimum(ground_height(ground, posts) - posts[:, 2] - 0.14, 0.27)
        for p, foot in zip(loft(posts - road.origin), feet):
            center = p + (0, (0.73 + foot) * 0.5, 0)
            rails.append(box(center, (0.13, 0.73 - foot, 0.13)))
    glb.mesh("Circuit barriers", {steel: rails})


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
        encoded = BytesIO()
        photo.save(encoded, format="JPEG", quality=90, subsampling=0)
        name = f"VGIN ortho {ix},{iy}"
        texture = glb.texture(encoded.getvalue(), "image/jpeg", name)
        groups[glb.material(name, (1.0, 1.0, 1.0), 0.96, texture=texture)] = [terrain]
    if not groups:
        raise ValueError("no lidar terrain overlaps cached VGIN imagery")
    glb.mesh("VIR lidar terrain and VGIN orthoimagery", groups)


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


def transverse(z, half_width, height, crown, columns=13):
    """A crowned hood, roof or glass panel. Z increases toward the nose."""
    u = np.linspace(-1.0, 1.0, columns)
    x = np.outer(half_width, u)
    y = np.asarray(height)[:, None] - np.outer(crown, u ** 2)
    return surface(np.stack((x, y, np.broadcast_to(np.asarray(z)[:, None], x.shape)), axis=-1))


def side_window(sign):
    t, h = np.meshgrid(np.linspace(0, 1, 7), np.linspace(0, 1, 5), indexing="ij")
    x = sign * (0.726 - 0.235 * h + 0.055 * np.sin(np.pi * t) + 0.02 * np.sin(np.pi * h))
    y = 0.765 + h * (0.393 + 0.06 * np.sin(np.pi * t))
    z = (1 - h) * (-0.96 + 1.83 * t) + h * (-0.56 + 0.86 * t)
    points = np.stack((x, y, z), axis=-1)
    frame = [points[0, 0], points[-1, 0], points[-1, -1], points[0, -1]]
    return surface(points, flip=sign > 0), frame


def body_shell():
    z_key = [-2.38, -2.24, -1.85, -1.36, -0.80, 0.15, 0.88, 1.40, 1.78, 2.20, 2.36]
    z = np.unique(np.r_[np.linspace(-2.38, 2.36, 67), [-1.34, 1.38]])
    u = np.array([-1, -0.982, -0.955, -0.88, -0.73, -0.53, -0.28, 0,
                  0.28, 0.53, 0.73, 0.88, 0.955, 0.982, 1])
    width = np.interp(z, z_key, [0.83, 0.96, 0.996, 1.02, 0.945, 0.905, 0.95, 1.012, 1.015, 0.96, 0.855])
    fender = np.interp(z, z_key, [0.49, 0.64, 0.80, 0.855, 0.81, 0.735, 0.72, 0.826, 0.768, 0.57, 0.46])
    deck = np.interp(z, z_key, [0.50, 0.64, 0.734, 0.766, 0.77, 0.76, 0.704, 0.644, 0.62, 0.52, 0.475])
    dist = np.minimum(abs(z - 1.38), abs(z + 1.34))
    arch = 0.335 + np.sqrt(np.maximum(0.387 ** 2 - dist ** 2, 0.0))
    sill = np.where(dist < 0.349, arch, 0.175 + 0.015 * abs(z) / 2.38)
    sill = np.where(dist < 0.387, np.maximum(sill, 0.175 + (arch - 0.175) *
                    np.clip((0.387 - dist) / 0.038, 0, 1)), sill)
    x = np.outer(width, u)
    blend = np.clip((np.abs(u) - 0.55) / 0.37, 0, 1)
    y = deck[:, None] * (1 - blend) + fender[:, None] * blend - 0.025 * np.outer(np.ones_like(z), u ** 4)
    y[:, [0, -1]] = sill[:, None]
    y[:, [1, -2]] = (sill * 0.42 + fender * 0.58)[:, None]
    y[:, [2, -3]] = (sill * 0.10 + fender * 0.90)[:, None]
    points = np.stack((x, y, np.broadcast_to(z[:, None], x.shape)), axis=-1)
    # Nose and tail cap the body down to the floor; the wheel wells stay open.
    ends = []
    for i in (0, -1):
        top = points[i]
        floor = top.copy()
        floor[:, 1] = 0.157
        ends.append(surface(np.stack((floor, top)), flip=i == -1))
    return [surface(points), *ends]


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
    paint = glb.material("Deep petrol metallic paint", (0.012, 0.23, 0.255), 0.28, 0.79, coat=(1.0, 0.075))
    carbon = glb.material("2x2 twill carbon fiber", (0.38, 0.38, 0.38), 0.37, 0.30,
                          texture=carbon_texture(glb), coat=(0.3, 0.23))
    trim = glb.material("Satin black ducts and trim", (0.017, 0.02, 0.023), 0.49)
    cabin = glb.material("Cockpit alcantara", (0.031, 0.033, 0.036), 0.91)
    rubber = glb.material("Slick tire rubber", (0.019, 0.018, 0.017), 0.91)
    alloy = glb.material("Machined forged alloy", (0.31, 0.35, 0.40), 0.24, 0.93)
    rotor = glb.material("Carbon ceramic rotor", (0.13, 0.124, 0.11), 0.52, 0.65)
    caliper = glb.material("Red brake calipers", (0.66, 0.047, 0.021), 0.33, 0.34)
    glass = glb.material("Tinted cockpit glazing", (0.46, 0.71, 0.73, 0.16), 0.034, glass=0.92)
    lens = glb.material("Clear lamp lenses", (0.91, 0.96, 1.0, 0.08), 0.024, glass=0.97)
    led = glb.material("White LED headlamps", (0.65, 0.77, 0.89), 0.22, emission=((0.63, 0.81, 1.0), 9.0))
    tail = glb.material("Red LED taillights", (0.6, 0.015, 0.009), 0.25, emission=((1.0, 0.024, 0.009), 5.5))
    harness = glb.material("Orange racing harness", (0.89, 0.202, 0.018), 0.77)

    groups = defaultdict(list)
    groups[paint].extend(body_shell())
    groups[paint].append(transverse([-0.55, -0.4, -0.18, 0.08, 0.27], [0.487, 0.534, 0.55, 0.542, 0.50],
                                    [1.205, 1.247, 1.27, 1.258, 1.223], [0.054, 0.056, 0.053, 0.052, 0.051]))
    groups[glass].append(transverse([0.269, 0.38, 0.51, 0.65, 0.78, 0.895],
                                    [0.5, 0.542, 0.59, 0.635, 0.684, 0.728],
                                    [1.224, 1.158, 1.06, 0.961, 0.852, 0.741],
                                    [0.051, 0.063, 0.075, 0.079, 0.073, 0.059]))
    groups[glass].append(transverse([-1.085, -0.93, -0.79, -0.65, -0.54],
                                    [0.667, 0.629, 0.58, 0.528, 0.492],
                                    [0.775, 0.864, 0.973, 1.09, 1.207],
                                    [0.035, 0.038, 0.052, 0.06, 0.054]))
    groups[carbon].extend([
        box((0, 0.15, 2.23), (1.97, 0.058, 0.39)),
        box((0, 0.179, -2.24), (1.73, 0.11, 0.39)),
        transverse([-2.285, -2.21, -2.02, -1.88], [0.94, 0.97, 0.975, 0.955],
                   [1.181, 1.157, 1.115, 1.104], [0.005, 0.013, 0.005, 0.002]),
        box((0, 0.765, 0.69), (1.32, 0.115, 0.24)),
    ])
    groups[trim].extend([
        box((0, 0.307, 2.366), (0.96, 0.185, 0.045)),
        box((0, 0.365, -2.386), (1.01, 0.14, 0.048)),
        box((0, 0.7, -0.4), (1.13, 0.12, 0.81)),
    ])
    for x in np.linspace(-0.44, 0.44, 11):
        groups[carbon].append(box((x, 0.31, 2.395), (0.014, 0.16, 0.041)))
    for sign in (-1, 1):
        side, frame = side_window(sign)
        groups[glass].append(side)
        for a, b in zip(frame, frame[1:] + frame[:1]):
            groups[trim].append(beam(a, b, 0.037, 0.031))
        groups[paint].extend([
            beam((sign * 0.72, 0.696, 0.88), (sign * 0.504, 1.176, 0.267), 0.075, 0.06),
            beam((sign * 0.678, 0.742, -1.066), (sign * 0.49, 1.159, -0.55), 0.074, 0.065),
        ])
        groups[carbon].extend([
            box((sign * 0.919, 0.19, 0.02), (0.151, 0.08, 1.98)),
            box((sign * 0.977, 1.14, -2.073), (0.042, 0.17, 0.45)),
            beam((sign * 0.45, 0.63, -2.05), (sign * 0.56, 1.138, -2.18), 0.079, 0.103),
            beam((sign * 0.69, 0.811, 0.62), (sign * 0.94, 0.887, 0.59), 0.05, 0.051, (0, 1, 0)),
            box((sign * 0.968, 0.891, 0.576), (0.16, 0.076, 0.144)),
        ])
        for k in range(5):
            groups[trim].append(box((sign * (0.29 + 0.071 * k), 0.640 - 0.005 * k, 1.75),
                                    (0.04, 0.014, 0.23)))
        groups[cabin].extend([
            box((sign * 0.307, 0.765, -0.26), (0.33, 0.157, 0.45)),
            beam((sign * 0.307, 0.79, -0.38), (sign * 0.307, 1.12, -0.47), 0.26, 0.082, (0, 0, 1)),
        ])
        for x in (0.26, 0.35):
            groups[harness].append(beam((sign * x, 0.823, -0.22), (sign * x, 1.091, -0.418), 0.033, 0.017))

        # LED modules sit proud of the lamp buckets under their own transparent lenses.
        groups[trim].extend([
            beam((sign * 0.43, 0.498, 2.331), (sign * 0.87, 0.539, 2.187), 0.115, 0.108, (0, 1, 0)),
            beam((sign * 0.38, 0.467, -2.371), (sign * 0.835, 0.472, -2.326), 0.081, 0.062, (0, 1, 0)),
        ])
        # Both endpoints clear the swept bumper. The lens caps the luminous face.
        for h in (0.493, 0.521):
            groups[led].append(beam((sign * 0.447, h, 2.410), (sign * 0.851, h + 0.04, 2.263),
                                    0.026, 0.014, (0, 1, 0)))
        lens_pos = np.array([
            [(sign * 0.43, 0.467, 2.429), (sign * 0.874, 0.511, 2.267)],
            [(sign * 0.43, 0.557, 2.434), (sign * 0.874, 0.595, 2.277)],
        ])
        groups[lens].append(surface(lens_pos, flip=sign > 0))
        groups[tail].append(beam((sign * 0.395, 0.479, -2.414), (sign * 0.842, 0.487, -2.378),
                                 0.036, 0.021, (0, 1, 0)))

    # Roll hoop and braces are visible through the windshield.
    for a, b in zip([(-0.46, 0.72, -0.57), (-0.42, 1.13, -0.54), (0.42, 1.13, -0.54)],
                    [(-0.42, 1.13, -0.54), (0.42, 1.13, -0.54), (0.46, 0.72, -0.57)]):
        groups[alloy].append(beam(a, b, 0.036, 0.036, (0, 0, 1)))

    wheels = []
    for axle, z in (("f", 1.38), ("r", -1.34)):
        for side, sign in (("l", 1), ("r", -1)):
            x = sign * (0.904 if axle == "f" else 0.923)
            pivot = (x, 0.338, z)
            # Calipers stay on the chassis when the wheel mesh spins.
            groups[caliper].append(box((x + sign * 0.071, 0.382, z - 0.16), (0.084, 0.129, 0.078)))
            wheels.append((f"wheel_{axle}{side}", sign, pivot))
    parent = glb.mesh("chassis", groups)
    for name, sign, pivot in wheels:
        wheel = defaultdict(list)
        wheel[rubber].append(turned([(-0.123, 0.237), (-0.126, 0.29), (-0.112, 0.319),
                                     (-0.091, 0.334), (-0.058, 0.338), (0.076, 0.338),
                                     (0.108, 0.327), (0.129, 0.303), (0.132, 0.25),
                                     (0.122, 0.237)], sign, 56))
        wheel[alloy].extend([
            turned([(0.069, 0.224), (0.102, 0.245), (0.133, 0.249), (0.14, 0.238),
                    (0.127, 0.215), (0.104, 0.208)], sign),
            turned([(-0.013, 0.047), (0.113, 0.073), (0.138, 0.064), (0.145, 0.035),
                    (0.145, 0.005)], sign),
        ])
        wheel[rotor].append(turned([(0.014, 0.056), (0.015, 0.196), (0.029, 0.196), (0.03, 0.053)], sign))
        for angle in np.arange(10) * 2 * np.pi / 10:
            c, s = np.cos(angle), np.sin(angle)
            out = angle + 0.17 * sign
            wheel[alloy].append(beam((sign * 0.117, 0.057 * c, 0.057 * s),
                                     (sign * 0.097, 0.225 * np.cos(out), 0.225 * np.sin(out)), 0.024, 0.021))
        for angle in np.arange(5) * 2 * np.pi / 5:
            wheel[trim].append(box((sign * 0.142, 0.045 * np.cos(angle), 0.045 * np.sin(angle)),
                                    (0.014, 0.017, 0.017)))
        glb.mesh(name, wheel, translation=pivot, parent=parent)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE, help="VIR source checkout directory")
    parser.add_argument("--out", type=Path, required=True, help="destination directory")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    road, data, datum = load_ribbon(args.source)
    track = Glb()
    track.doc["asset"]["extras"] = {"source": data["source"], "orthoCredit": "Virginia Geographic Information Network (VGIN), VBMP"}
    tiles = ortho_tiles(args.source, road)
    ground = ground_grid(args.source, road, datum[2], tiles)
    build_road(track, road, ground)
    build_terrain(track, road, tiles, ground)
    car = Glb()
    build_car(car)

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
    }
    for asset, name in ((track, "vir_track.glb"), (car, "gt_car.glb")):
        stats = asset.write(args.out / name)
        print(f"{name}: {stats['triangles']:,} triangles, {stats['materials']} materials, {stats['bytes']:,} bytes")
    (args.out / "vir_meta.json").write_text(json.dumps(meta, indent=2, allow_nan=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
