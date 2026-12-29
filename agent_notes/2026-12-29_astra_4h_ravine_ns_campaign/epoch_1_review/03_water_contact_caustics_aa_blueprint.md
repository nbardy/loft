# Water, shoreline contact, caustics and silhouette coverage

**Astra E1–3 · 29 December 2026 · structural blueprint for Epochs 2–4**

The most valuable change is to make adjacent surfaces agree. Seat each stone in the triangles actually drawn. Use one scalar water field to locate the waterline, bend sunlight and deflect the reflected waterfall. Keep partial leaf coverage alive until the sky behind it is known. These changes address the Round 6 contact (+0.4–0.5), optics (+0.2–0.3) and speckle (+0.2–0.3) findings. Those numbers are audit priorities. Even their sum cannot establish 7.8–8.5 for either scene. The whole rebuild needs independent scoring.

**Decision.** Share the material math and coverage filter, keep anchors, layout, projection and light colors in each site. Use bounded receiver-side caustics, 12+4 depth-tested reflection steps, and single-frame analytic coverage with four subpixel footprints. Preserve reproducibility on a still, after a camera cut and under arbitrary `anim` seeks. All new passes belong in authored Loft/WGSL, with `det: true`, zero workgroup storage, no holes, no screen derivatives and **0 LOC in `crates/`**. This document is the only Epoch 1 deliverable. All timing below comes from existing receipts or explicit forecasts. No new GPU work was performed.

**Integration threshold.** R starts at 17.428 ms p95. At a 3 ms median gorge pass, replaying the archived frame costs with a 2.45 ms allowance for the rest of this work gives **14.718 ms p95**. N gives **12.056 ms** with no terrain saving. These are conditional estimates. See the cost table and native crop gates in section 6 before committing to the combined pass schedule. **Section 7 is the integration handoff** for the common campaign graph. It reuses WaterLayer for coverage and intersects the live fall directly, saving the temporary layers described in the isolated design.

## 1. Exact code-level audit

Paths below are relative to the repository root at review. R denotes [scenes/ravine_loft](../../../scenes/ravine_loft/), N denotes [scenes/north_shore_v7](../../../scenes/north_shore_v7/). Short scene filenames resolve there. CW is [stdlib/materials/creek_waterfall.wgsl](../../../stdlib/materials/creek_waterfall.wgsl), WH is [stdlib/materials/wet_habitat.wgsl](../../../stdlib/materials/wet_habitat.wgsl), GF is [stdlib/botany/gorge_flora.wgsl](../../../stdlib/botany/gorge_flora.wgsl). `gpuN.wgsl` means [out/studies/ravine-20261228/wgsl](../../../out/studies/ravine-20261228/wgsl/). Line ranges refer to the inspected files, including comments.

### What the R6 images and code actually say

In [the native R6 frames](../../../out/ravine_north_shore_goal/renders_r6/), `ravine_loft_cam0.png` shows an abrupt green wedge above the right sand and rounded stones with little supporting sediment. In `ravine_loft_cam2.png`, diagonal streaks extend along both submerged banks and the fall ends in a bright, flat footprint. In `ns_v7_cam0.png`, compare the broad amber reflection and the bright wedge below the nurse log with the rock edges around them. Judge geometry, light and filtering separately.

| Failure | Ravine | North Shore | Shared cause |
|---|---|---|---|
| Perched cobbles | `ravine_gorge.wgsl:13–20,36–51,105–158,179–190,260–273`. Bed grid 96×128, 18 boulders, 48 shore stones and 24 pool stones. Vertical semiaxis `b=(.46+.18h₁)r`. Centers are above the analytic bed by .06b or .24b. | `world_passes.wgsl:54–59,86–105,288–344,366–381`. Same grid count, 18 boulders, 96 cobbles at +18 mm for b≈38–98 mm. | Nominal flat burial by **height** is already 47%/38% in R and 26–41% in N. The visible support is piecewise planar, offset from the sampled analytic height. Vertical placement ignores slope. Yaw applied to a sphere before anisotropic scale leaves an axis-aligned ideal ellipsoid. There is no complementary depression or banked rim. |
| Painted contact | `ravine_gorge.wgsl:308–354,390–431,433–461` uses four boulder footprints (10–13) and `rav_noise2(p.xz*4.2)` as a small-stone shadow. Stone AO depends on normal orientation. | `world_passes.wgsl:485–540` approximates six boulder footprints and folds contact into color. | Neither knows the distance to the actual touching stone. The noise can darken an empty patch and leave a real intersection bright. |
| Broad matte wet edge | `ravine_gorge.wgsl:308–354,390–461` stacks damp sand, .38 to −.02 m and .52 to .16 m ramps, wet darkening, substrate roughness down to ~.183 and a separate .085 coat. Reflected environment is attenuated by openness, film and then final AO. | `world_passes.wgsl:402–421,485–540,545–607` splits bed and rock shading. Channel membership drives the bed's power-48 highlight. Rock has additional .56 darkening, a 1e−4 GGX denominator floor and a sun half-vector Fresnel used for environment. Moss can cover the response. | `wet_habitat.wgsl:22–27,173–205,302–306,404–443,600–636` blends tide over roughly +24–33 to −3.8 cm, takes the strongest of spray, tide and submersion, and varies darkening by material. At +18 cm on a 33 cm shelf with no spray the tide is ~.36 and a .55 endpoint gives ~.84 albedo. Exposed film F₀=.032. There is no common saturated shelf. |
| Moss cut edge and floating debris | `ravine_botany.wgsl:17–26,40–77,194–213,403–439` has 4,200 six-card clusters. Roots can be lifted 20–80 mm. Litter is raised 32, 40 or 85 mm. The last range has 100 entries despite its comment. | `world_passes.wgsl:637–688,847–888` has 480 drapes and 300 litter instances with 16–18 mm offsets. | Scatter, moss pigment and contact evaluate different surfaces. Varying one fallen-leaf card's aspect cannot produce a buried chip or forked twig. |
| Stretched underwater gravel | `ravine_gorge.wgsl:321–344` evaluates sand and the underwater field. | `world_passes.wgsl:488–530` switches work by channel, with a constant pebble fallback outside it. | `wet_habitat.wgsl:450–502,509–555,559–592` searches two 3×3 neighborhoods at 6.25 and 18.2 per metre on XZ. Rotating those coordinates preserves the projection's singular values 1 and $\lvert n_y\rvert$. Fading relief at .62–.88 leaves stretched chroma and silt. A hard effective-height threshold .14 changes the winner. |
| Missing grazing detail | `ravine_water_and_post.wgsl:43–59,62–78,80–144,146–159` uses vertical depth, an N.xz offset of .020×height×depth pixels, then projects **one** reflected point at 3.4–7.8 m. A valid above-water sample gets at most .78 weight. The waterfall is a fixed power-34 light. | `water_and_finish.wgsl:89–134,137–179,181–214,216–238,267–270` offsets by components of the world normal, checks behind the surface, estimates depth, and invents trunks and power-12/38 flame lobes. Mist still sees opaque depth. | Neither offset rotates correctly with the camera. Neither searches for an actual depth crossing. `creek_waterfall.wgsl:46–68,386–438` has the dielectric equation, then scales/clamps F to [.022,.88] on the air side, multiplies forest by .78, adds a floor and mixes sky again. R and N fade water across 2–36 and 4–32 mm. |
| Sparkles instead of refracted illumination | `ravine_gorge.wgsl:377–431` combines beach lighting, a straight sun direction and a patterned gain. | `world_passes.wgsl:408–421,509,528–530,579–592` gates and amplifies light differently across bed and rock, including a 1.55 gain. | `creek_waterfall.wgsl:317–370` offsets by flat Snell then generates independent waves and foam cells. No transported ray bundle links a bright patch to the surface that focused it. |
| Speckle | `ravine_botany.wgsl:470–495,509–534,588–589` discards fractional coverage in an opaque depth pass. `ravine_water_and_post.wgsl:254–265,291–314` mixes four axial neighbors. | `world_passes.wgsl:891–942,951–979,1014` has the same visibility decision. `water_and_finish.wgsl:250–253,272–307` uses a directional cross. | R retains at least .58 of an isolated center contrast. N retains at least .35, about .675 for equal axis weights. Even a perfect edge detector lacks the occluded sky color once the binary leaf has written depth. |

### Pass ordering is a correctness constraint

R `ravine_loft.loft:7–15,17–49` and `ravine_loft.wgsl:8–29` write `GorgeColor/GorgePos/SceneZ`, then 122,880 water vertices without water depth, **then** 27,744 waterfall vertices alpha-blended into both water MRTs. The pool cannot sample a curtain that has yet to draw. Blending positions does not yield the nearest range. N `north_shore_v7.loft:11–20,23–59`, `world_passes.wgsl:18–36` and `water_and_finish.wgsl:10–21` use `OpaqueColor/SceneDepth`, copy sky into `HdrColor`, then overwrite with creek and two spill sheets. Its real shrine flame is available in `world_passes.wgsl:177–188,394–400` and `site_common.wgsl:396–415`. Both sites already have linear HDR and a 2048² sun map.

### Which reference mechanisms transfer

The study notes explain the design. The captured shader determines the constants and the order of operations.

| Evidence | Keep | Replace for this budget |
|---|---|---|
| [02_hydrodynamics_plunge_and_waves.md](../../../docs/research/ravine_deep_study/02_hydrodynamics_plunge_and_waves.md) lines 204–253,258–278,333–351 and `gpu9.wgsl:563–623,725–805,1084–1131` | Impact momentum, rising/rim flow, advected young and old cover, air suppressing short waves | Reconstruct a short deterministic history of the same impacting parcels instead of integrating an entire pool simulation. |
| [03_impacts_spray_bubbles_and_filaments.md](../../../docs/research/ravine_deep_study/03_impacts_spray_bubbles_and_filaments.md) lines 126–159,215–249 and `gpu17.wgsl:8–49`, `gpu18.wgsl:650–754` | Gravity–capillary impulse table, cavity collapse and momentum-limited release | Fixed event count per source, spatial bounds and filtered reads. |
| [04_terrain_botany_water_optics_and_camera.md](../../../docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md) lines 150–185,241–275,303–328 and `gpu7.wgsl:96–104,135–190,199–215`, `gpu20.wgsl:1233–1262,1396–1414,1481–1488,1955–2008` | Neighbor wetness, horizon visibility in eight directions at 1,3,7,13 samples, moments before filtering, wet walls | Bake static contact and slope moments, keep the waterline live. |
| `gpu8.wgsl:198–264,648–714,769–834,835–869` | Refracted flux, depth dependence, a Jacobian and finite footprint | Invert at visible receivers. Avoid 16 planes of integer splats. |
| `gpu22.wgsl:1262–1297,1372–1417,1519–1540,1686–1731,1750–1800` and `gpu23.wgsl:1397–1403,1747–1751,1990–2129,2172–2207,2347–2410` | Correlated fall radiance, planar mirror context, ~2 mm contact rim, bounded near-bank search (11 growing by 1.686 then 4 refinements) | One visible fall layer plus depth search. Replace reference fragment derivatives with explicit footprints. |
| `gpu24.wgsl:932–951,954–1044,1045–1091` | Five-tap reconstruction, different motion classes, signed history validity and neighborhood limits explain the reference stability | Spatial integration of foliage before film. A history copy alone cannot reproduce those motion classes. |

## 2. Shoreline contact and wet meniscus physics

### 2.1 Fit the bed first, then seat the stones

Use metres, Y up, linear color, and `S(a,b,x)=smoothstep(a,b,x)` for increasing edges only. Use `1−S` for a descending ramp. This avoids relying on reversed-edge behavior. All values below other than cited source values and physical constants are proposed starting parameters.

1. **Record the existing shapes once.** Use the seeds, bounds and displaced surface functions from `ravine_common.wgsl:221–266,300–323` and `site_common.wgsl:182–202,276–304` with the stone call sites above. Preserve fixed boulders including N shrine support 0 and R arch feet. For new small stones store center C, orthonormal frame R, semiaxes a and stable ID. Apply yaw in the tangent plane **after** scaling. Change shadow, beauty, moss attachment and distance queries together. For an existing unrotated displaced boulder keep its actual mapping.
2. **Bound the work at load.** For each .5 m XZ tile of [−9,9)×[−20,8), one owner tests conservative projected bounds expanded by the maximum collar, displacement and seating offset. A `vec4u` bit mask takes 36×56×16 = 32,256 B. R has 90 and N 114 stone IDs. Reserve remaining bits for footing proxies. Enumerate set bits in ascending order, never truncate a list. Outside the domain use the unmodified surface only after checking no affected support was omitted. Rebuild bounds after seating if needed.
3. **Sculpt real pits.** At the 97×129 shared bed vertices, evaluate the original height once. For a stone of footprint radius $r=\sqrt{a_x a_z}$, center projection $c$, take the deepest overlapping scoop $D=\max_i \min(.032,.15r_i)[1-S(.42,1,\|p-c_i\|/w_i)]$, $w_i=\max(1.55r_i,.26)$. Multiply by depositional substrate availability and subtract from the bed. The .26 m minimum covers the nearest vertex on these grids. Store the new positions (one vec4 per node, .191 MiB). No read-after-write between neighboring owners. Rebuild geometric normals from the resulting triangles. Keep hard rock fixed.
4. **Query the drawn triangle.** R spacing is 10.2/96 × 25.4/128 m, N 16/96 × 27.5/128 m. Use the linear interpolation of the two R row origins at this z. Evaluating the curved center between rows would miss the rendered support. For fractional cell coordinates u,v and the 00→11 diagonal, interpolate any vertex attribute B as

$$
 B=(1-\max(u,v))B_{00}+(u-v)_+B_{10}+(v-u)_+B_{01}+\min(u,v)B_{11}.
$$

5. **Seat in the face frame.** At the resulting point X with upward face normal n set $f=.50+.12\,hash(id)$, $C=X+(1-2f)b\,n$, $R_y=n$, b the semiaxis along n. The centerline extent below the face is $b-(C-X)\cdot n=2fb$. This is a geometric half-burial constraint. Transform local sphere normals by $R\,diag(1/a)$, then normalize. For a stone spanning several faces sample eight rim directions against the triangulation, lower a detached stone to reestablish intersection, and reject/reseed if the top disappears or a fixed footing intersects. Record any rejected IDs. No recursive reseating after adding the rim.

### 2.2 Use the same distance for sediment, occlusion and scatter

For the exact ideal ellipsoid put $q=diag(1/a)R^T(P-C)$, $\ell=|q|$, $F=\ell-1$, $\nabla F=R\,diag(1/a)q/\ell$. For radial displacement s on unit direction u, use $F=\ell-s(u)$ and replace the local gradient u by $u-(I-uu^T)\nabla_u s/\ell$. Use the actual boulder displacement and scale order. At a sharp nonradial feature intersect its real triangle mesh with the support face at load and use closest point on the resulting contact segments. This also handles overhangs. A projected radius alone would cast a false ring under unsupported rock.

The local signed distance in the support tangent plane is $d=F/\max(10^{-4},|(I-nn^T)\nabla F|)$. This is first-order near the contour. Use the segment solution for grazing gradients or refine once along the projected gradient. For a level bed and aligned ellipsoid the zero contour has axes $a_{x,z}\sqrt{1-((X-C)\cdot n/b)^2}$. Use that result to check scale. Keep signed d for geometry, $d_+=\max(0,d)$ for shading.

- Bank sand over the pit. Let $w=clamp(.32r,.025,.14)$, $l=.65+.35\max(0,\hat d\cdot\hat v_{flow})$ with $\hat d$ outward and flow projected to the face. Raise the **depressed** bed by $l\min(.022,.10r)\exp[-((d-.48w)/(.46w))^2]\,[1-S(1.2w,1.7w,d)]$. Accumulate by maximum to avoid stacked ridges. This leaves a trough next to the stone and a higher lee bank. Increase fine pale silt on the crest, dark packed grains at the foot.
- Coarse vertices cannot resolve a 25 mm bank. For foreground stones emit a conforming annulus at signed distances −.12w, 0, .48w, 1.05w, 1.7w with 16 sectors (32 for a large footing). Sample the depressed mesh at each vertex, start inside rock, roll the outer edge 2 mm **under** the bed and clip overlaps by nearest contour with stable ID ties. Split long sectors at bed triangle boundaries where necessary. Use the bed's same material in world coordinates. Beyond visibility use the same profile's tangent gradient and filtered material. At 24 small collars the added upper draw before splits is 9,216 vertices per view. Emit the same raised geometry in SunShadow.
- For the bed take $A=1-\max_i[.52 e^{-d_+/\lambda_i}(1-S(2\lambda_i,4\lambda_i,d_+))]$, $\lambda_i=clamp(.17r_i,.012,.085)$. On the stone use signed distance above the adjacent bed along its support normal, excluding self. Multiply **indirect diffuse** by A. Direct light uses visibility, reflections use directional visibility. Bake static A, silt and profile slope in the terrain lane or query the tile only near a footprint. Remove the unrelated circular and noise shadows.

### 2.3 A saturated 18 cm shelf, a distinct 17 cm dry-out and a millimetre meniscus

Use $h=P_y-H_{mesh}(P_{xz},t)$ at the physical receiver. Section 3 defines this shared height including wakes. Limit the tide laterally to the connected creek and its run-up bank. A boulder across a dry ridge at the same altitude must stay dry. For connected substrate set

$$
 W=1-S(.18,.35,h),\qquad C=1-S(.18,.195,h),\qquad
 \rho=\rho_{dry}(1-.58W),\qquad r_c=.06+.06\,grain,\quad grain\in[0,1].
$$

This gives exactly .42× linear diffuse from 0 through 18 cm, .71× at 26.5 cm, 1× at 35 cm. The **coat** falls quickly just above 18 cm. Filter its boundaries over the projected pixel. Spray can raise dampness above the shelf with `max` and its own falloff. Feed zero wetness into the old sand tint first. Remove the duplicate tide factors in both scenes. Apply the air coat only on the exposed side. Underwater use the saturated substrate and its water/solid interface, with the air interface handled at the surface. The 18 cm band models repeated wetting and pore retention. It is much wider than a static meniscus.

For exposed wet grains filter the substrate normal toward the connected surface normal, e.g. `normalize(n_geo+.25*δn)`. Use water IOR 1.333, $F_0=((1.333-1)/(1.333+1))^2=.02037$, perceptual $r_c$, $\alpha=r_c^2$, $D=\alpha^2/(\pi[(1-N_H^2)+\alpha^2N_H^2]^2)$. Use stable Smith masking and the existing DFG integration. Evaluate the direct coat $DGF(V_H)/(4N_LN_V)$ times incident radiance and $N_L$ only for positive cosines. At r=.06, $\alpha^2=1.296\,10^{-5}$. A 1e−4 floor on the full D denominator destroys the highlight. Integrate the source footprint and unresolved slope variance instead. Use $C F(N_V)$ for the reflected environment and attenuate the underlying response by the corresponding entry/exit transmissions. Sample the reflected sky opening, actual fall strip or flame solid angle with directional visibility. Keep their radiance in HDR through mist. Never multiply the complete glint by diffuse contact AO.

At the water edge use horizontal distance s **into the liquid** to the stone or bank intersection at water level. For a sloped bank estimate $s=(H-B)/|\nabla_{xz}(H-B)|$ locally on the wet side, with an explicit contour fallback for nearly parallel planes. Use $\ell_c=\sqrt{.0000725/9.81}=.002719$ m, $\eta_m=.002e^{-s/\ell_c}$, $\nabla\eta_m=-\eta_m\nabla s/\ell_c$. Add the slope only within a few capillary lengths. Integrate over width p by using $.002\ell_c(e^{-a/\ell_c}-e^{-b/\ell_c})/p$, $a=\max(0,s-p/2), b=\max(0,s+p/2)$. This retains the narrow reflected line at a distance. Replace both centimetre-scale alpha fades with the covered fraction of the actual signed water/solid crossing. The [reference rim](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L2091) is at lines 2091–2102.

### 2.4 Break the moss boundary in shape as well as color

Evaluate the site's existing habitat in **rest coordinates** at both substrate and root. Convert its threshold to signed metres locally by dividing the residual by the magnitude of its tangent gradient, bounded away from zero. Perturb this border by two zero-mean 3D noise fields with amplitudes 28 and 7 mm at wavelengths 95 and 22 mm. Use $m=S(-.045,.055,d_{moss})$, positive inward. Filter the small term by footprint. Suppress standing turf in active scour and retain scattered dark strands at the high-water mark.

Blend mineral, fine silt, tiny moss islands and intact cushion using m for pigment, relief, roughness and root acceptance. Scale the final 5 cm of tufts by $\sqrt m$, permit isolated satellite tufts in a 2–6 cm fringe and bury each root 3–6 mm in the true displaced face. Drape tips across the boundary. Reassign part of the 360/300 litter slots to short tapered two-segment twigs, rolled leaves and physical half-buried chips. Bias placement by $4m(1-m)$, lee buildup and the dry-out contour. Project both twig ends and curled leaf bases to their own triangle, with 1–2 mm clearance only at resting points. Reject open water and preserve the shrine exclusion. Use `gpu20.wgsl:1699–1710` for the high-water detritus cue. Its narrow term peaks at .101 m. Apply a small fraction of the same placement density near that height, dithered by stable substrate variation. Keep this visible as trapped organic material, separate from the .42 albedo rule. The test is an irregular silhouette plus broken material continuity even when the tuft draw is hidden.

## 3. True 3D bed, grazing reflections and refracted sun caustics

### 3.1 Eliminate projection stretch at its source

A triplanar blend hides a bad projection in many views. A strict slope-independent pebble metric is simpler to prove in 3D. Use **compact 3D radial stones** at pitches .140 and .054 m with different rigid lattice rotations Q, and triplanar filtered sand for the remaining substrate.

For each pitch s use $x=QP/s+o$, eight integer nodes $i=\lfloor x\rfloor+\{0,1\}^3$, seed-stable 3D jitter $j_i\in[-.24,.24]^3$, $v=sQ^T(x-i-j_i)$, $R_i=s(.38+.30\,hash_i)$. Any omitted node is at least .76s away on one axis, beyond the .68s maximum support. Sixteen candidates suffice for both scales. For $u=(1-v\cdot v/R_i^2)_+$, each lens has height $a_i u^2$ and world gradient $-4a_i u v/R_i^2$. Start $a_i=.12R_i$. For overlapping lenses use $H=(\epsilon^4+\sum h_i^4)^{1/4}-\epsilon$, $\nabla H=\sum h_i^3\nabla h_i/(H+\epsilon)^3$, $\epsilon=.0001$ m. Use the same fourth-power weights for premultiplied stone color and mineral properties, plus the complementary sand weight. Avoid a hard winning ID. Vary packing by a slow 3D sediment field multiplied by deposition, scour and existing sandbar controls. Blend smoothly through partial cover, with the larger lenses occluding finer grit. Keep the field continuous across the instantaneous tide.

For any orthonormal tangent pair E, $(QE)^TQE=I$. Every planar section of one sphere is a circle, including on a vertical face. **The pebble field has zero slope-induced coordinate stretching on any bank.** Perspective, refraction, actual relief and pixel foreshortening remain visible. Apply $n'=\mathrm{normalize}(n-(I-nn^T)\nabla H)$ at the physical point, before any view warp. Eliminate the long world-Z ripple on steep slopes. Align the *fine* sand ripple with the tangent flow and diminish it under gravel.

Use the existing material bake for diffuse, signed slope, $E[ss^T]$, coverage and $r^4$. Pull all chart slopes into the same tangent basis first. For sand and rock only use $w_i=|n_i|^4/\sum|n_j|^4$ with the signed box bases and explicit major-axis LOD in `stdlib/materials/continuum.wgsl:141–170,209–222,265–316`. $C_s=E[ss^T]-E[s]E[s]^T$, $r_{eff}^4=E[r^4]+\max(0,\mathrm{tr}C_s)/2$. For procedural gravel fade detail to its **linear area mean** using `1−S(.25,.50,p/s)` where p is the largest projected pixel length in the tangent plane. Preserve variance as the normals disappear. Never bake these stones to a constant-resolution XZ tile on a steep slope. Evaluate the 3D field on the receiver or bake on metric surface patches with an explicit footprint. View filtering must not move the wet edge.

### 3.2 Make `cw_water_surface` differentiable as one physical field

`creek_waterfall.wgsl:96–132,149–209,212–221` uses .92/720, differentiates the unwarped wave vectors while amplitude, direction, phase warp and flow vary, then adds a wake height without its gradient. `creek_waterfall.wgsl:224–270` uses 12 k bands from 14 to 420. Its derivative omits the smoothed phase-shift derivative and the radial spread derivative. Even at r=0 the asymptotic Bessel amplitude has a nonzero radial slope. The new kernel below gives a smooth center. R `ravine_common.wgsl:326–378` uses (2,.65) for geometry, adds three clocked rings ×4.2 and damps only their slopes. N `site_common.wgsl:156–173,205–274` uses 11 wakes, (4.5,.45), a surrogate grade and different 1.8/1.6 gains for ring height/slope. Using the old `.yz` as an exact Jacobian would focus a different surface from the one on screen.

**Proposed discrete definition.** Keep the public CW wrappers for existing consumers. Factor their scalar into the shared source used here, with an explicit world cutoff, no dependence on camera, and section 4's physically linked splash terms replacing the periodic rings. At `t=6*anim` draw one offscreen triangle into a fixed 32 samples/m RGBA16F field before terrain. R origin (−5.5,−19), 352×832, N (−4.5,−19), 224×832. Texel centers are origin + (ij+.5)/32. Sizes are 2.234 and 1.422 MiB. Store (height minus mean, cover, young, air). For N subtract the entire `ns_water_mean_y`, including the two rises, before half-float storage. At reconstruction restore the known mean in f32 at each of the four z rows before applying weights. A .42 m offset in f16 has a .244 mm quantization step. Dividing that error by $\Delta^2$ can inject ~.25 m⁻¹ into a second difference. R's mean is zero. Use f32 accumulators and check quantization against a full-precision fixture. Keep two guard texels for the following reconstruction. Reject out-of-domain entry rays. Draw only connected creek water.

- Evaluate long waves and wakes once per field texel. Taper a mode by $1-S(.60\pi,\pi,|\nabla\phi|\Delta)$, $\Delta=1/32$, including phase warp and flow in the frequency estimate. Low-pass the impulse basis **before** sampling it. Integrate or suppress under-grid cavity terms. A 1 mm ring table downsampled by point reads would alias. At most 292,864 R or 186,368 N scalar evaluations per frame before dry-region culling. Use a narrower wet corridor where available. The full M17 series runs at startup only.
- Define W by tensor cubic B-spline reconstruction of these coefficients. For $u=fract((q-o)/\Delta-.5)$ on either axis, weights for floor−1 through floor+2 are $[(1-u)^3,4-6u^2+3u^3,1+3u+3u^2-3u^3,u^3]/6$. First derivatives are $[-3(1-u)^2,-12u+9u^2,3+6u-9u^2,3u^2]/(6\Delta)$, second derivatives $[1-u,-2+3u,1-3u,u]/\Delta^2$. From the **same 16 values** form W with B⊗B, $g=(W_x,W_z)$ with B′⊗B and B⊗B′, and H with B″⊗B, B′⊗B′ and B⊗B″. This is the exact gradient and Hessian of the chosen smooth discrete surface, including wake and impact envelopes. It is a filtered approximation to the continuous source. No independent wave set, numerical screen derivative or 16 calls to CW per fragment.
- Sample W once per distinct water node (R 129×161, N 81×141). Prefer a one-owner table for unique nodes over six recomputations per cell. Use the actual triangles in `ravine_water_and_post.wgsl:43–59` and `water_and_finish.wgsl:89–113` for $H_{mesh}$. Locate row by z, interpolate row left and right boundaries to find column. For N's changing widths, test the physical 00→11 diagonal with a 2D cross product and use signed triangle areas for barycentrics. In both passes use identical node values and diagonal. This reconciles wetness and raster height exactly up to interpolation/format precision. W supplies subtriangle optical normals. Measure $|W-H_{mesh}|$ separately. Filter the node heights for the coarser mesh spacing if needed, identically on both sides.
- In water shading, attenuate detail along the major axis of the projected footprint and move unresolved slope power into the reflection cone. Keep the same physical W for sunlight in every camera. Avoid full field work in dry upper gorge shading with a conservative maximum run-up bound. Keep existing directional shadow projections in `ravine_common.wgsl:162–215` and `site_common.wgsl:139–149,419–465`.

### 3.3 Minimal pass graph and range contract

Use the current draw and texture mechanisms. `crates/loft-runner/src/command.rs:275–284,312–328` already supplies ordinary alpha and componentwise additive blending. `scenes/bram/main.loft:37–45` demonstrates clearing a layer before an additive draw. Explicitly clear accumulation targets and invalid ranges to zero. Assign bindings in the existing scene modules, update every `reads` list and output struct, and keep the physical world data available until its last reader.

| Order | Writes | Consumers and invariants |
|---|---|---|
| Load | Contact bounds, scooped nodes, seated records, material moments, impact response | Static per site, one owner per element. |
| Frame start | Impact records → water field → mesh heights, plus existing SunShadow | Pure function of anchors and `anim`. No frame counter or feedback. |
| Opaque | R `GorgeColor.rgb` and `SceneZ`, N `OpaqueColor.rgb` and `SceneDepth` | Include stones, arch, trunks, shrine, thick plants. Pack **physical Y** in R color alpha in *all* opaque writers. Validity comes from depth. Remove `GorgePos` after migrating all readers. Keep N physical geometry projection. |
| Before pool | R `FallLight` and `FallRange`, each RGBA16F in a 384×512 crop, 3 MiB total | Fit projection of the guarded fall/spray bounds to the crop, remap clip XY only. Test the original full-screen depth at reprojected UV. Draw back-to-front with alpha. Emit straight (radiance,a) and (viewZ,0,0,a). Stored RGB is premultiplied over clear. Range is red divided by accumulated alpha. This is an opacity-weighted sheet depth, approximate for crossed ribbons. |
| Pool | R `WaterLayer=(HDR,viewZ)` with 0 meaning absent, retire `WaterPos`. N `HdrColor=(HDR,viewZ)` initialized by sky copy with opaque depth or far | Reject opaque foreground first. Split N's spill geometry from the 11,200 water quads. Composite the two short sheets from the same ballistic model over the accepted surface at their ray intersections, using their small projected bounds. No read/write feedback on HdrColor. For folded water triangles use nearest water depth or a depth attachment if overlap is observable. |
| Thin canopy and vines | One additive `Thin` RGBA16F target, section 5 | Test solid and water range manually. Handle front-of-fall and behind-fall cases using the crop. |
| Finish | Swapchain | Choose nearest background, composite visible fall **once**, resolve thin coverage against linear background with consistent mist, apply existing film once. No second light ribbon or full-frame contrast blur. |

For positive forward z, device depth d, near n=.08, far f=64 R or 55 N, use $z=n f/[f-d(f-n)]$, $P=eye+z\,ray/(ray\cdot forward)$. UV is $(.5+.5x_c/w_c,.5-.5y_c/w_c)$. Depth 1 denotes no opaque hit. Use the full view dimensions for projection even while drawing the cropped fall. Map from crop coordinates to the original viewport before testing SceneZ. See `ravine_common.wgsl:111–156` and `site_common.wgsl:16–26,68–132`. Never compare ray length to device depth. Recover R's physical XZ after apparent-depth lifting by intersecting the air ray with y=0 then continuing along the flat refracted direction to the stored true Y. Unlifted above-water points use ordinary unprojection. For mist use the **visible** range. The bed behind a glancing pool is farther from the camera.

### 3.4 Fix the transmission path, especially R camera 2

At `cam=2` R's eye is (.16,.25,−5.50), vertical FOV 52°. Even with a flawless gravel metric, an unbent straight ray samples a distant strip of bank. Use the flat-interface apparent lift from `gpu20.wgsl:410–420,988–999,2084–2091` in R's **camera VS only**. Preserve physical P for materials, contact, shadows and caustics. For eye height H>0, depth d>0, horizontal range r and $\eta=.75019$, solve for the horizontal air leg l.

$$
 D=\sqrt{H^2+(1-\eta^2)l^2},\quad f(l)=l+d\eta l/D-r,\quad
 f'(l)=1+d\eta H^2/D^3,\quad y_{app}=-d\eta H/D .
$$

Start $l=\max(0,r-1.1347d)$, four clamped Newton steps on [0,r]. At H=.25, d=1, r=3 expect l≈1.888 m and apparent depth ≈.147 m. Apply to all connected submerged receivers including flanks. Split shoreline-crossing triangles at mean level or refine them locally to prevent lifted chords across dry land. The lift is continuous at d=0. Do not lift shadow geometry.

At the actual water point P form $T_v=\mathrm{refract}(-V,N,\eta)$, $T_0$ for flat up. For accepted bed height y, use $s=(P_y-y)/(-T_{v,y})$. In R project the difference between the **lifted projections** of $P+sT_v$ and $P+s_0T_0$ relative to the center tap, $s_0=(P_y-y)/(-T_{0,y})$. Refresh y from a valid refracted tap and correct once. A flat normal must yield zero residual offset. Reject a foreground tap, a point above its own waterline or a large ray/receiver mismatch. No second full Snell bend.

N's grade and two drops preclude a global flat lift. Use the full physical ray. Starting at the water point, repeat four projected height updates $s_{i+1}=clamp((P_y-B_y(P_{xz}+s_iT_{v,xz}))/(-T_{v,y}),.002,s_{max})$ on the **deformed** bed. Check projected depth along this segment for an earlier submerged boulder, reconstruct it from `SceneDepth` and accept only if it lies close to the ray. On a steep bank bracket the crossing instead of letting updates oscillate. Fall back to a validated center transmitter or the sediment-field mean with extinction for an offscreen bed. Reject invalid/clear depth before sampling color. The path s, in metres, drives $\mathcal T_v=\exp(-\sigma s)$. Keep CW's regional RGB absorption and in-scatter. The solar leg is handled separately in section 3.6.

### 3.5 Genuine screen-space reflection with a bounded miss path

One shared march takes R `GorgeColor/SceneZ` or N `OpaqueColor/SceneDepth` plus site projection. Use $N=normalize(-W_x,1,-W_z)$ with filtered slope and meniscus, $V=normalize(eye-P)$, $R=reflect(-V,N)$. For air views constrain an unresolved back-facing ripple toward the geometric normal before evaluating Fresnel. Preserve the negative-cosine branch for actual underwater views.

1. Start at $O=P+N\max(.003,.45p)$ where p is world metres/pixel. Clip the outgoing segment against the near plane, viewport and far bound (start with 24 m R, 18 m N). Reject a ray entering the liquid again before a candidate. Trace visible, unfoamed water, prioritizing grazing F and projected emitter bounds. The lowest-F regions may go directly to analytic environment. Count this path separately.
2. **12 coarse probes plus 4 refinements.** Project both clipped endpoints. At $u_i=(i/12)^{1.65}$, i=1…12, interpolate screen position and reciprocal z. Equivalently interpolate $Q=P_{view}/z$ and $k=1/z$ linearly then use $Q/k$. Include the already known starting depth at i=0. At each probe test $e=z_{ray}-z_{solid}(uv)$. Track an in-front sample e<0 followed by e≥0. Sky is open space, never a hit. Do not treat a missing depth as zero. A lower ray sample under the waterline is ineligible. Immediately terminate on leaving the clipped screen.
3. Bisect the earliest bracket three times, then take a bounded secant point (midpoint for a tiny denominator). Require $0\le e\le\tau$ on the back endpoint or $|e|\le\tau$ at the refined point, $\tau=clamp(.012+2p_{hit},.015,.12)$ m. Reject self hits within max(2p,.025 m), lifted bed points, and silhouette jumps whose final residual stays large. Avoid accepting the foreground side of a large depth step. Use a 2×2 depth-consistent weighted HDR gather only at the accepted point. Widen the cone by unresolved slope, energy-normalize valid taps and never clamp an offscreen ray to the last texel.
4. Intersect the ray analytically with the projected fall strip or the actual finite shrine flame bounds as a **thin candidate** within the march interval. Validate its projected range, opacity and occlusion against the crop and solid depth. This catches a ribbon between two probes. If a nearer cliff, arch or trunk won, keep it. For a frontmost sheet use $L_f^{premul}+(1-a_f)L_{behind}$. The real N flame is at (.84,1.42,.14). Reuse its current emission and flicker. A projected glow halo must not become a second light source.
5. $c=S(0,12,d_{edge,px})[1-S(.35\tau,\tau,|e|)]c_{depth}c_{cone}$, with $c_{depth}$ the fraction of valid bilinear weights and $c_{cone}$ the resolved fraction of reflected power. Set c=0 on miss. $L_r=cL_{hit}+(1-c)L_{site}(P,R)$. R fallback keeps the gorge slit, cliff and canopy of `ravine_water_and_post.wgsl:62–72`. N uses `ns_eval_sky`, local canopy openness and actual trunk axes/bounds. On missing emitter data evaluate the same finite ballistic strip or flame solid angle in that direction with approximate site occlusion. Remove the independent dot-power ribbons. Thin canopy drawn later contributes via the canopy field on misses. Single-layer SSR cannot see hidden backfaces or guarantee every thin hit.

Use **one** `cw_fresnel` with no air-side scale, cap, extra .78 or repeated sky mix. At $\mu=N\cdot V=1,.5,.2,.1,.05,0$, expect $F=.02037,.05969,.29813,.53984,.7324,1$. At .1 the current low-elevation forest coefficient is only ~.404 before R's hit weight. Use

$$
 L_o=(1-F)[\mathcal T_v L_{bed,return}+(1-\mathcal T_v)L_{scatter}]+F L_r+L_{sun,GGX}.
$$

Define the bed return in air-equivalent radiance. For physical underwater radiance use $L_{bed,return}=\eta^2 L_{bed,water}$ from invariance of $L/n^2$, with the reference's shallow transition $mix(1,\eta^2,S(0,.051,h))$ if matching its shoreline approximation (`gpu23.wgsl:1747–1751`). Apply the factor once. The existing empirical in-scatter palette is already expressed in display-facing linear radiance. Exclude the solar disk from $L_r$ if represented by the separate finite direct lobe. Integrate that lobe over slope variance and source size. Foam then replaces its covered fraction. At 25% water coverage the 16-step upper bound is 3,686,400 depth probes plus final gathers per 720p frame. Log actual attempts, steps, accepted hits, depth rejects, early exits and emitter hits on the orchestrator's diagnostic run.

**Reuse boundary.** `stdlib/render/stream_resolve.wgsl:1–32,33–52` already illustrates range parallax, validity-normalized filtering and four bathymetric projections. `stdlib/render/stream_probes.wgsl:1–16` depends on caller ray queries and a shared control slot. Its 7×25×(96²+1) vec4 probe allocation alone is 24.61 MiB and its static radiance cannot track the live fall. Reuse the math. Leave the templated access declarations outside these hole-free scenes.

### 3.6 Transport sunlight to the physical receiver

Use the same function for underwater bed, sand collar, cobbles, arch feet and submerged boulder flanks. `gpu23.wgsl:212–264` blends fine and broad energy and corrects its flat source estimate by .88 toward the sampled bend. `gpu20.wgsl:1967–1975` follows the resulting entry point to set both visibility and incoming light direction. A ray *back toward the sun* must find its unknown entry point. Subtracting a single vertical offset from the bed misses the slope and the change in ray direction. The following is a receiver-side inversion of the forward map in `gpu8.wgsl:835–869`, extended to varying entry height.

Let B be a physical point below water, L the normalized direction **toward** the sun, q an unknown entry XZ, $g=\nabla W(q), H=\nabla^2 W(q)$. At fixed receiver ordinate $B_y$,

$$
 U=(-g_x,1,-g_z),\quad N=U/|U|,\quad c=L\cdot N,\quad
 b=\sqrt{1-\eta^2(1-c^2)},\quad T=-\eta L+(\eta c-b)N,
$$
$$
 D=T_{xz}/(-T_y),\quad h=W(q)-B_y,\quad F(q)=q+hD-B_{xz},\quad F(q)=0 .
$$

Reject c≤0, h≤0, invalid water domain and grazing or upward T before division. Start at $q_0=B_{xz}-(W(B_{xz})-B_y)D_{flat}$. For i=x,z the exact columns are

$$
 N_i=(I-NN^T)(-H_{xi},0,-H_{zi})/|U|,\quad
 T_i=(\eta-\eta^2 c/b)(L\cdot N_i)N+(\eta c-b)N_i ,
$$
$$
 D_i=(T_{i,xz}+D T_{i,y})/(-T_y),\qquad
 J_i=e_i+Dg_i+hD_i .
$$

The $Dg_i$ term matters on the N grade. With fixed entry height the reference compression becomes $1+h\,tr(D')+h^2\det D'$. Use one bounded Newton correction $q_1=q_0-J^{-1}F$, clamp its length to .12 m, reevaluate W,g,H at $q_1$. For $|\det J|<.08$ use damped least squares $(J^TJ+.01I)^{-1}J^TF$ or reject the branch if it fails residual validation. Check that the segment from (q,W) to B remains wet. At a bank edge test bed clearance and nearby stone intersections along the segment with a small endpoint bias. For ideal ellipsoids solve $|q_{local}+t\,d_{local}|^2=1$ on the open interval. Bias the endpoint and keep the rest of the receiver eligible for self-occlusion. A blocking rock extinguishes direct sunlight.

Let $s^2=.013+.0096h^2$, $K_0=\min(4,\sqrt{1+s^2}/\sqrt{(\det J)^2+s^2})$. Set $\epsilon=\max(.006,.5p)$ m, $\gamma=[1-S(\epsilon,3\epsilon,|F|)]S(0,.12,\det J)[1-S(.015,.05,p)]$, $K=1+\gamma(K_0-1)$. The .013 and .0096 coefficients come from `gpu23.wgsl:249–254`. The numerator restoring unit flat gain, cap, residual and footprint gates are proposed here. A failed solve or unresolved fold returns unfocused transmitted sunlight if the path is valid. A dry, shadowed or blocked entry has **zero** direct flux. Smooth the focus term over the physical receiver footprint at high curvature, before multiplying pebble color. Do not emit white dots.

For incident irradiance normal to the solar beam $E_\perp$ and receiver normal $n_B$, the direct incident irradiance is

$$
 E_B=E_\perp V_{entry}V_{segment}(1-a_{foam})(1-F_{water}(c))
 \frac{[L_y-L_{xz}\cdot g]_+}{-T_y}
 K\,\exp[-\sigma h/(-T_y)]\, [n_B\cdot(-T)]_+ .
$$

The numerator is projected incoming flux per horizontal entry area. Dividing by the ray's vertical cosine converts flux on the horizontal measurement plane to beam-normal flux. The **receiver cosine** then puts that beam on any face, including a vertical boulder. Use geometric normal for visibility, filtered normal for the BRDF, and count the cosine once. Evaluate shadow PCF at the **entry** with existing site transforms and bias. Approximate submerged occluders with the local contact records. Replace the old dry-sun term on the covered fraction with $E_B f_r(-T,V_{water})$. Leave sky and diffuse bounce outside K. Do not apply `cw_absorption` to the sun leg again in the pool. Air/foam also attenuate short-wave focusing where the water turns white.

**Predictions.** For a flat field $J=I,K=1$. At one metre depth the forward XZ displacement is approximately (.06349,.34124) m R and (.39612,.36518) m N using `ravine_common.wgsl:17–25` and `site_common.wgsl:15–26`. The inverse seed has the opposite sign. On a horizontal bed the two $-T_y$ factors cancel. With overhead light and a weak $W=A\cos kx$, $D_x\simeq(1-\eta)W_x$ (x component), so at a crest $\det J\simeq1-h(1-\eta)Ak^2$. For A=.001 m, k=48 rad/m, h=1 m the first-order determinant is .424 and K≈2.25 before footprint fade, using the amplitude **after** reconstruction. Bright lines follow surface curvature and continue up a lit flank. An occluded flank stays dark.

This is one bounded branch. It cannot conserve every multivalued caustic fold. `stdlib/render/caustic_splat.wgsl:2–10,38–74` supplies a useful flux reference with integer tent deposits and a once-only BRDF contract. Its static single receiver and the reference's shared-memory pool are unsuitable as direct imports. Validate integrated horizontal irradiance against a forward reference on a periodic nonfolding wave. Require <5% mean error on that fixture before adjusting artistic color.

## 4. Waterfall, impact filaments, rings and reflected plunge

### 4.1 One parcel clock from brink to pool

R `ravine_water_and_post.wgsl:166–204,207–232` drops three sheets from 4.95 m with zero initial downward speed, forward velocities .74/.94/1.14 m/s and .12 m layer offsets. Sixteen mist centers stay at fixed positions. `creek_waterfall.wgsl:444–493` shades with 1.45 m/s and different age/time frequencies. At the nominal pool plane the two travel times are 1.0046 s and .8676 s. The bright filament slips relative to its geometry. The pool instead receives a fixed exponential patch at `ravine_water_and_post.wgsl:146–155`. N `water_and_finish.wgsl:116–134,155–160` uses .24 m in geometry and .42 m in shading, then blends against opaque rock where a live creek may be behind the sheet.

Set a material coordinate x in metres along the lip, birth time $b=t-\tau$, launch position $P_0(x,b)$, velocity $v_0=(v_x,-v_d,v_z)$. Every vertex, filament, shade evaluation, contact and reflected candidate uses

$$
 P(x,\tau,t)=P_0(x,b)+v_0(x,b)\tau-\tfrac12 g\tau^2\hat y,\quad
 \tau(\Delta y)=(\sqrt{v_d^2+2g\Delta y}-v_d)/g.
$$

The .21 m/s downward launch is inherited from the analytic jet in `gpu20.wgsl:1396–1407`. For R keep the authored anchors (−.42,4.95,−17.4) → (−.42,0,−16.15). Set $v_d=.21$ m/s and mean $v_z=1.25/\tau_*=1.2711$ m/s. Expect $\tau_*=.9834$ s and downward impact speed 9.857 m/s. Let zero-mean lip velocity variation and folds depend on x and b. For each emitted parcel freeze launch data, solve $P_y-H_{base}(P_{xz},b+\tau)=0$ against grade, primary waves and wakes **before** adding this impact's own response. Bracket then refine a downward crossing. Clip the visible tail into the final surface by a few mm. For N use the actual two lips at z=−6.15 and −10.95 with their respective 1.95/1.65 m widths and solve the same equation against `ns_water_mean_y` plus wake. A drop on rock goes to spray/wet rock, never a free ring.

- Prescribe discharge per metre $Q(x,b)$ in m²/s. At fixed t compute $A=|\partial_xP\times\partial_\tau P|$ using adjacent material knots, including birth-time variation. Sheet thickness is $Q/\max(A,\epsilon)$. For a straight sheet A is speed. Break up the **flux** while preserving the sum of sheet and filament discharge. Give a thread receiving discharge q radius $\sqrt{q/(\pi |v|)}$, taper and neck it in birth space with a wavelength about nine launch radii. Advect necks with the parcel. Conserve the remaining cross-sectional area when partitioning into beads.
- Reuse R's 4,624 quads as 2×32×48 curtain cells, 16×96 filament segments and 16 spray quads. Keep translucent gaps. Use projected ribbon width for coverage and optical thickness across the view path, e.g. $a=1-e^{-\sigma_f h_f/\max(.12,|n_f\cdot V|)}$. Light with entry shadow, transmitted sky and backscatter as in CW lines 477–492. Use the same birth noise in the crop and offscreen approximation.
- For each landing record X, time, radius, normal speed $v_n=\max(0,-v\cdot N)$, discharge and entrained fraction. Use the flux-weighted centroid, covariance and summed normal momentum $M=\rho\sum qv_n$ over the impacting span. Deposit the core **across the actual span**. In local across/downstream coordinates define $x=(u/w)^2+(v/l)^2$, $w=.16,l=.28$ m for R per landing group, scaled by drop width for N. Multiply $-(1-x)e^{-x}$ by a momentum-normalized depth capped at .032 m. Its planar integral vanishes and it produces a raised return rim. Replace CW's fixed core there. Launch the existing spray quads ballistically from those same landings. Their opacity and local mist follow momentum. See `ravine_water_and_post.wgsl:321–345` and `stdlib/lighting/ravine_canopy.wgsl:213–230` for the existing mist integration.

### 4.2 M17 and M18, with explicit spatial bandwidth

At load use `gpu17.wgsl:8–49` verbatim as the mathematical reference. For i=0…191, $k_i=6(i+.5)$ rad/m, $\omega_i=\sqrt{9.81k_i+.0000725k_i^3}$, $\nu=2.7\,10^{-6}$, $\sigma=.0034$ m. At r=j/1000, j=0…287, and age a=l/512, l=0…383, evaluate

$$
 (K,K_r)=-1.6\,10^{-8}\,6\sum_i k_i^2
 e^{-k_i^2(\sigma^2/2+2\nu a)}
 \frac{\sin(\omega_i a)}{\omega_i}
 \frac1{128}\sum_{m=0}^{127}\big(\cos(c_m r),-c_m\sin(c_m r)\big),
 \quad c_m=k_i\cos((m+.5)\pi/256).
$$

Factor the angular/radial and temporal bases once (192×384 vec4f = 1.125 MiB scratch, ~7.08M angular pairs). One owner per output reduces in ascending i, ~21.23M terms. Store full K, Kᵣ and a second pair from the same sum filtered by `1−S(.60π,π,kΔ)` (288×384 vec4f = 1.6875 MiB). If using a shared startup arena, verify lifetime before counting scratch as free. Read by explicit bilinear loads at (1000r,512a) in index coordinates. Never wrap an expired table. At age zero K=0, at the origin $K_r=0$. Near-field shading can use full minus filtered **only where resolved**. For subpixel packets use their slope variance, avoiding a second displacement.

Use fixed deterministic births, e.g. eight active source lanes × four recent releases spaced .19 s apart per active reach, phases fixed by source ID. Determine the latest *landed* release using the travel time, including the previous cycle at a wrap. Bucket by spatial support so the full frame never loops over all drops. For a spray drop of radius r₀ follow `gpu18.wgsl:650–754`.

$$
 R_c=(.126r_0^3 v_n^2/9.81)^{1/4},\quad t_c=\sqrt{R_c/(9.81+.0000725/R_c^2)},\quad
 A=excitation\,\min((r_0/.002)^3v_n/3,5.3)
 e^{-2.87air-1.32cover-2.42young}[1-S(.64D,D,a)] .
$$

Use duration D≤.73 s, .53 s for short rebounds. Skip a<0 or A<.032. Move the center to $X+.74\,u_{current}a$. For r from that center, $m=1-S(\min(.245,.014+.386a),\min(.287,.025+.429a),r)$. Ring displacement is $.51 A m K(r,a)$. For $s=a/t_c<3.78,\ r<3.8R_c$ let

$$
 c=e^{-((s-.69)/.49)^2}S(0,.219,s),\quad j=e^{-((s-2.04)/.56)^2},\quad
 d(r,w,z)=z(1-x)e^{-x},\quad x=(r/w)^2.
$$
$$
 \eta_{event}=.51AmK(1-.81c-.23j)
 +d(r,.96R_c,-.431R_c\,sat(A)c)+d(r,.53R_c,.896R_c\,sat(A)j).
$$

The dimple derivative is $z e^{-x}(x-2)2r/w^2$. Include the derivative of m when evaluating the full near residual. The reconstructed field differentiates the complete filtered height by construction. The outward-moving front, collapse and sign-reversing jet now have the same impact time. Foam should erase most fine rings in the white core and leave them in adjacent clear windows.

### 4.3 Two ages of foam and the vertical shimmer

Reconstruct a bounded history from the same landing flux, including a deterministic pre-roll at t=0. For each age a advect the source by midpoint current integration $X'=X+a\,u(X+.5a\,u(X))$, widen the anisotropic kernel with a and normalize by its area. Let $I_j\ge0$ be normalized momentum times this kernel and the sample time interval. For a lean approximation use $air=1-\exp(-\sum I_j e^{-2.19a_j})$, $cover=1-\exp(-\sum I_j e^{-.85a_j})$, $young=1-\exp(-\sum I_j e^{-1.75a_j})$. Those are proposed effective rates in s⁻¹. Integrate at least a short tail beyond the ring lifetime, e.g. eight .25 s bins with a smooth terminal fade over the last two. This guarantees $0\le young\le cover\le1$. Evaluate this history **before** using its clarity to attenuate rings. Modulate old cover by advected, filtered foam cells with a preserved mean, keeping young compact and luminous. Place air below the surface, old foam on it and spray above it. Allow broken dark water between ribbons.

Each frame the visible and reflected sheet share the same moving bright gaps. A low-angle surface normal samples different heights of that vertical sheet in successive wave troughs. The foam mask removes the reflection in the aerated collar. This is the source of a vertically elongated, interrupted shimmer in the pool. Turning off discharge must remove the reflected column and new landing impulses together, with only age-limited residual foam and waves.

## 5. Zero-speckle deterministic anti-aliasing

**Choose analytic coverage plus a 2×2 edge integral in one frame.** No `fwidth`, `dpdx`, `dpdy`, implicit texture LOD, stochastic alpha discard, frame-index jitter or assumed MSAA support. This solves the missing coverage problem on the first image. A zero-speckle result is a validation target. A finite filter cannot guarantee zero isolated extrema in an arbitrary textured forest.

### 5.1 Repair support before sampling

R `ravine_gorge.wgsl:36–45` supplies only corner UVs. `ravine_botany.wgsl:171–175,194–211,412–437,470–495` calls `gf_eval_frond_blade` with one segment for several families. At v=0 and 1 the envelope in `gorge_flora.wgsl:538–549` is about .0078 and .000759. With the .001 m half-width floor, canopy width .46L, serration .25 and L=1.15…2.35 m, the **interpolated full midpoint width** is only about 4.10–7.32 mm. At z=10 m with FOV 49° the pixel is 12.66 mm. That is .32–.58 px even face-on. The shader never sees many of the samples it would need. Simply removing taper on all 5,440 long quads would explode overdraw.

- Regroup each four-quad R crown into two smaller sprays with two longitudinal pieces each, explicitly sampling the midpoint. Anchor at a real branch knot. Start with .30–.55 m length and .08–.16 m half-width, then match the intended silhouette area against the botany lane. Use a conservative support hull with taper applied **once** in the analytic mask. Never multiply a pre-tapered UV chart by a second taper. Keep N's two-piece sprays in `world_passes.wgsl:891–942`. Tighten their hulls around the retained lobe support.
- Expand the external projected hull by the support of a half-pixel square along each outward edge normal $n_e$, i.e. $.5(|n_{ex}|+|n_{ey}|)$ px. Intersect shifted adjacent lines for new vertices. Preserve the original mapping by extrapolating unpadded UVs onto the padded hull, including values outside [0,1]. Test mask support **before** any UV clamp. Share internal vertices and never pad a diagonal or segment join twice. A sliver with singular projected mapping becomes a padded centerline with its **original** projected width integrated as a strip. A truly edge-on zero-area sheet contributes zero unless authored thickness exists.
- R `ravine_botany.wgsl:350–366` resets UV, side, gust origin and seed per vine segment. Use a single vine seed, $v=(segment+corner_y)/8$, one continuous twist and the same gust at each shared knot. Evaluate the hanging-leaf pattern in global v, with a fixed count along the whole vine. N `world_passes.wgsl:788–812` already uses six continuous segments. Closely inspect their knots against pure sky.
- `gorge_flora.wgsl:105–132,204–220,230–250,288–316` uses hard steps and changes fern/palm/conifer counts 24→11, 28→10 and 30→8.5 with distance. It introduces a bough abruptly at LOD .55. `gorge_flora.wgsl:319–352` re-evaluates the cut with a new `floor(p_world*2.5)` seed at near LOD. Keep the physical feature count/phase fixed. Pass the same filtered vein, edge AO and wear to the color evaluation. Preserve the legacy wrapper for callers outside these scenes.

### 5.2 Compute a pixel in leaf coordinates

Use the explicit full-width scale $fov_{scale}=2\tan(\theta_y/2)$, `foot_m = dist * fov_scale / res_y`, where dist is forward depth $z=(P-eye)\cdot F$ for the exact axial footprint. If starting with Euclidean distance multiply it by $ray\cdot F$. At R 49°,43°,52° the multipliers are .91145,.78782,.97547. N uses the interpolated 43°,42°,44° camera. Use the actual viewport. See `docs/BANDLIMIT_AND_AA.md:39–51`. For projected foreshortening let $x,y,z$ be camera coordinates, R,U,F the right/up/forward axes, $f_y=res_y/fov_{scale}$. For a world tangent A,

$$
 D\pi(A)={f_y\over z}
 (A\cdot R-(x/z)A\cdot F,\ -A\cdot U+(y/z)A\cdot F).
$$

Derive $P_u,P_v$ by multiplying the triangle's two world edge columns by the inverse of its two UV edge columns, using the original deformed knots. Pass them as flat data. Then $M=[D\pi(P_u),D\pi(P_v)]^{-1}$ maps a pixel offset to UV. For a field e in UV the screen gradient is $g=M^T\nabla_{uv}e$. An equivalent exact perspective construction interpolates $uv/z,1/z$ as affine functions of screen position and differentiates the quotient algebraically. Guard near clipping and singular matrices in the VS. Never subtract UVs from adjacent, unrelated fragments.

### 5.3 Integrate edges and finite stems

For the four subcenters $\delta=(\pm.25,\pm.25)$ px evaluate the local field at $uv+M\delta$. A subpixel square has side L=.5 px. Set $m=\max(L|g_x|,L|g_y|)$, $n=\min(L|g_x|,L|g_y|)$, $x=t+(m+n)/2$. For a linear edge e≤0, the exact covered area fraction of that square is $\mathcal C(-e)$ where

$$
 \mathcal C(t)=\frac{[x]_+^2-[x-m]_+^2-[x-n]_+^2+[x-m-n]_+^2}{2mn}.
$$

Return 0/1 outside the support, use `clamp(.5+t/m,0,1)` for tiny n and the point test for zero gradient. For a finite strip $|e|\le h$ use **both** boundaries, $\mathcal C(h-e)-\mathcal C(-h-e)$. A centered, axis-aligned .20 px stem integrates to .20. Filtering a single absolute-value edge can retain .5 coverage even as the width tends to zero. For a varying half-width integrate e−h≤0 and −e−h≤0 with their respective gradients, then subtract one from the sum where h stays nonnegative across the footprint. Clip both constraints near a vanishing tip. For R/N vines, $e=2u-1-.055\sin(9.5v+6.28\,seed)$, $\nabla e=(2,-.5225\cos(9.5v+6.28\,seed))$ and start h=.032. Use the same field for the stem at either side of a joint.

For a single locally linear edge or strip the full pixel formula with L=1 is already exact. Use the four subcenters for curved tips, overlapping petioles, needle boundaries and varying widths. For intersections clip the sub-square against the locally linear half-planes and take its shoelace area where two simultaneous constraints matter. Unite overlapping features within the *same* card once (sum minus intersection for two). Average the four coverages, then shade **once**. Full interiors and empty exteriors skip the four calls when a conservative distance bound excludes an edge. Retain fractional coverage down to the precision of the target. Reject only provably empty support and actual occlusion.

For periodic needles, use continuous unwrapped phase k from the GF equations, $\nu=\|M^T\nabla k\|$ cycles/pixel. At low frequency integrate each interval about its nearest half-integer center, including a neighbor at wrap. Transition with $S(.25,.50,\nu)$ to the mean duty cycle $\min(1,2h)$ times the slowly varying envelope. Average the distribution of seeded lengths at the given distance from the midrib when several IDs are unresolved. The remaining coarse scallop is a filtered variation of **that mean**, with no hard LOD switch. Suppress unresolved vein contrast as well. A moving comb whose projected period passes two pixels should keep its area even as its teeth disappear.

### 5.4 Composite against actual sky and water

1. Split the old draws by remapping quad IDs in the VS. Thin ranges are R [39960,40824) and [42510,47950), N [14720,14900) and [15580,24200). That moves 6,304 and 8,800 quads respectively, leaving 41,646 and 15,400 opaque quads. Update the counts if the botany lane changes topology. Keep the shadow pass over the full set. Use the same seed, support and phase there. Divide the final shadow spans by actual texture dimensions. The R6 orthographic texel footprints are R 32/2048 × 36/2048 m and N 29/2048 m. For the existing single depth map keep resolved opaque cores and a footprint-filtered coarse silhouette with PCF. Route unresolved canopy extinction into the shared canopy transmission field once. A binary shadow map cannot store fractional transmittance. Do not reintroduce a per-frame alpha stipple.
2. Draw the thin ranges once without writing solid depth. Reject each fragment against the closer of opaque and visible pool **linear** z. Sky is a valid uncovered background. For R, where a translucent sheet lies in front of the card, preserve the ordering. For a single card behind the sheet with lit color L use $L'=L_f^{premul}+(1-a_f)L$ over a background that already includes the sheet. For a card in front use L. Integrate mist to background distance in finish and approximate attenuation for thin fragments at their own distance with the same site extinction. Keep the two colors in the same linear space and avoid double mist.
3. On a cleared RGBA16F `Thin` draw with `blend: additive`. For coverage a accumulate $(\tau L,\tau)$, $\tau=-\log(\max(1-a,1/1024))$. In finish read once, $T=e^{-\sum\tau}$, $L_{out}=T L_{bg}+(1-T)\sum(\tau L)/\max(\sum\tau,10^{-6})$. Empty pixels exactly retain background. Two independent .5 layers transmit .25. A single covered leaf transmits at most 1/1024 at saturation. The background product is exact for independent masks up to the cap. Weighted foreground color is an approximation for differently colored overlapping cards. Keep large, truly opaque branches in the depth pass. Use fixed draw/primitive order and verify repeated hashes on Metal. If overlap color or half precision fails the control, depth-sort fixed clusters back-to-front into the same layer with straight alpha and premultiplied-over resolve. Never make coverage binary again.
4. Remove the two four-neighbor HDR filters on covered foliage. Resolve against real sky and visible water **before** film. A full-view layer costs 7.03125 MiB. Reuse a retired target where possible as described in section 6.2. Cap the cost by early depth/empty tests, a cheap duty-cycle path in dense crowns and reusing the original shading. Do not run four lighting evaluations, four shadow PCF kernels or another full mist march per edge.

`stdlib/core/present_fxaa.wgsl:8–42,44–75,104–152` has sky-aware film luma, diagonals and 2/3/5/8-pixel span searches with templated visibility inputs. That helps resolved geometry but cannot recover a missed stem. `stdlib/render/pbr_taa_tonemap.wgsl:19–25,56–89,106–194` needs PbrFrame, motion, persistent depth-tagged history, an epoch and a commit. It bypasses clear-depth sky, uses HDR alpha for glass damping and uses a sign bit for stationary samples. Neither scene supplies correct previous wind, falling parcel and refracted background motion. Reusing that sign for a water medium tag would conflict. Keep these two modules unchanged. The proposed 2×2 solve has no history warm-up, cut reset, frame order dependence or moving-water ghosts.

## 6. Cost, ownership and acceptance gates

### 6.1 What must be saved first

Source receipts are the [R6 scorecard](../../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md) lines 5–11 and 21–31 and the original [R profile](../../../out/ravine_north_shore_goal/renders_r6/prof_ravine_loft.json) and [N profile](../../../out/ravine_north_shore_goal/renders_r6/prof_ns_v7.json). Each reports 45 frames, Apple M4 Metal, f32 requested, contended=false. Use the archived workload for comparison. These are not measurements of the proposed shaders or all cameras.

| R6 | Frame p50 / p95 ms | Opaque terrain p50 / p95 ms | Botany shadow / beauty p50 ms | Water / finish p50 ms | Margin to 16 ms |
|---|---:|---:|---:|---:|---:|
| R | 15.290 / 17.428 | 7.588 / 9.256 | 1.422 / 1.965 | .812 / 1.813 | −1.428 |
| N | 8.356 / 9.606 | 3.965 / 4.695 | .647 / .658 | .550 / 1.929 | +6.394 |

R already exceeds the ceiling. Make the gorge material bake a dependency of the integrated pass. I recomputed a counterfactual from each matched frame $f_i$ and column 2, zero-based, of `gpu_pass_ms`, $g_i$. Set $f'_i=f_i+g_i(g^*/median(g)-1)+\Delta$. Sort all 45 values and linearly interpolate at index 41.8, as in `out/ravine_north_shore_goal/build_scorecard.py:291–315`. This retains observed pass covariance. The model assumes proportional terrain speedup and a constant extra cost. New pass variance, contention, changes in screen fill and other lanes can invalidate it. Adding individual p95s would discard the measured correlation.

| Scenario | Estimated p95 before additions | With Δ=2.45 ms | Remaining to 16 ms |
|---|---:|---:|---:|
| R terrain median 3.00 ms | 12.268 | **14.718** | 1.282 |
| R terrain median 3.50 ms | 12.827 | 15.277 | .723 |
| R terrain median 4.00 ms | 13.390 | 15.840 | .160 |
| N current terrain cost | 9.606 | **12.056** | 3.944 |
| N terrain median 3.00 ms | 8.356 | 10.806 | 5.194 |

The **allocation**, in incremental milliseconds relative to R6 after terrain replacement, is .40 for water field, node heights and impact sampling, .42 for reflection and transmission, .18 for the fall/crop and compositing changes, and 1.45 for AA. The terrain target already includes contacts, 3D sediment, wet coat and sun inversion. The AA ceiling is **1.50 ms**, including coverage-related shadow work, clear, draw and resolve, net of the removed binary draws and old finish taps. Within 1.45 aim for .20 geometry/shadow change, .90 thin coverage and .35 clear/resolve. Use the same geometry, camera, animation, lighting and mist when toggling the AA path. Also time the complete R6-to-final change so new foliage overdraw cannot be hidden in the control.

With this Δ the modeled R terrain median must be ≤4.142 ms to reach 16 ms, or ≤2.340 ms to reach 14 ms, before other lane additions. Treat 3 ms as the integration target. Profile the whole frame again. **No ≤1.5 ms or ≤16 ms result is established in Epoch 1.**

Instrument a separate diagnostic draw or capture so counters do not contaminate timing. Count covered water pixels, full SSR paths and steps, candidate stones per shaded tile, solved caustics and residuals, shaded thin fragments, four-subcenter evaluations and layers/pixel. Aim to keep costly edge integrals under .25×screen (~230k) and total thin shading near 1.25×screen (~1.15M). If exceeded, tighten support, merge unresolved sprays to their measured mean, cull hidden clusters at load where valid and use the single linear-strip integral on straight stems. Gate Newton work to submerged sun-accessible receivers, reuse g,H and bound field evaluation near wet corridors. Favor early exits for low-F and fully aerated water. Keep the 12+4 search for eligible rays, footprint filtering, contact geometry, half-burial, determinism and the AA quality tests intact.

### 6.2 Residency and code footprint

At 1280×720 each RGBA16F target is 7.03125 MiB. R recovers two by retiring `GorgePos` and `WaterPos`, spends one on `Thin` and 3 MiB on the two fall crops. **N can reuse `OpaqueColor` as `Thin`** by clearing it in an explicit draw *after* all transmission, reflection and spill readers have finished and `HdrColor` is complete. The subsequent thin pass only reads range from HdrColor, SceneDepth and shadow resources. Finish reads the reused layer under its original target name. This avoids an extra allocation with no engine aliasing requirement.

| Estimated added allocation, MiB | R | N |
|---|---:|---:|
| View target changes including fall | −4.031 | 0 |
| Field and f32 node heights | 2.314 | 1.465 |
| Contact bitsets, bed nodes, 128×96 B shape records and 32 KiB event allowance | .265 | .265 |
| M17 response plus scratch charged in full | 2.813 | 2.813 |
| R6 authored-image scope plus this lane, approximate | **49.03** | **38.12** |

The R6 47.67/33.58 MiB starting points use the narrower authored-image scope. They are not complete device footprints. These estimates omit allocator alignment, other lanes' atlases and any extra water depth attachment (3.516 MiB). Charge another 7.031 MiB in N if retaining opaque color for a new downstream reader. Inspect live residency. The offline placeholder reads zero. Verify target usage, texture bindings, load order and equality of shader/Loft declarations before rendering.

I counted the checked-out scene files and four shared modules with the trimmed nonempty-line set rule in `out/ravine_north_shore_goal/build_scorecard.py:96–107`, comments included. A union removes repeated lines across the files too.

| Measured R6 scope | Raw LOC | Unique nonblank LOC |
|---|---:|---:|
| R scene only | 1,922 | 1,456 |
| N scene only | 1,925 | 1,393 |
| Four shared nature files | 2,257 | 1,696 |
| R ∪ shared | 4,179 | 3,131 |
| N ∪ shared | 4,182 | 3,064 |
| Both scenes ∪ shared | 6,104 | 4,477 |
| Captured reference shaders | 18,802 | 8,130 |

For 2× unique-line compression the **per-site** union ceiling is 4,065, leaving 934 R and 1,001 N across *all* new lanes in this accounting scope. Do not report the two-scene union as a one-site ratio. Target ≤400 net additional unique lines per site for this lane by replacing duplicate optics, fake caustic/noise AO, fixed rings, duplicate cutout evaluations, old neighbor resolves and obsolete MRT readers. This is a planning allowance. Report raw and deduplicated deltas on the final files, including any newly imported shared files. Do not compress code formatting to meet it.

| Owner | Implement once | Site-specific work |
|---|---|---|
| WH + material bake | Support distance, collar profile, 3D sediment, filtered wet parameters | Shape records and triangulation, shrine/arch exclusions, VS and shadow anchors |
| CW | Scalar reconstruction, Snell transport and Jacobian, Fresnel/Beer composition, parcel clock and impulse kernels | Physical lips, grade, current, sky and absorption palette |
| Shared authored render helper | Screen-ray arithmetic and depth tests with explicit inputs, derivative-free edge coverage | Bind actual depth/color and project through each camera, wire draws and target lifetimes |
| GF + botany | Stable phase cut fields and one filtered shading evaluation | Actual hulls, continuous knots, IDs, clear and thin ranges |

Retain the existing public functions for unrelated consumers. Keep the new path installed in both scenes in the same revision. Avoid a renderer-specific Rust hook, WGSL source surgery, an additional global options layer or an import of a templated passage with unresolved placeholders.

### 6.3 Equation checks performed in Epoch 1

I checked the proposed map on CPU in double precision, with $W=.003\cos(18x+7z)+.001\sin(5x-24z)$, both normalized site sun vectors, $B_y=-.15,-.65,-1.2$ m and the 24×24 cell centers of the unit square. I compared each of the four analytic Jacobian entries to a central difference of $q+(W-B_y)D$ at ±10⁻⁵ m. Across 3,456 points and 13,824 entries the largest absolute disagreement was **2.67×10⁻⁹ or less**, with determinant range [.30366,1.97101]. This checks signs and the varying-height term. It does not test half-float reconstruction or solver convergence at folds.

The two-boundary CDF integrated axis-aligned strips .20, .50 and 1.25 px wide translated through eight 1/8 px phases. Summed width over nine pixels differed by at most **5.56×10⁻¹⁷ px** across the 24 cases. Curved masks, occlusion and blending still need the image tests below.

### 6.4 Reproducible native evidence

I measured the archived 1280×720 PNGs in CPU memory. For each native 220×220 window $[c_x-110,c_x+110)\times[c_y-110,c_y+110)$ use **encoded** $Y'=(.2126R+.7152G+.0722B)/255$. Count pixels for which $\max(Y'_c-\max_8Y',\min_8Y'-Y'_c)>.10$. Use the eight neighbors in the full frame. This detects both bright and dark isolated extrema. It can also count deliberate highlights, so treat it as a warning measure and preserve the foliage mask and reference comparison.

| Frame | Canopy center (x,y) | Isolated extrema | Mean Y′ | Other native centers and counts |
|---|---|---:|---:|---|
| `ravine_loft_cam0.png` | (630,112) | 454 | .5662 | sand (995,555) 22, fall (626,369) 78 |
| `ravine_loft_cam2.png` | (614,111) | 141 | .5876 | right bank (824,606) 4, left bank (451,608) 40, impact (609,452) 55 |
| `ns_v7_cam0.png` | (661,112) | 76 | .2562 | warm pebble reach (793,609) 49, log (459,360) 27 |
| `ns_v7_cam2.png` | (498,111) | 51 | .2938 | check the continuous grade and both spill lips |

For future plates crop the **native** frame first and enlarge 220→512 with nearest-neighbor for pixel inspection. Compute every statistic before enlargement. Keep pixel comparisons lossless. Do not measure the side-by-side thumbnails. Include cam=1 for both sites, plus a bright-sky vine close-up. Hold the exposure and physical light fixed for the isolated comparisons.

### 6.5 Gates for the orchestrator, in order

1. **Structural.** Inspect the combined change for zero Rust changes. Run the authored hole-forbidding WGSL and offline Loft checks on both roots, including imported modules. Require all passes `det: true`, 0 B workgroup storage, no unresolved placeholders and zero screen derivative builtins. Verify source order and blend targets. Equal inputs must give identical repeated RGBA hashes, including an A→B→A camera or animation seek.
2. **Contact.** Disable AO and moss. Inspect side and top cuts through all 72/96 stone centers. Every retained small stone has support below and a visible cap above the bed, centerline burial 50–62% before the raised rim, zero daylight gaps. With AO alone verify no ring at an empty location. For a flat test shelf sample h=0⁺,.09,.18,.265,.35 m and expect linear diffuse multipliers .42,.42,.42,.71,1. At fixed grain coat roughness stays in [.06,.12] through .18 m. Move a wake and compare the mesh crossing to wet height to <1 mm using identical node interpolation. Check moss silhouette and projected litter with both pigment and tuft draws separately muted.
3. **Bed and light.** Section a seeded sphere through slopes 0°,45°,75°,89°,90° and measure in world tangent metres. Require unit radius ratio within 1% sampling tolerance. Inspect R cam=2 with flat water, then lift only, then residual distortion. Check the flat drift values and the sinusoidal determinant in section 3.6. Compare the analytic Jacobian against centered finite differences of the same reconstructed map at fixed receiver Y. Expect relative error <1% away from ill-conditioned folds. Tilt a receiver through 90°, block the entry and then the submerged segment. A moving bright band must follow the surface and remain continuous across bed and stone until actually shadowed.
4. **Reflection and fall.** Visualize hit kind, step count, residual, confidence, range, emitter ID and fallback separately. Inspect the arch and cliff in R, trunks and flame in N, the frame border and a foreground occluder. The actual flame and fall must disappear from the water when disabled. Freeze waves and move only the birth pattern. Track the same bright gap down the curtain and in its reflection. For the R center launch expect the first mean-plane landing .9834 s later. Isolate one clear-water impact and one under foam. Check packet expansion, damping, signed cavity and delayed jet. Ensure the ring, collar and spray start at touchdown with no clock reset.
5. **Silhouette.** Against flat sky, translate .20, .50 and 1.25 px wide stems, a diagonal vine knot and needle comb by 1/8 px steps. Integrated strip width must agree within .01 px on straight sections, with no isolated full-bright/full-dark flips. Compare the proposed solve to a fixed high-resolution area reference on the same geometry. Target ≤2 percentage points mean alpha error per canopy crop and ≥80% fewer isolated extrema than the same-geometry binary control, while retaining resolved >2 px silhouette widths within .5 px. An opaque blob or blurred sky fails even at zero extrema. Use R6 counts as historical context only where the new canopy geometry differs. Check stills and a short sequence through wind, impact and camera changes.
6. **Cost and appearance.** Only the orchestrator runs Metal work. Record Apple M4, 1280×720, f32, det-only, overrides, pass list, warm-up, measured frame count, p50/p95 and contention status on the combined revision. Use clean exclusive timings with `contended=false`. Match the 45-frame receipt, then extend the worst view for a tail check. Include both sites, cams 0/1/2 and animated inputs. Require AA delta ≤1.50 ms and whole-frame p95 ≤16.0 ms, aiming for 14 ms. Submit native crops and full frames for independent rescoring against 7.8–8.5+. A missing timing, failed hash, hidden flare, remaining cut edge or blurred vine stays open regardless of the predicted score.

**Handoff priority.** Establish triangle contact and the scalar field first. Then verify a flat surface, single wave and single impact before enabling the full pool. Stabilize the canopy support and coverage on the same geometry used for timing. The highest remaining implementation risks are R's terrain time, previously collapsed cards becoming expensive when opened, and single-layer visibility at occlusions. Each has a separate diagnostic above.

## 7. Combined build handoff

The [master execution blueprint](04_master_epoch2_4_execution_blueprint.md) section 3 introduces a new common graph, grid and range convention. **Use that graph for the combined build with the amendments here.** Sections 3.3 and 5.4 above explain the isolated R6 migration and its controls. Do not allocate both layouts. The master proposal's 8+2 range tests and five-tap finish alone fall short of the requested 12–16 march and fractional silhouette coverage. Preserve those two requirements at integration.

| Contract | Combined implementation |
|---|---|
| Names and ownership | Fit the bank, reconstruction and caustic math into `materials/river_interface.wgsl` with CW. Use `render/shore_resolve.wgsl` for the march and coverage primitives and pass the filtered GF cut tuple once. Do not duplicate the material bake or root chart. Budget the master lane's 220 shared unique-line increase inside the ≤400 net per-site planning allowance. Count transitive dependencies. |
| Support | Use `Rest` grid corners and the final site's finer nonuniform floor. Invert its actual row knots for barycentrics. Preserve signed distance and the near-ring profile. In a ≤4 cm contact patch concentrate the local floor vertices at the rim instead of submitting a second annulus if they resolve the rim. Roots use the same host and mean water datum as [the foliage study](01_foliage_moss_bark_silhouette_blueprint.md). Only film and instantaneous submersion use live wave displacement. Use [the material bake](02_canopy_gi_and_material_bake_blueprint.md) for sediment moments. Disable XZ clast color and relief on slopes and evaluate the 3D pebble field there. |
| Waves | Use the common 256×512 `Wave` at .05 m from (−6.35,−19) with the master even-node .10 m triangles. Use Δ=.05 for the analytic basis and **π/.05=62.83 rad/m** as the optical grid cutoff, π/.10 for geometry. Use the same low-pass node read in `ri_level` and VS, with optical residual only in shading. Carry grade, foam and wake by the declared Wave contract. For precision store the red channel relative to the known row mean and restore it in f32 in **every** read, including the even-node height. Define the young channel as `young/max(cover,ε)`. If wake excess occupies alpha, evaluate air from the same impact kernel during field generation and use it there for ring suppression. |
| Sun | `ri_caustic` must provide entry XZ and focused gain together. Return a vector or a private record with the refracted direction and path, avoiding a second solve for PCF and flank incidence. Use the normalized K in section 3.6. Flat gain is exactly 1 instead of the ~.992 raw regularizer at .5 m. |
| Range and reflected objects | `ColorHdr as Opaque` carries linear RGB and physical radial range, zero for sky. It serves the same role as the two R6 color/depth pairs. Bind `DepthBuf` as a read-only depth input in water for the actual projected visibility test if available in the linked draw. Convert radial range to view z using `dot(ray,forward)` at **each** tap. A lifted underwater vertex has an apparent raster depth different from physical range. For a lifted hit recover horizontal radius from the apparent ray and DepthBuf, then $Y=eye_y-\sqrt{\max(0,range^2-r_{xz}^2)}$. If only the range texture is bound, keep unlifted geometry and use the full refracted ray for that path. Keep `sr_hit` at 12+4, w=positive travel or zero for a miss, with the same solid-hit and edge tests. Use a single depth source per probe. `DepthBuf` supplies the projected bracket, `Opaque.a` the physical range and final rejection. |
| Fall | Use the master's later transparent draw and `FlowZ`. Remove both crop targets (3 MiB relative to section 3.3). In the pool, intersect the reflected ray with the **same** ballistic surface that draw evaluates. After a strip-bounds test solve $P(x,\tau,t)-O-sR=0$ with columns $(P_x,P_\tau,-R)$, seeded by the mean sheet plane. Use two bounded corrections inside the strip. Use the resulting cell to test the actual two triangles and adjoining filament segments, barycentrically recover birth/UV, reject behind the nearest solid and evaluate the same lit radiance/opacity. Misses use the site environment. Thus on-screen opaque hits remain real SSR and the moving transparent subject remains available before its draw. If the master lowers the R lip to 3.14 m, recompute the same 1.25 m throw with τ=.77898 s, forward speed 1.60466 m/s and impact speed 7.85181 m/s. The .9834 s check belongs to the R6 lip only. |
| AA | Split boughs and vines out of the master opaque leaf draw, retaining the full shadow draw. With its section 3.5 counts that gives **215,712 opaque + 50,688 thin vertices R**, **121,056 + 28,800 N**. Insert a color-only draw **after** the wet draws, reading Roots, Opaque, FlowZ and leaf lighting and loading `WaterLayer` with `blend: alpha`. Never sample that attachment in this draw. Submit far-to-near in stable depth buckets per camera and test each leaf against opaque range and nearest wet depth. Output straight filtered radiance and fractional a. Hardware stores premultiplied-over, $C'=aL+(1-a)C,\ A'=a+(1-a)A$. Finish uses $C'+(1-A')Opaque.rgb$. For FlowZ=1 use opaque/sky distance, even when leaf alpha is positive. This removes the separate Thin target (7.03125 MiB) and its clear. The tradeoff is approximate ordering at intersecting cards and thin mist distances. Keep section 5's exact footprint and subpixel integration and check moving overlaps. For the R6 per-site control the 2048² shadow footprint applies. In the new graph use the refitted spans divided by 1792. Restrict `sr_aa` to resolved opaque edges. |

**Combined resource delta.** Keep the master graph's Wave, Rest, Roots, FlowZ and WaterLayer. For a conservative unaliased impulse implementation, charge a 192×384 RGBA32F basis, a 288×384 RGBA16F response (scale small heights by a fixed power of two before storage and invert on read, check half precision), and up to 128×64 RGBA32F static contact metadata. Two texels per tile hold eight exactly representable 16-bit mask words, leaving space for 128 six-texel shape records. Generate provisional shapes and bounds before the scooped Rest draw. Derive final seating from the same three scooped nodes for both Rest and contact readers. Generate active event records from time and fixed source IDs in the affected reach, with no static atlas clock dependency. These three additions total **2,195,456 bytes** including startup scratch. They bring the master's 72.023449 MiB image ledger to **74.117199 MiB**, leaving .882801 MiB to its 75 MiB planning bound before accounting for driver and buffer costs. Use sampled and write-only views in separate passes, with reflected declarations added after existing bindings. Charge the two impulse preparation dispatches separately at load. Verify actual residency.

**Combined timing and gate.** Check 10,000 deterministic XZ points against the actual half-rounded triangle reconstruction, requiring ≤.1 mm difference from the level query and reporting optical-versus-mesh residual separately. Charge the analytic reflected-sheet candidate to water (within the master's 1.65/1.25 ms R/N allocation), the split draw to botany, and the residual opaque filter to finish. Keep the ≤1.50 ms measured incremental AA gate across all affected passes. No second AA allowance is available. Preserve the wet-strip profile, Jacobian, native crops, impulse checks, moving reflection and silhouette tests in section 6. Keep the original measurements labeled R6 when geometry, framing or the lip moves.
