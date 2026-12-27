# `stdlib_hacky_pack/` — Architecture & Integration Catalog

Proposed promotion into tracked `stdlib/` (`0 LOC` in `crates/`, zero `@group`/`@binding`, zero entry points, zero `fwidth`/`dpdx`/`dpdy`, `0 B` shmem, `100% det: true`):

```text
stdlib/
  styles/
    comic_spiderverse.wgsl      (748 LOC)  Ben-Day halftones, open neck hatch, cyan/magenta rim
    painterly_arcane.wgsl       (764 LOC)  15-35 px gouache planes, 1e-5 zero-black-speck fix
    sculpture_museum.wgsl       (304 LOC)  Bernini eye sculpt, terracotta clay, recess patina bronze
  post/
    ink_and_motion.wgsl         (350 LOC)  analytic Jacobian, Nyquist flute AA, Sobel, joined depth
  groom/
    clump_and_coil_shade.wgsl   (333 LOC)  ribbon inflation, broad KK, soft brows/lashes, coil Beer-Lambert
```

**Total shared library:** `2,499` WGSL lines across `5` composable modules.

## Example Suite (`examples/`, all mounting `clump_hair_v4.bin`)

| Example | WGSL LOC | Params (alpha) | Tables | Passes | Key Imports |
| :--- | ---: | :--- | ---: | ---: | :--- |
| `ex01_comic_portrait` | 157 | `expr`, `yaw` | 4 | 5 | `sv`, `im`, `gc`, `pw` |
| `ex02_arcane_portrait` | 158 | `expr`, `yaw` | 4 | 5 | `arc`, `im`, `gc`, `pw` |
| `ex03_museum_bust` | 138 | `mat`, `yaw` | 3 | 5 | `sm`, `im` |
| `ex04_shinkai_cumulus_v4` | 614 | `anim`, `expr`, `golden_hr`, `yaw` | 4 | 6 | `im`, `gc`, `pw` |

- `clump_hair_v4.bin`: `105,120` `Quad` rows (`1.604 MiB`), `106,896` shadow verts (`262` static clumps), `110,976` main verts (`272` active clumps) — zero headband, zero sawtooth, bold brows, joined winged lashes.
- `ex04_shinkai_cumulus_v4`: upgrades R4-H03 painted billowing cumulus sky (`on dirty(golden_hr)`) + 2–3 px golden light-wrap + exact `0.5°/frame` `anim=0..1` turn onto `clump_hair_v4.bin` & `proportions_woman_v4.wgsl`.
- **Zero-duplication audit:** `0` duplicated `fn eval_face_shadow`, `0` duplicated `fn warped_head_rotation`, `0` hardware derivative calls (`fwidth`/`dpdx`/`dpdy`) across all 4 examples.

## Relationship to Existing `stdlib/materials/continuum_bronze`

- **`stdlib/materials/continuum_bronze.{loft,wgsl}`** (tracked): physical PBR architectural sand-cast tin-bronze using a baked `2×256²` `ContinuumBank` with salt-spray chloride bloom, cuprite tarnish, and directional metallic anisotropy for close-up physically lit hero assets.
- **`sculpture_museum.wgsl`** (this pack): zero-binding, zero-bake stylized gallery bust shader with Bernini incised eyes, terracotta maquette, and live screen-space `ssao`/`crease`/`ridge` multi-cavity recess patina for `<= 2 ms` interactive portraits. Complementary — zero overlap or replacement.

## Static Verification

All 4 examples pass `target/lab/loft wgsl-check --forbid-holes` (exit `0`) and `target/lab/loft check --offline --json` (exit `0`, `det: true`, `0 B` shmem, `<= 3` storage buffers/stage, `0` warnings).
