# A rooted growth mesh for Ravine and North Shore

**Astra-W1-2 · Wave 1 architecture · 2026-12-29 · source anchor `72e1bb98`**
**Decision for Wave 2.** Bake the skeleton, the plant shapes and their placements once. Spend storage once per distinct shape and raster work per occurrence. Put the branch sockets, chart addressing, growth equations and packing in `stdlib/botany/growth_mesh_bake.wgsl`. Keep survival, light corridors, species mix and camera framing in the two scenes. Reuse the merged species evaluators with their own topology. A single public baker does not require a single leaf formula.

[Evidence](#1-find-the-defect-on-the-actual-triangles) · [Source audit](#2-what-to-share-and-what-to-preserve) · [ABI](#3-abi-to-freeze) · [Welds](#4-a-true-wood-junction) · [Species](#5-shapes-with-a-measurable-outline) · [Placement and coverage](#6-support-placement-motion-and-optical-handoff) · [Budgets](#7-exact-manifests-allocations-and-timing-limits) · [CPU gates](#8-wave-2-cpu-falsification-plan)

At **Tier 1 High** the proposed replacement submits **797,944 / 835,508 eye triangles** in Ravine / North Shore, with **3,580,608 / 2,804,424 bytes** of plant tables including poses, headers, dead slots and roots. The work is two load passes replacing one. The design predicts 19/19 deterministic passes, zero WGSL holes, **0 B workgroup storage**, **0 LOC in `crates/`** if the other passes stay fixed. The sums below are exact slot counts. Survival, visible coverage, timing and offline validation are tests still to run. No GPU work or code changes were made for this study.

## 1. Find the defect on the actual triangles

Paths below use [R](../../../scenes/ravine_loft/), [N](../../../scenes/north_shore_v7/), [F](../../../scenes/fern_bank/) and [B](../../../stdlib/botany/). The [4C audit](../../2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md) and existing [R cam1](../../../out/astra_4h_ravine_ns/final_renders/ravine_loft_cam1.png) and [N cam2](../../../out/astra_4h_ravine_ns/final_renders/ns_v7_cam2.png) frames are the visual controls. The analysis uses 1280 × 720, upper-left pixel origin, zero dolly.

| Existing contract | R | N |
|---|---:|---:|
| First world-space quad count | 9,284 | 26,498 |
| Stored quads × 4 corners | 18,442 × 4 | 31,698 × 4 |
| 32 B rows / 48 B placements | 73,768 / 4,912 | 126,792 / 10,500 |
| Allocation in bytes | 2,596,352 | 4,561,344 |
| Current grow groups × 64 | 289, one quad/lane | 1,982, one corner/lane |
| Eye / sun vertex invocations | 2,301,144 / 1,278,168 | 2,432,796 / 1,943,868 |
| Eye-only moss quads | 170,496 | 81,488 |

See [R schedule](../../../scenes/ravine_loft/ravine_loft.loft#L28), [R addressing](../../../scenes/ravine_loft/ravine_botany.wgsl#L120), [N schedule](../../../scenes/north_shore_v7/north_shore_v7.loft#L28) and [N vertex pull](../../../scenes/north_shore_v7/world_passes.wgsl#L549). Both already bake opaque, instanced 3D plants. R6's endpoint-only collapse in [Loft flora](../../../docs/ravine/loft-flora.md) is an excellent negative test but a stale explanation for these two frames.

### Ravine cam1 misses a whole chart interval

[R placement](../../../scenes/ravine_loft/understory.wgsl#L32) spends 2,048 × 45 + 1,152 × 68 quads on leafy shoots and feathers. Each placement picks one of six variants. All four trials for one tuft use the same chart. The score `H(1.34−H)+.29 rim+.38 S(.05,.21,y)` uses the cam0 eye and can accept bare rock. Enumerating the integer branches at `1712 ≤ i < 4912` gives 388, 91, 571, 68 and 91 placements on chart IDs 5, 6, 7, 8 and 9. Chart 6 is rock **1**. Its 91 candidates' sets all use `u=fract(−.07+.36ξ)`, hence `u ∈ [0,.29] ∪ [.93,1)`. Chart 7 gets the special upper shelf only up to `v=.460`, the ordinary route up to `.37`. Increasing the number of trials in those windows cannot grow the missing foreground.

I checked this with a small in-memory CPU ray probe. I evaluated [`boulder` and `stratum`](../../../scenes/ravine_loft/ravine_gorge.wgsl#L139) on the nine rock grids for IDs 5–13, split along 00→11, kept the nearest positive-depth, above-water hit, and interpolated unwrapped UV. The probe used double geometry with rounded float hash operations, no plants, terrain, water or postprocess. These are approximate **support hypotheses** to retest on final Rest. The probe cannot establish a frontmost GPU ID.

| Pixel ray (x,y) | Chart | u,v | Forward depth m | Consequence |
|---|---:|---|---:|---|
| 152,300 | 7 | .980,.576 | 1.65 | Left smear is below the planted belt |
| 268,393 | 7 | .960,.626 | 1.85 | Cross the longitude seam deliberately |
| 268,506 | 6 | .802,.242 | 1.43 | Nearest crest is outside all current U ranges |
| 422,622 | 6 | .874,.264 | 1.10 | The foreground face needs a short pile |
| 500,460 | 8 | .017,.312 | 2.27 | Continue onto the next step |
| 645,300 | 9 | .091,.328 | 4.17 | Keep a smaller distant colony |

From [`rav_camera`](../../../scenes/ravine_loft/ravine_common.wgsl#L122), eye `(.68,.92,2.05)`, aim `(−1.28,.42,−1.85)`, `f=360/tan(21.5°)=913.913` px. At 1.10 m a transverse 12 mm shoot spans 9.97 px. No amount of surface sharpening creates its parallax. The rock crease and waterline sliver still need separate substrate and water checks.

### North Shore cam2 has two independent failure modes

* [`spray`](../../../scenes/north_shore_v7/planting.wgsl#L92) enlarges cedar scales by 1.74 along and 2.52 across their chord, and redwood paddles by 1.36. [`rs_cedar_spray`](../../../stdlib/botany/rooted_sprays.wgsl#L230) spends 37 quads on nine stem cells plus four straight one-quad arms with six `rs_diamond` scales apiece. `rs_bough` spends 25 on nine stem cells and eight `rs_fold` blades. A silhouette with only one interior width station remains angular under magnification.
* [`sword`, `salal`, `alder`](../../../scenes/north_shore_v7/planting.wgsl#L160) already have some curvature. A hero sword uses `8×3+24×2×3=168` cells, a bank frond `4×3+12×2=36`. Near bank placements still select the latter topology. Salal samples 2×3 using a kernel whose normal step is 1/2. Alder reuses the salal shape on 2×4. Their stems and leaves need different fixes. The [parallel projection check](06_code_math_forensics_audit.md) matches the overhead diamonds to fork 16, redwood 3481 at about 89 px and cedar 2409/2410 at about 52 px. Confirm their frontmost IDs in the CPU raster. A cedar lateral also shares the old leaf tag, so an organ-wide discard could remove its support.
* From [`camera`](../../../scenes/north_shore_v7/site_common.wgsl#L50), eye `(−.80,1.68,−.56)`, aim `(−.72,1.07,−9.6)`, `f=808.573` px. A 1 m sword ends at `r=.0044×.06=.000264` m. At `z=2` m its circular diameter is only **.2135 px**. More longitudinal tessellation alone leaves a dotted line. A genuine detached graft also breaks a stem. Test rest attachment and screen coverage separately.

## 2. What to share and what to preserve

[Vegetation sections 2–6](../../../docs/ravine/vegetation.md) motivates attached nodes, rest-space bark, separate support and incident normals, anatomy and two-sided transmission. The captured host growth graph is unknown. The following topology, socket generalization, memory plan and numerical gates are proposals for Loft.

| Existing source | Reuse in the baker | Change or keep outside |
|---|---|---|
| [rooted_sprays](../../../stdlib/botany/rooted_sprays.wgsl) lines 1–45, 70–172, 252–316 | `rs_unit/side`, oct packing, hashed variation, loaded fern spine, sampled chords, bark fibers, moss field | Keep old `FloraVertex`, organ tags and entry points valid for other users. Replace four-corners-per-quad storage here. Avoid copying special crown seed ranges into generic growth. |
| [gorge_flora](../../../stdlib/botany/gorge_flora.wgsl#L592) | Separate front/back irradiance, sun visibility, support axis and metric footprint | The eight legacy cutout codes, later Flora organ codes and F material codes are three different namespaces. No alpha cutout for the new silhouettes. |
| [cambered_leaves](../../../stdlib/botany/cambered_leaves.wgsl), [PNW prototypes](../../../stdlib/botany/pnw_prototypes.wgsl#L7) | Gravity-loaded rachis, side-specific pinnae, moving midrib, cedar arm and alder joint equations | Replace analytic off-chord roots and undulating widths undersampled at thirds. The old 3-column alder *cell* grid skips the midrib. Old cedar scales still use a diagonal. |
| [pipe_model](../../../stdlib/botany/pipe_model.wgsl), [branch_weld](../../../stdlib/botany/branch_weld.wgsl) | Reverse load traversal, shortest-arc seam transport, cubic collar and tangent slide | Extract pure math. `size_pipes` has its own bindings and exponent hole. `colonization.wgsl` owns workgroup arrays and holes. Neither compute root belongs in this import graph. |
| [trunk_relief](../../../stdlib/botany/trunk_relief.wgsl), [forest_litter](../../../stdlib/botany/forest_litter.wgsl), [micro_sprigs](../../../stdlib/botany/micro_sprigs.wgsl) | Wrapped basal fluting, 6–22 mm moss, phyllotaxis, stratified sampling, lodged debris | Keep sub-ring frequencies in filtered bark. The 24-vertex generic sprig and six diamond leaves per old shoot are insufficient on the lip. |

**All nine merged modules.** Costs below are unindexed submitted triangle-list vertices per source call range. Eight files generate geometry. `cuticle` is a material. F's [grow](../../../scenes/fern_bank/grow.wgsl#L113), [fringe](../../../scenes/fern_bank/fringe.wgsl#L9), [riparian](../../../scenes/fern_bank/riparian.wgsl#L63) and [schedule](../../../scenes/fern_bank/main.loft#L96) evaluate these into tables under refresh controls. The functions alone do not imply zero storage or an `on load` schedule.

| Source | Transfer into R or N | Exact topology or hazard |
|---|---|---|
| [fan_palm](../../../stdlib/botany/fan_palm.wgsl#L162) | R soil-rooted **pinnate** tree, rolled leaflets, spent skirt, ten true sockets | `4704+10(768+50×72)=48384`. `fp_trunk` uses an unscaled frond for the lid while `palm_vertex` multiplies stalk span by `crown`. Set `crown=1`. Vary height, lean and pose. Route signed kind −1 before conversion. |
| [epiphytes](../../../stdlib/botany/epiphytes.wgsl#L74) | R family 0 bird's-nest Asplenium, 1 peltate taro, 2 true pleated fan | Each 3,456. Twelve 4×12 straps with asymmetric tears, six 192-triangle shields with 8→16→32 sectors, or three petioles each carrying 14 split pleats. Preserve hub `(.5,.296)` and `.782` projection. No rectangular resampling of the shield. |
| [maidenhair](../../../stdlib/botany/maidenhair.wgsl#L61) | R hanging fans, black wiry rachides and ten-interval scalloped margins | `8[144+3(72+4×66)]=9216`. A triangular ring's opposite attachment is an edge midpoint at −.5 radius. Preserve fan indices and the short petiolule. |
| [river_bamboo](../../../stdlib/botany/river_bamboo.wgsl#L56) | R clumped canes with raised joints, two torn sheaths, six forked sprays | `5760+60+768+6×1206=13824`. Keep seven station values per internode and duplicate UV resets. Outside culms lean farther. |
| [stream_orchid](../../../stdlib/botany/stream_orchid.wgsl#L189) | R damp fissures, small flowers with real lips and closed buds | `144+5×216+480+4×1176+2×252=6912`. Pedicels start on integer rings of a 16-span scape. Bulb and stem use source kind 1, distinct from petals. |
| [understory](../../../stdlib/botany/understory.wgsl#L99) | R and N use sampled-edge attachment, auricle, coiled young tip, stars and all bryophyte forms | Full crown `12×(672+47×96)=62208`. F short crown reserves `8×3024` but uses `8×2928`. Use the shared sword grids below. Bryophytes cost 252 with thresholds .77 and .962, stars 192. |
| [cuticle](../../../stdlib/botany/cuticle.wgsl#L208) | Fragment-only tissue slopes, filtered ribs, lesions, droplets and separate film | Accepts source kinds 0,4,6,7,8. Its BCC field and vein routines take a footprint. No screen derivatives in compute. |
| [washed_leaf](../../../stdlib/botany/washed_leaf.wgsl#L46) | Lodged R and N litter with petiole, rolled edges, cuts and tissue in agreement | `4×16×6=384`. Tone is a geometry input. Preserve the uncut UV and same wet bit. Moving floaters remain with water. |
| [ribbon_grass](../../../stdlib/botany/ribbon_grass.wgsl#L61) | R submerged narrow and broad morphs | `24×2×16×6=8×6×16×6=4608`. Keep 16 unit-chord steps, caller-assigned morph and water path. This bake freezes the reference current. |

Do not transplant F's coordinate cube or its transport indexing. [F section 1.1](../../../docs/ravine/loft-fern-bank.md) bounds positions to [−16.384,16.38396875] m and leaves 511 triangle addresses. R reaches z=−19 and N z=−20. The new tables replace the two current plant tables. They are independent of F's 22-bit coverage stream.

## 3. ABI to freeze

**One selector, three numeric plans.** Append `param botany_tier: u = 1 in 0..2` after existing parameters so the `loft_params` indices for anim, cam and dolly stay put. Use `use wgsl "ravine_loft.wgsl" as s override { BOTANY_TIER: botany_tier }` or the N root `"world_passes.wgsl"`. This is a stage-0 choice via `--set` and reload. The WGSL override is not a WGSL `const`. Select a row in functions. Never change allocation with a live slider. For every triplet `(a,b,c)` in section 7, select `if botany_tier == 0 { a } else { if botany_tier == 1 { b } else { c } }` in the Loft stage-0 count expressions. Generate the schedule literals and WGSL run offsets from the same checked manifest in Wave 2. There is no host mesh builder.

**Load contract.** In Loft the trigger belongs on the pass. `det: true` is a check result. Use the ordinary deterministic pass class. Here is the T1 R specialization, with all counts in rows, workgroups or submitted vertices as appropriate. Replace the old `grow_flora` and use `PlantInst` for N's table name. Insert immediately after `rest_sites`. The rest of the existing draw inputs stay in place.

```loft
struct GrowthRow { x:f, y:f, z:f, tag:u, oct:u, uv:u }
struct GrowthPose { origin:v4, along:v4, up:v4 }

# Inside schedule Main
table(Flora, row: GrowthRow, capacity: 133956)
table(Instances, row: GrowthPose, capacity: 7618)
pass grow_flora on load reads [Rest] writes [Flora as FloraWrite] {
  dispatch(s::grow_flora, 1827)
}
pass place_flora on load reads [Rest, Flora as FloraRead] writes [Instances as InstWrite] {
  dispatch(s::place_flora, 120)
}
pass shadow_botany reads [Flora as FloraRead, Instances as InstRead] writes [SunShadow] {
  draw(s::leaf_shadow_vs, s::depth_fs, vertices: 1582824, cull: none, blend: opaque)
}
pass botany_pass reads [FrameUniform, Flora as FloraRead, Instances as InstRead, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
  draw(s::leaf_vs, s::leaf_fs, vertices: 2393832, cull: none, blend: opaque)
}
```

In the N specialization substitute `PlantInst` for `Instances` at **all** use sites. The two draw snippets replace the corresponding draws **at their current positions**, after terrain shadow and sky respectively. N keeps `leaf_shadow_fs`. Add `Flora as FloraRead` to N's `shadow_terrain` and `terrain_pass` reads for trunk socket masks. Keep `Rest` at group 3 binding 1. The aliases are sparse when only one table is used, in particular `InstWrite` stays at group 2 binding 1 in `place_flora`. Retain the existing frame and parameter bindings. Both the import override and extents are evaluated at stage 0 in [authored_compute](../../../crates/loft-passes/src/authored_compute.rs#L384). R's `inject` still uses `Rest`, Pigment, Relief and Linear. N's `inject` must follow `place_flora`. See [multi-entry precedent](../../../scenes/smoke_use_wgsl.loft) and [six-scalar row precedent](../../../scenes/fern_bank/main.loft#L67).

**Proposed WGSL declarations** (declare globals once in each scene root, replace existing bank declarations, include `growth_mesh_bake.wgsl` once). The first two structs are the only persistent plant records. Use the field spelling `tag` in Loft and WGSL. `meta` is reserved by WGSL. The rest are values in functions.

```wgsl
override BOTANY_TIER: u32 = 1u;
struct GrowthRow { x:f32, y:f32, z:f32, tag:u32, oct:u32, uv:u32 }
struct GrowthPose { origin:vec4f, along:vec4f, up:vec4f }
struct GrowthRun { base:vec3u, stride:vec2u, count:vec2u, form:u32 }
struct GrowthSite { p:vec3f, h:f32, n:vec3f, area:f32 }
struct GrowthHit { p:vec3f, n:vec3f, uv:vec2f, support:vec3f, tag:u32, key:u32 }
@group(1) @binding(0) var<storage,read> FloraRead:array<GrowthRow>;
@group(1) @binding(1) var<storage,read> InstRead:array<GrowthPose>;
@group(2) @binding(0) var<storage,read_write> FloraWrite:array<GrowthRow>;
@group(2) @binding(1) var<storage,read_write> InstWrite:array<GrowthPose>;
@group(3) @binding(1) var Rest:texture_2d<f32>;
```

* `GrowthRow` has offsets 0,4,8,12,16,20 and stride 24. A `vec3f` member would round stride up to 32. Store f32 local metres or world metres for unique pieces. `oct=rs_oct_pack(n)`, `uv=pack2x16unorm(uv)`. Preflight charts for range. Use `round(255×saturate(x))` for bytes. `tag = material | (age8<<8) | (tone8<<16) | (aux8<<24)`. `material=0` is empty. No legacy key XOR. No packed as-float tags.
* **Material map** uses `1+k` for F kinds `k=0…23`. 0/1/2/3 are fern, stalk, moss and capsule. 4/5 are broad blade and bloom. 6/7/8/9 are nest, shield, palm and petiole. 10/11 are fan and black stalk, 12…16 orchid, 17/18 ribbon, 19…21 bamboo, 22/23 lodged dry/wet litter. Map negative palm timber to material 25. Materials 26…36 are respectively scaffold bark, cedar scale, redwood blade, salal, alder, vine blade, green tube, woody tube, cushion, deadfall and needle. Sword uses 1. Spent tissue keeps its organ with an older age. Each triangle has one material. In the vertex stage unpack age and tone to **interpolants** where the source varies them. The key and material are flat. Use locations 0…5 for `p:vec3f, n:vec3f, uv:vec2f, support:vec3f, traits:vec3f, id:vec2u`. The last pair is `@interpolate(flat)` with (material,key), traits is (age,tone,aux)/255, and position is the builtin. Keep the light and shadow inputs in physical space.
* Reserve 32/33 for the new green and woody four-sided N axes, including rachides, canes, arms and petioles. For these, `aux8=round(16384 r)` for local radius `0 < r ≤ 255/16384` m, minimum code 1. Larger structural tubes use 0 and true geometry. Store the true radial normal for lighting. Recover center from the two opposite points for coverage. On 26, age8 holds `Rbase/1 m`, tone8 holds `r/Rbase`, aux8 holds collar weight. For microgrowth aux8 is axial tip fraction. Otherwise 0. Use 35/36 on the old deadfall/needle, 2/6 on the old flower stem/petal, 33 with aux zero on the rigid leader. R crown laminae and vine blades use 5 and 31. R custom stalks use 2. Pile uses 3. Preserve the upstream star's separate stem and phyllid kinds. Wood UV is unwrapped per face, `(u, arc_m/32)` with a duplicated 0/1 seam and arc less than 32 m. Palm timber retains its own UV.
* `GrowthPose` stride 48, offsets 0/16/32. `origin=(A,scale)`, `along=(X,κ)`, `up=(Y,firstStoredRow)`. Use `M=[X,Y,X×Y]` right handed, orthonormal. Scale is uniform and strictly positive for active rows. Zero means rejected, with all other lanes zero. World pieces use identity and `κ=0`. Integers in `up.w` are exact below 2²⁴. Existing N donor math uses `origin` and `along.xyz`. `GrowthHit.support` is the pose's transformed reference support for surface plants, the parent axis for suspended shoots and the geometric normal for world wood. For a wall variant with a tilted reference normal reconstruct that normal from the variant number. Replacing the old inherited scalar wind is deliberate, see section 6.
* `GrowthRun` is compile-time plan data. `base=(firstStoredRow,firstPose,firstDrawVertex)`, `stride=(V,D)`, `count=(K,P)` in section 7. Form is a closed enum encoded as u32, using the **one-based row order in that scene's manifest**, including zero-count rows. Bind no run buffer. `GrowthSite` carries support point, habitat H, outward unit normal and triangle area in m². `GrowthHit` is a physical world value before coverage adjustment. Clip rejected triangles in both VS entries with `(2,2,2,1)` before any vertex access through a dead pose. Return a zero `GrowthHit` on rejection, test its low tag byte in each VS wrapper and return finite zero varyings there.

**Function signatures** below are interface notation. Supply bodies before compilation. Keep the species switch thin. Each case calls one typed sampler. The generic functions need no scene names, camera IDs or new Rust types.

```wgsl
// growth_mesh_bake.wgsl
fn gb_site(a:vec4f,b:vec4f,c:vec4f,na:vec3f,nb:vec3f,nc:vec3f,w:vec3f) -> GrowthSite
fn gb_pack(v:UnderstoryVertex,material:u32,aux:u32) -> GrowthRow
fn gb_grid(i:u32,cols:u32,reverse:bool) -> u32
fn gb_source(j:u32,cols:u32,rows:u32,reverse:bool) -> u32
fn gb_blade(b:RsBlade,shape:vec4f,key:u32,ij:vec2u,rows:u32) -> RsPoint
fn gb_sword(j:u32,key:u32,pairs:u32,rows:u32) -> GrowthRow
fn gb_cedar(j:u32,key:u32,counts:vec4u) -> GrowthRow
fn gb_cane(j:u32,key:u32,leaves:u32,rows:u32,material:u32) -> GrowthRow
fn gb_trailer(j:u32,key:u32) -> GrowthRow
fn gb_collar(foot:vec3f,end:vec3f,slide:vec3f,exit:vec3f,t:f32) -> vec3f
fn gb_pose(v:GrowthRow,q:GrowthPose,key:u32,time:f32) -> GrowthHit
// Scene adapter in the assembled WGSL root
fn growth_run(form:u32) -> GrowthRun
fn growth_tree(tree:u32,first:u32)
fn growth_sample(form:u32,variant:u32,j:u32) -> GrowthRow
fn growth_place(run:GrowthRun,ordinal:u32) -> GrowthPose
fn growth_pull(i:u32,time:f32) -> GrowthHit
@compute @workgroup_size(64) fn grow_flora(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32)
@compute @workgroup_size(64) fn place_flora(@builtin(global_invocation_id) id:vec3u)
```

Keep the pure shared core binding-free. `growth_tree` owns scene reads and stores, and calls the shared pipe, frame and collar math. `growth_sample` and `growth_place` supply site and form arguments. Intermediate helpers remain private. `gb_pack` takes an already classified material, ignores `v.kind` for packing and copies numeric fields. Adapt `PalmVertex` and `MaidenhairVertex` member-wise, synthesize ribbon kind, classify at the boundary. Import `rooted_sprays` and `understory`, then required species, `bcc_field` and `epiphytes` before `cuticle`, then `washed_leaf`. Use explicit stdlib paths for the two different `understory.wgsl` files. Keep R-only entry roots out of N. N still needs the `epiphytes` dependency of `cuticle` for litter. Compact unreachable functions per entry. Preserve standalone consumer roots and the old `rs_*` API.

### Ownership and address proof

For each run accumulate `base += (K V, P, P D)`, starting at zero. Skip zero-count runs before division. The final base is `(U,I,E)`. The sun prefix `S` ends before Cushion. The first run is Wood with `T` trees and `W=T Vwood` rows.

1. `grow_flora` dispatches `T+ceil((U−W)/64)` groups. For `g.x<T` only lane 0 calls `growth_tree(g.x,g.x*Vwood)` and that group returns. The lane writes its entire disjoint range, parents before children. Re-read only its own earlier `FloraWrite` stores, in program order. For other groups `a=W+64(g.x−T)+lane`. Return if `a≥U`. Find the unique half-open stored range containing a, `(variant,j)=divmod(a−base.x,V)`. Write exactly `FloraWrite[a]=growth_sample(form,variant,j)`. No dynamic allocation, atomics, shared counters, subgroups, barriers, recursion, hole templates or cross-lane reads. Bound tree scratch to six axes and scalar station temporaries. Private arrays can spill even with zero workgroup bytes. Time this serial tree part separately if the load target misses.
2. `place_flora` dispatches `ceil(I/64)` groups. Return for `id.x≥I`. Find the pose range, call `growth_place` and write exactly one row. Read immutable Rest and the completed Flora bank. Grafts can read actual rings, and microshoots can read a cushion. Never read a pose another invocation is writing. Reconstruct a shared parent placement by the same pure function and seed.
3. `growth_pull` locates the draw range via static end comparisons, `(j,iLocal)=divmod(i−base.z,D)`, pose `base.y+j`, row `u32(up.w)+localAddress(iLocal)`. Never scan all placements. For baked per-component omissions set all their rows empty and use a single per-triangle empty decision. Recompute the pose key from form and j. For each component derive the tissue key by hashing that pose key with its component index. All three vertices agree. Zero tag before salting. Passes use the same order, matrix, time and skip masks. Actual work is slot count even for rejected plants. No index buffer, indirect count, per-frame compute or camera-dependent topology.
4. A rectangular chart `G(c,r)` stores `(c+1)(r+1)` rows and draws `6cr` references. For `q=i/6` use `k=[0,1,2,0,2,3][i%6]`, reverse by replacing `i%6` with `5−i%6` if needed. Offset `(q/c+[0,0,1,1][k])(c+1)+q%c+[0,1,1,0][k]`. For the inverse `gb_source`, `x=j%(c+1), y=j/(c+1)`, `a=min(x,c−1), b=min(y,r−1)`. Return `6(bc+a)+[0,1,5,2][(x−a)+2(y−b)]`, again reversing only the residue. Every duplicated chart corner must agree at rest. Split charts at UV/material changes. A native list `L(n)` stores and draws n with identity mapping. A retained old quad `Q` stores 4 and draws 6 with the same k. Concatenation sums both counts. No quad decoder ever touches a native triangle fan.

## 4. A true wood junction

[`branch_surface`](../../../stdlib/botany/branch_weld.wgsl#L40) starts a lateral at .975 times the **analytic** parent radius. Halfway across an inscribed eight-sided face the actual skin is `R cos(π/8)=.923880R`. At `R=100 mm` the nominally buried point can sit **5.11 mm outside** the face. Even a deeper overlap leaves an internal wall. Generalize [the palm's missing socket quad](../../../stdlib/botany/fan_palm.wgsl#L162) to a loop of any supported even valence.

### 4.1 Discrete tree and storage

Let `t=BOTANY_TIER`, `d=t+1`, collar spans `C=t+2`. Use the first 3/4/6 axes in this parent-first list. A primary continuation is the same tube. A new axis means a real side fork.

| Axis | Parent | Order | Sides m | Spans B, including collar | Cut band on parent, zero-based |
|---:|---:|---:|---:|---:|---|
| 0 | external | 0 | 8+2t | C+Ld | L=13 R, 10 N |
| 1 | 0 | 1 | 6+2t | C+5d | C+7d R, C+5d N |
| 2 | 1 | 2 | 4+2t | C+4d | C+2d |
| 3 | 0 | 1 | 4+2t | C+4d | C+3d |
| 4 | 2 | 3 | 6 | C+3d | C+2d |
| 5 | 3 | 2 | 6 | C+3d | C+2d |

Per tree store a heel center then, per axis, **one header, `G(m,B)`, one tip center**. Draw a heel fan of `3m₀` references then per axis `6mB+3m`. Heel is clipped on N where the trunk is open. In each header xyz holds the throat center, `tag` holds up to two u16 socket masks in child order, `oct` the exterior trunk mask on axis 0, `uv` the wood seed. Use the axis-0 seed word as valid bit 31 and a low 31-bit seed, with a zero word for invalid. A mask is `(1<<15) | (width<<12) | (band<<7) | column` with ranges 1…7, 0…31, 0…127. Only **start bands** are encoded, max 25 here. Zero means absent. Ineligible trees have a zero header and zero rows, their poses rejected and their host faces intact. No header enters interpolation.

For a socket on a parent with m sides, suppress exactly the cells in one band with `(col+m−start)%m < width`. Suppress both triangles in eye and sun, using the cell address for all six references. Remaining spans and fan triangles use the ordinary pull. A rectangular hole of `a=m_child/2−1` cells across and one tall has exactly `2(a+1)=m_child` exterior edges. The missing cells still cost draw slots. The design budget is

```text
Vwood = 1 + Σ [2 + (m+1)(B+1)]
Dwood = 3m₀ + Σ [6mB + 3m]
```

For N use [`timber_node` and `solid_index`](../../../scenes/north_shore_v7/world_passes.wgsl#L91) to cut an actual trunk side band. Keep 60 bough roots ordered `tree+20×level` and at most one basal root per trunk, using the first 4/12/20 IDs in `TREES` excluding the log. Take the five-heading whole-fork clearance search in [`branch_fork`](../../../scenes/north_shore_v7/planting.wgsl#L20). Quantize each candidate to a patch centered nearest its azimuth. For side-band count b and desired `v`, start `j=clamp(floor(v b),jprev+2,b−1−2(2−level))` with `jprev=0` for the first bough. Reserve band 0 for the basal root. Recompute clearance on the chosen patch and both tips. Highest minimum `gap` wins, then lowest candidate ordinal. This per-trunk decision can be replayed up through the requested level without reading a neighbor. The two N solid entries decode the same up-to-four main headers for that tree, only on k=4,5 side bands. Clip precisely the cut triangles. Read **the same Rest positions and normal rows** on the collar. N's increasing azimuth runs opposite the outward chart orientation of our tubes. Reverse the trunk side winding consistently for incidence checks and submission, including caps if needed. Leave its sampled diagonal unchanged.

R has rock-supported branches. Keep `Rest[86272,86668)` as the 22 × 18 **coarse GI guide** for [`canopy_voxel`](../../../scenes/ravine_loft/ravine_gorge.wgsl#L378). Reuse the first 13 segments for axis 0 and the last five for axis 1, keeping all 44 tips, especially the first nine pairs. Use `d` subdivisions per original chord. Axis 1 leaves band `C+7d` on the first tube, close to the original .875 join. Pin its last guide to `segment(i,17).n.xyz`. For R axis 0 set Q to the first guide point, and use C extra heel spans behind it. For a rock-supported axis take the closed heel center at the sampled wall position minus `1.25Rbase` times its outward normal. For each heel ring interpolate center to Q by j/C. Set frame and radius by the throat frame and r[C]. This penetration is a minimum where the original guide starts deeper, in which case begin another radius behind Q. Preserve both endpoints on a subdivided chord by adding only a zero-at-ends residual `.028 |Δ| sin(πs) sin(2πs+φ) E`, s local to that chord. Copy original endpoints for s=0 and 1. Extra root systems attach at four/eight/sixteen authored bed or wall triangles. A buried rock anchor is a contact, never reported as a topological weld to stone. The GI guide omits new small twigs and roots.

### 4.2 Growth, radii, frames and collars

Use metres, +Y up, `U(v)` for a guarded unit vector, `S` for increasing cubic smoothstep. All randoms below are independent dimensions of a stable key. Give each tree one handedness, exposure and maturity. For N axis 0 retain `station`'s six primary and four continuation chords and endpoint positions beyond the throat transition. N path 2 has four chords. Resample that secondary at five equal fractions of its original station parameter to fit axis 1. For other aerial axes keep authored first-daughter tips where specified. Otherwise at the socket center O use a parent tangent T, outward radial R and `E=T×R`. Select `D=U(.70R+(.30+.43ξ)T+.36(η−.5)E+.18Y)` and `l=(.34+.24ζ) l_parent`. For a free axis starting at throat Q and ending at Z (default `O+lD`), use

```text
P(s) = Q + s(Z−Q) + |Z−Q| [(.10+.07ξ)4s(1−s)Y
                          + .055 sin(πs)sin(2πs+φ)E − .12 s²(1−s)Y]
```

Aim the cut with the projection of the desired outgoing vector onto the plane normal to T. Choose the closest face-block center by maximum dot with the radial, lowest column on ties. For secondary axial turns retain `dot(D,R)≥.35` by projecting D onto that cone. For N axis 0 and both first daughters replace the first two regular guide intervals by `gb_collar(Q,Z₂,.75hD,.75hU(Z₃−Z₁),s/2)`. Here `Zk` are the original unsubdivided guide stations after the N resampling, `h=|Z₂−Q|` and s runs from 0 to 2 in units of these intervals. The terminal point is unchanged. New axes take their direction from the actual socket. Require disjoint socket cells. Omit axes beyond the selected tier entirely.

For a **gnarled root** use support coordinates, no negative-gravity bough. From the chosen start, take an outward ground heading e, lateral `b=Y×e`, run `l=1.15+1.10ξ` m. For bed XZ sample `x(s)=x₀+l[s e+.11 sin(πs)sin(2πs+φ)b]`. For walls take `e=U(−Y+N dot(N,Y))` and `b=N×e` at the support. With the two triangle derivatives as columns of J use `(JᵀJ)⁻¹Jᵀ Δx` to convert the same displacement to a UV increment, stepping once per chord and recomputing J. Reject a singular chart, or a downhill projection shorter than 1e−5, before normalizing. Let `(B,N)` be the actual submitted triangle sample there. With r the local pipe radius, set

```text
P(s)=B+N r [−.40 + 1.25 sin²(πs)(.52+.48 sin²(3πs+φ)) − .85 S(.82,1,s)]
```

Blend the first two samples out of the collar from Q by `S(0,2/Ls,s)`, where Ls is the post-collar span count. The end ring is buried. For R free roots start Q on the first sample, hide the heel behind the surface and use no trunk cut. Put even systems on alternating bed banks at `z=−11+12ξ, x=creek(z)±(1.7+.44η)` and odd systems on alternating wall faces at `z=−12+13ξ, y=1.25+2.3η`. Alternate by pair, preserving previous ordinals as the tier grows. For N roots build the first collar from actual trunk band 0 and start the ground path at the bed below Q. Aim the cut along the horizontal vector toward the creek plus a signed yaw of .35–.82 rad. Use `U(.8R−.6Y)` for the initial exit. Lateral roots use the same law with run .48 of their parent's, yaw `±(.45+.50ξ)` and opposite signs on neighboring attachments. Reject off-chart positions before any clamping. Gaps between samples are arches. Test end burial and exposed middle spans independently.

**Reverse pass.** Per axis i, let `o` be its order, `qᵢ=(.20+.08ξ)² .32^o` tip load, `bᵢ=(.72+.20η) .32^o` continuous side demand. For regular bands `j=C…B−1`, integrate in reverse, once per child. The normalized load and actual radii obey

```text
Fᵢ[B] = qᵢ
Fᵢ[j] = Fᵢ[j+1] + bᵢ/(B−C) + Σ{Fchild[C] at band j}
rᵢ[j] = Rbase sqrt(Fᵢ[j]/F₀[C])
```

Thus `r²_in−r²_out−Σr²_child=Rbase² bᵢ/((B−C)F₀[C])` exactly before rounding. Use N `f.radius` or R `segment(i,0).p.w=.13+.05 rnd(i+17)` on boughs, `.055+.061ξ` m on roots. Compute only six scalar subtree totals first, then reconstruct `Fᵢ[j]` as tip plus remaining demand and downstream child loads in fixed order. Pipe radii describe the skeleton before relief. Use `pipe_model`'s sign-limited slope for cubic interpolation where an extra section is needed. Keep distinct branch arc origins.

**Forward pass.** Let `Tj` be the normalized sum of incoming and outgoing unit chords, single chord at ends. For `v=Told×Tj` transport the seam E by `E+v×E+v×(v×E)/(1+dot(Told,Tj))`, then project and normalize. At dot ≤ −.9999 reproject the previous seam with `rs_side` and flag a reversal for the CPU test. Root seams use the least-aligned axis. Store arc as cumulative **drawn chord** length. For face k use `θ=2π(k mod m)/m`, `R=E cosθ+(T×E)sinθ`, `p=P+rR`. Only UV uses k/m. On roots allow `r×[1+.09 sin(2θ+3s+φ)+.045 cos(3θ−4s)]`, ramped from unity over two rings. Keep host trunk relief in Rest, never displace a weld twice.

**Stitch.** Walk the removed patch boundary in the outward orientation of the missing faces, bottom left→right including both endpoints, top right→left including both. Copy those positions as child ring zero. There is no internal parent face, no extra start disk and no T-junction. Match the next circular loop by the cyclic shift minimizing total squared endpoint distance, tie by lowest shift, never reverse it. With `O=mean(foot)`, axis `D`, choose `Q=O+D max(1.8r_child, .65 max|foot−O|)`. For each boundary p, parent unit normal n and corresponding regular throat point e, let `h=|e−p|`, `a=.65h U((O−p)−n dot(O−p,n))` and `b=.75h D`. Use zero initial derivative if the projected vector vanishes.

```text
gb_collar(p,e,a,b,t) = (1−t)²(1+2t)p + t²(3−2t)e + t(1−t)[(1−t)a−t b]
```

Evaluate interior `j/C`, explicitly copy the two endpoint rings, and reuse the throat as the start of the sweep. For buried R heel use C spans from the buried ring to Q without a cut. Validate actual orientation and self-intersection on discrete triangles. Cubic tangency alone cannot guarantee either. For positive k increasing in the stated tube chart the tip fan is `(center,k,k+1)`, heel fan `(center,k+1,k)`. Test a seam-crossing cut as well as a flat interior patch. With shared positions, copied normals at the foot, and static wood in both passes, a UV split cannot open a crack. Compute interior normals by the area-weighted incident face sum with k modulo m. Fade directional bark by `1−collar`, `collar=1−S(.03,.82,j/C)`, using isotropic damp tissue at the join. Suppress fine grooves once `footprint_m × strands/(2πr)≥.5` as in `rs_bark_fibers`. The bark fragment reconstructs the longitudinal axis from chart derivatives, falling back to the projected pose axis at poles.

## 5. Shapes with a measurable outline

### One blade grid, several species

For every new custom chart use station-major order, side or signed column fastest, increasing axial t, with the seam column a position copy of column 0. On sheets encode UV as `(.5+.5x,t)`. For generic stems use `(column/sides,t)`. Use the same transported seam law as for wood. For an attachment with fractional longitudinal coordinate u on a tube of r spans use `b=min(floor(ur),r−1)`, `f=ur−b`, and `mix(p[b,k],p[b+1,k],f)`. Choose k at the largest dot of radial and exit direction unless specified, lowest on ties. For fine tube-to-tube contacts select the parent point by this rule, then place the first ring center at that point minus 0.5 child radii times the outgoing direction. Use the unshifted joint for the child curve and test ring contact. For a leaf foot, the center vertex is the attachment point itself. These fine contacts are separate from the explicit manifold junctions in section 4.

`gb_blade` takes `RsBlade(root,tip,wing,up,len,width)` with unit direction `D=U(tip−root)`, half-width w, and `shape=(droop,roll,tooth,profile)`. Profiles 0/1/2/3 select sword, salal, alder, narrow scale. Classify at entry. For signed column `x=i−1`, `t=j/n`, `B=rs_side(D,wing)`, `A=D×B`, `φ=2πξ`, use the following. Set `L=b.len`, `w=b.width` and take Y in the reference shape's gravity frame. Use `uv=(.5+.5x,t)`. Sine endpoints are explicitly zero. Profile constants are art-direction parameters.

```text
C(t) = root + L[tD − droop t² Y + .038 sin(πt)sin(φ) B]
T(t) = U(D − 2 droop t Y + .038π cos(πt)sin(φ) B)
B₀   = rs_side(T,B)
θ    = roll(t−.20) + .11 sin(πt)sin(φ+3t)
W    = B₀ cosθ + (T×B₀)sinθ                  N = T×W
g    = max(.012, max(0,sin(π t^a))^b)
toothDepth = tooth × [j odd] × (.76+.24 ξ_side,j)
wₓ   = w g (1+.075 x sin(φ+4t))(1−toothDepth)
p    = C + wₓ[xW − (c |x|+.09 x²)N + .10 x² D]
```

Use `(a,b,c)=(.83,.81,.26),(.94,.68,.18),(.82,.59,.22),(1,.78,.29)` respectively. For sword add a forward auricle at the first shoulder on the parent-facing margin by multiplying width by 1.34 and shifting it back .045 L along D. A seeded bite may remove at most .35 of a single older margin. Keep x=0 exactly on C. Compute normals from actual neighboring positions `U((p[j+1]−p[j−1])×(p[i+1]−p[i−1]))` using one-sided limits, N at a singularity. Reverse sheet winding relative to the standard tube grid. Keep finite widths at the ends. The `.012` floor is a fraction of half-width. The odd-row rule gives exactly n/2 sampled tooth valleys per side for even n when tooth is positive. Disable it for smooth odd-row profiles. Only the three-blade moss pile uses a two-band custom blade. Four cycles at thirds alias to one. Never request four cycles on three rows.

**Sword.** Use [`rs_spine`](../../../stdlib/botany/rooted_sprays.wgsl#L132) once per station, with its eight midpoint steps. For sample s use `Δ=s/8`, `θ₀=1.40−.72 age`, `δ=−(1.7+4 age)(1−(i+.5)Δ)² max(.35,cosθ)Δ`. Add `LΔ(cos(θ+δ/2)D+sin(θ+δ/2)A)`, then `θ+=δ`. Add `.0748L(ξ−.5)sin(πs)B` once. On the youngest ranks bend the last .375 of the curve further using `us_arc`'s two tangent-continuous segments with coil `(1−S(.02,.19,age))(9+5ξ)`. At s>.625 with positive coil, use `P(.625)+L[q.x T₀+q.y A₀]` with `q=us_arc(s−.625,0,.46+1.07 age+coil)`, T₀ the normalized join tangent of the loaded spine and `A₀=rs_side(T₀,A)`. For the discrete tangent use the centered difference at .625 with step 1/1024. Keep the loaded spine throughout for zero coil. Taper radius `.0044L(1−.94s)`. Use `G(4,K+4)+(2K+1)G(2,n)` with `(K,n)=(10,6)/(16,8)/(23,12)`. A bank frond uses (5,3) with smooth margins.

For lateral pinna k take `j=3+floor(k/2)` and `f=.115+.39(k mod 2)+.16ξ`. Attach at `mix(ring[j,side],ring[j+1,side],f)`, opposite columns 0 and 2, including the radial term. Set `s=(j+f)/(K+4)` for the pinna. Terminal blade starts on tip ring column 0, follows the last chord and uses `.082L` length and `.14` width fraction. Use `rs_sword`'s roll `.28+.56 sin(3.4s+6ξ)`, forward bias `.46+.50s`, reach `L(.128+.054ξ)(.86+.25η) sin(πs^.72)^.58(1−.35s)`, width fraction .130–.173, droop .16–.38 and tooth .13. Select upright, arched and spent ranks by clump key, yaw `2.39996323 j+.29(ξ−.5)` plus a clump phase. An old skirt can shorten or lose a **whole** pinna. Clip its entire component, never an isolated corner.

**Western red cedar.** `G(4,A+1)+A[G(4,H)+S G(2,n)]` with `(A,H,S,n)=(4,3,4,3)/(6,4,6,4)/(8,6,8,5)`, middle fans (3,2,2,3). The middle fan uses 25+3(15+2×12)=142 stored rows and 456 references. Every scale has at least two interior width stations. Main curve `rs_cedar_spine`. At ring `a+1` use alternating arms. In local coordinates (lateral, up, forward), arm displacement at u is `L[hand×reach(u−.13u²),−.045u−bend u²,.055u+.14u²]`. Use [`pnw_cedar_arm`](../../../stdlib/botany/pnw_prototypes.wgsl#L108) reach at `s=(a+1)/(A+1)` and `bend=.09+.17ξ`. Interpolate its drawn ring edge at `u=(k+.38+.22ξ)/S`. Aim scales along `U(.61T+hand B−.11Y)` with `Lscale=L(.039+.063(1−u))(.81+.35ξ)`, half-width .15 Lscale, droop .18, twist `.54(η−.5)`, no tooth. A fan remains flattened in branching habit while the scales curve individually. Redwood and R crown sprays respectively use `G(4,5)` and `G(4,4)` plus eight `G(2,3)` blades. Take the direction and dimensions from `rs_bough` with species passed explicitly. Use stations `p(t)=L(tD−.17t²Y)`. For blade j find the edge enclosing `t=.22+.104j` and interpolate the actual rim there. The folded quad and the extra N enlargement are retired.

**Salal and alder.** A cane with l leaves costs `G(4,l+1)+l[G(4,1)+G(2,n)]`, n=8/12/16. Use six leaves per salal cane. Retain `rs_salal_cane`'s arch `t v+4(.10+.13ξ)t(1−t)Y`. Use ring j+1, alternate sides, petiole length .14 of blade length, `L=.062+.080ξ` m, half-width .34 L, droop .22, roll `1.28(η−.5)`, tooth .075. Alder costs `G(4,10)+6×cane(4)`. Start arms at leader rings 3…8. Preserve `pnw_alder_joint`'s .028 m bow, alternate tip orientations, `L=.10+.081ξ`, w=.30 L, droop .21, roll `1.32(η−.5)`, tooth .16. On alder multiply toothDepth by .5 when `j mod 4=3`. All custom branchlet and petiole tubes have four sides. Use `r(t)=mix(r₀,r₁,t)` in metres, cedar and redwood main (.006L,.0009L), arms (.003L,.0007L), salal (.010L,.0015L), alder leader (.019,.005), alder arms (.011,.004), petiole (.0016,.0008). Recompute the radius-aware normal only for shading, keeping true radial vectors for coverage.

**Curtains.** Each trailer uses `G(4,20)+3G(2,6)`. For horizontal orthonormal a,b and wall normal N use `P(t)=O+l[−tY+.14(1−exp(−12t))N+(.014+.063ξ)sin(φ+7.5t)t(2−t)a+.038t²sin(φ+11t)b]`. Use a wall-space prototype or an overhead prototype with the appropriate tilt. Taper `r=(.0021+.0027ξ)(1−.81t)`. Three blades 42–114 mm long at rings `2+4j+floor(3ξ)`, angular increment 2.4, with .234 missing probability. Animate by the shared pose map below. [F trailers](../../../scenes/fern_bank/grow.wgsl#L449) spend 576 references per three-sided strand, four per old 2,304-vertex slot. The fourth side here costs exactly 120 extra references per strand. Use mixed lengths and groups of four.

## 6. Support, placement, motion and optical handoff

### Root determinism and the moss budget

Use `hash_u` from [value3](../../../stdlib/noise/value3.wgsl). With u32 wrap define `key=hash_u(seed ^ hash_u(form×0x9e3779b9) ^ hash_u(ordinal+0x85ebca6b))` and `ξ(j)=rnd(key ^ hash_u(j+0x27d4eb2d))` in [0,1). Use seeds 30491 for R and 9031 for N. Key a prototype by its **variant**, a pose by its **run-local ordinal**, never table offset, frame, distance, lane or dispatch order. Reserve dimensions 0–15 location, 16 survival, 17 variant, 18 yaw, 19 scale, 20 maturity, 21 tone, 22 damage, 23 phase, 24 static lean. Child h and property k use `32+64h+k` with k<64. Never recycle the acceptance random for age. Retain authored keys where needed to preserve an opening. A zero-scale pose is the sole inactive placement representation.

For normalized chart coordinate uv, multiply by the actual mesh dimensions `(nx,ny)`. Clamp the integer cell index to the last valid cell **before** taking the residual `(s,t)`. Wrap cyclic coordinates first. Use A=00, C=11, B=10 if `s≥t` else 01 and `w=(1−max(s,t),|s−t|,min(s,t))`. Interpolate all four position/cover components and separately normalize the weighted sum of vertex normals. For polar rows the UV square collapses to one fan triangle. For pole-to-ring use weights `(1−t,t(1−s),ts)` in order pole, left rim, right rim, and exchange t with 1−t for ring-to-pole. Its J is `2a nx ny t` or `2a nx ny (1−t)` respectively. Reject zero area. The proposed rock windows avoid both caps. Keep the existing one-row N offset for timber sides and the two additional latitude intervals on N rock grids. Use [R `support`](../../../scenes/ravine_loft/ravine_gorge.wgsl#L53) and [N `seated`](../../../scenes/north_shore_v7/site_common.wgsl#L201) with **N's omitted position.w restored in the adapter**. `normal.w` carries contact or cavity. Use `position.w` for moss. If the terrain lane subdivides, sample the last displaced child triangle with its actual diagonal. Never rerun an ideal height field or use a previous-resolution root.

**Per layer** divide candidates into disjoint chart rectangles. For R take blocks of 16 in each run, allocating 6/4/2/1/1/1/1 residues respectively to these normalized windows, specified as half-open rectangles in current grid units. Divide by the listed grid before any future refinement.

| Residues | ID | Grid | x range | y range | Purpose |
|---|---:|---|---|---|---|
| 0…5 | 6 | 40×33 | 30…37 | 6…10 | Near face and lip |
| 6…9 | 7 | 40×33 | 37…41 | 18…22 | Left flank, wrap x |
| 10,11 | 8 | 40×33 | 39…43 | 9…13 | Next step, wrap x |
| 12 | 9 | 32×17 | 1…5 | 5…7 | Second shelf |
| 13 | 5 | 40×33 | −2…4 | 5…11 | Original low shelf |
| 14 | 7 | 40×33 | −1…5 | 10…15 | Original high shelf |
| 15 | 4 | 48×32 | 19…44 | 0…6 | Arch rim |

For N allocate residues `[0,3,1,0,2,15,3,0,7,1,5,6,8,9,16,20]` by rock ID, with 20 the log. Use `[−.19,.35)×[.16,.40)` on rocks 0,1,3,15, `[0,1)×[.09,.43)` on others, `[−.205,.205)×[.02,.98)` on the log. Keep the .43 m lantern exclusion. Use actual normalized support cover. Every repeated face shares one aggregate trial count.

Within a rectangle of normalized area A use `(u,v)=lo+(hi−lo)(ξ(0),ξ(1))` in the unwrapped domain, then wrap once. Layer keys are independent. For a finite tail, n is the exact number of assigned proposals, counted before rejection. Only free Bryo/Star ordinals participate in the rectangle lottery, with the first free index mapped to residue zero. `a=.5 length(cross(B−A₀,C−A₀))` for triangle positions A₀,B,C. `J=2a nx ny` is area per unit UV away from poles. For n trials on this rectangle, bed `H=saturate(Σ wᵢ coverᵢ)` and density ceiling ρ,

```text
p = min(1, ρ A J / n) sqrt(H)          accept if ξ(16)<p
h = h₀ H^(1/4)                          scale width with h too
expected roots/m² = min(n/(A J),ρ) sqrt(H)
expected area/m²  ∝ min(n/(A J),ρ) h₀² H     before overlap
```

For a mixed face sampler with total N and face probability p_f use `n=N p_f`. At `H=1/16` this yields 1/4 acceptance and 1/2 linear size before density clipping. This is [F's edge law](../../../scenes/fern_bank/grow.wgsl#L141) with the [area correction](../../../docs/ravine/loft-flora.md) made explicit. Use T1 ceilings (cushion, free bryophyte, free star, pile) `(220,1700,1700,7000) m⁻²`, scaled by .5/1/3. Record underfilled rectangles. Never use best-of-four competition after this test.

* **Cushion** is a new small closed hummock with 10 sectors, four rings and two cap centers. With `h₀=.012+.018ξ` m, horizontal radii `1.42h,.96h`, levels `[−.32,.08,.52,.77]h` and widths `[.66,1,.83,.39]`, modulate radius by `1+.105cos(3θ+φ)+.066sin(5θ+ψ)`. Cap centers at `−.34h,.88h`. Use the actual support as origin. The skirt intersects the rock. The ribbed ring outline and an upper cap must survive a constant-grey render.
* Per cushion slot c, group the **first half** of Bryo and Star by `c=floor(j/2)` in each run. Reconstruct the exact same cushion pose and rejection result. Seat the four shoots around the perimeter on triangles of the two upper strips, columns `(hash_u(c)+[0,3,5,8]) mod 10` with the sum evaluated after reducing the hash modulo 10. Use `w=(.25,.30,.45)` on the 00,10,11 face. Bryo uses strip 1, Star strip 2, numbered from the bottom. Decode the three local cushion rows and pose them before interpolation. Inherit H and one acceptance, no second lottery. The other half are free shoots. At T1 R this gives 256 candidate cushions, 1,024 attached shoots, 1,024 free shoots and 4,096 short clusters. There are **1,536** pile proposals on ID6 alone. All starts use the final mesh.
* Use `bryophyte_vertex` at 12–36 mm and `star_moss_vertex` at 8–21 mm before H scaling. Classify the variant by the actual `us_random(seed+17)` threshold. Reserve variant 0/1/2 for rosette/feather/capsule. For each use the smallest nonnegative displacement from its variant key whose draw falls into the correct interval. Freeze those three keys per scene in the manifest. Leave remaining keys unfiltered. Pile uses three diverging `G(2,2)` folded blades, height `(.004+.011ξ)(.84+.49 grain3(34p)) H^.25` m with shared root, azimuth `2.14j+.41η`, width .13h and lateral reach .43–1.26h. Embed only the free basal origin by `min(.00045,.04h)`. Shorten and darken the perimeter together. For each blade use `t=j/2`, unit lateral e in the local ground plane, `B=N×e`, `C=h[tN+reachRatio t²e]`, signed column x and `p=C+.13h[.24,1,.06]ⱼ(xB−.31|x|e)`. Recompute triangle normals. Preserve independent leaf normal for the sun and support axis for sky access. Use toe occlusion `(.261+.739 S(.041,.984,tip))(.746+.254 tone)` on fill. Keep these four runs outside the sun prefix. Sun texels are 18.03 mm R and 15.625 mm N. This trades individual shoot shadows for contact and substrate shading. If a cushion casts a plainly visible shadow in the control, promote its whole run and charge `240P` extra sun references.

### Place the macro shapes

**Prototype contract.** Call native emitters with base or contact zero and fixed clock zero. Use size 1 m for reach-driven species, .024 m for Bryo, .014 m for Star, .12 m for litter, .020 m reference h for Cushion and .010 m for Pile. For palm and bamboo use reference height 3 and 5 m respectively, lean in local XZ of `height × (.08+.22ξ,.18(η−.5))`. Use `scale=desired/reference`. Thus thickness, lean and spacing scale together, including the bamboo base radius intercept. Sample each run's quoted interval linearly with dimension 19 unless a site supplies scale. Keep each morphology in a separate range even when its vertex count matches another.

Use local +Y as up, +X as reference heading, `n₀=+Y` for floor or `+Z` for wall shapes. For epiphytes, Maiden and Orchid, classify by `n.y≥.65`, even variant for floor, odd for wall. At K=1 restrict to the floor class. Choose uniformly within the class. Map the chosen reference normal to n and clamp the remaining yaw around n to minimize gravity error on vertical walls. For horizontal plants choose `X=rs_side(n,heading)` and `Y=n`. Orient a rigid airborne spray by its old hanger axes. For reference bamboo, palm and upright leaders retain world vertical and use horizontal heading. A local arch, seam and reference height are determined once per shape. For a unit-height leader store the ring center at (0,t,0). Use the reference radius (.056−.050t)/3.5 m so the selected pose height scales the leader as well. Never add a second copy of the source base position.

* **R.** Preserve `fork_at`'s 18 guided endpoints. The first 180 Spray poses use `i=floor(j/10), k=j%10`, original `4096+192i+12k` headings and actual terminal centers. Distribute the rest across all 44 end guides by turn, moving an entire shoot for clearance. Use the sand-side floor triangles along `x=creek(z)+[2.55,3.35]`, `−10<z<1` for palm, cane and tall fern roots. Keep the first ochre skirt on the right. For R Sword use groups of 5/6/6 fronds at mature reach .70–1.24 m, and Bank groups of eight at .32–.82 m. Scatter Bank cyclically over shelves 5,7,8,9, soil and the two walls. Use the first 44 Vine starts at the terminal centers and remaining groups on the arch, cleft and walls in that order cyclically. Group bamboo in stands of up to five, offset `sqrt(.005+.046ξ)` m at golden-angle steps, turn outer culms toward the stream with `|lean|<.48 height`. Heights 2–4.7 m palm, 3.5–6.5 m bamboo. Preserve planarity of the walk to the spillway. Reserve the 4C sightline at the launch and opening. Test fixed camera paths for clipping.
* For Nest, Taro, Fan, Maiden and Orchid cycle among IDs 5,7,8,9, the two wall charts, and the arch. Use the shelf bands above for rock roots, `z∈[−13,1], y∈[.52,3.1]` on walls. Bias shields to upward supports, orchids to damp shelves, maidenhair to the hanging faces. Reject outward-normal y below −.46 for straps and shields. Use crown reach .35–1.05 m, maidenhair .38–.90 m and orchid .20–.40 m. Use `ep_shoot`'s whole-crown age warp `clamp(a+1.43(ξ−.5)a(1−a),.025,.995)`, wall compression and pitch limit. Use a shelf and a wall prototype at T1, mapping their reference support to the actual normal by shortest rotation. Rotate about the site normal in the allowed outward sector. On walls bound the residual roll of the plant's vertical to 15°. Test gravity after instancing. Select the wall class only when the admissible tilt and outward tangent tests pass. A failing site has an inactive pose. R curtains root at high ledges and bough rings with individual lengths .24–2.05 m capped to clear mean water by .074 m. Preserve the fall corridor along the back wall.
* **N.** Keep `fern_site(0…7)`, log, bank_patch and thicket as support sources. Use 6/10/18 clumps of seven Sword fronds at .64–1.28 m and groups of eight Bank fronds at .27–.72 m. At T1 use 7 fronds on each of the original 8 clumps, plus two 7-frond cam2 bank clumps on rock 2 and the right shoulder. Use 16/28/56 seven-cane salal colonies and 12/18/24 angled alders, alternating the bank with thicket seeds. Keep the 32 leaders.
* **N donors.** Map the first **1,104 middle cedar poses** in the exact old host order, 60×12 followed by 32×12. For donor i in [0,152) read `InstRead[T+row]` where `row=12 floor(i/2)+8+i%2` for i<120, else `720+12(i−120)+5`. T is the number of wood systems in this tier. Move the physical host to its homologous main/lateral ring, including the first fan's angle and `gap` pruning. For additional T2 middle poses use a second staggered fan on every even host. Assign dense Cedar to alternate fans of the original 1,104 hosts. Exclude the extra middle host/fan pairs from the dense list.
* **N foreground.** Freeze **old rows 2409, 2410** (hosts 201, 202, fan 2) first. Reserve **old 3481** (Redwood host 169, fan 0) first in Redwood. These are additional silhouettes on the actual fork, with the old angle and offsets, never duplicate poses on a main fan. Fill the remaining Cedar from old fan 1 then 2 and Redwood from 0 then 1. Order candidates by descending largest projected blade length over the three old views within each fan, ties by old ID, skipping reserved IDs. Compile the selected old IDs into the scene as literals. This is a static offline authoring choice. There is no camera branch in growth. Fit and test the rest of the shaft with `gap`. Keep original guide keys for leader heights. The reduction from three fans per host must pass the projected-area control in section 8.
* **Water and litter.** Use a .075–.18 m length for lodged leaves. At each ribbon seed use the upward bed normal and reject mean depth below .171 m. Limit span to `min(.964 depth,.612+.914ξ)`. No extra air gust. Apply the same [`sr_apparent_lift_y`](../../../scenes/ravine_loft/ravine_gorge.wgsl#L251) to R eye projection as submerged rock, while retaining physical position, shadow and range. Washed litter uses two independent wet/dry prototype sets (even/odd variant), tangent heading and exact middle contact. Classify by mean stage + .082 m, route `22+wet` to both geometry adapter and skin. Check contact on curved supports and reject intersecting poses. Preserve N's old deadfall, small needle and bloom world ranges by re-encoding their four corners as Q records. Do not re-enable the old world plant draws.

### One physical wind map and a separate sampling correction

The imported growers take a time argument. Evaluate them at **fixed 0 s**, including any seed-dependent resting breeze. Never read live time, camera, depth, wave phase or mutable GI when building either table. Use only the current R `rav_time()` or N `seconds()` in the common vertex pull. Wood, leaders, cushions, deposits and submerged reference poses stay rigid. Grafted foliage starts at the actual fixed wood point. This deliberately replaces independent live frond and flow integration with one affine bend per free plant. It prevents the nonlinear `rs_bent` discrepancy between an edge midpoint and its moved endpoints. It cannot reproduce F's moving current or relative flutter within one clump. For a GI-only rest lookup use a=0 explicitly. Calling the animated function at zero time still adds a seed-dependent offset.

Let `A,s,M` be the pose anchor, scale and frame. For local p, `q=s M p`. Let `g=U(.76Y+.31X)` using the pose axes, `b=U(.9,.12,.4)` and

```text
a = κ [ .60 sin(dot((.73,.21,.43),A) − 2.2 time + 2πξ(23)) + .40 (2ξ(24)−1) ]
P = A + q + a b dot(g,q)
N = U(M n − g a dot(b,M n)/(1+a dot(g,b)))
```

Use κ=.012 for palm and bamboo, .022 for shoots, .045 for hanging plants, .016 for free microgrowth, 0 for rigid pieces and shoots seated on a rigid cushion if desired for the contact control. Typographic Y here is pose.up.xyz. `det(I+a b gᵀ)≥.955`. Vary yaw, opening, independent age rank, scale and this small static lean by site. Weighted edge points transform exactly in real arithmetic. A new child **pose** grafted to a moving parent must use that same affine map and origin or be baked into the parent's prototype. Never put it through a second independent sway. If a crown looks repeated in clay, add an actual shape variant or redistribute ranks before varying pigment.

**N stem correction.** For material 32/33 four-sided tubes with nonzero aux only, store each true radial n. In the eye VS take the arithmetic mean of columns 0 and 2 as exact ring center before deformation and half their separation as r. Reconstruct radial direction from the actual point relative to that common center. Use the aux byte for classification or culling with a half-step safety margin. Subtracting a rounded radius independently on each side shifts the four centers. For an undeformed m-gon at forward depth z, a lower bound on local projected width normal to its projected tangent is `2 f r cos(π/m)/(z+r)`. The screen-normal vector lifted as `(e,−dot(e,P.xy)/z)` is perpendicular to the 3D tangent and has length at least one. The polygon contains the disk of its apothem. Bound affine stretch by `1±κ` and use the larger denominator. For a target width w in pixels choose a **world** circumradius

```text
w = (1.10 / 1.25 / 1.25 by tier) × [1−S(4.5,7,z)]
rmin = w z / [2 f cos(π/4)(1−κ) − w(1+κ)]
rEye = max(s r, rmin)  when w>0 and z−(1+κ)rEye>near
```

Use the candidate value to check the near-plane condition. Otherwise use the true radius. Pass `p+(rEye/s−r)n` through the affine map **for clip position only**. Use the same center, radius and integer station on all four sides. Charge two extra 24 B reads per affected eye reference before cache reuse. This path never relies on a quantized radius at the join. At z=2, κ=0 and w=1.25 this requires 2.19 mm before that allowance. A 1 m sword tip is genuinely undersampled. Extending radius into the negative near half-space or clamping to a fixed world minimum is prohibited. Keep the true P, normal, metric HDR alpha, shadow and GI. This is an opaque sampling approximation. It lacks fractional radiometric coverage. It can overthicken tips. The bound holds at one ring. A turn or open end can still expose a gap. Validate raster continuity, silhouette excess and endpoints. Do not widen petals, moss or whole triangles by a face normal.

**Light handoff.** [F surface](../../../scenes/fern_bank/surface.wgsl#L267) provides the pattern. Before material selection in the fragment take `x=dpdx(P), y=dpdy(P), u=dpdx(uv), v=dpdy(uv)`. Set `du=abs(u)+abs(v)`, `fp=max(du.y,.22du.x)`, `h=sign(u.x v.y−v.x u.y)`. Normalize `h(x v.y−y u.y)` and `h(y u.x−x v.x)` independently to get across U and along V. At determinant magnitude below 1e−10 or a zero cofactor retain the geometric normal and suppress slope. Save the anatomical underside bit before facing N toward the eye. Aim the shadow query toward the sun. Use separate `cg_sample(P±.02N,±N)` and each scene's irradiance normalization.

Dispatch source 0–3 to `understory_leaf`, 6–9 to `epiphyte_leaf`, 10 to `maidenhair_leaf`, 11 to opaque `(.018,.012,.008)` roughness .39, 12–16 to `stream_orchid_leaf`, 17–18 to `ribbon_grass_leaf`, 19–21 to `river_bamboo_leaf`, 22–23 to `washed_leaf_skin`. Use explicit scene broadleaf/petal responses for 4/5 and N species responses for custom materials. Apply `cuticle` to 0/4/6/7/8 only, `N′=U(N−U slope.x−V slope.y)`, with no second underside flip. Use a separate wet lobe weighted by film. For F tissue `Ldiff=(albedo Efront + transmission Eback)/π` when E includes the hemispherical irradiance and the signed direct cosine for that side. Do not multiply already tinted transmission by albedo again. Preserve `HDR.a=distance(eye,P)`. Retire the old per-organ teal/gold post-multipliers for converted tissue. Alpha stays metric. No screen-dependent derivatives in compute, no camera-colored highlights baked into Rest.

### Combined revision with the terrain, material and lighting owners

These substitutions apply when the neighboring proposals land. Use one owner for each surface and each coverage operation.

* **[01 terrain](01_gpu_sdf_karst_mesh_baker.md).** Finish terrain before either grow pass. In the shared root keep group 1 slots 0/1 for plants, use free slots 2/3/4 for `RockQuads, Terrain, Pieces`. Add those three reads only to entries using the new rocks, with the corresponding aliases. Leave independent terrain bake modules alone. Obtain `p,ng,nf,kc,tri` from `kb_anchor`, fetch its triangle for a and use the common `karst_habitat` result for H. Keep the inverse piece permutation. For each old site, find the nearest triangle on that semantic piece, lower ID on a tie. Retain its face and UV. For each moss window transfer a 9×9 control grid by this same offline procedure, split at face seams and distribute its old quota by new triangle area using largest remainder and ascending face ID. Bake the resulting **face domains** into the scene. Use triangle-area CDF sampling on irregular domains with `p=min(1,ρ A_world/n) sqrt(H)` and `(1−√u,√u(1−v),√u v)` barycentrics. Do not feed a longitude into a box or depend on discarded Rest records. Move the R branch guide roots and wall samples too.
* **[03 materials](03_continuum_bark_rock_moss_pyramid.md).** Its chart-6/7 tuft reassignment and 1,520,856-reference shadow are controls for the existing bank. The new Cushion/Bryo/Star/Pile replace those runs. Never add both budgets. Keep substrate relief below the physical pile and apply bed wetness once. Bark scars follow the chosen mask, throat and collar-weight rows. Use only the same displacement on both sides of the seam.
* **[04 GI and mirror](04_canopy_gi_mirror_water_taa.md).** Use `grow_flora → place_flora → clear_cover → cover → inject`, 24/48 B row strides. Deposit physical rest triangles with a=0, no eye expansion. Use global triangle `base.z/3+floor(localDraw/3)` plus the assigned scene prefix for ranking. Count skipped addresses in the ID bound. The largest plant-only draw is N Ultra, 2,075,492 IDs, leaving 2,118,811 of 4,194,303 for other ranked geometry. Never wrap. The new coverage grid replaces the old crown density proxies, including the N 152-sample loop, once verified. Mirror pulls the same physical poses, time, socket clips and material. T1 mirror replays S and T2 replays E. Charge these separately from section 7.
* **Combined N coverage.** Prefer 04's fractional polygon coverage when its composition pass is present. Disable the opaque eye expansion, clip the original classified spans in eye and mirror only, and draw six support vertices per span at that target's pixel size. For run r with b spans per pose use segment address `prefix_r+j b+h`, j pose and h component-local span ordinal in grid order. Read both endpoint rings by the same decoder as the body. Apply the affine map above, replacing the old sine on `rs_bent`. For the old triangular Bloom stem use its three actual corners per ring, and two spans per pose. The rigid leader, deadfall, grounded needles, thick scaffold and moss remain regular draws.

| N component | Spans per pose Fast / High / Ultra |
|---|---:|
| Fan, Bloom | 10, 2 |
| Cedar | 17 / 31 / 57 |
| Redwood | 5 |
| Sword, Bank | 14 / 20 / 27, 9 |
| Salal, Alder, Vine | 13, 64, 20 |
| Total spans incl. 96 Bloom | 18,872 / 26,172 / 51,350 |
| Additional references per resolved view | 113,232 / 157,032 / 308,100 |

A cleared span still consumes original VS slots. No per-segment buffer. R native flowers, bamboo, palm, etc. keep their actual triangles in this first integration. The counts above specifically fix the audited N foreground. Extend fractional coverage elsewhere only with its own address proof and budget.

## 7. Exact manifests, allocations and timing limits

Three values separated by slashes mean **0 Fast / 1 High M4 / 2 Ultra RTX**. Single values are shared. Counts are proposals, including dead slots. `V` is stored rows per variant, `D` drawn vertex references per instance, `K` number of variants, `P` number of poses. Last two columns are **High only**, so a reviewer can sum them by hand. Wood and retained world runs have one identity pose per piece. In each run define variant `floor(ξ(17) K)` clamped to `K−1` except where site constraints require a particular morph or only one world piece is legal. A world piece selects its own ordinal.

### R manifest

| Form | V | D | K | P | T1 KV | T1 PD |
|---|---:|---:|---:|---:|---:|---:|
| wood | 242/633/1307 | 1194/3276/6894 | 26/30/38 | 26/30/38 | 18990 | 98280 |
| Palm | 16854 | 48384 | 1/2/3 | 2/4/6 | 33708 | 193536 |
| Bamboo | 9296 | 13824 | 1/2/5 | 8/14/20 | 18592 | 193536 |
| Nest | 780 | 3456 | 1/2/6 | 24/40/80 | 1560 | 138240 |
| Taro | 3456 | 3456 | 1/2/6 | 16/32/64 | 6912 | 110592 |
| Fan | 987 | 3456 | 1/2/6 | 12/24/48 | 1974 | 82944 |
| Maiden | 9216 | 9216 | 1/2/4 | 6/10/24 | 18432 | 92160 |
| Orchid | 6912 | 6912 | 1/2/4 | 4/8/16 | 13824 | 55296 |
| Vine | 168 | 696 | 4/8/16 | 56/112/224 | 1344 | 77952 |
| Sword | 516/996/1973 | 1848/3648/7416 | 3/6/12 | 10/24/54 | 5976 | 87552 |
| Bank | 182 | 612 | 4/8/16 | 160/288/576 | 1456 | 176256 |
| Spray | 121 | 384 | 8/16/28 | 352/528/704 | 1936 | 202752 |
| Litter | 85 | 384 | 2/4/16 | 48/96/192 | 340 | 36864 |
| Narrow | 0/1224/1224 | 0/4608/4608 | 0/1/3 | 0/4/12 | 1224 | 18432 |
| Broad | 0/952/952 | 0/4608/4608 | 0/1/3 | 0/4/12 | 952 | 18432 |
| Cushion | 46 | 240 | 8/16/32 | 128/256/768 | 736 | 61440 |
| Bryo | 252 | 252 | 8/16/40 | 512/1024/3072 | 4032 | 258048 |
| Star | 192 | 192 | 4/8/24 | 512/1024/3072 | 1536 | 196608 |
| Pile | 27 | 72 | 8/16/32 | 2048/4096/12288 | 432 | 294912 |

### N manifest

| Form | V | D | K | P | T1 KV | T1 PD |
|---|---:|---:|---:|---:|---:|---:|
| wood | 215/567/1190 | 1050/2916/6246 | 64/72/80 | 64/72/80 | 40824 | 209952 |
| Fan | 142 | 456 | 8/16/32 | 1104/1104/1656 | 2272 | 503424 |
| Deadfall | 96 | 144 | 80 | 80 | 7680 | 11520 |
| Needle | 24 | 36 | 127 | 127 | 3048 | 4572 |
| Bloom | 64 | 96 | 48 | 48 | 3072 | 4608 |
| Leader | 35 | 144 | 1 | 32 | 35 | 4608 |
| Cedar | 302/730/1482 | 984/2472/5208 | 6/12/24 | 48/96/192 | 8760 | 237312 |
| Redwood | 126 | 408 | 8/16/32 | 428/720/1284 | 2016 | 293760 |
| Sword | 516/996/1973 | 1848/3648/7416 | 6/12/24 | 42/70/126 | 11952 | 255360 |
| Bank | 182 | 612 | 6/12/24 | 192/320/704 | 2184 | 195840 |
| Salal | 262/334/406 | 888/1176/1464 | 8/16/32 | 112/196/392 | 5344 | 230496 |
| Alder | 1123/1411/1699 | 3840/4992/6144 | 3/6/12 | 12/18/24 | 8466 | 89856 |
| Vine | 168 | 696 | 4/8/16 | 12/24/48 | 1344 | 16704 |
| Litter | 85 | 384 | 4/8/16 | 64/112/224 | 680 | 43008 |
| Cushion | 46 | 240 | 8/16/32 | 64/128/384 | 736 | 30720 |
| Bryo | 252 | 252 | 8/16/40 | 256/512/1536 | 4032 | 129024 |
| Star | 192 | 192 | 4/8/24 | 256/512/1536 | 1536 | 98304 |
| Pile | 27 | 72 | 8/16/32 | 1024/2048/6144 | 432 | 147456 |

**Topology decoder.** The table order is the complete run order, including the sun prefix. N Fan is the middle cedar fan, R Fan the pleated palm. N world leftovers use `24Q,6Q,16Q` respectively. Leader uses `G(4,6)`. Map native indices at the following boundaries. Reverse the corner lookup only for the charts marked rev. Use source index offsets in units of **submitted** references, even when storage is smaller.

| Run | Ordered storage and pull rule |
|---|---|
| Palm | `L(4704)+10[G(4,32)+50 G(2,6)rev]`. Keep the first 4,704 literal, including the ten displaced lid quads. Index frond j at source `4704+4368j`. |
| Bamboo | `16 G(10,6)+L(8064)`. Each internode has source base `360j`. Literal suffix starts at 5,760. |
| Nest / Taro / R Fan | `12 G(4,12)rev` / `L(3456)` / `3[G(4,6)+14 G(2,6)rev]`. Shared hub positions can have distinct blade UVs. |
| Maiden / Orchid / Bryo / Star | `L(9216) / L(6912) / L(252) / L(192)`. Preserve cap, fan, wedge and lid topology. |
| Litter / Narrow / Broad | `G(4,16) / 24 G(2,16) / 8 G(6,16)`. Ribbon source stride is `96×cols`. |
| Cushion / Pile | `G(10,3)` plus two center rows and two 10-triangle fans / `3 G(2,2)`. |
| Other runs | Wood in section 4, compound grids in section 5. |

For T1 R, palm needs `4704+10(165+50×21)=16854` rows per shape. Two shapes produce four trees. Direct native triangle copies would cost 96,768 rows. This single chart transformation saves **1,513,440 bytes** with exactly the same 193,536 eye references.

### Totals to put into Loft

`U=ΣKV`, `I=ΣP`, `E=ΣPD`, `S=ΣPD` before Cushion. `W` is the wood row prefix. `G₁=T+ceil((U−W)/64)`, `G₂=ceil(I/64)`. Storage is `24U+48I`. Group counts include every guarded tail. E/3 is the **upper bound** on live triangles.

| Scene | Tier | U | I | W | G₁ | G₂ | E | S | E/3 | Plant B | MiB | Est. scene MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| R | 0 | 61,247 | 3,924 | 6,292 | 885 | 62 | 1,215,540 | 810,036 | 405,180 | 1,658,280 | 1.5815 | 72.84 |
| R | 1 | 133,956 | 7,618 | 18,990 | 1,827 | 120 | 2,393,832 | 1,582,824 | 797,944 | 3,580,608 | 3.4147 | 74.67 |
| R | 2 | 300,134 | 21,270 | 49,666 | 3,952 | 333 | 5,620,644 | 3,187,620 | 1,873,548 | 8,224,176 | 7.8432 | 79.10 |
| N | 0 | 45,584 | 3,965 | 13,760 | 562 | 62 | 1,394,124 | 1,191,372 | 464,708 | 1,284,336 | 1.2248 | 70.06 |
| N | 1 | 104,413 | 6,219 | 40,824 | 1,066 | 98 | 2,506,524 | 2,101,020 | 835,508 | 2,804,424 | 2.6745 | 71.51 |
| N | 2 | 259,351 | 14,617 | 95,200 | 2,645 | 229 | 6,226,476 | 5,009,964 | 2,075,492 | 6,926,040 | 6.6052 | 75.45 |

At T1 R the two tables are 3,214,944 + 365,664 B. N uses 2,505,912 + 298,512 B. The largest single binding, R T2, is 7,203,216 B. Check actual adapter and binding limits and a 128 MiB design ceiling, 65,535 groups per dimension, u32 address products, and any **combined** triangle-ID budget before integration. The tables need no staging index, scratch, extra texture or indirect buffer. A first-order read count for T1 is `(E+S)×(24+48)`, 273.06/316.37 MiB per frame before cache reuse, additional wood mask reads, inactive early-outs and fragments. The standalone N width correction adds up to `26076×24×48=30,039,552 B` of logical ring reads at High. These figures precede caching and are separate from allocation.

The last column substitutes the new tables into the [previous 720p descriptor estimates](../../2026-12-29_astra_4h_ravine_ns_campaign/FINAL_4H_CAMPAIGN_REPORT.md), `73.73+(B−2596352)/2²⁰` or `73.19+(B−4561344)/2²⁰`. Recount the combined revision including all targets, mips, format widths, alignments and ownership. At a 75 MiB real-time ceiling the unchanged R T1 leaves only ~.33 MiB for everything else. **Ultra exceeds that ceiling in both scenes** and is an explicit offline RTX preset. The previous 4,065 unique nonblank transitive line target is also at risk. R started at 4,063. Full merged evaluator imports alone will exceed that target without removals. Report source closure and per-entry compacted WGSL separately. Do not claim a line-budget pass by excluding imports.

**Granular pressure relief.** The tier selects one manifest, with no live per-plant LOD or new switch forest. For the same ABI, removing one prototype saves `24V` bytes, removing a placement saves `48` bytes and `D` invocations per affected view. Removing one T1 palm variant saves 404,496 B but costs diversity. First reclaim bank space by charting the maidenhair tube rows if memory alone fails. If vertex time alone fails, dropping 128 N secondary redwood placements saves 52,224 references per view without touching GI host rows. Preserve all audited near shapes, socket topology and moss UV quotas. Any adjustment regenerates all endpoints, group counts, tests and the receipts.

### Millisecond budgets and forecast

The [clean historical N receipt](../../../out/astra_4h_ravine_ns/final_renders/prof_ns_v7.json) is Apple M4 Metal f32, 60 frames, `contended=false`. Match the ten steady columns to `passes[8:]`. I recomputed the per-frame sum of columns 2 and 4. Its median / nearest-rank p95 are **4.1422 / 4.9512 ms**. The whole frame is **9.4115 / 10.7374 ms**. Neither R final receipt is clean. There is no measured load timing here and no RTX speed extrapolation.

For a falsifiable N point forecast, scale only reference counts on those same frames. With old shadow sᵢ, plant pᵢ and frame fᵢ, `bᵢ=sᵢ S/1943868+pᵢ E/2432796`, `f′ᵢ=fᵢ−sᵢ−pᵢ+bᵢ`. This predicts T0 paired p50/p95 **2.414/2.881 ms**, frame **7.672/8.886**, T1 paired **4.319/5.156**, frame **9.597/10.928**. The model intentionally omits extra mask lookups, branch cost, overdraw changes and material differences. A >15% paired median error rejects the count-only model. Split VS-only, constant-clay and full-material replays before reallocating quality.

| Tier and test adapter, 1280×720 f32, one eye | R / N load p95 ms | R / N paired sun+eye p95 ms | R / N whole frame p95 ms |
|---|---:|---:|---:|
| 0 Fast · Apple M4 Metal | 12 / 15 | 4.0 / 3.7 | 12 / 10 |
| 1 High · Apple M4 Metal | 25 / 28 | 6.4 / 5.8 | 15 / 12 |
| 2 Ultra · RTX 4080 SUPER Vulkan | 45 / 45 | 7.0 / 7.5 | 16.67 / 16.67 |

These are engineering ceilings. Load is the sum of the two new dispatches on the first due frame, excluding compilation, Rest, GI and presentation. Steady growth compute must be **0 dispatches, 0 ms**. At Wave 3 obtain 20 cold load samples and 120 steady frames per camera after warmup. Use only exclusive uncontended receipts under the local scheduler and Loft GPU lock or verified exclusive remote measurement. Record adapter, backend, precision, scene, revision, overrides, camera, resolution, frame count, p50, nearest-rank p95 and contention. Sum timings by frame before quantiles. Count extra work in N solid passes in the whole-frame gate.

## 8. Wave 2 CPU falsification plan

Build one independent CPU verifier in `tools/loft-verify/` in Wave 2. Use an f64 reference for geometry, signed integer control for topology and an f32 mirror with explicit u32 wrap for ABI behavior. Drive it from both scenes' actual authored parameters. Emit the first failing (scene, tier, run, pose, component, stored row, draw reference, seed, expected, observed), plus counts per rejection reason. Treat an empty test population as a failure. The following thresholds are proposed gates. They are not results from a new renderer.

### A. Exhaust the address space first

1. Parse the schedule and WGSL manifests independently. Enumerate **every** load lane, pose and submitted index for all six plans. Poison unused memory and append two canaries. Write multiplicity is one on every row, zero outside. Include the headers and intentional zero slots. Every live pull is in the correct variant, never a header. Require sun indices to match the first S eye indices. Test the zero-sized T0 ribbons, final partial groups, first and last references and one-past-end. A misplaced 32 B stride must fail at row 1.
2. For both windings and all source grids, check `gb_grid(gb_source(j))=j`. For each actual native reference i, compare its source value to the expanded stored row at `gb_grid(i)`. Require identical material, rest position within 5 µm at unit pose, UV within `.5/65535+2e−7`, tone and age within `.5/255+2e−7`, and oct-normal angular error below .00015 rad measured in f64. Fail before packing on a nonfinite value or out-of-domain chart. Exercise bamboo UV reset, palm lid, split pleats, taro hub, orchid lips, spent tissue, both wet bits and star shafts. Include an explicitly reversed palm leaflet in the negative control.
3. Permute tree groups and regular lanes forward, reverse and in 23 seeded shuffles. Barrier only between the two passes. Compare complete packed bytes and rejection masks. Vary anim, cam, dolly and simulated launch order. Require identical tables at fixed tier, seed and Rest. On tier changes require stable common pose keys, rederived offsets and newly evaluated anchors. Verify all N donor rows are inside Fan and no inactive row contributes opacity. Hash by contents, never by allocation address.

### B. Geometry must survive without pigment

| Fixture | Prediction and rejection |
|---|---|
| Split support | `A=(0,0,0),B=(1,0,0),C=(1,2,1),D=(0,1,1)` at `(.75,.25)` gives `w=(.25,.50,.25)` and `P=(.75,.50,.25)`. Bilinear y=.4375 fails. Give A,B,C cover 0,1,.5 and unrelated normal.w. Require H=.625. Test `s=t±2⁻¹⁵`, equality, 0/1, periodic seams, both poles, underside and regenerated 01 charts. Position error ≤10 µm per component within 32 m, positive area, unit interpolated normal. |
| Reverse loads | With b=0, outgoing radii 3 and 4 imply 5 incoming. Test the full continuous-demand identity for every band with absolute error ≤`3e−6 Rbase²` and no child counted twice. |
| Weld | Generate every mask including seam wrap and the highest legal start, and all selected instances. Collapse only chart duplicates carrying the same canonical site. Every closed-shell edge has exactly two opposite uses. Every cut edge has one retained host and one collar use. Require identical f32 endpoint positions at each stitch, no hidden lids, inverted triangles, nonadjacent collar intersections or duplicate cuts. Closed connected tree plus trunk has `V−E+F=2`. A .975R eight-sided control misses the face by 5.112 mm at R=.10 m. Reinsert one parent quad as a second failing control. |
| Frame and root | Require `\|T·E\|<2e−5`, positive handedness, no accidental seam reversal, all authored tips within 10 µm. Test the antipodal guard explicitly. Derive the N trunk side count and band count from `CHARTS[k].zw`, respecting the separate `TREES` slot → tree ID conversion for k=4,5. For each root require buried terminal center by ≥one local radius and at least one internal ring with an exposed point. Reject roots entirely under the bed or floating above it. Distinguish rock penetrations from welded branch cuts. |
| Joints in motion | At 33 phases from 0 to 6 s and both signs of peak a, compare each pinna foot with its posed edge interpolation and each petiole with its true parent ring. Require ≤20 µm positional error, normalized N and actual inverse transpose agreement within .001 rad. Check palm socket and tip rings independently at `crown=1`. The upstream `crown=.7` control must fail the tip comparison. Check all 15 internal bamboo joins and the final cap, four orchid pedicels, each shield hub and each cushion child. |
| Anatomical shape | Count interior samples, continuous midrib and radial supports. Require positive sheet area per blade, two distinct nonzero shoulder stations on each new cedar and redwood scale, and zero `rs_fold` or `rs_diamond` blades in N's new foliage. Allow known zero-area pole triangles in native collapsed rows only, for example the first pleat band at the common hub. Charge their slots and exclude them from area estimates. At T1 expect 33 blades per Sword and 36 scales per Cedar, six salal and 24 alder blades per plant, six tooth valleys on an unbitten 12-band margin. Measure tooth depth after dividing out the analytic envelope and skew. Require the stated modulation and unequal left/right depths. Alias control `cos(8πj/3)=cos(2πj/3)` must fail a four-tooth request. |
| Lighting | With constant irradiance `(Efront,Eback)=(π,0)` return exactly linear albedo before film, `(0,π)` returns the tinted transmission. A .2 channel with .25 transmission must yield .25 from the back. Double tinting gives .05. Flip the camera, then the sun independently. Check UV cofactor sign on a mirrored chart, tiny-determinant fallback, monotone detail fade and range alpha in air and under water. |

### C. Falsify the ecology with numbers

* In a flat patch set `ρ A J/n≥1` and `H=0,1/16,1`. For 65,536 placements expect 0, 16,384 in expectation and 65,536 acceptances. Standard deviation at 1/16 is `√12288=110.85`. With R seed 30491, form 19, ordinals 0…65535, dimensions 16 and 20, the **specific integer fixture** gives **16,489** accepted, mean age draw **.50356959**. First keys are 573775488, 3922282638, 3026444228. Reusing dimension 16 gives .12556628, a strong visible selection bias. The linear scale at 1/16 is .5. This count was evaluated in memory for this blueprint.
* Repeat on two equal-UV triangles with J ratio 4 and `ρ A Jsmall/n=.125`. At H=1 expect acceptance .125 and .50 and equal counts per square metre within five binomial standard deviations. Next saturate the larger face and require the logged shortfall predicted in section 6. Measure bare rock, crest, fading margin and undersides separately.
* Reconstruct all 3,200 old R moss assignments. Confirm zero access to the two missing windows. The T1 replacement proposes 1,536 ID6 pile clusters and 1,024 on ID7's new flank. Log live shoots by chart, depth and species, projected area, repeated nearest-neighbor variant and visible clump count. Force one wet site, one dry site and a rejected cushion. Its four children must all disappear. Compare a flattened, equally green control and a relocated-only old-bank control to the real pile.

### D. Project the actual triangles in software

Use the two scene camera functions with proper near clipping, pixel centers, top-left edges, perspective-correct positions and z-buffered primitive IDs. Save lossless buffers outside `agent_notes/` when implementing. Use a one-sample raster for continuity and 8×8 stratified samples for area. Render bare, old and proposed shapes at the same time and sensor. First planes are IDs, geometric normals, unlit grey, signed height over support and depth. Repeat for every camera, both wind extrema and ±.5 px camera jitter.

| 1280×720 half-open crop | T1 / T2 go/no-go measurement |
|---|---|
| R cam1 left `[0,338)×[220,460)`, lip `[80,625)×[462,578)`, face `[0,550)×[555,715)` | Mask to visible bare support IDs 6,7,8,9 and H≥.15. Require ≥10% of eligible pixels replaced by genuine nearer growth in each crop. From the visible winner accumulate `dot(P−root,Nsupport)` for its parent colony. Require median ≥3 mm, p90 ≥9 mm. On the lip require ≥25 distinct x columns extending the bare outline by ≥2 px. Test an 80 mm lateral camera translation. The flat control must fail relief and extension. |
| R cam1 and R cam0 canopy | Count distinct **visible** families with at least 128 pixels each. Require ≥4 in cam1 and ≥6 across the pair. For the ten largest visible crowns compare isolated, centered, scale-normalized binary masks after aligning the projected principal stalk. Reject any adjacent pair with IoU>.95. Featureless clay must retain a pleat, shield, drooping strap and separated leaflets. Require at least one orchid, maidenhair and bamboo visible across the three views. |
| R cam1 fall `[985,1090)×[145,440)` and N lantern | Retain ≥95% of the baseline visible fall and flame pixels under an ID mask. Keep the clearance shaft unobstructed, no intersection of walk, camera near plane or lantern exclusion. Bound projected canopy area in the old key views to ±15% on the botany-only revision. Track sky connected area independently. For an intentionally reopened canopy use the lighting owner's revised opening mask. |
| N cam2 `[480,780)×[80,260)` | Report frontmost old IDs at the three predicted fork-16 contours, then their new component IDs. Reject disappearance as a cure. For each new resolved (>24 px long, >5 px wide) leaf, require two shoulder stations and an outline fit residual >.5 px from its best four-vertex polygon in an isolated broadside raster. Inspect the actual foreshortened view separately. |
| N cam2 `[894,1074)×[270,486)` and `[760,1010)×[396,580)` | Project visible centerlines at ¼-pixel arc steps, split intervals at actual occluders, and sample the union of that stem's triangles. Within z≤4.5 m require a single 8-connected component per visible interval ≥6 px and no uncovered axial run >1 px. Search within one pixel of the axis. Repeat phase shifts 0…15 divided by 16 px on straight, steep, grazing, curved and end-on fixtures. The unexpanded .2135 px control should break. |

For width separately, a transverse square with `z=2, f=808.573, κ=0` requires `rmin=2.18867 mm` for 1.25 px. Compare the isolated expanded silhouette with the physical 8×8 estimate. Reject an average **added** width above 1.55 px or growth in the physical shadow, GI or leaf width. If apparent weight fails, use the combined fractional path. For that path require integrated per-segment area within 1% or .02 px², whichever is larger, of an independent double polygon clip, zero contribution behind a fully opaque occluder, and no doubled stem at a shared bend. Loss of subpixel contrast in the display transform is a separate failure.

### E. Verify Loft offline, then hand off

After the complete Wave 2 implementation, use the repository scheduler for resource-heavy work. For each of the two scene paths and `t=0,1,2`, the planned CPU-only check is `target/lab/loft check "$scene" --offline --json --set botany_tier="$t"`. Also test rejection of an out-of-range tier. Inspect the [actual CLI fields](../../../crates/loft-cli/src/main.rs#L31) and [trigger encoding](../../../crates/loft-passes/src/telemetry.rs#L49). Require `ok`, no WGSL holes, both named growth entries in `l0_static.passes` with `kind=compute, trigger=on_load, shmem_bytes=0, det=true`, and all passes deterministic. Require 19 passes on the isolated baseline. Recount combined plans. Check effective table strides, limits, compiled override, no cross-trigger fusion or new crate code. A green static det field alone cannot prove correct disjoint ownership.

**Release evidence belongs to a later GPU wave.** On each named adapter run two independent cold processes per camera, tier and fixed time. Compare raw frame and plant hashes within the same adapter, backend, precision, revision and settings, with every camera represented. Require zero mismatches and the timing gates in section 7. Cross-vendor transcendental results have no bitwise guarantee here. Compare topology, bounds and geometry tolerances across adapters. If a tier fails, retain the current scenes and report the first violated invariant before changing the manifest. Wave 1 leaves the implementation, new captures, timing and visual approvals open.
