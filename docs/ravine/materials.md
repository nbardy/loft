[Ravine guide](README.md) · [How the surfaces use these fields](terrain.md)

# A material library built from small shapes

A vein is the easiest way to understand the system. Imagine following a crack across a weathered slab. In one stretch it catches dirt and blocks light. In another it contains a pale mineral that survived erosion and now rises above the face. The code can flip between these outcomes along a *single continuous boundary*. Its height, pigment and cavity move together.

There are three scales of work. Before the first view, compute a reusable library of tileable fields. At shading time, choose coordinates and a footprint for each surface, mix the fields according to slope, history and moisture, then resolve the bits large enough for the eye to distinguish. Finally, test the resulting surface against the light. This chapter covers the first stage.

## 1. What goes into the cache

The [trace](architecture.md) shows a 1024 × 1024 × 20 RGBA8-unorm array with 11 mip levels. M1 dispatches 128 × 128 × 15 workgroups of 8 × 8 threads. That is **15,728,640 base texels**, centred at `(id.xy + ½)/1024`. Each of the first 15 layers stores four related scalar fields. The last five pack pairs of slope fields. RGBA indicates channel order. Alpha often holds a material measurement.

### 1.1 Map of every base layer

The links point to M1 branch starts. Frequencies are nominal cells across one repeat. The eventual world scale depends on how the consumer projects its coordinates.

| Layer | Construction | RGBA, in order |
|---|---|---|
| [0 · variation](../../out/studies/ravine-20261228/index.html#1-159) | Nested scales starting at 6 and 23, single lattice 107, per-texel hash | Broad, medium, fine, salt |
| [1 · weathered stone](../../out/studies/ravine-20261228/index.html#1-161) | Warped fissures 6, crust 23, silt 79, pits | Height, shaded value, flakes, cavity visibility |
| [2 · moss](../../out/studies/ravine-20261228/index.html#1-180) | Cushions 16, distinct crowns 64 | Bed, glowing tips, freshness, colony islands |
| [3 · cellular ridges](../../out/studies/ravine-20261228/index.html#1-197) | Distorted cells 15 and 71 | Fields at 21 and 53, two sets of rims |
| [4 · moving sheet detail](../../out/studies/ravine-20261228/index.html#1-203) | Two warps carry ridges and filaments | Encoded forward differences X and Y, spray, fine structure |
| [5 · foam texture](../../out/studies/ravine-20261228/index.html#1-208) | Body chooses between rings at 39 and 117 | Broad, body, bubbles, grain |
| [6 · sediment](../../out/studies/ravine-20261228/index.html#1-221) | Stones 42, chips 86, sand 176 | Body, shade, tint, raised clasts |
| [7 · timber](../../out/studies/ravine-20261228/index.html#1-238) | Warped fibre and knots, cracks 14 | Groove, fibre value, age, cell seed |
| [8 · gravel](../../out/studies/ravine-20261228/index.html#1-251) | Three populations with different sizes and orientations | Height, shade, colour, coverage |
| [9 · limestone](../../out/studies/ravine-20261228/index.html#1-336) | Remaining branch among IDs 0–14, pores 44, pins 121 | Eroded height, pit shade, mantle, vein |
| [10 · bubble caps](../../out/studies/ravine-20261228/index.html#1-261) | Two weighted cell diagrams at 48 and 122 | Slopes X and Y, shared film, size seed |
| [11 · leaf tissue](../../out/studies/ravine-20261228/index.html#1-267) | Nested loops 37 and 93 | Relief, vein, pigment, coarse boundary gap |
| [12 · wet cuticle](../../out/studies/ravine-20261228/index.html#1-281) | Cap populations 21 and 59, damaged sites 18 | Bead height, wetness, lesion, pattern |
| [13 · aggregate](../../out/studies/ravine-20261228/index.html#1-299) | Chips 83, sand 187, pores, matrix | Relief, shade, grain, quartz |
| [14 · fractures](../../out/studies/ravine-20261228/index.html#1-318) | Broad blocks 12, finer breaks 32, spatially varying fill | Relief, shade, deposit, raised vein |

### 1.2 The three basic measurements

[Wrapping and interpolation, M1 lines 5–24](../../out/studies/ravine-20261228/index.html#1-5). Integer lattice addresses wrap modulo the period n, with 8n added before the remainder for nearby negative offsets. A hash produces repeatable values at corners. Within a cell each fractional coordinate t becomes `t²(3−2t)`, whose derivative `6t(1−t)` vanishes at both ends. Bilinear interpolation with these weights joins neighbouring patches without a slope jump at the lattice. Five such fields form the common fractal sum.

```text
F(p,n) = .465 N(p,n) + .263 N(p,2n) + .147 N(p,4n)
       + .080 N(p,8n) + .045 N(p,16n)
```

Weights sum to one. Doubling frequency also doubles derivatives at equal amplitude. The relative derivative factors are .465, .526, .588, .640 and .720. A high octave can therefore contribute little colour and considerable sparkle. Section 4 explains how the slope path treats this.

[Nearest cells, M1 lines 25–41](../../out/studies/ravine-20261228/index.html#1-25). Visit the surrounding 3 × 3 lattice cells. Each site lies at `offset + .1 + .8 U` inside its cell. Keep the two smallest squared distances, then take square roots F₁ and F₂. The output includes F₁, F₂−F₁, the winning seed's second component and the projection `.6 Δx + .8 Δy` towards the winner.

* F₁ is small near a centre. It can cut a pore or raise a dome.
* F₂−F₁ vanishes where neighbours tie. It traces a connected network of joints. Its rate of change depends on the sites, so a fixed threshold gives some variation in apparent width.
* The winning seed stays constant across an inclusion. A grain can have one identity even while its lighting varies.

## 2. How one boundary makes several kinds of matter

### 2.1 An open joint or a raised seam

In [layer 14](../../out/studies/ravine-20261228/index.html#1-318), a broad and fine mixture controls opening width `.004 + .051 R(.28,.73,film)`. A gate based on the larger block's seed lets only some secondary cracks through. Let F denote the resulting fracture strength. A low-frequency field combined with fine variation controls the fill fraction f.

```text
vein = F f                     joint = F (1−f)
height = deposit + .18 vein − .26 joint
shade  = 1 − .74 joint
```

Hold F at 1 and the deposit fixed. Empty gives height offset −.26 and shade .26. Half full gives −.04 and .63. Full gives +.18 and 1. The relief swings by **.44** in normalized units. It crosses the deposit at `f = .26/.44 ≈ .591`. A colour transition can take place before the seam starts standing proud. All figures here precede the clamp and quantization of normalized 8-bit storage.

Layer 1 uses the same principle differently. A pit of strength p removes .058p of relief and scales cavity visibility by `1−.68p`. Value is then attenuated by `.39+.61 visibility`. In layer 9 solution pits subtract directly from the mantle and darken it with `1−1.55 pits`. A thin sinusoidal mineral seam raises the surface by up to .07. In layer 7 a torn patch takes .12 off the groove height and up to 79% off fibre value. The spatial event has a different consequence in each material.

### 2.2 Stones with a profile and a direction

[Gravel, M1 lines 123–153](../../out/studies/ravine-20261228/index.html#1-123). Each of nine candidates gets a centre, a normalized random tangent and a size `.246 + .347 shape.x`. Project the offset along and across the tangent, then divide by size to get (u,v). Compress the short axis using `s = v (1.09 + .67 kind.x)`. Intersect a rounded body with two sets of planar cuts by taking their maximum.

```text
r = max( length(u,s) (.78 + .23 shape.y), |.69u + .48s|, |s| )
coverage = 1 − R(.82,1,r)
height = sqrt(max(0,1−r²)) coverage (.49 + .51 shape.x)
shade = .34 + .66 R(−.02,.61,height)
```

The candidate with the smallest normalized r wins. A threshold on kind.x admits a thin oblique quartz streak on some stones. Large stones are also taller. A round dome, a flat side and a coloured cut can all belong to one pebble. Assemble fine grains at 137 cells per tile, then cover them with 63 and 27 cell layers. Heights scale by .24, .56 and 1. At the base resolution the three typical pitches are 7.5, 16.3 and 37.9 texels. The smaller population remains visible in gaps.

### 2.3 Bubble walls shared by unequal neighbours

[Power diagram, M1 lines 46–75](../../out/studies/ravine-20261228/index.html#1-46). Rank sites by `P = |d|² − r²` with `r = .22 + .41 span`. Two centres at 0 and D tie where `x²−r₁²=(x−D)²−r₂²`. Thus `x = (D²+r₁²−r₂²)/(2D)`. For D = 1 and radii .6 and .3 the interface moves from .5 to .635. The larger cell takes more room, with one common boundary.

```text
gap = second power − least power
slope = d / sqrt(.026 + d·d + .48 gap)
film  = 1 − R(0,.193,gap)
```

At the centre the slope vanishes. Near a tie the film brightens and the slope depends strongly on the offset. Slopes are stored as `.5 + .5 slope`. Dense patches switch towards the finer population. Separately, [flowField](../../out/studies/ravine-20261228/index.html#1-77) warps position by .106 times a coarse vector, then .042 times two centred finer fields. Cells at 17 and 71 provide folds and filaments. Both height and spray depend on those folds. Layer 4 takes one-texel forward differences of height and encodes them with a gain of 7.7. A glint and its spray inherit the same bends.

### 2.4 Growth, loops and drops

* [Moss crowns](../../out/studies/ravine-20261228/index.html#1-94) have a pitch of 16 base texels. After random rotation, the outer whorl uses `cos(7θ+2.6r+.333 sin(5θ))` and the interior `cos(5θ+.47−1.6r)`. Different counts, phase and radial twist prevent aligned gaps. The tallest candidate carries its own glow and type. Layer 2 embeds these crowns in larger cushions. [Vegetation](vegetation.md) follows the transition to projected shoots.
* In leaf tissue, the finer veins fade near the primary circuit via `R(.012,.22,coarseGap)`. They contribute .533 of their gate to the vein signal. The vein contributes .105 of its strength to relief. That keeps the thick line legible at crossings.
* Bead radius is `.067 + .169 seed³`. At seed .5 the radius is .0881. At .9 it is .1902. The cubic leaves more sites small. A spherical cap uses `sqrt(max(0,1−distance²/radius²))`. A smaller wetness-dependent population fills gaps. Lesions use a separate selection of rare sites whose edges wobble with tissue variation.

## 3. When a flat tile is insufficient

### 3.1 Turbulence has depth

[M4, lines 4–37](../../out/studies/ravine-20261228/index.html#4-4) fills a 96³ volume with four fields. Wrapped, smoothed trilinear lattice noise at 5, 10, 20 and 40 cycles receives weights .51, .275, .145 and .07. Let the sum be B. Form `a=B(p)`, `b=B(p.yzx+.374)` and `c=B(p.zxy+.628)`. Permutations and offsets give the three components different structures while sharing the repeat length. Warp to `q=p+.263(a,b,c)`. The fourth channel is `.64 B(q)+.245 N(q,18)+.115 N(p,46)`. The finest term retains its original coordinates. Sampling this volume along a ray through mist gives depth variation. Changing sampling positions over time supplies motion.

### 3.2 A cut through carbonate

[M5, lines 16–56](../../out/studies/ravine-20261228/index.html#5-16) extends the cell search to 27 candidates in three dimensions. Each centre lies at `.135+.73 seed` inside its cell. A query returns near distance, runner-up gap and two attributes hashed from the winning cell. [The mineral bake](../../out/studies/ravine-20261228/index.html#5-58) evaluates three smooth vector fields B, F and S with periods of 4, 21 and 69 cells across the 128³ tile. F includes an offset of .572. Warp by `.054 B + .012 F + .0038 S`. Call the warped coordinate u. Large crystals V use 9 cells across u. Shards A use 31 across `u+.006 F.zyx`. The coarse seam can cut across many individual shards.

```text
fault  = 1 − R(.001,.062,V.gap)
split  = fault R(.142,.79,V.w)
fill   = split R(.438,.611,B.z)
joint  = split − fill
cement = 1 − R(.032,.279,A.gap)
D      = R(.348,.62,.56 B.y + .29 F.y + .15 S.y)
pore   = (1 − R(.14,.493,A.distance)) R(.68,.931,A.w) D
quartz = R(.671,.923,A.z) (1−cement)
```

D is a local propensity to dissolve. Only susceptible sites near shard centres make pits. Cement occupies the boundaries. Filling a split removes precisely the same amount of open joint. The four stored channels follow, with independent per-voxel variations e₁ and e₂.

```text
fabric = .272 B.x + .203 V.z + .146 F.x + .194 A.z + .113 S.z + .072 e₁
I = .56 quartz + .59 fill
R = fabric − .35 joint − .12 cement D − .54 pore + .159 I
G = 1 − .79 pore − .64 joint − .39 cement D
B_channel = .374 A.z + .219 V.z + .165 B.x + .161 F.z + .081 e₂
A_channel = I
```

Before saturation, taking one unit of open joint to one unit of fill increases height by `.35+.159×.59 = .44381` and cavity visibility by .64. This is close to the .44 relief swing in the planar fracture tile, despite the different equations. The [reader of this volume](terrain.md) can take differently oriented cuts through one network, including offsets towards an observer or light.

## 4. How small features retire with distance

[M3](../../out/studies/ravine-20261228/index.html#3-1) averages the four finer texels for each new planar texel. [M5 reduce](../../out/studies/ravine-20261228/index.html#5-87) averages eight for each coarser voxel. The trace has ten and seven reductions respectively. Averaging retains mean coverage but loses individual extrema. A sharp pinhole can become a faint stain.

[M2, lines 5–23](../../out/studies/ravine-20261228/index.html#2-5) computes new slopes at **every** planar resolution, including the original. For each pair the two components of the first page use RG, those of the next BA. [M20 lines 1263–1278](../../out/studies/ravine-20261228/index.html#20-1263) show how they are read.

| Destination | RG source | BA source |
|---|---|---|
| 15 | 1 weathered stone | 2 moss |
| 16 | 6 sediment | 7 timber |
| 17 | 8 gravel | 9 limestone |
| 18 | 11 tissue | 12 cuticle |
| 19 | 13 aggregate | 14 fractures |

Use H = red, except on moss where H = .63 red + .37 green. At a mip with width W, let `f=1024/W`. Take centred differences with wrapped neighbours. The missing division by two is part of this encoding.

```text
g = (H(x+1,y) − H(x−1,y), H(x,y+1) − H(x,y−1))
k = .009 f^.59    for 1, 2, 9, 13 and 14
k = .009 f²       for the other paired pages
encoded = .5 + .49 g / sqrt(k + g·g)
```

The offset from .5 has magnitude below .49 before quantization. For weak signals, sensitivity is proportional to `1/√k`. At f = 8 the two groups retain about **54% and 12.5%** of their respective base sensitivities to the same small difference. The differences themselves also change after filtering. That is why the .59 group can retain more character in the distance. At the single-texel mip every neighbour is identical. The ideal encoded value is .5, subject to 8-bit rounding.

This treatment addresses one source of harsh detail, the slope of unresolved relief. Silhouette edges, glints, moving particles and partially covered leaves have separate sampling problems. See [camera and history](camera.md).
