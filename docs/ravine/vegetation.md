[Ravine guide](README.md)

# Vegetation from the canopy to a single shoot

The strongest clue to how Ravine gets a dense forest to read clearly is what happens **where two things meet**. A small leaf flexes away from a moving branch. The bark grain dissolves into a collar where a branch forks. A moss shoot shares a habitat calculation with its rock. A curled leaf on the pool changes the water normal only along its wet edge. Each relationship survives a closer look because several parts of the renderer use the same coordinates.

## 1. What the image and the code establish

In the guide’s approach view, the stream stays readable between tall, overlapping banks. Large arching fronds on the right cross narrow upright stems. On the left, broad leaf clusters and trailing strands hang over small, broken carpets of moss. Looking up, bright leaves overlap dark ones with distinct margins. Underwater, tall ribbons separate from broad, crumpled blades. These are **visual observations**. The large differences in scale, inclination and grouping help distinguish layers even in closely related greens.

There are three different kinds of evidence for shape.

| Input to the shader | What the GPU constructs | What remains unknown |
| --- | --- | --- |
| Ordinary solid or foliage vertex | Wind offset, normal turn, material and lighting on supplied triangles | Original branch graph, sampling density, sculpting, plant placement, mesh tessellation and any host-side simplification |
| Shoot root, normal, tint, seed, size and vertex index | Rosette blades, feather shoots, capsules or submerged filaments | How candidate roots are distributed, rejected or batched |
| Floating leaf record and vertex index | Both margins, midrib, petiole, lift above the wave and local contact | How many records are live and how the host transports them |

[M20 · vertex inputs and shadow paths, 955–984](../../out/studies/ravine-20261228/index.html#20-955) · [M20 · drift and geometry, 1031–1076](../../out/studies/ravine-20261228/index.html#20-1031) · [M20 · shoot dispatcher, 2697–2717](../../out/studies/ravine-20261228/index.html#20-2697)

The [trace](architecture.md) gives the number of draws, including 93 indexed botany draws and 175 indexed moss draws in frame 3. It cannot establish the host’s vine growth algorithm, average leaves per tree or root placement method. The spiral described near `botany` can be verified in `shoot`. General canopy vertices arrive with their positions already supplied.

### 1.1 Read the equations

Below, `S(a,b,x)` means the shader’s cubic ramp. Clamp `q = (x−a)/(b−a)` to [0,1] and evaluate `q²(3−2q)`. Reversed endpoints give a smooth falling response. `sat` clamps to [0,1]. Products of color vectors are componentwise. Distances use the scene’s metre convention. Leaf thickness, age and pigment are shader controls without a stated physical calibration.

[M0 · shared functions, 27–38](../../out/studies/ravine-20261228/index.html#0-27)

## 2. Preserve the shape while changing the surface

### 2.1 The blade carries both an outline and an internal coordinate system

`geometry` takes position, normal, a flexibility weight in the normal’s fourth component, tint and UV. It shifts the position and turns the normal. `botany` shades the resulting opaque geometry directly. The forward color and zero material marker let `geology` pass the result through. This permits depth rejection of hidden leaves before expensive tissue shading, subject to GPU and pipeline state. There is no silhouette alpha test in `botany`. Light through the blade is evaluated separately.

For a regular blade, `u = 2U−1` runs across it and `t = V` runs along it. Let `r = |u|`. The center vein sits at zero. The low three bits of the rounded tint byte select a family. The upper five normally supply a seed divided by 31. Low codes 1 and 2 reserve the high bit for a subtype and use four seed bits divided by 15.

| Low code | Visible response in `leafColor` |
| --- | --- |
| 0 | Palm pinnae with parallel folds, a hard keel and drying tips |
| 1 | Oblique tropical vein pattern. Bit 7 set selects bamboo, routed to material 4 with extra treatment |
| 2 | Aquatic blade. Bit 7 switches longitudinal fibers to a puckered oval form with forked veins |
| 3 | Broadleaf with seed-specific flutter, wax and green-dependent shading |
| 4 | Parallel veins. The separate bamboo flag controls the bamboo-specific additions |
| 5 | Asplenium-type fern with oblique forks and fertile undersides |
| 6 | Petal-like wine and pink folds. The precise species is unspecified |
| 7 | Still in the blade wind path. Deep submerged litter receives a dedicated treatment |

Solid material 5, for example, denotes an aerial root. The two tables belong to different entry points. Floating leaves and petioles carry additional markers above the byte.

[M20 · forward color, 2055–2105](../../out/studies/ravine-20261228/index.html#20-2055) · [M20 · decoding and aquatic forms, 2127–2157](../../out/studies/ravine-20261228/index.html#20-2127) · [M20 · families and veins, 2230–2289](../../out/studies/ravine-20261228/index.html#20-2230) · [M20 · litter and bamboo, 2441–2477](../../out/studies/ravine-20261228/index.html#20-2441)

### 2.2 Wood keeps its grain through a bend or a fork

The solid path evaluates bark and epiphytes at the rest position, reconstructed by subtracting the current displacement. The light sees the displaced point. A moving branch can pass through a sun patch while the same scar stays on the wood.

For solid code 7, an angular coordinate becomes a pair of sine and cosine components before interpolation. This keeps a seam crossing from interpolating through half a revolution. The longitudinal value starts at `32V`. The main pass scales it by 0.531 and wraps it around zero before half-float storage. The fractional material code carries radius, recovered as `(fract(material)/0.94)²`.

The key detail is the **length** of the interpolated angular pair. A marked junction can start at length 0.071 instead of 1. The collar weight `1−S(0.226,0.939,length)` then reaches one. Directional furrows fade out as isotropic lichen and moss relief take over. Elsewhere the shader uses the longitudinal derivative to orient the groove normal around curved or inverted branches. End grain gets its own angle-warped rings, with frequency `5.2 + 111 × width` and a derivative fade to avoid sparkling cracks.

[M20 · solid encoding, 1001–1027](../../out/studies/ravine-20261228/index.html#20-1001) · [M20 · wounds and collars, 1745–1817](../../out/studies/ravine-20261228/index.html#20-1745) · [M20 · rest position, 2064–2091](../../out/studies/ravine-20261228/index.html#20-2064)

### 2.3 Aerial roots and the waterline

The fine-root path samples longitudinal fibers at spatial scales `(9.7,1.43,9.7)` and transverse cork at `(4.09,13.2,4.09)`. Two different thresholds expose pale peeling tissue and dark short pores. A root’s moss mask rises over 0.74–0.864 and peaks at 0.43. The ordinary bark alternative rises over 0.51–0.685 and can reach one. From 5.6 to 17 cm below the local waterline, wet grain, pulp and algae replace the exposed treatment progressively. A thread and a trunk thus respond differently to the same humid bank.

[M1 · timber field, 238–250](../../out/studies/ravine-20261228/index.html#1-238) · [M20 · root, wax and immersion, 1818–1857](../../out/studies/ravine-20261228/index.html#20-1818)

## 3. Read a leaf from its midrib outwards

### 3.1 Geometry gives the veins their direction

For ordinary aerial tissue, the detail weight is `S(0.126,0.01,max(fwidth(V),0.28 fwidth(U)))`. A projected pixel spanning a large fraction of the leaf suppresses finer anatomy. The central vein narrows along the blade according to `1−S(0.006,0.045−0.017t,r)`. Parallel-veined leaves repeat a phase dominated by `6.8r`. A tropical blade uses a curved progression `8.5[t−0.25r(1−0.65t)] + 0.11u + 0.5`.

The fern makes the relationship particularly clear. Given seed `s`, a sampled variation `v` from page 0 and age `A = fract(7.07s)`, its principal phase is

```text
F = t − (0.076 + 0.033A)(r − 0.18r²)(1.07 − 0.341t)
P = (41.4 + 19.2s)F + 0.346v + 0.23u + 0.23 sin(21t + 5s)
x = fract(P) − 0.5
branch = 1 − S(0.006, 0.061, |x|)
```

A second phase doubles `P` and adds `0.204r` and a tissue-dependent perturbation. Its forks emerge off the midrib over `r = 0.27–0.54`. The same principal phase later places the spore cases. Pigment, surface relief and reproductive markings all follow the same anatomy.

[M20 · vein phases and pigment, 2260–2303](../../out/studies/ravine-20261228/index.html#20-2260) · [M20 · fern detail, 2376–2399](../../out/studies/ravine-20261228/index.html#20-2376)

### 3.2 Age has visible consequences on both sides

The age value above is a deterministic variation. A single frame can contain several stages. No passage of seasons or host-side growth timeline is established.

* Palm tips tend towards ochre where `S(0.83,1.275,t + 0.286 stripe.r + 0.17A)` rises. The red-to-green ratio separately controls brittleness. The central fold can retain moisture while its edges dry.
* Broad leaves accumulate spots and dry margins. Damage reduces the wet fraction and changes transmission. Dark lesions, roughness and bead placement consequently stay related.
* The fern’s underside gate is `S(0,−0.168,n·v)`. Fertility multiplies it by `S(0.44,0.671,A) S(0.22,0.42,t) S(0.96,0.83,t)`. An additional lateral band excludes the center and edge. At full spore strength the material adds 0.19 roughness and 0.29 thickness relative to the surrounding fern treatment.

**Worked example.** Code 29 is a fern with seed 3/31 and age 0.6842. At `t = 0.6` and `n·v = −0.2` all four fertility gates equal one. Turning that blade face up makes the gate zero. Code 189 has seed 23/31 and age 0.2455, so even its underside is sterile. The actual spot still needs a vein, lateral coverage, a suitable texture sample and enough resolution.

[M20 · palm drainage, 2318–2344](../../out/studies/ravine-20261228/index.html#20-2318) · [M20 · lesions and sori, 2345–2398](../../out/studies/ravine-20261228/index.html#20-2345)

### 3.3 Tissue relief survives rotation

Pages 11 and 12 store vascular loops and wet or damaged patches. Page 18 carries their two pairs of height derivatives. The shader recovers across and along directions from screen derivatives of position and UV. With subscripts for screen axes, the unnormalized vectors are

```text
across = pₓ Vᵧ − pᵧ Vₓ
along  = pᵧ Uₓ − pₓ Uᵧ
hand   = sign(Uₓ Vᵧ − Uᵧ Vₓ)
```

It normalizes the directions separately, applies the relief in that frame and corrects the sign with `hand`. This makes a groove turn with its blade. For broadleaf and fern tissue, the slope contribution combines 0.43 times the tissue gradient and 1.61 times the bead gradient weighted by local drops. The normal turns again near the camera to approximate contact with a passing blade.

[M1 · vascular loops and droplets, 267–298](../../out/studies/ravine-20261228/index.html#1-267) · [M2 · derivative pairs, 9–22](../../out/studies/ravine-20261228/index.html#2-9) · [M20 · frame, 2304–2317](../../out/studies/ravine-20261228/index.html#20-2304) · [M20 · relief and contact, 2361–2410](../../out/studies/ravine-20261228/index.html#20-2361)

## 4. Let the light reveal the structure

### 4.1 Opposite sides receive different illumination

Let `N` point toward the viewer, `L` toward the sun and `V` toward the eye. The light-facing normal goes to the shadow query. The view-facing normal controls the visible tissue. The renderer samples directional information 17 cm on each side, evaluates ambient light in the corresponding hemisphere, and filters the far side through the blade. The ambient function also offsets its internal probe lookup by 20.4 cm along its normal.

For waxy leaves, the principal terms before visibility, beam color and the separate opening contribution are

```text
transmission = absorption × max(0.061, 0.86 − 0.36 thickness)
front = 0.78 × base × pigment × max(0, N·L)
back  = (1.38,1.13,0.58) × base × transmission
        × [max(0, −N·L) + sat(−V·L)⁵]
```

**A rib against the sun.** Start at thickness 0.51 with unit absorption. Transmission is 0.6764. At fully resolved detail add a wall term of 0.32, with zero necrosis. Thickness becomes 0.83. The scalar becomes 0.5612 and the absorption multiplier is `2^[−(1.43,0.787,1.52) × 0.32]`. The resulting RGB transmission is approximately **(0.409, 0.471, 0.401)**. A rib can look dark and relatively green in backlight while reading as pale relief under frontal light.

The shadow query switches from `sunLight` to a single comparison lookup when detail falls to 0.004 or less. For palms and bamboo an extra probe behind the blade gives the crown interior a colored fill. These are tuned radiance approximations. The coefficients alone imply no energy conservation guarantee.

[M20 · ambient sampling, 1182–1220](../../out/studies/ravine-20261228/index.html#20-1182) · [M20 · wall and absorption, 2355–2375](../../out/studies/ravine-20261228/index.html#20-2355) · [M20 · two-sided light, 2478–2505](../../out/studies/ravine-20261228/index.html#20-2478) · [M20 · final sum, 2547–2586](../../out/studies/ravine-20261228/index.html#20-2547)

### 4.2 The highlight describes the opening above the river

`cuticle` projects the longitudinal fiber into the tangent plane to obtain tangent T and bitangent B. It takes three sky directions centered on `(−0.91p.x, max(3.44,7.88−p.y), −0.64)` with Z offsets of −4.68, 0 and +4.68. For each half vector H, the response includes

```text
exp(−[(4.46 H·T)² + (1.734 H·B)²] / max(0.002, sat(N·H)²))
```

At a fixed value of N·H, the cross-grain half-vector width is about 2.57 times the along-grain width. A Fresnel weight and grazing gate modulate each sample. Separate powers of 67 and 106 sharpen reflections of the opening on wet surfaces. Their multiplier gives beads a coefficient of 7.61 and moisture 1.46. Highlights describe both the blade’s fold and the long gap overhead.

[M20 · cuticle, 2106–2125](../../out/studies/ravine-20261228/index.html#20-2106) · [M20 · gloss and film, 2506–2546](../../out/studies/ravine-20261228/index.html#20-2506)

## 5. Bridge the distance from rock color to moss silhouettes

### 5.1 The cushion and the seed bed

At texture scale, page 2 combines an outer seven-lobed whorl and a shifted five-lobed center. It checks the surrounding 3 × 3 jittered cells and keeps the tallest candidate with its own glow and variety. Warped cushions organize those small rosettes into larger islands.

For terrestrial rosettes, `shoot` evaluates the rock at a fixed sampling level of 1.52. Rock shading and the shoot root both call `habitat`. The substrate, wetness, scouring flow and elevation matter together. With waterline height h, the final factors are

```text
bed = S(0.286, 0.479, potential − 0.107 wet − scour − shear)
      × S(−0.057, 0.207 + 0.09 creek, h + 0.078 weather.g)
```

The shoot supplies squared root moisture from `a.n.w`. The rock supplies tint green. Agreement depends on those inputs. Bed quality scales height from 0.212 to 1.121 before local group and mist terms. It also scales vitality from 0.259 to 1.018. A poor site can retain low, dark growth. The feather and capsule paths return before this calculation.

[M1 · rosette field, 92–120](../../out/studies/ravine-20261228/index.html#1-92) · [M1 · cushions, 180–196](../../out/studies/ravine-20261228/index.html#1-180) · [M20 · habitat, 1435–1457](../../out/studies/ravine-20261228/index.html#20-1435) · [M20 · rock use, 1572](../../out/studies/ravine-20261228/index.html#20-1572) · [M20 · shoot use, 2763–2784](../../out/studies/ravine-20261228/index.html#20-2763)

### 5.2 Three forms from one root frame

The vertex index selects the construction. These are address ranges in the shader. The host determines which indices are actually drawn.

| Vertex indices | Shape construction |
| --- | --- |
| 0–107 | Nine leaves × 12 vertices. Seven longitudinal nodes include a single root and tip. Azimuth advances by 2.39996323 radians plus a seed-dependent offset |
| 108–338 | A feather with 13 triangular stem rings and 24 leaves × 8 vertices. Each opposing pair shares a ring center |
| 339 onward | A fruiting stem with five vertices per ring. Eight profile entries shape the swelling capsule and pointed lid |

**The skirt of a rosette.** Leaf j gets age `(8−j)/8`. Hold phase at 0.5 and evaluate the tip. The radial component before the final phase offset is `0.087 + 0.708 age`. It changes from 0.087 for the newest blade to 0.795 for the oldest. The corresponding axial components are about 0.754 and 0.606. The tip pigment multiplier falls from 1.128 to 0.587. Older leaves spread, flatten and darken together.

**Attachment and gravity.** The feather projects downward gravity into the surface plane with `−Y + n n.y`. It adds 0.84 of this vector to a random tangent. The shaft center follows a quadratic curve and the tangent follows its derivative. A pair rooted at ring j shares the same bend and local twist. Toward the tip, the forward component of each leaf increases from 0.337 toward 0.831. The capsule instead turns its local frame by `(1.145 + 1.141 salt)s⁵` at stem fraction s. Most of the turn happens near the neck. The last two cap sections darken by a factor of 0.418.

[M20 · feather, 2611–2662](../../out/studies/ravine-20261228/index.html#20-2611) · [M20 · capsule, 2664–2696](../../out/studies/ravine-20261228/index.html#20-2664) · [M20 · rosette, 2697–2784](../../out/studies/ravine-20261228/index.html#20-2697)

### 5.3 A precise distance transition

The range in metres is four times root tint alpha. Size falls between 69.3% and 100% of that range. A separate bank mask reduces taller forms more. Below size 0.003 the shader places the vertex outside the clip volume.

Between 31 and 79.7 cm, odd rosette nodes approach the line between their even neighbors. With step `h = 1/6`, the midpoint of two quadratic samples is

```text
[(t−h)² + (t+h)²]/2 = t² + 1/36
```

This explains the otherwise curious offset of 1/36 on odd nodes. The coarse width at node three is likewise `(0.736 + 0.851)/2 = 0.7935`. The shader can put the extra points on the coarse surface before a change in connectivity. The source does not establish a host-side switch distance.

At shading time the support axis controls skylight access while the individual normal controls incidence and the fourth-power rim. The diffuse multiplier shifts from warm `(3.983,2.593,2.471)` at low exposure toward `(0.966,1.174,1.238)` at high exposure. This gives the shaded interior an explicit fill.

[M20 · distance and taper, 2697–2732](../../out/studies/ravine-20261228/index.html#20-2697) · [M20 · moss lighting, 2786–2827](../../out/studies/ravine-20261228/index.html#20-2786)

## 6. Keep the carrying limb, tip, shadow and previous frame together

### 6.1 Two loads in one volume

M0 writes an RGBA16F volume. Its comment describes quarter-metre cells and a wave packet around 2.4 m/s. Actual spacing and speed come from uniforms. XYZ carries the shared displacement and W carries the faster local load. The cell center is `origin + spacing × (index + 0.5)`. Above water, the wave travels along the horizontal breeze with phase coordinate `D = downwind − speed × time − 0.182y`.

The long motion uses the local shelter texture. Given normalized height `H = S(2.84,14.4,y)`, the principal amplitudes are

```text
sail       = (0.556 + 0.444 site.g)(0.872 + 0.128H)
suspension = (0.24 + 0.76 site.a) S(0.057,0.815,site.r)
stroke     = (0.004 + 0.052H²)(1 − 0.9 site.b)
surge      = 0.618 + 0.593 packet²
```

Their product scales a slow bend along the breeze and a weaker transverse sweep. The packet is a sinusoid of `0.347D` perturbed across the stream. At full height a stiffness change from zero to one reduces stroke from 56 to 5.6 mm, before the other factors. W mixes slow, front, vortex and eddy waves with weights 0.804, 0.428, 0.28 and 0.223. It also gets a localized waterfall contribution. The suspension multiplier can vanish while W still moves small leaves.

[M0 · volume and gusts, 57–115](../../out/studies/ravine-20261228/index.html#0-57)

### 6.2 Pin a node to a moving parent

Solid codes 2, 5, 6, 7 and 10 receive the shared displacement. Dry leaves add local wave and twist terms. With vertex weight w, broadleaf flex is `w²`, while most other dry blades use `0.661w² + 0.339w`. At w = 0.25 these give 0.0625 and 0.1261. At the node both vanish and the shared motion remains. This keeps colocated branch and leaf vertices together when the supplied weights and material codes agree.

Broadleaf flutter includes phase `2.4 × (code >> 3)`. Neighboring blades can flutter differently in one gust. The normal update approximates a small rotation by normalizing `n + turn × n`. A camera-centered push fades from full strength at 9.4 cm to zero at 59.7 cm, multiplied by `w²`. The near tissue shader separately tilts the normal during contact. Moss samples one cell coordinate per root. Its additional tip displacement is `(0.041,0.011,0.057) × flex × W`, with flex growing quadratically along the feather stem.

[M20 · deformation, 875–952](../../out/studies/ravine-20261228/index.html#20-875) · [M20 · normal turn, 1070–1076](../../out/studies/ravine-20261228/index.html#20-1070) · [M20 · moss wind, 2597–2610](../../out/studies/ravine-20261228/index.html#20-2597)

### 6.3 Match the passes that need the movement

* **Solar shadow.** In mode `g.light.w = 2`, both depth entry points apply the same branch or blade displacement before `solarPoint`. That function corrects the projected position below water for a refracted solar direction. Other modes of these depth entry points keep the input position.
* **Reflected and upward views.** Modes 1 and 4 of `mirroredBotany` use the full `leafColor`. Other modes have a simpler probe and sunlight approximation. Mode 1 reflects the eye height for the contact calculation.
* **History.** In the main view with positive frame time, the shader evaluates the previous load with the previous field and eye. It stores `previous displacement − current displacement`. The temporal pass adds this vector to the current world position before projecting into history when neither water nor the jet occupies the pixel. Floating leaves and submerged moss filaments explicitly return zero motion here. Full motion recovery for these cases cannot be assumed.

[M20 · solar correction, 59–69](../../out/studies/ravine-20261228/index.html#20-59) · [M20 · shadows, 970–984](../../out/studies/ravine-20261228/index.html#20-970) · [M20 · reflected botany, 2094–2105](../../out/studies/ravine-20261228/index.html#20-2094) · [M24 · reprojection, 1017–1023](../../out/studies/ravine-20261228/index.html#24-1017)

## 7. Follow the plant into the water

### 7.1 Current, light and the fixed end

Below zero, `currentLoad` combines a longitudinal surge, crosswise curl and roll. Its scale is `0.78 + 0.22 site.r + 0.36 S(5.1,0.87,distanceToImpact)`. Sampling clamps the height at least half a cell onto the appropriate side of the interface so air and water do not mix through filtering.

For aquatic code 2 the **whole** displacement, including flow and camera drag, is multiplied by `w²`. The zero-weight root stays put. Submerged moss rosettes below −7 cm have an additional phase lag along each filament, including terms of `0.93t` and `3.46t`. Their fragment path switches below −5.2 cm.

Broad aquatic blades take a wave-focused sun sample, evaluate front and back ambient terms, and reduce transmitted light around the central vein and stressed tissue. The depth factor is `exp(min(0,y) × (0.46,0.193,0.253))`. One metre down, the RGB multipliers are about (0.631, 0.824, 0.776) before any subsequent camera-path effects.

[M0 · current, 64–85](../../out/studies/ravine-20261228/index.html#0-64) · [M20 · aquatic illumination, 2193–2228](../../out/studies/ravine-20261228/index.html#20-2193) · [M20 · submerged shoots, 2733–2756](../../out/studies/ravine-20261228/index.html#20-2733)

### 7.2 Fallen leaves keep a physical edge

`drift` addresses a 10 × 40 blade grid, followed by a six-sided petiole. Transverse samples concentrate near the midrib using `u = x(0.32 + 0.68|x|)`. Each side has its own tear phase. The margin includes a taper proportional to `sin(πt)^(0.58+0.16 curl)`, a narrowing older tip and a localized bite. Cupping, raised veins and rolled ends contribute to a lift of `0.00045 + span × max(0,rise−0.006)` metres. Tannins darken wet edges while the rib stays pale. Deep litter below −16.4 cm acquires a sediment treatment for material 7.

A 64 × 256 grid of 12.5 cm cells links nearby leaves. The fixed array can hold 192 records. The water pass fits the closest margin and adds a local tilt decaying as `exp(−distance/width)`, with `width = 0.002715 + 0.41 × pixel footprint`. Contact falls away as the margin rises from 0.52 to 3.7 mm. A reflected ray can strike the nearby underside before reaching the planar reflection. From below, a separate height match rejects false contact under a curled edge. One shape explains the visible outline, the water distortion and the view through the surface.

[M20 · margin and lift, 759–805](../../out/studies/ravine-20261228/index.html#20-759) · [M20 · contact, 808–866](../../out/studies/ravine-20261228/index.html#20-808) · [M20 · decay, 2412–2465](../../out/studies/ravine-20261228/index.html#20-2412) · [M22 · water normal, 1764–1767](../../out/studies/ravine-20261228/index.html#22-1764) · [M23 · reflection, 1900–1918](../../out/studies/ravine-20261228/index.html#23-1900) · [M23 · underside, 2209–2234](../../out/studies/ravine-20261228/index.html#23-2209)
