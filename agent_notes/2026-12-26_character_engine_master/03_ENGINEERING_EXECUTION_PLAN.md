# 03 — Engineering Execution Plan (Milestones E0 → E4)

**Goal:** Take Loft’s character engine from today’s **4.5/10** unintegrated component prototypes to a **certified `≤ 10 ms` p95 @ `1024²` unmistakable MetaHuman-grade Human Hero** on Apple M4 Metal, then generalize to diverse Humans, Orcs/Elves, and Crowds.

**Hard architectural invariants (all milestones):**
- **`0 LOC` in `crates/`** (all runtime work in `.loft` / `.wgsl` under `stdlib/` and `experimental_lib/`; tooling in `tools/loft-verify/`).
- **Deterministic schedules only** (`det: true`, no ROVs/fragment interlocks, no hardware ray queries, no float atomics).
- **≤ 8 storage buffers per pass** (Loft warns above 8, hard error above 10).
- **One human hero first.** Do not spend cycles on Orcs, multi-identity polish, or partner lip-drape integration until Milestone E2 passes.

**Source baseline status (measured on disk):**
- Unified baseline ([profile_gpu_v2.json](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/profile_gpu_v2.json)): `p50 = 37.41 ms`, `p95 = 44.32 ms` (Apple M4 Metal, `1024²`, **contended**).
- Standalone Lane A hair prototype ([profile_gpu.json](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/profile_gpu.json)): `p50 = 33.54 ms`, `p95 = 38.29 ms` (M4 Metal, **contended**; `load_control 2.82 → 1.92 ms`; `60/60` frames show async non-monotonic `frame_stamps[].ticks`).
- Standalone Lane C wrinkle prototype ([profile_gpu.json](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/profile_gpu.json)): `p50 = 6.37 ms`, `p95 = 9.72 ms` (M4 Metal, **contended**; `load_control 2.89 → 2.72 ms`).
- **Merge gate verdict ([12_FINAL_OPUS_MERGE_GATE_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md)):** DO NOT MERGE. No integrated GPU frame has been rendered yet; Lane D & Lane E bakes are pending host memory clearance.

---

## 1. Ranked Bottleneck Analysis (Visual + Performance)

Ranked by impact on getting one unmistakable MetaHuman-grade human hero under `10 ms` @ `1024²`.

| Rank | Bottleneck | Domain | Measured / Audited Evidence | Fix Milestone |
|---:|---|---|---|---|
| **#1** | **Authored groom & sculpt asset quality ("carved wood / felt")** | Visual (critical) | Scalp hair `4/10`, beard `3/10`, brows `3/10`, lashes `2/10`, overall `4.5/10`. Human hair has only 2 visual scales (solid helmet + wire needles), missing intermediate lock breakup. Beard looks like uniform felt (`y ∝ -len * t^0.96`). Brows median bend `0.30°`. Lashes start buried inside lid (`96.8%` first segment buried in baseline; `436/440` inward root dir). Uniform sphere-like skin lacking `0.5–15 mm` asymmetry & Duchenne eye crinkle. | **E1** |
| **#2** | **Lane A `deep_min` + `deep_sum` global-atomic shadow hotspot (`~21 ms` p50)** | Perf (critical) | Measured in Lane A `profile_gpu.json` (M4 Metal, contended): `deep_min` `p50 = 10.53 ms` (`p95 = 11.79 ms`) + `deep_sum` `p50 = 10.46 ms` (`p95 = 11.73 ms`) = **`21.17 ms` combined p50** (`23.14 ms` p95), vs `comb_guides` **`0.15 ms`**, `expand_and_bin` **`0.14 ms`**, `prelight` **`0.57 ms`**, `opaque` **`1.39 ms`**, and `resolve_hair_locks` **`6.16 ms`**. Root cause in [hair_lock_engine.wgsl:296-318](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/hair_lock_engine.wgsl#L296): unculled span AABBs flood **4.6M texels in each pass** (`29,728` spans), run full 4-quadrant analytical coverage per shadow texel, and issue global `atomicMin` + `atomicLoad` + 4× `atomicAdd` into a `20 MiB` buffer twice. *(Caveat: `60/60` frames have overlapping async ticks; re-measure monotonically after replacement.)* | **E0 / E2** |
| **#3** | **Incompatible upstream bakes & broken integration seams** | Correctness (P0) | Baseline baker merges lane01 rest, `exp06` expressions (`jaw_drop` human `0.24`, orc `0.62`), and lane02 jaw poses (`jaw_drop` human `0.52`, orc `0.48`) — causing `6.45 mm` front lower dental offset and `9.52 mm` lip disagreement in human smile, `53` orc upper/lower tooth crossings (drops to `0` when refitted). Required tables (`FrameData`, `OpaqueDraw`, `CorneaDraw`, `TissueZone`) are unbaked. Combined actor pass hits `12` storage buffers (over Loft's `8` warn / `10` error cap). **7 P0 + 11 P1 Opus bugs** block a coherent merge. | **E0** |
| **#4** | **Lane A `resolve_hair_locks` (`6.16 ms` p50) + per-span lighting + `key_depth` (`10.22 ms` p50)** | Perf (major) | Lane A visits **21.0M span candidates/frame** (up to `326` per `16×16` tile) in `resolve_hair_locks` (`p50 = 6.16 ms`, `p95 = 7.91 ms`). `prelight` lights both endpoints of `29,728` spans (**`59,456` evaluations** instead of **`33,856`** per-knot). `key_depth` spikes (`p50 = 10.22 ms`, `p95 = 24.30 ms`) under contention/overdraw. Additionally, Lane A's GPU shader uses the quadrant-product estimator (`0.08642` two-ray gap error — fails `< 0.025` gate); the passing `0.00295` estimator is CPU-only. | **E0 / E2** |
| **#5** | **Face pass bandwidth, duplicated lighting & measurement invalidity** | Perf + Verification | Lane C `skin_view` runs at `p50 = 4.75 ms` (`p95 = 8.41 ms`) contended; baseline actor + cornea is `5.95 ms` p50 due to `84 MiB` uncompressed atlas (`384–768 B/px` trilinear reads), redundant procedural noise, and `25+9+9` shadow taps. Verification scripts still carry stale `8-CP` ABIs, tone-mapped lossy "SSAA" resizing, mismatched before/after cameras, and `inverse ACES` while shader runs PBR Neutral. | **E0 / E2** |

---

## 2. Milestone E0 — Merge-Gate Bug-Fix & Single Coherent Baker Sprint

**Objective:** Fix every P0/P1 bug from [12_FINAL_OPUS_MERGE_GATE_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md), eliminate the `21 ms` global-atomic shadow hotspot and redundant lighting work, and emit **one SHA-256-locked table set** from one baker.

**Owners:** Rig/Baker lead (Lane D) + Hair lead (Lane A) + Skin/Lighting lead (Lane E + C).  
**Estimated effort:** **3–4 engineering days** (1 day edits across all files in a single pass, 1 day coherent bake + CPU falsifiers, 1–2 days first integrated render & shadow replacement check).

### 2.1 All 7 P0 Bugs (Hard Blockers)

Paths relative to `/Users/nicholasbardy/git/loft/out/astra_frontier_sprint/`.

| # | File & Line | Bug | Exact Fix | Verification Test |
|---:|---|---|---|---|
| **P0-1** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:438` | Tangent determinant typo: last factor is `duv_dx.x` instead of `duv_dy.x`. Rotated UVs flip handedness and invert pores into bumps. | Change to `duv_dx.x * duv_dy.y - duv_dx.y * duv_dy.x`. | Unit test on 90°/180° rotated UV patch: determinant sign stays positive, pore normal slope matches rest-space reference. |
| **P0-2** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:810`, `:1082`, `:870-872`, `:1084-1085` | Iris rotates twice with gaze (`a.q` is already rest position, yet inverse eye rotation is applied to it). All Lane D poses use identity gaze, masking this bug. | Set `e_local = unit3(a.q - eye_c)` and apply inverse eye rotation **only to `v`**. Drive lid shadows (`:870-872`, `:1084-1085`) from live `unit3(a.p - eye_c)`. | 20° L/R/U/D gaze test: pupil center tracks within **`< 0.5°`** of cornea apex; lid shadow follows moving eyelid margin. |
| **P0-3** | `lane_a_hair_locks/hair_lock_engine.wgsl:100`, `:458` | Depth & projection mismatch: Lane A uses reciprocal depth + local `camera()`, while Lane E uses linear depth (`860 mm` → `0.663` vs `0.313`). Every hair span in front of face is culled. | Replace depth test with `if z >= scene::linear_depth_mm(opaque) { continue; }`. Replace `camera()` with `scene::project_pt` (cm, yaw, pitch). | Integrated frame check: foreground bangs/lashes visibly occlude skin at `z = 860 mm`; zero premature culling in depth-sweep test. |
| **P0-4** | `lane_d_p0_rig_fix/bake_coherent_rig.py:751`, `:790` | Neutral human gets mostly-orc lip drape: neutral SVD coefficients are `0`, but shader always adds `y_mean` (trained on 48 orcs / 6 humans). Stats hard-code `0.0 mm` and `verify_dental_and_lashes.py:776` skips neutral. | Set `y_mean = 0` (**uncentered SVD**). Add `neutral` and `human_blink` to `verify_dental_and_lashes.py`. | Assert neutral lip drape max displacement `== 0.000 mm` on Human, Human 2, and Orc; check blink eyelid seal. |
| **P0-5** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:719` | Wrinkle hook placed inside `grad_uv` → passed through `perturb_normal`, attenuating `0.339 → 0.217` and bypassing Lane C's two-lobe integral. | Remove hook from `:719`; splice Lane C `filtered_panel` at the specular block (`:1037-1047`). | Compare integrated specular RMSE against reference: matches Lane C `94.94%` improvement vs Gaussian (`< 3%` dark-skin zoom drift). |
| **P0-6** | Baker output (`tables/` empty across baseline + lanes D/E) | Missing required runtime tables: `FrameData`, `OpaqueDraw`, `CorneaDraw`, `TissueZone`. Baseline symlinks point to empty directories. | Extend `bake_coherent_rig.py` into **one unified baker** (schema in §2.3 below) emitting every table + SHA-256 `manifest.json`. | `verify_rig_manifest()` passes with tamper-rejection check; `loft check --offline` loads all tables cleanly with zero missing files. |
| **P0-7** | Integrated actor pass binding count | Lane E (`7`) + Lane C (`4`) + Lane A (`1`) = **`12` storage buffers** (Loft warns `> 8`, hard errors `> 10`). | Pack wrinkle phase into `OpaqueDraw.w`, tissue into `Rest[2].zw`, arc-length into `FrameData`, delete `4 MiB` phase atlas; actor pass binds exactly **`7` buffers** (`Body`, `Rest`, `OpaqueDraw`, `Normals`, `FrameData`, `FaceAtlas`, `Deep`). | `loft check --offline --json` reports `max_storage_per_stage <= 8` across every pass (`actor == 7`). |

### 2.2 All 11 P1 Bugs (Wrong Visual / Physical Output)

| # | File & Line | Bug | Exact Fix | Verification Test |
|---:|---|---|---|---|
| **P1-1** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:1096`, `:1109` | Rim glint multiplied by Fresnel twice. | Pass `vec3f(1.0)` as `f0` into rim glint evaluation. | White-furnace / grazing rim lobe check: energy ratio matches analytic single-Fresnel curve (`±1%`). |
| **P1-2** | `lane_e_p0_face_polish/gnm_shared_p0.wgsl:197` + `gnm_face_p0.wgsl:1046` | Rim light double-counted as both softbox panel and GGX lobe. | Drop panel's `rim_l` contribution; evaluate rim once via Lane C `filtered_panel`. | Toggle rig 2 rim light solo: peak irradiance matches emitter definition within `±2%`. |
| **P1-3** | `lane_e_p0_face_polish/gnm_shared_p0.wgsl:120` | Emitter angular variance `2×` too wide (Lane C's constant is correct). | Replace variance factor with `0.1666667` (`1/6`). | Cross-check `emitter_alpha_var` vs Lane C reference to `< 1e-5`. |
| **P1-4** | `lane_e_p0_face_polish/gnm_shared_p0.wgsl:181-183` | Fixed divisors put rig 1 fill `12.5%` too high and rig 2 rim `15%` too low. | Delete `get_rig_lights`; read everything through `get_rig_env`. | Check irradiance on neutral card in all 3 rigs vs analytical `emitter_irradiance` (`< 1%` error). |
| **P1-5** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:652` | `+0.36` lip offset cuts `52%` blanching down to `~30%`. | Multiply by live blood filling factor **after** adding the `+0.36` base offset. | Lip-press synthetic filling fixture: measured center blanching restores to `50–54%`. |
| **P1-6** | `lane_e_p0_face_polish/gnm_face_p0.wgsl:637`, `:698`, `:703` | Strain redness and creases double up with Lane C active. | Gate/disable legacy strain redness & procedural creases wherever Lane C wrinkle/hemo is enabled. | Diff neutral vs smile with Lane C on/off: zero double-stacked reddening or crease darkening. |
| **P1-7** | `lane_c_wrinkle_optics/skin_wrinkle_hemo.wgsl:190-193` | Strain/distance thresholds are in **mm**, while Lane E positions are in **cm**. | Multiply world/rest positions by `10.0` at threshold entry. | Smile frame activates forehead/crow's-feet wrinkles at identical amplitudes as Lane C standalone (`±2%`). |
| **P1-8** | `lane_c_wrinkle_optics/bake_wrinkle_and_hemo.py:75-77` | Wrinkle tables baked on stale `0.52` jaw pose and template head. | Read Lane D's live `Body` buffer and manifest hash; reject mismatched hashes. | SHA-256 of Lane D `Body` matches `wrinkle_manifest.json`; regenerate wrinkle phase cleanly. |
| **P1-9** | `lane_a_hair_locks/hair_lock_engine.wgsl:39`, `:387-389` | Hair lights hardcoded to rig 0; key irradiance is `3.20` while skin expects `~5.4`. | Drive hair key & fill from `π × emitter_irradiance` via shared `FrameData`; tune rim separately. | Bald-vs-hair gray-sphere match across rigs 0, 1, 2: diffuse luminance agrees within `±3%`. |
| **P1-10** | `lane_e_p0_face_polish/pack_compact_atlas.py:821-827` | Atlas baker invents its own procedural hair roots instead of using Lane A's roots. | Export Lane A root UVs; invoke baker with `--groom-roots` and hash-check pairing. | Zero-offset overlay check: underpaint follicle map peak aligns `< 0.5 mm` with actual strand roots. |
| **P1-11** | `lane_d_p0_rig_fix/gnm_rig_p0.wgsl:478` | `"0.0000 mm overlap"` holds only at vertices (Lane B's vertex-only guard still leaked `3.62 mm` edge overlap). | Evaluate **edge midpoints** through `Ring` in addition to vertices during collision/drape guard. | Bidirectional Moller–Trumbore edge-vs-triangle test reports `0` crossing pairs across human neutral, smile, blink. |

### 2.3 Additional E0 Mandatory Performance & Seam Fixes

1. **Replace Lane A's `21.17 ms` `deep_min` + `deep_sum` atomic shadow passes (`→ < 1.0 ms` target):**
   - Current flaw: [hair_lock_engine.wgsl:296-318](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/hair_lock_engine.wgsl#L296) loops over full inflated span AABBs, evaluates 4-quadrant analytical coverage per texel, and hits global `atomicMin` + `atomicLoad` + 4× `atomicAdd` on `1024² × 5` words twice.
   - **Fix:** Replace with a **single tiled/box deep-opacity shadow pass** (512² deep-opacity map = `4×` fewer texels, OR `8×8` conservative tile-line rasterization with half-res `512²` cumulative depth bins + 1 cheap capsule/box transmittance stamp per span). Drop the 4-quadrant primitive integral in shadow space (use fast analytical centerline distance). Filter transmittance with **one 3×3 box filter** at shade time. Target: **`≤ 0.8 ms`** combined (a **`~25×` drop** from `21.17 ms`).
2. **Per-knot prelighting (`59,456 → 33,856` evaluations):**
   - Move `prelight` from per-span-endpoint (`2 × 29,728 = 59,456`) to per-knot (`33,856`), interpolating lit RGB + opacity linearly across spans (`43%` less Chiang LUT + shadow fetch ALU).
3. **Rim shadow filter:** Return Lane E's rim shadow from **25 taps → 9 taps** (matches budget; softbox angular penumbra handles low-frequency softness).
4. **Hair composite seam (`HOOK_HAIR_LOCKS`):** Use `col = fine.rgb + col * (1.0 - fine.a);` (do **not** use `fiber::over`, which expects a different premultiplied/alpha contract). Draw hair lock cores to `HairSolid` + `HairZ` and test spans against `min(face_z, core_z)`.
5. **Port Lane A's passing joint two-ray coverage estimator to WGSL** (or validate error `< 0.025` against reference before E2 exit — CPU-only `0.00295` estimator must match GPU `0.08642` fix!).
6. **Single-baker table consolidation (cuts VRAM & keeps actor at 7 storage buffers):**
   - Copy eye centers `FrameData[4..5]` from `PoseParams[9..10]`.
   - Store wrinkle phase in `OpaqueDraw.w` (currently always `0`, matched by triangle ID); pack fade in fractional part of `.x`.
   - Move `TissueZone[2].yz` into unused `Rest[2].zw`.
   - Append arc-length table to `FrameData`.
   - **Delete** the `4 MiB` phase atlas (line 183 only hits when already equal to interpolated phase within `0.001`).
   - Store hair knots in **root-triangle space** (deletes `Head` and `pose_head` dependencies).
7. **Fix verification harness:** Linear HDR readback before tone-mapping (stop tone-mapped WebP pseudo-SSAA), matched cameras across before/after comparisons, external monotonic `frame_stamps[].ticks` analyzer (bypassing `crates/loft-native/src/lib.rs:78-82` overlap double-counting).

**E0 Entry Gate:** Host `agent-build --status` clears (`swap < 12 GiB`, available RAM `> 10%`).  
**E0 Exit Gate:**
- All 7 P0 + 11 P1 rows green with recorded unit tests.
- Single baker emits `tables/*.bin` + `rig_manifest.json` (`verify_rig_manifest()` passes + tamper test rejects).
- `loft check --offline --json` exits `0`, `max_storage_per_stage <= 8`, all passes `det: true`.
- Neutral drape `== 0.000 mm`; `20°` gaze pupil-apex `< 0.5°`; Lane A shadow replacement `< 1.0 ms` on contended check; `0` inward lash roots.

---

## 3. Milestone E1 — Real Authored Asset & Groom Pipeline

**Objective:** Kill the **"carved wood / felt / graphic polygon"** look by replacing synthetic hair equations with real artist-authored curves and upgrading one human identity with real `0.5–15 mm` sculptural asymmetry and a Duchenne smile.

**Why this is the #1 visual gate:** More GPU resolution, more CPs, or fancier Chiang lobes will only render the same bad procedural hairstyle faster. The missing piece is **intermediate spatial lock organization** (primary swept sections → secondary locks → loose surface microtufts → wispy flyaways).

**Owners:** Technical Artist / Groom pipeline lead + Hair engine lead (Lane A).  
**Estimated effort:** **4–6 engineering days** (parallelizable with late E0 shader polish once E0 table ABI freezes).

### 3.1 Real Hairstyle Import Pipeline (`tools/loft-verify/mhr/curves.py` → GNM)

Adapt [tools/loft-verify/mhr/curves.py](file:///Users/nicholasbardy/git/loft/tools/loft-verify/mhr/curves.py) (which already loads `.blend` Hair Curves / `.abc` Alembic via `load()` and `read_curves()`/`read_splines()`, and binds roots via `BVHTree`):
1. **Decouple input boundary:** Remove hardcoded `(48000, 8, 4)` `Groom.bin` assumption at `curves.py:88`; accept GNM rest topology + variable-length open polylines + per-strand physical radius (defaults: scalp `0.055–0.085 mm`, beard `0.075–0.125 mm`, moustache `0.065–0.105 mm`, brow `0.045–0.080 mm`, lash `0.045–0.075 mm`).
2. **Source assets:** Import **1 curated hero human hairstyle + beard/brow** (Blender Hair Curves / Alembic groom, or curated USC-HairSalon cluster converted to Blender Curves for look-dev licensing check).
3. **Partition into Lane A's 3-scale `H_θ(u)` lock representation:**
   - **Scale 1 — Dense sculpted lock interiors:** Up to `96–256` deformable tapered elliptical sweeps inset strictly where high-density reference transmittance satisfies $T_{\text{ref}} \le 0.01$. **Never** generate a single solid scalp cap; preserve partings, scalp peeks, and negative space.
   - **Scale 2 — Analytic microtuft bundles:** `~1,240` 64-fiber bundles carrying correlated directional highlight breakup (solves the uniform satin-helmet reflection).
   - **Scale 3 — Explicit surface fibers:** `~2,888`–`5,120` fine curves (`≤ 32,768` runtime spans) for hairlines, partings, temple tapers, flyaways, beard edge breakup, brows, and **all** eyelashes (zero opaque cores in brows/lashes/moustache).
4. **Offline deterministic constraint relaxation:** Length, intrinsic bending, root tangent, clump cohesion, gravity, scalp/ear/jaw/neck collision. **Hard gate:** `0` curve reversals (max bend `< 60°` everywhere, eliminating baseline's `168°–180°` kinks).
5. **Groom-derived follicle density:** Feed imported root triangle UVs straight into `pack_compact_atlas.py --groom-roots` so scalp underpaint and beard stubble fade **exactly** match actual strand roots (zero visible synthetic hairline mask border).
6. **Exterior lid-margin eyelashes:** Generate/bind lashes strictly by arc length along the paired exterior `EyeMeta` lid curve outside the wetline, outward normal, consistent signed lateral mirror, collision-solved against cornea + lid (`0/392`–`0/440` inward roots, `0` skin re-crossings).

### 3.2 Sculpted Human Identity (`0.5–15 mm` Anatomy) + Duchenne Smile

1. **Identity-specific meso-anatomy baked into compact `21 MiB` atlas** (`unpack4x8unorm` / `unpack4x8snorm`):
   - Subtle left/right facial asymmetry (`0.5–2 mm` brow height, cheek fullness, jaw angle, nose bridge).
   - Under-eye pretarsal roll + palpebromalar fold, alar cartilage crease, vermilion white-roll, ear helix/antihelix/concha cartilage thickness variation (replacing flat `42 mm` cap).
   - Local oil/roughness map (T-zone specular vs matte cheek/beard zone) and vascular tone baked statically in rest space (eliminates pore swimming under `metric_s` drift).
2. **Duchenne smile expression (replacing wide-eyed cheerful grin):**
   - Couple `cheek_raiser`, `orbicularis oculi` (lower-lid compression + lateral crow's-feet phase driving Lane C wrinkles), reduced sclera exposure, subtle smile asymmetry, philtrum/mouth-corner deformation, and cohesive lip volume.
3. **Teeth, tongue & eye polish:**
   - Single-Fresnel cornea + tear meniscus continuity + soft ruffled pupil boundary + richer medial caruncle (pink wet inner corner).
   - Less-uniform tooth shade/translucency at incisal edge, warm gingival collar, softer inter-tooth crevices.
4. **Clay-first silhouette review (mandatory before lighting/materials):**
   - Render unlit neutral grey clay @ front, 3/4, profile, and top-down for: (a) bald head (neutral + Duchenne smile), (b) clay hair lock interiors alone, (c) full 3-scale groom on clay head. Reject hair that looks helmeted or symmetric before turning on Chiang shading.

**E1 Entry Gate:** E0 exit gate green (single baker ABI frozen, `curves.py` target format locked).  
**E1 Exit Gate:**
- Artist-approved **clay-first silhouette review** (front / 3/4 / profile / crown / close-up eyes & mouth) with clear 3-scale lock breakup and non-felt beard edge taper.
- `0` inward lash roots, `0` curve reversals (`max bend < 60°`), dense lock core `T_ref <= 0.01`, groom-root underpaint alignment `< 0.5 mm`.
- Distinct human Duchenne smile: eye opening narrows naturally, lower lids compress, cheek lifts smoothly with `0` dental crossings.

---

## 4. Milestone E2 — Single Unified `< 10 ms` Human Hero Certification (Apple M4 Metal)

**Objective:** Combine E0 + E1 into **one unified human hero scene**, pass all progressive bring-up gates, hit **`p95 ≤ 10.0 ms` @ `1024²`** on an **exclusive `--zero-contention`** Apple M4 Metal run, and pass blind visual review on true 1:1 native crops.

**Owners:** Integration lead + Performance lead + Owner (frozen visual sign-off).  
**Estimated effort:** **3–4 engineering days** (plus waiting for an exclusive GPU window).

### 4.1 Unified Pass-by-Pass Budget (`1024²`, Apple M4 Metal)

Actor pass storage buffers capped at **`7 / 8`** (`Body`, `Rest`, `OpaqueDraw`, `Normals`, `FrameData`, `FaceAtlas`, `Deep`). Lane C uses `filtered_panel` for base key/fill/rim; Lane E supplies studio shell only; blood ships live area-strain term only.

| Stage | Baseline p50 *(contended)* | Target Budget (ms) | Primary Savings Lever |
|---|---:|---:|---|
| Lane D rig (morph, SE3, eyelids, drape, normals) | 0.70 ms | **0.75** | Coherent single-bake tables; ≤ 8 buffers |
| Face, rim & hair-key depth prepass | 0.06 ms *(+10.22 Lane A `key_depth`)* | **0.15** | Combined face+lock raster (`≤ 249k` verts vs `4.32M` old hair); no discards |
| Lane A hair (comb `0.15`, bin `0.14`, **deep shadow**, prelight `0.57`, cores `1.39`, resolve `6.16`) | 33.10 ms *(33.54 Lane A total)* | **3.20** | Kill `21.17 ms` atomic shadow (`→ < 0.8 ms`); per-knot lighting (`59.5k → 33.9k`); cluster/cull dense tile candidates in `resolve` (`21M` → `< 6M` visits) |
| Lane E actor + Lane C wrinkles | 5.81 ms *(4.75 Lane C `skin_view`)* | **4.40** | `4×` smaller compact atlas (`84 → 21 MiB`); lock-first early-Z; baked static fields; `25 → 9` rim taps |
| Cornea (frontmost depth attachment) | 0.18 ms | **0.20** | Dedicated `CorneaZ`; no clear-cornea pass; single Fresnel |
| Skin SSS, hair composite (`HOOK_HAIR_LOCKS`), tonemap | 0.81 ms | **0.90** | Exact 24-ring RGB Burley CDF; linear-HDR resolve before tonemap |
| **Total Frame @ `1024²`** | **~40.7 ms** *(37.41 unified v2)* | **9.60 ms** *(target ≤ 10.0 p95)* | *(Astra §4.4 steady-state reference target: `9.48 ms`)* |

> **Critical risk & fallback:** If `resolve_hair_locks` still exceeds `~1.6 ms` after shadow replacement, reduce explicit runtime spans (`29.7k → 20k`) and tighten subtile segment rejection *before* compromising physical fiber diameter (`0.055–0.085 mm`) or adding fake alpha cutoffs. If actor exceeds `4.4 ms` (or `2.65 ms` pure face target), profile packed-atlas reads vs procedural noise independently before touching hair budgets.

### 4.2 Progressive Bring-Up Gates (Strict Order — Do Not Skip)

| Gate | Description | Pass Criterion |
|---:|---|---|
| **G1** | **Lane D coherent bake & verifier** | `verify_rig_manifest()` passes; `neutral` drape **`0.000 mm`**; bidirectional Moller–Trumbore **`0` dental crossings** (neutral, smile, blink); edge-midpoint guard active. |
| **G2** | **Gaze & cornea optics** | At **`20°` gaze** (L/R/U/D), pupil tracks within **`< 0.5°`** of cornea apex; cornea white-furnace residual `< 1e-6`; lid shadows follow live eyelids. |
| **G3** | **Progressive visual bring-up** | **(a)** Bald head renders cleanly in all 3 lighting rigs (studio / raking / overcast) → **(b)** Add 3-scale hair locks & lashes → **(c)** Add Lane C wrinkles & live area-strain blood. Verify each step before enabling the next. |
| **G4** | **Exclusive M4 Metal cert + 1:1 blind review** | Run via `tools/gpu_lock.sh` + `--zero-contention` (`f32` deterministic tier, **60 warmup + ≥ 300 measured frames**): whole-frame **`p95 ≤ 10.0 ms`** @ `1024²` (monotonically analyzed from `frame_stamps[].ticks`). Capture **true 1:1 native crops** (face, eye+lash, mouth+teeth, hairline+part, beard edge) + 8-shot motion suite (neutral↔smile, blink+gaze, 30° turn, profile↔front, moving rim, subpixel camera slide, rapid cut) with **deterministic frame hashes**. Pass blind side-by-side owner review vs MetaHuman reference. |

> **Current blocker note:** Exclusive `--zero-contention` GPU runs are currently paused on this host. G1–G3 can execute as soon as swap/memory clears, but **G4 certification cannot be claimed until an exclusive trace is recorded.**

**E2 Exit Gate:** G1 + G2 + G3 + G4 all green; adapter, scene, hashes, contention flag (`false`), p50/p95/max, and 1:1 native crops archived under `out/character_hero_e2_cert/`.

---

## 5. Milestone E3 — Multi-Identity, Non-Human (Orc/Elf) & Partner Volumetric Lip Integration

**Objective:** Prove the E2 architecture genuinely generalizes beyond one human face without duplicating shaders or reintroducing mismatched bakes.

**Owners:** Character/Rig lead (identities & Orc) + Partner integration liaison (`~/git/skyrim_max/`).  
**Estimated effort:** **5–8 engineering days** (split cleanly: 3–4d 2nd human + Orc, 2–4d partner lip protocol once unblocked).

### 5.1 Second Distinct Human Identity (`human_2`)
- **Geometry:** Genuine GNM identity PCA (`seed 2243`, attrs `(0.15, 0.85, 0.05, 0.50, 0.20, 0.25)` from `bake_coherent_rig.py`) — **not** a material re-skin of Human 1.
- **Groom:** Separate authored hairstyle/groom bound via E1's `curves.py` pipeline (verify asset swap requires `0` shader edits).
- **Dark-skin lighting calibration:** Validate independent specular roughness / coat controls (no automatic `coat_dark_scale` crush or roughness inflation); verify mid-face shape readability in all 3 rigs without whites of eyes/teeth overpowering skin.
- **Exit:** Distinct face + distinct groom + asymmetric smile, `0` dental crossings, `p95 ≤ 10 ms` @ `1024²`.

### 5.2 Orc Hero (`orc_hero`) & Elf Check
- **Canonical single geometry:** `orc_hero` (`seed 2119 * 1.15`) emitted from the unified baker only; refit jaw Kabsch transform (`jaw_drop = 0.62`), eyes, and tusk `sdRoundCone` colliders directly to quantized `float32` rest vertices (`0.0000 mm` mismatch). **Exit: `0` upper/lower dental triangle crossings** in `orc_snarl`.
- **Single rest-surface scar field:** One field drives displacement, scar rim (WGSL-safe `x*x`, no negative `pow`), pigmentation, roughness, and hair-follicle suppression through brow & beard (replacing baseline's `12/43` vertex overlap).
- **True alternating 3-strand plait + real topknot:** Author flattened alternating braid bundles (9 alternating crossings, over-dirs `[-1, +1, -1, +1, ...]`, Bishop frame, max bend `27.79° < 60°`) and a gathered scalp-to-tie topknot transition (replacing stiff backward brush + twisted cables).
- **Non-tusk / tusk drape parity:** Confirm `do_drape = enable_drape > 0.5 && drape_idx >= 0;` runs identically on Human, Elf, and Orc using continuous Rodrigues parallel transport (`0.049°` max step vs `140.21°` old axis switch) and full `1.000` tongue jaw blend.

### 5.3 Partner Volumetric Lip Protocol (`~/git/skyrim_max/`)

Follow the exact disposition in [12_FINAL_OPUS_MERGE_GATE_REVIEW.md §3](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md#L103):
- **File the handoff note now, DO NOT start active integration until E2 (1 human MetaHuman bar) completes** (matches partner `17_HANDOFF.md`).
- **Send to `~/git/skyrim_max/`:**
  - `lane_b_piola_contact/directional_flesh_teacher.py`
  - `lane_b_piola_contact/geometry.py` helpers
  - `lane_b_piola_contact/PROTOCOL.md`
  - `lane_b_piola_contact/metrics_lane_b.json`
  *(Already consumes their `lip_flesh.npz` — zero mesh conversion needed.)*
- **Explicitly DO NOT send:** `piola_contact.wgsl` (rejected: `3.62 mm` residual depth, `422` new flips, crossings `15,677 → 21,959`), nor Lane B solved poses as training data.
- **Role:** Use `directional_flesh_teacher.py` as a **post-`e22.py` inversion repair step**, *not* a replacement (`e22.py` passes mouth opening `12/12` on non-humans but has inverted cells in `15/15` cases; Lane B gets `0` inversions + `15/15` volume, but drops opening to `5/15`).
- **First experiment on pickup:** Variant D enables muscle ring (`:368`) and contact (`:374`) simultaneously. **Split them first** to isolate which term causes the mouth-opening regression; retain `e22.py`'s opening constraint.
- **Ingestion gate back into Loft:** Require `0` inverted cells, `≥ 12/15` mouth opening, volume pass `15/15`, and `0` forbidden oral triangle crossings on Human + Elf + 3 Orcs before updating `DrapeBasis.bin`.

**E3 Exit Gate:** `human_2` + `orc_hero` both pass G1–G4 (`p95 ≤ 10 ms` @ `1024²`), zero duplicate engine shaders (`0` character names hardcoded in `stdlib/groom/`), partner repair protocol logged and isolated.

---

## 6. Milestone E4 — Promotion into `stdlib/groom/` + `experimental_lib/` on `main`

**Objective:** Land clean, forkable, zero-Rust-LOC production modules on `main` while preserving backward compatibility for existing consumers (`out/spark_pairs/`, `corpus/`, `scenes/`, `engines/gates.json`).

**Owners:** Maintainer / Integrator.  
**Estimated effort:** **2–3 engineering days** (4 focused PRs / Cambium lanes, zero `crates/` diffs).

### 6.1 Target Module Layout

```text
stdlib/
  groom/                          # Generic, character-agnostic groom engine (0 Orc/GNM names)
    curve.wgsl                    # Existing optical-depth/coverage helpers (preserved)
    bind.wgsl                     # Root-triangle barycentric binding + Rodrigues transport
    guides.wgsl                   # Guide deformation + flattened plait/lock frame builders
    locks.wgsl                    # Dense lock interiors (scale 1) + analytic microtufts (scale 2)
    visibility.wgsl               # 16×16 deterministic tile bitset + K4 optical-tail resolve
    shadow.wgsl                   # Tiled/box deep-opacity shadow + 3×3 filter
    groom.loft                    # Reusable multi-pass Loft schedule

  materials/
    hair_marschner.wgsl           # Exact single-fiber Chiang reference (preserved)
    hair_integrated.wgsl          # Preintegrated M/Q LUT runtime + white-furnace tests
    dermis.wgsl                   # Exact RGB Burley CDF annulus helpers (preserved/extended)

experimental_lib/                 # Character-specific recipes, optics prototypes & rigs (outside core)
  character_hero/
    gnm_rig.wgsl                  # Unified rig + uncentered SVD lip drape + tongue 1.0 blend
    gnm_face.wgsl                 # Compact u32 3-mip skin/eye/teeth/ear shader (7 storage bufs)
    gnm_post.wgsl                 # Exact Burley SSS + cornea Fresnel + HOOK_HAIR_LOCKS composite
    gnm_shared.wgsl               # Unified RigEmitter / RigEnvironment + perspective depth
    skin_wrinkle_hemo.wgsl        # Lane C two-lobe GGX wrinkle panel + live area-strain blood
    hero_human.loft               # Certified E2 Human Hero scene
    hero_suite.loft               # Multi-identity (Human 1/2 + Orc) E3 scene

tools/loft-verify/
  groom/
    import_curves.py              # Adapted from tools/loft-verify/mhr/curves.py (variable-length)
    bake_coherent_hero.py         # Single SHA-256-locked baker + --groom-roots atlas hook
    verify_geometry.py            # Moller–Trumbore dental/lash/reversal gates
    verify_scattering.py          # Chiang LUT + cornea/GGX white-furnace gates
    verify_coverage.py            # Joint two-ray + native-crop SSAA gates
    analyze_timestamps.py         # Monotonic frame_stamps[].ticks external window analyzer
```

*(Note: `experimental_lib/` does not yet exist on `main`; PR 1 creates it cleanly to keep GNM-specific recipes separate from generic `stdlib/`.)*

### 6.2 PR / Cambium Lane Sequence & Verification Gates

Work in Cambium worktrees (`git cambium add -b ...`), preserving ignored evidence under the primary checkout’s `out/` before `cambium remove --safe`.

| PR | Scope | Required Checks | Gate |
|---:|---|---|---|
| **PR 1** | `stdlib/groom/` + `stdlib/materials/hair_integrated.wgsl` (generic engine, `0` character names) | `loft wgsl-check --forbid-holes` on every WGSL; `tools/check.sh static`; `0` diff in `crates/` | Generic unit scene passes `det: true`, `≤ 8` buffers, Chiang `< 1%` error, furnace `≤ 1.0` |
| **PR 2** | `tools/loft-verify/groom/` (importer, single baker, verifiers, monotonic timestamp analyzer) | `py_compile`, synthetic tamper-rejection, `verify_geometry.py` & `verify_coverage.py` self-tests | Reproducible SHA-256 bakes from fresh invocation; legacy `mhr/curves.py` untouched/backward-compatible |
| **PR 3** | `experimental_lib/character_hero/` (E2 Human Hero + E3 Human 2 & Orc) | `loft check --offline --json`; `tools/gpu_lock.sh` exclusive profile (`--zero-contention`) | Matches E2/E3 certified RGBA hashes & `p95 ≤ 10.0 ms` @ `1024²` |
| **PR 4** | Docs & `stdlib/INDEX.md` update + `tools/check.sh quick` & `full` integration run | `tools/check.sh full` once on combined revision; verify `out/meta/gate.json` hashes vs prior `main` | Owner signs off frozen hero reference crops; **`0 LOC` delta in `crates/`** confirmed via `git diff --stat crates/` |

---

## 7. Summary Timeline & Immediate Next Action

| Milestone | Scope | Effort | Hard Exit Bar |
|---|---|---:|---|
| **E0** | 7 P0 + 11 P1 fixes, `< 1 ms` shadow replacement, single coherent baker | 3–4 days | Clean SHA-256 bake, `0` crossings, `≤ 8` bufs, `0.000 mm` neutral drape |
| **E1** | Real authored groom import (`curves.py`), `0.5–15 mm` sculpt, Duchenne smile | 4–6 days | Clay-first silhouette approval, `0` inward lashes, `0` reversals |
| **E2** | Unified Human Hero bring-up + exclusive M4 Metal certification | 3–4 days | **`p95 ≤ 10.0 ms` @ `1024²`** (`--zero-contention`), 1:1 blind review |
| **E3** | Human 2 (PCA + dark skin), Orc hero (plait/scar/jaw), partner lip handoff | 5–8 days | Both pass `≤ 10 ms` & `0` crossings; `skyrim_max` repair split & filed |
| **E4** | Promote `stdlib/groom/` + `experimental_lib/` on `main` (4 PRs) | 2–3 days | `tools/check.sh full` green, `0 LOC` in `crates/` |
| **Total** | **Prototype (`4.5/10`, `37 ms`) → Certified Multi-Hero Engine** | **~17–25 days** | *(Human Hero certified at ~10–14 days end of E2)* |

**What NOT to do next (explicitly rejected):**
- Do **not** increase raw explicit strands to `100k+`.
- Do **not** switch primary visibility to a global `K=8` buffer.
- Do **not** add `64³` dual scattering before E2 visibility and shadow correctness pass (budget it later as P2 at `0.6–1.0 ms`, funded by measured savings).
- Do **not** retune skin shader parameters against mismatched rig poses or start `skyrim_max` lip integration before E2 clears.

**Immediate first command (once host swap drops below `12 GiB`):** Run the unified E0 baker + verifier via `agent-build --light --cpu-cores 1` and apply the P0-1 → P0-7 + P1-1 → P1-11 edits in one coherent pass before launching the first integrated GPU frame.
