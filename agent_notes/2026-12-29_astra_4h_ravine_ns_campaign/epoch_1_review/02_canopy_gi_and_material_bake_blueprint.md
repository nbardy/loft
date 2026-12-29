# 02 · Correlated material pages and 3D canopy transport

**Astra-E1-2 · Epoch 1 · 29 December 2026**

**Decision** — Bake four 512² periodic finishes, a true 64³ carbonate solid and a 48×48×96 six-panel light field once per scene instance. Leave geometry, water contact, direct shadows, transmission, caustics and the viewing direction live. Both scenes call the same two schedules. All proposed work belongs in `stdlib/` and the two scene directories. This is a source review and a numerical design. No code changes, compilation, GPU jobs or new visual scores in this epoch.

| Per loaded scene | Payload including scratch | Added startup dispatches | Added steady dispatches | Maximum additional storage buffers in one stage |
|---|---:|---:|---:|---:|
| `stdlib/materials/nature_pages.{loft,wgsl}` | 24,622,020 B · 23.4814 MiB | 18 | 0 | 1 |
| `stdlib/lighting/canopy_voxel_gi.{loft,wgsl}` and site inputs | 16,492,416 B · 15.7284 MiB | 12 | 0 | 2 |
| Combined | **41,114,436 B · 39.2098 MiB** | **30** | **0** | **2 authored, 4 including fixed layout** |

Use f32 arithmetic, signed half-float **storage formats**, unsigned fixed-point words, no shader f16, no holes, no derivatives, no floating atomics, no workgroup storage. The two-filtered-sample material path is real for one biplanar level. Fractional levels, extra material layers, roughness moments, near solid rock and GI have separate costs below. The 2.20 ms Ravine pass is a stretch target. The main risk is the retained cost of vertex normals, wetness and the BRDF. The M6 gather is the main startup risk.

**Builder handoff** — [Timing model](#forecast-before-implementation) · [Pages](#2-material-bake) · [Transport](#3-startup-canopy-transport) · [Schedules and slots](#4-loft-execution-and-binding-contract) · [Scene edits](#5-scene-wiring-and-deletion-list) · [Acceptance](#6-acceptance-and-failure-diagnosis)

## 1. What to change and how to score it

References below are checkout-relative. `M1` through `M6` and `M20` denote `out/studies/ravine-20261228/wgsl/gpu{1,2,3,4,5,6,20}.wgsl` respectively. `R/` means `scenes/ravine_loft/`, `N/` means `scenes/north_shore_v7/`, `V6/` means `scenes/north_shore_v6/` and `WH` means `stdlib/materials/wet_habitat.wgsl`. The [deep study](../../../docs/research/ravine_deep_study/01_materials_canopy_gi_and_wind.md) lines 36–47, 114–172, 188–205 and 209–306 give the pipeline census. The WGSL is authoritative for operations and constants.

### Evidence from the R6 plates and code

- In the [Ravine plate](../../../out/ravine_north_shore_goal/final_r6/RAVINE_SIDE_BY_SIDE.webp), the foreground left shelf has a nearly continuous bright green upper band over a very dark face. The sand around the right-hand stones is broad and smooth. Test whether separated tuft crowns, pitted exposed rock and contact at the buried ends of those stones survive at normal exposure. The bright V above the fall is a geometry and direct visibility question too.
- In the [North Shore plate](../../../out/ravine_north_shore_goal/final_r6/NORTH_SHORE_SIDE_BY_SIDE.webp), look at cam 2's repeated, broad trunk streaks and cam 1's bright carpet beside the shrine. The target is fine fibres that terminate at knots, a cool opening between trunks, and lower green return on the underside of a fern. Preserve the flame and a dark control under the log.
- [Goal report](../../2026-12-28_ravine_north_shore_goal_report.md) lines 46–54 assigns **58% to foliage edge detail**. It gives no material-only ratio. The [R6 scorecard](../../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md) lines 26–44 compares different image resolutions. Keep **+0.4–0.5** for GI as a blinded review hypothesis. Pages cannot change a silhouette. Neither bake alone predicts 7.8–8.5.
- `R/ravine_loft.loft:17–49` and `R/ravine_gorge.wgsl:13–20,179–270,295–459` actually submit **347,136** gorge vertices, often evaluating a surface five times for position and normal. Ignore the older file header. On a mossy non-cobble rock the source contains 4 noise calls for karst, 2 for pigment, 1 for roughness, 5 for habitat and 4 for velvet. That is **16 × 8 = 128** 3D lattice corners before compiler optimizations (`WH:95–158,224–289,302–329,600–636,660–682`). `rav_site_canopy` adds two wall evaluations, each with 3 ridged and 4 ordinary octaves, **56 more 2D sine hashes** (`R/ravine_common.wgsl:50–96,269–296,391–415`). The floor evaluates both sand and two 3×3 pebble searches even on the beach (`R/ravine_gorge.wgsl:321–354`, `WH:452–501,509–553`).
- `N/north_shore_v7.loft:22–58` and `N/world_passes.wgsl:288–385,387–609` submit 169,680 vertices. Trunk detail + pigment + weather cost 4 + 7 + 3 = 14 3D lattice evaluations before moss (`WH:340–397`). The shrine evaluates rock at 6.4× plus two extra FBMs. `N/site_common.wgsl:364–390` gives every leaf at the same position the same guessed gap and ground return regardless of nearby donor occlusion.
- Both opaque passes still compute wakes, four swells, up to eight ripples and three impact-ring calls. Each ring exits beyond 1.8 m (`stdlib/materials/creek_waterfall.wgsl:118–201,227–249`). Also price the 9-tap PCF, overdraw, Ravine's isotropic OpenPBR and two HDR outputs. The shader contains several distinct paths, so a fixed “40 octaves per pixel” is unsuitable for timing.

### Forecast before implementation

The scorecard records 45 frames, Apple M4 Metal, 1280×720, f32, det-only, `contended=False`. The pass numbers are **p50** (`GOAL_SCORECARD.md:26–31`). Frame p95 starts at **17.428** and **9.606** ms. Use the following explicit budget model for the combined pages and GI substitution. The component budgets in ms are proposed allocations. Only the R6 baselines were measured.

| Scene | Old pass p50 | Kept work budget | Pages incl. transitions | GI | New pass p50 target | Saved / speedup | Frame p50 model | Frame p95 model |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Ravine | 7.590 | 1.60 | 0.35 | 0.25 | **2.20** | **5.390 / 3.45×** | 9.900 | 12.038 |
| North Shore | 3.960 | 1.05 | 0.32 | 0.23 | **1.60** | **2.360 / 2.475×** | 5.996 | 7.246 |

The model subtracts a constant pass delta from each frame and assumes zero net change in other draws. The old frame medians are 15.290 and 8.356 ms. `7.59/15.29 = 49.64%`. Hitting 2.20 with 0.60 ms of replacement work requires removing **5.99 ms, 78.9%** of the old pass. A 1.03 ms shadow-only draw is a warning about this requirement. It lacks the beauty normal and shading work. Make **≤3.00 ms** the first Ravine integration gate. At 3.00 the same-tail forecast is 12.838 ms, leaving 1.162 / 3.162 ms for other changes against 14 / 16 ms. With Δother measured over whole frames, Ravine needs `new_gorge + Δother ≤ 4.162 / 6.162 ms` under this model. Quantiles of independent passes do not add. Use measured whole-frame p95 for acceptance.

Instrument four identical builds or static specializations in the orchestrator's integrated run. A = R6. B = constant material and constant indirect, retaining geometry, water, PCF, BRDF and outputs. C = pages with constant indirect. D = pages and transport. B measures the practical floor, C−B the page cost and D−C the field cost. Also retain an analytic-GI control with the same pages for the visual comparison. If B exceeds 1.60, revise the forecast first. Profile the repeated vertex normals and off-water work before cutting page resolution. In particular, a far-above-water branch must prove the same saturated wetness and habitat terms. Never reduce the live contact calculation inside the water band.

A 720p layer with one surviving fragment per pixel would issue 11,059,200 field samples. A .25 ms allowance implies **44.24 billion filtered samples/s** for that stage alone. Four half4 texels per sample represent 337.5 MiB of logical tap data per layer before reuse. Neighboring fragments typically revisit the same 10.125 MiB field. A biplanar glossy plateau adds 3,686,400 filtered samples, or 112.5 MiB of logical taps. Scale by actual shaded coverage including overdraw. Off-chip traffic depends on cache reuse. The D−C measurement must include any cost of fragment divergence and texture cache pressure.

## 2. Material bake

### 2.1 Layout, dependency order and exact charge

The unit of lookup is a recipe index `k = 0,1,2,3` for karst, bark, moss and alluvium. A single hot map holds signed slope and two optical coordinates. A smaller companion carries the quantities needed for glossy shading. This preserves 512² resolution per recipe and the actual M5 volume within 24 MiB. Two full RGBA16F 1024² bases already cost 16 MiB before any mip, gutter, solid or scratch.

| Allocation | Contents | Exact bytes |
|---|---|---:|
| `NatureFine: rgba16f 1544x1058` | four 772×529 slots, levels 0…9, `(sᵤ,sᵥ,P,A)` | 13,068,416 |
| `NatureOptics: rgba16f 776x542` | four 388×271 slots, levels 1…9, `(D,Q,E,H)` | 3,364,736 |
| `NpWork` | 1,747,624 × u32 including all intermediate levels | 6,990,496 |
| `NatureStone` | 299,593 × u32, periodic 64³…1³ carbonate | 1,198,372 |
| **Total** | No aliasing credit, no per-frame clearing | **24,622,020** |

`H` is normalized relief, `P` a continuous pigment coordinate, `A` local cavity access and `E` a material-specific feature fraction. At deposit saturate the four scalars independently, then `pack4x8unorm(vec4f(H,P,A,E))`. A is never multiplied into P. Apply color to linear, dielectric palettes. This sacrifices arbitrary RGB variation within one recipe. It avoids interpolating discrete IDs and keeps both slope and the pore that caused it in one fetch. D and Q are defined below.

1. Run `np_minerals` and six `np_reduce_solid` dispatches, 4³ threads. Group counts per dimension are 16, 8, 4, 2, 1, 1, 1. Guard all axes. M5 remains available to near rock. It costs no loads for bark, moss or sand.
2. Run `np_deposit` once, 8×8×1 threads, `[64,64,4]` groups. Then run nine `np_reduce` passes in ascending order, `NP_LEVEL: 1u` through `9u`. X and Y group counts are 32, 16, 8, 4, 2, 1, 1, 1, 1 and Z is always 4. Read only the complete preceding range. Store only the current range. Never use a workgroup barrier as a global mip fence.
3. Run one `np_publish` over `NatureFine`, 8×8 threads. Each thread owns one fine atlas pixel. For `id.x < 776 && id.y < 542` it independently decodes that **output coordinate** in the optics layout and writes one optics pixel too. Decode padding explicitly, initialize unused shelf space to zero. This final dispatch sees every height level and can do M2 for all levels in one pass. Total **7 + 10 + 1 = 18**.

With `n = 512 >> m` and local `i=x+n*y`, the work index is `349525*k + 4*(512²−n²)/3 + i`. The extra word range for `m≥1` starts at `1398100 + 87381*k + 4*(256²−n²)/3 + i`. Both are integer formulas. For either output atlas let B be the base width (512 or 256), j the level relative to B and n = B >> j. Add slot origin `(k&1,k>>1) * slotSize` to the following **outer gutter corner**.

$$
G_j=\begin{cases}(0,0)&j=0\\(B+2,\ B-2n+2(j-1))&j>0.\end{cases}
$$

The right-hand shelf accumulates all smaller squares. Its last 3×3 ends exactly at row 529 or 271 exclusive. For each padded local coordinate `r∈[0,n+1]²` fetch `(r−1) & (n−1)` with signed integer vectors, including all four corners. At runtime `uvAtlas = (slotOrigin + G_j + 1 + fract(chart)*n)/textureDimensions(atlas)`. No extra half texel here. Chart zero sits halfway across the wrapped edge and chart `0.5/n` hits texel zero's centre. Use `textureSampleLevel(..., 0.0)`. Addressing the whole texture with a repeating sampler would bleed adjacent recipes.

### 2.2 What generates detail

Inherit M1:5–41's modulo lattice, unsigned avalanche, cubic Hermite interpolation and 3×3 nearest/runner-up test. The five weights are `(.465,.263,.147,.080,.045)` at `n·2^[0…4]`. Use positive modulo for negative coordinates, e.g. `((i % n)+n)%n`. Use texel centres. For this 512² adaptation, omit sinusoidal/noise bands above 256 cycles per tile and renormalize remaining FBM weights. Use a 2×2 fixed subtexel average for narrow cracks and coarse leaf tips, with offsets `(±.25,±.25)/512`, independent of time. No periodic copy of a whole cliff, root flare or hero wound.

The equations below specify the proposed channel transform. Named source intermediates refer to the cited lines, before artistic shadow multiplication. `sat` clamps to [0,1] and `S(a,b,x)` is ascending cubic smoothstep. Keep distances and orientations in the same chart for all channels.

| k · tile span | Source fields and proposed (H,P,A,E), before saturation |
|---|---|
| 0 · 1.024 m | M1:161–179, 318–352. Use the **else** branch for layer 9. Let `f=height₁`, `v=value₁`, `j=joint₁₄`, `c=vein₁₄`, `b=mantle₉`, `d=pits₉`, `t=vein₉`. Store `(.52f+.48b−.64d+.18c−.26j+.07t, .55v+.35b+.10flakes+.12c, shadow₁·sat(1−1.55d)·sat(1−.74j), c+.55t)`. Open joints recess and occlude. Filled seams rise and brighten. Retain the live bedding phase from WH:227–242 at vertex scale. Use WH:319–326 palettes, omitting the second AO multiply at 329. |
| 1 · 1.024 m across × 2.048 m along nominal grain | M1:238–250. In the fibre, grain and crack calls use periodic anisotropic lattices (25,5), (79,16), (14,3) with separately wrapped axes. Use the original knot warp and torn gate. Specify periods in the original across/along order, swapping the pair if retaining M1's transposed grain input. Store `(groove, .32grain+.51fibre+.17knot, max(.42,1−.58torn), aged)`. Use WH:377–391 for cinnamon, weathered ridge and lichen tones. Keep low moss tied to water height. The chart follows growth, so a fallen trunk has horizontal fibres. |
| 2 · .768 m | M1:92–120,180–196 and M2:5–7. Keep the 7- and 5-leaf whorls and the tallest shoot. Set the shoot grid to 32² to retain 16 texels per 24 mm tuft. Store `(.63bed+.37tips, .58freshness+.42tips, .28+.72S(.18,.72,bed), island)`. Let P drive the crown glow in WH:685–716, gated by actual sun. Use A once on indirect. The 16² cushion grid gives 48 mm colonies. |
| 3 · 2.048 m | M1:121–153,221–237,251–260. Construct the shingle over coarse over fines as at 253–257 with periods 16, 43, 113 here (128, 47.6, 18.1 mm spacing). Resolve the four WH:571–587 lithologies **at deposit** to a continuous brightness coordinate `pₛ=sat((Y(rgb)−.024)/.32)`, with `Y=(.2126,.7152,.0722)·rgb`. Let `e=rock.a`. Store `(.22body+.70rock.r+.07warp.y, mix(tint,pₛ,e), mix(shade₆,rock.g,e), e)`. Use P for the sand/gravel palettes and E for fractional clast coverage. Mips of a hash ID would invent new minerals. |

For the bed, multiply the clast slope contribution by `S(.62,.88,N.y)·channel`, where `channel=1−sand_beach` in Ravine and `in_channel` in North Shore. On dry sand or steep banks reduce the entire mixed slope to 0.12 of its full value, suppress clast pigment and recover the fine sand color from P. This one-chart compromise loses a fully independent sand normal under a pebble. Keep the large modeled cobbles and the actual water-dependent material boundary. Use per-object chart offsets from stable IDs, constant across a primitive. On continuous walls use the same world phase across patches. A broad embedding or stain should cross several tile repeats.

### 2.3 Filter heights, then reconstruct the slope at each scale

M3:3–9 averages four children of each scalar, `F_m(i)=¼Σ_{δ∈{0,1}²}F_{m−1}(2i+δ)`. Decode to f32, sum in raster order, repack once. This matches the UNORM8 storage cadence, with one quantization per level. M2:5–22 uses the *filtered* relief, wrapping neighbors inside that level.

$$
g_m=(H_m[i+e_u]-H_m[i-e_u],H_m[i+e_v]-H_m[i-e_v]),\quad
s_m=\frac{0.49\,g_m}{\sqrt{0.009\, (2^m)^{\beta}+g_m\cdot g_m}}.
$$

Use β=.59 for karst and moss, 2 for bark and bed. In M2 `foot=1024/width`. Here `foot=512/n`. Store the signed result directly. The reference adds .5 for UNORM then M20:1269–1277 subtracts it. The last two periodic levels have coincident opposite neighbors, hence zero slope. A constant field must stay flat. For `g=(.1,0)` the level-zero x slope is .35548. This dimensionless relief proxy regularizes steep gradients.

Borrow the linear second moment from `stdlib/textures/micro_atlas_mips.wgsl:35–50` and `micro_atlas_baker.wgsl:27–54`. For base samples let `b = (.78,.58,.68,.76)[k]` and `u₀=b·s₀`. Use dry roughness `r₀=clamp(.84−.34P−.24E+.14(1−A),.36,.94)` for rock (WH:302–306 without another noise call), `.74+.12(1−A)` bark, `.89` moss, `mix(.84,.38,E)` bed. In mip 1 compute `D=mean(r₀⁴)` and `Q=mean(dot(u₀,u₀))` from its four children and their wrapped base neighbors. Store `pack2x16unorm(vec2f(D,Q))` in the extra word range. For coarser levels average the decoded pair. All operands are in [0,1]. Avoid `pack2x16float` in the portable profile (`stdlib/materials/continuum.wgsl:26–29`).

At level 0 use the level-1 optics sample as a 2×2 estimate, smoothly attenuating variance by `S(0,1,λ)`. At other levels use the same fractional LOD as the slope. With blended, reoriented and tangent-projected tilt u, use

$$
r_{\rm eff}=\left[\operatorname{clamp}\left(
 r_{\rm film}^4+\tfrac12 S(0,1,\lambda)\max(0,Q-u\cdot u),\ .08^4,1\right)\right]^{1/4}.
$$

`r_film=mix(D^.25, clamp(.10+.11(1−A)+.04P,.08,.24), wetFilm)` for rock. Use each scene's sand/pebble film endpoints for the bed. Apply squared amplitude to Q when attenuating slopes for a smooth cobble or sloped bank. Average Q across planes before removing the resolved tilt. **This is a bounded approximation** because M2's re-differentiated slope is not the exact conditional mean of base slopes. Clamp negative residuals and audit their incidence. Never add a second Toksvig term. Bark and velvet use the diffuse path and skip optics when their shader consumes only P, A and the normal.

### 2.4 M5 stays solid

M5:6–55,58–96 gives a periodic 3D field. Keep the 27-neighbor crystal search, jitter `.135+.73·seed`, tuples `(d₁,d₂−d₁,seed′.x,seed′.y)`, and exact vein and shard thresholds. Use `B=grain(p,4)`, `F=grain(p+.572,21)`, `Sₐ=grain(p,69)`, `u=p+.054B+.012F+.0038Sₐ`, `v=crystal(u,9)` and `s=crystal(u+.006F.zyx,31)`.

$$
\begin{aligned}
d &= S(.348,.62,.56B_y+.29F_y+.15S_{a,y}),\quad c=1-S(.032,.279,s_y),\\
f &= [1-S(.001,.062,v_y)]S(.142,.79,v_w),\qquad a=f S(.438,.611,B_z),\quad j=f-a,\\
p_o &= [1-S(.14,.493,s_x)]S(.68,.931,s_w)d,\qquad I=.56 S(.671,.923,s_z)(1-c)+.59a,\\
H &= .272B_x+.203v_z+.146F_x+.194s_z+.113S_{a,z}+.072\,salt_x-.35j-.12cd-.54p_o+.159I,\\
A &= 1-.79p_o-.64j-.39cd,\qquad P=.374s_z+.219v_z+.165B_x+.161F_z+.081\,salt_y .
\end{aligned}
$$

Output `pack4x8unorm(vec4f(H,A,P,I))`. For each stored 64³ texel, generate the eight original 128³ centres `(2i+δ+.5)/128`, salt each with `vec3f(scramble(2i+δ))·2⁻³²` and average their **decoded quantized** outputs. Store the rounded mean. This fuses the first M5 reduction, retaining the original grain statistics without allocating the 128³ level. The price is 2,097,152 mineral evaluations and 113,246,208 crystal candidates at startup. The six remaining levels apply the same ⅛ box. For side n use `8·(64³−n³)/7 + x + n·(y+n·z)`. Bases are `0,262144,294912,299008,299520,299584,299592`.

Only exposed near rock takes the solid sample. Set `w=1−S(.004,.009,fp)` and branch **before** any loads when w is zero. Use rest coordinates `q=R·p/.24+seed` with fixed orthonormal R. The 240 mm period gives 7.74 mm shards. Use `λ₃=clamp(log₂(max(1,64·fp/.24)),0,6)`. Fetch eight modulo-n neighbors of `fract(q)·n−.5` and trilinearly mix the decoded fields. For the x derivative of that interpolant use

$$
g_x=\frac{n}{.24}\sum_{j,k=0}^1 (H_{1jk}-H_{0jk})\,w_j(t_y)w_k(t_z),\qquad w_0(t)=1-t,\ \ w_1(t)=t .
$$

Permute for y,z. Interpolate both the fields and these metric gradients across levels, then bring the gradient back by `transpose(R)`. This derivative of a trilinear polynomial is piecewise continuous within cells. Blend its bounded tangent component `.0007·g/(1+.0007·length(g))` with weight `.24w` into the positive height gradient, multiply access by `mix(1,A,.55w)` and add `w·(.18(P−.5)+.10I)` to pigment. This costs 8 table reads at one level or 16 in transition, with no separate normal march. At this cutoff λ₃ < 1.264, so production only touches levels 0…2. The complete chain supports the far-field diagnostic. Levels 3…6 account for just 585 words but four dispatches. If cold command overhead dominates, omit those four passes and limit the table to 299,008 elements with λ₃ capped at 2. The captured M20:1324–1392 tetrahedron, parallax intersection and horizon rays would exceed this budget. M4:1–37 is a periodic spray turbulence field and has no material or diffuse transport dependency.

### 2.5 Projection and exact fetch counts

M20:1229–1277 supplies the obliquity exponent, mip bias and plane convention. Use the actual cameras (`R/ravine_common.wgsl:102–150`, `N/site_common.wgsl:57–119`). For unit geometric N and view V,

$$
z=\max(.08,(p-eye)\cdot fwd),\quad fp=\frac{2z\tan(\theta_y/2)}{\max(1,H_{\rm view})}\max(.11,|N\cdot V|)^{-.38},
\quad \lambda=\operatorname{clamp}(\log_2(\max(.001,512\,fp\,\sigma))-.66,0,9).
$$

Use `cam.tan_y` or `cam.tan_half_fov`. σ is cycles per metre of the chart, including any object scale. Use its largest axis rate for anisotropic charts. At 720p and normal incidence, Ravine cam 0 gives 2.532 / 12.659 mm per pixel at z = 2 / 10 m. North Shore cam 0 gives 2.188 / 10.942 mm. A 24 mm rosette spans about 9.48 / 1.90 Ravine pixels. A 7.74 mm shard spans 3.06 / .61. Expect stable aggregate roughness on the distant wall and individual grains only near the viewer.

Use `q=N⁴` componentwise and `wᵢ=max(qᵢ−min(q),0)` normalized by their sum. For an exact or near three-way tie avoid M20's degenerate 0/0 limit. Let `d=max(q)−min(q)`. Blend from equal weights to those normalized weights with `S(0,.015,d)` using a guarded denominator. Use the third plane only within that small tie region. Skip identically zero weights. For X/Y/Z use `zy/xz/xy` with positive height gradients `(0,sᵥ,sᵤ)/(sᵤ,0,sᵥ)/(sᵤ,sᵥ,0)`. Scale the lifted slopes by the same b used in Q. Blend optical scalars and lifted gradients with the **same** weights. Set `u=g−N·dot(N,g)`, `n₁=normalize(N−u)` and `N′=normalize(n₁+V·max(0,.015−dot(n₁,V)))`, preserving the viewer-facing hemisphere as in `micro_atlas_baker.wgsl:57–65`. If rotating the chart, rotate the gradient back first.

Start with a continuous transition `t=S(.30,.70,fract(λ))` between floor and ceiling. If t is exactly zero or one, sample just the corresponding level. Use real branches, since WGSL `select` evaluates both arguments. For optics use `max(1,λ)` and the same rule. Widen to `t=fract(λ)` if the motion test exposes mip bands.

| Active path, per layer | Plateau bilinear instructions | Transition instructions |
|---|---:|---:|
| One chart, hot map only | 1 | 2 |
| Biplanar, hot map only | **2** | 4 |
| Biplanar, both maps | 4 | ≤8 |
| Three-way tie, both maps | 6 | ≤12 |

These are filtered texture instructions, each covering up to four physical texels. Extra moss, M5, PCF and GI are additional. The old atlas helper explicitly loads two maps × four corners × two levels plus a relief tap per plane (`stdlib/textures/micro_atlas_baker.wgsl:4–30`). The new gutters buy hardware bilinear interpolation within a subrectangle.

For wood, preserve a surface chart even in motion. `N/world_passes.wgsl:191–234,237–285` already emits `(4u,h/2)` on trunks. Swap the log's `(5t,2u)` to `(2u,5t)`. Change branch `qv.x` to `(face+qv.x)/4` for one circumference, retain `3s` longitudinally. Use the ring tangent and growth axis from the vertex generator for slope lifting, with analytic rates `(wraps/(2πr), repeats/length)`. Pass those rates and axis if needed. Project the axis onto N's tangent plane, preserve the sign of increasing ring u, and attenuate the longer-pitch slope by `min(rateU,rateV)/max(rateU,rateV)` on that axis. `R/ravine_botany.wgsl:440–468` already carries circumferential UV. Keep chart offsets per tree or branch and periodic at the seam. For trunk/log use a low-frequency weather field shared with habitat to mask repetition, never random per-pixel offsets.

## 3. Startup canopy transport

### 3.1 World box and allocation

Use cubic cells `h=1/3 m`. `size=(48,48,96)` gives **221,184** cells, exactly divisible by eight on every axis. A 36-high box leaves an odd 9 cells along y before the final reduction. This choice avoids inventing a last-row rule. In Ravine use `O=(−8,−10/3,−24.5)`, upper corner `(8,38/3,7.5)`. In North Shore use `O=(−8,−5/3,−22)`, upper corner `(8,43/3,10)`. Centre `p=O+h·(i+.5)`. Ravine's nominal −2.65 m pool and y=10.5 m rear wall fit (`R/ravine_common.wgsl:239–266`, `R/ravine_gorge.wgsl:47–102`). North Shore clips the outermost 0.5 m of the west bed and upper 16–27 m trunks, while covering the shrine, log, low crowns and stream (`N/world_passes.wgsl:292–301,891–939`, `N/site_common.wgsl:318–349`). Preserve tall geometry in live sun shadows. The field represents static coverage at rest. It cannot track moving fronds or resolve a 2 cm crevice.

| Level ℓ | Logical grid | 12 columns of z slices | 8×8 dispatch groups on tiled extent |
|---|---|---|---|
| 0 | 48×48×96 | 576×384 | 72×48×1 |
| 1 | 24×24×48 | 288×96 | 36×12×1 |
| 2 | 12×12×24 | 144×24 | 18×3×1 |
| 3 | 6×6×12 | 72×6 | 9×1×1, guard y |

For `n=48>>ℓ` map `(x,y,z)→(x+n·(z%12),y+n·(z/12))` with integer division. Invert `a` by `(a.x%n,a.y%n,a.x/n+12·(a.y/n))`. Clamp neighborhood taps in 3D before tiling. This generalizes `stdlib/lighting/froxel_fog.loft:12–25` and `froxel_fog.wgsl:53–69` without a camera-dependent z transform.

| Allocation | Bytes |
|---|---:|
| `CvCoat`, `CvDirect`, `CvReturn`, each 576×384 rgba16f | 5,308,416 |
| `Cv1`, `Cv2`, `Cv3`, single shared set of three rgba16f reductions | 252,288 |
| `CvField`, six panels in a 3×2 grid, 1728×768 rgba16f | 10,616,832 |
| `CvSeeds`, 3072 × 48 B, `CvMasks`, 432 × 96 × 4 B, `CvLine`, 96 × 16 B | 147,456 + 165,888 + 1,536 |
| **Total** | **16,492,416** |

Reuse `Cv1…3` only **after** `cv_return` finishes. Direct and returned level zero stay distinct. This saves 252,288 B and three declarations. Reference M6's 87.65625 MiB is only the final field. The whole reference transport allocation is 128.34564 MiB. Our final field is 10.125 MiB with all RGB vector moments and all sky tensor components.

### 3.2 Supply actual scene reflectance before M6

The captured M6:17–23,55–85 consumes an existing 3D coat. Neither R6 graph supplies it. Add the following three load passes before the nine transport dispatches. This input is the difference between spatial bounce and a 3D cache of the current analytic guess.

1. **Seeds** — 48 groups of 64. One writer per fixed ID. Each row has three vec4f values `a,b,c`. For a capsule use `a=(start,r)`, `b=(end,0)`. For an axis-aligned ellipsoid use `a=(centre,0)`, `b=(radii,1)`. `c=(linearDiffuse,τ)`, with τ=0 unused, τ<0 solid, τ>0 leaf optical thickness. Zero every unused row. Threads 0…95 also write `CvLine[z]=(waterY(z),O.y,h,0)` at the slice centre. Water is 0 here for Ravine and `ns_water_mean_y` for North Shore. Never take the animated ripple or a camera value into a seed.
2. **Bins** — grid of 6×6×12 bricks, each 8³ cells. One u32 per brick per 32 sources. Dispatch 648 groups of 64. Thread `j` handles `brick=j/96, word=j%96`. Test the 32 primitive bounds in order against the brick box expanded by half a cell. Write the intersection mask once. Exactly 1,327,104 box tests, no list overflow, no append or sort. Capsule bounds are componentwise endpoint min/max ±r. For ellipsoids with positive radii r use half-extent `r·(1+.5h/minComponent(r))` against the unexpanded brick. This conservatively bounds the scaled edge ramp even on the long axis. Index bricks x-fastest.
3. **Coat** — one thread per cell. Evaluate the site's bed and walls once at the cell centre. Walk 96 words of that brick in order, clearing the lowest set bit after each visit. This scans 21,233,664 words, avoiding 679,477,248 full primitive tests. For capsules use distance to the clamped segment minus r, guarding zero length. For ellipsoids use `(length((p−centre)/radii)−1)·min(radii)` for the edge ramp, an approximation for elongated bodies. For solids use `aₛ=sat(.5−distance/h)`, taking maximum coverage with stable lower-ID priority on ties. For foliage use `tᵢ=τᵢ·sat(.5−distance/h)`, `T=Σtᵢ`, `a_f=1−exp(−T)` and `ρ_f=Σ(tᵢρᵢ)/max(T,10⁻⁶)`. Start with τ=.09 per Ravine four-spray crown cluster and .18 per North Shore ten-spray bough, .22 for fern rosettes. These are fitted starting values. Inspect cumulative roof opacity before changing sun power. Composite `a=aₛ+(1−aₛ)a_f`, `ρ=(aₛρₛ+(1−aₛ)a_fρ_f)/max(a,10⁻⁶)`. Store **straight** `(ρ,a)`, black for vacuum. The radiance pyramids below are premultiplied.

Site-specific inputs stay in scene WGSL. Factor the existing placement math into rest helpers shared by drawing and seeding. Use proxy geometry sized from those helpers. Keep the proxy's actual albedo independent of the light it will receive. Suggested linear donor means are `(.23,.20,.16)` limestone, `(.12,.115,.105)` granite, `(.42,.315,.195)` sand, `(.15,.10,.065)` timber and `(.085,.145,.032)` foliage. Tint moist upward rock toward `(.10,.14,.032)` from geometric exposure to water and slope alone. Derive that slope from the same rest shape or the local analytic bed. Do not feed the final sky-opening field back into its own coat.

- **Ravine** — For the bed use `p.y−rav_bed_height(p.xz)`. Signed distances on the air side of the walls are `p.x−rav_left_wall_x(p.y,p.z)` and `rav_right_wall_x(p.y,p.z)−p.x`. Back wall uses `p.z−gorge_back_pt((p.x+6.2)/12.4,(p.y+2.2)/12.7).z`. Restrict to the authored spans at `R/ravine_gorge.wgsl:47–80` and join the bed below the walls to avoid side leaks. Keep the arch opening hollow with 16 tapered-segment proxies along the actual quadratic spine, using midpoint radii from lines 84–101. Use 18 `rav_boulder_spec` ellipsoids scaled by `(1.16,.72,1.06)` and the 72 embedded cobbles from lines 105–159. Keep the warm sand mask (`R/ravine_common.wgsl:230–239`). Add 22×12 branch segments, 1,360 four-spray crown clusters, 180 ferns, 340 palms, 80 taro, 108 vines and 18 culms. **2,456 records**. Derive each cluster's bounds from its rest roots and blade extents (`R/ravine_botany.wgsl:17–26,140–175,440–498`). Use the pre-bend branch position, since `t=0` can still have gust displacement. Fold tiny moss into the donor tint.
- **North Shore** — `p.y−ns_terrain_height(p.xz)` gives the bank. Include 18 boulders, 96 cobbles, 20×14 tapered trunk segments, 24 log segments, 56×8 branch segments, 431 bough clusters, 80 ferns, 160 shrubs, 30 vines and two shrine solids for the base and roof. **1,569 records**. Keep the firebox gap open and flame live. Sources at `N/site_common.wgsl:168–204,276–297,318–349` and `N/world_passes.wgsl:108–188,191–285,322–363,615–622,903–941`. Use the actual pushed `clear_root` and low saplings. Omitting the sun-clearance displacement would bake a shadow over a deliberately open shrine. For boulder proxies use the physical radii and account for the top cut in lines 86–105. Preserve the same centres if the shoreline lane moves stones.

### 3.3 M6 transport, in execution order

**Inject** (`M6:29–105`). Compute the outward opacity difference `g=(a[i−eⱼ]−a[i+eⱼ])ⱼ` with clamped coordinates. Let `n=g/max(.001,|g|)` and `w=S(.39,.93,|g|)S(.34,.89,a)`. For occupied cells set `p′=p+.094nw`, `d=p.y−waterY` and `I=mix(.44,.093+.88max(0,L·n),w)`. L is the normalized scene sun direction. For sun visibility s, zenith visibility y and second sun test s′ at `p+.189n` use

$$
\begin{aligned}
c&=S(-.2,.1,d)[1-S(.13,.61,d)]S(.3,.81,n_y)S(.03,.09,\rho_r-\rho_b),\\
J&=\left[\rho\left((4.14,3.74,2.79)sI+(.107,.135,.160)y\right)
 +(1.14,.939,.657)c\,s'\right]\exp(\min(0,d)(.71,.28,.40)),\\
D_0&=(aJ,a)+(1-a)W .
\end{aligned}
$$

Set J=0 in empty cells but still evaluate W. Gate c by the actual Ravine beach mask and zero it on North Shore's duff. Keep these M6 source powers for the initial transport comparison. The separate live key uses the site colors at `R/ravine_common.wgsl:17–19` and `N/site_common.wgsl:16–18`. Tie any future sun-power change to reinjection.

**Visibility adaptation.** M6:63–76 uses a 12-tap Vogel disk on each of two static depth maps, angle `2.39996323k`, radii `(.102/32,.102/56)√((k+.5)/12)`, visibility `mean S(−.0025,−.00024,zmap−zclip)`. The Loft scenes have an animated sun map and no zenith map. Use the actual static coat instead of capturing an arbitrary first-frame shadow. Define `V(x,l)` for a unit vector l by starting at `(x−O)/h`, sampling trilinear coat alpha at `+(.96+j)l` in cell units for j=0…63, multiplying `T←T(1−a)` in order. Stop outside the box or set T=0 below .008. Both L.y exceed .77, so 64 steps reach the top even from the floor. Use `s=V(p′,L)`, `y=V(p′,up)` and evaluate `s′` only where c>0. This approximates static visibility at voxel resolution and loses small remote occluders. The live PCF still resolves individual leaves. Do not multiply injected return by PCF a second time.

**Whitewater adaptation.** Use M6:29–53 for Ravine alone. With `H=4.95`, brink `(−.42,−17.4)`, impact `(−.42,−16.15)`, choose 0.91 m lip width from `R/ravine_water_and_post.wgsl:181–190`. Define `v=√(.0441+19.62max(0,H−p.y))`, `T_f=(√(.0441+19.62H)−.21)/9.81`, `u=sat((v−.21)/(9.81T_f))`. The jet offset from the interpolated centreline is divided by `((.422−.127u+.063u²)·.91, .135+.067u+.092·1.25/(T_f·max(.49,v)))` to give f. Set `j=.424exp(−.861 f·f)S(−.253,0,p.y)(1−S(H,H+.177,p.y))`. For `r=p−(−.42,−.064,−16.026)` and `q=r/(.74,select(.635,.205,r.y≥0),.83)` set `b=.497exp(−q·q)`. Then `W.rgb=(.165,.225,.314)j(.78+.41(1−u))+(.297,.454,.571)b exp(min(0,p.y)(2.84,1.35,1.68))` and `W.a=j+b(1−j)`. Apply the bounds in M6:30–32. W already carries its weight. North Shore uses zero W, leaving its two small live riffles and flame independent.

**Merge three levels** (`M6:107–128`). Load children in binary x-fastest order `000,100,010,110,001,101,011,111`. Call `ravine_merge_octant_12path` unchanged (`stdlib/lighting/ravine_canopy.wgsl:85–106`).

$$
P(u,v)=u(1-\tfrac12v_a)+v(1-\tfrac12u_a),\qquad
C=\tfrac1{12}\sum_{\{i,j\}:\,\mathrm{Hamming}(i,j)=1}P(c_i,c_j).
$$

Sum unordered pairs. The resulting pair opacity is `1−(1−u.a)(1−v.a)`. Uniform α gives `2α−α²`, a four-solid slab gives 8/12, a checkerboard 12/12. The generic `stdlib/lighting/radiance_volume.wgsl:9–23` average gives .75 for both patterns. Borrow the x-fastest indexing principle of `radiance_grid.wgsl:4–22`, keeping linear HDR in the tiled targets. `canopy_light_field.wgsl:1–15` supplies a useful gap/scattering comparison but has no occluder volume. Do not layer it over the measured opening.

**Follow a cone** (`M6:135–170`). In u32 arithmetic set `r=7289x+17491y+39103z`, `r=(r xor (r>>13))·1755917`, `r=r xor (r>>16)`. `key=(r&65535,r>>16)/65536` in f32. At integer i of K use `y=1−2(i+.203+.594key.y)/K`, `φ=2.39996323i+6.28318531key.x` and `d=(√max(0,1−y²)cosφ,y,√max(0,1−y²)sinφ)`. Rotate by voxel only. Use the following ordered recurrence in **base-cell edge coordinates**.

```text
L = 0, T = 1, near = 0, start = .46
for i = 0 … 23
    step = clamp(spread * (start + .5), 1, 8)
    x = origin + direction * (start + .5 * step)
    if x.y >= 48
        if i <= 4 then near = T
        break
    m = log2(step)
    medium = mix(sample3(floor(m),x), sample3(ceil(m),x), fract(m))
    L += T * medium.rgb
    T *= 1 - medium.a
    if i == 4 then near = T
    if T < .008 then T = 0 and break
    start += step
return L, T, near
```

`sample3(ℓ,x)` uses the function below with `q=x/2^ℓ−.5` and `n=48>>ℓ`. Use a switch for the four texture handles and skip the second call at integral m. For transport, explicitly clamp sides and bottom at each level and use the top exit above. Never pull a neighboring z tile through a lateral edge. Inspect artificial boundary walls in the controls. The roof visibility march above instead exits the box.

**Return light** (`M6:172–205`). Copy D₀ if `a<.002` or `a>.996 && |g|<.026`. Else `o=i+.5+.624nw` and `kᵢ=mix(.926,4max(0,dᵢ·n),w)`. Skip `kᵢ<.002`. Use 32 directions at spread .312. With `δ=min(0,O.y+h·o.y−waterY)` from `CvLine` at the receiver slice,

$$
R_0=\left(D_{0,rgb}+\frac{a\rho}{32}
  \left[\sum k_i L_i+(.54,.63,.711)\exp((.91,.39,.51)\delta)
  \sum k_iT_i\max(0,.68d_{i,y}+.32)\right],D_{0,a}\right).
$$

Keep the denominator 32 after rejection. Sky in this equation illuminates the **donor**. It remains distinct from the receiver's own sky. Rebuild the same three reductions from R₀, overwriting only the obsolete coarser levels. This preserves the immutable seed principle of `V6/bake_light.wgsl:5–32`. V6's 4 sun samples, 12 upper sectors and 24×2 gather with Snell refraction (`V6/bake_direct.wgsl:12–31`, `bake_light.wgsl:35–81`) are a different estimator. Do not import its 328,377-row light tables or claim its refracted underwater transport.

**Gather** (`M6:207–257`). Use **48** directions and spread .201, origin `i+.5`. M6 actually uses 72. Reserve 64 for a directional error comparison. At `R₀.a>.996` write `(.19R₀.rgb,0)` to panel 0 and zeros to all other panels in the linear encoding below. Otherwise with `⟨·⟩=Σ/K` and `tᵢ=select(0,Tᵢ,dᵢ.y>0)` define

$$
B=5.91\langle L\rangle,\quad B_j=5.91\langle d_jL\rangle,\quad
m=\langle t\rangle,\quad a_1=\langle dt\rangle,\quad
D=\langle(d_x^2,d_y^2,d_z^2)t\rangle,\quad X=2\langle(d_xd_y,d_xd_z,d_yd_z)t\rangle .
$$

`open=4a₁.y`, `close=4⟨max(0,d.y)·near⟩`, `vis=.60open+.40close`. A single invocation writes **all six** storage coordinates, each offset by `(panel%3·576,panel/3·384)`. Do not run the gather over 1728×768.

| Panel | RGB | A |
|---|---|---|
| 0 | B | vis |
| 1 | a₁ | open |
| 2 | Bₓ | X.x = 2⟨dₓdᵧt⟩ |
| 3 | Bᵧ | 2⟨dₓd_z t⟩ |
| 4 | B_z | 2⟨dᵧd_z t⟩ |
| 5 | D | m |

M6 stores `.5+.5Σ(dt)/max(.0001,Σt)` in panel 1. Here store a₁ directly. This intentional linear encoding commutes with trilinear interpolation. Divide by m **after** filtering. Interpolating independently normalized centroids would give a nearly closed voxel the same directional weight as an open one. The six panels retain both the axis of a long sky slit and separate green and warm donor directions.

The conservative loop budget before skips is `221184·(32+48)=17,694,720` cones and **424,673,280** potential steps. .312 has seven fractional steps (3…9) and .201 eleven (5…15), so ≤62 and ≤70 bilinear samples per uninterrupted ray, respectively. The separate upper envelope is **1,182,007,296** bilinear instructions for the two traces, excluding injection. Empty and buried early-outs make this intentionally loose. The critical risk is cold first-frame latency. Report it separately from warm p95. A larger gather cannot repair erroneous donor coverage.

### 3.4 Trilinear read and lighting contract

The shared function takes an already centre-indexed q. Its input texture may be one cone level or the six-panel field. Sample the centre of the last valid texel before the z tile changes. Texture dimensions and slice pitch belong to different coordinate systems.

```wgsl
fn cv_tri(tex: texture_2d<f32>, lin: sampler, q: vec3f, n: i32, off: vec2i) -> vec4f {
    let u = clamp(q, vec3f(0.0), vec3f(vec3i(n, n, 2*n) - vec3i(1)));
    let z = i32(floor(u.z));
    let k = min(z + 1, 2*n - 1);
    let a = off + n * vec2i(z % 12, z / 12);
    let b = off + n * vec2i(k % 12, k / 12);
    let f = u.xy + vec2f(0.5);
    let dim = vec2f(textureDimensions(tex));
    let lo = textureSampleLevel(tex, lin, (vec2f(a) + f) / dim, 0.0);
    let hi = textureSampleLevel(tex, lin, (vec2f(b) + f) / dim, 0.0);
    return mix(lo, hi, fract(u.z));
}
```

Expose `cvgi_sample(p_world:vec3f, N:vec3f) -> CanopyLightOut` in each site as one line calling shared `cvgi_at(p_world,N,origin,pitch,skyColor)`. Keep the scene constants in one place shared with seeding. For a solid, set `n=rc_safe_norm(N)`, `x=(p_world−O)/h+1.02n`, `q=x−.5`. The 1.02 follows M20:1185–1193's .204 m for .20 m cells. Bias by the geometric normal. To use a shading normal n′ for irradiance, call the same evaluator at `p+1.02h(n−n′)` with n′. For two-sided fronds choose the viewer-facing normal as in `stdlib/botany/gorge_flora.wgsl:342–345` and shorten the bias to .25 cells by passing `p−.77h·n`. This reduces the chance of crossing the whole canopy layer.

Read each `P[j]=cv_tri(CvField,NatureLinear,q,48,vec2i(576*(j%3),384*(j/3)))`. For the boundary set `b=S(0,2,minComponent(min(x,size−x)))`. Interpolate from an explicit exterior hemisphere to the sampled **linear moments** by b. The exterior has `B=Bⱼ=X=0, m=.5, a₁=(0,.25,0), D=(1/6,1/6,1/6), open=vis=1`. Below the bottom use zero exterior instead. Outside, branch before all loads. This is a declared boundary condition, with limited upper-trunk shading.

- `m=P5.w`, `centroid=P1.rgb/max(m,.0001/48)`, `open=sat(P1.w)`, `near=sat((P0.w−.6P1.w)·2.5)`. Use raw alpha for the unmix. Never normalize the centroid passed to the tensor evaluator. For the **unit** sky direction used in a reflection, use `rc_safe_norm(centroid)`, attenuating the lobe by open.
- `moment=P2.rgb·n.x+P3.rgb·n.y+P4.rgb·n.z` and `bounce=max(.116P0.rgb,P0.rgb+1.79moment)` componentwise. The requested bounce direction is `normalize((Y(P2.rgb),Y(P3.rgb),Y(P4.rgb)))` when its squared length exceeds 10⁻¹², otherwise zero. Keep all three moments for actual shading.
- Call `ravine_eval_canopy_light_2nd(n,centroid,open,P5.rgb,vec3f(P2.a,P3.a,P4.a),m,near,P0.rgb,P2.rgb,P3.rgb,P4.rgb,skyColor)` once (`stdlib/lighting/ravine_canopy.wgsl:153–183`). It computes `square=dot(n*n,D)+dot(n.xxy*n.yzz,X)`, `I=m(.375+2dot(n,centroid))+1.875square`, `visible=max(.068m,I)/(1+.86max(0,I))` and the RGB return above plus window, haze and gap. This retains M20:1193–1218's convolution with Loft's existing gains. Define `CanopyLightOut` fields in order `bounce_rgb:vec3f, bounce_dir:vec3f, sky_dir:vec3f, sky_open:f32, near_vis:f32, irradiance:vec3f`. They carry evaluated bounce, diagnostic direction, unit opening, open, near and the combined **indirect-only** evaluator result. Avoid adding bounce again.
- Full surface = 12 bilinear samples. For leaves that consume just colored directional return and sky fraction read panels 0…4 (10 samples). Water needs only panel 1 alpha (2 samples). Factor these into explicit short paths so the compiler never has to infer that a texture fetch is dead. Keep fog's live shadow test. The field gives hemispherical access and directional diffuse light. Only the live shadow map resolves a visibility ray to the sun.


A direct implementation of the full read follows. Define the site wrapper wherever the scene constants are visible, mapping `CV_ORIGIN` and `CV_SKY` to that site's origin and linear sky irradiance color. All helper names below are shared. The bottom exterior of zero refers to the input moments. The evaluator retains its .006/.009/.007 floor.

```wgsl
struct CanopyLightOut {
    bounce_rgb: vec3f, bounce_dir: vec3f, sky_dir: vec3f,
    sky_open: f32, near_vis: f32, irradiance: vec3f,
}
fn cvgi_at(p: vec3f, N: vec3f, O: vec3f, h: f32, sky: vec3f) -> CanopyLightOut {
    let n = rc_safe_norm(N);
    let x = (p - O) / h + 1.02 * n;
    let e = min(x, vec3f(48.,48.,96.) - x);
    let w = smoothstep(0., 2., min(e.x, min(e.y, e.z)));
    let up = select(0., 1., x.y >= 0.);
    var a: array<vec4f,6>;
    a[0].w = up;
    a[1] = vec4f(0., .25, 0., 1.) * up;
    a[5] = vec4f(vec3f(1./6.), .5) * up;
    if w > 0. {
        for (var j = 0; j < 6; j++) {
            let off = vec2i(576*(j%3), 384*(j/3));
            a[j] = mix(a[j], cv_tri(CvField,NatureLinear,x-.5,48,off), w);
        }
    }
    let m = a[5].w;
    let centroid = a[1].xyz / max(m, .0001/48.);
    let gap = rc_sat(a[1].w);
    let v = rc_sat(2.5 * (a[0].w - .6*a[1].w));
    let cross_m = vec3f(a[2].w, a[3].w, a[4].w);
    let bx = a[2].xyz;
    let by = a[3].xyz;
    let bz = a[4].xyz;
    let b = a[0].xyz;
    let Y = vec3f(.2126,.7152,.0722);
    let dir = vec3f(dot(Y,bx),dot(Y,by),dot(Y,bz));
    let axis = select(vec3f(0.), rc_safe_norm(dir), dot(dir,dir) > 1e-12);
    let diffuse = max(.116*b, b + 1.79*(bx*n.x+by*n.y+bz*n.z));
    let irr = ravine_eval_canopy_light_2nd(n,centroid,gap,a[5].xyz,cross_m,
                                          m,v,b,bx,by,bz,sky);
    return CanopyLightOut(diffuse,axis,rc_safe_norm(centroid),gap,v,irr);
}
fn cvgi_sample(p_world: vec3f, N: vec3f) -> CanopyLightOut {
    return cvgi_at(p_world,N,CV_ORIGIN,1./3.,CV_SKY);
}
```

## 4. Loft execution and binding contract

### 4.1 Syntax verified in source

- Use `pass label on load reads [...] writes [...] { ... }`. See `scenes/optics_aaa/bench/main.loft:10–22` and `stdlib/lighting/online_nrc.loft:22–37`. For a genuine structural parameter named gain the spelling is `pass label on dirty(gain) reads [...] writes [...] { ... }` (`crates/loft-passes/tests/exec_v4_wave1.rs:166`). The suffix form after the closing brace also exists (`stdlib/lighting/reciprocal_hrc.loft:30–37`). `on_load` and `on_dirty` are **telemetry strings** (`crates/loft-parse/src/parser.rs:856–865`, `crates/loft-passes/src/telemetry.rs:60–72`).
- Use ordinary fixed-size `target` declarations with `pub` on exported images. The runner creates **one D2 mip** (`crates/loft-runner/src/storage.rs:109–127`). Fixed dimensions stay outside the view-resize list and compute outputs have no per-frame attachment clear here (`crates/loft-passes/src/bundle.rs:320–339,351–358` and `crates/loft-runner/src/encode.rs:546–557`). `V6/world.loft:5–16,25–64` demonstrates public atlas outputs, tables and publication. `V6/main.loft:11–23,32–43` demonstrates the seed/light split. The older WGSL checks completion markers (`V6/bake_direct.wgsl:8,31`, `V6/bake_light.wgsl:37,81`). `stdlib/textures/micro_atlas_deposit.wgsl:3–21` and `micro_atlas_surface.wgsl:1–13` splice recipes and emit correlated relief/optics. `micro_atlas_mips.wgsl:1–9,28–69` reduces with workgroup scratch and `micro_atlas_seal.wgsl:1–2` marks completion. Here explicit dispatch boundaries and real triggers remove that ready flag, scratch memory within workgroups and template holes.
- Table identifiers can be schedule arguments (`stdlib/materials/weathered_coat.loft:7–10`). Tables are static by default. Keep `FrameUniform` in reads for table-only passes so they follow the frame path (`crates/loft-passes/src/pipeline/schedule.rs:47–55,101–129`, `frame_pass.rs:94–114`, `authored_compute.rs:184–202,247–250`). No clock access follows from listing the resource. `var<storage,read_write>` goes in **writes** once even when the invocation also reads an earlier, disjoint level. The row stride must match the WGSL array stride.
- `dispatch(alias::entry,[x,y,z], NP_LEVEL: 1u)` supplies positive **workgroup counts** and a named WGSL override. An integer N means [N,1,1]. A target name instead asks for the ceil-divided extent of that declared pass resource. See `scenes/optics_aaa/prism/main.loft:9`, `stdlib/lighting/froxel_fog.loft:12–25`, `crates/loft-passes/src/frame_pass.rs:168–179,204–209,389–396` and `authored_compute.rs:109–117`. Use `override NP_LEVEL: u32 = 0u;` in the page WGSL. Do not use a dynamic dispatch count or a loop that rereads the same mip.
- Authored triggers are evaluated before frame encoding. A load pass runs on the **first due frame** and the runner marks it done. `record_load_bakes` separately handles eligible initializers. Budget the first visible frame or warm it behind loading. No dependence on camera, frame index, time, viewport, animated gusts or sun depth is permitted in this design. The deterministic cached-clock check rejects time/frame index (E504). If a real structural edit becomes interactive, declare the same external dirty dependencies on the entire affected chain. A write earlier in a frame cannot reliably cascade a fresh trigger snapshot. Keep current `anim` and `cam` out of that chain. Check the packed parameter order in `R/ravine_common.wgsl:32–36` before adding any parameter. See `crates/loft-passes/src/authored_compute.rs:64–94,109–117`, `frame_pass.rs:374–377`, `crates/loft-runner/src/initialize.rs:14–51,184–198` and `encode.rs:675–676,711–722`.

### 4.2 Exact material schedule

```loft
use wgsl "nature_pages.wgsl" as np
pub target NatureFine: rgba16f 1544x1058
pub target NatureOptics: rgba16f 776x542
struct NpWord { value:u }

pub schedule nature_pages(stone) {
  table(stone, row: NpWord, capacity: 299593)
  table(NpWork, row: NpWord, capacity: 1747624)
  pass np_s0 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_minerals, [16,16,16]) }
  pass np_s1 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [8,8,8], NP_LEVEL: 1u) }
  pass np_s2 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [4,4,4], NP_LEVEL: 2u) }
  pass np_s3 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [2,2,2], NP_LEVEL: 3u) }
  pass np_s4 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [1,1,1], NP_LEVEL: 4u) }
  pass np_s5 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [1,1,1], NP_LEVEL: 5u) }
  pass np_s6 on load reads [FrameUniform] writes [stone as NpBuild] { dispatch(np::np_reduce_solid, [1,1,1], NP_LEVEL: 6u) }
  pass np_m0 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_deposit, [64,64,4]) }
  pass np_m1 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [32,32,4], NP_LEVEL: 1u) }
  pass np_m2 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [16,16,4], NP_LEVEL: 2u) }
  pass np_m3 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [8,8,4], NP_LEVEL: 3u) }
  pass np_m4 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [4,4,4], NP_LEVEL: 4u) }
  pass np_m5 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [2,2,4], NP_LEVEL: 5u) }
  pass np_m6 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [1,1,4], NP_LEVEL: 6u) }
  pass np_m7 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [1,1,4], NP_LEVEL: 7u) }
  pass np_m8 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [1,1,4], NP_LEVEL: 8u) }
  pass np_m9 on load reads [FrameUniform] writes [NpWork as NpBuild] { dispatch(np::np_reduce, [1,1,4], NP_LEVEL: 9u) }
  pass np_publish on load reads [FrameUniform, NpWork as NpRead]
      writes [NatureFine as NpFineOut, NatureOptics as NpOptOut] {
    dispatch(np::np_publish, NatureFine)
  }
}
```

Publication launches [193,133,1] groups. Guard against the final six excess rows. `NpBuild` is one u32 array global. It aliases different tables in different passes. `NpRead` is a separate read-only global for publication. Draws see `NatureStone` read-only.

### 4.3 Exact GI schedule and site hooks

Use the callback pattern of `stdlib/lighting/radiance_volume.loft:7–20`. A callback puts the site entry in its own WGSL root, keeping all scene functions and labels out of the generic transport code.

```loft
use wgsl "canopy_voxel_gi.wgsl" as cv
struct CvSeedRow { a:v4, b:v4, c:v4 }
struct CvWord { value:u }
struct CvLineRow { state:v4 }
target CvCoat: rgba16f 576x384
target CvDirect: rgba16f 576x384
target CvReturn: rgba16f 576x384
target Cv1: rgba16f 288x96
target Cv2: rgba16f 144x24
target Cv3: rgba16f 72x6
pub target CvField: rgba16f 1728x768

pub schedule canopy_voxel_gi(seed, coat, inject, lin) {
  table(CvSeeds, row: CvSeedRow, capacity: 3072)
  table(CvMasks, row: CvWord, capacity: 41472)
  table(CvLine, row: CvLineRow, capacity: 96)
  seed(CvSeeds, CvLine)
  pass cv_bin on load reads [FrameUniform, CvSeeds as CvSeedsRd] writes [CvMasks as CvMasksWr] {
    dispatch(cv::cv_bin, 648)
  }
  coat(CvSeeds, CvMasks, CvCoat)
  inject(CvCoat, CvDirect, lin)
  pass cv_d1 on load reads [CvDirect as CvSrc] writes [Cv1 as CvOut] { dispatch(cv::cv_merge, [36,12,1]) }
  pass cv_d2 on load reads [Cv1 as CvSrc] writes [Cv2 as CvOut] { dispatch(cv::cv_merge, [18,3,1]) }
  pass cv_d3 on load reads [Cv2 as CvSrc] writes [Cv3 as CvOut] { dispatch(cv::cv_merge, [9,1,1]) }
  pass cv_first_return on load
      reads [CvCoat as CvCoatRd, CvLine as CvLineRd, CvDirect as CvL0,
             Cv1 as CvL1, Cv2 as CvL2, Cv3 as CvL3, lin as NatureLinear]
      writes [CvReturn as CvOut] {
    dispatch(cv::cv_return, [72,48,1])
  }
  pass cv_r1 on load reads [CvReturn as CvSrc] writes [Cv1 as CvOut] { dispatch(cv::cv_merge, [36,12,1]) }
  pass cv_r2 on load reads [Cv1 as CvSrc] writes [Cv2 as CvOut] { dispatch(cv::cv_merge, [18,3,1]) }
  pass cv_r3 on load reads [Cv2 as CvSrc] writes [Cv3 as CvOut] { dispatch(cv::cv_merge, [9,1,1]) }
  pass cv_gather on load
      reads [CvReturn as CvL0, Cv1 as CvL1, Cv2 as CvL2, Cv3 as CvL3, lin as NatureLinear]
      writes [CvField as CvOut] {
    dispatch(cv::cv_gather, [72,48,1])
  }
}
```

In each scene keep the existing WGSL alias. The fragment below uses `rav`. Substitute `world` for the three callbacks in North Shore. Fold the three opening statements of Main into the existing schedule before shadow draws. The injection adapter derives water height from the same site function as the line writer, at the same z centre. The generic return uses the line table. Derive the merge output n from `textureDimensions(CvOut).x / 12u`.

```loft
use stdlib::materials::nature_pages::{nature_pages,NatureFine,NatureOptics}
use stdlib::lighting::canopy_voxel_gi::{canopy_voxel_gi,CvField}

schedule site_seed(s, l) {
  pass cv_seed on load reads [FrameUniform] writes [s as CvSeedsWr, l as CvLineWr] {
    dispatch(rav::site_seed, 48)
  }
}
schedule site_coat(s, m, dst) {
  pass cv_coat on load reads [FrameUniform, s as CvSeedsRd, m as CvMasksRd] writes [dst as CvOut] {
    dispatch(rav::site_coat, [72,48,1])
  }
}
schedule site_inject(src, dst, lin) {
  pass cv_inject on load reads [src as CvCoatRd, lin as NatureLinear] writes [dst as CvOut] {
    dispatch(rav::site_inject, [72,48,1])
  }
}
schedule Main {
  sampler(NatureLinear, address: clamp)
  nature_pages(NatureStone)
  canopy_voxel_gi(site_seed, site_coat, site_inject, NatureLinear)
  # Keep existing draws here with the reads below.
}
```

### 4.4 Binding audit

Use `//@import "../../stdlib/materials/nature_pages.wgsl"` and `//@import "../../stdlib/lighting/canopy_voxel_gi.wgsl"` in the two world roots. The water-only North Shore root needs just the latter. Within the GI module use `//@import "ravine_canopy.wgsl"`. Keep `cvgi_sample` with the scene constants and `cvgi_at` in the library so the library also links alone. Use distinct prefixes on all new global declarations and entries. Import aliases share a flattened symbol space, deduplicated by resolved path (`crates/loft-passes/src/naga_link.rs:542–566,611–629,680–709`). Avoid a second declaration of the same sampler in either import.

| Group | Consecutive slots | WGSL global names in order | Type |
|---|---|---|---|
| 0 | fixed | preserve runner ABI including `loft_params` | no added declarations |
| 1 | 0…2 | `CvSeedsRd, CvMasksRd, CvLineRd` | `var<storage,read>` arrays of three-vec4f records, u32, vec4f |
| 1 | 3…8 | `CvCoatRd, CvSrc, CvL0, CvL1, CvL2, CvL3` | `texture_2d<f32>` |
| 1 | 9 | `NpRead` | `var<storage,read>` array of u32 |
| 2 | 0…2 | `CvSeedsWr, CvLineWr, CvMasksWr` | `var<storage,read_write>` arrays in seed, line, mask order |
| 2 | 3 | `CvOut` | `texture_storage_2d<rgba16float,write>` |
| 2 | 4 | `NpBuild` | `var<storage,read_write>` array of u32 |
| 2 | 5…6 | `NpFineOut, NpOptOut` | `texture_storage_2d<rgba16float,write>` |
| 3 | 7 | `NatureLinear` | `sampler` declared in GI, passed as argument to material helpers |
| 3 | 8…9 | `NatureFine, NatureOptics` | `texture_2d<f32>` |
| 3 | 10 | `NatureStone` | `var<storage,read>` array of u32 |
| 3 | 11 | `CvField` | `texture_2d<f32>` |

`R/ravine_loft.wgsl:8–29` already occupies group 3 slots 0…6. `N/world_passes.wgsl:18–44` uses 0 and `N/water_and_finish.wgsl:10–21` uses 0…3. Loft reflects active entry-point resources by global name, including aliases. Unused globals do not count. The compiler checks access, stride and image format (`crates/loft-passes/src/frame_pass.rs:403–435,461–492,808–825`). The runner reserves **two** storage slots in group 0, including for compute. Filterability is derived per entry. Keep field and atlas reads in the fragment stage of these draws. Do not use the same slot for load-only vertex access and filtered fragment access. See `crates/loft-runner/src/encode.rs:173–188`, `bindings.rs:37–44,69–82,104–109`, `storage.rs:347–356` and `crates/loft-passes/tests/targets.rs:159–189`.

| Stage | Authored storage buffers | With group 0 | Storage textures | Sampled textures | Samplers |
|---|---:|---:|---:|---:|---:|
| NP deposit or reduce | 1 | 3 | 0 | 0 | 0 |
| NP publish | 1 | 3 | 2 | 0 | 0 |
| Seed or bin | 2 | 4 | 0 | 0 | 0 |
| Coat | 2 | 4 | 1 | 0 | 0 |
| Inject | 0 | 2 | 1 | 1 | 1 |
| Merge | 0 | 2 | 1 | 1 | 0 |
| Return | 1 | 3 | 1 | 5 | 1 |
| Gather | 0 | 2 | 1 | 4 | 1 |
| Ravine / Shore opaque | 1 | 3 | 0 | 5 / 4 | 1 |
| Ravine / Shore botany | 0 | 2 | 0 | 3 / 2 | 1 |
| Ravine / Shore water | 0 | 2 | 0 | 5 / 4 | 1 |

Render attachments are separate. The largest buffer range is 6,990,496 bytes. Even counting the fixed layout, the maximum is **4 ≤ 6**. No multisampled texture, 3D storage feature, binding array or read-write image needed. Determinism requires explicit level sampling, fixed summation order, initialized tails, unique writers and no non-deterministic capabilities. See `crates/loft-passes/src/naga_reflect.rs:110–119,165–182`. Offline validation must confirm the final linked modules.

## 5. Scene wiring and deletion list

Append these names to the current `reads`. Preserve vertices, culling, depth, attachment order and blending (`R/ravine_loft.loft:17–49`, `N/north_shore_v7.loft:22–58`). The two shadow passes in each scene must remain independent of all new fields.

| Existing pass | Additional reads |
|---|---|
| `gorge_pass` and `terrain_pass` | `NatureLinear, NatureFine, NatureOptics, NatureStone, CvField` |
| Ravine `botany_pass` | `NatureLinear, NatureFine, CvField` |
| North Shore `botany_pass` | `NatureLinear, CvField` |
| Both `water_pass` | `NatureLinear, CvField` |
| `waterfall_pass`, `sky_copy`, `finish_pass` | none |

**Contact and energy.** Preserve `R/ravine_gorge.wgsl:308–314` with `R/ravine_common.wgsl:345–378` and `R/ravine_water_and_post.wgsl:43–57`. Preserve `N/world_passes.wgsl:394–417` with `N/site_common.wgsl:233–274` and `N/water_and_finish.wgsl:90–113`. At identical xz and time use the same `rav_water_state` or `ns_water_surface_world` as the water vertex. Its x component already includes wake height. Pass `0.0` for additional wake to `ravine_wetness_factor` (`WH:173–205`). Use geometric upness and live spray. Mean height in the GI line table has no authority over wetness. Keep `wet.y` absorption once, live GGX/coat and glints, and underwater direct caustic modulation only on visible sun. Water interpolation between mesh vertices remains a separate possible mismatch.

For opaque diffuse use `Lᵢ = albedo · A · can.irradiance / π`. Use `CV_SKY = RAV_SKY_COL` or `NS_SKY_COL`. Add the existing direct BRDF and local source terms separately. Ravine already divides the indirect term by π. North Shore currently uses `albedo*canopy_irr` and divides only direct diffuse by π. Moving Shore to common units changes its exposure balance. Record the fixed-exposure control first. Check actual measured grey-patch brightness before touching gains. In both sites compute GI once at the base shading normal with geometric bias and reuse for the moss overlay. Apply each layer's micro access **once**, to its own indirect term. No extra runtime cone trace.

- **Gorge** — Replace `R/ravine_gorge.wgsl:321–375` with bed page 3 and rock page 0. Preserve golden sand, capillary transition, submerged cobble palette and the reduced .22 cobble slope. Use one xz chart for flat beds. Use biplanar for stone. Retire the four-boulder AO ring, the `beach_gap` visibility override and the `rav_site_canopy` call at 378–401. Keep the real PCF and OpenPBR path at 403–431. Replace the final whole-color `base_ao` / `cavity_ao` product at 458–459 with the local term above. Check the sunlit right bank for real clearance through the crown. Repair placement if it closes.
- **Redwoods and shrine** — In `N/world_passes.wgsl:425–454` use page 1 and the growth charts. Keep live log moisture. At 455–484 use the page 0 chart rate multiplied by 6.4 in **both** UV and LOD, slope amplitude ×.30, P for grain and vertex weather for wear. Preserve eaves and flame. At 485–542 use page 3 plus duff, scale glints continuously by E, retire the six hardcoded contact rings. At 543–609 retain `in.aux.x` cobble lithology, shoreline wet mix, sky reflection and the GGX denominator. Replace both noise roughness and normal with the same filtered material. Use chart multipliers 1.15 and 2.6. The independent metre-based M5 sample is for exposed boulders and cliffs. Omit it for carved trim and smooth cobbles.
- **Habitat** — Move `WH:609–611` weather and colony to the beauty vertex, one interpolated vec4. Use the rest position. Keep the `WH:614–636` slope, moisture, light and live scour equations including `S(−.04,.20,heightAbove+.078weather.y)`. Substitute substrate P for fine and weather.z for the second lichen noise. Reject absent moss before page 2. In the accepted branch use moss P for dome and `sat(cover·(.30+.70P)·(.42+.58P))` for crown. Use the moss normal and A in the velvet terms at `WH:685–716`. Split the existing light calculation into a shared helper with explicit inputs so the analytic API stays usable. Put A on the canopy term alone. Keep sun-gated gold and grazing response. Avoid the noise at 660–682 and duplicated contact terms. The page supplies close surface structure. Existing geometry or the botany lane must supply the silhouette.
- **Leaves** — Read only after the cutout (`R/ravine_botany.wgsl:524–571`, `N/world_passes.wgsl:970–1001`). Evaluate the directional return with the viewer-facing frond normal. Pass open and evaluated `bounce_rgb` separately to `gf_shade_foliage` (`stdlib/botany/gorge_flora.wgsl:342–345,492–509`). That function has its own sky and backlighting. Remove the palm sky/sun floors, warm constant addition, and 1.18/1.45/1.40 bounce boosts. Preserve actual leaf transmission. Light Ravine family 8 bark and 9 culms with the full indirect read plus the live key. Sample page 1 for bark. Free the old analytic field implementations once all consumers move.
- **Water and air** — At `R/ravine_water_and_post.wgsl:131–132,153` and `N/water_and_finish.wgsl:152–157,181–190,229` use the two-tap opening at the interface with up bias. Reuse it for foam. This scalar is insufficient for mirror visibility. Keep directional environment/reflection work in the water lane. In Shore remove the old `shaft_mask` factor consistently from terrain, leaves, water and mist (`N/site_common.wgsl:364–390`, `N/water_and_finish.wgsl:320–347`). Use the live light-space visibility at each mist step in both sites (`R/ravine_water_and_post.wgsl:321–345`). A diffuse sky slit and a hard shaft then respond independently. Never run twelve field samples inside each of twenty fog steps.

## 6. Acceptance and failure diagnosis

The [campaign charter](../00_CAMPAIGN_CHARTER.md) lines 4–9 assigns live work to the orchestrator. The following predictions and checks are for later epochs. Compiler-clean execution, frame time and appearance remain unverified until those receipts exist.

1. **Graph.** After the complete implementation, run `loft wgsl-check --forbid-holes --json` and `loft check --offline --json` on each scene entry with the scene path as the positional argument. Require no holes, every pass `det: true`, 0 B workgroup memory, no implicit-LOD sampling or screen derivatives. Check 18 + 12 distinct authored load labels, existing seven live draws per scene and Ravine's separate DFG initializer (`stdlib/materials/dfg_lut.loft:9`). With unchanged R6 accounting expect 38 / 37 total passes. Inspect active resources and triggers directly if the counts differ. No code under `crates/`.
2. **Memory.** Sum all logical payloads including retained intermediates. The new tables alone are **8,503,748 B** (8.1098 MiB). The new textures are **32,610,688 B**. The offline table counter omits targets (`crates/loft-passes/src/telemetry.rs:30–32`). At 1280×720 Ravine starts at `2048²·4 + 1280·720·36 + 64²·8 = 49,987,584 B` and reaches **91,102,020 B (86.8817 MiB)**. Shore starts at `2048²·4 + 1280·720·20 = 35,209,216 B` and reaches **76,323,652 B (72.7879 MiB)**. Update the stale <40 MiB claim at `N/north_shore_v7.loft:9` in implementation. Excludes other lanes, swapchain, driver alignment, pipelines and runner overhead. Report device allocation separately. A 16 MiB field budget does not imply a 16 MiB scene.
3. **Page invariants.** Fill each recipe with a different constant and sweep every gutter, corner, slot, mip handoff and negative coordinate. Require zero cross-contamination, flat normal and zero excess variance. Repeat with opposite slopes of magnitude .2 and r=.4. At λ≥1, zero resolved tilt gives `r_eff=(.4⁴+.02)^.25≈.4621` before quantization. Test the 2→1 periodic levels. For stone verify the last index 299592 and constant gradients zero. Reject inverted normals at knots, bark seams on the log, swimming on moving branches or sparkles that survive subpixel minification.
4. **Transport invariants.** Enumerating all 256 binary octants here gives **222** where the mean-opacity shortcut differs from the twelve paths, mean absolute error **.048828125**, maximum **.25**. Compare merged opacity against the pair formula within .001 after half storage. Feed a coordinate ramp through the tiled sampler, especially z=11→12, 23→24 and 94→95. In an empty box require B=0, m=.5, `trace(D)=m` and `open=1+4(.5−.203−.594key.y)/48` within half rounding, hence within .025 of one before clamping. Saturated interior uses the early-out. A roof over an otherwise empty receiver must reduce open. Rotate a long slot 90° and check the x/z second moments exchange. Replace a green donor by neutral grey of equal Y at fixed opacity. Sky coefficients should stay identical, the green excess under the ledge should fall, and the strongest bounce direction should point toward the donor. With s=0 there is no injected direct sun or beach glint. Sky return may remain.
5. **Stability and cost.** Compare cold loads at different starting animation phases and cameras. Check page, coat and field hashes on the same backend. They must match. Repeat a fixed warm frame, then move the camera, change anim, resize and cut within an instance. Expect zero repeated startup work. On a fixed 720p camera path compare matched xz water-height samples, target **0 mm** functional difference, and measure mesh interpolation separately. Record cold compilation, first submitted bake time by label, first visible frame, and warm GPU p50/p95 separately. Use the orchestrator's clean exclusive `agent-build --zero-contention` with `tools/gpu_lock.sh`, M4 Metal, 1280×720, f32, det-only, `contended=False`. Match the original 45-frame run and confirm on ≥300 warm frames per camera with identical overrides for each comparison. Report tail misses as well as pass medians. Aim ≤14 ms, require **≤16 ms** whole-frame p95. If warm cost misses, read the A/B/C/D split before changing transport. Reducing the number of startup rays cannot save a warm millisecond.
6. **Appearance.** Lock exposure, camera, time, fog and sun across A/Bs. Review all three views of each scene and repeat the original 220×220→512 bicubic crops at a common reference size (`out/ravine_north_shore_goal/build_scorecard.py:506–524,696–723,792–817`). In cam 0 use Ravine (.24,.72), (.76,.74), (.50,.44) and Shore (.48,.54), (.56,.78), (.24,.62). Add a native cam 2 trunk close-up. For equal-resolution linear-luma crops mask out silhouettes, animated water, alpha edges and sun boundaries. Measure `RMS((G₀.₇−G₂.₀)*Y)/max(.02,mean(Y))` using normalized Gaussian kernels with pixel σ. Seek ≥20% gain over the corresponding R6 material interior in both scenes without increased reprojected static-patch temporal RMS or new clipped highlights. Reject contrast added by blackened seams alone. Inspect separate A, Q, normal, cover, sky-open, near, diffuse-bounce and direct-only views. In blinded same-page comparisons ask reviewers to score overhang contact, fern underside color and slit direction independently. Record the actual score delta even if below +0.4.
7. **Line budget.** R6 raw / unique nonblank are 1,922 / 1,456 Ravine, 1,925 / 1,393 Shore and 2,257 / 1,696 for the four shared files (`GOAL_SCORECARD.md:3–12`). Plan roughly 300 new unique lines for pages, 340 for transport and ≤100 net per site by deleting redundant analytics and reusing placement. The per-scene sum of unique counts would then be at most 3,892 / 3,829 before cross-file deduplication for this scope. Recount raw and deduplicated nonblank on the actual union, including the new schedules. Compare like scopes and disclose unchanged dependencies. Keep the two generic modules and site hooks forkable. Do not duplicate transport in either world.
