# Handoff: Unified AAA Hero State & Next-Step Hair Engine Blueprint

**Date:** 2026-12-26  
**Workspace:** `/Users/nicholasbardy/git/loft`  
**Core Invariant Upheld:** **`0 LOC` modified in `crates/`**, **`0` tracked repo files modified** — all code, tables, profiles, reviews, and visual sheets live strictly in `out/` and `agent_notes/`.

---

## 1. Executive Snapshot — Where We Are Right Now

| Subsystem | Current Status | Reality Check |
|---|---|---|
| **GNM v4 383-Mode Live Morph** | **SOLVED** | Lossless CSR sparse gather on Metal GPU (`~0.35–0.41 ms`). |
| **Live Contact & Rigid Stack (`lane02`)** | **SOLVED & INTEGRATED** | `~0.08 ms` live WGSL (`rigid_se3` + `eyelid_cornea` + `drape_tusk` + jaw-following tongue): `0.0000 mm` tooth/tusk stretch, `0` cornea pokes, `0.0000 mm` Orc lip-tusk penetration. |
| **Skin, Eyes, Teeth, Lighting (`aaa_hero_unified`)** | **STRONG / NEAR-AAA** | 3-mip `1024²` 4-slice flattened GNM head atlas (`84 MiB`), BioSkin Beer-Lambert tissue layers, 3-MRT irradiance-only rotated 24-tap Cycles Burley SSS (razor-sharp freckles/pores), physical cornea softbox catchlights (`pupil = 0.00002` linear, exact sphere-fit `r_iris = 0.356`, zero grey halo), clean teeth falloff, shadowed `RimLight` (zero nose frosting), sharp per-pixel analytical Orc scar, Khronos PBR Neutral tonemap. |
| **Hair Rendering Engine & Groom (`stdlib/groom/`)** | **NEXT FRONTIER (STILL WIREY)** | Solved the `lane03` see-through ghost skull/chin and all 33 Claude Opus math/color/burial bugs, **but** hair still reads **wirey / bristle-like** because Loft currently lacks a real hair rendering engine (`stdlib/groom/` is only 31 lines of additive OIT in `curve.wgsl`) and uses procedural Python curves instead of real gravity-draped `0.07 mm` grooms. |
| **Offline Volumetric Lip Flesh (Claude Partner)** | **READY TO PLUG IN** | `DrapeBasis.bin` ABI is locked and ready to ingest Claude’s (`~/git/skyrim_max`) incompressible inner+outer lip thickness + orbicularis ring `(repaired - transferred)` packs at zero extra GPU cost (`0.050 ms`). |

---

## 2. What Was Completed Since the Last Handoff

1. **6-Agent Gemini Helium (High) Parallel Sprint** built `/Users/nicholasbardy/git/loft/out/aaa_hero_unified/` unifying:
   - `lane02` live GPU contact & rigid stack + dynamic expression compression `strain` ([gnm_unified_rig.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_rig.wgsl))
   - 3-mip `1024×1024` 4-slice Canonical Flattened GNM Head Atlas ([bake_unified_tables.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py))
   - Upgraded AAA Face, Eyes, Mouth Shadow & Studio Softbox IBL shader ([gnm_face_unified.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl))
   - Depth-tested solid hair core + front-only AA fringe shader ([gnm_hair_solid.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hair_solid.wgsl))
   - 48k clumped Human & Orc grooms ([build_grooms_v2.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/build_grooms_v2.py))
   - 16-pass deterministic Loft scene + 3-MRT post-composite + 2K linear-SSAA harness ([gnm_hero_unified.loft](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hero_unified.loft), [gnm_unified_post.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_post.wgsl), [render_unified_suite.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/render_unified_suite.py)).
2. **Adversarial Review by `claude -p --model opus`** ([CLAUDE_OPUS_REVIEW.md](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/CLAUDE_OPUS_REVIEW.md)):
   - Claude ported our hair shading to NumPy, predicted our exact rendered sRGB blowout within 5 codes, measured buried strands on the rest mesh, and filed **33 numbered P0/P1/P2 fixes** (verification scripts saved in [out/aaa_hero_unified/tests/](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/tests/)).
3. **5-Agent Gemini Helium (High) Fix Wave** implemented **all 33 Claude Opus review items** + extracted shared [gnm_shared_scene.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_shared_scene.wgsl), re-rendered all 16 shots at `2048² → 1024²` linear-light SSAA with true unscaled 1:1 native 512px crops, and verified every quantitative gate:

| Gate | Pre-Review | Post-All-33-Fixes | Claude Target |
|---|---|---|---|
| Fair human crown sRGB | `222 / 198 / 119` (yellow) | **`90 / 62 / 42`** | Natural chestnut (**PASS**) |
| Dark human crown sRGB | `188 / 131 / 41` (orange) | **`49 / 37 / 30`** | Espresso `52 / 38 / 29` (**PASS**) |
| Pupil linear luminance (`p0.5`) | `0.060` (milky) | **`0.00002`** | `< 0.006` (**PASS**) |
| Orc topknot & braid buried seg0 | `62%` / `100%` (`7.3 mm` deep) | **`0.00%` / `0.00%`** | `0%` (**PASS**) |
| Segment bend `p95` | `34°` / `69°` / `134°` | **`15.87°` / `18.11°` / `19.22°`** | `< 30°` / `< 55°` (**PASS**) |
| Orc scar strands (`core > 0.25`) | Blurry 43-vert smudge | **`0`** (analytical pixel curve) | `0` (**PASS**) |
| `loft check --offline` | 15 passes | **`16` passes, `ok: true`, `0` warnings, `det: true`, `max_storage: 8`** | Pass (**PASS**) |

4. **Apple M4 Metal Profile** ([profile_gpu_v2.json](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/profile_gpu_v2.json), `1024×1024`, 60 frames after 15 warmup, `contended: true` because `--zero-contention` was paused on this shared host):
   - Total 16-pass frame (`4.32M` 16-CP hair ribbon verts × 3 hair passes): `min = 30.35 ms`, `p50 ≈ 37.5 ms`.
   - Breakdown: full 5-pass morph+contact+normals rig `~0.48 ms`, `rim_shadow` `~0.09 ms`, hoisted 12-node `comb` `~3.2 ms`, 3-mip 3-MRT `actor` `~4.8 ms`, irradiance-only `expose` `~0.75 ms`, 4.32M-vert hair raster (`hair_shadow` + `hair_solid` + `hair_fringe`) `~25.1 ms`.

---

## 3. Complete Map of Key Visual Sheets & Docs on Disk

### Latest Renders (`out/aaa_hero_unified/`)
- **Before (`lane03`) vs. After (Post-Claude-Opus Unified Hero, matched camera):** [before_vs_after_hair_and_hero.webp](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/before_vs_after_hair_and_hero.webp)
- **3 Groomed Heroes Studio:** [unified_3heroes_studio.webp](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_3heroes_studio.webp)
- **3 Calibrated Lighting Rigs (Studio / Raking 75° / Daylight):** [unified_3rigs_sheet.webp](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_3rigs_sheet.webp)
- **True 1:1 Unscaled 512px Crops:** [unified_closeup_1to1.webp](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_closeup_1to1.webp)
- **1024² 4-Slice Atlas Preview (16 channels):** [unified_atlas_preview.webp](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_atlas_preview.webp)
- **Full Technical Report:** [out/aaa_hero_unified/REPORT.md](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/REPORT.md)
- **Claude Opus 33-Item Review:** [out/aaa_hero_unified/CLAUDE_OPUS_REVIEW.md](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/CLAUDE_OPUS_REVIEW.md)

### Prior Milestones (For Reference / Comparison)
- **Bald AAA Skin Sprint (`5.156 ms` steady-state Metal p50):** [out/aaa_face_sprint/REPORT.md](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/REPORT.md), [before_vs_after_aaa.webp](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/before_vs_after_aaa.webp)
- **Wave 2 `lane02` Contact Stack (`0.1155 ms`):** [out/gnm_wave2/lane02_gpu_contact_stack/REPORT.md](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/REPORT.md)
- **Wave 2 `lane03` Initial 48k Groom:** [out/gnm_wave2/lane03_gnm_groom/REPORT.md](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/REPORT.md)
- **Strategy & Synthesis Index:** [agent_notes/2026-12-25_vera_gnm_strategy/README.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/README.md) (docs `01`–`09`, including Claude’s earlier handoff [08_PARTNER_HANDOFF_TO_CLAUDE.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/08_PARTNER_HANDOFF_TO_CLAUDE.md)).

---

## 4. Exact Diagnosis of Why Hair Still Looks Wirey (Stop Patching!)

We verified the actual codebase state:
- **Our BSDF port IS solid:** [stdlib/materials/hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl) (`135 LOC`) is an accurate port of **Chiang et al. (2016) / PBRT-v4 §9.9** (same fiber scattering model Blender Cycles Principled Hair uses).
- **We do NOT have a real Hair Rendering Engine yet:** [stdlib/groom/](file:///Users/nicholasbardy/git/loft/stdlib/groom/) contains only **one 31-line file** ([curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl)) for additive Beer-Lambert OIT.
- **That created a no-win tradeoff in the prototype rasterizer:**
  - Pure additive OIT (`lane03`) → thin strands look **see-through** (ghost skull/chin).
  - Hard `cover < 0.5` alpha cutout (`aaa_hero_unified`) → 100% solid, **but** forces fat `0.205–0.26 mm` strands (3× real human `0.07 mm` hair) with razor-sharp binary silhouettes → **wirey plastic needles/bristles**, compounded by stiff procedural radial beard/mustache/eyelash curves and no volumetric multiple-scattering softness.

---

## 5. Recommended Next Sprint — The Real Hair Engine & Groom Stack (0 LOC in `crates/`)

Do **not** keep tweaking `0.5` cutout parameters. Next session should execute these 4 clean tracks:

### Track A — Build a Real `stdlib/groom/` Hair Rendering Engine (Reference Port, `0 LOC` in `crates/`)
Port proven **AMD TressFX / Unreal MetaHuman Hair Strands + Zinke (2008) Dual-Scattering** architecture cleanly into `stdlib/groom/`:
1. **Per-Pixel Depth-Sorted K-Buffer (`K = 8` front-most hair fragments per pixel):**
   - Replace both additive OIT and hard `0.5` binary cutouts with a per-pixel sorted K-buffer (exact front-to-back alpha `over` compositing) — OR Hybrid Sculpted Lock Base + Soft-AA `0.07 mm` strands for an immediate `< 8 ms` real-time tier.
   - Allows every strand to return to **true silky `0.06–0.08 mm` physical human width** (`0.05 mm` lashes) with **100% solid occlusion (zero ghost skull)** AND **silky anti-aliased softness (zero wire edges)**.
2. **`64³` Voxel Density Grid + Zinke Dual-Scattering (`~0.5–1.0 ms`):**
   - Voxelize 3D hair strand segments into a `64³` density volume to compute smooth forward transmittance + backward multi-bounce scattering (what gives MetaHuman & Cycles hair velvety volume instead of harsh binary shadowed wires).
3. **Adaptive Strand LOD (cuts hair raster from `25 ms` → `< 6 ms`):**
   - Keep `16` CPs only for long scalp hair & braids; pack short beard/mustache/brows/lashes at `4–6` CPs + frustum/backface culling.
4. **Optional Cycles-Parity Reference Pass:** WGSL BVH ray-traced micro-cylinder hair integrator using the exact same `hair_marschner.wgsl` for offline hero-still ground truth.

### Track B — Real Groom Geometry (Eliminate Stiff Procedural Python Curves)
1. **Import Real 3D Strand Grooms onto GNM’s Scalp:** Use Loft’s existing Blender/Alembic strand importer ([tools/loft-verify/mhr/curves.py](file:///Users/nicholasbardy/git/loft/tools/loft-verify/mhr/curves.py)) with real artist-sculpted Blender Hair Curves or public academic strand libraries (**USC-HairSalon**, 343 real 3D hairstyles) warped cleanly to GNM `UDIM 1001`.
2. **Physics-Draped Procedural Facial Hair & Lashes:** Replace stiff radial curves with XPBD gravity-relaxed soft lock drapes (beard hugging the jawline, soft root-emergence alpha fade over first `2 mm` out of the pore, delicate curved `0.05 mm` lashes with zero spider-leg jitter).

### Track C — Claude Partner Volumetric Lip Flesh Integration (`~/git/skyrim_max` → `DrapeBasis.bin`)
- Ingest Claude’s offline incompressible outer+inner lip thickness + orbicularis muscle ring `(repaired - transferred)` packs directly into `DrapeBasis.bin` (`0.050 ms` unchanged GPU cost) and run the shared blind test (**1 snarl on Human + Elf + 3 Orcs**).

### Track D — Optional Final 15% Skin Photorealism
- Run `lane08` BioSkin Inversion on one public high-res human scan/portrait (e.g., ICT-FaceKit / Wikihuman Digital Emily) directly into our flattened `FaceAtlas` biological layers (`melanin`, `blood`, `pores`, `oil`) for genuine non-repeating human micro-topography while preserving 100% procedural ethnicity/age/orc/scar editability.

---

## 6. Quick Resume Commands

```sh
# Offline verify current 16-pass unified hero scene (0.3s)
/Users/nicholasbardy/git/loft/target/lab/loft check --offline --json \
  /Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hero_unified.loft

# Re-render all 16 2048->1024 linear-SSAA shots + 4 sheets (~80s on M4 Metal)
/Users/nicholasbardy/git/loft/tools/gpu_lock.sh --gpu-burst --cpu-cores 1 \
  uv run --no-project --with numpy --with pillow \
  python /Users/nicholasbardy/git/loft/out/aaa_hero_unified/render_unified_suite.py

# Profile on Apple M4 Metal (use --zero-contention when unpaused on host)
/Users/nicholasbardy/git/loft/tools/gpu_lock.sh --gpu-burst --cpu-cores 1 \
  /Users/nicholasbardy/git/loft/target/lab/loft profile \
  /Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hero_unified.loft \
  --size 1024x1024 --frames 60 --warmup 15 \
  --json /Users/nicholasbardy/git/loft/out/aaa_hero_unified/profile_gpu_v2.json
```
