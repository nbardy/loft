# Loft studio quickstart

## One-Shot Hero Recipe

1. Copy the [marsh golem hero](../scenes/marsh_golem_hero/) directory and open `main.loft`.
2. Block the silhouette in `anatomy.loft`. Keep the mask and its material boundaries in `mask.loft`.
3. Set the hero view and frame the face against a quiet part of the sky.
4. Seed sheets, sweeps, locks and model-attached lantern rows in the schedule, as in `regalia.wgsl`.
5. Copy the [foliage A/B](../scenes/queue6_foliage_smoke.loft) for backlit fronds. Vary thickness from root to tip.
6. Place the lantern behind the silhouette and center the `studio_vol_fog` clear pocket on its flame.
7. Follow fog with `studio_lut_present` for the split-tone grade and FXAA.
8. Run `target/lab/loft check scenes/<hero>/main.loft`, then compare a four-view plate and its gray thumbnail.

## 1. Scene layout

Save this scene as `scenes/relic/main.loft`. The sphere is a live volume.
The small analytic stud shares its depth buffer and casts into the studio shadow map.

```loft
use stdlib::engines::studio_lookdev::{studio_lookdev}
param radius: f = 0.18 in 0.10..0.25
fn relic(p: rgb) -> f { length(p) - radius }
fn resin(p: rgb, n: rgb, v: rgb, sun: rgb, h_k_cav_th: v4, d1: rgb, occ: v4) -> rgb {
  [0.7,0.45,0.3] * (0.18*occ.x + max(dot(n,sun),0.0)*min(occ.y,occ.z))
}
kind Stud @World (at: p3@World) {
  trace(q) = sphere(q-at,0.04)
  material(q,n) = ggx([0.82,0.54,0.18],0.3,0.8)
}
build { emit Stud(at: [0.13,0.09,0.12]@World) }
schedule Main {
  orbit(at: [0,0,0]@World, radius: 0.85m, height: 0.1m, period: 12s, fov: 38deg)
  studio_lookdev(relic,resin,sun_sky,sky_color,Stud)
}
```

Use a `world` group as the final argument to include several analytic kinds.
Keep the geometry within the bake bounds. The default cube spans −0.35 to +0.35 metres on each axis.

## 2. Live VolField 128³ sculpt and custom shading

`vol_build_live` evaluates the signed distance at voxel centres, applies `VolSculptOps`,
and writes the sculpted distances to `VolField`. Upload brush rows to change the surface.
The recipe above includes these calls. When composing your own schedule, keep the bounds and resolution identical.

```loft
vol_build_live(relic,-0.35,-0.35,-0.35,0.35,0.35,0.35,0.18,2.0,1,128)
# After analytic shading:
vol_draw_custom_v2(resin,-0.35,-0.35,-0.35,0.35,0.35,0.35,0,128,3.2)
```

The seven-argument `resin` callback above receives world position, normal, view and sun directions,
`(mean curvature, Gaussian curvature, cavity, thickness)`, principal direction and
`occ = (ao, vol_sh, map_sh, base_delta_m)`. Return linear HDR RGB.

## 3. Data-driven GPU hair

`vol_hair_locks_shadow()` declares `VolHairLocks`. Follow it with `vol_hair_locks_draw()` after opaque shading.
Each 16-float row contains four cubic Bézier control points in metres, each followed by one scalar.

| Words | xyz | w |
| --- | --- | --- |
| 0–3 | Root | Width radius, positive to activate |
| 4–7 | First handle | Thickness radius |
| 8–11 | Second handle | Wave amplitude |
| 12–15 | Tip | Tint multiplier, negative to skip casting shadows |

The picker returns `lock_id` from `0x7778_0000 | id`.

## 4. Data-driven GPU parametric meshes

Call `mesh_sweeps_shadow(256)` and `mesh_sheets_shadow(64)` after `find_shadow_map` to declare their tables.
Call `mesh_sweeps_draw(256,3.2)` and `mesh_sheets_draw(64,3.2)` after opaque shading, using matching capacities.

| Table | Consecutive groups of four floats | Pick |
| --- | --- | --- |
| `MeshSweeps` (24) | P0 + start radius, P1 + end radius, P2 + aspect, P3 + twist, flute count/amplitude/cap/material, linear RGB + roughness | `0x7779_0000 \| id`, `sweep_id` |
| `MeshSheets` (28) | Top left + active, top right + flare, bottom left + pleat count, bottom right + pleat amplitude, sag xyz + flutter speed, scallop count/depth/collar bow/material, linear RGB + trim width | `0x777A_0000 \| id`, `sheet_id` |

Sweeps use parallel transport along the curve. Set flute amplitude to 1 for facets.
Cap modes 0, 1 and 2 give rounded, open and pointed ends.
Sheets use world-space corners and two-sided normals. A negative material ID skips shadow casting.

Custom sibling `.wgsl` passes plug directly into any schedule alongside `studio_lookdev`:

```loft
pass badge reads [FrameUniform, ShadowMap] writes [ColorHdr, Vis64, DepthBuf] {
  draw("badge.wgsl", "vs_badge", "fs_badge", cull: none, blend: opaque, vertices: 36)
}
```

## 5. GPU multi-horizon GTAO and bent-normal GI

Import `stdlib::lighting::gtao_gi::{gtao_gi}` and place this call after opaque shading and before local lighting or presentation.

```loft
gtao_gi(0.22, 0.68, 0.25)
```

The arguments set radius in metres, AO strength and bounce gain. Three slices take four samples on either side.
Geometry participates by writing its metric eye distance into the second visibility word.

### SceneLights

Studio applies local lights after the 3×3 bilateral GTAO resolve and before bloom.
POST this warm point lantern and cyan capsule lightbar to `/table` (64 bytes per row).

```json
{"table":"SceneLights","replace":true,"rows":[[-0.159,0.083,0.128,0.56,0,0,0,0,1,0.36,0.085,0.24,0.031,0.17,0.35,1],[-0.164,-0.241,0.176,0.39,0.14,-0.241,0.161,1,0.09,0.72,1,0.16,0.026,0.03,0.35,0]]}
```

Pack world XYZ + range, endpoint B or outward axis + type (0 point, 1 capsule, 2 spot), then linear RGB + intensity.
The last four words set emitter radius, wrap (spot outer cosine for spots), contact length and shadow bit 0.
Update world positions with the model pose. Pass an empty row array with `replace` to clear all lights.

## 6. Interactive look-dev server

```sh
loft-tools serve scenes/relic/main.loft --port 7742 --size 512x512
```

In another terminal, request a four-view plate, a cropped plate, or a single resin clay frame.

```sh
url=http://127.0.0.1:7742
curl -sS "$url/render" -d '{"preset":"aaa_plate","out":"plate.webp"}'
curl -sS "$url/render" -d '{"preset":"aaa_plate","crop":[0.25,0.15,0.75,0.85],"out":"detail.webp"}'
curl -sS "$url/render" -d '{"clay":true,"t":1.5,"size":"512x512","out":"resin.png"}'
curl -sS "$url/pick" -d '{"points":[[0.5,0.5]],"t":1.5}'
curl -sS "$url/table" -d '{"table":"MeshSweeps","replace":true,"rows":[[-0.2,0,0,0.02,-0.2,0.2,0,0.01,0,0.25,0,1,0.2,0.1,0,0,6,1,0,1,0.75,0.4,0.12,0.3]]}'
curl -sS "$url/reload" -d '{}'
```

A `.webp` output uses local `cwebp` at quality 95, method 6. Use PNG for pixel diffs.
The plate contains front, hero three-quarter, profile and hero clay views.
Inspect `plate_gray_thumb.webp` for value balance. The reply reports hero focal range,
figure/ground luminance difference, silhouette fill and per-view exposure.
`replace` clears unused rows. Reload after editing source and upload the desired tables again.

## 7. glTF 2.0 export and discovery

```sh
loft-tools export scenes/relic/main.loft --out asset.glb --tables strokes.json
```

Supply a table-name-to-rows JSON object or a `VolSculptOps` row array.
The exported surface follows the sculpted field at `--iso` (default 0) and time `--t`.
Use `--bounds x0,y0,z0,x1,y1,z1` for custom bakers. Mesh positions are in metres.
Find related modules and schedules in the [stdlib index](../stdlib/INDEX.md).
