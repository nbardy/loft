[Ravine guide](README.md) · [Materials](materials.md) · [Vegetation](vegetation.md) · [Light](light.md)

# A cliff, a stone and a wet edge

The most revealing part of [the opening view](figures/approach.webp) is the short stretch on the right where the bank turns towards the waterfall. A large overhang makes a dark opening. The ledge beneath it is rounded and green. A strip of sunlit sand catches several dark stones and runs down into transparent water. A screen-space outline, a mineral seam and a damp mark can all make a dark line here. Each has a different cause and should behave differently as the eye moves.

## 1. Where shape lives

### 1.1 Five levels of relief

| Level | What survives a change of view? | Mechanism visible in the capture |
|---|---|---|
| Ravine, arch, bank | A new line of sight opens under the arch. The far wall can disappear behind a near one. | Submitted geometry, depth and separate shadow and reflected views. The original meshing algorithm is unknown. |
| Cobbles, roots, trunks | Separate pieces project past the bank and meet it at a contact. | Vertex position, normal, class and object-specific attributes. Some geometry bends. |
| Projecting growth | The moss crest and individual stems interrupt the silhouette. | Additional shoot and botany draws, [vegetation](vegetation.md). |
| Gravel and eroded crust | Marks slide past one another inside the rasterized face. One grain can hide the next. | Two bounded height searches, one planar and one in a 3D field. They leave the triangle outline in place. |
| Pores, aggregate, wet film | Highlights, cavity shade and pigment change on a fixed projected surface. | Filtered slope fields, local horizon tests and a second film normal. |

These distinctions set limits on what can be learned from WGSL. The archive contains vertex transformations and a large volume of buffer allocations. It does not expose the original authoring rules for the jaw of the overhang, the distribution of boulder sizes or the location of every tree.

### 1.2 Carry more than a material ID

[M20 solid, lines 1001–1029](../../out/studies/ravine-20261228/index.html#20-1001) decodes `round(255 tint.a)`. The same few channels have different meanings by class.

| Input | Information preserved for shading |
|---|---|
| 0, limestone | Red times blue combines shelter and contact. Green carries moisture. UV.x becomes spray supply. The code fraction is .468 times the joint attribute from normal.w. |
| 9, cobbles | UV.x rides in the material fraction. Recover a bedding key with `round(128 fract(mat))`. Several stones can share an orientation key. |
| 4, timber | UV and a radial component survive. The fraction carries a per-piece variation capped at .94. |
| 7, growing axis | Ring angle becomes a 2D unit vector, with reduced coherence for a flagged vertex. Axial distance and the normal's spare component survive separately. |
| 10, wound | UV remaps to [−1,1]². Red modulates the exposed wood. A squared width attribute travels with the code remapped to 8. |

[Terrain, opening and geology, lines 2064–2092](../../out/studies/ravine-20261228/index.html#20-2064). After interpolation, eligible classes store `normalize(n)(1+aux.y)`. Shading recovers `sat(length(nStored)−1)` and renormalizes the direction. The extra scalar can mean sky loss on a pebble, runoff on a cliff or wound width. A long bark coordinate wraps before half-float storage. The material code is offset by one so the sky can carry zero. Other channels carry true height, previous position and displacement.

A submerged vertex seen from air can be projected at an apparent height. [projectPoint](../../out/studies/ravine-20261228/index.html#20-992) uses a factor `.75019 h / √(h²+.43722 l²)` before spatial and height fades, where h is eye height and l the horizontal air leg. At normal incidence the factor approaches .75019. In geology, when eye Y > .041, stored height < 0 and unprojected Z < 10, true Y replaces the apparent Y. This keeps the wetness and geology at the bed's actual level. Subtract the surface shift to sample bark and attached growth at rest. Light is evaluated at the current position.

## 2. How a texture occupies a face

### 2.1 Pick a physical footprint before adding grain

[M20 axes, footprint and biplanar, lines 1239–1280](../../out/studies/ravine-20261228/index.html#20-1239). Let z be absolute clip W, H the image height, ν the absolute view cosine and s the sampling frequency. The shader estimates

```text
radius = 1.1547 z / H                  × 2.44 when g.light.w == 1
oblique = max(.11, ν)^(−.38)
L = log₂(max(.001,1024 radius oblique)) − .66 + log₂(s)
```

For an ordinary front-facing sample at z = 3 and H = 540, radius ≈ .00642 world units. With s = 1 the level is about 2.06. Doubling distance adds one mip. Moving to the obliquity cap adds about 1.21. The negative bias keeps a little extra definition. The caller passes the transformed position and the scale separately, so a nonuniform mapping has a representative footprint.

### 2.2 Blend the two useful projections

Raise the components of the unit normal to the fourth power. Subtract their minimum from each. Drop the smallest axis and normalize the other two weights using a denominator floor of 10⁻⁶. The X, Y and Z projections read ZY, XZ and XY. At `n=(.8,.6,0)` the weights are .4096 and .1296 before normalization, about 76% and 24% afterwards. As the two least useful axes cross, the departing one fades to zero. The exact three-way tie is degenerate and follows the code's axis selection and denominator floor.

The slope reader unpacks two components relative to .5, lifts them into the relevant 3D axes and applies the same blend. At the end, `n = normalize(n₀ − (g − n₀(n₀·g)))`. Removing the gradient parallel to the geometric normal leaves the part that can tilt the face.

### 2.3 Group multiple scales into one substrate

[substrate, lines 1420–1431](../../out/studies/ravine-20261228/index.html#20-1420) starts with a shear, `q=(x+.30z, y+.135x−.087z, z−.16x)`. Weather uses page 0 at .163q, coarse rock page 1 at q times (.323,.63,.334), ridges page 1 at 1.14q. Moss structure uses page 2 at 1.55p and breakup page 0 at 3.86p. The vertical compression of the broad pattern creates a bedding preference. Varying coordinates and which channels matter lets the same [library](materials.md) give different results at successive scales.

## 3. Give different forms different histories

### 3.1 The cliff has exposed, stained and protected areas

[M20 lines 1569–1636](../../out/studies/ravine-20261228/index.html#20-1569). A seam repeats at 2.35 cycles per unit of perturbed q.y. The shader builds a mineral face in stages.

1. **Base.** Patina mixes two weather fields 65/35. It moves colour between dark warm grey (.059,.056,.049) and pale brown (.323,.291,.222). Iron varies the relative warmth. A mixture k of coarse value, ridge value and flakes enters as `.1+4.24 k²`. Dark pockets and bright lips separate even under common illumination.
2. **Chalk and veins.** A pale mineral weight is `.19 chalk + .223 crystals + .317 deposition.a`. Limestone cavity shade and relief affect this pale mixture too. The deposit still has small holes.
3. **Runoff and exposure.** Another inclined coordinate uses `y+.177z−.133x`. Two 3D carbonate samples and a fractured crust tile identify porosity. The joint band `R(.079,.30,fault) R(.72,.331,fault)` peaks between the interior and undamaged face. On a damp edge this favours a brown stain. On a dry projecting edge it can favour pale salts.
4. **Colonization.** A patch gate at .634–.681 of a colony signal introduces flat lichen. A shared habitat function admits thicker moss. A view-dependent tangential offset `.027 (micro.r−.51)(v−n₀(n₀·v))` shifts the fine bed beneath the shoots. The mineral slope mixture drops its groove and limestone terms as fuzz grows stronger. This changes the response to grazing light as well as hue.

### 3.2 A loose stone has its own bedding

[M20 lines 1502–1568](../../out/studies/ravine-20261228/index.html#20-1502). Three hashes of the bedding key define a plane normal. Cross it with (.33,1,−.18), normalize, and take a second cross product to complete a basis. Transform p by the transposed basis. Three cuts through the carbonate volume use scales `1.747+.894 key.b`, `4.741` and `18.7+12.84 key.b`. The mip offset of −3 on the scale-adjusted samples accounts for 128 versus 1024 texels per axis.

A plane phase at `4.38+5.73 key.g` cycles per unit gets perturbed by slab, crust and aggregate. A thin vein appears near half phase. Labile material controls abrasion and iron-rich colour. Fracture gradients turn back into world space through the same basis. **One cobble can have a continuous seam that ends at its own rim.** Nearby pieces can carry a different mineral direction. A separate region on the sheltered side, gated by X, Z and depth, admits olive deposits. Part of the specificity of the scene comes from such local art direction.

### 3.3 The bank sorts and retains material

[M20 lines 1637–1719](../../out/studies/ravine-20261228/index.html#20-1637). A rippled bar has phase `45x+5z+17 weather.r+6 ridges.g`. It contributes only 5% to the sorting field. Quartz, grain darkness and coarse fragments come from page 6. Wet steep faces favour packed material. An alluvial contact map samples 112 texels per world unit and shades horizontal surfaces using its square root. Broad colour, dry flecks, gravel coverage and projected stones each use a different signal.

* Deposits depend on weather, ridges, microstructure and contact. Multiply by `R(.61,.847,n₀.y)` to retain gravel mainly on upward faces. Close gravel uses a relief scale of `.0197 cover R(4.62,.67,distance) mix(.74,1,contactMap)`. Between stones the previous sediment remains visible.
* Shift a local waterline by sand, microstructure and weather. A dark band follows `exp(−[32(line−.101)]²)` times a flow gate. The unperturbed centre is 10.1 cm above the local water if units are metres. Its full width at half maximum is `2√ln(2)/32 ≈ 5.2 cm`. It crosses material boundaries without following every grain.
* Retained fine silt, a thin film and an ochre region reduce slope by a combined factor `1−.32 film−.476 retained−.18 ochre`. A damp band loses small bright facets at the same time as it darkens. These are spatial retention rules. The equations alone do not establish a time-integrated drying simulation.

### 3.4 The bank continues underwater

[M20 lines 1859–1896](../../out/studies/ravine-20261228/index.html#20-1859). The sediment thins on steep slopes. A drowned factor goes from zero at the waterline to one .38 below it. Both bedrock and exposed bank use

```text
bedding = y + .061z + .148x + perturbations
phase = fract(1.38 bedding + .041 grain + .025 micro.g)
fault = R(.051,.005,min(phase,1−phase)) × local gate
```

With weather held fixed, repeat distance vertically is 1/1.38 ≈ .725 m and dip is `atan(√(.061²+.148²)) ≈ 9.1°`. This gives the two classes a common structural direction across their join. Local colour variations include rusty oxides, mantle pores, organic stains and a darker joint. Steepness, exposure and local weather influence the stain. The solar simulation is a separate operation.

## 4. Resolve nearby relief along the eye and light rays

### 4.1 Two searches with different geometry

| Operation | [Gravel, M20 lines 1284–1321](../../out/studies/ravine-20261228/index.html#20-1284) | [Carbonate, lines 1345–1365](../../out/studies/ravine-20261228/index.html#20-1345) |
|---|---|---|
| Surface | H from layer 8, `bedUV(p)=.83 p.xz+.092 p.y` | H from 3D carbonate sampled at 1.743 times position |
| Extent E | Relief × R(.018,.157,n·v), exit below .00005 | Scale × R(.019,.231,n·v), exit below .00006 |
| Span D | `bedUV(v−n(n·v)) E/max(.16,n·v)` | `v E/max(.19,n·v)` |
| Search start B | UV − .246D | p − .451D |
| Search | 32 descending steps, 4 refinements | 22 descending steps, 4 refinements |
| Illumination | Four neighbours and eight solar probes | Four neighbours and nine solar probes |

Seek the first sampled normalized height h descending from 1 where `H(B+hD) ≥ h`. If the previous sample was above the surface, this brackets a crossing. Bisect the bracket four times, always retaining the transition, and take its midpoint. The normalized half-width is then `1/(2 × steps × 16)`, or 1/1024 and 1/704. At a 55 mm rock span, 1/704 is about 78 μm **along that span**. This measures interval refinement only. Filtering, 8-bit quantization, oblique span length and a thin layer skipped between samples can dominate the real error.

[M20 lines 1899–1937](../../out/studies/ravine-20261228/index.html#20-1899). Bare rock fades in from 5.83 to .527 m and retreats under moss. A weather term sets a full relief scale of 21–55 mm. The selected point supplies three samples at 1.743, 5.953 and 21.431, with level offsets −2.198, −.427 and +1.421. Each is approximately `log₂(scale/8)`. The same point drives pale inclusions, dark openings, erosion, finer slopes and the horizon. A moving eye sees the material features travel together.

### 4.2 Recover a 3D gradient in four samples

[M20 crystalSlope, lines 1329–1340](../../out/studies/ravine-20261228/index.html#20-1329). Use four vectors e chosen from (1,−1,−1), (−1,1,−1), (−1,−1,1), (1,1,1). Their sum vanishes and `Σ eeᵀ = 4I`. For a smooth field, expand each nearby value.

```text
r = .00543 × 2^max(0,L)
g = Σ e H(p+r e)
  ≈ H(p) Σe + r (Σ eeᵀ) ∇H = 4r ∇H
returned slope = g / √(.13 + g·g)
```

A constant cancels. A local plane yields its downhill information on any face of the volume. The denominator limits extreme slopes while allowing weak gradients to stay weak. The four noncoplanar samples jointly estimate a single slope.

### 4.3 A grain catches light and casts a small shadow

[M20 rockHorizon, lines 1369–1391](../../out/studies/ravine-20261228/index.html#20-1369). Construct two tangent axes from the geometric normal. Sample ±.369 radius along each, lifted .172 radius above the surface. Each neighbour contributes `R(.092,.317,Hnext−h)`. The diffuse factor `1−.071 Σ contributions` bottoms at .716. Direct sun takes a different path. Lift the light direction by up to .385 in Y underwater, normalize and floor the incident cosine at .123. Along the remaining height in nine increments t, keep the largest positive `(Hnext−h−t)/(t+.052)`. Direct visibility is `1−.821 R(.011,.182,maximum)`, with a minimum .179. A locally sheltered point can still see the sun.

Gravel uses four offsets of .357 scale and the threshold pair .038–.62. Its solar probe uses denominator t+.042, thresholds .01–.33 and an amplitude .81. Both tests fade with relief. These short probes supplement [shadow maps and canopy transport](light.md).

## 5. Why a wet rock belongs beside this waterfall

### 5.1 Start with several sources of water

[Rainfall and waterline, M20 lines 1435–1501](../../out/studies/ravine-20261228/index.html#20-1435). Start with height above the river. Blend towards channel shore height from Z = 8.13 to 9.81. Near the upper feeder use its own level. Measure mist around the impact with anisotropic distance `length((p.xz−impact)(.92,.83))`, a weather offset and a height fade. Drip coordinates scale by (.92,.085,.92), stretching variation vertically by roughly 10.8× relative to horizontal.

The local tide limit is `.22+.11 weather.g+.19(drips.r−.5)`. Take the maximum of the tide band, mist with drips, and a region of channel outwash. Then add competition from seepage and wicking along joints by another maximum. A rock can stay damp above the pool, a sheltered neighbouring face can dry, and the [moss habitat](vegetation.md) can lose purchase where runoff scours the surface.

### 5.2 Change how the surface behaves

[M20 lines 1942–2008](../../out/studies/ravine-20261228/index.html#20-1942). A submerged carpet introduces olive and ochre coverage below a fixed Y threshold. This particular mask uses absolute height, a useful exception to the local waterline rules. Wetness multiplies diffuse colour by `1−wet(.41−.156 submerged)` before regional tint. Fully wet material gives .59 in air or .746 submerged. Roughness approaches .28 plus local variation on most wet solids. Sediment gets its own transition. Moss and submersion suppress the air-side sheen.

The reflected direction tests a broad portal with exponent 5, a tighter opening with exponent 23 and a water-facing sky direction with exponent 17. The portal includes a contribution **6.8 times the directional light vector**. Direct sunlight, opening light, diffuse light, grazing fibre return and sheen receive different occlusion weights. This is one reason a damp shaded face can show the direction of the sky.

### 5.3 Reflect the actual subject of the picture

[Flowing wall film, lines 2009–2030](../../out/studies/ravine-20261228/index.html#20-2009) uses spray supply, drainage and porosity, reducing adhesion where moss is thick. A horizontal tangent and downhill vector carry two scrolling slope samples. Form a film normal by smoothing the substrate normal towards the geometric normal and adding those ripples. As flow rises the reflection roughness drops from .218 to .067.

[wetWall, lines 1396–1416](../../out/studies/ravine-20261228/index.html#20-1396) estimates the point on the falling jet nearest the reflected line. The horizontal direction gives an approximate height y clamped to [0,4.769]. Invert a ballistic fall with initial downward speed .21 and acceleration 9.81.

```text
4.769 − y = .21 t + ½ 9.81 t²
t ≈ (√(.0441 + 19.62 (4.769−y)) − .21) × .10194
w = .417 − .113 t
C = (roughness × distanceAlongRay)² + w²
source = exp(−missDistance²/C) w/√C
```

Use the jet axis at that age to get the miss distance. For a centred ray, when roughness times distance equals w, the peak falls to 1/√2 and the width grows by √2. A separate bright gap towards (−.49,8.2,−20.3) contributes with a cosine raised to 24 and a sky visibility gate. A Fresnel-like term `.021+.83(1−sat(v·n))⁵` weights the return, with an additional grazing fade.

This is an authored reflection of two particular bright sources. There is a useful division of responsibility here. The scene establishes where the gap and waterfall are. The shader estimates their angular size and visibility. The material decides which fraction reaches the viewer. Changing any one independently can make the highlight point to the wrong place.
