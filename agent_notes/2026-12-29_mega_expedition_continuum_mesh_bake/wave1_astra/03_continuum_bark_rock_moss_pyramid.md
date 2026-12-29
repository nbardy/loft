# Recover the bark, expose the stone, root the moss

**Astra-W1-3 · Wave 1 design · 29 December 2026 · source anchor `72e1bb98`**  
For the Wave 2 material, mesh, botany and lighting owners. This is a design and CPU diagnosis. The two WGSL modules below are proposed. No new GPU timings, shader compilation or renders were taken.

**Decision.** Keep the existing rest mesh as the source of physical scale. Measure arc length around each stem. Sample the original cedar, granite, limestone and moss studies in metres through one size-aware linear-moment reader. Grow a real fringe from the same habitat as the velvet. Make **`--set MAT_TIER=0`** the default and first isolated M4 probe. Reserve **1** for the 512² study and **2** for close inspection. Only 0 fits the previous 75 MiB estimate, and the full donor imports exceed the separate Ravine source cap at all three tiers (§7). This one structural parameter controls allocation, work and sampling. No camera or material-quality sliders.

**Predictions to falsify.** On tree 0, the transverse scale of the unwarped donor at ring 3 will go from 0.943–2.929 metres of surface per chart metre to 1 along every mesh edge. At Ravine cam1 (260,100) a 4 mm rock texel will become 0.75 mm at T1. At (210,640) the closest moss will acquire resolved millimetre relief and nearby shoot roots even at T0. A mip bias alone will change neither L0 defect. All new passes must report `det: true`, 0 B workgroup storage, zero shader holes and no writes under `crates/`. The tests below distinguish numerical predictions, visual goals and timing ceilings.

## 1. What the current images actually sample

I inspected the saved native 1280×720 [Ravine cam1](../../../out/astra_4h_ravine_ns/final_renders/ravine_loft_cam1.png), [North Shore cam0](../../../out/astra_4h_ravine_ns/final_renders/ns_v7_cam0.png) and [cam2](../../../out/astra_4h_ravine_ns/final_renders/ns_v7_cam2.png). The vertical brown bands run through the left foreground bole and the cam2 right tree. In the gorge the near green strokes turn with the boulder, while even the exposed upper-left mineral face is soft. The [previous audit](../../2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md) also flags upper-left stone in cam0. Retain both cameras in review.

### 1.1 North Shore v7

* `scenes/north_shore_v7/north_shore_v7.loft:7–13,27–35` selects `habitat_bake`. `site_common.wgsl:181–202` and `world_passes.wgsl:82–112,173–225` show real flutes already. Kind 4 covers tree IDs 0, 1, 6 and 16 with 72 sectors × 20 side bands, using `stdlib/botany/trunk_relief.wgsl:3–32`. Kind 5 uses 24×10 and a five-fold foot plus ribs. Kind 6 is the bowed log. The identity remap through `TREES` matters. `leaf_fs` uses `rs_bark_fibers` on organ 14 limbs only (`world_passes:625–628`).
* `solid_index → solid_vs → substrate` (`world_passes:302–359,428–438`) sends **all three** to `hp_read(...,1u,f.uv,fp)`. For turn t and vertical parameter v, `s=v(.22+.78v)`, `V=H s`, `U=t Cq`, `Cq=.512 max(1,round(2πr₀/.512))`. V is already height in metres. The log uses chord length and a nominal 0.25 m radius. Ring endpoints wrap, but the same unseeded page repeats at each integral turn subdivision and each 1.024 m rise. Fan spokes all meet U=0 at constant V. The point at the pole has no cylindrical tangent.
* At constant height, with radial distance r(θ), the stretch is `ds/dU = 2π sqrt(r²+rθ²)/Cq`. The actual polygon measure is `|p[j+1]−p[j]| B/Cq` for B sectors. The normal assumes a unit metric in both directions. `cross(n,axis)` agrees with increasing v7 azimuth `(cos θ,0,sin θ)`. Switching blindly to `continuum_bark_cylinder` reverses the angular convention. The LOD sees just `256 fp/.512`, even in V where the pitch is twice as large. `1/f.clip.w` is valid forward depth in this fragment stage.
* Tree 0 has r₀=.56 m and H=17 m. Cq=3.584 m means **7 identical copies around, 16.60 up**. Discarding fluting would predict stretch .982 at the base and .245 at the top. I replayed `timber_node` on CPU with unsigned 32-bit lattice hashing and real-valued geometry. These are estimates for the polygon rings, independent of camera and occlusion. Ring 0 includes buried wood.

| Side ring | h in m | Measured chord sum in m | Old stretch min / mean / max |
|---:|---:|---:|---:|
| 0 | 0 | 7.859 | 1.037 / 2.193 / 5.351 |
| 3 | .85935 | 5.184 | .943 / 1.447 / 2.929 |
| 5 | 1.76375 | 4.172 | .870 / 1.164 / 2.277 |
| 10 | 5.185 | 3.270 | .672 / .912 / 1.562 |
| 20 | 17 | 1.424 | .223 / .397 / .987 |

* `habitat_bake.wgsl:74–95,147–170` builds `hp_strip` and three vertical noise lattices. Nominal bundle, fibre and grain pitches are **39.38×341.33, 13.84×170.67 and 5.51×60.24 mm** before stretch. Even at correct scale that is a comb. The RGB palette is a ramp of one scalar. Missing are the finite forked fissure, raised lip, exposed lamina, damp bast, weathered shoulder and oblique rolled callus of `continuum_bark.wgsl:40–147,199–262`. Missing too are the 13×83 and 5.3×34 mm slips, transverse abrasion, 47×171 mm checks, cinnamon bast and silver rind of `textures/bark_wood_study.wgsl:37–41,61–113`. Stock v6 actually called `wood_finish(0u,…)`, coastal and Aji granite and moss in `scenes/north_shore_v6/craft_bake.wgsl:96–123`, with optional scan branches. V7 bypasses those donors.
* `world_passes:436–485` calls page 0 for boulders, cobbles and carved stone. Despite the granite comment it dispatches `hp_karst`. Lantern kinds 7–9 shrink the pattern by 2.35, use slope gain .27 instead of .77, then **overwrite** RGB and roughness with chip/height tones. Swapping the producer alone cannot restore granite. Keep the carved silhouette, eave, occlusion and wick seat, and remove that replacement.

### 1.2 Ravine cam1, by pixel

`scenes/ravine_loft/ravine_common.wgsl:56–87` gives eye (.68,.92,2.05), aim (−1.28,.42,−1.85), vertical FOV 43°, dolly 0. The front-facing pixel pitch at 720p is `2 tan(21.5°) z /720 = .0010942 z` metres. The old scalar divides it by `sqrt(max(.12,abs(n·v)))`. I intersected pixel-centre rays with the triangulated near boulders using `ravine_gorge.wgsl:6–47,137–141,164–174,203–230`. This in-memory CPU check used f64 geometry, integer lattice hash and an f32 approximation to the fractional hash. All listed triangle vertices are above water. It predicts the opaque substrate, without testing foliage or final visibility. Coordinates are zero-based from top left. Axes are the singular lengths of the triangle differential in §4, before box projection.

| Pixel | Chart = 5 + rock index | Quad | Forward z, m | True minor / major, mm | Old fp, mm | Dominant plane weight | Old continuous LOD |
|---|---:|---|---:|---:|---:|---|---|
| 260,100 | 7 | 38,15 | 1.871 | 1.860 / 2.151 | 2.163 | X .995 | rock 0 |
| 80,310 | 7 | 39,19 | 1.550 | 1.481 / 1.865 | 1.895 | X .865 | moss .372 |
| 210,640 | 6 | 35,7 | .976 | .940 / 1.577 | 1.393 | Y .995 | moss 0 |
| 530,620 | 6 | 35,9 | 1.114 | 1.210 / 3.179 | 2.064 | Y >.999 | moss .495 |

1. Both scenes allocate a five-wide 1280×256 raw image and two 2000×272 RGBA16F atlases. `habitat_pages.wgsl:12–79` has six levels through 8². With `w=256 fp/min(period)`, `λ=clamp(log₂(max(1,w))−.55,0,5)`, interp=`S(.30,.70,fract λ)`. Slopes fade across w=32…64. Rock is 1.024 m/256 = **4 mm** with finest nominal 128-cell grit at 8 mm. At (260,100) one texel spans roughly 1.86–2.15 px before box projection (1.92–2.24 px in the dominant X cut). No finer rock sample exists. Neither the slope fade nor excessive mip level explains this face.
2. `habitat_bake:98–113` supplies 1 mm moss texels, broad cushions and two elongated nap fields, 96×32 and transposed 112×40, giving 2.67×8 and 6.40×2.29 mm. Multiplying height detail by 2.90 cannot create pinnae, occlusion or silhouette. Biplanar `q=n⁴, w=q−min(q)` blends unrelated zy/xz/xy cuts with a third at the tie. Equal independent cuts halve contrast variance. At the two .995 probes a **single** cut dominates. The directional streaks and absent fine geometry survive even perfect plane selection. At (530,620) the same scalar overfilters the short axis and underestimates the long one.
3. `ravine_gorge:193–230,261–296` interpolates vertex habitat on 40×33 near boulders and 120×80 walls (nominal 212×175 mm wall cells). Above `i.p.w=.012`, `c=S(.28,.73,i.p.w+.72(grain3(3.73p)−.5)+.54(m.height−.5))`. Mip-dependent height moves the colony. For c≤.97 the code mixes already normalized normals and perceptual roughness by c/.97. `hp_reduce` (`habitat_bake:189–247`) recomputes `.49g/sqrt(.009 scale+g·g)` on opposite-block differences, with scale `span^.59` for rock/moss and `span²` otherwise. It estimates lost energy per level. This nonlinear slope is generally different from the average base slope. Once Q has been discarded, adjacent levels, projections and cover cannot recover cancellation variance.
4. **There are shoots, but none can root on the sampled foreground quad.** `understory.wgsl:31–67,202–209` and `ravine_botany.wgsl:130–143` supply 2,048 leafy and 1,152 feather instances. Special shelves target charts 5/7. Chart 6 candidates have `u=fract(−.07+.36h.x)`, hence u∈[0,.29]∪[.93,1). Quad 35 occupies [.875,.900]. The other sampled moss at (80,310) lies in chart 7 row 19, v∈[19/33,20/33]. Current chart 7 proposals have v≤.46. Both near faces are excluded for different reasons. See the [independent triangle replay](06_code_math_forensics_audit.md) for adjacent pixels. The placement rim score uses cam0's eye. The shadow draw ends before quad 213028, exactly where the tufts begin. A neighboring blade may overhang the quad. The chart exclusion is about roots.
5. `ravine_water_and_post:245–277` uses `shore_resolve:147–163` depth/medium AA with at most .35 neighbor weight. Additional smoothing is water-specific, and air blending starts beyond 4.5 m. Inspect a raw pre-AA crop too. At `ravine_gorge:164–174` only rock index 6 gets the fourth norm, so index 3 still has a hard max crease and index 4 is remapped to a 32×17 mesh. Neither is the rock hit at (260,100). The waterline sliver has a separate cause, an abrupt coat switch at h=0 in `river_interface:32–39`. `docs/ravine/materials.md §§1–4` describes the reference's 1024²×20 array and 128³ carbonate. Neither is allocated by `ravine_loft.loft:1–42`.

## 2. One build parameter, two shared modules

Use genuine **stage-0 storage capacities**. `docs/spec/loft.lark:37` allows literal or view-relative target sizes. A shader override cannot resize an attachment. `crates/loft-passes/src/authored_compute.rs:184–227,379–403` and `frame_pass.rs:203–218` already evaluate table sizes, dispatch extents and WGSL overrides. Put the following at each scene root, preserving its existing scene WGSL path. Example for North Shore, with the corresponding Ravine differences below.

```loft
param MAT_TIER: u = 0 in 0..2
const N: u = 256u << MAT_TIER
const Chain: u = (4u*N*N-1u)/3u
use wgsl "../../stdlib/materials/continuum_nature_bake.wgsl" as pg override { MAT_TIER: MAT_TIER }
use wgsl "world_passes.wgsl" as s override { MAT_TIER: MAT_TIER }
struct ContinuumRow { w0:u, w1:u, w2:u, w3:u, w4:u }
struct CnSolidRow { field:u, gxy:u, gzxx:u, xyxz:u, yyyz:u, zz0:u }
struct CnRing { arc:f, perimeter:f, station:f }
struct CnFork { site:v4 }
```

* North Shore allocates `table(Nature,row: ContinuumRow,capacity: 174762u+4u*Chain)`, `Rings` with 11,157 CnRing rows and `Forks` with 60 CnFork rows. Ravine uses `ravine_loft.wgsl`, `174762u+2u*Chain` and `table(Carbonate,row: CnSolidRow,capacity: 1u+299592u*(MAT_TIER >> 1u))`. T0/1 have a single ABI sentinel and **no solid lookups**. The North Shore entry never references Carbonate. Both retain Linear for other scene textures. Remove old Raw, Pigment, Relief, their schedule reads/writes and both old bake passes.
* `MAT_TIER` is an integer specialization, outside the float camera slots. Reject unsupported values. Reload the scene on change. Never feed it through `--live`. `build for` expansion precedes CLI specialization (`loft-passes/src/pipeline/mod.rs:15–24`). Unroll a fixed 1..11 and let each dispatch test the actual level. Bake and read must receive the **same** override. No tier-specific WGSL forks.
* `stdlib/materials/continuum_nature_pages.wgsl` owns the read declarations, donor adapters, metric projection, raw moments and finish. The shared `hash₃` belongs in the reader since both live moss and the M5 generator use it. `continuum_nature_bake.wgsl` imports the reader and adds the write declarations, dispatches and the M5 generator. Use `//@import` throughout, one DAG, no template holes in the new graph. Existing `habitat_pages` retains the shared wet light helpers. Only the bake root imports `habitat_bake` for its sand and gravel evaluators. Naga compacts the unused entry points and globals. Keep `hp_bark/hp_karst/hp_moss` unreachable from both new roots' selected entries.

### Concrete WGSL ABI

The following are declarations and function signatures for Wave 2. The comments divide the modules. Use the original `ContinuumRow`, `ContinuumTexel`, `MaterialFootprint`, `BarkCut`, `GraniteSurface` and `HpSample` types. Only storage rows cross the host boundary. Globals use distinct binding numbers even before per-entry compaction.

```wgsl
// continuum_nature_pages.wgsl
override MAT_TIER: u32 = 0u;
fn cn_side() -> u32 { return 256u << MAT_TIER; }
struct CnSolidRow { field:u32, gxy:u32, gzxx:u32, xyxz:u32, yyyz:u32, zz0:u32 }
@group(1) @binding(2) var<storage,read> Nature: array<ContinuumRow>;
@group(1) @binding(3) var<storage,read> Carbonate: array<CnSolidRow>;
fn continuum_load(i:u32) -> ContinuumRow { return Nature[i]; }

struct CnHit {
    p_m:vec3f, ng:vec3f, fp:MaterialFootprint, seed:u32,
    clearance_m:f32, moisture:f32, retention:f32
}
struct CnStem {
    lps:vec3f, d_lps:mat2x3f, reference_m:f32, columns:u32,
    collar:BarkCut, redwood:bool
}
struct CnSurface {
    albedo:vec3f, ao:f32, normal:vec3f, rough:f32, height_m:f32,
    pore:f32, moss:f32, flake_n:vec3f, flake_area:f32
}

// continuum_nature_bake.wgsl
override CN_LEVEL: u32 = 1u;
@group(2) @binding(2) var<storage,read_write> NatureOut: array<ContinuumRow>;
@group(2) @binding(3) var<storage,read_write> CarbonateOut: array<CnSolidRow>;

// North Shore scene adapter only
struct CnRing { arc:f32, perimeter:f32, station:f32 }
struct CnFork { site:vec4f }
@group(1) @binding(4) var<storage,read> Rings: array<CnRing>;
@group(1) @binding(5) var<storage,read> Forks: array<CnFork>;
@group(2) @binding(4) var<storage,read_write> RingsOut: array<CnRing>;
@group(2) @binding(5) var<storage,read_write> ForksOut: array<CnFork>;
```

```wgsl
fn cn_read(slot:u32, uv:vec2f, dx_tex:vec2f, dy_tex:vec2f) -> ContinuumTexel
fn cn_bark(hit:CnHit, stem:CnStem) -> ContinuumTexel
struct CnGranite { texel:ContinuumTexel, base_n:vec3f }
fn cn_granite(hit:CnHit, dressed:bool, quarry_m:f32) -> CnGranite
fn cn_karst(hit:CnHit, joint:vec4f, d_joint:vec2f) -> ContinuumTexel
fn cn_moss(hit:CnHit, cover:f32) -> ContinuumTexel
fn cn_finish(hit:CnHit, base:ContinuumTexel, pad:ContinuumTexel,
             cover:f32, base_depth_m:f32, flake_area:f32, base_n:vec3f) -> CnSurface
```

All handler outputs use `continuum_surface_frame(hit.ng)` and absolute linear RGB. For granite, pass `.texel`, `.14·texel.second_mask.w` and `.base_n` (the macro tilt) to `cn_finish`. It can compute coverage and flake normal after resolving the final normal. For every other surface pass area 0 and ng. `base_depth_m` is the D for the pore conversion in §4. `CnStem.d_lps` holds the derivative of (l,P,s) in the common frame, and its collar slope is already in that frame. For zero cover use `pad=base` without a canopy read. For unit cover bypass the base work, set `base=pad`, area 0 and `base_depth_m=.04`. These finite operands avoid propagating uninitialized lanes. A thin exhaustive scene switch maps known IDs to these calls. Use a named bare-bed variant, validate slot/ID producers on CPU and reject unmapped IDs there. Rest positions, lengths and gradients use metres, +Y up, unit normals. Draw uses `reads [Nature,…]`, adding `Carbonate` only to the gorge and `Rings,Forks` only to North Shore terrain. Bind `writes [Nature as NatureOut]` on the bake. A reduction reads through its **one** read_write declaration. Keep `Carbonate` statically referenced in the tier-guarded gorge branch. The override takes the no-fetch path at T0/1. Never declare the same static table twice in a pass.

### Scene adapters

Use these extra varyings on the colour draws. Keep existing locations 0…5 at North Shore and 0…2 at Ravine. All quantities marked flat must be identical for all three invocations of a triangle. Build them from a **fixed first vertex**, regardless of which vertex is provoking. Float fields without a flat marker use perspective interpolation.

| Scene | New locations | Meaning |
|---|---|---|
| NS | 6 vec3f, 7 flat vec3f, 8 and 9 flat vec3f, 10 flat vec2u | (l,P,s), outward rest face normal, two columns of ∂(l,P,s)/∂T, (K,side flag). Set flag 0 for cap fans and nonwood. Recover tree from existing key. |
| RV | 3 flat vec3f, 4 flat vec3f, 5 and 6 flat vec3f, 7 vec2f, 8 flat vec2f | Shown and rest face normals, rows of TᵀP(EᵀE)⁻¹Eᵀ, (φ,p₀.y), ∂φ/∂T. Geometry with its own main joint supplies signed d in the phase lane and its derivative instead, evaluating strength/fill/wear on the rest surface. |

Here T,P,E are §4 edge and frame matrices. Use a zero normal as the explicit singular-triangle marker before normalization. T is the first two columns of `continuum_surface_frame(rest_face_normal)`. For the shore frame X is already in T on every non-flame surface. For the gorge multiply the two flat rows by xᵢ to obtain each column of X. The smooth-frame mapping in §4 then applies to both scenes. Send the same p, ng, sample scale, mean-water clearance, moisture and retention into all handlers. `cn_moss` returns an unweighted pad. Cover c is applied once in `cn_finish`. `cn_rings` reads Rest and writes RingsOut. `cn_forks` reads Rest and Rings and writes ForksOut. Include Rest in the attachment pass for the real `branch_fork` skin lookup. No target participates in either planar seed or reduction. If `inject_cs` takes terminal means, remove all obsolete texture and sampler declarations in that pass that become unreachable.

### Link the actual source

1. Import `continuum.wgsl`, `../noise/{value3,grad_deriv,ridged_spectra,bcc_field}.wgsl`, `../textures/{micro_filter,micro_atoms}.wgsl`, `dfg_lut.wgsl` before `openpbr.wgsl`, `micro_surface.wgsl`, `../textures/{bark_wood_study,granite_study,moss_study,study_observation}.wgsl`, the observers as detailed below, `continuum_bark.wgsl`, `continuum_granite.wgsl`, `continuum_driftwood.wgsl`, `karst.wgsl` and `habitat_pages.wgsl`. Use canonical paths to deduplicate value3 and wet helpers. Only the explicit-differential study functions may be reachable. The raster wrappers contain derivatives.
2. **Resolve a real duplicate symbol pair.** `bark_observation:29–33` and `granite_observation:50–54` both define `study_native_texel` and `study_fine_origin`. Import aliases are erased before parsing (`naga_link.rs:531–565,680`). For Wave 2 move the body of `study_bark_texel` unchanged into a uniquely named `wood_observe` in `bark_wood_study` with a self-contained return record `{color:vec3f,slope:vec2f,height_m:f32,r4:f32,phase:vec2f}`. Keep the old bark observer as a thin conversion to StudyObservation plus its two original callbacks. This keeps legacy text-template users and standalone wood studies valid. Import only **granite_observation** into the combined root. Both the old bark observer and Nature must call exactly that same wood body. No replicated cedar recipe. Test the legacy wrappers explicitly.
3. Use the size-independent parts of Continuum. The fixed functions in `continuum:21–24,77–99,278–301`, `study_observation:15–94` and `continuum_granite:229–309` assume 256, terminal 8 or a particular pair of banks. Keep their existing contracts for existing consumers. The new roots never call those readers or the legacy `study_chart` callback, which would have the wrong generic observer here. Reuse the cut primitives, projection math, material optical composition, physical observations and PSD reconstruction. Factor the cedar composition around lines 231–262 and granite finish around 344–366 into pure helpers shared with their original wrappers, exposing **unfolded** channels for Nature. Preserve legacy results. The new sampling policy replaces only bank-dependent work. `continuum_load` is the actual indexed row reader, followed by the codec below.


## 3. Layout and deterministic bake

Let `S(a,b,x) = t²(3−2t)`, `t=saturate((x−a)/(b−a))`. Define `N=256·2^MAT_TIER`, `F(n)=(4n²−1)/3`, `d=n>>ℓ`. All chains **include 1×1**. For a page with side n the valid addresses are

```text
B(s) = 87381 s                        for s < 2
     = 174762 + (s−2) F(N)            otherwise
I(s,ℓ,x,y) = B(s) + 4(n²−d²)/3 + y d + x       0 ≤ x,y < d, 0 ≤ ℓ ≤ log₂ n
```

| Slot | Actual observation | Edge L in m | T0 / T1 / T2 pitch in mm |
|---|---|---:|---|
| 0 both | periodic sand | .512 | 2 / 2 / 2 |
| 1 both | periodic gravel | 1.024 | 4 / 4 / 4 |
| 2 both | moss canopy | .256 | 1 / .5 / .25 |
| 3 North Shore | old growth cedar | .512 | 2 / 1 / .5 |
| 3 Ravine | dry karst | .384 | 1.5 / .75 / .375 |
| 4 North Shore | coastal granite | .256 | 1 / .5 / .25 |
| 5 North Shore | dressed Aji | .192 | .75 / .375 / .1875 |

The tier pays for the four requested families. Keep both sediment pitches fixed to avoid converting 2M extra level-zero bed samples at T2. The first two slots are common to keep bed IDs stable, including gravel in the gorge's far bed. Never use a scene ID as a slot. All chart scales stay fixed as tier changes.

### Observations and bits

Deposit a sample with dry colour A, intrinsic cavity o, height H in metres, slope μ=∂H/∂q, raw second moment Q and intrinsic R. Set `Q=μμᵀ` for one resolved point and `R=r⁴+L₀` where L₀ is only any **already folded** loss from the donor. Represent a filtered sample as three vec4s. Here `a` is mean mica coverage in granite and zero elsewhere.

| ContinuumTexel | Components | Row (little lanes first) |
|---|---|---|
| pigment_phase | A.r, A.g, A.b, o | w0 = pack4x8unorm |
| slope_height_r4 | μu, μv, H, R | w1 = half2(μu,μv), w2 = half2(H,R) |
| second_mask | Quu, Quv, Qvv, a | w3 = half2(Quu,Quv), w4 = half2(Qvv,a) |

Use `floor(255·saturate(x)+.5)` per byte and shifts 0,8,16,24 for a reproducible UNORM tie convention. Use `continuum_pack_half2` and its inverse for the rest. The existing `continuum_unpack_texel` interprets w0 as signed pigment residual. **Use a separate absolute decoder**. Only the original optical helpers expecting a residual see A−.25. Keep signed cross terms, no f16 feature, gamma, metalness, normal XY encoding or wet RGB. A row is 20 B, stride 20, alignment 4. Quantization is at each completed row. Check all inputs for finite range in the CPU reference. The mip invariant holds before packing, with the per-level rounding budget in §8.

For texel i and subcell j in [0,b)² use `u=(i+(j+.5)/b)/n`, `δ=L/(bn)`, `q=origin+L(u−.5)`. Choose b=2 for slots 0/1 at every tier and for the other slots at T0, b=1 otherwise. Use origin (.089,.149) for granite, zero elsewhere. At T0 this deposits the **same four physical observations** as a T1 2×2 block. Use the identical subcell step δ in those donor calls. Enumerate x fastest. Average the full vectors, including pointwise outer products. Never form Q from a block mean.

For beds call only `hp_sand(u)` or `hp_gravel(u)`. Use `A=hp_albedo(3+s,raw)`, `o=raw.z`, `R=raw.w`, `H=D(raw.x−.5)`, D=.006 or .025 m, and symmetric differences `[H(fract(u+eᵢδ/L))−H(fract(u−eᵢδ/L))]/(2δ)`. The two amplitudes are proposed calibrations. Apply `ri_pebble3d` only on the near sediment branch, with the current .045–.070 m fade and .032–.070 m coarse gravel transition. Preserve the North Shore duff mask and Ravine bed colour grading. `alluvium:129–204` and `stream_sand:150–222` already own loss, submerged response or wet coats and premultiplied layering. Adding their full shaded endpoints here would charge those terms twice.

For all levels ℓ>0, read child rows at `2(x,y)+(00,10,01,11)` from ℓ−1 through NatureOut. Decode each and write `pack((((a+b)+c)+d)·.25)`. Use the stored R unchanged apart from averaging. No normal reconstruction, per-level height difference, contrast stretch or parallel accumulation. Exactly one writer owns each result.

### Load passes

Use these entry points with `@builtin(global_invocation_id) id:vec3u`. All are `@compute`, `on load`. Dimensions in the last column are **groups**. Bounds checks precede access. Each dispatch boundary publishes its output to the next pass.

| Entry | Workgroup | Groups and responsibility |
|---|---|---|
| pg::cn_seed_bed | 8,8,1 | 32,32,2. s=id.z |
| pg::cn_seed_forest or pg::cn_seed_gorge | 8,8,1 | N/8,N/8,4 or 2. s=2+id.z. Switch once to the donor |
| pg::cn_reduce | 8,8,1 | g,g,6 or 4 for each ℓ=1…10. g=ceil(max(1,N>>ℓ)/8) |
| s::cn_rings | 64,1,1 | 5,1,1. 285 ordered ring scans after Rest |
| s::cn_forks | 64,1,1 | 1,1,1. 60 attachments after Rings and Rest |
| pg::cn_solid_seed, pg::cn_solid_grad | 4,4,4 | Ravine 16³ each at T2 |
| pg::cn_solid_reduce | 4,4,4 | Ravine ceil((64>>ℓ)/4)³ per level ℓ=1…6 at T2 |

For the solid use `1+((MAT_TIER>>1)·(g−1))` groups per axis. For T0/1 only seed thread (0,0,0) writes the zero sentinel. The other threads and subsequent entries exit before any volume indexing. For the planar reductions return if `n>>CN_LEVEL==0` or outside d. Example from the North Shore schedule, giving every expanded pass its normal generated identity. `CN_LEVEL` is internal to the loop, never a public quality control.

```loft
build for mip in 1..11 {
  pass nature_level on load writes [Nature as NatureOut] {
    dispatch(pg::cn_reduce,
      v3(f32((((N-1u)>>mip)+8u)/8u), f32((((N-1u)>>mip)+8u)/8u), 6.0),
      CN_LEVEL: mip)
  }
}
```

In the two current 18-pass schedules remove 2 passes, add 2+10, then 2 (North Shore, total 30) or 8 (gorge, total 36). No per-frame bake. Change Ravine `inject_cs` and its transitive geology reads to `Nature` before removing the old images. At the .30 m voxel scale take the terminal colour and cavity with the same macro grade and cover, skipping fine slopes, volume and pinnae. Match North Shore's injection palette to the graded mean. Retain Rest, Flora and the optical water pass. No material allocation per camera, pass or light. `ecology/surface_bake.wgsl` is a useful precedent for exposing physical site variables. Its workgroup arrays alone cost `256(4+16+16)=9216` B. Import none of that scratch path. Every new kernel uses private scalars, no atomics, shared arrays, implicit derivatives, implicit texture LOD or subgroup operations. `det:true` is the Loft reflection requirement. Cross-vendor floating-point identity is a separate measurement.

## 4. Read in metres, preserve directional variance

### Footprint from the projected triangle

Use the same three rest corners as the submitted triangle, starting at `i−i%3` via `solid_index` or `vertex_record`. Let P be its two 3D rest edge columns, E the two shown edge columns after any `sr_apparent_lift_y`, f the unit camera forward, z the forward depth of the interpolated shown position x. In perspective `z=1/frag_position.w` for these projections. Use the actual projection's right/up and FOV. For image dimensions W,Hᵥ,

```text
d = (x−eye)/z                      dot(d,f)=1
bₓ =  2 tan(FOVy/2) aspect right / W
bᵧ = −2 tan(FOVy/2) up / Hᵥ
nₜ = normalize(E₀ × E₁)
xᵢ = z [ bᵢ − d (nₜ·bᵢ)/(nₜ·d) ]
pᵢ = P (EᵀE)⁻¹ Eᵀ xᵢ              i = x,y
```

This is the local derivative of barycentric interpolation on the **actual** plane. On dry static triangles use pᵢ=xᵢ. Pass flat nₜ plus the two rows mapping shown tangents to the rest triangle frame, or the equivalent precomposed map. Recover d from pixel centre and the camera if shown x is unavailable. Keep the material at p_rest through swell or sway. Reject a degenerate Gram determinant `det ≤ 10⁻¹² trace²` or `|nₜ·d|<10⁻⁵` to a named terminal sample before inversion. In WGSL expand the symmetric 2×2 inverse explicitly. No speculative divide inside `select`. The fragment derivatives prohibited by `naga_reflect.rs:110–119,179` are unnecessary.

Work first in the rest triangle frame T with columns t₀,t₁ and consistent outward normal. The 2×2 screen-to-rest differential is `X=Tᵀ[pₓ pᵧ]`. Use the two singular values in metres for `width_m,min_axis_m`. Rotate T and the differential onto ng by the shortest normal rotation for shading, then express slopes in `continuum_surface_frame(ng)`. Never foreshorten X a second time by projecting on the smoothed normal. Carry a flat per-triangle chart derivative for wood. For a chart whose corner coordinates have edge differences U, `J=U(PᵀP)⁻¹PᵀT`. A chart on a static box plane uses the first two rows of `transpose(continuum_box_basis(axis,ng))·T`. Use the normalized `granite_chart_weights(ng)` for rock and moss. Reorient an upright wall chart so its second coordinate increases up. Signed permutations multiply J too. All donor rotations and bend derivatives participate in J before either LOD or slope calculation.

### Sampling and seamless placement

For physical mapping q use `D=(n/L)JX=[dx_tex dy_tex]`. Get `σ₊=continuum_major_axis(dot(D₀,D₀),dot(D₀,D₁),dot(D₁,D₁))`, `σ₋=|det D|/max(σ₊,10⁻³⁰)`. The principal **texture** direction e is the unit longer of `(Cxy,σ₊²−Cxx)` and `(σ₊²−Cyy,Cxy)` for `C=DDᵀ`. At a tie with zero vectors use (1,0). For k=1,2,4 define

```text
λk = clamp(log₂ max(1,σ₋,σ₊/k), 0, log₂ n)
Ak = mean over j=0…k−1 of trilinear(uv + ((j+.5)/k−.5) σ₊ e/n, λk)
r  = clamp(σ₊/max(1,σ₋),1,4)
A  = mix(A1,A2,S(1,2,r)) for r≤2, else mix(A2,A4,S(2,4,r))
```

Skip zero-weight paths. Worst transition uses 6 taps, not a hard 4→1 pop. Each level uses bilinear weights on `d·uv−.5`. Blend adjacent levels linearly with `fract λ`, read exactly one row at terminal. Wrap integer coordinates by `& (d−1)` only for periodic bed. For natural donors clamp addresses and blend each Ak to terminal with `S(.40,.50,max(abs(uv−.5)) + (.5σ₊+2^λk)/n)` before touching a border. Use the same terminal weight on any native correction. This prevents the end of a planar observation reappearing as an unrelated start.

To cover an unbounded plane use overlapping windows of real donor coordinates. Per axis let stride h=.58L, u=q/h, j=floor(u). Centres j and j+1 get weights `1−S(.39,.61,fract u)` and its complement. Multiply the two axes, skip exact zeroes. For centre k use `hash=continuum_hash(continuum_hash(bitcast<u32>(k.x)^seed)^bitcast<u32>(k.y))`, `r=unpack4x8unorm(hash)`, and `uv=.5+O(q−kh)/L+.08(r.xy−.5)`. O is a quarter-turn indexed by `continuum_hash(hash)&3` for isotropic coastal minerals or moss, identity for wood, dressed cuts and stratified deposits. The maximum coordinate excursion is `.61·.58+.04=.3938`. At most four windows are live and the uniform-area mean is `1.22²=1.4884`. Use the **same** `origin+L(uv−.5)` for magnified native probes. These are coverage weights over independent observations. Do not differentiate their arbitrary height offsets. The live cuts and compact tuft profiles below are physical displacements with actual gradients.

### Linear arithmetic through the final cover

* Transform each sample **before** mixing. With relief gain a and chart Jacobian J, call `continuum_pullback(t,aJ)` for `μ'=aJᵀμ`, `Q'=a²JᵀQJ` and scale height by a. Keep intrinsic R in the source material convention. Apply the same change of basis to all contributions.
* For an additive deterministic slope b and independent unresolved covariance V update `Q←Q+μbᵀ+bμᵀ+bbᵀ+V` with the **old** μ, then `μ←μ+b`. For an analytic band of gain g use b=g∇H and `V=(1−g²)Σ`. Only distinct bands get this addition.
* Mix normalized nonnegative weights on all raw fields through texel, mip, patch, plane and cover. A two-material mix with fraction c then has `C=(1−c)C₀+cC₁+c(1−c)(μ₁−μ₀)(μ₁−μ₀)ᵀ`. This last term is exactly what interpolation of normalized normals loses.
* Call `continuum_reconstruct_moments` once at the material exit. It projects `Q−μμᵀ` to PSD. Output `n=frame·normalize((−μ,1))`, `r_eff=clamp((max(10⁻⁶,R+tr(C)/2))^(1/4),.08,1)`. Use `m.r_eff` directly. Its trace, `jet.w`, `grain_var`, and the returning karst and canopy roughness each enter only once. No further `hp_reduce` or `continuum_fold_residual_variance` on these bands. Convert the normalized wet proxy separately with `pore=saturate(.5+H/D)`, D=.006,.025,.04,.04,.012,.012 m in North Shore slot order and .024 for Ravine stone. Mix that proxy by cover before calling `ri_wet_shelf`. Its 90 mm modulation expects a unit scalar, not metres.


## 5. The actual materials

### 5.1 North Shore boles, forks and the broken log

**Separate silhouette scale from bark scale.** At r₀=.56 the legacy `bands=16`. The last angular domain's circular term travels `.61·16·8.17·2π/72=6.96` lattice intervals per sector before drift. This is well above the capacity of 72 sectors to preserve a cell-scale change. Value noise has a broad spectrum. Treat this as a sampling warning. For the one-factor material experiment freeze Rest exactly. For mesh integration keep the low flutes, taper and asymmetric foot, low-pass the sharp plate/incision displacement in the Rest generator over a sector and one band using the tensor offsets `{−3,−1,1,3}/8` times each cell width, wrapped azimuth and clamped height, sixteen equal samples. Reuse the averaged function for base and normal probes. This box is an approximation. Leave the 2.5–12 mm fissure widths to the continuous cuts. Rebuild ring data from the resulting positions. The forecasts in §1 apply to the frozen geometry.

A second error matters even on a flat sheet. `hp_delta` compares neighbors two **texels** apart. That is 4 mm horizontally and 8 mm vertically in bark. For equal physical slopes the raw axial difference is doubled before the nonlinear M2 normalization. `timber_node` then stores `1−.42·furrow` in cavity, `substrate` bakes another `mix(.71,1.09,mask.y)` into colour, and the page can reduce AO to .49. For mask=.58 the actual colour multiplier is **.9304**. The .71 endpoint requires mask=0. The combined bounce multiplier at that corner is `.9304·.58·.49=.26442`, before indirect lighting. This corrects the lower-end approximation in [ledger §2.3](../00_EXPEDITION_LEDGER.md). It also explains why the regular ribs of kind 5 read as dark diagonals. Delete the vertex-to-RGB multiplier. Use interpolated contact once in bounce, geometric n for visibility, and the perturbed normal for directional irradiance.

**Ring layout.** In CHARTS order concatenate the side rings only, each including its duplicate last azimuth. Row counts are `4·21·73 + 16·11·25 + 25·25 = 11157`. For kind k in 4,5,6, local id m, ring j and sector i use `base[k]+(m·(V+1)+j)(B+1)+i`, bases 0,6132,10532. In Rest read `CHARTS[k].x+m·count(g)+(j+1)(B+1)+i`. Set `A₀=0`, `Aᵢ₊₁=Aᵢ+|pᵢ₊₁−pᵢ|`, P=Aᴮ. Store arc `lᵢ=P−Aᵢ` for increasing U toward `axis×n`, P, and station `sⱼ=Σₖ₌₁…ⱼ |center(k)−center(k−1)|` with `trunk_axis` evaluated at `H v(.22+.78v)` or `log_axis(v)`. Each ring thread computes the same ordered centre prefix independently and scans its own ring twice. Set lᴮ=0 exactly. Do not modulo the duplicated vertex in the interpolant. The absolute chordwise derivative is exactly one. This construction does not pretend the full fluted surface is developable.

Set `C=2πr₀`, `a=l/P`, `U=Ca`. Use the original full-turn centering of `bark_cut_surface` for the periodic macro only. Define `B(u;w,k)=bark_field(u,C,w,seed xor k)` (value and its two partials). For `u=(U,s)` compute the original cambial bend and **two** derivatives.

```text
b = .046(B(u;(.210,.285),0xb2db499b).x−.5)
  + .024(B(u;(.410,.590),0x79bf73cd).x−.5)
da = (dl−a dP)/P              dU = C da
db = bᵤ dU + bₛ ds            dW = (dU+db, ds)
α = a + b/C                   K = max(1, ceil(max_ring P/(.58 L)))
xᵢ = P(α−i/K)                 dxᵢ = (α−i/K)dP + P(da+db/C)
```

Compute the same K for every vertex of a stem by taking the max over its 11, 21 or 25 stored ring-start perimeters in the vertex stage. Broadcast flat. Horizontal centres in §4 use `floor(Kα)` and its successor, weight from `fract(Kα)`, **hash i mod K**, local coordinate xᵢ and analytic differential above. The vertical stride stays .58L. Under `l→l+P`, `dl→dl+dP`, i→i+K. The value, phase, gradient, seed and footprint are identical, even through taper. At fixed station and b=0, `dxᵢ/dl=1`. The reference C keeps events continuous while xᵢ keeps the fine fibres in metres. Recomputing K separately per ring or using `θ·r(s)` for a globally wrapped chart would introduce a discontinuity.

**Attachment sites.** Share the winning `branch_fork(i)` search in `planting:18–42`. For `i=tree+20·tier` obtain its actual yaw, r and v, using `v=(sqrt(.0484+3.12·level)−.22)/1.56`. Interpolate (l,P,s) on the exact triangle used by `timber(tree,(fract(yaw/τ),v))`, including the duplicate endpoint. Store `site=(l/P,s,r,P)`. At a hit use `d=(Psite·(a−asite−floor(a−asite+.5)),s−ssite)`, `y=d/(1.22r,1.6r)`, `t=dot(y,y)`, `b₁=max(0,1−t)`. Define a rolled shoulder `h=.18r·(256/27)t b₁³` and `∂h/∂t=.18r·(256/27)b₁²(1−4t)` on t<1. Chain through d. Sum height and gradients for the three actual collars and take max shoulder `(256/27)t b₁³`. If a support is narrow, cap both radii at .45Psite so the wrap edge is outside support. Keep `bark_wound` for independent **healed** events, density .23 and the donor's .34 m circumference suppression. The stem seed is `continuum_hash(0x43524452u ^ tree) | 1u`. No use of the screen, frame number or vertex buffer address.

**Cedar over cambium.** Slot 3 calls `wood_observe(q,δ,0u) → wood_face(0u,…) → old_growth_cedar_bark_face`. Deposit `color,1,slope,height_m,r4`. Preserve the seven transformed pitches and the three face probes at `step_mm=max(.065,.18·1000δ)`, including the .021 mm jet on (ribbon/.68,y/2.4). Both conifers use the same study appearance. The scene currently mounts both foliage types on the same forks (`planting:327–361`), so a species attribution is an art decision. For the probe assign tree 0 and right hero 6 to Coast Redwood, 1 and 16 to Western Red Cedar, other actors by even/odd ID respectively. Expose this in the existing tree record once species are authored. Redwood here is a deeper, warmer **cedar-based approximation**. No independent redwood capture is implied.

Use `F=bark_furrows((U+b,s),C,major(dW·X),seed,depth,true)`, depth 1.10 redwood or .90 cedar. `W=bark_wound(u,C,major(du·X),seed,.23)`. Add the collar to W in the common tangent frame. This preserves .108 m lanes, .214 m rows, tapered 76–186 mm half lengths, secondary forks, one-bank lamina `depth_m(−jet+.35lip+1.04flank)` and the oblique wound `.011(−seam+.85bank)`. No fixed repeating scar stamp. Use the shared cedar composition in `continuum_bark:213–262` with its original seeds. In particular, with m the local donor major axis in metres,

```text
ret = B(u;(.39,.93),0xad90177d).x
gain = mix(.49+.20ret,.32+.18ret,S(.00070,.0022,m))
t = mix(terminal,local,gain)                     raw fields
w = B((U+b,s);(.041,.092),0x63d83595).x
f = B((U+b,s);(.014,.047),0x395ba493)
g = 1−S(.002,.008,m)
opening = max(F.opening,W.opening)
shoulder = sat(max(F.shoulder,W.shoulder,collar.shoulder)(1−.72opening))
e = S(.10,.64,shoulder(.51+.76w+.21f.x))         recess = S(.08,.77,opening)
bast = t.rgb·(.48,.34,.35)·mix(.70,1.13,w)
rind = t.rgb·(.58,.63,.72)+(.025,.024,.026)
split = mix((.022,.009,.009),(.058,.017,.014),w)
A = mix(mix(bast,rind,e)(1+.21g(f.x−.5)),split,recess)
H = .84t.H + F.height + W.height + collar.height + .0035g(f.x−.5)
```

Use an extra `(1.05,.98,.94)` on A for redwood. Derivatives of F and f pull back by dW, W by du, the collar by d, and the donor by .84 times its own window J. Apply §4. Flake loss is `V=(1−g²)(26/175)·.0035²·dWᵀ diag(.014⁻²,.047⁻²)dW`, using the actual wrapped pitch from `bark_pitch` in place of .014. Apply the donor roughness adjustment `clamp(R^.25+.04+.05e−.07recess,.57,1)^4` **to intrinsic R**, before cover and covariance. This changes the ordering relative to the standalone finish deliberately. Send its sheltered pocket to the colony instead of painting an additional green layer.

For the bowed log use its own P and centreline, C=2π·.25, the cedar page and `driftwood_macro((U,s),p,ng,20u,seed,.6,mean_water_y,0,0)` for the silver bleach and checks. Evaluate at U and U−C and blend with `S(.25,.75,U/C)` so both sides of the seam read the same local point. Use `mix(A,vec3(dot(A,(.2126,.7152,.0722))),.65·bleach_mask)·(1−.24·check_open)`. Never sample the fixed 256 driftwood banks. For cap fans project rest offsets from pith onto the cut plane and use the annual growth/latewood treatment of `scenes/continuum_cedar_tree/finish.wgsl:59–79` with its physical pitch. Keep the pole out of the cylindrical solver. Reserve `tree_bark:82–142` for radius-aware organ 14 limbs with real circumferential turn and path length. The thin current four-sided limbs can retain `rs_bark_fibers` until their metric UV is supplied.

### 5.2 North Shore granite and lantern

* Kinds 1,2 and 3 take slot 4, kinds 7,8,9 take slot 5 in the shrine's metre frame, kind 0 takes sediment and kind 10 exits to flame. Use the same seed and reference origin across roof, posts and pedestal. For natural blocks use `ROCKS` remap or cobble identity with separate salts. Preserve `mantle` geometry. Do not apply v7's extra blue slate tint. `continuum_slate` demonstrates cleavage and a weathered second donor, but those foliated cuts are a different lithology.
* Slot 4 calls `granite_intact_texel(q,δ,0u)`, slot 5 calls `granite_intact_texel(q,δ,1u)`. The actual `study_granite_observation` has 6.6/3.8 mm host grains, .37× secondary pockets, an Aji cut at wear .64, physical `max(.000042,.42δ)` probe step, .69 mm jet and gain²·grain_var. Deposit A, AO=1, μ,H,R as supplied, a=phase.x. No second noise substitute for the chisel. The landmark variant with one specimen edge is unsuitable for every repeated block.
* Compute `face=continuum_granite_macro(p/qₘ,ng,(0,−1,0),width_m/qₘ,seed,.13,.50,.55)` in anchored block space. qₘ=1 for natural stone, .43 for dressed work, affecting joints and runoff **only**. Keep the original seeded `local_p` offset from `granite_cut_surface:312–327` and the §4 mineral metric. With w=.62, `ref=.55(.53,.465,.389)+.32(.250,.268,.276)+.13(.073,.064,.055)`, use `A=t.rgb·mix(1,face.albedo_mean/ref,w)`, `H=t.H+qₘ w face.macro_height_m`, `R=clamp(t.R^.25+w(face.r_base−.69),.14,1)^4`. Preserve the original RNM tilt by rotating the tangent basis from ng to `normalize(mix(ng,face.macro_normal_ws,w))` for the exposed stone. At a cover boundary convert the rotated normal field to the common slope frame before mixing. For rotation M in local coordinates, `z=M(−μ,1)`, `u=−z.xy/z.z`, `J=(M.xy,xy + u⊗M.z,xy)/z.z`, use `μ'=u`, `Q'=uuᵀ+J C Jᵀ`. This is a first-order covariance approximation. Reject back-facing detail `z.z≤.05` to the untilted host before division. Keep the existing eave damp and hollow AO factors, foot and wick tint, with no scalar tone/roughness overwrite. A dry coastal donor near .195 linear is brighter than the old .099 comment. First compare at fixed light with an explicit .099/.195 natural-stone colour gain on both injection and draw, alongside an ungraded donor swatch. Never tune exposure per camera.
* `a_f=.14(1−cover)t.a`, `g_f=continuum_band_gain(2·width_m,190,850)`, `n_f=normalize(mix(n,normalize(mix(base,n,.72)),g_f))`. Coverage survives minification. Use `continuum_granite_direct` once in place of the dry host direct term, with its projected area `min(1,n_f·v/(n·v)) min(1,n_f·l/(n·l))` on the positive hemispheres. Interpolate toward the standard wet substrate by wet.x. No additive second GGX highlight or view-random white speckle.


### 5.3 Ravine karst and its real quarry cut

Slot 3 is `karst(vec3f(q,0),vec3f(0,0,1),0x4b415253u,vec4f(0,0,0,.35),δ,1.,1.,.70)`. Use `albedo, cavity, −normal.xy/normal.z, height, rough⁴`. This treatment enables the author's porous beds, lap/rim, splinters, interrupted silica vein, grit, salt, flour and lost slopes. Main joint strength, wetting and procedural green coat are zero. Preserve the real bedding direction, even on the −X wall. Draw on IDs 1…22, and use only the dry, subdued form on cobbles ≥23 with their existing tint. ID 0 is bed. `karst_crust` is available to the mesh owner for physical displacement. A displaced crust must not cast a second relief normal here.

The joint contract is `(signed metres, opening strength, fill, wear)`, plus tangent derivative of the first component. For a new bedded block use `stdlib/domains/bedded_rock.wgsl:112–120 bedrock_joint` in **the same local frame, radii and seed** as the mesh. Use the triangle derivative of the scalar distance, or its analytic derivative when provided. No second set of planar faults. For the existing stratum mesh, reuse the **pre-displacement** phase at each original corner p₀ and interpolate the unwrapped scalar φ across the submitted triangle. Factor the current chart constructors to provide this scalar in the vertex pass and support lookup without enlarging Rest. Use the §4 scalar triangle J for ∂φ. This approximation matches the actual tessellation at every corner. Interpolating wrapped distance across the reset would draw a ghost seam.

```text
φ = (.22,3.35,−.18)·p₀ + .78(wh_noise3_grad(1.12p₀).x−.5)
∇₀φ = (.22,3.35,−.18) + .8736 wh_noise3_grad(1.12p₀).yzw
d = [φ−2floor(φ/2)−1]/3.35                    d_joint = ∂φ/3.35
o = S(.04,.32,abs(p₀.y))                      fill = S(.53,.77,grain3(2.1p))
wear = S(.12,.81,.5−.27ng.y+.26(grain3(3.6p)−.5))
```

Use interpolated p₀.y for o. The rear wall (3) lacks `stratum` and has zero o. A mesh supplier with its own seam replaces the entire tuple. Let `m=km_profile(d,(d_joint,0),.0041+.0022wear,|Xᵀd_joint|²/12,0)`, `k=o(−.0028+.0036fill)`, `c=sat(o m.value)`. Add `k·m.value`, `k·m.grad.xy`, and `.5k²·m.lost` to H, μ (with Q shift), and R respectively. Use the original karst main-joint terms over the baked body. Set `rust=(1−fill)o exp(−((d+.022)/.026)²)`, blend toward (.184,.079,.021) by .65rust, then (.022,.021,.015) by .54c(1−fill), then (.459,.389,.268) by c·fill. Mix cavity toward `.50+.50fill` by c. Fill vs open at the fully resolved seam yields **+3.6 mm** and **+.50 visibility**. These are local mark equations. Like `km_add`, hold the slowly varying strength and wear constant over the footprint.

### 5.4 T2 only, M5 carbonate in 3D

Use [Ravine §3.2](../../../docs/ravine/materials.md) and the recorded M5 `gpu5.wgsl:6–97` as the numerical oracle. Adopt the [previous proposal §2.4](../../2026-12-29_astra_4h_ravine_ns_campaign/epoch_1_review/02_canopy_gi_and_material_bake_blueprint.md) to fuse the first 128³→64³ box. Add the full 3D slope moments below. Neither the trace directory nor any reference binary is a runtime import.

For unsigned triplet x use componentwise wraparound arithmetic. Set `u=x·(859602791,1597334677,3812015801)`, then in order `u=(u xor (u.zxy>>12))+u.yzx`, `u=(u xor (u>>16))·0x7feb352d`, `u=(u xor (u.yzx>>15))·0x846ca68b`, `hash₃=u xor (u>>16)`. Define `r(k,n)=hash₃(positive_mod(k,n))·2⁻³²`. G(p,n) is the tensor trilinear blend of the eight r values at `floor(np)+{0,1}³` with cubic weights S(0,1,fract(np)). Crystal(p,n) visits x fastest, then y then z, offsets −1…1. From squared distance `|np−k−.135−.73r(k,n)|²` retain the two lowest (start both at 3, strict <, first winner for a tie). Return `(√d₁,√d₂−√d₁,r(k₁+7,n).xy)`. Distances stay in lattice units.

```text
p=(j+.5)/128     e=hash₃(j)·2⁻³²      B=G(p,4)    F=G(p+.572,21)    T=G(p,69)
u=p+.054B+.012F+.0038T                 V=Crystal(u,9)   A=Crystal(u+.006F.zyx,31)
s=(1−S(.001,.062,V.y)) S(.142,.79,V.w)
f=s S(.438,.611,B.z)                   open=s−f         c=1−S(.032,.279,A.y)
D=S(.348,.62,.56B.y+.29F.y+.15T.y)
pore=(1−S(.14,.493,A.x)) S(.68,.931,A.w) D
I=.56 S(.671,.923,A.z)(1−c)+.59f
fabric=.272B.x+.203V.z+.146F.x+.194A.z+.113T.z+.072e.x
H=fabric−.35open−.12cD−.54pore+.159I
O=1−.79pore−.64open−.39cD
P=.374A.z+.219V.z+.165B.x+.161F.z+.081e.y
```

For each i generate j=2i+{0,1}³. Clamp and quantize (H,O,P,I) **before** the box. Average byte lanes using integer `(sum+4)>>3`. Thus 2,097,152 evaluations and **113,246,208** crystal candidates, entirely on load. At 64³ write `field` and zero the other five words. In a separate pass compute `h=.0018(H−.5)` m and wrapped centred differences `gᵢ=(h₊−h₋)/(2·.240/64)`. Read only the scalar `CarbonateOut[j].field` and write only the five **other scalar members** of one's own row. Whole-struct stores here would race a neighbor. Pack half pairs `(gx,gy),(gz,Qxx),(Qxy,Qxz),(Qyy,Qyz),(Qzz,0)` with `Q=ggᵀ`. Each next level reduces all raw components over eight children in the same order. For d=64>>ℓ address `8(64³−d³)/7+x+d(y+dz)`. Offsets are 0,262144,294912,299008,299520,299584,299592.

Sample a single seam-independent solid at `u=R₃ p/.240+offset`, R₃ a proper signed axis permutation constant per rock (identity and zero offset for a connected wall). Use seed-derived quarter turns about +Y and the first three hash bytes divided by 256 as offset. Modulo each integer neighbor. Trilinear in 3D, then linear in `λ=clamp(log₂(max(1,64·width_m/.240)),0,6)`. Project `g,Q` by `J=R₃ T` into the surface. Form a raw mix with the terminal row by `S(.004,.009,width_m)`, using terminal only beyond .009 m. Subtract terminal H, g, P and I to center the texture (shift Q as in §4). Add the independent residual H and μ with its covariance to karst, set the final reflectance to `sat(A·(1+.32ΔP+.19ΔI))` and multiply cavity by `.65+.35O`. Use zero solid contribution for T0/1, sediment, cobbles and fully moss-covered material. At (260,100) the 3.75 mm base voxel is coarser than a pixel. M5 gives cross-face continuity and depth. The .375 mm karst page still supplies the contact detail.

### 5.5 Moss with an actual 3D crown

1. **Live habitat.** Compute colony c once as a pure function of rest position, geometric normal, broad water clearance h, joint, moisture and interpolated retention v. Use the same function in growth, surface and injection. For Ravine let `v=Record.p.w`, `w=sat(.62+.24 exp(−.78 max(p.y,0))+.18 bell(distance(p,plunge())/2.6))`, `b=karst_habitat(p,ng,seed,joint,h,w)` for stone. On sediment use `hp_habitat(p,ng,h,.46+.23ng.y,w,1)`. On shore v is the stored `habitat` from `site_common:134–146`, `w=.53+.28exp(−.78max(h,0))`, `b=hp_habitat(p,ng,h,.43+.25ng.y,w,retention)`. Preserve the shrine exclusion. Use centred `r=km_noise(p·(23,3.2,18.3),seed+193).x` and `run=(1−S(.016,.073,d))·o·(1−fill)·S(−.23,.56,r)` where o is joint strength. On wood substitute the original `bark_field` pocket and damp opening at a **fixed** .001 m sample for run. Elsewhere without a joint set run=0. Define `c=S(.015,.14,h) S(.012,.07,v) S(.28,.73,.78v+.22b+.54(grain3(3.73p)−.5)+.11r+.12run)`. Preserve broad exclusion fields, drop the old mip-height term and cool `moss_tint` multiplier. Keep `rs_moss_edge` in the Rest eligibility calculation. For new bark habitat include protected pockets on vertical faces at Rest, using `v=max(v,.65run·S(.02,.18,h))`. No instantaneous wave or view vector in c.
2. **Botanical meso.** Slot 2 takes `moss_canopy_differentials((q,0),+Z,δ,.18,(δ,0,0),(0,δ,0))` from `textures/moss_study:114–177`. Store `base_color,micro_ao,−normal.xy/normal.z,height_m,roughness⁴`. The donor already has .74 bank + .62 cushions, 77 mm cushions with rounded margins, 19.8 mm crown scale, 2.6/4.6/9.2 mm sprigs, young margins, stems and capsules. Keep its .045–.51 mm pinna gate. In a 1.58 mm pixel a 9.2 mm shoot is visible and a sub-mm leaf rim is mainly mean coverage. Magnifying T2 alone cannot change that ratio.
3. **Three-dimensional tip and gap relief.** Add a sparse compact field in rest space once **after** planar mixing. Set cell length l=.008 m, D=diag(.43,.58,.43)l, amplitude Amp=.0008 m. R is a fixed proper rotation about +Y by `2π·(seed & 255)/256`. For k in `floor(Rp/l)+{0,1}³`, use `z=hash₃(bitcast<vec3u>(k) xor vec3u(seed))`, `cₖ=l(k+.5(z·2⁻³²−.5))`, `sₖ=±1` from the low bit of `continuum_hash(z.x xor z.y xor z.z)`. Define `y=D⁻¹(Rp−cₖ)`, `b=max(0,1−y·y)`. Accumulate

```text
Htip = Amp Σ sₖ b³
∇Htip = −6Amp Rᵀ D⁻¹ Σ sₖ y b²
Σ₃ = 24π Beta(5/2,5) Amp² det(D)/l³ · Rᵀ D⁻² R
```

The eight candidates are sufficient because .58+.25<1. H and both first and second derivatives vanish at the boundary. The covariance is the independent-sign, uniform-translation ensemble expectation. Integrating `36 yᵢ²(1−|y|²)^4` on the unit ball gives **1.28551084007**. For `ν=.5·σ₊(D⁻¹R[pₓ pᵧ])`, use `g=1−S(.25,.50,ν)` and skip the eight hashes if g=0. Add gHtip and `gTᵀ∇Htip` with `V=(1−g²)TᵀΣ₃T`. At (210,640), `ν≤.5·1.577/3.44=.2293` so this relief survives at every tier. At widths ≥9.28 mm no orientation survives. Multiply dry A by `1+.10·clamp(gHtip/Amp,−1,1)` where Amp=.0008 m. This is a finite-support shading field. It cannot draw a silhouette.
4. **Real shoots.** Reassign 512 leafy instances [1712,2224) to a 32×16 stratification on chart 6 and 256 feather [3760,4016) to 16×16 on chart 7. For zero-based local ID j, grid (m,n), `b=(j%m,j/m)` via integer division. Test four sites `t=(b+.1+.8·unpack4x8unorm(hash_u(hash_u(j+30491)+trial)).xy)/(m,n)`, `uv₆=(fract(.76+.28t.x),.08+.27t.y)` or `uv₇=(fract(.84+.24t.x),.43+.25t.y)`. This second band straddles u=1 and includes the side at v=.58. Call existing `support(id,uv)`, never bilinear interpolation. Score `c(1.34−c)+.29(1−abs(ng.y))+.38 S(.05,.21,h)` with c≥.15, first maximum. Emit an inactive placement encoded by `pos_scale.w=0` with valid indices and finite axes if none qualify, collapsing its vertex draw outside clip and excluding it from shadows/GI. Preserve the other proposals, replace their cam0 rim score by the same rest score and keep native `rs_moss_leafy` / `rs_shoot` profiles. Root at `support.p−.001ng` and scale by `.65+hash.w` using normalized hash. Keep wind zero at the base. On North Shore keep the TUFT bank, using the same c for acceptance on boulders and log. No added Rest/Flora rows or camera-aimed scoring.
5. **Shadow and velvet.** For Ravine retain shadow quads [0,213028), add 512·45 consecutive leafy quads and 256·68 feather quads remapped from 305188. For the feather suffix add `6·(305188−213028−512·45)` to the incoming vertex index before `plant_vertex`. Total **1,520,856** shadow vertices. Draw the same wind pose as the main pass. This is a separate botany cost. In `hp_lit`'s direct diffuse term alone use `mix(1,(1+β(1−nv)³(1−nl)³)/(1+β/10),c)`, β=1.4, saturated cosines against the material normal. It is reciprocal and bounded in directional albedo because `2∫₀¹ x(1−x)³dx=.1`. Preserve the donor's olive, ochre and fresh tips. A glossy film belongs to exposed mineral, reduce wet.y by `(1−.86c) S(0,.024,h)` once. Use the existing indirect and film composition, with dry reflectance multiplied by `1−.58·wet.x` exactly once. No new screen blur or post sharpening.

## 6. Analytic micro without a second copy of the page

For every resolved frequency vector f in cycles per chart metre the pixel rate is `ν=|(JX)ᵀ f|`. Use `g=bandlimit_weight(1,ν)=1−S(.25,.5,ν)`. For an unknown direction the conservative bound uses the largest singular length, and `continuum_band_active(2·minor,fmin)` is a safe broad rejection. `continuum_band_gain` has knots .5 and 1, hence the factor 2. This compact response is a practical filter. Noise kernels still have spectral tails.

For wood, granite, dry karst and canopy use **replacement** at the same physical point, including window rotation, offset, seed and finish. With w=major(JX) in m, p=L/n, choose `a=min(p,.00050)`, `γ=1−S(.5a,a,w)`. If γ=0 issue no native call. Otherwise evaluate the corresponding §5 donor with explicit pitch `max(w,10⁻⁷)` and mix `continuum_mix(cache,live,γ)` before any macro processing or terminal fade. At γ=1 use just the live observation. This reinstates the original physical fibre and chisel jets, without adding their already baked height and variance. The .50 mm ceiling prevents a broad T0 face from paying for the seven wood pitches at every pixel. Use the original donor's internal pitch response for its own bands. The new 3D tuft kernel, cambial flakes and granite tilt have separate support. Skip native work on the terminal path, hidden material and GI queries. Return a dry, normalized `CnSurface`. Preserve `hp_lit` as a legacy wrapper around a shared implementation with the direct-lobe changes above.

The two cam1 witness rays should both reach the proposed cache with γ=0 on the dominant plane. At T1 their true **surface** widths are 2.48–2.87 rock texels and 1.88–3.15 moss texels before plane projection. I also replayed the plane projection on CPU. For the dominant X plane at (260,100), the axes become 1.7849 and 2.0806 mm. Expect T1 λ₁=1.4720, λ₂=1.2509 and A₂ weight .0732. For the dominant Y plane at (210,640) they are .9229 and 1.4878 mm. Expect λ₁=1.5732, λ₂=.8842 and A₂ weight .6653. At (530,620) λ₂=1.6687, λ₄=1.2751 and A₄ weight .2334. These values precede the terminal blend. The cure there is finer unbiased deposition, directional filtering and a visible 3D crown. Triggering a full subpixel native material at those pixels would only spend more time. Keep the residual tier-independent, test a real macro dolly separately, and never promise details above the pixel Nyquist limit.


## 7. Allocation and time to beat

### Exact incremental descriptor payload

Raw + Pigment + Relief currently occupy `8(1280·256+2·2000·272)=11,325,440` B, or 10.80078125 MiB, in **each** scene. Replace all three. No staging texture or second mip chain. North Shore extras are `11157·12+60·16=134844` B. Ravine extras are 24 or `299593·24=7190232` B. Payload counts omit driver granularity, pipeline memory and host copies. Scene estimates replace just the old material payload in the [4C report](../../2026-12-29_astra_4h_ravine_ns_campaign/FINAL_4H_CAMPAIGN_REPORT.md) 720p totals, rounded there to .01 MiB. Recompute combined totals after other owners' changes.

| Tier | Scene | Nature rows | Nature B | All material B | MiB | Δ MiB | Est. scene MiB | Scalable donor calls | 2D reduction rows |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | NS | 524,286 | 10,485,720 | 10,620,564 | 10.129 | −.672 | 72.52 | 1,048,576 | 131,070 |
| 0 | RV | 349,524 | 6,990,480 | 6,990,504 | 6.667 | −4.134 | 69.60 | 524,288 | 87,380 |
| 1 | NS | 1,572,862 | 31,457,240 | 31,592,084 | 30.129 | +19.328 | 92.52 | 1,048,576 | 393,214 |
| 1 | RV | 873,812 | 17,476,240 | 17,476,264 | 16.667 | +5.866 | 79.60 | 524,288 | 218,452 |
| 2 | NS | 5,767,166 | 115,343,320 | 115,478,164 | 110.129 | +99.328 | 172.52 | 4,194,304 | 1,441,790 |
| 2 | RV | 2,970,964 | 59,419,280 | 66,609,512 | 63.524 | +52.723 | 126.45 | 2,097,152 | 742,740 |

The largest single binding is `115343320 < 134217728` B. T0 and T1 share the same number of high-value donor evaluations. T0 saves storage and mip traffic. Both also do 524,288 sediment observations, each consisting of five physical field probes. Reduction traffic is exactly 100 logical bytes per 2D parent plus 20 per seeded row. M5 adds 262,144 gradient rows and 37,449 volume reductions. The three-word ring ABI uses three scalars, never a 16 B-aligned vec3 array.

**Feasibility against the [expedition ledger](../00_EXPEDITION_LEDGER.md).** Use T0 as the first isolated G1.2 probe. Only T0 fits the current 75 MiB total threshold without changes elsewhere. T1 exceeds by approximately 17.52 MiB NS and 4.60 MiB RV. The full shared donor import set in §2 including `continuum_driftwood` has **5,095 nonblank lines** even before adding either scene or the two new modules. The 4,065 full-transitive Ravine cap is incompatible with that literal union. Naga removal of unused code cuts runtime, while the source audit still counts imports. Report the actual union. Keep this full design in the isolated study until the integration budget is resolved. Do not claim the old size gate, omit the libraries from the audit, or charge mirror/GI allocations against a second copy of the same savings. For an integrated GI gather such as [Astra 04](04_canopy_gi_mirror_water_taa.md), sample bed means from Nature instead of relying on retired Raw scratch. Keep MAT_TIER independent of optics, geometry and AA.

### Proposed ceilings in milliseconds, 1280×720 f32

Each triple below is **one-time material compute / median terrain or gorge pass / whole-frame p95**, in ms. Exclude pipeline compilation from the first and report cold compile separately. The RTX target is the ledger's **4080 SUPER, Vulkan**. These are engineering allocations for later falsification, **no measurements or hardware speedup claims**. T1/T2 use the same frame deadline as T0. If they miss it they remain quality studies. The M4 has an uncontended 4C NS whole-frame p50/p95 of 9.41/10.74 ms and median terrain 1.50 ms. Ravine's archived run was contended and provides no clean timing baseline.

| Tier | M4 NS | M4 RV | RTX NS | RTX RV |
|---|---|---|---|---|
| 0 | 200 / 2.30 / 12 | 130 / 2.65 / 15 | 100 / 1.15 / 8 | 65 / 1.35 / 10 |
| 1 | 220 / 2.55 / 12 | 145 / 2.95 / 15 | 110 / 1.30 / 8 | 75 / 1.50 / 10 |
| 2 | 850 / 2.90 / 12 | 900 / 3.50 / 15 | 425 / 1.50 / 8 | 450 / 1.80 / 10 |

* Planning envelope for T2 RV on M4 splits 900 ms into 450 planar, 400 solid seed and 50 gradient plus mips. That requires ≥283.12 million M5 candidate visits/s in the seed pass. NS T2 needs ≥4.93 million scalable donor calls/s even before bed and reduction charges. The two 3×3 bark loops and repeated `wood_face` evaluations are the largest arithmetic risks. Count native invocations and compare macro-only, cached-only and combined isolates.
* With B shaded bases, m exposed materials per base including partial moss, p nonzero planes, w windows, k weighted-axis taps and b mip levels, 2D logical demand is `B·m·p·w·k·b·4·20` B. This is a product per pixel, sum the products for a real trace. A stress case B=460800,m=1,p=1.25,w=1.4884,k=1.5,b=2 implies **205.76 MB** of requested data. In 2.55 ms that needs 80.69 GB/s of logical service before other work. One volume cut adds 192 or 384 B at one or two levels, 24 B at terminal. Cache reuse and register pressure determine actual cost. Actual DRAM traffic needs counters. Keep the one-row terminal path, skip the fully covered base, and prune zero-weight taps before reads.
* Reserve ≤.20 ms M4 or .10 ms RTX for the expanded tuft shadow subset separately inside the frame deadline. A roughly 18 mm shadow texel cannot reproduce a leaf rim. Require a visible grouped shadow or revert only that shadow extension and keep the rooted draw. At G1.2 require Δfragment ≤2 ms and whole p95 ≤14 ms in addition to the resource gates. For the final integrated scenes use the ledger deadlines. No cloud allocation follows from the RTX column.

## 8. Wave 2 CPU verification contract

No following command was run for this design. Use a clean base for the future probe, with the revision of the existing CPU CLI recorded. Complete all Wave 2 source changes before the first check. Keep the oracle under `tools/loft-verify/` and outputs under `out/`. Use `uv run` for a Python reference. Run the full CPU batch through `agent-build` with declared cores. No device, adapter enumeration, render, profile or new Rust feature is needed for this stage.

### A. Structural tests

Use the following command forms in the batch, with the final scene file, tier and output stem substituted. `loft build` here is the CPU bundle emitter in `crates/loft-cli/src/build.rs:1–33`. The named targets are compile profiles.

```sh
~/.local/bin/agent-build --light --cpu-cores 2 target/lab/loft wgsl-check --forbid-holes --json \
  stdlib/materials/continuum_nature_bake.wgsl \
  scenes/north_shore_v7/world_passes.wgsl scenes/ravine_loft/ravine_loft.wgsl
~/.local/bin/agent-build --light --cpu-cores 2 target/lab/loft check "$scene" \
  --offline --json --precision f32 --set "MAT_TIER=$tier"
~/.local/bin/agent-build --light --cpu-cores 2 target/lab/loft build "$scene" \
  --set "MAT_TIER=$tier" --target "$target" --det-only --size 1280x720 \
  -o "$stem.loftb" --manifest "$stem.json"
```

1. Require both scenes × 0,1,2 in offline JSON. Assert `ok`, empty `l0_static.diagnostics`, `passes.length` 30/36 for material-only schedules, every `det==true`, each `shmem_bytes==0`, `max_workgroup_shmem_bytes==0`, and both per-pass `storage_buffers` and `max_storage_per_stage` ≤6. Check `trigger=="on_load"` for each new pass and the dependency order. `check --offline` prepares a 64×64 inspection plan (`loft-cli/src/main.rs:28`). Use the 1280×720 artifacts for the scene VRAM calculation. Inspect all six actual combined roots across tiers, plus existing cedar, granite and v6 callers after factoring. No unresolved observer callback, derivative-reachable donor, old bark/karst/moss page call or duplicate storage alias in the new selected entries. Check zero new diff in `crates/` relative to the starting checkout, including untracked files. Do not modify unrelated local changes.
2. Emit all 18 CPU bundles for portable, metal-m4 and vulkan-rtx. Require `det_only`, `determinism.all_deterministic`, no legacy Raw/Pigment/Relief bindings and the correct named tables per scene. The manifest maps names to IDs only. Decode the actual bundle through `loft_format::bundle::decode` (`crates/loft-format/src/bundle.rs:59`) or inspect `artifact::prepare_with_target` in the verification tool. Match byte strides, capacities, dispatch dimensions, and resolved `MAT_TIER` constants on **both** compute and draw against §§2–3,7. Rebuild once and compare the byte SHA-256 on the same CLI and source. Bundle reproducibility and later image reproducibility are different tests. Reject −1, .5, 3 and duplicate `--set MAT_TIER` with E602. Changing `cam` must not resize the table. Omitted tier equals the declared default.
3. Enumerate every (slot,ℓ) interval and its prefix. Mark the exact visited addresses from the padded dispatch grids. Require multiplicity one, no holes or overlaps, correct last index capacity−1, no reduction of the 1² level. T0/1 Ravine allows exactly one sentinel write and zero solid reads. Seed T2 writes each field once, gradient touches other words only. Randomize invocation order with seeds 1 and 17 and compare the same output within each pass boundary.

### B. Numerical witnesses

| Test | Inputs and expected outcome |
|---|---|
| Codec | Use an independent binary16 round-to-nearest-even reference. Round-trip all 63,488 finite half patterns including signs and subnormals. `μ=(.5,−.25)` packs w1=`0xb4003800`. `A,o=(0,.5,1,.25)` gives w0=`0x40ff8000`. Require no NaNs, saturation counts by donor and a signed Quv. |
| Ordered mip | Encode constant, checkerboard, impulse and linear ramp on 4², 256², 512² and 1024². For unquantized f64 compare against direct box integrals to 10⁻¹¹ for values bounded by 1. For packed paths compare exact words to decode/reduce/re-encode with the specified order. Budget UNORM absolute error ≤(ℓ+1)/510 against ideal data. For halves accumulate one half-ULP at each actual magnitude plus f32 arithmetic error, with absolute 2⁻²⁵ for each half subnormal rounding. No universal 10⁻⁶ promise. |
| Covariance | Point slopes (+.5,0),(−.5,0),(0,+.5),(0,−.5), r=.5 give μ=0, Q=diag(.125,.125), effective r⁴=.1875 and r=.65803700648. Constant (.5,0) gives r=.5. Half mix of ±(.5,.5) gives Cxy=.25. For J columns (2,0),(.5,−1) and μ=(.5,−.25) expect (1,.5), Q=(1,.5,.25). Compare the shift identity to direct recomputation for 4096 seeded samples. Post-PSD require diagonal ≥0 and Cxy²≤CxxCyy + 2·10⁻⁷ for unit inputs. |
| Donor identity | Compare the old bark observer and shared wood body before quantization at the 16² centres of [−.12,.12]² m, pitches .0001,.0005,.001 and finish IDs 0,1,2. Compare the exact granite calls 0/1, dry karst and canopy to their adapted channel maps. Use the same CPU-evaluated scalar outputs as fixture inputs to both packers where WGSL execution is unavailable. Mark donor-body execution pending in that case. T0 deposits must equal an unrounded 2×2 box of T1 donor samples. Strict binary equality against a second **packed** T1 box is incorrect. |
| Projection | On a 720p 43° front-facing plane at z=1 expect equal singular axes 1.0942 mm within .001 mm. At image centre with face cosine .25 expect axes in ratio 4. With D=diag(8,2), k=4, λ=1 and offsets −3,−1,1,3 texels. Compare analytic shown→rest derivatives with ±.001 px central differences, relative error <10⁻⁵ away from triangle edges and singularities. Check terminal, zero denominator, mirrored axes, lifted and dry branches. |
| Phase and taper | Rebuild §1 ring lengths to ±.02 m, measure all unwarped chord gains to 10⁻⁵, and compare the two equivalent representations (l,dl) and (l+P,dl+dP) for 1024 positions per hero stem. In f64 require hash identity and chart value/derivative agreement <10⁻⁹ away from zero-weight ties. Check the nonzero windows at fractions .39,.50,.61 and ±10⁻⁷. Sum weights to 1 and verify the .3938 inset. Test all 60 winning attachments against `root+1.18r·azimuth(yaw)` within 10⁻⁵ m. No side reads from pole rows. |
| Micro | For ν=.25,.375,.5 expect gains 1,.5,0 with zero endpoint derivatives. At γ=0 the expensive observer counter is zero. At γ=1 a registered donor is present exactly once. Verify `g²Σ+(1−g²)Σ=Σ` and `24π Beta(5/2,5)=1.285510840070309`. Compare analytic tip gradients to ±10⁻⁸ m centered differences at 4096 points with absolute error <10⁻⁶ in f64. Crossing a volume cell boundary must not add a detached tip. |
| Karst and water | Check zero, open and filled seams at d=0, fp=0. Full fill minus open is +.0036 m and +.5 AO. For M5 before saturation the changes are +.44381 and +.64. A connected submerged point at h=−.10, pore=.5, spray=0 expects wet=1, coat=0, reflectance multiplier .42. At h=.40 it expects 0,0,1. With pore=.5, h=.15 the exposed coat is .5 before moss. Cull back-facing host/flake hemispheres and verify the unprojected BRDF is reciprocal. |

**M5 reference values computed in memory during Wave 1.** Use f64 for this mathematical reference, u32 hash arithmetic, and the byte rule of §5.4. The centre sum is the sum of the eight separately quantized 128³ children in H,O,P,I order. A production f32 oracle must also log threshold-near differences separately. Hashes are exact.

| i | hash₃(i) | Child byte sums | 64³ field bytes |
|---|---|---|---|
| (0,0,0) | 0,0,0 | 542,2040,738,7 | 68,255,92,1 |
| (1,2,3) | 4115260376,172394831,2786620500 | 714,2039,810,0 | 89,255,101,0 |
| (17,29,41) | 2778075744,3184591312,1444771425 | 1236,2039,1055,0 | 155,255,132,0 |
| (31,32,33) | 2989203134,2249554046,3982444770 | 845,1325,980,0 | 106,166,123,0 |
| (63,63,63) | 2996154896,969561560,1520900348 | 547,2040,637,0 | 68,255,80,0 |

Compare fused and materialized boxes at those points and on every boundary face. Compare wrapped samples at u and u±eᵢ in f64 within 10⁻⁹. Rotate the cutting plane at a fixed p and require identical H,O,P,I before projection, while the projected gradient agrees with the dot product of the same 3D vector against each new tangent. A planar atlas fails that check.

### C. Scene checks and later visual acceptance

Replay the exact old §1 rays with shutter fixed, dolly 0, cam=1. Require identical chart and quad, z within .01 m, both lengths within .05 mm and both marked old L0 probes at zero. For §6 replay, allow ±.03 in each λ and ±.04 in each weight for a geometry port. On the fixed numerical inputs alone require 10⁻³. Log p, triangle, old/new plane weights, both projected axes, chosen levels, coverage, visible native calls and tuft gain. Trace next to them at (190,315), (220,630), (305,480) and ±.15 dolly. Confirm roots occur on chart 6 around (.88,.22) and chart 7 around (.98,.58) in **the new placement**. Require ≥1 accepted root within ±.025 in both UV coordinates at each mark, no root off its triangle by >.00101 m, all 4,912 instance slots initialized, 73,768 Flora rows in bounds and a one-to-one shadow suffix remap. Identical c, root IDs and positions must survive all tiers and cameras. The opaque contact test excludes foliage occlusion. It cannot certify final colour or legibility.

**Placement sanity check already performed.** I evaluated the four proposed trials on the same CPU geometry as §1. For each ±.025 box use only strata with all four trials inside. A conservative lower bound replaces the old nonnegative mat.y by 0 at each vertex, interpolates the resulting retention, then sets b=0, r=−1 and run=0 in the new c. The rest-mesh calculation gave 12 such strata out of 512 on chart 6 and 8 out of 256 on chart 7. Each had at least one trial with this lower bound ≥.15. This is a numerical witness for the placement rule on the original geometry. Recompute on the actual Wave 2 mesh before accepting any pose. An 18 mm shadow texel is too large to infer those counts from the shadow map.

After CPU gates and the separate Stage A review, isolate **one change at a time** on the same frozen mesh and light. Score metric-only bark, then bark donors and cuts, granite with and without carved override removal, karst, moss page, actual shoots, shadows and M5. Retain matched uncached swatches and lossless 1× raw/post crops. Check cam1 upper-left, left edge, lower shelf and waterline separately. Check North Shore cam0 left bole, cam2 right trunk, cap, log and eave. Review a small dolly and a raking-light sweep for swimming, 0/1 seam, horizontal rings, silver lips on both sides of every cut, detached shoots, pinprick glints and wet double-darkening. Never sharpen the entire post image to pass sharpness. Require the ledger cam1 sharpness ≥.11, blind scene scores ≥7.8 RV and ≥8.3 NS, and no regression in the other cameras. Record all six repeated lossless image SHA-256 pairs on the same adapter and settings. Use an exclusive uncontended timing receipt listing adapter, revision, overrides, view, warmup, frame count, median, p95, per-pass breakdown, actual resource bytes and contention flag. A CPU pass alone certifies neither GPU determinism nor a cured image.
