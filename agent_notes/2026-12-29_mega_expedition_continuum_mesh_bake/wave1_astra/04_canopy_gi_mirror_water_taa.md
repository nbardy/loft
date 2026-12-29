# 04 · A canopy that lights the gorge, a second camera for the river, and continuous stems

Astra-W1-4 · Wave 1 architecture for Wave 2 · Base `72e1bb98` · 29 December 2026

**Design only.** All source reads and arithmetic were CPU-only. No code, shaders, builds, GPU work or new render receipts. All equations below specify the proposed discrete implementation. Dimensions, gates and expected results are scoped to the [expedition ledger](../00_EXPEDITION_LEDGER.md). R denotes Ravine and N denotes North Shore v7.

## 1. Decisions to freeze

**First integration target** — one 720p T1 spatial build, 73.023 MiB R and 72.491 MiB N before other lanes. N's clean baseline leaves 1.261 ms, less than the mirror allocation alone. TAA adds 14.063 MiB. Keep that measurement separate. [Resource contracts](#8-exact-resource-handoff), [costs](#9-bytes-and-milliseconds-to-reserve) and [acceptance tests](#10-wave-2-handoff-and-falsification) are below.

1. Cut a real line of sight through the rear crest and plant around it. Independently clear the oblique solar paths to the lip and east bank. Bake the final **rest geometry** into 30 cm extinction cells, trace two immutable gathers onto a 60 cm lattice, retain signed RGB spherical harmonics through degree two and all six sky second moments. Pay for the grid once on load. Live wind, the sun shadow and the medium supply moving dapple.
2. Author `stdlib/render/planar_mirror.wgsl` as pure camera, reprojection and filter math. Use ordinary scene draws into a second color and depth view. Tiers are **three static Loft schedules** with one common set of entry points. A runtime uniform cannot remove allocations or draws. Use `OPTICS_TIER` as a manifest/build selection, literal `const OPTICS_TIER:u32` in the selected authored wrapper where needed. No new CLI switch or host specialization. **0 LOC in `crates/`.** Keep existing public signatures for other consumers.
3. Spend the first AA work on actual projected stem coverage. Evaluate it afresh even on a cold frame, in primary and reflected views. Use a deterministic 5/17-sample still or an explicitly indexed, depth-tested temporal resolve for the rest of the image. Keep AA choice independent of optics. The 75 MiB fast path uses spatial coverage each frame, including in motion. Full persistent TAA and repeated stills have separate receipts.
4. Select **T1 at 720p** as the first mirror candidate. Keep T0 as the no-mirror control and timing fallback build. Treat T2 as a quality reference. Require the real mirror images for art sign-off even when a performance run uses T0. A T0 timing cannot qualify T1.

| OPTICS_TIER | View and real mirror | Visible reflection sources | Direct light | Mirror reconstruction |
|---|---|---|---|---|
| 0 | 1280×720, none | SSR only for resolved objects, low-frequency probe/sky on misses | one depth | 12 steps + 4 refinements |
| 1 | 1280×720, 640×360 | sky, full dry terrain, shadow-prefix botany, real R sheet or N shrine and flame | one depth | 3 depth iterations, 4 positive taps, SSR at contacts or failures |
| 2 | 1920×1080, 960×540 | same, full foliage bank | first depth plus tint and second depth | 5 iterations, 9 taps, SSR validation |

### What the images and code predict

The [audit](../../2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md) identifies the right subjects. On the [archived plates](../../../out/astra_4h_ravine_ns/final_renders/) use `Y′=(.2126R+.7152G+.0722B)/255` on **sRGB bytes**, origin top left. R2 at 720p has 139,087 / 921,600 pixels below .03, **15.09% frame-wide**. The right third `[853,1280)×[0,720)` is worse at 65,516 / 307,440, **21.31%**, mean .13154 against .18114 overall. R0 mean .21529, black 4.52%. Lifting every black would erase the depth under the bridge. The predicted improvement is concentrated on surfaces that face the bright return.

* R currently runs `inject → reduce → return_light → gather → grow_flora`. It lights a proxy crown, the gather boosts the donor and `gorge_light` divides it back down. N grows first but substitutes 152 broad graft volumes. Both lose angular structure. The old `cg_sky` knows only an upper-hemisphere opening and vector. The second-order evaluator in `ravine_canopy` has different normalization and extra artistic terms.
* R `reflected` intersects an analytic strip, shades `veil` and compares against a primary-eye occluder. N uses `wick_hit` and a canopy estimate. Neither has the hidden surfaces visible to the water. A mirror must resolve occlusion from below the mean plane. R `shaft` also puts light at fixed coordinates independent of the actual gap.
* `sr_aa` sees center samples and rejects the depth/medium discontinuity at a stem. At 10 m, 720p and 43° vertical field, a one-metre `rs_sword` tip is `2 × .0044 × .06 = .000528 m` or **.0483 px** across. Even 17 samples can miss it. A linear filter cannot reconstruct an input made entirely of misses.

## 2. World geometry is the aperture

Units are metres, +Y up, radiance in linear scene RGB. `S` and `v` point from the surface toward sun and eye. `D` points along the viewing ray. Reuse the existing light and camera functions. R has `S=(.31974431,.83932881,.43964842)`, `E☉=(5.90,5.42,4.35)`, `Lsky=(.60,.78,.94)`. N has `S=(-.46485723,.77476540,-.42853980)`, `E☉=(6.45,5.80,4.70)`, `Lsky=(.68,.83,1.02)`. Sun color is incident normal irradiance. Sky color is dome radiance. Keep the narrow solar disk out of the diffuse sky integral.

**R0 sight test.** The eye `(-.10,1.40,4.35)` aims at `(.71,2.63,-14.80)`, vfov 49°. At zero dolly the clearing center `A=(-.15,8.40,-12.50)` projects to **(605.10,89.41)**. The same ray reaches `(-.165,10.436,-17.40)`. Chart 3 ends at `-3+rear_height(x)`, about 14.6 m there. Removing leaves alone leaves stone. `D·S=-.08488` at A, so a forward solar lobe cannot light the center. Use transmitted skylight, sunlit leaves on the rim, lit aerosol along the ray and the actual sky behind it.

Apply these initial world-space changes together. `s(a,b,x)` denotes smoothstep, `sat` clamps to [0,1]. All positions below are proposed starting values for a testable composition.

```text
d = abs(x+.165)
top(x) = mix(8.55 + .18 sin(3.1x) + .10 sin(7.3x),
             -3 + old_rear_height(x), s(.64,1.65,d))
rear_height(x) = 3 + top(x)
d_rear(p) = max(p.z - rear_surface(p).z, p.y - top(p.x))
view_axis(z) = (-.10,1.40) + (z-4.35)/(-12.50-4.35) * (-.05,7.00)
r_view = length((p.xy-view_axis(p.z))/(1.00,.85))
solar(p) = p.xz + S.xz*(8.40-p.y)/S.y
r_sun(p) = min_i length((solar(p)-C_i)/radii_i)
```

Use `d_rear` in `geology` before the minimum over solids. The old clamped `support` lookup continues the rear rock infinitely above a lowered crest. Rebuild `Rest`, rear UVs of `cleft`, roots and the launch row from the new surface. Preserve `brink`, the mouth and the bridge. Check the actual displaced triangles for closure. For crown stations over `-18.5<z<-7.5` keep the core `r_view<.70` free of wood. For the solar corridor above each receiver use these projections onto y=8.40.

| Receiver | C in XZ | radii in XZ |
|---|---|---|
| Lip `(-.42,3.14,-17.4)` | (1.584,−14.645) | (.80,.65) |
| East sand, nominal `(2,0,-13.65)` | (5.20,−9.25) | (1.15,.92) |
| Water `(0,0,-12.4)` | (3.20,−8.00) | (.86,.74) |

Reevaluate the second center from the actual exposed sand support. Cull a candidate receiver if submerged or under rock. Trace the solar line against `wall(+1,y,z)` and `back` before changing foliage. If east rock still intercepts it, extend the existing high flare to `max(wall,x_ray+.35)` inside the corridor, tapering with `1-s(.6,1.2,r_sun)` above the ledge. No negative-space masks on the image. Keep N's existing creek `gap` and grade.

Adjust the first nine `fork_at` crown frames, the corresponding `segment` endpoints and the attached `understory.place` groups once in rest space. For an ellipse in local coordinates u and physical semiaxes b, push an intrusive tip by `b * normalize(u) * max(0,r_min-|u|)` in XY for the view then XZ for the sun. Resolve zero radius using the stable branch azimuth. Apply `s(.35,1,t)` along its branch from root to tip, propagate the frame to grafts. Use `r_min=.70+radius/min(b)` for wood, .52 plus the projected bounding radius for full sprays, allowing leaf tips to articulate the rim. Recheck both projections and the displaced branch segments, including sway. Move coincident roots to the next valid rest-site candidate in seeded order. Keep actual occluders in the penumbra. Target 35–65% transmitted sun over the two 1 m receiver patches and >70% visible sky within the small center cone, sampled on a fixed 16×16 grid. One camera move must reveal parallax of the opening.

## 3. Two gathers, one runtime atlas

### Load-time dependencies and cell ABI

Retain `seed_pages → filter_pages` and `rest_sites`. Both scenes then run `grow_flora → clear_cover → cover → inject → return0 → gather0 → return1 → gather1`. Bake at rest with a zero wind displacement. Use the same expanded prototype transforms and triangle ownership as the draw, independent of camera or `anim`. Do not bake a moving shadow at the first photographed time. Solar visibility for this static solve comes from the same occupancy grid. The live solar maps are separate.

| Storage | Extent or rows | Meaning |
|---|---|---|
| `Cover` | 184,320 × two u32 | area sum and winning triangle rank, reset each bake |
| `Vox` | 384×480 rgba16f | premultiplied diffuse reflectance and opacity, emission handled separately |
| `Exitant` | 384×480 rgba16f | premultiplied outgoing radiance and opacity, overwritten only after gather0 |
| `Raw` after `hp_filter` | existing 1280×256 rgba16f | ten 192×120 tiles, 960×240 used. Signed RGB coefficients and sky statistics |
| `Coarse, Bounce, Opening` | removed from these schedules | no implicit savings for any other allocation |

Retain `CG_ORIGIN=(-7.2,-2.4,-21.6)`, `h=.30`, `dims=(48,40,96)`. Probe centers are `origin+2h*(i+.5)` for `(24,20,48)`, 23,040 probes. `index=x+48*(y+40*z)`. For either grid `addr(i,N)=(x+Nx*(z mod 8),y+Ny*floor(z/8))`. Plane k starts at `(192*(k mod 5),120*floor(k/5))`. Limit probe dispatch to **192×120** within the larger allocation. For group size (8,8,1), use 24×15 groups, fine passes 48×60. Clear 2,880 groups of 64 cells. Cover uses one lane per triangle over the actual submitted botany bank, 11,986 groups R and 12,671 N at 64, with a final bounds check. Terrain continues through the site's signed `geology/donor`. Exclude woody primitives already in those solids. Delete the duplicate ellipsoids. Use the full bank for coverage even when the mirror omits moss.

Follow Fern's microtriangle centroids for a triangle in cell units `a,a+x,a+y`. Skip degenerates `A=.5|x×y|<2e-6`. Let `r=clamp(ceil(1.46 max(|x|,|y|,|x-y|)),1,12)`. For `j=0..r-1` and `0≤i<2(r-j)-1` use `uv=((floor(i/2),j)+((i mod 2)+1)/3)/r` and floor `a+uv.x*x+uv.y*y`. Reject outside before converting to u32. There are exactly `r²` samples.

Use `Q=max(1,round(8192 A))`, `m_k=floor((k+1)Q/r²)-floor(kQ/r²)` in row order. Skip zero mass. Accumulate `atomicAdd(sum,m_k)` and `atomicMax(rank,(min(m_k,1023)<<22)|(id+1))`. The winner supplies material class and orientation. For an unconditional u32 bound at up to 4,194,303 triangle slots, limit **each cell contribution per triangle** to 1,023 units. Compute `min(1023,prefix+m_k)-min(1023,prefix)` with the prefix over earlier centroids in this same cell when `Q>1023`. Bound Q to 16,777,215 before multiplying by ≤144. Report any mass clipped by this guard in the CPU bake audit. The maximum sum is 4,290,771,969. Use a separate dispatch to read plain u32. Never associate the winning material with a last-writer color store.

For covered leaves/wood use `a_b=1-exp(-κ sum/8192)` with κ=1.02 for leaves and 2.85 for wood, selected by the winner. This representative-material approximation loses mixtures in a single 30 cm cell. Combine rock `(c_g,a_g)` first, `a=a_g+(1-a_g)a_b` and `c=c_g+(1-a_g)a_b ρ_b`. Use exactly the rest pigment of the winner. Preserve R whitewater using its existing rest-sheet/foam shape `w=max(.48 sheet,.74 foam)`. Composite `(w*1+(1-w)c,w+(1-w)a)`, recompute `e=w*(.33,.51,.48)` in both returns. This separates the existing excess over unity without saturating it into albedo. Do not inject a second local lamp into N surfaces that already receive `ns_lantern_light`. Let lit shrine donors return that light indirectly.


### Radiometry and the angular solve

Let `J=E/π`. A Lambert surface returns `ρJ`. Sum radiance before exposure. For every direction use a bounded 3D DDA. From a probe at a fine-grid corner choose the positive-side cell of `p+10⁻⁵h ω`, meaning the cell just ahead of the ray, including that first cell. For emission from a voxel center **skip its own cell**. Per axis `Δt=h/|ω_i|`, first t is distance to its next face divided by `ω_i`. Assign +1e30 for a zero component before any division. Advance all axes tied at the minimum within `10⁻⁶ max(1,t)`. Stop at the volume boundary, a specified segment end, `T<1/1024` or 184 iterations (48+40+96). Use the cell as one opacity event. With premultiplied `X=(C,a)` start `(B,T)=(0,1)` and update in order

```text
B ← B + T C
T ← T (1-a)
V(ω) = T_exit * [ω.y>0]             N(ω) = T at min(.9 m,exit)
```

Terminated opaque rays have zero residual sky. The cutoff bounds omitted radiance by `max_source/1024` for bounded sources. This is a voxel transport approximation. It differs from the current 8+8 ray march and gain `12/(5+T)`. Keep the twelve-path octant reducer for old consumers and a numerical control only. If used for hierarchy experiments, average the 12 opposing 2-cell paths with `A(1-B.a/2)+B(1-A.a/2)`. Two .5 opacities give .75. A mip must never be composited again over its own children.

Define the outward rock normal as the normalized negative central difference of `Vox.a`, one-sided at an edge. For leaf-dominant cells use the winning triangle's geometric normal. For a vanishing gradient select the winning normal if available, then +Y as the explicit isotropic-solid convention. Compute `V_s` by DDA toward the **scene's** S, including the real gap. With cell premultiplied reflectance c, leaf fraction `a_l=(1-w)(1-a_g)a_b [winner is leaf]`, and hemispherical transmission t from §4, use the following two-sided, isotropized donor model. In mixed cells retain the split `c=c_s+c_l` by recovering `a_g` from `a,a_b,w` via `1-a_g=(1-a)/[(1-w)(1-a_b)]` if the denominator exceeds .05. Otherwise recompute the site solid. Set `c_l=a_l ρ_b`, `c_s=max(0,c−c_l)` and handle the whitewater as solid diffuse plus emission.

```text
D0 = e + (c_s max(n·S,0) + .5 (c_l+a_l t) |n·S|) E☉ V_s/π + c_s E_local/π
X0 = (D0,a)
G0 = gather(X0)
D1 = D0 + c_s J0(n) + .5 (c_l+a_l t) [J0(n)+J0(-n)]
X1 = (D1,a)
G1 = gather(X1)
Jk(n) = Lsky I_k(n) + diffuse_irradiance(B_k,n)
Lreceiver = ρ [J1(n)+E☉ V_live max(n·S,0)/π+E_local/π]
```

`E_local` is zero for R. N applies the scene lantern angular term at the donor. The factor .5 averages flux over two outgoing sides. Sky first enters at G0. G1 includes sky seen directly, sky reflected once and sunlight returned up to twice. **Recompute D0** in return1 from unchanged Vox and Cover. Do not read and write Exitant in one pass. Gather0 overwrites `Raw` only after page filtering, return1 reads that immutable result, gather1 replaces it. Each gather launches 1,105,920 primary rays, ≤203,489,280 fine-cell visits before early outs. Two return passes cost ≤67,829,760 additional solar visits before empty-cell rejection. Profile the bake separately from steady frames.

For `j=0..47` in increasing order, use `ω=sector_direction(j/2u,f32(j&1u))`. The signed permutations have exact polynomial moments through degree four within f32 roundoff. For each ray call `project_irradiance(&B,ω,B_ray/48)`. Separately accumulate full-sphere, unnormalized sky statistics

```text
M = Σ V/48                   U = Σ Vω/48                  Q = Σ Vωωᵀ/48
N = Σ N(ω)/48               O = 4 U.y                    tr Q = M
k_y = .25 / ((.860376165+.474897731+.185)/6)
Uc = (U.x,k_y U.y,U.z)
I(n) = sat(.375 M + 2 n·Uc + 1.875 nᵀQn)
```

The tiny vertical correction calibrates the discrete upper hemisphere. Keep **raw** U for recording, covariance and O. With an empty upper dome `M=.5`, `Q=I₃/6` and `U.y=.253378983`, giving sky weights 1, .5, 0 at up, horizontal and down. A closed room gives zero. Two opposing slits can have identical first moments and different `nᵀQn`. `Q/M−(U/M)(U/M)ᵀ` diagnoses opening spread for `M>0`. No normalization of U or Q before interpolation.

| Atlas k | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|---|---|---|---|---|---|---|---|---|---|
| rgb | mean | x | y | z | xx | yy | xy | yz | zx | N, O, validity |
| a | M | Ux | Uy | Uz | Qxx | Qyy | 2Qxy | 2Qyz | 2Qzx | solar T |

`Qzz=M-Qxx-Qyy`. Use `(xy,yz,zx)·(2Qxy,2Qyz,2Qzx)` once. For a comparison against `ravine_eval_canopy_light_2nd` its cross order is **xy,xz,yz**, `sky_dir=Uc/max(M,ε)`, `sky_mass=M` and its raw first bounce moments are `.5*(B.x,B.y,B.z)`. Compare the polynomial before its floors and compression. Production evaluates the above I directly. For RGB, with angle cosine t the actual diffuse kernel is `1+2t+(15/8)(t²−1/3)`. The nine coefficients per weighted sample are

```text
[1, 2x, 2y, 2z, (15/8)(x²-z²), (15/8)(y²-z²), (15/4)xy, (15/4)yz, (15/4)zx]
basis at n = [1,nx,ny,nz,nx²−1/3,ny²−1/3,nx ny,ny nz,nz nx]
```

Clamp signed sums only after trilinear reconstruction and evaluation. Return constant, linear and quadratic bands at gains `1,2/3,1/4`. Do not apply π again. Remove `gorge_light`'s compensating divisor and synthetic ambient once the new field is connected. Feed `πJ` to irradiance consumers such as `GfLight.front/back`. Evaluate receiver albedo once. A sphere contact outside the represented geometry may multiply only its occluded indirect lobe by `1-sphere_occlusion(n·axis,r/d)`. Do not multiply the new field by baked AO again.

**Probe lookup.** Bias along the facing geometric normal by .30 m for solid surfaces. For thin blades query once at the blade center, evaluate both ±n from the same angular coefficients. Use ±.15 m separate samples for close T2 leaves. Set `q=clamp((p-origin)/.60,.5,dims-.5)`. At z0=floor(q.z−.5) and z1=min(z0+1,47), sample `(planeBase+addr((0,0,z),dims)+q.xy)/(1280,256)` using `textureSampleLevel(...,0.)` and mix by `fract(q.z-.5)`. Clamp locally before adding tile origins. Fade to the analytic exterior dome and zero donors over the last .30 m of the volume. Mark validity `1-mean(a)` of the eight fine cells. At bake time relocate a probe with validity <.2 by .15 m along the outward occupancy gradient, bounded to the same coarse cell. Test leakage behind a closed wall. T1 uses 18 bilinear fetches per lookup. The tenth tile is diagnostic. Fetch at vertices for distant botany, evaluating both sides per vertex and interpolating the two RGB values. Keep per-fragment angular evaluation on near stone and near leaves. Reuse those coefficients for broad glossy returns.

### A finite bright donor when 48 directions miss the sand

A 60 cm pool of sunlight ten metres away subtends far less than `4π/48`. Use Fern's explicit aperture sampling for the **direct solar diffuse return of a finite receiver patch**. This is the proposed extension for the east recess. Keep the regular solar deposit elsewhere. Mark dry bed cells with support inside the 0.70 m horizontal disk centered on the exposed east-bank support above. Remove exactly their `c_s max(n·S,0) E☉ V_s/π` contribution in **both** return passes. They still block and receive indirect light. No bright residual is placed in stone or air. N starts with no special patch.

For each probe project 64 fixed equal-area samples `r_k=.70 sqrt((k+.5)/64)`, `θ_k=kπ(3−√5)` onto the same triangulated bed. Select only samples that map to the marked cells and are dry, sunlit and front-facing. DDA to the sample excludes the endpoint cell and stops at the first nearer solid. Recover actual receiver normal m and pigment. For `d=sample−probe`, `w=d/|d|`, `dA=π(.70)²/(64 max(.1,m.y))`, accumulate into the RGB SH at each gather with

```text
Lk = ρsand max(m·S,0) V_s E☉/π
Ωk = dA max(-m·w,0) / max(|d|²,dA/π)
weighted = Lk Tsegment Ωk / (4π)
```

Cap the total solid angle at `2π` with one common scale. For a front-facing, unobstructed disk, the exact on-axis Lambert weight is `r²/(distance²+r²)`. Use this to check the quadrature before SH truncation. This patch replaces the marked cells' direct return with area quadrature. The two representations differ at disk boundaries, so compare the energy integral on a surrounding hemisphere. Count ≤1,474,560 extra visibility rays per R gather. Precompute the 64 bed positions and radiances once per bake in unused `Raw` texels outside the ten tiles **only if** stored in a separate pass with no simultaneous Raw reads and writes. Simpler default is to compute them locally from `Rest,Vox,Pigment,Relief` in the R gather wrapper. No extra runtime lights or storage required. The predicted patch contribution vanishes if the solar path or the donor-to-wall line is blocked. A global ambient offset would fail this control.


## 4. Backlighting and shafts share the live sun

R uses the present 1664² depth, 30 m width, 36 m depth. N uses 1536², 24 m width, 52 m depth. Keep each site's depth mapping and receiver bias, evaluated with the **geometric normal oriented toward S** even on the back of a leaf. R has a .01803 m texel, N .015625 m. T0/T1 perform the existing 3×3 quadratic PCF on depth comparisons. The 1D weights at `f=fract(q)` are `(.5(1-f)²,.5+f(1-f),.5f²)`. A leaf receiving backlight still tests the light on its illuminated side. A first opaque layer shadows everything beneath in these tiers.

T2 follows Fern `first_surface/after_first/leaf_flux`. Replay the *same* rest-to-wind transforms and alpha-cut geometry for both solar passes. First writes depth Z₁ and linear straight transmission `LeafTint=(t,1)` for leaves, zero for stone/wood. Second clears Z₂ to 1, discards `z≤Z₁+ε`, `ε=max(2⁻²⁰,.002/depthSpan)`, and writes the next nearest surface. Each receiver tap after bias gives `1` before Z₁, `LeafTint.rgb` between Z₁ and Z₂, zero behind Z₂. Compare then interpolate RGB. For a finite sun half angle .00465 rad use tap stride `max(1,.00465 max(0,z-Z₁) depthSpan/texel_m)`, rounding individual offsets to texel centers. No second transmitted layer in this budget. Test a hard branch behind a translucent leaf. The common visibility function feeds the air, pool, leaf, rocks and mirror. For R’s scalar `GfLight.vis` pass `sun_rgb=E☉ V_live.rgb` and `vis=1` to the diffuse/specular evaluation. Keep a separate `dot(V_live,(.2126,.7152,.0722))` for visibility diagnostics and signed tags. Otherwise a scalar PCF would discard the transmitted hue.

### Thin green tissue

Use `gf_leaf_light`'s existing species, age, rib, vein, sori and anisotropic cuticle parameters. Map N broadleaf species' current transmittance into the same coefficient t₀, keep wood opaque, use smaller t₀ on cedar needles. Make that classification at growth, distinct from the geometry class for AA. These are art-directed RGB pigment approximations. A measured chlorophyll spectrum would require separate calibration. Initial defaults, with the current sword tuple `(.39,.83,.56)`, are

```text
n = face geometric/shading normal toward v
τ = optical.x + .18 stem + .19 rib + .09 vein + .29 sori
ρ = sat(base * (.83+.28h+.15s) * (1+.12 vein-.18 rib-.24 sori))
t_raw = t₀ (1-.5 stem) max(.061,.86-.36τ) 2^(-τ (1.43,.787,1.52))
t = min(t_raw, max(0,.92−ρ))             ρ limited to .92 for this tissue
μ = n·S                  b = max(0,-v·S)          β = .35
F = E☉ V_live
Ldiff = ρ [J1(n)+F max(0,μ)/π] +
        t [J1(-n) + F max(0,-μ) ((1-β)+3β b⁵)/π]
```

Apply the stem factor once. A plain sword blade transmits about **(.406,.483,.396)** at τ=.39, before limits. Absorption along ribs and thicker tissue reduces it. This deliberately decouples transmission from the low diffuse reflectance. Restrict art variation `params.y` to the pigment term before enforcing the bound. Remove R's late `(.52,.79,1.39)` broadleaf cast and N's multiplication of backlight by dark albedo. Keep age-dependent pigment shifts before the split. At grazing emergence the directional factor remains bounded. Since `∫hemisphere max(0,-v·S)⁵ dω=π/3` and `n·v≤1`, the forward lobe cannot spend more than its share of hemispherical transmission. No direct response for a tangent sun, no solar glow under a blocker. For the cuticle retain the tangent frame, 4.46/1.734 slope scales and cap its reflected energy allocation at .08. Use `min(.08, optical.z*(.042+.48*(1-v·h)⁵))` times opening, sky radiance and the existing exponential glint. For an invisible opening set the glint to zero before normalizing its half vector.

### Air and the visible gap

Replace the two fixed R shaft lobes. Sample the same shadow projection at **world positions**. Keep the present extinction and drifting cloud around `plunge()`, including `HAZE_SCALE`. For a segment with normalized ray D, end distance L, Nₛ uniform midpoint samples from a to b, and scattering albedo `ω₀=(.88,.94,.90)` use

```text
a = min(L,4.5) for R primary, min(L,3.5) for N primary, 0 for reflection
b = max(a,min(L,28))             Δ = (b-a)/Nₛ
g = .55                          μ = clamp(D·S,-1,1)
P = (1-g²)/(4π (1+g²-2gμ)^(3/2))
p_i = start + D (a+(i+.5)Δ)
q = 1-exp(-max(0,σ_t(p_i)) Δ)
source = ω₀ [Lsky M + B.mean + E☉ V_live(p_i) P]
A ← A + T q source               T ← T (1-q)        initially A=0,T=1
observed = A + T Lsurface
```

The first two terms approximate isotropic scattering by mean incident radiance. Use plane 0 only. Limit arithmetic by interpolating that ambient at every fourth step and the last, one shadow comparison per midpoint at T0/T1, four comparisons at T2. Start with 24 primary steps for R and 12 for N at 640×360 for all tiers. Fixed centers, no frame noise. Stop at the frontmost valid surface, including the falling sheet. A dark occluder must cut a corresponding hole in a shaft. No separately painted bright beam.

Store `Air=(A.rgb,T)`. Reconstruct the guide range of each half-res texel by the exact full-res center chosen when generating it, `floor((ij+.5)*view/airSize)`, clamped to bounds. Use the full-res center ray of **that** pixel, including jitter, to decode its own depth. Retain the separable quadratic 3×3 guide and `1-s(.022,.11,|end_i-end|/max(end,.01))`. Normalize accepted weights. If their sum is below .001 integrate six steps on the current ray. For analytic stems integrate the short foreground segment separately. Mirror buffers contain pre-air radiance. Integrate **only** the water-to-hit leg before Fresnel with 4/8 samples at T1/T2, and the eye-to-interface leg once in the main mist pass. Never fog the virtual eye-to-plane leg. The integration start a preserves the scenes’ existing near-camera clear regions.

## 5. Planar mirror ABI and pass graph

### Binding-free math in the proposed `stdlib/render/planar_mirror.wgsl`

Share `SrCam` and the projection convention with `shore_resolve`. Import its definition once per root. The following WGSL contracts require only authored helpers. Function signatures below omit bodies. Keep scene data, binding declarations and material dispatch in the scene roots.

```wgsl
struct PmView { cam: SrCam, plane: vec4f, guard: vec2f }
struct PmHit { rgb: vec3f, confidence: f32, path: f32, error: f32, uv: vec2f }
fn pm_view(c: SrCam, plane: vec4f, guard: vec2f) -> PmView
fn pm_clip(m: PmView, p: vec3f) -> vec4f
fn pm_ray(m: PmView, uv: vec2f) -> vec3f
fn pm_trace(m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
            p: vec3f, r: vec3f, dr: mat2x3f, dp: mat2x3f, iterations: u32) -> PmHit
```

`SrCam` fields in order are `eye,fwd,right,up:vec3f`, `tan_half_fov,aspect,near_z,far_z:f32`. Their storage offsets would be 0,16,32,48,60,64,68,72, stride 80. These structs are function-local, no new uniform upload. Plane `(n,h)` specifies `n·X=h` with unit n pointing to air. Normalize both n and h together. R uses `(0,1,0,0)`. N uses `(0,1,.022,.08)/sqrt(1+.022²)`. N's actual mean is

```text
m(z)=.08−.022z+.20s(4.8,7.2,−z)+.22s(9.6,12,−z)
m′(z)=−.022−.50a(1−a)−.55b(1−b)
a=sat((-z−4.8)/2.4)       b=sat((-z−9.6)/2.4)
```

The lower reach has an exact plane in still water. The upstream height residual reaches **.42 m**, peak second grade **−.1595**. Use the true water point, true slope and iterated depth correction there. A single camera cannot recover all disocclusions of a warped interface. Record confidence in both riffles.

For `H(x)=x−2n(n·x)` set `O=H(eye)+2hn`, `F=H(fwd), Rm=H(right), U=H(up)`. Keep all three axes. Rebuilding the third by cross product would flip parity. `det H=−1`, use `cull:none` and world normals faced to O. With `g=(1.16,1.22)`, aspect A, `t=tan_half_fov`, near l=.08 and far f=64 R /55 N, use

```text
d=X-O       x=d·Rm       y=d·U       z=d·F
clip=(x/(A t gx), y/(t gy), f(z-l)/(f-l), z)
uv=.5+(.5,-.5) clip.xy/clip.w
u=(2uv-1)t
ray=normalize(F+Rm u.x A gx-U u.y gy)
z_view=l f / (f−depth (f−l))                 depth in [0,1)
X=O+ray z_view/dot(ray,F)
```

No second Y flip, no oblique near-plane hack, no Fern-specific .006 near constant. Color is linear HDR rgba16f. Depth is depth32f, clear 1, forward Less. Sky is a full-screen color draw with no depth, `depth=1` marks it. A valid black rock is opaque. Test the identity for x on the plane and D=normalize(x−eye). `x-O=H(x-eye)`, so for all s>0, `uv_m(x+s H(D))=.5+(uv_eye(x)−.5)/g`. At an eye pixel (320,540) on a 1280×720 image the expected **continuous** mirror coordinate is (182.07,253.77) in 640×360. This isolates a flipped axis, offset and parity errors before introducing waves.

### Replaying the real scene

Run `waves → shadow_terrain → shadow_botany → [second shadow] → mirror_sky → mirror_terrain → mirror_botany → mirror_sheet → mirror_stems → main sky/opaque → water → fall → mist → resolve`. N omits mirror_sheet. The two camera views must use identical physical positions, light, time, material scales and wind. Compute mirror texture footprints from its own height, depth and guard. Use the mirror eye in all view-dependent lobes and leaf front/back selection. Avoid camera-facing flame or spray cards using the primary basis. Reuse illumination functions with explicit eye/direction arguments.

| Draw, cull none | R vertices | N vertices | Writes and tests |
|---|---:|---:|---|
| sky | 3 | 3 | Mirror only, opaque overwrite, exact reflected sky ray |
| dry solids | 509,952 | 314,256 | Mirror + MirrorZ, physical, unlifted geometry |
| botany T1 / T2 | 1,278,168 / 2,301,144 | 1,943,868 / 2,432,796 | same wind and cutouts as main, defer classified stems |
| sheet | 12,288 | 0 | straight alpha over color, nearest contributing depth |
| stem overlay | 6 per authored segment | 6 per authored segment | alpha onto Mirror only, test sampled MirrorZ |
| excluded | 194,310 water | 110,160 water and 12,768 contact foam | no recursive interface or main-eye texture test |

T1 has **1,800,411 R / 2,258,127 N** submitted vertices before extra stem support, T2 **2,823,387 / 2,747,055**. Fewer target pixels do not lower these counts. N's 312,816 shadow prefix stops before the flame. Replay the 314,256 full terrain bank including `key.x=10u`, flicker, sway, lantern posts and housing. Only R has the aerial waterfall in these sources. T1's botany prefix deliberately loses the last layer of ground detail.

For points in the actual river footprint clip submerged fragments in world space using R `ri_level(Wave,p.xz,ORIGIN,.05,0)` or N `waterline(p.xz)`. Use the corresponding dry half-space away from waves, retaining above-water banks. Do not send lifted bed vertices through the reflected VS. Avoid clipping by whole triangle centroid. For R share `fall_vs`'s 32×64 tessellation, `SPRAY_WIDTH=1.52*.95`, y=brink(x), launch `z=min(rim−.039,LIP.z−.032)`, birth `t−τ` and lateral fold noise. With g₀=9.81, `τ(d)=2d/(sqrt(.21²+2g₀d)+.21)`, `p=lip+v₀τ−(0,g₀τ²/2,0)`, `v₀=(0,−.21,1.25/τ(3.14)+.17fold)`. Share discharge, `veil` and foam state. Fade alpha by `s(−.004,.067,p.y-level)`, discard below .02. Occlude by MirrorZ. A single blended depth approximates a partially transparent sheet with background behind it. Do not fetch Opaque for this draw. Retire `sr_fall_reflect_hit`, `wick_hit` and the N canopy floor from the new paths.


### Depth correction, acceptance and SSR

Project the **reflected ray into the mirror** at the depth it actually reaches. P is a rasterized wet point, `r=reflect(D,N)`. Seed `s=clamp(.92+.718|P-eye|,.08,24)`, near bias `b=max(.025,2 pixel_m)`. Let `z₀=(P−O)·F` and `k=r·F`. For each of 3/5 trials project `P+s r`, reject invalid clip w, z outside (l,f), UV outside [0,1) or `k≤.015` before dividing or loading. On a failed step halve s toward b. At a valid texel center reconstruct its physical point X from MirrorZ. Use

```text
s′=(z_view−z₀)/k
e=|X−(P+s r)|
tol=.025+2.25 z_view t gy / mirrorHeight
s_next = clamp(mix(s,s′,.86),b,24)
```

Keep the smallest residual with positive `s′` and a dry X. Require at least two consistent geometry samples or a flat-plane exact projection with matching depth at the refined location. For acceptance recompute error at `P+s′r` against the fetched X and require the corrected projection to be within 1.5 pixels of the same support. Check clear-depth sky separately using the direction projected at infinity, with `r·n_plane>0` and the last two depth tests clear. Sky radiance comes from `sky(r)`. An opaque miss never becomes a fabricated black color. Set `PmHit.path=0` for invalid, 28 for sky, otherwise `s′`. Set `confidence=0` for invalid.

Use a 2×2 bilinear neighborhood around projected UV and weight only support within `max(.04,.02 z_view)` of the accepted forward depth and the same sky flag. Use surviving bilinear mass u and minimum pixel edge distance d. With `e` the final residual set `m=s(1,8,d) s(.20,.72,u) [1−s(.65,2.5,e/tol)]`. At a reflected disocclusion the residual and support reduce m. If no support survives return invalid. Preserve HDR including small lantern highlights.

Keep the public `sr_ssr_hit`. Factor its crossing into a shared private helper that also exposes hit position/path and UV to these scenes. Use the existing 12-step clipped perspective interval, reciprocal z interpolation and four binary refinements, max 18 m N and 24 m R. Reconstruct from the fetched pixel's **own jittered ray** and radial alpha. In N replace the constant `water_y` test with the real triangle waterline at the candidate XZ. Require positive travel, positive-to-back crossing from a front sample, valid ray distance, dry geometry and at least two supported taps among 2×2. Drop unsupported silhouettes. Let `q` be that support times the original SSR confidence, attenuated over 1–8 pixels from the border. Use `q=0` when skipped. Run SSR on T0, when `m<.85`, or for contact within 1.5 m in T1. Always validate T2. With both paths in metres

```text
agree = 1−s(.04,.20,abs(s_ssr−s_m)/max(.5,s_m))
contact = [s_ssr+.04<s_m] (1−s(.35,1.5,s_ssr))
a = q max(1−m,contact,.20 agree)
w_ssr=a             w_m=(1−a)m             w_env=(1−a)(1−m)
Lr=w_ssr Lssr + w_m Lmirror + w_env Lenv
```

If mirror invalid take `m=0`. Each source includes its own far-leg scatter. Strong SSR cannot overwrite a well-supported nearer falling sheet with the far wall. Probe fallback uses `Lenv=sky(r) I(r)+glossy_radiance(B,r,max(.48,rough))`, a broad approximation with coefficients `mean+1.5k linear+4k³ quadratic`, `k=exp(-3.8 rough⁴)`. It supplies unresolved light only. The flame and waterfall must survive the test with SSR explicitly disabled.

## 6. One interface and one footprint

The shared `Wave` is 256×512 rgba16f at .05 m, `(height residual,cover,young,air)`, origin `(-6.4,-19)` R or `(-6.4,-18.5)` N. Compare crossings against `ri_level`'s actual two triangles on the .10 m raster mesh. Interpolate the N datum on those same edges. Evaluate `ri_eval_field`'s 4×4 cubic for shading height, slope and Hessian only. `G=(0,m′)+Gwave+Gmeniscus`, `N=normalize((-Gx,1,-Gz))`. For N add `m″` to Hzz on the smooth pieces, zero outside. The two nonzero pieces are `.50(1-2a)/2.4` and `.55(1-2b)/2.4`. Keep the existing metric bank distance in `ri_meniscus_slope`. Test the field's domain before sampling. Retain grade and meniscus even when waves become subpixel.

### Filter before tracing

Use analytic ray differentials. For ray numerator u, `D=u/|u|`, the two axes have `du=(2tA right/W, −2t up/H)`. Let `P=eye+λD`. Evaluate with the unperturbed mean surface normal N₀ on the first footprint. Use the same per-pixel world spans throughout.

```text
dD = (du−D(D·du))/|u|
dP = λ [dD−D(N₀·dD)/(N₀·D)]
J = [dP_x.xz, dP_y.xz]              Σxz=J Jᵀ/12
H = [[hxx,hxz],[hxz,hzz]]          Σs=H Σxz Hᵀ
dG = H dP.xz
duN = (−dG.x,0,−dG.y)              dN=(duN−N(N·duN))/sqrt(1+G·G)
dr=dD−2[(dD·N+D·dN)N+(D·N)dN]
dX=dP+s′ dr
duv_px=.5 mirrorSize/(z t) * ((dX·Rm−x dX·F/z)/(A gx),−(dX·U−y dX·F/z)/gy)
```

Clamp `|N₀·D|` to .04 preserving sign for the differential only. At grazing fade trust to the broad environment over `|N₀·D|=.015..06`. T1 uses the cubic center gradient with a deterministic low pass on the wave **residual**. For a grid approximation use `r=|J|_F/.10` and mix toward the average of the four gradients at `P.xz±J₀/√12±J₁/√12` by `s(.5,1.5,r)`. Skip extra taps when that weight is zero. For authored Fourier waves use Fern's `ripple_footprint` rule per mode instead, `amplitude *= 1−s(1.27,3.86,k |dᵀ Jflow J|)`. Do not sum a second arbitrary wave spectrum. `ripple_crossing`'s ±5.12 mm bracket belongs to its specific nine modes and cannot bound flood, wakes or impact rings.

Use `C=(duv_x duv_xᵀ+duv_y duv_yᵀ)/12`. With ordered eigenpairs `λᵢ,eᵢ` take `vᵢ=eᵢ min(3,sqrt(max(0,λᵢ−1/6)))` in mirror pixels. The subtraction accounts for the variance of the tent reconstruction. Use the identity axes for coincident eigenvalues. T1 filter at `±v₁±v₂` with weights ¼, T2 use tensor offsets `(-√3,0,√3)` along each v with weights `(1/6,2/3,1/6)`. Each point uses the positive depth-aware bilinear reconstruction above. Collapse coincident taps. Confidence incorporates accepted weight. Fade toward the broad return as the unbounded major radius rises from 3 to 7 texels. This handles stretched reflection footprints without a lane of randomly selected pixels. Four taps cost up to 16 color/depth pairs, nine up to 36. There is no implicit LOD.

For the solar highlight use the same slope covariance in the GGX width `α²_eff=clamp(α²_base+tr(Σs)+.00465²/4,.0004,.25)`. Take `α²_base=.0016+.01 air` R or `(.16+.13 air)⁴` N. Evaluate `Dggx=α²_eff/[π(1+(α²_eff−1)(N·h)²)²]`, `G1(c)=2c/(c+sqrt(α²_eff+(1−α²_eff)c²))` for positive c. Multiply `E☉ V_live F(v·h) Dggx G1(N·v)G1(N·S)/(4 max(.001,N·v))` only when both cosines are positive. The reflected environment excludes the solar disk. Avoid applying the slope variance a second time to a lookup already spread by dr.

### Transmission, caustics and film

For η=.75019 outside and 1.333 inside, `c=abs(v·N)`, `k=1−η²(1−c²)`, `ct=sqrt(k)` for k>0. Use `cw_fresnel` with signed cosine. For `k≤0` return F=1 and skip transmission. Otherwise

```text
F=.5 [((ηc−ct)/(ηc+ct))² + ((c−ηct)/(c+ηct))²]
Tdir=ηD+(ηc−ct)Nincident
```

Normal incidence gives **.020373**, inside critical angle ≈48.61°. Use a normal toward the incident medium. Do not feed an exactly zero vector to normalize or refract through total internal reflection.

* **R** already lifts the flat-interface bed in the primary VS and retains physical radial range. Use `flat=refract(D,UP,η)`, `R₀=max(|P-eye|,raw.a)`, `a=min(R₀,eye.y/max(.0001,v.y))`, `b=−a v·flat`, `s₀=sqrt(max(0,b²+R₀²−a²))−b`. Convert physical immersion `s₀(−flat.y)` or the geometric bed depth on a miss to `l=immersion/max(.15,−Tdir.y)`. Project the bent candidate via `sr_apparent_lift_y` once. Only the difference from flat changes the lookup. Require a submerged tap beyond P with `|tap.a−R₀|<.05+.3l`. A flat-water test must return the original pixel.
* **N** preserves the five-trial bracketing search over [0,1.8] m, starting at `.88 depth/max(.1,−Tdir.y)` clamped inside. Use `bed(q.xz)`, the actual immersion and the distance check in `transmit`. Weight `(tap.rgb,|X−P|)` together with the same trust, normalize with center weight `Π(1−trust_i)`. No dry shoreline sample is allowed. Keep the explicit deep-water color when no submerged endpoint exists.
* Use `water_column` for spectral loss. R σ from `cw_absorption(mix(.14,.90,s(.08,.93,depth)))`, N from `.83 creek_extinction(depth,tint)`. Start `K=σ/max(.25,-refract(-S,N,η).y)` for downwelling. For a submerged interval `[a,b]` from the interface, `Δ=b−a`, `h(s)=h₀−d_y s`, use `d_y=Tdir.y−m′ Tdir.z` locally. Split intervals at grade or medium boundaries and carry existing transmission into the next local segment.

```text
Tr(l)=exp(−σ l)
x=(σ−K d_y)Δ
W(a,b)=σ Δ exp(−σa−K h(a)) (1−exp(−x))/x
Lw=Tr(l) Lbed + Σ W(a,b) Source_i
```

Use the existing brighter-end evaluation with `abs(x)` and series below .25, limiting ratio 1 at zero. If using one origin the helper already weights the prefix. Set `Source_i=albedo_s [Lsky M+B.mean+V_live E☉/(4π)]` at interval midpoints, starting `albedo_s=(.055,.16,.105)` R and `(.042,.15,.118)` N. Endpoint radiances here are air-equivalent as in the existing scenes. Physical in-medium radiance would need a single exit factor `1/1.333²`. Do not dim the existing endpoints twice.
* Keep the existing two-evaluation `ri_caustic` inverse map on the actual grid. For bed X and entry offset δ define `t=refract(−S,N,η)`, `d=t.xz/(−t.y)`, `h=surface(X.xz+δ)−X.y`, `f=δ+h d` and `J=I+d∇hᵀ+h∂d/∂δ`. Use the damped normal equation for `|det J|<.08`, cap the correction at .12 m. Use `s²=.013+.0096h²`, `gain=min(4,sqrt((1+s²)/(det²+s²)))`, blend toward 1 by the helper's residual, determinant and .015–.05 m footprint trust. Apply only to directly illuminated bed light after entry Fresnel and path loss. `ripple_focus` is the alternative analytic-mode solution of the same map. Running both would square the gain.

Final clear surface is `(1−F)mix(Lw,Lbubble,air)+F Lr+Lglint`. Mix surface foam, advancing lace and boil last by their coverage. Compute `WaterLayer` with opaque water and straight-alpha sheet/foam draws. The loaded result is premultiplied by attachment compositing. Resolve with `wet.rgb+(1−wet.a)*abs(raw.rgb)` as in R. N `wet_tap` currently interpolates an already weighted color, squaring partial alpha over bare opaque background. Decode any signed live-leaf flags before filtering. Preserve physical range separately.


## 7. Deterministic coverage, stills and TAA

### A continuous silhouette on the very first frame

Classify at the growth address, once. Keep the rest tubes for occupancy and solar shadows. Use the existing contiguous ranges to map `segment_id → (first_draw_quad,faces,shape)` without a per-segment buffer. The three variants are triangular tube (three quads per span), four-sided limb (four), and true ribbon (one). The bulk leaves stay as normal triangles. Preserve the batch's transform, instance wind and material. The original eye and mirror triangles for a span handled analytically must be suppressed in those views, including both triangles of every side. Draw its six support vertices once. A stable address, never a nearest pixel or frame seed, chooses the geometry.

* N `planting` addresses 3936..13343 contain 56 near sword fronds of 168 quads, the first 24 per frond form 8 spans. `SWORD.x=213242` to `SALAL.x=268538` has 1,536 mid fronds of 36, first 12 form 4 spans. These two groups alone give **6,592 spans, 39,552 support vertices**. Preserve spent tips (16), vine ropes (19), petioles (18), salal canes (15), alder arms, bloom stalks and sapling axes. For vines at 20928..21719 the first 24 of 66 give eight spans, then the first three of each seven form one petiole. Cedar and redwood first nine cells give three tube spans. Cedar `k≥9 && (k−9)%7==0` is a one-quad lateral axis. Species tags alone drop these.
* R classify `limb` and `bamboo` by four-face stations, `fern/taro/palm/vine/bloom` by the actual tube calls in `understory` and include thin one-quad crown branches. Generate fixed prefix counts from those growth ranges. Use the same enum and endpoint reconstruction in both scenes. Reserve the thick, non-stem trunk meshes for ordinary depth rasterization. Do not switch a moving span between paths on a per-pixel threshold.

For a tube station compute `C=Σ rim_i/faces` and `r=Σ|rim_i−C|/faces` from the unique seam vertices **before bending** in world scale. Use shared station IDs for consecutive spans. For a ribbon use its two actual edges. At time t the current `rs_bent` position is

```text
C(t)=C+.041 amplitude (.9,.12,.4) sin((.73,.21,.43)·C−2.2t)
```

Clip the axis and radii to the forward near/far planes before projection, then project without jitter into the target's actual pixel units. With endpoint a, incident viewing direction d and center tangent h, the silhouette points approximate a circular tube by projecting `C±r normalize(d×h)`. At interior stations use the shared incoming/outgoing projected normal bisector, miter length `min(2r_px,r_px/max(.5,m·n_out))`. A reversal or an end-on segment uses the convex projected end ring. A true ribbon retains its actual projected polygon. Preserve nonzero end caps. These define the chosen polygon model. Pixel coverage is exact for the resulting polygon. The polygon approximates the curved tube.

Draw an oriented bounding rectangle around the polygon expanded by `.5(|axis.x|+|axis.y|)+1/256` on each projected local axis. This covers every pixel center whose square could overlap it. Carry flat polygon endpoints, depth and material data. Use the same clockwise order for both triangles. For pixel center c work in **pixel-local** coordinates `p_i−c` to avoid cancellation at 1920. Clip successively to x≥−.5, x≤.5, y≥−.5, y≤.5. On a crossing of signed distances `d₀,d₁` output `mix(p₀,p₁,d₀/(d₀−d₁))`. Use bounded private arrays of 12 vec2f, large enough for a convex eight-point ring plus four planes. Then

```text
coverage = sat(.5 abs(Σ (x_i y_{i+1}−y_i x_{i+1})))
u = sat(dot(c−a,b−a)/max(1e−8,|b−a|²))
z = 1 / ((1−u)/z_a + u/z_b)
```

At joints use shared cross sections with one owner of the outer bevel. Clip a nonconvex or twisted quad as its two non-overlapping triangles and sum area before alpha. Keep f32 until the blend. No minimum visible radius or brightness. Compare forward z with the front surface at this pixel, allow `max(.001,.0002z)` for equality. Fully occluded coverage is zero. For partial occlusion at a depth edge use the actual per-sample background visibility on still repeats. Evaluate light at the interpolated segment point, include the correct foreground air, and blend `(straight L,coverage)` in deterministic ascending instance/span order into the resolved HDR target. This preserves a .048 px line across pixel boundaries even under wind. The guarantee is positive pre-quantization area on every intersected, unoccluded pixel of a nondegenerate silhouette. It cannot guarantee a distinct 8-bit color for vanishing contrast. Multiple transparent overlaps approximate sorted visibility, and analytic mirror stems inherit the background depth for parallax. Test knots and waterline occlusion explicitly.

### Three resolve schedules with a common endpoint

1. **Spatial live, cold or moving.** Center jitter zero. Use `sr_aa` only on like-depth opaque or water interiors where useful. Suppress its old extra R sharpening on silhouettes. Apply guided air and write the base to the already allocated `Vis64`. Full-screen overwrite the now-dead `WaterLayer` with unpacked base. Draw straight-alpha analytic stems there, testing `Vis64.y`. Finish once. This costs no new view-size allocation.
2. **Still.** Follow [Fern's eye repeat](../../../scenes/fern_bank/main.loft) through the existing CLI `--repeat open_sample..remember=5` or `=17`. Prefix runs once at the requested time, including a *dedicated* mirror. Reset the counter in the prefix on each output. Re-run sky, opaque and depth, interface and FlowZ, fall, Air and spatial composition with fresh attachment clears. Composite continuous unjittered stem coverage in each repetition. `remember` writes the running HDR mean to persistent ping-pong History. On i=0 use current only. Thereafter `Hᵢ=Hᵢ₋₁+(Cᵢ−Hᵢ₋₁)/(i+1)`. Film is the suffix. CLI repeat executes separately submitted frame slices with prefix and suffix omitted on intermediate samples. An in-frame repeat would retain first-write depth state. Verify the actual pass-wave boundaries. Reusing Air as mirror color would let the second eye sample read fog as its mirror.
3. **Motion TAA.** Opaque produces motion alongside color. Resolve the unfogged eye base into persistent History before current primary air. Composite current air using current front depths, pack to `Vis64` **after** the last motion reader, overwrite `WaterLayer`, then draw the current analytic stems. Air, visible stems and the lamp aura never accumulate stale history. Mirror is deterministic and unjittered per output. Use current reflected radiance for fast water changes.

`Vis64`'s second use is `vec2u(pack_radiance(max(0,L_fogged)),bitcast<u32>(z_front))`. Existing RGB9E5 pack rounds the shared exponent after the largest mantissa. Assign far z for sky. Compare the packed version to a linear full-float reference in the dark recess. A mirror overlay reads MirrorZ directly and never binds it for writing in that draw.

**Sample coordinates.** For still index 0 use (0,0). For i>0 let `g=(i−1)/4` integer, `k=(i−1)%4`, `a=fract((.375,.125)+g(.754877666,.569840296))−.5`. Rotate a counterclockwise k quarter turns. The first quartet is `(−.125,−.375),(.375,−.125),(.125,.375),(−.375,.125)`. Every complete quartet sums to zero. For temporal motion use i=1+(tick mod 8) on valid history, zero on reset. Freeze scene seconds across a still. Only if intentionally sampling spray shutter, use Fern's `u=fract(.224+.381966011g)` and time offsets `.0025 (u,2−u,−u,u−2)` seconds for the four members. Redraw any time-dependent reflected spray inside that repeat. The budget tables assume frozen scene time.

For jitter j in pixels and size W,H, modify *all* primary clip xy by `clip.w*(-2,+2)*j/(W,H)`. Ray centers are `(px+.5+j)/(W,H)`. Subtract `j/(W,H)` from projected texture lookups, including SSR, refraction and silhouette checks. Sun, mirror and the analytic stem polygon use zero. For every neighborhood tap convert its own `Opaque.a` from radial range to forward z by multiplying by `dot(ray,fwd)`. Decode FlowZ directly to forward z. Convert back to radial only when integrating air. Stock PBR jitter flags describe another camera and must not be added here.

### Motion contract and history test

Append `tick,epoch` after existing parameters. R slots 6,7 and N 5,6 in `loft_params[].x`, exact integers in [0,16777215], increment epoch on cut, wrap, lighting rebake, or optics/AA change. `anim` remains slot 3, `seconds=6 anim`. `cam` is slot 4, `dolly` R slot 5, N zero. The 64-byte state table below saves the **actual** prior pose. Each frame starts with validation against that saved row and ends with one invocation committing the new row. Keep current state readable throughout. A missing tick progression selects the cold frame path. Never source the sequence from a GPU clock, dispatch order, time-of-day or `frame.eye.w`.

Reset on `frame.cold.x & (FIRST_FRAME | VIEWPORT_RESIZED | CAM_FLAG_CUT)` using the runner's actual flag constants, invalid state, size change, epoch mismatch, tick other than prev+1, `Δseconds<0` or `>1/15`, lens change above 2°, eye jump >.50 m or `dot(Fprev,F)<.98`. Parameter dirtiness alone would reset every animation frame. Projection outside and behind the near plane rejects the individual pixel even while stationary. Explicitly branch before reading old history on reset.

Use `Pnow,Pprev` from the same local point, same transform and the two explicit `rs_bent` evaluations for foliage. Interpolate the previous world point perspective-correctly with the current triangle. For rigid surfaces the positions agree. For R's lifted bed compute apparent projections separately from the two eyes and keep physical distance for transport. Reject lifted pixels for history where the water resolve supersedes them. For current unjittered pixel projection Π and previous Π′

```text
δpx=Π′(Pprev)−Π(Pnow)
history_uv=(px+.5+δpx)/(W,H)
motion.x=pack2x16snorm(δpx/512)
motion.y=bitcast<u32>(signed zprev)     positive rigid, negative foliage, 0 reactive
```

Reject if a component exceeds 512 px, mark it reactive. Maximum component quantization error is .00782 px. History lives on the unjittered output grid. No second jitter delta. For wet pixels reconstruct P from FlowZ and the jittered center ray, reproject P as a stationary interface anchor and cap history at .18. Reject a fall or foam edge by wet alpha below .999, R sheet height, high difference or mixed dry/wet neighborhood. Reject moving flame, sky and invalid motion. Store History.rgb in linear scene space, History.a = positive forward z for rigid, negative z for foliage, `z/1024` for water, 0 invalid. The largest wet code .0625 is below near=.08. The smallest .000078125 survives half storage. Decode by sign and split positive values at .07.

For previous color sample four **individual** bilinear taps. Require in-bounds UV, same class and `|z_old-z_expected|≤max(.012,.008 z_expected)`, including still wind and zero velocity. Renormalize accepted weights only when their mass `m≥.5`. For each current 3×3 neighbor load unexposed `wet.rgb+(1−wet.a)abs(opaque.rgb)`, reject class changes or `|Δz|>max(.02,.025z)`. Include center. With fewer than three valid colors reject history. Reuse the pure transforms and ray clipping of [pbr_taa_tonemap](../../../stdlib/render/pbr_taa_tonemap.wgsl). Extract only those pure functions into a common import. Its private camera, history table, tonemap and `save_history_cull` workgroup reduction do not belong in these schedules.

```text
Co=R−B    t=(R+B)/2    Cg=G−t    Y=t+Cg/2
μ=mean(Y,Co,Cg)               σ=sqrt(max(0,mean(X²)−μ²))
v=length(δpx)                 γ=mix(1.25,.75,s(.5,8,v))
e=max((.002,.003,.003),γσ)
h=old−μ                       clipped=μ+h/max(1,max_component(abs(h)/e))
l=abs(old.Y−current.Y)/(.02+max(old.Y,current.Y))
w=min(classCap,.92 exp(−.065v)) m (1−s(.18,.65,l))
out=mix(current, inverse_YCoCg(clipped),w)
```

Class caps .92 rigid, .78 leaves, .18 water, 0 reactive. Rejected history has w=0. Inverse `t=Y−Cg/2, G=t+Cg, B=t−Co/2, R=B+Co`. Clamp negative radiance after reconstruction. For stills use the running mean without clipping, temporal weights or motion. Keep display identical across controls. Once after all linear operations `x=max(0,exposure L)` at 1.08 R / 1.42 N, `mapped=sat(x(2.51x+.03)/(x(2.43x+.59)+.14))`. Output linear mapped color to the sRGB presentation path with one transfer only.


## 8. Exact resource handoff

Keep `stdlib/lighting/canopy_grid.wgsl` as the coordinate owner. Factor binding-free projection, return and DDA bodies out of `canopy_bake`, with legacy entry points in their original import for old schedules. Add probe unpacking alongside `directional_irradiance`. R and N site wrappers supply geometry, pigment, S and E☉. Do not paste the old `canopy_bake` globals into the scene root. Their group 3 slots 0–6 already conflict. The same restriction applies to Fern's root modules. `@group(0) @binding(0)` is the existing `Frame`, `@group(0) @binding(2)` the read-only `array<vec4f>` of parameters.

These declarations are the proposed **shared site-root** binding map, replacing current distinct R and N slot numbers in the selected new roots. Group 1 is read-only storage. Group 2 is read/write storage. Only the aliases reached by each entry point are bound. List all of those actual resources in that pass. No implicit buffer alias between differently named targets.

```wgsl
struct Area { mass: u32, rank: u32 }
struct AreaWrite { mass: atomic<u32>, rank: atomic<u32> }
struct EyeOut { @location(0) hdr: vec4f, @location(1) motion: vec2u }
struct Probe {
    bounce: DiffuseSH, mass: f32, first: vec3f,
    diag: vec3f, cross_xy_yz_zx: vec3f,
}
@group(1) @binding(2) var<storage,read> Occupied: array<Area>;
@group(2) @binding(2) var<storage,read_write> CoverWrite: array<AreaWrite>;
@group(1) @binding(3) var<storage,read> State: array<vec4f>;
@group(2) @binding(3) var<storage,read_write> StateOut: array<vec4f>;
@group(3) @binding(0)  var RestOut: texture_storage_2d<rgba32float,write>;
@group(3) @binding(1)  var Rest: texture_2d<f32>;
@group(3) @binding(2)  var VoxOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(3)  var WaveOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(4)  var Wave: texture_2d<f32>;
@group(3) @binding(5)  var SunShadow: texture_depth_2d;
@group(3) @binding(6)  var Pigment: texture_2d<f32>;
@group(3) @binding(7)  var Relief: texture_2d<f32>;
@group(3) @binding(8)  var Probes: texture_2d<f32>;
@group(3) @binding(9)  var ProbesOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(10) var Linear: sampler;
@group(3) @binding(11) var Opaque: texture_2d<f32>;
@group(3) @binding(12) var WaterLayer: texture_2d<f32>;
@group(3) @binding(13) var FlowZ: texture_depth_2d;
@group(3) @binding(14) var AirOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(15) var Air: texture_2d<f32>;
@group(3) @binding(16) var Vox: texture_2d<f32>;
@group(3) @binding(17) var ExitantOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(18) var Exitant: texture_2d<f32>;
@group(3) @binding(19) var Mirror: texture_2d<f32>;
@group(3) @binding(20) var MirrorZ: texture_depth_2d;
@group(3) @binding(21) var LeafTint: texture_2d<f32>;
@group(3) @binding(22) var SecondZ: texture_depth_2d;
@group(3) @binding(23) var Visibility: texture_2d<u32>;
@group(3) @binding(24) var HistoryIn: texture_2d<f32>;
```

Groups 1 and 2 slots 0 and 1 retain `FloraRead/FloraWrite` (32 B) and `InstRead/InstWrite` (48 B) for the two scene-specific existing row layouts. `Area` stride 8. `DiffuseSH` stride 144 as a storage struct with nine vec3f at 16-byte spacing. `Probe` is local only, cross vector order xy,yz,zx. Fragment color outputs `@location(0) vec4f` except the motion MRT `EyeOut` and packed base `@location(0) vec2u`. Depth-only passes return void. Mirror draws use fragment location zero regardless of whether the target is named Air. Keep `rgba16f` storage formats, shader arithmetic f32 and color reads via `textureLoad` or explicit `textureSampleLevel`. Never filter integer textures or raw forward depths.

```loft
struct AreaRow { mass: u, rank: u }
struct StateRow { data: v4 }
target MirrorZ: depth32f 640x360
target History: rgba16f view persistent ping_pong
```

Within Main use `table(Cover,row: AreaRow,capacity: 184320)` and `table(State,row: StateRow,capacity: 4)`. Keep State as a cross-frame table, no per-frame reset on the prior pose. Initialize once on load. Slot 0 `(cam,dolly,seconds,epoch)`, slot 1 `(width,height,tick,valid)`, slot 2 `(jx,jy,sampleCount,shutterSeconds)`, slot 3 `(priorTanHalfFov,reset,OPTICS_TIER,aaMode)`. Only the single-lane prepare/open_sample and commit passes write State via `StateOut`. Read old values through that same read_write binding in prepare. Preserve slots 0–1 until commit. Slot 3 resets use the runner mask `(frame.cold.x & 11u)!=0u`, bits 0,1,3. Validate the explicit epoch even when no native cut arrives. In still mode reset slot 2 once before the repeated range. Commit stores the actual pose only after all readers.

**Attachment lifetimes.** Omit History in spatial. Omit both mirror targets and sampled mirror entry points in T0. In T1 live use **the existing Air target** as the actual mirror color, `reads [Air as Mirror, MirrorZ]` on water, then fully overwrite Air in mist. The mirror sky and any later full-screen reuse must write every pixel. The runner clears nonpersistent attachments at their first write in a frame, and loads subsequent writes. Never assume a second clear. T1 still allocates separate `target Mirror: rgba16f 640x360`. T2 uses separate 960×540 Mirror and MirrorZ in all modes, LeafTint rgba16f and SecondZ depth32f matching the solar side. T1 live mirror color cannot also serve as an input Air during the water pass. Wet-layer clear is transparent black, both Forward Z clears 1. The base-copy draw overwrites all of WaterLayer after its final wet read.

| Pass | Declared input identities besides FrameUniform and site data | Output |
|---|---|---|
| clear, cover | none, then Flora and instances | Cover as CoverWrite |
| inject | Cover as Occupied, Rest and pigments | Vox as VoxOut |
| return0 / return1 | Vox, Occupied, flora and site inputs, only return1 adds Raw as Probes + Linear | Exitant as ExitantOut |
| gather0 / gather1 | Exitant, R also reads its sand support inputs and Vox | Raw as ProbesOut |
| mirror solid / botany | exact main draw lighting + Wave, no primary image | Air or Mirror, MirrorZ |
| mirror sheet / stems | sheet reads Rest, Wave and sun. Stems sample MirrorZ and light | sheet writes color and depth, stems color only |
| opaque temporal | current and previous camera inputs, live light | ColorHdr, Vis64, DepthBuf in this order |
| water | ColorHdr as Opaque, Wave, Raw as Probes, live sun, mirror pair in T1/2 | WaterLayer, FlowZ |
| mist | Opaque, WaterLayer, FlowZ, Raw as Probes, live sun | Air raster R or Air as AirOut compute N |
| temporal | State, Opaque, WaterLayer, FlowZ, Vis64 as Visibility, History as HistoryIn | History opposite slot |
| base | Opaque, WaterLayer, FlowZ, Air, temporal also current History as HistoryIn | Vis64 |
| unpack / stem | Vis64 as Visibility, stems also use current flora and lighting | WaterLayer opaque overwrite / alpha load |
| remember, still only | WaterLayer, State, History as HistoryIn | History opposite slot |
| film | WaterLayer live or current History as HistoryIn for still | Swapchain |

Use each target directly through Loft `reads [...] writes [...]` and resource aliases. Ping-pong is the only read-plus-write logical image in a pass. No attachment feedback even in the mirror or AA overlay. One concrete T1 R draw group after sky illustrates the legal split

```loft
pass mirror_terrain reads [FrameUniform, Rest, SunShadow, Pigment, Relief,
                           Raw as Probes, Wave, Linear] writes [Air, MirrorZ] {
  draw(s::mirror_solid_vs, s::mirror_solid_fs, vertices: 509952, cull: none, blend: opaque)
}
pass mirror_botany reads [FrameUniform, Flora as FloraRead, Instances as InstRead,
                          SunShadow, Raw as Probes, Wave, Linear] writes [Air, MirrorZ] {
  draw(s::mirror_leaf_vs, s::mirror_leaf_fs, vertices: 1278168, cull: none, blend: opaque)
}
pass mirror_sheet reads [FrameUniform, Rest, Wave, SunShadow] writes [Air, MirrorZ] {
  draw(s::mirror_fall_vs, s::mirror_fall_fs, vertices: 12288, cull: none, blend: alpha)
}
```

Keep `@workgroup_size(8,8,1)` for image kernels, `(64,1,1)` for scatter, `(1,1,1)` for state. Each filter owns one output. Use fixed iteration and summation order, zero `var<workgroup>`, barriers, subgroups, float atomics, implicit derivatives, random jitter, unresolved template holes or frame clocks. Cover alone uses **integer** add/max with no result-dependent branch. [Loft's determinism contract](../../../docs/spec/PATCH_V1_2.md) permits integer/fixed-point atomics. The separate hero-karst zero-atomics requirement is unchanged. If a combined study requires zero atomic instructions everywhere, replace scatter by cell-owned fixed-order reduction over the same binned triangles and account for its bins and bake time before accepting that variant. No output depends on the order of competing writes.


## 9. Bytes and milliseconds to reserve

### Allocation ledger

Count declared payload, including stock images and **all** load-time resources, as in the [prior scorecard](../../../out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md). MiB=2²⁰ bytes. Actual device residency may be higher. Driver alignment, caches, pipeline state, hidden copies, uniforms/parameters and capture staging are outside this comparable descriptor total. Recheck allocations after integration with the terrain team.

```text
B_old = 44 WH + 12 + 8(1280×256) + 16(2000×272) + 16(512×restRows)
      + 32(384×480) + 8(192×120) + 8(256×512) + 4 side² + 8(640×360)
      + 32 floraRows + 48 instanceRows
R = (restRows,side,floraRows,instanceRows) = (340,1664,73768,4912)
N = (232,1536,126792,10500)
B_new = B_old − 3,133,440 + 1,474,560 + 64
      + (4 + 8 dedicatedMirrorColor) mirrorWidth mirrorHeight
      + 12 dualShadow side² + 16 history WH
```

Here 44 B/pixel includes Vis64 8, f32 ColorHdr 16, DepthBuf 4, presentation 4, WaterLayer 8 and FlowZ 4. The fixed 12 bytes are the existing dispatch payload. Remove Coarse and both full-size GI outputs. Cover replaces them at 8 bytes per cell. Raw is already paid for. If another lane deletes `habitat_bake` or `Raw`, retain a 960×240 rgba16f atlas costing **1,843,200 B**, rebase the sheet and update all sample denominators. Do not credit two lanes for the same release. A self-contained T1 mirror pair costs 2,764,800 B. Reusing Air leaves 921,600 incremental B. A T2 pair costs 6,220,800 B. Extra T2 shadows are 33,226,752 R / 28,311,552 N bytes.

| Mode | R bytes | R MiB | N bytes | N MiB |
|---|---:|---:|---:|---:|
| prior 720p | 77,307,404 | 73.726 | 76,749,260 | 73.194 |
| T0 spatial 720p | 75,648,588 | 72.144 | 75,090,444 | 71.612 |
| T0 temporal or still 720p | 90,394,188 | 86.207 | 89,836,044 | 85.674 |
| **T1 spatial 720p, Air reuse** | **76,570,188** | **73.023** | **76,012,044** | **72.491** |
| T1 spatial 720p, dedicated mirror | 78,413,388 | 74.781 | 77,855,244 | 74.249 |
| T1 temporal 720p | 91,315,788 | 87.086 | 90,757,644 | 86.553 |
| T1 repeated still 720p | 93,158,988 | 88.843 | 92,600,844 | 88.311 |
| T2 spatial 1080p | 165,784,140 | 158.104 | 160,310,796 | 152.884 |
| T2 temporal or still 1080p | 198,961,740 | 189.745 | 193,488,396 | 184.525 |
| T2 temporal or still at 720p, same 960×540 mirror | 129,841,740 | 123.827 | 124,368,396 | 118.607 |

The T1 live spatial margin to 75 MiB is **2,073,012 B R / 2,631,156 B N**. History alone consumes 14.0625 MiB at 720p and 31.640625 MiB at 1080p. The two full buffers buy safe reprojection and repeat accumulation. A cheaper history needs a separate layout proof. These numbers exclude new Continuum or karst allocations. At `4,063 R / 3,939 N` unique nonblank transitive lines, the 4,065 cap leaves **2 / 126 lines**. This design cannot be added wholesale within that allowance. Split legacy endpoints from shared pure math, retire the selected schedules' old atlas/lighting glue, analytic reflections and redundant finish paths, and count the entire new closure including wrapper files. Do not claim the cap by hiding moved functions or counting scene files alone.

### Timing hypotheses and stop rules

Only the archived N profile is usable here as a clean anchor. Apple M4 Metal, 1280×720 f32, 60 frames, `contended=False`, p50 9.412 ms, p95 10.739 ms. Its pass medians include .43 ms shadow terrain, 1.02 shadow botany, .17 sky, 2.96 botany, 1.50 terrain, 1.29 water, .02 fall, .83 mist and .81 finish. Both archived R profiles have `contended=True`. They supply **no** timing baseline for these estimates. No matching RTX 4080 SUPER Vulkan measurement exists here.

The numbers below are **unmeasured engineering allocations** in ms. They set failsafe ceilings per component. Each row sums to the proposed steady output budget. Read R/N as separate R and N numbers. Inherited includes waves, primary geometry, old water and finish allowance, first shadow, submission and variance reserve. The other columns are incremental. Charge the second shadow to lighting. T2 includes full temporal resolve. The M4 15/12 gates apply at 720p. RTX and T2 are independent quality budgets after local certification.

| Device, mode | Inherited R/N | GI, shafts, extra shadow | Mirror draws | Interface delta | AA, copies, stems | Total R/N |
|---|---:|---:|---:|---:|---:|---:|
| M4 T0 spatial | 10.80 / 10.50 | .70 / .50 | 0 / 0 | .40 / .30 | .70 / .70 | 12.60 / 12.00 |
| M4 T1 spatial | 10.80 / 8.80 | .70 / .50 | 1.80 / 1.50 | .90 / .50 | .80 / .70 | **15.00 / 12.00** |
| M4 T2 temporal | 17.00 / 18.00 | 3.50 / 4.00 | 3.50 / 4.00 | 2.50 / 2.50 | 3.50 / 3.50 | 30.00 / 32.00 |
| 4080 SUPER T0 spatial | 4.20 / 4.30 | .35 / .25 | 0 / 0 | .20 / .20 | .25 / .25 | 5.00 / 5.00 |
| 4080 SUPER T1 spatial | 4.20 / 4.30 | .35 / .25 | .65 / .75 | .40 / .30 | .40 / .40 | 6.00 / 6.00 |
| 4080 SUPER T2 temporal | 6.50 / 6.50 | 1.30 / 1.40 | 1.50 / 1.60 | 1.10 / 1.00 | 1.60 / 1.50 | 12.00 / 12.00 |

At 720p budget another **1.20 ms M4 / .50 ms RTX** for temporal over spatial. A still output with Nₛ samples costs `prefix + Nₛ(eye + accumulate) + film`. For a conservative reservation charge the entire spatial budget each sample plus .25/.10 ms M4/RTX for the mean. T1 5-sample reservations are 76.25/61.25 ms on M4 and 30.50/30.50 on RTX. For T2 17-sample upper planning envelopes using the full temporal rows are 514.25/548.25 ms on M4 and 205.70/205.70 on RTX. Time the cold bake separately, with initial investigation thresholds of 2,000 ms M4 and 1,000 ms RTX. The visibility workload and scatter loop, not the 230,400-texel atlas, dominate cold risk.

**Prediction before running.** An unoptimized N T1 port probably misses 12 ms. It has 1.261 ms total p95 headroom. A simple cost proxy for its second view is `.43+1.02+.25*(.17+2.96+1.50−.43−1.02)=2.245 ms`. This uses depth replay for geometry and quarter area for residual fragment cost. The result is a planning approximation built from medians. Even the allocated 1.50 ms mirror exceeds the headroom. N needs **1.939 ms** off the inherited p95 to reach the 8.80 ms line before additions. First select whole mirror-visible crown batches and dry solids with conservative bounds, defer small moss, shade distant botany from vertex lighting, and skip high-confidence SSR and collapsed filter footprints. A culled draw still pays vertex invocations unless its submitted range shrinks. Preserve the lantern, real aerial sheet, canopy shadow and continuous near stems. If the combined result misses, record the T1 miss and use the labeled T0 performance build. Never substitute a T0 receipt for mirror performance. Qualify by measured full-frame p95. Per-pass quantiles do not add.


## 10. Wave 2 handoff and falsification

**Wave 1 CPU checks.** Using the R0 camera, I evaluated the reflection identity on both planes for x in {−3,−.5,.2,2}, z in {−14,−6,1}, and ray advances {.08,1.1,5,20} m. Maximum discrepancy over 96 cases was 1.64×10⁻¹³ mirror pixels in double precision. The 48 signed directions gave raw open-dome (M,Uy,Qyy)=(.5,.253378983,.166666667). The corrected polynomial recovered (1,.5,0) to 7×10⁻¹¹. The first 17 acquisition offsets summed to (0,0). These checks establish the algebra only. Shader arithmetic, image quality, replay and timings remain unverified.

Respect the ledger's Stage A / B split. Run one M4 hero integration first. The independent optics modes above specify what to certify after that. Keep the remote budget as a post-certification target.

**Stage A.** Lock clean baselines for all six cameras with unchanged eye, time, exposure and declared sizes. Show the crest and branch opening alone, then the live shadow and leaf law, then the physical sheet and continuous stems. Inspect all six before touching the SH and mirror schedules. Keep a no-leaf, opaque-leaf, transmission-only and no-sun control. If a provisional minimum-width VS is already present, remove its thickening from the analytic branch. Increasing a .048 px tip to 1.16 px without compensating its energy overstates its contribution by about 24×.

**Solar direction is a coupled decision.** The [lighting forensics](../wave1_helium/14_forensics_ravine_lighting.md) propose `S′=normalize(.30,.76,−.58)`. Test it as one Stage A factor. At their `(.55,8.4,−11.8)` center the eye ray gives `D·S′=.84322` and `(D·S′)⁵=.42630`. That is a strong angular opportunity. It does not establish solar visibility. With this re-aim the lip, proposed `(2.90,.35,−13.65)` sand donor and water receiver project at y=8.40 to **(1.656,−21.414), (6.078,−19.793), (3.316,−18.811)** in XZ. The last ray crosses z=−17.4 at (x,y)=(2.586,6.552), under the uncut rear stone. The sand ray crosses there at (4.840,5.264). The old east flare and §2's original centers no longer supply these paths.

Keep the §2 direction as the controllable baseline. For the rear-sun test regenerate all projected centers, solar bases, simulated shadow depth, GI, shafts, glints and mirror from S′. Clear a real path only where the rock design permits it. For a ray from B with S′.z<0 the upstream rear boundary must satisfy `back(x_ray,y)<z_ray−.10` at every intercepted station above the lip, or the local crest must terminate below y. Keep the lip launch support fixed. Prefer returning light from a measured sunlit ledge to carving away the waterfall wall. Adopt the re-aim only when the direct receiver masks and six-camera review pass together. With the original S, backlit skylight and side-lit rim leaves remain the explanation for the glow. No independent second solar direction in the bake.

**Stage B.** On the accepted geometry capture in order (i) legacy gather with the corrected donor set, (ii) first order only, (iii) second moments with G0, (iv) G1 and finite sand disk, (v) flat mirror without SSR, (vi) waves and positive filter, (vii) validated SSR, (viii) temporal and repeated stills in their own memory class. Lock every other input. Require these measurements before calling an artifact fixed.

| Instrument | Expected discriminator or rejection threshold |
|---|---|
| Grid and SH | Empty dome 1/.5/0 within .002 after rgba16f, closed room below .002 before emission. `abs(tr Q−M)<.002` against the independently accumulated trace. Constant RGB returns itself, linear gain 2/3 and quadratic 1/4 within .003. Signed moments survive a tile-edge sample. Rotate two opposite slots from X to Z and require the larger axial return to rotate too. |
| Transport | For a uniform donor B and .5 opacity, two equal cells return .75B and .25 remaining transmission. Black albedo removes the reflected term. Covering the sand or removing the sun makes the finite patch contribution vanish. At a lit arch receiver the warm increase must disappear when its line to the donor is blocked. At a fully sealed receiver allow ≤.002 change. Test half-thickness vs rib and direct occultation on both blade sides. |
| R grading at 720p | R0 mean .25–.28, warm ≥28%, emerald ≤6%, `Y′>.97` ≤.2%. Gap crop x=.400–.546 W, y=.068–.430 H median 115–135 display codes, lit peaks 205–238. Preserve a dark frame around the opening and an isolated fall. R1 sharpness ≥.11 on the existing metric. R2 frame black ≤6%, right third ≤9%, overall mean .225–.26. Keep exposures fixed throughout. |
| Mirror | Flat-water analytic grid reprojection max error <.05 mirror pixel before depth fetch. Compare reflected lip, trunk junction, bridge underside and lamp housing landmarks against a dedicated unwarped mirror view, median <1.5 full pixels outside silhouettes. Check an object hidden from the eye but visible from O. Move the camera ±.15 m. A post must hide the wick and the reflected sheet must move with the lip. No manual strip when the sheet is disabled. |
| Water | Record `(m,q,w_env)`, residual in texels, dry/wet mask, F, path, Jacobian gain and both air legs. Weights sum to 1 within 1e−5. Flat normal-incidence F within .0001 of .020373, zero length transmits 1, homogeneous K=0 gives scatter `1−Tr`, splitting a segment preserves the result within 1e−5 f32. Dry rocks never refract. |
| Stems | Translate a known .0483 px × 20 px test span across a pixel in 1/32 px increments at 0°, 17°, 45°, 89°. Sum of raw f32 area ≈.966 px² within .002 away from clip boundaries. Zero internal gaps along every unobscured labeled centerline sampled in one-pixel arc bins in the pre-film coverage mask. Test N0/N1/N2 stills, 64 consecutive moving frames, reflected spans, glancing tips, crossings and a foreground rock. Check display legibility separately at 1:1. |
| Speckle and history | N0 [500,760)×[600,720), N1 [20,230)×[485,650), N2 [450,750)×[470,560). Intersect with wet interiors, remove foam, object edges and resolved glint cores by fixed debug masks. Compare to matched-time 17-sample reference. Count isolated pixels with `abs(Y′−median₃×₃ Y′)>.10` and at most one like outlier neighbor. Require ≥70% reduction vs T0 control and p95 absolute frame-to-frame change of the residual <.025 over 64 frames. Preserve moving reflection edge contrast within 10% of reference. A camera cut must exactly reproduce a cold centered frame. |
| Architecture and replay | All reachable passes `det: true`, 0 B workgroup storage, zero holes and zero Rust delta. Two cold runs for all six cameras and two identically indexed motion runs. Hash **every** frame's lossless RGBA and compare per adapter/backend, including indices 0,1,7,8,31,63, a dropped tick, a resize and an explicit epoch cut. Repeat 5 and 17 separately. No promise of bitwise equality between different math implementations on Metal and Vulkan. |
| Run receipt | Record revision, transitive unique nonblank count, full descriptor ledger, adapter, backend, tier, AA mode, size, time, camera, warm-up, ≥60 steady frames, per-pass times, full-frame p50/p95, contention flag and hashes. Require clean exclusive receipts on each device before comparing speeds. Reject nonfinite output, unreported missing passes and any timing substitution between variants. |

Use the archived [scorecard definition](../../../out/ravine_north_shore_goal/build_scorecard.py) and [R art brief](../wave1_neon/01_ravine_art_direction_brief.md) for consistent thresholds. Confirm R ≥7.8 and N ≥8.3 on the ledger's independent visual review. Capture linear diagnostic masks in a separate instrumented build so they do not enter the shipping allocation or timing claims. Store any later image evidence under `out/`. This note contains no new visual approvals.

## 11. Source map and division of credit

* [Light](../../../docs/ravine/light.md), [Loft light](../../../docs/ravine/loft-light.md), [optics](../../../docs/ravine/optics.md), [water](../../../docs/ravine/water.md), [falls](../../../docs/ravine/falls.md), [camera](../../../docs/ravine/camera.md) and [Loft pool](../../../docs/ravine/loft-pool.md) establish the reference questions about angular opening, mirrored visibility, coupled interface paths and acquisition.
* Fern Bank contributes [triangle coverage and frozen gathers](../../../scenes/fern_bank/transport.wgsl), [aperture integration](../../../scenes/fern_bank/openings.wgsl), [two solar depths](../../../scenes/fern_bank/view.wgsl), [shaft transport](../../../scenes/fern_bank/shaft.wgsl), [pool](../../../scenes/fern_bank/pool.wgsl), [water and sample sequence](../../../scenes/fern_bank/water.wgsl), [reflected-ray refinement](../../../scenes/fern_bank/spray.wgsl) and [single display conversion](../../../scenes/fern_bank/film.wgsl). Preserve these ideas independently of Fern's larger scene and camera ABI.
* Existing library math comes from [canopy grid](../../../stdlib/lighting/canopy_grid.wgsl), [bake](../../../stdlib/lighting/canopy_bake.wgsl), [second moments](../../../stdlib/lighting/ravine_canopy.wgsl), [diffuse](../../../stdlib/lighting/directional_irradiance.wgsl), [glossy](../../../stdlib/lighting/glossy_irradiance.wgsl), [ripple focus](../../../stdlib/lighting/ripple_focus.wgsl), [sphere occlusion](../../../stdlib/lighting/sphere_occlusion.wgsl), [water column](../../../stdlib/lighting/water_column.wgsl), [river interface](../../../stdlib/materials/river_interface.wgsl), [shore resolve](../../../stdlib/render/shore_resolve.wgsl), [rooted sprays](../../../stdlib/botany/rooted_sprays.wgsl) and [gorge flora](../../../stdlib/botany/gorge_flora.wgsl).
* Integration sites are [R schedule](../../../scenes/ravine_loft/ravine_loft.loft), [R geometry](../../../scenes/ravine_loft/ravine_gorge.wgsl), [R water and post](../../../scenes/ravine_loft/ravine_water_and_post.wgsl), [N schedule](../../../scenes/north_shore_v7/north_shore_v7.loft), [N planting](../../../scenes/north_shore_v7/planting.wgsl) and [N water and finish](../../../scenes/north_shore_v7/water_and_finish.wgsl).
* This proposal contributes the paired sight/solar clearance tests, joint probe atlas on page scratch, disjoint sand return, calibrated sky moment, the reflected camera and confidence contract for these two sites, the Air and Vis64 lifetimes, and continuous projected coverage after the temporal base. The numerical thresholds above are advance predictions for testing them.

