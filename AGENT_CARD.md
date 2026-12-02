# Writing Loft v1.0

Read [the one-shot hero recipe](docs/LOFT_QUICKSTART.md) first, then [the stdlib index](stdlib/INDEX.md) for module paths and exports. From the checkout, run `target/lab/loft context --section geometry` for public signatures. Other sections include `sculpt`, `pbr`, `engines`, `motion`, `core`, `styles`, `passes` and `cull`.

## Build the scene

- A `kind` declares instance columns. `build { emit ... }` supplies rows. For multi-material analytic geometry, put distances and BSDFs together in one `shape(q,n)` CSG tree.
- Keep points and directions in their declared space (`p3@World`, `d3@World`). Use units on camera and bounded columns. Keep traced shapes finite and divisor columns positive.
- Start the schedule with `orbit(...)` and `studio_lookdev(field, shade_fn, light_fn, sky, scene_kinds)`. Supply an analytic caster as the last argument. The studio includes geometry, GTAO, local lights and bloom. Use the other modules when the brief calls for them.

| Need | Where to start under `stdlib/` |
| --- | --- |
| Rock, cedar, volcanic glass | Start with the [six-line material studio and seven specimens](docs/TEXTURE_CRAFT_GUIDE.md#photograph-a-material-in-six-lines). Bake the same evaluator for 3D with `textures/micro_atlas_baker`. |
| Sculpted mass | `field/field.loft` bakes a live 128³ `VolField` in the studio. Shade tricubic normals, curvature, cavity and thickness with `vol_draw_custom_v2`. |
| Curves, fabric, hair | Upload Bézier `MeshSweeps` and two-sided `MeshSheets` from `mesh/mesh.loft`, or Bishop-frame `VolHairLocks` from `field/field.loft`. |
| Bounce and local emitters | `lighting/gtao_gi.loft` applies 3×3 bilateral GTAO and bent-normal GI. `lighting/local_lights.loft` adds shadowed point lanterns, capsule lightbars and spots via `SceneLights`. |
| Atmosphere and finish | In a custom schedule, replace the studio's bloom presentation with `studio_vol_fog` then `studio_lut_present` from `engines/studio_ray.loft` for heterogeneous fog, a clear pocket, a cinematic split-tone 3D LUT and FXAA. |
| Leaves, ferns, moss | `materials/foliage.{loft,wgsl}` provides thin-walled bifacial `LeafSurface` shading with a proxy-shell normal, waxy cuticle, transmission and Jiménez multi-bounce AO. See the [Lantern Test](scenes/queue6_foliage_smoke.loft) for front/back lighting. |
| Motion | `motion/{lie,bundle,dcm,dcm_walker,cosserat,skin,pipeline}.loft` covers rigid transforms, momentum, foot placement, flexible rods, skinning and composed motion. |

## Check and inspect

Run `target/lab/loft check scenes/hero/main.loft`, then `target/lab/loft-tools serve scenes/hero/main.loft --port 7742 --size 512x512`. Request a four-view beauty/clay plate and its grayscale thumbnail. The server encodes `.webp` at q=95 with `cwebp`.

```sh
curl -fsS http://127.0.0.1:7742/render -d '{"preset":"aaa_plate","out":"plate.webp"}'
```

Inspect the silhouette and focal detail before editing. `POST /pick` returns surface positions and row IDs. `POST /table` updates live rows. `POST /reload` recompiles source edits. Use `loft-tools export` to bake a sculpted field to GLB and `loft play model.glb` to inspect native glTF. See the [tool guide](docs/pipeline/LOFT_TOOLS_GUIDE.md) for graphs, export and clips.
