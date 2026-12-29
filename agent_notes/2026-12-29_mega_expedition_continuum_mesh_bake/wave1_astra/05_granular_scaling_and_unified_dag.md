# Granular scaling and the unified nature pass graph

**Astra-W1-5 · 29 December 2026 · design for Wave 2 sign-off · base `72e1bb98`**

**Decision.** Ship one authoring contract for Ravine and North Shore v7. Keep **Fern Bank as the third, frozen benchmark** on each adapter. Share its support, light and projection math. Keep its film schedule, underwater world and six authored openings in the reference. Preserve the three original entry points at the merge commit for paired comparisons. Give any patched Fern build a separate identity. There is **no 75 MiB scene limit**. Fit individual resources to the device, then select the fastest configuration that passes the picture and motion checks.

This is a source audit and a cost model. All counts below for new variants are predictions. No new device timings, shader checks, renderings or cloud jobs were performed in Wave 1 by this lane. Paths are relative to the Loft root unless linked. The [expedition ledger](../00_EXPEDITION_LEDGER.md) owns the calendar. This proposal assigns files now for the ABI freeze and subsequent implementation. It does not sign the freeze. [Neon-12's Wave 2 contract](../wave2_abi/00_WAVE2_MASTER_ABI.md) now names the six module owners. This plan follows that split. §8 specifies the handoff for the integrated scene variants and the extra controls beyond the uniform-size fixtures.

**Start here.** The [device profiles](#1-what-the-author-selects) feed [the ordered schedule](#5-one-ordered-dag-and-a-hard-binding-contract). The [cost table](#6-predicted-cost-and-the-bottleneck-test) prices a 222 animated frame at 20 million submitted terrain and plant triangles across four views. [Fern Bank](#7-fern-bank-is-the-third-benchmark) needs its own baseline row. Before merging, [resolve the two shared-file overlaps](#8-wave-2-ownership-and-release-sequence) and keep the Fern fix with Neon-13.

## 1. What the author selects

The common case is three integers. A single subsystem may depart from its parent without changing any sibling. For example, `MESH_TIER=1 MAT_TIER=2 OPTICS_TIER=0` requests 500k terrain, 900k growth and high-detail stone under cheap optics. On v7, adding `BOTANY_TIER=0 PAGE_BARK=1` retains the same terrain and rock, drops growth to 300k and bakes bark at 512². No other pass should silently upgrade.

| Axis and resolved control | 0 | 1 | 2 |
|---|---:|---:|---:|
| `MESH_TIER` → `TERRAIN_TIER` | 150,000 | 500,000 | 2,000,000 |
| → `BOTANY_TIER` | 300,000 | 900,000 | 3,000,000 |
| `MAT_TIER` → `PAGE_TIER`, each Continuum donor | 256² | 512² | 1,024² |
| → `M5`, explicit values `0` or `64` | off | off | 64³ for carbonate |
| → `MICRO_TIER`, maximum cycles/m | 250 | 1,000 | 5,000 |
| `OPTICS_TIER` → `GI_TIER`, XYZ cells | 48×40×96 | 72×60×144 | 96×80×192 |
| → `SHADOW_TIER`, sun side | 1,536 | 2,048 | 3,072 |
| → `MIRROR_TIER`, scale on **both** axes | off | ½ | ¾ |
| → `AA_TIER` | five-tap spatial | 2×2 edge | four-tap temporal |

**Resolution rule.** Start with all parents at 0 unless a named device profile supplies them. Apply explicitly supplied parents, then explicit children, then `PAGE_ROCK`, `PAGE_BARK` and `PAGE_MOSS` in that order of precedence. Page overrides take tier numbers. Validate all integers before allocation. Reject unknown, duplicate, fractional and out-of-domain values. Record which values were inherited and which were explicit. All **27** parent triples are legal per scene, including `(2,0,0)` and `(0,2,2)`. Treat unsupported hardware as a failed admission with the limiting resource named. A lower plan gets a new identity.

| Starting plan, pending measurement | Mesh, material, optics | First comparisons | Decision budget |
|---|---|---|---|
| M4 laptop, Metal, 1280×720 | 0,0,0 | Raise just rock, just growth, then just the mirror. Recheck the two incumbents | Retain campaign p95 limits of 15 ms Ravine and 12 ms v7 |
| Vast.ai RTX 4080 Super, Vulkan, 1920×1080 | 1,2,1 | Try 2,2,1, then 2,2,2. Isolate shadow peel and history separately | Proposed 16.67 ms p95 interactive |
| RTX 4090, Vulkan, 2560×1440 | 2,2,2 | Compare 2,2,1 and half mirror, then 3840×2160 stress | Proposed 16.67 ms p95 interactive at 1440p |

Run a common 720p row before the native rows. The 4090 is a separate target if available. Derive no timings from advertised bandwidth or the 4080 Super. These starting points and M5 placement are design choices. The requested densities, three-quarter mirror and four temporal taps supersede conflicting estimates in [Helium-17](../wave1_helium/17_granular_tier_matrix.md). The owner's budget change supersedes the old byte ceiling in the ledger.

### Where a selection takes effect

1. **Before parsing.** One offline authoring tool (`tools/loft-verify/nature_plan.py`, proposed) validates the profile and emits a small, inspectable `.loft` entry with literal allocations, schedule calls and module imports. Generate only requested roots in the run directory. Reuse named schedule fragments and authored WGSL. No text substitutions in shaders, compiled bundle edits, custom runner, 27 hand-maintained graphs or Rust changes. An emitted entry must work directly with stock Loft. Key it by the resolved vector, scene, recipe/seed, topology revision and transitive source digests. Record viewport, adapter, precision and variant in the measurement key.
2. **At compilation.** Pass the resolved integers as `use wgsl … override` scalars to modules declaring those names. Structural child values drive actual indexing, branch limits and dispatch sizes. A parent value is shorthand only. The same typed plan owns the scalar, table capacity, literal target, draw count and selected entry point. Where a Wave 2 library still calls an override `MESH_TIER` or `MAT_TIER`, pass the resolved terrain or page value for that entry. Pass the full set of distinct donor tiers to an integrated multiscale entry. Remove absent passes, resources and bindings. Use separate reachable entries for no-M5, single-depth, no-mirror and spatial resolves. A constant false branch referencing an absent resource is insufficient.
3. **At runtime.** Keep `anim`, `cam` and Ravine `dolly`. Add only `micro_gain: f = 1 in 0..1` and `reset_epoch: f = 0 in 0..65535` as live parameters, the latter used as an integral discontinuity token. `micro_gain` scales the chosen micro cutoff down to zero. An asset, tessellation, tier, sun recipe or structural seed change selects a new bundle and resets history. Never advance tiers from noisy frame feedback during a replay.

A Ravine root for the example above would contain these declarations and a shadow pass inside its schedule. Other imports and passes are omitted.

```loft
param anim: f = 0 in 0..1
param cam: f = 0 in 0..2
param dolly: f = 0 in -0.15..0.15
param micro_gain: f = 1 in 0..1
param reset_epoch: f = 0 in 0..65535
use wgsl "solid.wgsl" as solid override { TERRAIN_TIER: 1, MICRO_TIER: 2 }
target SunShadow: depth32f 1536x1536
target Rest: rgba32f 512x992
schedule Main {
  # ...
  pass shadow_terrain on dirty(anim) reads [Rest] writes [SunShadow] {
    draw(solid::solid_shadow_vs, solid::depth_fs, vertices: 1500000, cull: none, blend: opaque)
  }
  # ...
}
```

Emit module paths relative to the generated root. The independent mirror example is `target Reflection: rgba16f view * 0.75` paired with `target RearZ: depth32f view * 0.75`. Each dimension is `max(1,round(scale·extent))`. A 1281×721 view produces 961×541 at ¾. Use the texture's actual dimensions at sampling time.

**Why the entry is selected up front.** `loft-check/src/source/scope.rs:622` and `defaults.rs:73–81,158–161` under `crates/` expand `build if` during parsing. `loft-passes/src/pipeline/mod.rs:15–29` applies CLI `--set` afterward. An integer parameter may specialize a numeric expression or WGSL override, but cannot retroactively select that branch. Target sides and view scales are literals (`loft-parse/src/parser.rs:779–813`). Use `build if` only on already resolved literals. `tier requires` selects device capabilities and does not encode artistic quality. See [the tier syntax audit](../wave2_abi/07_loft_tier_syntax_verified.md), [the override example](../../../scenes/smoke_use_wgsl.loft) and `loft-passes/src/{frame_pass.rs:152–218,naga_link.rs:750–758}`.

**Live slots are sorted by name.** `loft-check/src/prog.rs:121–145` starts at 3. Ravine uses `anim, cam, dolly, micro_gain, reset_epoch` at 3–7. V7 uses `anim, cam, micro_gain, reset_epoch` at 3–6. Keep reads in the scene adapter, including previous-pose construction. Check reflected slots before integration. New debug controls use a separate entry or specialization. Send all live values on each server request.

## 2. Geometry that spends the requested counts

### Baseline at the merge

Read [Ravine](../../../scenes/ravine_loft/ravine_loft.loft#L26) and [v7](../../../scenes/north_shore_v7/north_shore_v7.loft#L26) as **triangle lists**. Divide `vertices:` by three, never by the number of stored corners. Both have 8 on-load and 10 frame passes. The difference in load ordering matters. Ravine injects from `Rest` and pages before growing plants. V7 injects using `InstRead` after growth. Standardize on the latter dependency order.

| Current scene | Eye solid / botany triangles | Sun solid / botany | Water / fall triangles | Stored flora corners × 32 B / poses × 48 B |
|---|---:|---:|---:|---:|
| Ravine | 169,984 / 767,048 | 169,984 / 426,056 | 64,770 / 4,096 | 73,768 / 4,912 |
| North Shore v7 | 104,752 / 810,932 | 104,272 / 647,956 | 36,720 / 4,256 | 126,792 / 10,500 |

The old shadow budgets are intentional subsets. Do not blindly reuse those cut points on different runs. For the new full-coverage control submit all terrain and botanical runs to every necessary view. Measure later caster reductions against this control.

### Terrain contract

Bake **unique chart corners** on load. Reconstruct triangle indices from `vertex_index` in the VS. The draw is a non-indexed triangle list. The vertex shader computes each shared-corner address, so regular grids have zero index-buffer traffic. Retain poles, the closed bridge and the v7 trunk/shrine cap rules. A 2M triangle stream at three explicit 24 B vertices per triangle would alone require 144,000,000 B. For irregular topology the existing [mesh schemas](../../../stdlib/geometry/mesh_bake.loft#L4) give a 32 B vertex and 16 B indexed triangle with material ID. Such a patch must **replace** a budgeted chart, publish a support lookup and reprice its scratch before admission. No SDF volume, BVH or mesh readback is needed for the regular path.

The following is one exact constructive allocation. Each cell gives `U×B` **pairs** per object. Multiply by multiplicity and by two for triangles. T2 doubles each tier-1 dimension. The extra 27,952 v7 timber, log and carving triangles remain a separate, fixed line item, including 480 omitted from the old shadow. Water, falls and screen triangles are outside the two requested budgets.

| Scene / chart family | Copies | T0 | T1 | T2 |
|---|---:|---:|---:|---:|
| Ravine floor | 1 | 160×201 | 292×365 | 584×730 |
| Ravine walls | 2 | 114×78 | 204×145 | 408×290 |
| Ravine rear | 1 | 64×63 | 118×114 | 236×228 |
| Ravine arch | 1 | 48×32 | 88×59 | 176×118 |
| Ravine hero rock | 6 | 40×30 | 72×55 | 144×110 |
| Ravine other rock | 12 | 28×16 | 52×29 | 104×58 |
| Ravine cobble | 72 | 12×8 | 22×15 | 44×30 |
| V7 floor | 1 | 162×264 | 302×482 | 604×964 |
| V7 hero rock | 6 | 58×38 | 102×69 | 204×138 |
| V7 other rock | 12 | 32×18 | 58×32 | 116×64 |
| V7 cobble | 96 | 14×9 | 26×16 | 52×32 |
| **Pairs per scene** | | **75,000** | **250,000** | **1,000,000** |

* A plane uses `(U+1)(B+1)` records. Ravine closed stones use `UB+2` with `Chart.size.y=B+1` and longitude wrap. V7 closed stones use `(U+1)(B+2)` with `CHARTS.w=B−1`. Each closed object packs both pole fans into the last pair band. Retain `rock_slot`, `ROCKS` and `TREES` identities. A single prefix sum per family generates the record base and pair base for bake, draw, support and shadow. Assert contiguous ranges, legal indices and shared seam positions.
* `Rest` is `rgba32f`, width 512. Record `k` starts at `(2(k mod 256), floor(k/256))`. Store `(world.xyz, moss)` then `(unit normal.xyz, contact AO)`, metres, +Y up. Dispatch `(32,H/8,1)` groups of 8×8 over records. Guard padding. Dispatching over the **texture** width without a logical-X guard creates duplicate writers.
* Ravine's old `86,272` branch origin aliases enlarged rocks. Set `branchBase=256·ceil(terrainRecords/256)` and reserve 396 **records**. Update **both** [the writer](../../../scenes/ravine_loft/ravine_gorge.wgsl#L233) and [segment reader](../../../scenes/ravine_loft/ravine_botany.wgsl#L69), plus every `176,224,177,178` dependency in `bed_at` and `cobble`. For v7 rebase charts 4–10 after the new geology and preserve their 16,187 records. Update `rest_cs`, `seated`, `solid_index` and the count guard together ([site](../../../scenes/north_shore_v7/site_common.wgsl#L193), [passes](../../../scenes/north_shore_v7/world_passes.wgsl#L194)).
* `H=8·ceil(totalRecords/2048)`. The triples below are `terrainRecords / tailBase / H`. They give independent acceptance checks for the allocator.

| | T0 | T1 | T2 |
|---|---|---|---|
| Ravine | 76,137 / 76,288 / 304 | 251,919 / 252,160 / 992 | 1,003,653 / 1,003,776 / 3,928 |
| V7 | 81,115 / 81,115 / 384 | 260,955 / 260,955 / 1,088 | 1,021,681 / 1,021,681 / 4,056 |

**Shared support.** For fractional `(s,t)` use vertices `00, (10 if s≥t else 01), 11` with weights `(1−max(s,t), |s−t|, min(s,t))`. At a fan use the submitted pole and its two ring corners. Interpolate decoded position, habitat and normal on the same three vertices, normalize the normal once. At UV 1 clamp the owner cell before subtracting it. Store root identity as stable object, chart and UV. Re-evaluate support at the chosen mesh level. Same-pass cobbles must replay the three identical ground nodes as [Ravine does](../../../scenes/ravine_loft/ravine_gorge.wgsl#L117). Never read an unfinished neighbouring write. Preserve authored burial **after** measuring attachment error.

### Botany contract

Keep [rooted_sprays](../../../stdlib/botany/rooted_sprays.wgsl#L2) and its analytic wind transform. A stored `FloraVertex` is 32 B at offsets `0 p:vec3f, 12 tag:u32, 16 normal_oct, 20 axis_oct, 24 uv16, 28 attr`. The last four words are packed oct-SNORM16, oct-SNORM16, UNORM16×2 and UNORM8×4. `tag` is `organ8 | key16<<8 | flags8<<24`. A zero tag stays empty even after salting. One 48 B pose is three `vec4f` rows `(origin,scale), (forward,wind), (up,firstStoredPair)` with the last lane an exact integer below 2²⁴. Use the authored right-handed frame and `rs_bent` for eye, mirror and sun, including the inverse-transpose normal.

Keep the stored corner capacities in the baseline table. Rebuild the **placement counts** below. With `Q` unique world pairs, costs `w` and counts `n`, emit `6(Q+dot(w,n))` vertices. These are exact capacities, **300k / 900k / 3M submitted triangles**. Report rejected sites, degenerate triangles and visible hits separately. No zero-area padding to meet a density goal.

| Scene | Run order and cost in pairs | B0 counts | B1 counts | B2 counts |
|---|---|---|---|---|
| Ravine, Q=9,284 | Three fern sizes, taro, palm, vine, two sprays, two tufts. `1008,216,112,90,90,120,25,25,45,68` | 24,96,48,54,60,72,168,117,775,434 | 75,301,151,170,188,226,528,377,2415,1361 | 255,1020,510,574,637,765,1785,1270,8159,4587 |
| V7, Q=26,498 | Cedar, redwood, sword, salal, tuft. `37,25,36,45,44` | 1104,837,495,393,596 | 3701,2870,1717,1379,2067 | 12878,9985,5971,4787,7205 |
| Pose capacities R / v7 | `sum(n)` | 1,848 / 3,425 | 5,792 / 11,734 | 19,562 / 40,826 |

Use `firstDraw=Q+prefix(w·n)`, `firstPose=prefix(n)`. In a run, `j=q−firstDraw`, `pose=firstPose+j/w` and `pair=pose.firstStoredPair+j%w`. Map corners `0,1,2,0,2,3`. Dispatch one 64-wide lane per stored quad and independently per pose in the same pass with `ceil(max(storedCorners/4,poseCount)/64)` groups. Write four corners per quad. Groups R = 289/289/306 and v7 = 496/496/638. Guard both outputs independently. The v7 rewrite changes its old one-lane-per-corner dispatch.

Do **not** feed the new flat pose index to the old `place` or `placing`. Decode run and local rank once. Fix a tier-independent candidate sequence per run, stratified by host and patch with hero grafts first. Salt by `(run,rank)`, never the changing flat pose offset. Use `host=rank mod hostCount` and independent deterministic seeds for additional whorls, positions, age and pigment. Preserve original host bounds, protected views and species-specific dimensions. Retire v7's 152 GI proxy lookups (`world_passes.wgsl:272–294`) when actual coverage is present. Raw offsets into the old 720-pose boundary can sample the wrong species. Require surviving ranks to keep pigment, host UV and organ identity when density changes.

**Growth integration.** [Astra-2's socket and species design](02_gpu_botany_growth_mesh_baker.md) is the source for welds and hero shapes. W2-4 also owns any later `stdlib/botany/growth_mesh_bake.wgsl`. Its proposed 24-byte `GrowthRow` plus separate placement pass is a distinct layout. At tier 1 its draws fall short of 900,000 by 102,056 R and 64,492 v7. For this graph take the socket geometry and species evaluators through the 32-byte adapter. For any change of prototype cost redo the integer placement equation before issuing a schedule. A switch to compressed rows requires replacing both producer and consumers, updating both draw and storage manifests and adding one load pass. Never reinterpret the old 32-byte buffer as 24-byte rows.

## 3. Material ABI and bandwidth

Adopt the [Astra-3 material handlers and ring measurements](03_continuum_bark_rock_moss_pyramid.md) with the plan in §1 supplying sizes. Keep [v6's specimen → wrap → horizons → coarsening separation](../../../scenes/north_shore_v6/world.loft#L43), metric bark and donor authorship. Avoid importing its scan requirements, TLAS/BLAS, `SprayAtlas`, per-station lighting and `PoolOptics` into the interactive graph ([v6 main](../../../scenes/north_shore_v6/main.loft#L18)). The spray target alone would cost 187.5 MiB. Its `ForestNormal/ForestChart` guides are useful evidence for separating geometric identity from appearance.

**Storage.** Replace `Raw/Pigment/Relief` and the fixed `hp_seed/hp_filter` pair. A single `Nature` table holds [five-word Continuum rows](../../../stdlib/materials/continuum.loft#L2) with a size-aware `cn_read`. Keep auxiliary sand and gravel at 256² as in Astra-3, separate from the scalable Continuum donors. Use **physical chain indices** 0 sand, 1 gravel, 2 moss, 3 Ravine karst or v7 cedar, 4 v7 coastal granite and 5 v7 dressed Aji. Keep the Wave 2 public donor IDs separate. In the integrated layout map `CN_SLOT_BARK=0 → 3`, `CN_SLOT_GRANITE=1 → 4 or 5 by dressed`, `CN_SLOT_KARST=2 → 3`, `CN_SLOT_MOSS=3 → 2`, only in the appropriate scene. The two sediment chains are private. The same map drives deposit, reduction and read. A compact Ravine allocation indexed with `2*Chain` as the start of karst would already be out of bounds in the two-slot fixture. `PAGE_ROCK` controls both granites. Reject overrides for absent species. Carbonate applies to limestone. V7 has no carbonate receiver and records `NoCarbonate`. Explicit `M5=64` with no such receiver is an error. On Ravine `M5=64` works even with 256² pages and `M5=0` works with 1,024².

For each square side `N=256<<tier`, levels `l=0…log₂N` have side `d=N>>l`. Chain length `C=(4N²−1)/3`. Row address is `sum(C of preceding donors) + 4(N²−d²)/3 + x + d·y`. Wrap integer taps modulo **this** d. Never call fixed `continuum_level_dim`, `87381`-stride or level-8-only readers on larger chains. Five 1,024² donors in a single binding would be **139,810,100 B**. The split between hero and auxiliary scales keeps even the largest binding at **115,343,320 B**. Check both the adapter and 128 MiB portable limit.

| Equal hero tiers | Levels incl. 1² | Rows per hero | Nature rows R / v7 | Material MiB R / v7 including extras |
|---|---:|---:|---:|---:|
| 0 | 9 | 87,381 | 349,524 / 524,286 | 6.667 / 10.129 |
| 1 | 10 | 349,525 | 873,812 / 1,572,862 | 16.667 / 30.129 |
| 2 | 11 | 1,398,101 | 2,970,964 / 5,767,166 | 58.952 / 110.129 |

* Dispatch the bed deposit at 32×32×2, then `cn_deposit` at `(max N/8)²` groups with Z=2 or 4 for physical chains 2 onward. Use four subcell samples on each 256² source and one above that resolution. For each ordered 2×2 reduction through 1² (`cn_reduce_level_cs`, `CN_LEVEL=1…max log₂N`) launch `ceil(max d/8)²` groups with Z equal to page count, one 8×8 group per tile. Return for an exhausted donor or out-of-bounds texel. Each pass binds `NatureOut` **once** read/write and reads only the preceding level, disjoint from its output. No workgroup exchange. Publish after the final pass. Each shading module imports the same `continuum_load(i)` against `Nature`.
* At the handler boundary `CnHit` carries rest position, geometric normal, metric footprint, seed, clearance, moisture and retention. `cn_bark/cn_granite/cn_karst/cn_moss` return **unfolded** linear observations in one tangent frame. `cn_finish` returns linear albedo, AO, normal, roughness, height in metres, pore, moss and flake information. For compatibility with the Wave 2 `CN_GAIN=.50` codec pass `A−.50` to `continuum_pack_texel` and add .50 after `continuum_unpack_texel`, carrying AO in alpha. Test black, .5 grey, white and a colored round trip to ≤.5/254 per component before reductions. This supersedes the absolute-byte proposal in Astra-3. Never pass absolute RGB directly to the signed packer. The other four words carry half pairs `(sᵤ,sᵥ), (height_m,r⁴), (Qᵤᵤ,Qᵤᵥ), (Qᵥᵥ,mask)`. Accumulate in f32, rotate slopes and raw second moments into like frames, mix before reconstruction. Clamp covariance `Q−μμᵀ` to positive semidefinite. Fold its trace and lost micro variance **once** into `r_eff⁴ = clamp(E[r⁴]+½·(tr(Cov)+lost),0,1)`. AO affects the relevant light once.
* V7 `Rings` has 11,157 rows of three f32 (`arc,perimeter,station`, stride 12), `Forks` has 60 `vec4f` sites, 134,844 B total. Measure unwrapped arcs from displaced side rings. Use endgrain on caps. Keep the lantern's own geometry and restore its donor response. Ravine uses joint-aligned stratification, anchored damp masks and real moss at the silhouette. Keep occupied habitat independent of sampled mip and exposure.
* **M5.** Use Wave 2's `KarstSolid` ABI over the six-word proposal. One `KarstVoxel` is two u32, 8 B. Low to high bits carry R12 (relief normalized from −.50…1.20), G10, B10 then inclusion10, dissolution8, ochre8 and sqrt(lost variance)6 over 0…1.5. Seven periodic levels 64³ to 1³, bases `0,262144,294912,299008,299520,299584,299592`, X fastest. Total **299,593 rows, 2,396,744 B**. Use [carbonate's 27-neighbour search](../../../docs/ravine/materials.md#32-a-cut-through-carbonate) at load in rest-space XYZ. A .512 m tile gives 8 mm voxels. Run `ks_bake_l0` with 16³ groups of 4³, then `ks_reduce_m1…m6` with 512/64/8/1/1/1 groups of 64. Decode and average eight children in fixed order, conserving lost energy before re-encoding. Guard small levels. Derive the trilinear gradient from the same eight reads per mip in `ks_sample_grad`. Replace the flat donor's equivalent band once. Audit all wraps, 1³ and gradient sign. Off means no solid table, kernels or reachable reads.
* Use `period_m/N` for physical pitch. With the Wave 2 .512 m karst page that gives 2, 1 and .5 mm. Freeze bark at 1.024 m, granite at .768 m, moss at .256 m. Lock the same metric transform on bake and lookup, including the dressed crop. Carry projected ray differentials or `continuum_fp_from_cone` through the actual chart warp. Let `f_limit = tierCutoff·micro_gain`. For a band `[a,b]` skip evaluation if `a≥f_limit` or `fp.min_axis_m·a≥1`. Otherwise multiply [the footprint gain](../../../stdlib/materials/continuum.wgsl#L230) over `[a,min(b,f_limit)]` by the retained fraction of band amplitude. For constant power density that fraction is `sqrt((min(b,f_limit)−a)/(b−a))`. Return `(1−gain²)·variance` to lost slope energy. A 1,000 cycles/m feature is fully resolved at ≤.5 mm and gone at ≥1 mm for the unwarped direction. Never trigger a page rebake for this control. No hidden 64/128-sample glint loops on distant hits.

## 4. Lighting and optics

### Transport and the 22-bit trap

Use [Astra-4's two immutable gathers](04_canopy_gi_mirror_water_taa.md) with a dedicated `ProbeAtlas` since the old `Raw` goes away. Keep `CG_ORIGIN=(−7.2,−2.4,−21.6)` and a fixed 14.4×12×28.8 m box. Change cell pitch, bias and traversal together. Plane address for dimensions D is `(x+Dx·(z mod 8), y+Dy·floor(z/8))`. Interpolate within each slice before interpolating Z. Fade to exterior at the boundary.

| G | Pitch | Fine XY atlas | Probe XYZ at twice pitch | One probe plane → ten tiles, 5×2 | Two 48-direction gathers | Core GI MiB |
|---|---:|---|---|---|---:|---:|
| 0 | .30 m | 384×480 | 24×20×48 | 192×120 → 960×240 | 2,211,840 rays | 5.977 |
| 1 | .20 m | 576×1080 | 36×30×72 | 288×270 → 1440×540 | 7,464,960 | 20.171 |
| 2 | .15 m | 768×1920 | 48×40×96 | 384×480 → 1920×960 | 17,694,720 | 47.813 |

One fine cell costs `8 B Cover + 8 B Vox + 8 B Exitant + 10 B amortized ProbeAtlas = 34 B`. All images are `rgba16f`. Bake one probe per lane, writing its ten tiles. Use **one plane** as the dispatch extent and guard G1's two excess rows in the last 8×8 groups. Use `sector_direction(k,side)` for k=0…23 and sides 0,1, project in fixed order via [directional_irradiance](../../../stdlib/lighting/directional_irradiance.wgsl#L15). Preserve signs until interpolated evaluation. Reuse the same atlas only across the ordered graph `return0 → gather0 → return1 → gather1`. The second return consumes the complete first atlas. The old scalar bounce gain must leave this path.

**Never encode the combined draw in Fern's rank.** [Fern transport](../../../scenes/fern_bank/transport.wgsl#L23) uses `(mass10 << 22) | (triangle+1)` with zero empty. Five million exceeds 4,194,303 by **805,697** before any v7 extras. Use **botany-local** IDs for `Cover`, and pull static geology from the same support fields as the draw. Remove duplicate canopy proxies. At B2, 3M addresses fit, including empty code. Use the full botanical bank, never the shortened shadow list. Coverage does not use the 22-bit **vertex tag** from Fern's separate codec.

**Wave 2 zero-atomic implementation.** Reuse Fern's mass and winner definition with one writer per cell. Eight consecutive expanded triangles form one leaf. Set `L=nextPowerOfTwo(ceil(botanyTriangles/8))`, giving 65,536 / 131,072 / 524,288 leaves. Store a complete binary tree in `Bounds[1…2L−1]`. A node is two u32 with inclusive grid minima and maxima packed X,Y,Z in three bytes each. Largest axis is 192. Mark empty with min=0x00ffffff, max=0. For each leaf union the conservatively rounded cell bounds of its vertices in rest pose, expand by one cell for rounding, reject wholly external or padded leaves, then clip. Group neighbouring hosts in draw order **within** each run when possible, retaining stable candidate IDs. Large leaf bounds cost visits.

1. Write leaves to `L+i`, reduce levels from `L/2` through 1 in separate dispatches. Node j unions 2j and 2j+1 through the single read-write view. Dispatch `ceil(nodes/64)` groups per level. Scratch is 1 / 2 / 8 MiB. The highest dispatch is 8,192 groups.
2. A lane owns one fine cell. Traverse left first from 1, skip disjoint subtrees, ascend while the current index is odd and descend the next sibling. Stop when ascending past the root. At surviving leaves test the actual triangles. Follow [Astra-4 §3](04_canopy_gi_mirror_water_taa.md) for the barycentric microtriangle centroids, ordered per-cell mass clipping and winner. Accumulate in private u32 values and write both `Cover[cell]` words once, including zeros. No clear pass or per-workgroup scratch.
3. Limit the **total from one triangle to one cell** to 1,023, report clipping and rank by the largest retained individual centroid contribution with triangle ID as tie break. Even a B2 pileup sums to ≤3,069,000,000. Reject IDs beyond the mask, test empty before subtracting one and recover pigment from immutable placement. Compare **both** words with an exhaustive small-scene oracle. Count node visits, candidate triangles and load p95. Poor spatial order can make the gather very expensive.
4. **Separate performance control only.** Fern's integer `atomicAdd` and `atomicMax` scatter with an explicit clear is order independent under those bounds. It would remove `log₂L` tree levels and the Bounds allocation. At 64 lanes, botanical dispatches would be 4,688 / 14,063 / 46,875 groups. A combined 5M dispatch would take 78,125 groups, over 65,535 in X. Never import the scatter into a zero-atomic build. The reference shows why deterministic reflection alone cannot prove a kernel is atomic-free.

* The 30 cm v7 ellipsoid width and fixed Ravine donor transition must track pitch. Keep extinction per metre stable with `α(h)=1−(1−α₀)^(h/h₀)` where opacity came from a reference volume. Projected triangle areas already use cell units. Do not scale them twice. The representative donor loses mixtures in crowded cells. Audit missed light under the arch.
* The probe RGB tile order is `mean, x, y, z, xx, yy, xy, yz, zx, (near transmission, opening, validity)`. Alpha is `M, Ux, Uy, Uz, Qxx, Qyy, 2Qxy, 2Qyz, 2Qzx, solar T`. Recover `Qzz=M−Qxx−Qyy`. Use `J=E/π` at a diffuse receiver. Clamp only after evaluation. Replace hardcoded .30/.60 m, 47 and 184 with `h, 2h, probeZ−1, Dx+Dy+Dz`. The DDA step bounds are 184/276/368. Recompute direct exitance in return1 from immutable inputs to avoid in-place radiance feedback.
* Model real sky and sun corridors separately. Use the R crest and lip sight tests in Astra-4 §2 and v7's creek gap. For Ravine precompute the 64 equal-area samples of §3's .70 m dry sand disk in `SandLight`, 64×48 B. Each record holds `(p,area),(normal,valid),(outgoingRGB,solarVisibility)`. Remove its direct contribution from those cells in **both** returns. In each gather trace the bounded donor segment, excluding the endpoint cell, and add `L·T·Ω/(4π)` to projection, capping total Ω at 2π. This adds at most 1,474,560 / 4,976,640 / 11,796,480 segment queries **per gather** on load. V7 uses the real gap and its own lamp. Keep the six extra Fern shadow cameras out of the priced graph.

### Sun, water and mirror

* Shadow 0/1 use one `depth32f` at 1536/2048, with 4/9 comparison taps. Shadow 2 uses 3072² `SunShadow + LeafTint rgba16f + SecondZ depth32f`, **144 MiB**. Clear to depth one and black transmission. Draw both caster classes to complete layer 1, then both to layer 2 discarding `z≤z₁+72e−6/range_m`. R span/range is 30/36 m and v7 is 24/52 m. Receiver bias and filter scale with span/actual side. Use eight blocker taps then 16 comparisons at the eye, four comparisons at the mirror. Before layer 1 pass clear flux, between layers diffuse tinted flux only, behind layer 2 zero. Never tint specular with transmitted diffuse. In the no-transmission control the direct beam must match first-depth occlusion.
* Rebuild the complete caster group on `dirty(anim)`, including static terrain, since the first writer clears depth. Waves share the explicit animation input. Shader early-return on a cleared target loses the map. A new source or cuticle recipe invalidates static transport and shadows via a fresh plan. Never freeze a live wind pose into rest GI.
* Mirror 0 allocates **nothing** and uses [shore SSR](../../../stdlib/render/shore_resolve.wgsl#L25) plus environment and scene-specific misses. Mirror 1/2 render dry solid and botanical lists to `Reflection rgba16f + RearZ depth32f` at ½ and ¾ linear scale. At 1920×1080 the high mirror is **1440×810**, overriding the half-size high row in Astra-4. Match projected terrain and plants exactly. An optional shorter shadow/mirror list must have its own receipt. Half width and height save 75% of pixels and **zero** vertex invocations for unchanged lists.
* For unit plane `n·p=b`, project `p−2n(n·p−b)` with the unjittered eye, retain original p for shading and reflect the eye for view direction. Cull none and clip the wrong half-space. R uses y=0. V7 starts with the lower reach `y=.08−.022z`. Use normalized `n=(0,1,.022)/length(0,1,.022)` and scale b identically. Fade trust from one to zero across 1–4 cm mean-plane residual against [ns_water_mean_y](../../../scenes/north_shore_v7/site_common.wgsl#L114). The two riffles require SSR, wick and sky where the plane fails.
* Pair crop and inverse projection. Use `z_eye=near·far/(far−z·(far−near))`, **not** Fern's .006-based inverse. Mirror 1/2 use 3/5 depth corrections and 4/9 nonnegative taps. Reject empty depth, outside UV, backward travel and failed parallax. Renormalize surviving taps and smoothly hand off to SSR, then bounded environment. Shade R's reflected veil or v7's wick from that ray with reflected occlusion. No water recursively in the mirror. Integrate mist on the far leg before Fresnel and the eye leg once after. Retain [R's launch support](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L179) and [v7's submerged test](../../../scenes/north_shore_v7/water_and_finish.wgsl#L163).
* `ColorHdr as Opaque` is linear RGB and **radial metres**, zero range for sky. `WaterLayer` is composited linear premultiplied RGB and coverage after hardware alpha blending of straight-RGBA falls onto an opaque or transparent base. Resolve `wet.rgb+(1−wet.a)·opaque.rgb`. Test a half-alpha sheet over clear and solid backgrounds. V7's current `mix(solid.rgb,wet.rgb,wet.a)` can apply coverage twice over clear. `FlowZ` is device depth. Convert to forward distance then divide by the ray's forward cosine for radial range. Slopes, extinction, oblique paths and caustic response use the local water datum.

### AA is independent of GI, shadow and mirror

1. **A0** retains the existing [`sr_aa`](../../../stdlib/render/shore_resolve.wgsl#L147) centre plus four axial HDR taps, medium and range gated.
2. **A1** uses the same centre/axial classifier. Trigger at a medium transition, range jump above `max(.015 m,.025·range)` or luma span above `.04+.10·Ycentre`. Only there, reconstruct at `(±.25,±.25)` pixel offsets with four bilinear quadrants from the local 3×3. Reject incompatible medium/range taps per quadrant, renormalize with centre, average four. Else leave the centre intact. This is a spatial 2×2 edge filter, **one** visibility sample. Preserve subpixel stem area in the vertex stage. No filter can reconstruct four misses.
3. **A2** is a sliding finite four-tap sum. Use one new raster per frame at `(−3,−1),(1,−3),(3,1),(−1,3)` divided by 8 pixels. Apply opposite offsets in projection and inverse ray generation, including screen-space lookups. Never jitter GI, sun or mirror. No wall clock or random seed from invocation order. Reconstruct at pixel centres in linear light. A cold still is one phase. A converged still replays the ordered four frames, then captures phase 3.

**History ABI.** Keep `ViewState` as four rows of six 16-byte vectors (384 B). Per slot store `(eye,tanHalfFov), (right,aspect), (up,anim), (forward,micro_gain), (jitterPx.xy,viewport.xy), (serial,validCount,reset_epoch,slot)`. Use f32 for the first five vectors, four u32 for the last, serial modulo 2³². One invocation advances state before the eye. Sky and each geometry pass emit `Guide=(motion, class, 0, 0)` with motion 0 static, 1 moving or 2 reject and class 0 sky, 1 opaque, 2 foliage or 3 emissive. Reserve row 0 for the latest camera, shifting old camera rows down in descending order. Slot is serial modulo 4. Reset to slot 0 and count 1 at first use. Advance count to at most four.

A2 adds one primary `Guide rgba16f` with reaction flag and class for opaque, foliage and emissive pixels, and **four** `rgba16f view persistent(reset: cut)` textures. One compute pass composes post-air, pre-display RGB and signed radial range into **only** the current slot via four declared write-only targets. Other slots retain their contents. No history reads in this dispatch, no ping-pong multiplier. The next draw samples all four. Test actual preservation across four submits before accepting this optimization. Never sample unwritten slots. Range is positive for static surfaces, negative for moving foliage, zero for invalid history including spray, wet interfaces, emissive flicker and sky. A zero marker still displays current RGB.

Reproject the current hit through each previous camera including its jitter. Reject behind-near, off-screen, changed range sign, changed animation for moving foliage, or radial error above `max(.015 m,.01·expectedRange)`. Point-load the nearest valid texel per phase. Clamp old RGB to the current 3×3 extrema. Normalize equal weights over accepted taps including current. A moving wet surface or disocclusion falls back to the current spatial estimate. No recursive blend of already accumulated colors. Track acceptance and ghost trails separately.

Invalidate on `frame.cold.x & 11u` (cut, resize or first), extent mismatch, changed micro cutoff, discontinuous seek or changed `reset_epoch`. Camera tools must increment the token for a cut or skipped timeline even if the host supplied no camera-cut flag. Smooth `cam`/`dolly` moves use reprojection. Do not clear on every parameter upload. See `crates/loft-ir/src/execution.rs:11–14`, `loft-runner/src/encode.rs:628–633` and [the existing epoch check](../../../stdlib/render/pbr_taa_tonemap.wgsl#L128). Hash comparisons require the **same input sequence and phase**.


## 5. One ordered DAG and a hard binding contract

**All new roots** follow [Philosophy §6](../../../docs/PHILOSOPHY.md) and the expedition bounds. Add **0 LOC in `crates/`**, keep **100% of passes `det: true`**, **0 B workgroup shared memory**, **≤6 storage buffers per physical shader stage** and zero WGSL template holes. Compute uses explicit footprints, `textureLoad` or explicit LOD, packed half words and f32 arithmetic. No implicit derivatives, subgroup reductions, float atomics, clock reads, traversal-order-dependent random numbers or workgroup arrays. The default integrated graph and all new Wave 2 modules use **zero atomics**. §4 identifies the faster-to-test Fern scatter only as a separate comparison outside the zero-atomic gate. See `crates/loft-passes/src/naga_reflect.rs:118,151` and Fern's actual scatter. Check reflection and replay for every reachable entry.

### Binding allocation

* **Group 0 belongs to Loft.** Slots 0 and 3 are FrameUniform and the step uniform. Slots 1 and 2 are storage for input and `loft_params`, visible to compute, vertex and fragment even when unused. Count both. Limit the **union of authored buffers per pass to four**. This also protects a combined vertex/fragment layout. See `crates/loft-runner/src/encode.rs:173–188` and `schedule.rs:241–248,323–334`.
* **Groups 1 / 2** are read / read-write views of the following tables. Matching slot numbers are in different groups. Expose only the needed group in a given pass. Use `writes [Nature as NatureOut]` for in-table reductions. Never bind a second alias of that same allocation in the pass.

| Slot | Table | Group 1 / group 2 | Byte stride | Capacity owner |
|---|---|---|---:|---|
| 0 | Flora | FloraRead / FloraWrite | 32 | §2 stored corners |
| 1 | Instances R or PlantInst v7 | InstRead / InstWrite | 48 | §2 pose count |
| 2 | Nature | Nature / NatureOut | 20 | §3 prefix sum |
| 3 | KarstSolid | KarstSolid / KarstSolidOut | 8 | 299,593 when enabled |
| 4 | Rings | Rings / RingsOut | 12 | 11,157 v7 |
| 5 | Forks | Forks / ForksOut | 16 | 60 v7 |
| 6 | Cover | Cover / CoverOut | 8 | GI fine cells |
| 7 | SandLight | SandLight / SandLightOut | 48 | 64 R |
| 8 | ViewState | ViewState / ViewStateOut | 96 | 4 at A2 |
| 9 | Bounds | Bounds / BoundsOut | 8 | 2L nodes from §4 |

The Wave 2 packed karst fixture reserves g1.4 KarstSpecs, g2.4 KarstMeshOut and g1.5 KarstMeshRead. These live in a separate root from v7 Rings and Forks. A v7 draw consumes the baked Rest records only. Never inject those three declarations into the v7 import tree.

**Group 3** uses the sequences below, numbered from zero **within separate WGSL import roots**. Keep offsets stable when unreachable entries disappear. A render attachment in `writes` has no sampled binding for that use. No pass may sample its own attachment. All depth reads use `texture_depth_2d`. Use explicit loads for f32 images. Verify ≤16 sampled textures, ≤4 storage textures and the device's render attachment byte limit separately.

| Module family | Group 3 in increasing order |
|---|---|
| Page bake | Reserve 0–3 for the unreachable legacy `habitat_bake` declarations. No live textures |
| Support, growth and GI | RestOut, Rest, VoxOut, Vox, ExitantOut, Exitant, ProbeAtlasOut, ProbeAtlas, Linear |
| Sun, mirror, eye, river and air | Rest, WaveOut, Wave, SunShadow, LeafTint, SecondZ, ProbeAtlas, Linear, Reflection, RearZ, Opaque, WaterLayer, FlowZ, Air, Guide |
| Composition and display | Opaque, WaterLayer, FlowZ, Air, Guide, History0Out…History3Out, History0…History3 |

Separate adapters import binding-free functions for projection, triangle decoding, wind and light. One definition per global in a transitive import graph. Do not import entire scene roots into one another. Material read declarations come only from `continuum_nature_pages`. The selected bake entry must have no live old image port. Give every alias, target format, step, table stride and per-entry binding set to the offline auditor.

### Execution order

Read each row left to right. The last column is the **maximum authored buffer union in a single pass** within that row. Only authored storage buffers count toward that number. Group 0 and textures are accounted for separately. Absent optional inputs mean a different selected entry. Multiple outputs in one raster must have equal extents. The first writer clears, subsequent draws preserve prior color and depth.

| When | Producer(s) in order | Required inputs → outputs | Max |
|---|---|---|---:|
| Load | bed, hero, reductions, optional solid seed/reductions | §3 → Nature, separately KarstSolid | 1 |
| Load | rest_sites, then v7 cn_rings, cn_forks | analytic nodes → Rest → Rings → Forks with Rest. Ring/fork groups 5/1 at 64 lanes | 2 |
| Load | grow_flora | Rest and v7 Rings/Forks → Flora, poses | 4 |
| Load | leaf bounds, level reductions, cover | Flora + poses → Bounds, then Bounds + Flora + poses → Cover | 4 |
| Load | inject | Rest, Cover, Flora, poses, Nature → Vox. Use coarse pigment only | 4 |
| Load | R prepare_sand | Rest, Vox, Nature → SandLight | 2 |
| Load | return0, gather0, return1, gather1 | Vox → Exitant → ProbeAtlas → Exitant → ProbeAtlas. Returns see Vox, gathers also see R SandLight and extinction | 1 |
| Dirty anim | waves, shadow_terrain, shadow_botany | Wave, then Rest or Flora + poses → SunShadow and optional LeafTint | 2 |
| Dirty anim, S2 | peel_terrain, peel_botany | same caster lists + SunShadow → SecondZ | 2 |
| Frame, mirror on | mirror_solid, mirror_botany | dry geometry + sun, probes, Nature and relevant mineral or bark tables → Reflection, RearZ | 3 |
| Frame, A2 | advance | camera and flags → ViewStateOut | 1 |
| Frame | sky, botany, solid | eye pose, geometry, sun, probes, Wave, material → ColorHdr, optional Guide. Both geometry draws also write DepthBuf | 4 |
| Frame | water, falls | Opaque, Rest, Wave, sun, probes, optional Reflection + RearZ, eye pose → WaterLayer, FlowZ | 1 |
| Frame | mist | Opaque, WaterLayer, FlowZ, sun, probes, eye pose → Air at ½ view | 1 |
| Frame, A2 | compose | Opaque, WaterLayer, FlowZ, Air, Guide, ViewState → history write slots | 1 |
| Frame | finish | A0/1 scene layers or A2 histories + ViewState → display transform → Swapchain | 1 |

The heavy eye cases are v7 solid `Rings + Forks + Nature + ViewState`, Ravine solid `Nature + KarstSolid + ViewState` and either leaf draw `Flora + poses + Nature + ViewState`. Bake all branch attachment information into poses. Keep Rings/Forks out of the leaf draw and mineral volume out of leaf and injection. Mirror uses the unjittered camera directly. Guide is cleared with sky. A later closer opaque fragment must overwrite a leaf's guide.

**Triggers are part of the ABI.** Put `on load` on every initial producer and `on dirty(anim)` on every Wave and caster producer. The runner computes the due vector before executing any pass (`loft-runner/src/initialize.rs:176–197` and `encode.rs:676`). Watching an upstream output alone can lag a frame. Assert first-frame population, re-use on a pan and one coherent redraw after animation changes. Test resize explicitly for fixed-size retained maps. The special peer probes that change sun, seed or geometry create a new load epoch.

## 6. Predicted cost and the bottleneck test

For the three aligned triples, the following pass counts assume no asset prefill, no pass fusion, unchanged camera-independent resources and no analysis passes. One full list means one solid plus one botany draw.

| Triple | Load R / v7 | Frame, camera only | Frame, changed anim | First total R / v7 | Full lists, changed anim | Submitted terrain + flora triangles, changed anim |
|---|---:|---:|---:|---:|---:|---:|
| 000 | 36 / 37 | 7 | 10 | 46 / 47 | 2 | 900,000 |
| 111 | 38 / 39 | 9 | 12 | 50 / 51 | 3 | 4,200,000 |
| 222 | 48 / 42 | 11 | 16 | 64 / 58 | 4 | 20,000,000 |

Load cost is `2+max(log₂N)` page passes, seven if solid enabled, one Rest, two v7 ring/fork, one grow, `7+log₂L` transport and one R disk. Cover groups = `cells/64`, fine-grid groups = `atlasXY/8`, probe groups = `ceil(planeXY/8)`. Frame cost is `7 + 2[mirror] + 2[A2] + [dirty]·(3+2[S2])`. Full lists = `1+[mirror]+[dirty]·(1+[S2])`. Add 27,952 triangles **per list** for v7. Add water and falls once per frame (§2), then three full-screen triangles. The mixed 121 row costs 45 / 39 load passes and 12 dirty passes. Halving a mirror helps fragment cost. Reducing botany by one step at 222 instead removes **8.4M triangles** on an animated frame.

**Selected resource payload in bytes** for any combination, with `P=W·H`, `P(r)=max(1,round(rW))·max(1,round(rH))` for r>0 and `P(0)=0`. Brackets denote 0 or 1.

```text
geometry = 8192·RestHeight + 32·storedCorners + 48·poses
material = 20·sum(pageRows) + 2396744·[M5=64] + 134844·[v7]
lighting = 34·cells + 16·L + 3072·[R] + (4+12·[S2])·shadowSide²
frame    = 1048576 + 36·P + 8·P(½) + 12·P(mirrorScale) + (384+40·P)·[A2]
total    = geometry + material + lighting + frame
```

| Plan | 1280×720 R / v7 | 1920×1080 R / v7 | 2560×1440 R / v7 | 3840×2160 R / v7 |
|---|---:|---:|---:|---:|
| 000 | 61.76 / 67.53 | 103.50 / 109.28 | 161.95 / 167.73 | 328.94 / 334.72 |
| 111 | 102.14 / 118.24 | 147.19 / 163.29 | 210.25 / 226.35 | 390.42 / 406.52 |
| 121 | 144.43 / 198.24 | 189.47 / 243.29 | 252.53 / 306.35 | 432.71 / 486.52 |
| 222 | 368.09 / 422.85 | 461.20 / 515.96 | 591.55 / 646.32 | 963.99 / 1018.75 |

Values are MiB (2²⁰ B). Count all listed bake scratch as resident until release is proven. Wave is 256×512 RGBA16F. The 36 B/px are 16 for f32 ColorHdr, 4 depth, 8 water, 4 flow depth and one 4-byte output. See `crates/loft-ir/src/precision.rs:35–45` and `loft-passes/src/bundle.rs:241`. This is a **payload estimate**, excluding extra stock attachments, staging, driver padding, command memory, drawable pools and compilation peaks. Report actual resident and peak separately. The offline table sum excludes external targets, and a small check viewport cannot price a full-size view. `l0_static.max_storage_per_stage` counts authored pass bindings, excluding group 0. Audit that counter **and** physical stage visibility (`crates/loft-passes/src/telemetry.rs:26–33,60–91`).

**Admission and tuning.** Check the largest binding, table byte lengths, texture dimensions and format usages, dispatch limits, actual allocatable memory and pressure before timing. Keep the measured high-water mark beside the device's available budget. On M4 include host pressure. On RTX record backend, driver, adapter memory and competing tenants. Log resource rejection distinctly from a compile failure or a picture regression. The 75 MiB change grants no extra bindings.

* Compare a cached pan with forced caster updates at fixed pose. If the delta tracks list count, lower `BOTANY_TIER` or `TERRAIN_TIER` separately. Test removing peel before reducing the entire world.
* At fixed geometry, ¾ → ½ mirror removes 5/16 of a full view. S2 → S1 saves **128 MiB** and a complete geometry replay on dirty frames. A2 → A1 saves **40 B/px + 384 B**. Check the pass breakdown for the predicted signature.
* At fixed projection, drop `micro_gain` to zero to price live material work, then lower one donor. Larger pages multiply storage and load work by about four per step, with unchanged tap count at equal filtering. GI 2 → 1 cuts static rays by 57.8%. A large change in warm raster time there warrants a cache or invalidation investigation.

## 7. Fern Bank is the third benchmark

**Yes.** Give [`scenes/fern_bank/main.loft`](../../../scenes/fern_bank/main.loft) a row next to both incumbents on each admitted device. It exercises a near-limit vertex buffer, multiple projections, real two-depth transmission, dense static transport and deterministic film repeats. It answers whether a device can host and sustain those workloads. It has different coverage, cameras and shading. Rank quality and performance improvements **within** each scene. Retain [the merged recipes](../../../scenes/fern_bank/README.md) and [design notes](../../../docs/ravine/loft-fern-bank.md) as reference.

### What should actually travel

| Source under `scenes/fern_bank/` | Bring into the shared path | Keep scene-local or change |
|---|---|---|
| [`settings.wgsl:8–27`](../../../scenes/fern_bank/settings.wgsl#L8), `main.loft:57–67,108–129` | Classify changes once. `Controls[0…8]` hold specimen, habitat, lens, look, key, readings, flags, detail and river. Flags are shape, light, footprint and openings. Positive footprint makes previous.z=0 a reliable cold sentinel | Lens, pan, inspector and exposure give 00. Cuticle, leaf light, key XYZ, bounce or sky give 01. Model, seed, water level, season, fill, moss fibre, waves or shoal give 11. Sample resets per exposure. Fern's shader skips leave scheduled draws in place. Use §5 triggers for actual savings. Our explicit wind leaves rest transport fixed |
| `grow.wgsl:113–125`, `banks.wgsl:91–97`, `main.loft:114–128` | Rocks → ledges → root sites → mesh and flora. Share the exact support in §2, separate random streams for occupation and color, and stable nested root ranks. Import `stdlib/domains/{bedded_rock,rock_bridge}.wgsl` anchor/evaluation pairs for compatible patches | Ravine owns the lip, arch sightline and bamboo. V7 owns grade, root flare, shrine and conifer ecology. A bridge UV is meaningful only on the same submitted topology. Fern's measured 0.00073 mm centre height error is a reference. Measure it again for new meshes |
| [`packed.wgsl:1–31`](../../../scenes/fern_bank/packed.wgsl) | Promote pack/unpack to the binding-free `packed_vertex` module for distant, irregular patches. Keep roots and near charts precise. Round-trip all tag high bits and UV axes | Never quantize the full world about zero. R's floor reaches z=−19 m, v7's bed reaches −20 m. Use a fixed local origin per patch and reject overflow before unsigned conversion |
| `surface.wgsl:1–26,102`, `site.wgsl` | Reuse `stdlib/materials/{karst,stream_sand,tree_bark}.wgsl` donor math, `noise/bcc_field`, `lighting/sphere_occlusion`, geometric joint masks and bounded relief self-shadow. Compare body pigment and geometric normals independently | R gets weathered bedding, cut-through fill and anchored silhouette shoots. V7 gets anisotropic wood, moss and dressed granite. Reuse dry observations only where the river already owns wet shading. No second coat or contact AO |
| `surface.wgsl` botanical imports, `banks.wgsl` | Reuse `stdlib/botany/cuticle` for vein scale and front/back leaf response. Bake selected `understory, epiphytes, maidenhair, river_bamboo, stream_orchid, ribbon_grass, washed_leaf` organs into prototypes with explicit organ budgets | R receives appropriate wet-bank species. V7 uses the same orientation and footprint math with cedar scale plumes, redwood sprays and v6's cambered sword fern. Qualify the two `understory.wgsl` paths. Never append unpriced procedural draws |
| [`view.wgsl:90–169`](../../../scenes/fern_bank/view.wgsl#L90), `surface.wgsl:37–63` | Port `key_projection`, `leaf_flux` and `sun_path` logic. Front depth and transmissive flux, second occluder, slope-aware sampling and separate direct/transmitted channels. Price the pair of extra draws | Fern's 22.8 m span gives 7.42 mm texels. Use the actual local span and range in §4. Test black flux for opaque casters, empty rays and a second intervening leaf |
| `field.wgsl:5–12`, [`transport.wgsl:23–55`](../../../scenes/fern_bank/transport.wgsl#L23), `openings.wgsl` | Reuse area quadrature and `stdlib/lighting/{directional_irradiance,ravine_canopy}`. Fern has 80×48×80 cells at .24 m and 40×24×40 probes with 48 directions twice, **3,686,400** queries. Use `glossy_irradiance` as a comparison for wet stone | Do not port wall, bar, passage, reflected, crown and glade light gains. They overlap the broad probe solution. Test §4's finite sand donor and a blocked control. For an isolated Fern SH ablation turn off `openings` as well as `directionality` |
| [`view.wgsl:21–89`](../../../scenes/fern_bank/view.wgsl#L21), `surface.wgsl:88–93,634–645`, `water.wgsl:25–35,61–63,150` | Share paired ray and sample offsets, horizon-aware crop, mirror reprojection, residual tests, range rejection and stale-color rejection at empty depth. Use `textureDimensions` per target | Fern uses `.006/(1.0001−z)` and assumes a view-sized mirror in `uv_pixel`. Neither assumption survives §4. Keep `half_sky`, `apparent_eye`, `pool`, `shaft`, `swim`, fish and immersed optics in the benchmark |
| `water.wgsl:38–55,82`, `spray.wgsl:69–143` | Use `stdlib/domains/plunge`, `lighting/{ripple_focus,water_column}` for a common first crossing, sheet, foam and the two mist legs. Take the stronger of the 87 and 276 mm shelter estimates on diffuse fill once. Integrate `T·(1−exp(−σΔ))·S` before updating T | R uses humid reflected air and a common fall clock. V7 uses the graded interface, riffles and wick. Fern's 1+4k quarter turns, symmetric 10 ms shutter, pupil sampling and ≥.605 pixel curtain footprint belong to the film benchmark. A2 uses four successive raw frames |

**Codec audit.** Fern stores six words in `Vertex` (f32 XYZ, tag, oct normal, UV) or four packed u32. Each packed word has 20 low bits for X, Y, Z or tag. X/Y top 12 encode oct coordinates. Z/W bits 20…30 encode U/V. Their bit 31 independently carries tag bit 20/21. Repeating bit 20 once damaged the iris. Position step is 31.25 µm, representable range [−16.384,16.38396875] m per local axis. Check 19 µm per-axis round-trip tolerance and all 8,192 high-bit/UV cases. For attached objects evaluate **the decoded corners** before interpolation. The implicit chart route needs none of this packing.

### The cost of the frozen control

* `Mesh = 5,588,736×24 = 134,129,664 B`, just 88,064 B below 128 MiB. `Banks = 6,992,640×16`. This gives **12,581,376 vertex slots**, 4,193,792 triangle slots and 511 spare nonempty triangle IDs. Empty plants and degenerate tips still consume slots.
* Sum `main.loft:97–107` to get **311,024,256 B = 296.616 MiB** in 11 tables. Named targets `:75–94` add **216.375 MiB + 56 B/px** at one ray. That is **540.676 MiB** at 960×540 and **562.210 MiB** at 1280×720, excluding built-ins and allocator costs. Reprice repeated depth attachments in the expanded schedule. A separate NearZ for each additional ray adds `4(N−1)P` bytes.
* The two sun, six opening, refracted sun, bed and mirror draws precede each exposure. With N eye samples the authored pass count is `33+5N`, **38 / 78 / 198** for N=1/9/33. Full geometry submissions total `(11+N)·4,193,792` triangles, **50,325,504** at N=1. These are upper bounds on submitted slots, independent of early clipping. Do not quote them as visible triangles.
* [Neon-3's offline receipt](../wave1_neon/03_fern_bank_synergy_report.md) reports 38/38 deterministic, zero shared bytes and **seven** authored buffers at `photograph`. Record the frozen row as a diagnostic outside the six-buffer gate. If the device rejects it, record that failure. Never change the limit to admit it.

**Patch audit for Neon-13 and verification by Astra-W2-6.** The [six-file patch plan](../wave2_abi/11_fern_bank_6buf_patch.md) folds `Sample[0]` into `Controls[9]`. Neon-13's separate commit `0bce68d3` already extends the four-file list in Neon-12 §3.6 to cover **`spray.wgsl:6,49,157` and `swim.wgsl:104`** as well. It also clamps swim texture loads. Verify `open_sample` reads and writes `Counter[9]` through the sole writable alias. Use `rg` to check for stale sample references. Compare N=1 and 9 against the exact baseline. The fold is byte neutral and removes one entry from the photograph union.

**The six-buffer report still leaves a physical issue.** `source_light` has five authored buffers and `return_light` has six (`main.loft:144,159`). With group 0 these compute layouts require seven and eight. A minimal follow-on for a strict six-slot adapter is one winner-resolution dispatch after scatter. Read the two occupied words and Mesh/Banks, write one 12-byte row per fine cell (mass, tag, packed normal). Read **only** a validated winner from its bank by base offset. Do not call `vertex_at` here because its `wilderness()` reads Controls. Zero empty rows. This costs 3,686,400 B and one pass. Source then uses Controls, resolved rows and OutCells. Return adds Probes for four authored buffers. Keep this distinct from the 38-pass sample fold. Recheck every reflected stage, old integer atomics and the `settings.wgsl` / `film.wgsl` template holes independently. Never label an unmodified legacy shader hole-free.

### Existing RTX evidence, independent of this lane

The [ledger §10](../00_EXPEDITION_LEDGER.md) identifies 1280×720 on RTX 4080 Super Vulkan. I recomputed nearest-rank percentiles from the other lane's existing `out/expedition_4h_nature/rtx_baseline/` JSON arrays. The three files say f32 requested and `contended=false`. They have different sample counts and no independent reservation proof in those arrays. These are **baseline observations**, separate from the proposed tiers and the exclusive retest.

| Input file | Timed frames | Commands per frame | GPU p50 / p95 in ms |
|---|---:|---:|---:|
| `prof_ravine_rtx.json` | 60 | 10 | 0.799 / 0.810 |
| `prof_ns_rtx.json` | 60 | 10 | 0.983 / 0.992 |
| `prof_fern_rtx.json` | 30 | 38 | 24.492 / 24.637 |

Fern's mean photograph, bed, mirror and interface costs sum to **19.705 ms**, about 80.5% of 24.493 ms. This supports testing scaled mirror and filtered material bandwidth early. It does not isolate fragment cost from geometry. For R and v7 the profile stores 18 pass descriptions and only ten warm command intervals. Join timestamps to **executed** passes after triggers. Pairing with the first ten descriptions would charge botany to a skipped bake. Repeat this check when animation and camera triggers differ.

### Reproducible comparison, for the measurement wave only

1. **Lock inputs.** Preserve clean `72e1bb98` binaries/source and candidate manifests. Baseline `scenes/ravine_loft/ravine_loft.loft` and `scenes/north_shore_v7/north_shore_v7.loft` use `cam=0,1,2`, `anim=0` and R `dolly=0`, then test ±.15 m. Fern wide uses defaults `subject=5 seed=17 season_s=0 pixel_width=1 aperture_mm=0 channel=0`, **one** pinhole ray. Add the README waterline, sky-through-water and mineral-section views as targeted diagnostics. N=9/33, `--repeat open_sample..remember=N` and `pixel_width≈1/√N` are separate still tests. Record aperture and shutter. Never divide a multi-ray time by N and call it interactive.
2. **Price load and movement separately.** Future clean Mac timing template, with a distinct precreated run directory per call and explicit camera overrides appended as appropriate.

```sh
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$run/lock.json" \
  target/lab/loft profile "$entry" --precision f32 --variant det-only \
  --size 1280x720 --time 0 --loads 3 --warmup 32 --frames 120 --json "$run/profile.json"
```

   Report compilation, three device loads, first submit (`--warmup 0 --frames 1` on a fresh instance), cached camera and dirty-animation costs separately. A fixed `--time` does not animate `anim`. For pass timing emit a control that runs waves and casters every frame at the same pose. Also exercise a persistent server with `anim=i/119`, `cam=2i/119` for 120 frames, then a cut and return. Send all inputs. Do not relabel server latency as GPU time. Use a comparable exclusive reservation on each remote. No cloud provisioning is part of this spec.
3. **Search efficiently.** Validate all 54 parent roots offline and add tests for crossed child controls, including R `M5=64 PAGE_TIER=0`, v7 `PAGE_BARK=2 PAGE_ROCK=0`, `MIRROR_TIER=2 AA_TIER=0` and the converse. Start the GPU pass with the M4 hero. After the visual checkpoint compare `111`, the six single-axis neighbours `011,211,101,121,110,112`, then `000,222`. Vary children one at a time around the fastest passing row. Retest promising interactions, especially growth × shadow × mirror. Score the highest p95 of the three cameras, then load time and peak bytes for ties. Report the fastest **measured** passing plan and the best image within budget. Do not infer a global optimum from a partial sweep.
4. **Score comparable runs.** Three clean repetitions per finalist, interleaved incumbent/candidate. Record adapter/backend, driver, sizes, hashes, control p50 before/after, load, pipeline count, passes, p50/p95 GPU and per-pass timestamps, rejected frames, pressure and contention. Nearest-rank p95 of 120 samples is sorted sample 114. Use paired medians across clean runs. Exclude profiles if either lock or profiler signals contention or isolation is unknown. The ledger's 9.22 ms Ravine figure was contended. V7's 10.74 ms is historical. Neither is a new receipt.
5. **Require visual evidence.** Save lossless same-adapter repeat pairs and compare SHA-256 over RGBA, all six cameras, two fresh sessions, same jitter history and settings. Compare backends using numeric residuals and masks, reporting any hash differences. Inspect archived WebP q95 plates separately. Require the [ledger](../00_EXPEDITION_LEDGER.md) camera targets, including R cam0 luma .25–.29, warm ≥28%, emerald ≤6%, cam1 sharpness ≥.11 and cam2 black ≤6.5%. Inspect v7 bark in shade, stem continuity during motion, roof silhouette, lamp reflection and creek sparkle. A2 must reject stale sky, cut, resize, exposed background and wet trails. Compare a reset to a new phase-zero run.
6. **Keep Fern's instrument.** Run the [numerical and image checks](../../../scenes/fern_bank/verify/README.md) separately. Require 106,688 finite rows and all 240 existing bounds. Use 2 clay, 7 indirect and 16 identity plus radial metres `(256G+B)/2048` from exact PNG bytes. Fail any positive range without ID. At 1536×864, 8.4475 s, require >90% surface and >100 tag-215 pixels. Inspect 17 mirror miss/sky, 18 leaf transmission (black with leaves, sun or transmission individually disabled), 19/20 flat-interface 48.606626° TIR with zero mask errors and ≤1 sRGB code of Fresnel error, and 21 submerged light. Do not apply immersed-scene targets to dry cameras.

## 8. Wave 2 ownership and release sequence

**One writer per file.** This table reconciles [the published module contract](../wave2_abi/00_WAVE2_MASTER_ABI.md) with the [active lanes in ledger §10](../00_EXPEDITION_LEDGER.md). Prefer the live Fern assignment over the older four-file reservation. New integration paths below are proposed reservations. A lane identifier here does not authorize a merge, remote job or change in Wave 1.

### Six Astra lanes

Names in braces expand to individual paths. All stdlib filenames below end in `.wgsl`. A change to a legacy file is additive or a focused compatibility fix and requires its regression receipt.

| Sole owner | Exclusive paths under `stdlib/` unless stated | Boundary and fixture obligation |
|---|---|---|
| Astra-W2-1, `exp_w2_continuum` | `materials/{aniso_footprint,continuum_nature_pages,continuum_nature_bake,bark_observation,continuum_bark,continuum_granite,habitat_pages}` and `textures/bark_wood_study` | `aniso_*, cn_*, CN_*, wood_observe`. Sole `continuum_load`. Only granite observation enters the shared root. Add the §3 address map behind a layout specialization, defaulting to the published uniform fixture. No edits to `continuum.wgsl` |
| Astra-W2-2, `exp_w2_karst_solid` | `materials/{karst_solid_bake,habitat_bake,river_interface}` | `ks_*, KS_*`. Own the two-word solid codec, wrap, reductions and river response. Preserve existing bake entry points. Take the river change from Stage A once |
| Astra-W2-3, `exp_w2_karst_mesh` | `render/packed_vertex` and `geometry/karst_mesh_bake` | `pv_*, kmb_*`. `km_*` belongs to existing karst. Prove packed round-trip, exact anchor and bounds before substituting a chart. No edits to Fern's codec or domains |
| Astra-W2-4, `exp_w2_foliage` | `botany/{compound_foliage,rooted_sprays,trunk_relief}` | `cf_*, CF_*`. Own plume, stem, prototype and differential fixes. Keep §2 storage ABI. Take the rooted-spray delta from Stage A once |
| Astra-W2-5, `exp_w2_mirror_gi` | `render/planar_mirror` and `lighting/{canopy_bake,canopy_grid}` | `pm_*, PM_*, cg_*, CG_*`. Mirror math is binding-free. Keep published canopy bindings and defaults. Reserve **later** `lighting/nature_transport` and `render/nature_history` for the §4–5 entries in distinct roots |
| Astra-W2-6 | `tests/wave2_fixtures/check_{continuum_nature,karst_solid,karst_mesh,compound_foliage,planar_mirror_gi}.{loft,wgsl}`, `tests/wave2_fixtures/run_wave2_gate.sh` and proposed `tools/loft-verify/nature_plan.py` | Sole integrated fixtures, plan emitter, resource and replay manifest. Consume Neon-13's commit. **No duplicate Fern patch.** Generate schedules only in the keyed output tree |

### Scene, Neon and Helium lanes

* **Astra-StageA-Ravine** (`exp_stageA_ravine`) owns `scenes/ravine_loft/**`. **Astra-StageA-NS** (`exp_stageA_ns`) owns `scenes/north_shore_v7/**`. This includes each parent schedule, adapter, camera, species placement, world transforms, grade and local entry wrappers. Keep those same owners through the integration handoff. Freeze the six-camera Stage A receipt before adding Stage B to scene-local `expedition/` subdirectories. Neither scene lane authors a shared module in the integration tree.
* **Actual overlap to resolve.** At inspection `exp_stageA_ns` also contained diffs in `stdlib/botany/rooted_sprays.wgsl` (including `rs_grid` and sword/cedar changes) and `stdlib/materials/river_interface.wgsl` (wet shelf and caustics). Preserve that candidate and its measurements intact. Split the proposed file deltas by path for W2-4 and W2-2 respectively. Those owners reconcile against their shared base, retain a single implementation and deliver the only shared-file commits. Land the NS scene-only delta with those dependencies. Never combine both versions of either file by bulk cherry-pick. Repeat **both** scenes after shared changes.
* **Neon-13** (`exp_fern_6buf`) exclusively owns `scenes/fern_bank/{main.loft,settings.wgsl,view.wgsl,water.wgsl,spray.wgsl,swim.wgsl}`. Reserve `transport.wgsl` for that same owner only if the separate strict-layout experiment proceeds. The frozen control remains the clean merge commit. All other Fern sources and `verify/` are read-only.
* **Neon-12** owns `wave2_abi/00_WAVE2_MASTER_ABI.md` and any freeze amendment. The ledger's older `00_ABI_CONTRACT.md` pointer must not start a second ABI. **Neon-5** serializes the ledger. Neon-10 and Helium-40 submit deltas in their own receipts. **Neon-4** owns `audits/w2_challenger.md` and issues a pass or failure with the offending path. **Neon-1/2/3** own camera reviews R / v7 / Fern respectively. **Neon-6/7/8** review wood / gorge / shore against their existing specs and send defects to the respective file owner. **Neon-9** owns `out/expedition_4h_nature/swarm_render_manager.py` and **Neon-11** owns the sibling `gcp_modal_swarm_fork.py`. Only one dispatcher may hold a device reservation.
* **Review space.** For every other artifact use one `audits/w2/<lane>.md` per reviewer and `out/expedition_4h_nature/w2/<lane>/<plan-digest>/<run-id>/` for raw data, including generated schedules and captures. No shared output filenames or JSON under `agent_notes/`. A review lane owns no production code. Reviewers identify exact module, failing case, expected value, observed value and receipt. H20 coordinates the existing auditor. W2-6 alone changes the fixture gate.

| Helium reviewer IDs, one independent receipt each | Evidence assigned in ID order |
|---|---|
| H01–04 | Plan validation and mixed children · command/trigger counts · byte and binding limits · repeatability and history invalidation |
| H05–10 | Bark metric and seam · Continuum codec and mineral mips · growth prefixes and tags · support and water domains · mesh topology and anchors · SH, peel and temporal sampling |
| H11–15 | V7 forks and collars · v7 stems and creek · R cam1 relief and contact · R gap and soffit · v6 feature comparison |
| H16–20 | Backend isolation and receipts · parent/child tier deltas · habitat stability · unported Ravine controls · combined QA summary |
| H21–30 | Fern transport · packed IDs · shadow leakage · bounds-tree oracle · anisotropy · mirror reprojection · M5 gradient · stem area · AA motion · compatibility manifest |
| H31–41 when active | Baseline lock · device accounting · reference masks · parser order · material compatibility · six-buffer audit · NS Stage A · R Stage A · Fern visual transfer · ledger reconciliation · RTX pass timings |

### Gates that prevent drift

1. **Freeze the contracts together.** The Wave 2 fixture ABI is the authority for public function names, struct fields, `KarstVoxel` and declared module owners. The unified graph requires extra addressing and independent child overrides beyond the fixture. Emit defaults for absent children at plan resolution. Forbid accidental use of the uniform `slot*Chain` reader on the integrated bank. Test first and last row of every mip with all donor labels distinct. Material, mesh and optics recipes each publish their own digest.
2. **Reconcile topology explicitly.** [Astra-1](01_gpu_sdf_karst_mesh_baker.md) prices welded patches at 150,112 / 501,152 / 2,004,608 triangles. Those exceed the requested totals by 112 / 1,152 / 4,608. Retain the exact allocation in §2 as the comparison control. For a promoted patch choose the integer remainder in regular pairs before generating draw ranges. A cube-sphere at resolution r spends `6r²` pairs and a 96×64 bridge spends 6,144. Debit the replaced family and rebalance the floor or wall charts. Require a new support, seam, actual pitch and byte receipt. Never truncate a fan. If a packed stage would need a fifth authored buffer, decode into Rest in a separate load pass and reprice it.
3. **Verify before combining.** Integrate the six module lanes by explicit path lists in a clean Cambium checkout of `72e1bb98`. Include additions and renames in a pairwise intersection check and reject any path with two writers. Keep edits already in the primary checkout, especially `crates/loft-passes/src/{cache,lib}.rs`, outside the expedition diff. Preserve evidence before safe worktree removal. The [baseline audit](../audits/g1_1_offline_baseline_lock.md) failed its root cleanliness and Fern checks. Do not reclassify it as a pass.
4. **Run one combined offline gate** over the five fixtures, candidate Fern and [ten compatibility scenes](../wave1_helium/30_compat_regression_manifest.md), then the generated roots. Require all selected entries to link with matching strides, overrides and pass counts. Check `wgsl-check --forbid-holes` for every new root, `check --offline --json --precision f32`, exact limits in §5, plus the separate legacy audit in §7. Publish the transitive nonblank LOC union including generated schedules against the ledger's 4,065 target. Neither shader imports nor generated text disappear from that count. Flag any overrun. Only the memory ceiling was lifted.
5. **Stage the visual gate.** Respect [the challenger sequence](../wave1_neon/04_challenger_beat1_verdict.md) and [Astra-6's pixel audit](06_code_math_forensics_audit.md). Baselines, a one-factor material probe and an isolated hero geometry proof precede combined promotion. Compare the six Stage A cameras before Stage B. Require world-space support error ≤.10 mm before burial, zero nonfinite values, zero rank overflows, identical replay, no silhouette holes and visible improvement on the intended crop. Record timing deltas for each promoted feature. Keep M4 certification independent of RTX availability. A failed profile or an unsigned gate stays visible.

**Exit receipt.** One manifest per scene and adapter records the exact baseline and candidate commits, resolved parents and children, source and recipe digests, target sizes, pass order and triggers, submitted and surviving triangles, storage and byte maxima, load and warm distributions, camera and motion hashes, image verdict, contention and any rejected plan. A reproducible choice of device settings is the deliverable of the measurement wave.
