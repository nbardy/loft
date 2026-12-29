# Helium-22 — Code Review: `scenes/fern_bank/` Geometry, Cliffs & Botany Baker + `7 > 6` Storage Buffer Fix

**Date:** 2026-12-29  
**Role:** Helium-22 — Code Reviewer (`scenes/fern_bank/` Geometry, Cliffs & Botany Baker Review)  
**Scope:** Read-only code review (`0` code edits, `0` GPU commands). Audited `scenes/fern_bank/{cliffs,banks,valley,grow,fringe,riparian,packed}.wgsl`, plus binding/schedule inspection of `main.loft`, `site.wgsl`, `field.wgsl`, `view.wgsl`, `openings.wgsl`, `shaft.wgsl`, `settings.wgsl`, `surface.wgsl`, `water.wgsl`, `crates/loft-passes/src/telemetry.rs`, and `out/expedition_4h_nature/audit_expedition.py`. Verified offline with `target/lab/loft check --offline --json --precision f32 scenes/fern_bank/main.loft` (`exit_code: 0`, `ok: true`, `34` modules, `38` passes, all `det: true`, `0 B` shmem, `296.62 MiB` tables, `127.92 MiB` max binding).

---

## 1. How `fern_bank` Achieves `4.19M` Triangles in Pure Loft (`0 LOC` in `crates/`)

### 1.1 Dual-Table Vertex Stream Under the `128 MiB` Binding Cap

Instead of one monolithic vertex buffer (`12,581,376 × 24 B = 287.96 MiB`, which exceeds WebGPU's `128 MiB` per-binding cap by `2.25×`), `fern_bank` splits geometry into **two immutable-after-build storage buffers** merged behind a single `vertex_at(i)` function ([field.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/field.wgsl#L4-L9)):

| Table | Row Schema | Bytes / Vert | Capacity (Verts) | Tris | Total Bytes | MiB | Purpose |
|---|---|---:|---:|---:|---:|---:|---|
| **`Mesh`** | `Vertex { x, y, z: f32, tag, normal, chart: u32 }` | **24 B** | `5,588,736` | `1,862,912` | `134,129,664` | **127.92** | Full-precision terrain, boulders, cliffs, bridge, hero flora, canopy, fibres |
| **`Banks`** | `Packed { x, y, z, w: u32 }` (`vec4u`) | **16 B** | `6,992,640` | `2,330,880` | `111,882,240` | **106.70** | Compact shelves, wall flora, crown leaves, orchids, star moss, bamboo, reeds, litter, dace, gravel |
| **Combined** | `vertex_at(i)` (`0..12,581,376`) | — | **`12,581,376`** | **`4,193,792` (`4.19M`)** | `246,011,904` | **234.62** | Single non-indexed `draw(..., vertices: 12581376)` stream (**saves `53.35 MiB`** vs unpacked) |

*Headroom note:* `Mesh` sits **`88,960 B` (`0.08 MiB`)** below WebGPU's `128 MiB` binding limit. `scatter_surface` dispatches `65,528 × 64 = 4,193,792` threads — literally 1 thread per triangle.

### 1.2 Bit-Exact 16-Byte Vertex Packing ([packed.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/packed.wgsl#L1-L29))

`pack_bank(v)` / `unpack_bank(bits)` packs a full position, octahedral normal, UV chart, and 22-bit material/species tag into **one `vec4u` (16 B)**:

| Word | Low 20 Bits (`0..19`) | Upper 12 Bits (`20..31`) | Precision / Range |
|---|---|---|---|
| `bits.x` | `x` (`u20`) | `oct_n.x` (`u12`) | `[-16.384, +16.384]` m @ **`31.25 µm`** (`1/32000` m) |
| `bits.y` | `y` (`u20`) | `oct_n.y` (`u12`) | `[-16.384, +16.384]` m @ **`31.25 µm`** |
| `bits.z` | `z` (`u20`) | `uv.x` (`u11`, bits `20..30`) + **`tag` bit 20** (bit `31`) | `uv.x` @ `1/2047` |
| `bits.w` | `tag` low 20 bits | `uv.y` (`u11`, bits `20..30`) + **`tag` bit 21** (bit `31`) | **22-bit tag** (`0..4,194,303`) + `uv.y` @ `1/2047` |

**Subtle bug previously caught and documented in [packed.wgsl#L17-L19](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/packed.wgsl#L17-L19):** Each UV word has exactly **1** spare bit (bit 31); earlier code repeated tag bit 20 into both words, silently forcing bit 10 of `uv.y` high. Splitting `high & 1u` into `z` and `high & 2u` into `w` recovers the full 22-bit tag cleanly (`tag >= BLADE` encodes species `kind`, `age: u8`, `tone: u8`, keeping flowers/aquatic leaves from degenerating into rocks).

### 1.3 Four-Stage Deterministic Geometry Baker (`rocks → ledges → root_sites → mesh + flora`)

Every stage in [main.loft](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L107-L122) is pure `@compute` with **`0 B` workgroup shared memory**, **`det: true`**, and **zero atomics**:

1. **`rocks` (`grow::rocks`, `22,980 × 64 = 1,470,720` threads):**
   - Writes `0..ROCK_END` (`1,028,352` verts) and — in wilderness mode — **reuses** the interior slice `RIDGE_START..RIDGE_START+RIDGE_LENGTH` (`4,704,000..5,146,368`, `442,368` verts) for cliffs `181..183` and `BRIDGE` (`184`).
   - Exact piecewise-linear terrain seating ([valley.wgsl#L57-L78](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/valley.wgsl#L57-L78)): `on_bar(xz)` evaluates the **exact same triangle plane** emitted by `floor_node(grid)` (non-uniform 3-piece grid concentrating `64×88` quads across `TOE..END_BAR`), preventing cobble float/sink errors smaller than grain radius.
   - Exact shear Jacobian normal transform ([cliffs.wgsl#L92-L121](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/cliffs.wgsl#L92-L121)): `cut_shoulder` shears parallel to local `X` with `h(y,z)` (`det(J) = det(I + e_x ∇hᵀ) = 1`), transforming normals analytically via `n - n.x * amount * (slope - steep)` with zero seam cracks.
   - `split_bed()` ([cliffs.wgsl#L4-L17](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/cliffs.wgsl#L4-L17)) uses circular distance over 3 repeating bedding planes so period changes never erase seams; the same `moisture(p, id)` & `rock_joint()` fields drive mesh displacement, habitat staining, and botany colonization.
2. **`ledges` (`grow::ledges`, `5,832 × 128 = 746,496` threads):**
   - Reads baked `Mesh as Terrain`, anchors **144 colonised shelf stones** (`5,184` verts each, `res=12`) directly onto actual cliff/bank/boulder/bridge triangles via `seep()`, `shoulder()`, and `rock_site()`/`bank_site()`/`cliff_site()`.
   - Writes `Banks[0..746,496]` (packed 16 B). This creates a **two-generation rock hierarchy**: primary cliffs/boulders → secondary wet ledges → tertiary flora attached to either generation.
3. **`root_sites` (`grow::plant_sites`, `2,402 × 64 = 153,728` threads):**
   - Reads **both** `Mesh as Terrain` and `Banks as Ledges`, computes exact **barycentric root anchors** (`on_triangle(a, b, c, d)` in [grow.wgsl#L106-L112](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L106-L112)) with interpolated vertex position, unit normal, and habitat cover `H` (`unpack2x16unorm(chart).x`).
   - Writes `Sites` (`153,728 × 32 B = 4.69 MiB`), also storing the 192 sorted bed-load clast records at `DEPOSITS = 149,056..149,248` (`s.centre`, `s.yaw`, `s.size`, `on_bar`).
   - Uses `√H` acceptance probability paired with `√(√H)` shoot height scaling ([grow.wgsl#L133-L135](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L133-L135), [banks.wgsl#L180-L185](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/banks.wgsl#L180-L185)) so colony margins taper seamlessly without popping.
4. **`mesh` (`grow::surface_mesh`, `35,628 × 128 = 4,560,384` threads) & `flora` (`grow::bank_flora`, `48,798 × 128 = 6,246,144` threads):**
   - Disjoint index ranges inside `Mesh` and `Banks` allow fully parallel emission with **zero race conditions**.
   - **Wilderness slot trade ([grow.wgsl#L418-L423](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L418-L423), [grow.wgsl#L533-L535](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L533-L535)):** `surface_mesh` skips `RIDGE_START..+RIDGE_LENGTH` (`442,368` verts = `24,576 × 18` fibre slots) so cliffs `181..183` and `BRIDGE` reuse that exact space inside `Mesh` without growing the buffer past `127.92 MiB`.
   - **Geometry-fixed plant LOD ([fringe.wgsl#L1-L72](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/fringe.wgsl#L1-L72)):** Distant `slope_fern` instances use `SHORT_CROWN = 24,192` verts (down from `62,208` hero ferns, dropping longitudinal pinna intervals from 8 → 4 while preserving winding and midrib fold). **LOD is keyed to plant identity, never camera distance**, guaranteeing zero view-dependent mesh popping.
   - **Compact packing tricks:** `trailer()` ([grow.wgsl#L494-L517](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L494-L517)) multiplexes **4 fine trailing vines** into 1 `2,304`-vertex vine slot; `wall_tip()` uses 2-triangle diamond shoots (12 verts/site); `fibres()` uses 3 paired phyllids (18 verts/site); `short_fern()` reuses `fern_vertex()` via stride remapping.
   - **Shared-math guarantees:** `living_rock()` ([grow.wgsl#L46-L61](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L46-L61)) displaces rock vertices along `v.n` by the living moss mat height **using only bandlimited frequencies resolved by `res`**, carrying moss into silhouettes without sub-grid aliasing.

### 1.4 Exact Vertex & Triangle Range Map (`12,581,376` Verts = `4,193,792` Tris)

**`Mesh` (`0..5,588,736`, 24 B/vert = `127.92 MiB`):**

| Local Range | Verts | Tris | Contents (Wilderness Mode `studio == 5`) |
|---|---:|---:|---|
| `0..230,400` | `230,400` | `76,800` | Hero boulder `id=1` (`res=80`, 6 faces) |
| `230,400..396,288` | `165,888` | `55,296` | 8 bank boulders `id=2..9` (`res=24`) |
| `396,288..562,176` | `165,888` | `55,296` | 32 medium stones `id=10..41` (`res=12`) |
| `562,176..677,376` | `115,200` | `38,400` | 128 pebbles `id=42..169` (`res=5`) |
| `677,376..800,256` | `122,880` | `40,960` | Valley floor / sandbar (`128 × 160 × 6`) |
| `800,256..1,028,352` | `228,096` | `76,032` | Shoulders `id=173` (`res=24`), `174` (`res=48`), `175..180` (`res=24`) — ends at `ROCK_END` |
| `1,028,352..1,297,920` | `269,568` | `89,856` | River ferns (`8 × 62,208` layout; lower slots clamped after `ROCK_END`) |
| `1,297,920..2,846,208` | `1,548,288` | `516,096` | `1,536` near moss (`252 v`) + `36` slope ferns (`24,192 v`) + `6` palms (`48,384 v`) |
| `2,846,208..3,343,872` | `497,664` | `165,888` | `864` twig leaf clusters (`576 v`) |
| `3,343,872..3,468,288` | `124,416` | `41,472` | `864` twigs (`144 v`) |
| `3,468,288..3,517,440` | `49,152` | `16,384` | `16` trunks + `112` limbs (`128 × 384 v`) |
| `3,517,440..4,180,992` | `663,552` | `221,184` | `192` canopy epiphytes (`3,456 v`) |
| `4,180,992..4,475,904` | `294,912` | `98,304` | `128` vines / multiplexed trailers (`2,304 v`) |
| `4,475,904..4,704,000` | `228,096` | `76,032` | Fibres `0..12,671` (culled via `empty_root()`) |
| `4,704,000..5,146,368` | `442,368` | `147,456` | **Cliffs `181..182` (`144×192×6`), `183` (`128×96×6`), `BRIDGE 184` (`96×64×6`)** (`rocks` overwrites; `surface_mesh` skips) |
| `5,146,368..5,588,736` | `442,368` | `147,456` | Active fibres `37,248..61,823` (`24,576 × 18 v`) |

**`Banks` (`0..6,992,640`, global `5,588,736..12,581,376`, 16 B/vert = `106.70 MiB`):**

| Local Range | Verts | Tris | Contents |
|---|---:|---:|---|
| `0..746,496` | `746,496` | `248,832` | `144` colonised shelf ledges (`5,184 v`, `res=12`) |
| `746,496..1,631,232` | `884,736` | `294,912` | `96` maidenhair wall fans (`9,216 v`) |
| `1,631,232..2,239,488` | `608,256` | `202,752` | `176` epiphyte wall straps (`3,456 v`) |
| `2,239,488..3,345,408` | `1,105,920` | `368,640` | `92,160` wall moss tips (`12 v`) |
| `3,345,408..4,340,736` | `995,328` | `331,776` | `768` twigs × `24` crown leaves (`54 v`) |
| `4,340,736..4,506,624` | `165,888` | `55,296` | `72` hanging vines (`2,304 v`) |
| `4,506,624..4,672,512` | `165,888` | `55,296` | `24` stream orchids (`6,912 v`) |
| `4,672,512..5,409,792` | `737,280` | `245,760` | `3,840` star moss (`192 v`) |
| `5,409,792..5,686,272` | `276,480` | `92,160` | `20` bamboo culms (`13,824 v`) |
| `5,686,272..6,239,232` | `552,960` | `184,320` | `120` ribbon-grass reeds (`4,608 v`) |
| `6,239,232..6,386,688` | `147,456` | `49,152` | `384` litter leaves (`384 v`) |
| `6,386,688..6,870,528` | `483,840` | `161,280` | Rim fans (`30×9,216`) + straps (`32×3,456`) + feathers (`4×24,192`) |
| `6,870,528..6,963,840` | `93,312` | `31,104` | `27` river dace (`3,456 v`) |
| `6,963,840..6,992,640` | `28,800` | `9,600` | `32` sorted gravel clasts `id=220..251` (`res=5`, `900 v`) |

*(Note: `fern_bank` also achieves clean separation between `rocks`/`ledges`/`root_sites`/`mesh`/`flora` and scene shading, though `sun`..`glade_light` currently lack a `Controls[6].y` early-exit cull and the `grow.wgsl` buffer layout still uses hardcoded index ranges. Both are straightforward to clean up in Wave 2.)*

---

## 2. Why `audit_expedition.py` Flagged `7 > 6` Storage Buffers (Exact Pass & 2-Line Fix)

### 2.1 Root Cause

There is a **policy gap** between Loft's engine limit and the expedition audit script:
- [crates/loft-passes/src/telemetry.rs#L8-L9](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/telemetry.rs#L8-L9): `WEBGPU_STORAGE_WARN = 8`, `WEBGPU_STORAGE_ERR = 10` → `loft check` reports `ok: true`, `diagnostics: []`.
- [audit_expedition.py#L335](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/audit_expedition.py#L335) / [L536](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/audit_expedition.py#L536): enforces a stricter **`--max-storage 6`** cap to preserve 2 spare binding slots under portable WebGPU's 8-buffer ceiling.

Running `target/lab/loft check --offline --json --precision f32 scenes/fern_bank/main.loft` identifies the **single offending pass out of 38**:

| Pass (`main.loft`) | Storage Buffers Bound | Count | Status vs `--max-storage 6` |
|---|---|---:|---|
| `return_light` (L143) | `Controls, Mesh, Banks, Footprints, Bounce, LightCells` | `6` | PASS |
| `bed` (L171) | `Controls, Mesh, Banks, Probes, Sites as Deposits, Daylight` | `6` | PASS |
| `mirror` (L174) | `Controls, Mesh, Banks, Probes, Sites as Deposits, Daylight` | `6` | PASS |
| **`photograph` (L183)** | **`Controls, Mesh, Banks, Probes, Sites as Deposits, Daylight, Sample`** | **`7`** | **FAIL (`7 > 6`)** |

All 34 other passes bind `0..5` storage buffers.

### 2.2 The 7 Bindings in `pass photograph` (`main.loft#L183`)

| # | Table | WGSL Binding | Size | Actually Read In |
|---:|---|---|---:|---|
| 1 | `Controls` | `@group(1) @binding(0)` | `9 × vec4f` (`144 B`) | `site.wgsl`, `surface.wgsl`, `view.wgsl`, `openings.wgsl` |
| 2 | `Mesh` | `@group(1) @binding(1)` | `5,588,736 × 24 B` (`127.92 MiB`) | `field.wgsl` (`vertex_at`) |
| 3 | `Probes` | `@group(1) @binding(2)` | `38,400 × 144 B` (`5.27 MiB`) | `field.wgsl` (`incident_probe`) |
| 4 | `Sites as Deposits` | `@group(1) @binding(4)` | `153,728 × 32 B` (`4.69 MiB`) | `surface.wgsl` L167, L222 (only 192 rows!) |
| 5 | **`Sample`** | **`@group(1) @binding(5)`** | **`1 × vec4f` (`16 B`)** | **`view.wgsl` L22, L36, L47 (`Sample[0].xyz`)** |
| 6 | `Banks` | `@group(1) @binding(6)` | `6,992,640 × 16 B` (`106.70 MiB`) | `field.wgsl` (`vertex_at`) |
| 7 | **`Daylight`** | **`@group(1) @binding(7)`** | **`6 × vec4f` (`96 B`)** | **`openings.wgsl` L155 (`Daylight[i].rgb`)** |

### 2.3 Minimal 2-Line Fix (`7 → 6`, Zero Visual Change, Zero Perf Cost)

**Fold the 16-byte `Sample` table into `Controls[9]`** (or fold the 96-byte `Daylight` table into `Controls[9..14]`, or **both** into `Controls[9..15]`):

- **Minimal fix (`7 → 6` on `photograph` — 2 lines in `main.loft` + mechanical rename of `Sample[0]` → `Controls[9]`):**
  ```loft
  # main.loft L96: enlarge Controls from 9 -> 10 vec4f (+16 B) and delete table(Sample, ...)
  table(Controls,row: Quartet,capacity: 10)
  # main.loft L183: drop `Sample` from photograph (7 -> 6 storage buffers!)
  pass photograph reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Plate,Surface,NearZ]
  ```
  Mechanical shader updates (all already read `Controls`, except `integrate` which stays at `1` storage buffer):
  - `main.loft` L103, L179, L186, L189: drop `Sample` from `settings`/`interface_pass`/`integrate`; pass `Controls as Counter` in `open_sample`.
  - `settings.wgsl` L2, L27: drop `@binding(1) Sample`, replace `Sample[0]=vec4f(0.);` with `Controls[9]=vec4f(0.);`.
  - `view.wgsl` L1, L22, L36, L47: drop `@binding(5) Sample`, read `Controls[9]` instead of `Sample[0]`.
  - `water.wgsl` L39, L55, L302: change `Counter[0]` → `Counter[9]` in `open_sample()`, and `Sample[0].z` → `Controls[9].z` in `sum_light()`.
  - *Safety check:* `settings`, `open_sample`, `photograph`, `interface_pass`, and `integrate` are strictly sequential passes — zero intra-pass read/write aliasing, and `--repeat open_sample..remember=N` keeps working identically.

- **Even cleaner Wave 2 bonus (`photograph` `7 → 5`, `bed` `6 → 5`, `mirror` `6 → 5`):**
  Fold **`Daylight` (`6 × vec4f`, 96 B)** into **`Controls[9..14]`** and **`Sample` (`1 × vec4f`, 16 B)** into **`Controls[15]`** (`capacity: 16` = `256 B` total). That leaves **1 full spare binding slot under `--max-storage 6`** (and **3 spare slots** under WebGPU's 8-buffer limit) across **every** raster pass — room for an extra `Continuum` or `MeshTriRow` buffer with zero compromise. *(Alternative if you don't want `windows` writing `Controls`: keep `Daylight` separate and only move `Sample`, or move `Daylight` into a dedicated `LightMeta` that also holds the 192 `Deposits` clasts = `390 × vec4f = 6.2 KiB`.)*

---

## 3. Adapting `fern_bank`'s Rock & Botany Packing to `MESH_TIER = 0 | 1 | 2`

The [`17_granular_tier_matrix.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/17_granular_tier_matrix.md) spec defines `MESH_TIER = 0` (`120k` static + `123k` flora), `MESH_TIER = 1` (`500k` static + `767k` flora), and `MESH_TIER = 2` (`2.0M` static + `2.7M` flora). Here is how to port the **best** of `fern_bank`'s geometry/botany packing without inheriting its `296.62 MiB` flattened world-space bloat or `127.92 MiB` single-binding cliff:

### 3.1 Keep / Parameterize / Replace Decisions

| `fern_bank` Pattern | Verdict for `MESH_TIER` | Concrete Adaptation |
|---|---|---|
| **`pack_bank` / `unpack_bank` (16 B `vec4u`)** | **ADOPT (promote to `stdlib/render/packed_vertex.wgsl`)** | Parameterize `origin: vec3f` & `inv_scale: f32` (instead of hardcoded `16.384` / `32000.`) so any scene AABB fits inside `u20` (`±16.4 m` @ `31.25 µm`, or `±65.5 m` @ `125 µm`). **Cuts `MESH_TIER=2` `MeshVertexRow` VB in half: `33.57 MiB` (32 B) → `16.79 MiB` (16 B)!!** For `2.0M` tris (`1.1M` verts), even `4×` higher density fits comfortably below `128 MiB`. |
| **Static rock + ledge + root-site pipeline** | **ADOPT (switch to `on load` trigger)** | In `fern_bank`, `rocks`/`ledges`/`root_sites`/`mesh`/`flora` run conditionally via `Controls[6].x`. Wire them to Loft's `on load` (and dirty-retrigger on seed/waterline change) AND add `if Controls[6].y == 0. { return CULLED; }` on `sun`/`second_layer`/`refracted_sun`/`openings` so camera pans skip `9 × N_verts` wasted work! |
| **Barycentric `on_triangle` + `on_bar` seating** | **ADOPT verbatim** | Preserve `on_bar()` (exact piecewise-linear triangle-plane height) and `on_triangle()` (barycentric `p, n, H` on baked static vertices). Works identically on **Surface Nets** baked `MeshVertices`/`MeshIndices` (`mesh_bake.loft`)! Replace `fern_bank`'s hardcoded offsets (`230400u`, `RIDGE_START`) with a tiny `MeshSlice` table (`start, count, grid_w, grid_h`). |
| **`living_rock` bandlimited moss displacement + `cut_shoulder` shear Jacobian** | **ADOPT** | Apply `living_rock()`'s `res`-bandlimited normal/position offset on Surface Nets baked rock chunks (using `cell_size` as the bandlimit filter width instead of `area_scale * 1.64 / f32(res)`). |
| **Flattened `4.19M`-tri world-space botany (`Banks`)** | **HYBRID (Prototype-Instance for mid/far, flatten for hero)** | Keep `fern_bank`'s **9 species generators** (`understory`, `epiphytes`, `fan_palm`, `maidenhair`, `river_bamboo`, `stream_orchid`, `ribbon_grass`, `washed_leaf`, `river_dace`) verbatim, but bake each species/LOD variant **once** into a compact **16 B packed prototype buffer** and emit `PlantInst` transforms via `root_sites` — reserving flattened world-space vertices only for hero foreground ferns/vines/wind-bent shoots. |
| **22-bit triangle ID in `cover` (`transport.wgsl`)** | **Guard at `MESH_TIER=2`** | `4.19M` tris leaves only **`512` IDs** below `2^22 = 4,194,304`. At `MESH_TIER=2` (`2.0M` baked + `2.7M` flora = **`4.7M` tris > `2^22`!**), **`cover`'s `atomicMax` tie-break overflows 22 bits**. Fix by either voxelizing **static mesh + simplified proxy crowns** (far below `4.19M` tris) or splitting `Footprints` into 2-word `u32` `(coverage_bits, tri_id)` atomics (not needed if GI voxelizes `≤ 4M` proxy tris). |
| **Fixed `SHORT_CROWN` / `trailer()` plant-ID LOD** | **ADOPT directly as `MESH_TIER` knob** | Tie each tier to **plant-ID-fixed tessellation** (never camera-distance popping!). |

### 3.2 Concrete `MESH_TIER` Mapping Table for `fern_bank`-Derived Scenes

| Knob | **`MESH_TIER = 0`** (M4-120) | **`MESH_TIER = 1`** (M4-60) | **`MESH_TIER = 2`** (4080S Ultra) |
|---|---|---|---|
| **Static Rocks (`id=1..184`)** | Hero `res=40`, banks `12`, stones `6`, pebbles `3`, cliffs `72×96` (`~120k` tris) | Hero `res=64`, banks `20`, stones `10`, pebbles `5`, cliffs `108×144` (`~500k` tris) | Full `fern_bank` / Surface Nets `192³` (`res=80`, `48`, `24`, cliffs `144×192`, shelves `12`) (`~2.0M` tris) |
| **Packed Static VB (`16 B` `pack_bank`)** | `~1.0–1.8 MiB` (indexed) / `5.5 MiB` (raw) | `~4.2–7.6 MiB` (indexed) / `22.9 MiB` (raw) | `~16.8–30.5 MiB` (indexed) / `91.6 MiB` (raw) |
| **Wall Moss / Fibres (`12–18 v/site`)** | Off or hero boulder only (`≤ 4k` sites) | `25%` density on hero + ledges (`~24k` sites) | Full `92,160` wall tips + `24,576` active fibres |
| **Ferns & Epiphytes** | All `short_fern` (`24,192 v` / `SHORT_CROWN`), instanced prototypes | Hero `8` full (`62,208 v`), rest `short_fern` instanced | Full `fern_vertex` hero + instanced `short_fern` mid/far + multiplexed `trailer()` vines |
| **Canopy / Bamboo / Reeds / Orchids / Dace** | `50%` twigs, 1-whorl crown leaves, `10` bamboo, `60` reeds, dace optional | `75%` twigs, 2-whorl crown leaves, `15` bamboo, `90` reeds, `18` dace | Full `fern_bank` counts (`768` twigs × 3 whorls, `20` bamboo, `120` reeds, `24` orchids, `27` dace) |
| **Planar Mirror Subset** | Off (`OPTICS=0`) | Skip fibres & wall tips (`12–18 v` sites) — cuts mirror verts ~35% | Skip fibres, wall tips & sub-cm moss; keep cliffs, bridge, trunks, ferns, canopy, dace |
| **Shadow Pass Hygiene** | Early-cull when `Controls[6].y == 0.`; skip fibres & wall tips | Early-cull when `Controls[6].y == 0.`; skip fibres | Full silhouette + translucent `LeafTint`/`SecondZ` on dirty light frames only |
| **Storage Buffers per Pass** | **`≤ 5`** (`Daylight + Sample` in `Controls[9..15]`) | **`≤ 5`** | **`≤ 6`** (1 spare slot for `MeshTriRow` or `Continuum`!) |

### 3.3 Key Takeaway on Vertex Buffer Savings

Combining **Surface Nets / indexed mesh baking** (`mesh_bake.loft`, `0.55×` verts/tri) with **`fern_bank`'s `pack_bank` 16-byte encoding** (`packed.wgsl`) gives:
- `MESH_TIER = 2` (`2.0M` baked tris, `1.1M` verts):
  - Unpacked `MeshVertexRow` (32 B) + `u32` IB (12 B/tri) = **`56.46 MiB`**
  - **Packed `pack_bank` (16 B) + `u32` IB (12 B/tri) = `39.67 MiB`** (**`−16.79 MiB` / `−29.7%` VRAM & vertex-fetch bandwidth**)
- And for `fern_bank` itself, adopting `Controls[9..15]` folding + `on load` / dirty-gated shadow draws fixes the **`7 > 6` audit failure** immediately with zero Rust edits.
