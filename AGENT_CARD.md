# Writing Loft v1.0

Read [the one-shot hero recipe](docs/LOFT_QUICKSTART.md) first, [Meta-Engine Philosophy & Anti-Patterns](design_docs/meta_engine.md) before touching architecture, and [the stdlib index](stdlib/INDEX.md) for module paths and exports. From the checkout, run `target/lab/loft context --section geometry` for public signatures. Other sections include `sculpt`, `pbr`, `engines`, `motion`, `core`, `styles`, `passes` and `cull`.

## Build the scene

- A `kind` declares instance columns. `build { emit ... }` supplies rows. For multi-material analytic geometry, put distances and BSDFs together in one `shape(q,n)` CSG tree.
- Keep points and directions in their declared space (`p3@World`, `d3@World`). Use units on camera and bounded columns. Keep traced shapes finite and divisor columns positive.
- Start the schedule with `orbit(...)` and `studio_lookdev(field, shade_fn, light_fn, sky, scene_kinds)`. Supply an analytic caster as the last argument. The studio includes geometry, GTAO, local lights and bloom. Use the other modules when the brief calls for them.

| Need | Where to start under `stdlib/` |
| --- | --- |
| **Multi-scale hero materials (0.2 mm → 20 m, pure code)** | Start with **`materials/continuum.{loft,wgsl}`** (`2×256²` linear-moment pyramid, 3.33 MiB, `0 LOC` in `crates/`), [design_docs/continuum_materials.md](design_docs/continuum_materials.md), and skill [continuum-pbr-craft](.agents/skills/continuum-pbr-craft/SKILL.md). Wrap existing winning shaders (`bark_wood_study.wgsl`, `granite_study.wgsl`, `woven_cloth.wgsl`) rather than rewriting from scratch. |
| **Material & character look-dev studies** | Follow [docs/STUDIES.md](docs/STUDIES.md) for standardized multi-bounce HDR shader-ball/slab studies, anchored zooms, PBR AOVs, Sets of Golems, and pairwise branching/reflection. |
| Imported CC0 / static PBR packs | `materials/pbr_pack` for mipmapped PBR, Toksvig roughness and Heitz–Neyret untiling. Use `tools/fetch_cc0_packs.py` and `tools/import_{pbr_pack,mtlx,blend,shader,shadergraph,fal_patina}.py` for CC0, image maps, MaterialX, Blender, GLSL/SPIR-V/Shadertoy, Unity ShaderGraph and fal.ai. |
| Procedural stone, cedar, volcanic glass (legacy/wrapping base) | [six-line material studio and seven specimens](docs/TEXTURE_CRAFT_GUIDE.md#photograph-a-material-in-six-lines) (`textures/{granite_study,bark_wood_study}.wgsl`); promote into `materials/continuum` for multi-scale 3D heroes. |
| Sculpted mass | `field/field.loft` bakes a live 128³ `VolField` in the studio. Shade tricubic normals, curvature, cavity and thickness with `vol_draw_custom_v2`. |
| Curves, fabric, hair | Upload Bézier `MeshSweeps` and two-sided `MeshSheets` from `mesh/mesh.loft`, or Bishop-frame `VolHairLocks` from `field/field.loft`. Shade with extended `openpbr` and `materials/{hair_marschner,glint_ggx,woven_cloth}`. |
| Bounce and local emitters | `lighting/gtao_gi.loft` applies 3×3 bilateral GTAO and bent-normal GI. `lighting/local_lights.loft` adds shadowed point lanterns, capsule lightbars and spots via `SceneLights`. |
| Atmosphere and finish | In a custom schedule, replace the studio's bloom presentation with `studio_vol_fog` then `studio_lut_present` from `engines/studio_ray.loft` for heterogeneous fog, a clear pocket, a cinematic split-tone 3D LUT and FXAA. |
| Leaves, ferns, moss | `materials/foliage.{loft,wgsl}` provides thin-walled bifacial `LeafSurface` shading with a proxy-shell normal, waxy cuticle, transmission and Jiménez multi-bounce AO. See the [Lantern Test](scenes/queue6_foliage_smoke.loft) for front/back lighting. |
| Motion | `motion/{lie,bundle,dcm,dcm_walker,cosserat,skin,pipeline}.loft` covers rigid transforms, momentum, foot placement, flexible rods, skinning and composed motion. |

Use `textures/bandlimit_lod` for footprint-filtered raymarched detail and foliage (`strength = 0.0` bypass). Choose AA for the pipeline. See [Bandlimiting and AA](docs/BANDLIMIT_AND_AA.md).

## Check and inspect

Start from a canonical hero and check for deprecated look-alikes. See [Core Renders](docs/CORE_RENDERS.md).

Run `target/lab/loft check scenes/hero/main.loft`, then `target/lab/loft-tools serve scenes/hero/main.loft --port 7742 --size 512x512`. Request a four-view beauty/clay plate and its grayscale thumbnail. The server encodes `.webp` at q=95 with `cwebp`.

```sh
curl -fsS http://127.0.0.1:7742/render -d '{"preset":"aaa_plate","out":"plate.webp"}'
```

Inspect the silhouette and focal detail before editing. `POST /pick` returns surface positions and row IDs. `POST /table` updates live rows. `POST /reload` recompiles source edits. **Note:** `live` parameters in `POST /render` **persist across requests** (always pass `"audit_hdr": 0` explicitly on beauty/AOV frames), and `Swapchain` output applies sRGB transfer (invert sRGB on numeric probes). See [docs/STUDIES.md](docs/STUDIES.md) for the WGSL include/binding contract (`openpbr.wgsl` → `dfg_lut.wgsl`) and the category catalog of forkable textures, and [tool guide](docs/pipeline/LOFT_TOOLS_GUIDE.md) for graphs, export and clips.
