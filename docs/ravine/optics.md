[Ravine guide](README.md) · [Water dynamics](water.md) · [Falling water](falls.md) · [Camera](camera.md)

# What a moving patch of water does to the light

In [Approach](figures/approach.webp), compare the amber shallows at the right, the green middle of the pool and the interrupted reflection below the falling sheet. In [Underwater](figures/bank.webp), look back up at that surface. A single blue-green tint would have trouble explaining all four observations. Four paths carry different information.

```text
sun → moving surface → rock or leaf                concentrated light on a receiver
rock → water → moving surface → eye in air         bed colour and suspended particles
canopy or cliff → moving surface → eye in air      mirror, mist, leaf contact and glints
underwater eye → underside → air or back to water  bright window and internal reflection
```

The last line traces in the viewing direction. The first three trace light towards a receiver. The renderer uses several approximations for each path and blends them where their useful regions overlap.

## 1. A moving surface redistributes sunlight

### 1.1 Where a solar ray lands

[M8 lines 181–264](../../out/studies/ravine-20261228/index.html#8-181) and [deposit, lines 771–809](../../out/studies/ravine-20261228/index.html#8-771). Take a surface coordinate u = (x,z) and a height H. At spacing δ = .5/rate estimate the **negative** partial derivative in X from `[H(u−δeₓ)−H(u+δeₓ)]/(2δ)` and similarly in Z. Add slopes for drop rings and capillary detail. The upward area vector per horizontal area is `a=(sₓ,1,s_z)`. Two different operations use it.

* Intercepted power relative to a flat patch is `clamp((L·a)/L.y,0,2)` for direction L towards the sun. Keeping the area vector unnormalized accounts for the extra tilted surface per horizontal cell.
* Direction uses a unit normal. Refract −L with index ratio .75019. For the result d, define horizontal travel per unit descent `b=d.xz/max(−d.y,.25)`. A point h below the nominal surface receives a path near `u+(H+h)b`.

The shader subtracts the drift of a perfectly flat surface. This shears the storage volume along the mean refracted beam. Its limited width can then follow changes in direction caused by waves. Snapping grid origins to integer world texels keeps overlapping samples at stable locations while the observer moves.

### 1.2 A broad answer from a local derivative

[M8 focus, lines 836–870](../../out/studies/ravine-20261228/index.html#8-836). Ignore the surface offset for a local model and write `F(u)=u+h b(u)`. If J is the 2 × 2 derivative of b, then

```text
DF = I + hJ
A(h) = det(DF)
     = (1+h Jxx)(1+h Jzz) − h² Jxz Jzx
     = 1 + h tr(J) + h² det(J)
```

The area of a small source patch changes by |A|. Small |A| concentrates light. The reader uses `1/√(A²+.013+.0096 h²)` to soften the singularity. For J = diag(−.5,0), the local model reaches A = 0 at h = 2. The regularized result there is about 4.41. This is a worked example of the broad estimate, before the more detailed deposition pass.

A 16 × 8 group loads a 20 × 12 block of heights into shared memory. The two-cell border permits differences of slopes that are themselves differences of heights. Each output stores b, tr(J) and det(J). A lookup estimates an entry point from flat refraction, reads the slope and moves 88% towards the bent estimate. A second read yields the polynomial at the receiver's own depth. Broad and close derivatives use 32 and 64 samples per world unit. The latter follows the eye on a 1/64 grid.

### 1.3 When several paths meet at one point

A local inverse cannot count all the preimages of a fold. M8 also sends packets **forward**. The actual P14 dispatch was 96 × 96 × 2 groups of 8 × 8 threads. That makes 768² × 2 = **1,179,648 launch sites**, four per grid cell in each of two 384² regions. Rates 96 and 40 correspond to widths 4 and 9.6 world units. Sixteen planes spaced .21875 apart reach 3.5 units down.

For each plane use the height-adjusted origin plus the change from mean solar drift times depth. Split an integer packet among four adjacent texels using its fractional position (x,y).

```text
Q = round(1024 flux)
D = round(Q y)                 U = Q − D
A = round(U (1−x))             B = round(D (1−x))
deposits = A, U−A, B, D−B
```

The sum is exactly Q even when the fractions round. With Q = 1024, x = .3 and y = .6, the four weights are 287, 123, 430 and 184. Multiple rays add to the same cell with atomic integer adds. An interior, flat, unit-flux patch contributes 4096 quanta per destination cell on average. The 16-plane loop admits up to 18,874,368 landing tests and 75,497,472 adds. These are upper bounds from the dispatch. Out-of-domain footprints are skipped and input flux is capped, so the sum identity applies to an accepted packet only.

### 1.4 Give the sun a finite footprint

[exposeLayer, lines 817–834](../../out/studies/ravine-20261228/index.html#8-817). Pack four consecutive planes into RGBA. For depth h, let `a=min(.319,.089+c h²)` with c = .023 for the inner field and .0084 for the outer. The 3 × 3 filter is the outer product of `[a,1−2a,a]` with itself. Its weights sum to one. Divide the result by 4096. Deeper planes have a broader kernel. A flat interior field remains flat.

The 1024 × 1536 atlas leaves its first 256 columns for the derivative representation. The remaining 768 × 1536 pixels fit two columns by four rows of 384² tiles. Eight tiles times four channels hold all 32 planes. Depth zero returns one. Interpolate neighbouring depths, fade in from 19 to 76 texels inside each region and fade back to the broad answer over 15–17 plane spacings.

### 1.5 Use the result on a real receiver

[M20 submerged lighting, lines 1967–1980](../../out/studies/ravine-20261228/index.html#20-1967). A bundle contains an estimated entry coordinate and intensity I. The point on the surface gives the receiver a direction and a place to test solar visibility. At depth h the direct power contains

```text
beam × exp(−h (.46,.193,.253)) × visibility × (.06+.97 I)
```

Use the actual incoming direction against the tilted mineral normal. Add another term for diffuse scattered light, and reduce the above-water ambient field with depth. Related lookups appear on [leaves](../../out/studies/ravine-20261228/index.html#20-2196) and [shoots](../../out/studies/ravine-20261228/index.html#20-2796). A focused streak can cross unlike materials and reveal each one's shape. Focus alone cannot illuminate a blocked solar path.

## 2. An observer above water

### 2.1 Decide what was hit

[M23 continuous, lines 2375–2409](../../out/studies/ravine-20261228/index.html#23-2375). Start with opaque range t. The pool wins when its range is above .065 and nearer than t. Unpack the interface normal. Test the sign of the medium boundary for the ray. From air, shade the river and then combine a nearer falling sheet according to phase and coverage. From below, shade the underside or a submerged solid. A second output preserves colour behind some surface effects. This matters for [history](camera.md) when foam slides across a relatively stable scene.

### 2.2 Refraction with a guard against borrowing the wrong bank

[river, lines 1990–2025](../../out/studies/ravine-20261228/index.html#23-1990). Vertical clearance is surface Y minus stored bed Y, clamped at zero. A shallow margin, the sheltered bank and current determine how far the normal relaxes towards vertical. Compare a ray refracted by the moving normal with one refracted by a flat surface.

```text
Δ = through/max(.21,−through.y) − flat/max(.29,−flat.y)
candidate = project(bed + depth Δ)
```

The difference adds the wave perturbation to an already adjusted bed projection. Limit the UV offset to ±.09 per axis and the resulting coordinates to [.002,.998]. Validate that the candidate is below the surface and behind the current hit, with smooth thresholds [−.012,.013] in height and [−.04,.03] in range. Blend back to the original sample where these fail. Evaluate water path length as `h/max(.43,−through.y)`. This screen-space method cannot recover arbitrary hidden geometry.

### 2.3 Green water and amber shallows at the same depth

[M23 inWater, lines 1692–1765](../../out/studies/ravine-20261228/index.html#23-1692). An elliptical shoal weight is `exp(−|((x,z)−(.87,5.81))(.976,.471)|²)`. A bank gate and depth determine silt. A separate cove contributes suspended material at .211 and .789 along the ray. The base extinction is (.811,.472,.73), plus local contributions for eddy, silt and bank load. For a path t,

```text
T = exp(−t [extinction + (.217,.431,.268) silt])
```

At t = 1 with those additions zero, T ≈ (.444,.624,.482). At t = 2 it is approximately (.197,.389,.232). Green survives farther. A second, additive contribution changes with the suspended particles. The lit shoal gets a warm return, while another shallow area under a dark bank can remain jade. This part is explicitly regional.

Ten samples cover at most 4.81 units. A spatial hash jitters the starting fraction. Each sample queries the focused sunlight, visibility and a 3D light volume. For equal intervals Δ, diffuse source weights are `exp(−σ iΔ)(1−exp(−σΔ))`. Summing a constant source over ten intervals telescopes to `1−exp(−10σΔ)`. The beam uses a directional factor `.391/(1.13−.73μ)^1.5+.29(1+μ²)`, where μ compares viewing and refracted solar directions. The returned colour adds attenuated bed, haze and shaft. A near-interface ramp introduces an index-squared factor .75019² on the bed return.

### 2.4 How much becomes a mirror?

[M23 dielectric, lines 1397–1403](../../out/studies/ravine-20261228/index.html#23-1397). With incidence cosine i and incident-to-transmitted index ratio η, calculate

```text
k = 1 − η²(1−i²)
if k ≤ 0, F = 1
otherwise j = √k
s = (ηi−j)/(ηi+j)              p = (i−ηj)/(i+ηj)
F = (s²+p²)/2
```

The implementation floors denominators at .00001. With η = .75019, F ≈ .0204 at normal incidence and approaches one at grazing incidence. The main air-side mix uses .944 F after additional visibility gates. A separate sun glint raises the aligned reflection cosine to 1430, a half-power angle of about 1.78°. A broader sky sheen uses exponent 31. These different widths separate pinpricks from a broad sky return.

## 3. Supply a plausible reflected world

### 3.1 Recover parallax, then limit the damage from missing geometry

[mirrorRay, lines 2104–2129](../../out/studies/ravine-20261228/index.html#23-2104) starts with a direction-only lookup in the planar mirror. The recorded range minus the eye-to-surface distance estimates the remaining path. An empty range selects 13. Project a second point along the reflected ray with Y inverted, limiting the image correction to ±.25. Near the border or behind the projection, fade back to the first read.

From air a centre sample carries .38 and four neighbours .155 each, exactly unit total weight. The footprint is `(.0024+.0043 R(2.8,13.2,t)) path/(path+t)` with horizontal aspect correction. A small change in slope matters more if most of the ray's travel comes **after** the reflection. This is an explicit source of softness in the mirror.

[cliffLight, lines 1833–1865](../../out/studies/ravine-20261228/index.html#23-1833) handles an important failure near the impact. A short 1.36-unit sweep can find a wall in front of the planar return. Look up the hit in the current view and compare world positions. Look it up in the mirror and compare ranges. Use a local probe where both disagree. Fade out the correction with travel and distance from the impact. The code tests a limited region where this failure is expected.

### 3.2 See a roof, a leaf and a column of mist

* [gorgeLight and incidentLight, lines 1408–1447](../../out/studies/ravine-20261228/index.html#23-1408) pack twelve cube probes in two sets of six rows. A 128-square face stores RGB and first-hit range. Reproject a ray d from a shifted surface by decomposing its offset into a tangent b and an axial component. Use `d √max(.52 r²,r²−b·b)+b` for the new lookup direction, with r at least .26 or 9 for sky. The floor limits extreme parallax. Interpolate between adjacent probes along the corridor. Near a low limestone roof, a ripple can reflect the roof even where the large planar view has poor coverage.
* [river, lines 2026–2072](../../out/studies/ravine-20261228/index.html#23-2026) estimates closest approach to two mist regions, stopping at the mirror hit. For a stretched displacement c and ray v the closest parameter is `clamp((v·c)/(v·v),0,limit)`. The squared residual feeds a Gaussian. A sloping corridor admits a separate warm shaft. These ellipses and coordinates are authored. They explain why brightness around a particular bend follows the reflection when the eye rises.
* [leafImage](../../out/studies/ravine-20261228/index.html#23-1903) provides the image of a floating leaf in that reflection. [mirrorSpray](../../out/studies/ravine-20261228/index.html#23-1869) handles spray on the reflected segment. The visible water surface has several independent reasons for an interruption in its reflected image.

### 3.3 End the mirror at a wet edge

[The margin branch](../../out/studies/ravine-20261228/index.html#23-2089) applies only in the eligible reach with vertical clearance at most .055. The band peaks at .002 above contact with `exp(−1.32 ((depth−.002)/width)²)`. Width begins at .00134. Increases depend on bed slope, view, distance and texture. Small pockets of trapped air and a glassy component modulate the edge. It follows the animated intersection. Other reaches return earlier for channel whitewater or pool foam.

## 4. Put the eye below water

### 4.1 The bright window has a boundary

[under, lines 2237–2291](../../out/studies/ravine-20261228/index.html#23-2237) reverses the ratio to 1.333. The critical incidence is `asin(1/1.333) ≈ 48.61°` from the local normal. Beyond that angle k ≤ 0, so the ideal interface reflects internally. A ripple rotates this boundary. Below the threshold the code also checks view direction and the refracted ray's elevation. Its transmission blend includes .88 times (1−F). Nearby bank, wet underside and foam can obscure the opening.

[transmittedLight, lines 2149–2168](../../out/studies/ravine-20261228/index.html#23-2149) uses the older canopy image's range. With offset b, outgoing direction d and stored range r, solve `|b+s d|²=r²`. The forward root is `√max(0,r²+(b·d)²−b·b)−b·d`. A second air-leg solve maps the point to the earlier eye. The revised lookup fades in with positive path. The sun has its own [14 visibility comparisons](../../out/studies/ravine-20261228/index.html#23-2130) and narrow and broad lobes with exponents 893 and 108.

### 4.2 The reflected leg is also in water

[poolLight and submergedPath, lines 1799–1828](../../out/studies/ravine-20261228/index.html#23-1799). Follow the reflected leg and the eye leg separately. Each uses up to 21 units of source integration with 28 nonuniform intervals. The end of interval i is `t u(.446+.554u)` for u=i/28. Steps are short near the origin. At the midpoint sample the light volume, darken by depth and evaluate extra cove loading. Per channel,

```text
σ = (.424,.194,.229) + eddy (.526,.249,.373)
Tnext = T exp(−σ Δs)
Lnext = L + (T−Tnext) depthFactor source
```

The remaining distance beyond 21 still attenuates. A final mix gives this volume solution .873 and a simpler water path .127. For three units of clear water the unscattered fraction is approximately (.280,.559,.503). Along a second three-unit leg those values multiply again. A reflected rock seen through a long underwater path should lose both contrast and redness.

### 4.3 Focused light becomes a shaft

[M23 volume, lines 1536–1580](../../out/studies/ravine-20261228/index.html#23-1536) stops at the measured interface when available. Below water, set `k=.39−.31 d.y` and `m=1−exp(−k min(t,10))`. Draw 24 stratified samples using `s=−ln(1−m u)/k`. Since `du/ds=k exp(−ks)/m`, the weight for integrating a source times `exp(−ks)` becomes the constant `m/(24k)`. This moves effort towards the eye. The shader retains additional vertical attenuation and a directional phase factor. Each sample asks the same focused-sun field about direction and power.

The underwater resolve gives the centre weight 1.35. Four diagonal neighbours are downweighted by `1/(1+(Δrange/(.29+.14t))²)`. A leaf in front of a distant beam should keep its edge. See [air](light.md) for the other side of the interface.

## 5. Resolve the smallest pieces last

[clearSpray and dispersed, lines 2416–2470](../../out/studies/ravine-20261228/index.html#23-2416). A thin parallel sheet displaces the background. A cylindrical ligament also turns a ray at its exit. With entrance and internal angles i and j, the turn is 2(i−j). The shader uses `sin(i−j)=sin i cos j−cos i sin j` and double-angle identities to avoid an angle solve. Its two-interface reflection factor `2F/(1+F)` is the sum `F+(1−F)²F/(1−F²)` for repeated symmetric, incoherent returns without internal loss. At normal incidence it is close to .040. Isolated beads can carry a separately traced colour.

Spray visibility is `1−exp(−1.36 density)`. Accumulated orientation, depth and optical density decide where a clear refracted fragment can replace diffuse emission. [The composite](../../out/studies/ravine-20261228/index.html#23-2533) gathers premultiplied spray with its own aperture, updates the hit distance, clips air scattering to that distance, then resolves the jet veil. [Camera history](camera.md) receives both colour and range. This ordering lets a near droplet soften without spreading the outline of a distant cliff by the same amount.
