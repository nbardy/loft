[Ravine guide](README.md) · [Camera and film](camera.md)

# Light under the canopy

Look at the shaded bank in [Approach](figures/approach.webp). The useful clues are the change in colour as a face turns towards the river, the small shadows inside broad sun patches and the pale air visible through gaps in the foliage. Follow each to a different measurement.

| Visible cue | What the renderer asks | Where to start |
| --- | --- | --- |
| Blue above, coloured light below | Which directions reach sky, and what colour came back from solid surfaces? | [1. Canopy](#1-canopy) |
| Leaf shadows crossing a lit rock | How far is the blocker from this receiver? | [2. Shadows](#2-shadows) |
| Glints on the darker side of a blade | What bright shapes can this surface reflect or transmit? | [3. Surfaces](#3-surfaces) |
| A shaft ends behind a leaf | How much scattered light is in front of this particular hit? | [4. Air](#4-air) |

World positions are in metres, +Y is up, Y = 0 is the nominal pool. Directions point **from** the surface towards the viewer or source. RGB values are scene-linear relative intensities. Here `S(a,b,x)` denotes the cubic smooth ramp between a and b, including descending ramps. `sat` clamps to [0,1]. See [M20 · coordinates and ramp, 27–44](../../out/studies/ravine-20261228/index.html#20-27).

## 1. Canopy

### 1.1 Pay for the long paths at startup

The [98-frame trace](../../out/studies/ravine-20261228/flight.json) records nine M6 dispatches in frame 0 only. `inject`, three `mergeCells` levels, `returnLight`, three more merges and `gather` build a field with 1,914,880 sites. Each full dispatch has 20 × 22 × 68 groups of 4³ lanes. The 80 × 88 × 272 grid has 0.2 m cells and covers (−8, −4, −30) to (8, 13.6, 24.4). A 480 × 88 × 272 RGBA16F output holds six slabs along X, 87.66 MiB of texels before allocation overhead. `probeUV` clamps X to the first and last cell centres before dividing by six so filtering cannot cross the slab boundary. [M6 · inject, 77–104](../../out/studies/ravine-20261228/index.html#6-77) and [M20 · probeUV, 125–128](../../out/studies/ravine-20261228/index.html#20-125).

#### 1.1.1 Direct light entering the grid

The input supplies colour and opacity α. Opposite opacity differences, negative neighbour minus positive neighbour, point out of dense matter. The product `W = S(.39,.93,|gradient|) S(.34,.89,α)` estimates how much this cell resembles a wall. Its normal moves the shadow receiver outward by 94W mm. Each of the sun and overhead maps gets 12 golden-angle samples over a roughly 102 mm radius. The comparison smooths stored depth minus receiver depth between −.0025 and −.00024. [M6 · normal and shadow, 55–76](../../out/studies/ravine-20261228/index.html#6-55).

* Solar RGB (4.14, 3.74, 2.79) scales by visibility and an incidence factor interpolated from .44 for diffuse foliage to `.093 + .88 max(0,n·l)` for walls. Overhead RGB (.107, .135, .16) has its own visibility.
* A warm, upward-facing cell near the water gets a second sun test 189 mm out and an additive sand return (1.14, .939, .657). The height envelope rises from −.20 to .10 m and falls from .13 to .61 m. The warmth test uses red minus blue between .03 and .09.
* The resulting radiance takes a depth factor `exp(min(y,0) × (.71,.28,.40))`. At 1 m below the pool about 49%, 76% and 67% survive respectively. RGB is then multiplied by α.

#### 1.1.2 The waterfall illuminates the bank even in a static field

[M6 · whitewater, 25–53](../../out/studies/ravine-20261228/index.html#6-25) supplies a time average in the remaining fraction `1−α`. Invert the drop trajectory to find age `(√(.0441 + 19.62 drop) − .21)/9.81` seconds. Normalized flight age u interpolates the axis from brink to impact. Width is `(.422 − .127u + .063u²) × lipWidth`. Thickness grows near the lip where downward speed is small. A Gaussian cross section peaks at .424 coverage. A second lobe peaks at .497 around the rebound, extending .635 m below its centre and .205 m above. The combined opacity is `jet + foam(1−jet)`. Blue-weighted emission in this approximation represents scattered light. Individual moving droplets cannot change this bake.

### 1.2 Let coarse samples retain occlusion

[M6 · traverse and mergeCells, 107–128](../../out/studies/ravine-20261228/index.html#6-107) average both traversal orders of a pair. For premultiplied RGBA vectors A and B this gives `A(1−αB/2) + B(1−αA/2)`. The alpha component equals `1−(1−αA)(1−αB)`. Average all twelve parallel pairs across the three axes of a 2³ block. **Check** two half-opaque cells transmit .25, so the parent opacity is .75. Arithmetic averaging of opacity would give .5 and leak light through a stack.

[M6 · follow and spiral, 135–170](../../out/studies/ravine-20261228/index.html#6-135) march in cell units. Starting at .46, each interval has length `clamp(spread × (start + .5), 1, 8)`. Read its midpoint at LOD `log₂(length)`, add premultiplied RGB times remaining transmission T, then multiply T by `1−α`. Record near transmission after the fifth sample or at an earlier top exit. Stop after 24 steps, above the grid or below .008 transmission. Only the top exit is explicit. The step range corresponds to the four captured levels. A cell hash rotates the equal-area spherical spiral and jitters its vertical strata, avoiding a repeating grid of missed leaves.

#### 1.2.1 One return to the reflecting boundaries

[M6 · returnLight, 172–205](../../out/studies/ravine-20261228/index.html#6-172) skips cells with α below .002 and dense interiors with α above .996 and gradient magnitude below .026. It shifts the origin .624W cells outward and tries 32 directions at spread .312. The weight changes from .926 for unresolved foliage to `4 max(0,n·d)` for a wall. The latter averages to one over a uniformly sampled sphere. Directions below .002 weight are skipped.

Accumulate received colour and a separate sky term weighted by `T max(0,.68dᵧ + .32)`. Tint that term (.54, .63, .711) and attenuate below water with coefficients (.91, .39, .51) per metre. Multiply the sum by reflectance and α/32, add to the direct field and preserve direct opacity. The second merge chain prepares this result for gathering. There is one explicit return pass and no convergence loop.

### 1.3 Store the opening independently of the reflected colour

[M6 · gather, 207–257](../../out/studies/ravine-20261228/index.html#6-207) tries 72 directions per non-solid cell at spread .201. Let angle brackets mean the average over all 72. L is collected RGB from the full sphere. V is final transmission for upward rays and zero elsewhere. Define `M = ⟨V⟩`, `D = ⟨Vd⟩/max(M,.0001/72)`, `O = 4⟨Vdᵧ⟩` and `N = 4⟨Tnear max(0,dᵧ)⟩`.

| Slab | RGB | Alpha |
| --- | --- | --- |
| 0 | `5.91⟨L⟩` | `.6O + .4N` |
| 1 | `.5 + .5D` | O |
| 2, 3, 4 | `5.91⟨Ldᵢ⟩` for X, Y, Z | `2⟨Vdᵢdⱼ⟩` for XY, XZ, YZ respectively |
| 5 | `⟨V(d_x²,d_y²,d_z²)⟩` | M |

At α above .996, the shader stores .19 of local RGB in slab 0, a neutral encoded direction and zero visibility and moments. The six symmetric second moments have trace M since d has unit length. This accounts for **nine independent sky coefficients** including the scalar and three first moments.

#### 1.3.1 Turn a normal under the same sky

[M20 · ambient, 1185–1208](../../out/studies/ravine-20261228/index.html#20-1185) reads the slabs 204 mm along the shading normal. Call the second moment matrix Q. The stored doubled off-diagonal terms enter once each.

- The cosine estimate is `I = M(.375 + 2n·D) + 1.875 nᵀQn`. Visibility becomes `max(.068M,I)/(1 + .86 max(0,I))`. The floor limits ringing and the denominator compresses bright openings.
- **Check** for an unobstructed upper hemisphere in the continuous limit, M = .5, D = (0,.5,0), Q = identity/6. I is 1 facing up, .5 sideways and 0 downwards. The shaped values are about .538, .350 and .034. A scalar overhead reading would give the same result on all three faces.
- Recover `N = sat(2.5 × (slab0.a − .6O))`. A leaf under a large local gap with a closed canopy beyond it can still receive diffuse light. [M20 · angular, 1095–1104](../../out/studies/ravine-20261228/index.html#20-1095) separately maps O to aperture `sat(1.18√O)` and scales D by `.401 + .414 aperture`.

The cool opening contributes (2.95, 3.61, 4.17) times visibility and a patterned multiplier. Additional terms use near visibility, the inclined clearing centred at XZ (.37, 9.4) and the four-tap overhead map. For the RGB moments B₀ through B₃, bounce is the componentwise maximum of `.116B₀` and `B₀ + 1.79(n_x B₁+n_y B₂+n_z B₃)`. Understory fill warms it with gain `1.31 + (.876,.613,.671) fill`. Sky receives a separate height gain. These are authored intensities. The directional measurements support multiple lighting decisions without requiring the indirect light to be neutral. [M20 · ambient, 1209–1221](../../out/studies/ravine-20261228/index.html#20-1209).

## 2. Shadows

### 2.1 Separate nearby contacts from canopy penumbrae

The trace shows two 4096² solar depth allocations, a 1792² × 7 sky depth array and draws of both shadow pipelines in every frame. It does not establish that all layers refresh every frame. In mode 2, [M20 · shadow and shadowLeaves, 970–984](../../out/studies/ravine-20261228/index.html#20-970) apply branch or blade movement and the same underwater solar correction used by receivers.

[M20 · sunDisk, 59–124](../../out/studies/ravine-20261228/index.html#20-59) uses one bound solar map for both distance bands. The following numbers describe land.

1. Move 11 mm along the normal. Subtract .000067 in map depth. Test four rotated offsets at radius 5.35 mm, both at receiver depth z and at `z − 1.42/63`. Contact is one minus the difference between average visibility at the shallower depth and at z. An occluder in that interval shadows the contact. A higher occluder blocks both comparisons and leaves contact intact. Skip the remaining work for contact below .0001.
2. Eight spiral positions within 39.1 mm get three depth comparisons each, at the split and 3.63 and 8.51 m farther towards the sun. Differences assign fractional blocker counts to representative distances 1.81, 6.14 and 11.38 m. A prior of .72 samples at 7.1 m stabilizes sparse estimates.
3. Multiply estimated distance plus 1.42 m by .00465 and convert into UV using 32 and 56 m spans. Average 28 spiral comparisons at the split depth and multiply by contact. The pattern stays fixed in light space. With only the prior the filter radius is 39.6 mm. The full route issues 8 + 24 + 28 = **60 comparison calls**, before any hardware filtering.

`sunVisibility` uses one comparison for cheaper paths. `skyLight` averages four comparisons in layer 0 with a .001 bias. [M20 · skyLight, 129–137](../../out/studies/ravine-20261228/index.html#20-129).

### 2.2 Give reflected patches their own shadows

[M20 · shaftLight and windowLight, 1108–1177](../../out/studies/ravine-20261228/index.html#20-1108) treat illuminated air and sand as six localized sources. Each has a position, strength, projection and depth layer `id + 1`. A position selects main source 0 or 1 by Z sign, overridden by 2 within 3.36 m of Z = −1.07. Footprints near beach, sand and west bank admit sources 3, 4 and 5. The western terrace can receive both 4 and 5. Outside |Z| = 18.2 m or below −.93 m the combined term vanishes.

Receiver offset is 17 mm towards the source-facing side. Each projected aperture has an elliptical mask, a height or beach mask and distance gain `S(13.31,6.17,d) S(.43,3.98,d)/(.41 + .0132d²)`. Below .003 energy skip filtering. Otherwise 22 spiral comparisons estimate visibility. Sand sources first read eight depths to widen the disk with separation. Combine directions by normalizing the energy-weighted vector sum and retain total energy. Opposing bright sources can lose their distinct highlights in this reduction.

## 3. Surfaces

### 3.1 Rocks respond at three scales

[M20 · terrain to geology, 2055–2092](../../out/studies/ravine-20261228/index.html#20-2055) defers expensive rock evaluation until visibility is known. Material code zero passes forward-shaded leaves and sky through. Other pixels recover material, normal, contact or runoff from excess normal length, height and rest position.

* **Grain shadows.** [M20 · rockHorizon, 1369–1391](../../out/studies/ravine-20261228/index.html#20-1369) samples four tangent directions at .369 radius with .172 radius lift. Diffuse transmission bottoms out at `1−4×.071 = .716`. Nine more steps towards the sun measure maximum excess height above the ray and can remove up to .821 of the beam. [M20 · application, 1930–1936](../../out/studies/ravine-20261228/index.html#20-1930).
* **Direct and rough light.** [M20 · specular, 1222–1228](../../out/studies/ravine-20261228/index.html#20-1222) uses a GGX-shaped lobe. For half vector H, set `D = 1 + max(0,n·H)²(r⁴−1)`, `F = .026 + .974(1−sat(H·v))⁵`. The result is `min(1.7, Fr⁴/(4D² max(.15,n·v)))`. At normal incidence r = .5 gives .104 and r = .2 hits the cap. The window term floors r at .41. Moss suppresses solar gloss by up to 89%. This bounded fit omits a full masking model.
* **Combining terms.** [M20 · shadeRock, 1960–2008](../../out/studies/ravine-20261228/index.html#20-1960) uses the geometric normal for the solar test and the relief normal for incidence. Diffuse uses a blend of AO² and AO. Sun plus window returns retain `.36 + .64 AO` and the solar term alone also takes local grain visibility. Reflection powers 5 and 23 describe broad and narrow parts of the opening. A separate power 17 picks up the water-facing sky.

On weeping rock, moving ripple slopes bend a smoother film normal. [M20 · wetWall, 1396–1415](../../out/studies/ravine-20261228/index.html#20-1396) approximates the waterfall as a luminous curved strip. For reflected distance t, width w and perpendicular miss b, the response is `w exp(−b²/C)/√C` where `C = (roughness × t)² + w²`. Increasing roughness spreads the image and lowers its peak. Flow reduces roughness from .218 towards .067 while dimming the substrate up to 44.6%. [M20 · drainage, 2009–2030](../../out/studies/ravine-20261228/index.html#20-2009).

### 3.2 A blade has two illuminated faces

[M20 · leafColor, 2478–2516](../../out/studies/ravine-20261228/index.html#20-2478) orients the shading normal towards the observer and the shadow offset towards the light. Waxy blades query ambient on both sides. Their transmitted fraction includes `max(.061,.86−.36 thickness)` times absorption. A front cosine and an opposite cosine plus `sat(−v·l)⁵` distinguish reflection from forward-lit tissue. The window source has a matching two-sided response with power 6. [M20 · leaf assembly, 2547–2586](../../out/studies/ravine-20261228/index.html#20-2547).

The long sky gap produces a narrow reflected band, amplified by moisture and drops. Palm, bamboo and fern also sample three opening directions spaced 4.68 m along Z. In [M20 · cuticle, 2109–2125](../../out/studies/ravine-20261228/index.html#20-2109), half-vector slopes along and across the fibre scale by 4.46 and 1.734 in a Gaussian. This makes the cross-fibre response about 2.57 times wider. [M20 · moss, 2786–2828](../../out/studies/ravine-20261228/index.html#20-2786) instead combines shoot axis and normal, a fourth-power rim and stronger diffuse gain on shaded tips.

## 4. Air

### 4.1 Sky and broad depth cues

[M20 · daylight, 138–169](../../out/studies/ravine-20261228/index.html#20-138) limits the elevation denominator to .052. Relative sky extinction uses (.095, .228, .491) divided by that elevation. A forward peak `.0059/(1.72−1.687μ)^1.5` uses the view–sun cosine μ. Eight wind-shifted cloud samples each look .062 along the height-normalized solar direction for self-shadow. Opacity is `1−exp(−.72 density)`. Only residual transmission shows the sky and solar disc, whose core gains 60 across cosine .999978–.999993.

[M20 · haze, 175–180](../../out/studies/ravine-20261228/index.html#20-175) mixes shaded rock and exposed foliage towards (.227,.319,.361). Optical depth is `(.23+.77 S(.43,6.71,y)) × (.00051t + .000198 max(t−9,0)² + .00049 max(z−7,0)²)` for eye range t. This favours high and distant faces. It is applied in selected materials before the separate air integration.

### 4.2 Beams occupy space

[M23 · volume, 1536–1557](../../out/studies/ravine-20261228/index.html#23-1536) stops at the first solid, interface or 42 m. The air branch interleaves 48 samples with a screen hash plus .618034 times frame number. Projecting each position onto Y = 0 along the solar direction anchors shafts to the scene. Elliptical openings near XZ (1.914, −14.141) and (1.144, 14.111), narrower side lobes, humidity and the live sun map shape their brightness. Over the boulder train a spray term depends on `sat(.23 × flow speed + agitation)`. [M23 · shaft placement, 1579–1653](../../out/studies/ravine-20261228/index.html#23-1579).

For interval length scaled by wisps a, incremental optical depth b and accumulated depth τ, the scatter weight is `a exp(−τ−b/2)(1+b²/24)`. The factor in parentheses approximates the midpoint correction `sinh(b/2)/(b/2)`. Add the scatter **before** advancing τ. Save optical depth and green-radiance-weighted mean and second moment of fractional distance. [M23 · integration, 1654–1669](../../out/studies/ravine-20261228/index.html#23-1654).

### 4.3 Keep foreground edges clean

[M23 · ambientOcclusion, 1670–1688](../../out/studies/ravine-20261228/index.html#23-1670) estimates a normal from shorter neighbour differences. Nine rotating depth samples within `min(.52,.085t)` m give attenuation `exp(−.381 × occlusion)`. [continuous, 2375–2390](../../out/studies/ravine-20261228/index.html#23-2375) applies it to the scene when the pool is not foremost and t is under 48 m.

[M23 · aerialPerspective and composite, 2502–2553](../../out/studies/ravine-20261228/index.html#23-2502) filter a 3 × 3 beam neighbourhood after spray has modified the range. Weight falls as `exp(−1.064 pixelDistance²)/(1+gap²)` with depth difference normalized by `.074 + .096t`. For a narrow beam, estimate how much lies before the hit with a normalized tanh cumulative curve, slope .807, centred on its saved mean and scaled by standard deviation floored at .03. From spread .195 to .281 blend towards the geometric path fraction. Apply this amount to both beam radiance and optical depth before averaging. The two moments can localize a single bright shaft well. Two separated shafts along one ray may collapse into a broad estimate.
