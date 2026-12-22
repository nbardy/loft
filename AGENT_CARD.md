# Writing Loft v2.1

Start with [quickstart](docs/LOFT_QUICKSTART.md), [consumer guide](docs/LOFT_CONSUMER_CONTEXT.md), [architecture](design_docs/meta_engine.md) and [stdlib index](stdlib/INDEX.md). Run `target/lab/loft context --section geometry` (see `--help`).

Try a [study](docs/STUDIES.md) before polishing. `target/lab/loft docs` lists skills ([visual-studies](.agents/skills/visual-studies/SKILL.md), [game-view-study](.agents/skills/game-view-study/SKILL.md)); see `loft context --guide studies`.

## Build the scene

- `kind` declares columns; `build { emit ... }` adds rows. Put multi-material distances and BSDFs in one `shape(q,n)` tree.
- Keep points/directions typed (`p3@World`, `d3@World`), use units, and keep traced shapes finite with positive divisors.
- **v2.1:** `use wgsl "f.wgsl" as m override { K: 1.0 }`, `//@import`, `reads`/`writes [X as Y]`, `fuse { let a = X |> m::f; Swapchain = (a + b) |> m::g }`; grouped `param` structs, `[T; N]`, `p3`/`v3`/`d3`/`n3(...)@Space`, `with_normal(n2, bsdf)`, brace literals & named GPU `fn` args. Legacy `{{HOLE}}` & `Unused*` stubs are **deprecated** (`corpus/seeds_v2/`).
- Start schedules with `orbit(...)` and `studio_lookdev(field, shade_fn, light_fn, sky, scene_kinds)` (analytic caster last).

| Need | Where to start under `stdlib/` |
| --- | --- |
| Editable geometry | [Multiview fitting](design_docs/crystal_palace/README.md) with `tools/loft-verify/fit_silhouette.py`. |
| Multi-scale surfaces | `materials/continuum.{loft,wgsl}` + `sdf/shape_detail.loft`. [Design](design_docs/continuum_materials.md), [continuum-pbr-craft](.agents/skills/continuum-pbr-craft/SKILL.md), [sdf-character-craft](.agents/skills/sdf-character-craft/SKILL.md). |
| Crowds and audio | `crowd/{combat_sim,clash_physics,mesh_crowd}.loft`, `physics/ragdoll.loft`, `audio/{bus,crowd_bus,signal,spatial/spatial_pipeline,geo/serenity_bell_3d}.loft`. Tools: `loft-tools av-bake`, `tools/audio_qa/audit_audio.py` (`--profile`, `--characterize`, `--ref-mode`), `tools/audio_qa/math_critic.py` ([guide](tools/audio_qa/README.md)). |
| Imported PBR | `materials/pbr_pack` (mips, Toksvig, untiling). `tools/fetch_cc0_packs.py`, `tools/import_{pbr_pack,mtlx,blend,shader,shadergraph,fal_patina}.py`. |
| Stone and cedar | [Texture studio](docs/TEXTURE_CRAFT_GUIDE.md), `textures/{granite_study,bark_wood_study}.wgsl`. |
| Sculpted mass | `field/field.loft` (live 128³ `VolField`, `vol_draw_custom_v2`). |
| Curves, fabric, hair | `MeshSweeps`/`MeshSheets` (`mesh/mesh.loft`), `VolHairLocks` (`field/field.loft`), `openpbr`, `materials/{hair_marschner,glint_ggx,woven_cloth}`. |
| Bounce and lights | `lighting/{gtao_gi,gtao_v2}.loft` (GTAO + bent-normal GI), `lighting/local_lights.loft` (`SceneLights`). |
| Atmosphere/finish | `studio_vol_fog` + `studio_lut_present` (`engines/studio_ray.loft`) or `post/pipeline_fused.loft`. |
| Leaves and moss | `materials/foliage.{loft,wgsl}`. [Lantern Test](scenes/queue6_foliage_smoke.loft). |
| Motion | `motion/{lie,bundle,dcm,dcm_walker,cosserat,skin,pipeline}.loft`. |

Use `textures/bandlimit_lod` for filtered raymarched detail/foliage (`strength = 0.0` bypass). See [Bandlimiting and AA](docs/BANDLIMIT_AND_AA.md).

## Check and inspect

Start from a canonical hero ([Core Renders](docs/CORE_RENDERS.md)).

Run `target/lab/loft check scenes/hero/main.loft`, `loft wgsl-check --forbid-holes`, `loft test-gpu FILE.wgsl --json`, and `loft render --band-rows N` for large shared-GPU stills. Serve previews with `target/lab/loft-tools serve scenes/hero/main.loft --port 7742 --size 512x512` (`.webp` q=95 via `cwebp`):

```sh
curl -fsS http://127.0.0.1:7742/render -d '{"preset":"aaa_plate","out":"plate.webp"}'
```

`POST /pick` returns surface positions/row IDs; `/table` updates rows; `/reload` recompiles; `/render` retains `live` values (set `"audit_hdr": 0` for beauty/AOV; invert sRGB on Swapchain probes). See [STUDIES.md](docs/STUDIES.md) for WGSL contracts (`openpbr.wgsl` → `dfg_lut.wgsl`) and [LOFT_TOOLS_GUIDE.md](docs/pipeline/LOFT_TOOLS_GUIDE.md) for graphs/export/clips.
