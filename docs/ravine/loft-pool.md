[Ravine guide](README.md) · [Reference optics](optics.md) · [Loft lighting](loft-light.md) · [Numerical probes](../../scenes/fern_bank/verify/README.md)

# Fern Bank through the pool

Look up from beside the dace. The canopy fits inside a bright window. Around it the same surface reflects the gravel and ribbon grass below. A ripple can move a branch, replace it with a reflected blade and concentrate sunlight on the fish. Those three effects share the wave field.

## 1. Find the first crossing

In [the gorge](../../scenes/fern_bank/main.loft) (`subject=5`), the camera centre relative to `water_y` selects two secondary views. [The camera](../../scenes/fern_bank/view.wgsl) renders both once per scene sample. For each pupil ray [the interface pass](../../scenes/fern_bank/water.wgsl) compares the first water crossing with the nearest opaque depth. A nearer fish or leaf wins.

| Eye | `Underwater` stores the transmitted view | `Reflection` stores the reflected view |
|---|---|---|
| Above | Downward orthographic colour and vertical depth | Bank from a mirrored camera with an expanded view of the horizon |
| Below | Upper hemisphere from the apparent eye at depth $h/1.333$ | Lower hemisphere from the eye mirrored across the mean plane |

[Nine gravity and capillary waves](../../stdlib/lighting/ripple_focus.wgsl) travel through a sheared current with $\omega^2=9.81k+0.000074k^3$. Projecting the pixel footprint onto each wave vector preserves a crest when the long axis lies along it. At full amplitude the surface fits within ±5.12 mm. Steep rays use four safeguarded Newton steps. Grazing rays search this slab from the eye in steps up to 7 mm, check intervening minima and bisect the first bracket.

An earlier search skipped the first crest on 9 of 64 grazing rays. Its worst range error reached 48.833 mm despite a vertical residual below 0.53 µm. [The revised sweep](../../scenes/fern_bank/verify/README.md#first-water-crossings) found the first crossing on all 960 wave rays checked against a 61 µm scan, including 41 with multiple entries. This check covers $0.027\leq|d_y|\leq0.19$. A narrower excursion can escape either search.

## 2. From the bank

**Refraction.** [The bed](../../scenes/fern_bank/pool.wgsl) covers 9.6 × 19.2 m at 1152 × 2304 texels, or 8.33 mm per side. A dry bank may hide a submerged point from the camera while leaving the bent ray clear. From crossing $P$ along unit direction $D$, compare the sampled vertical depth plus wave elevation with $t\max(0.152,-D_y)$. Take up to 14 steps of 13–320 mm, then five bisections. A missing initial sample uses the camera colour. A failed bracket retains the last sample. Thin stems and overhangs can disappear in this single layer.

**Reflection.** [The mirror](../../scenes/fern_bank/spray.wgsl) decodes forward depth $z_f=0.006/(1.0001-z)$ from `RearZ`. With virtual eye $O$ and forward axis $F$, update the distance to $(z_f-(P-O)\cdot F)/(D\cdot F)$. Keep the best of seven trials. Near the horizon an empty trial can retry at half range. Seven taps gather the bank colour, favouring valid taps at grazing angles.

In the 1536 × 864 `toe/c17.png` study, 20,131 of 175,181 interface pixels projected outside the original frame on the initial trial. The expanded projection originally reported a mean fallback weight of 0.035% before horizon renormalization. The current channel 17 reports the weight after renormalization. With k misses among seven taps and horizon factor h, the pre-edge sky fraction is (1 − h)k/7 when k < 7 and 1 when k = 7. The outer edge then blends toward sky. Channel 17 measures coverage here. It cannot establish that the correct branch reflected.

On the final 960 × 540 pinhole [coverage pass](../../out/studies/fern-bank-20261229/read/sky.png), 46,166 centre rays reached water before their solid surface. For 4,532 of those the old field of view would have missed the initial trial. After the wider projection, depth iterations and horizon correction the average sky fraction in the new frame was 0.0058% over the interface. These are two different quantities. The first is a binary test on one trial and the second is a weight in the final lookup.

## 3. Looking up

[The interface](../../scenes/fern_bank/swim.wgsl) averages the two dielectric Fresnel polarizations. Total internal reflection begins at $\arcsin(1/1.333)=48.606626^\circ$ from the local normal. Transmission carries the radiance factor $1.333^2$ into water and its reciprocal into air. A grazing reflection aimed through the mean plane gets one more crest search over 288 mm, then a mean-plane fallback.

Each hemisphere uses stereographic coordinates proportional to $q_{xz}/(\lVert q\rVert+q_y)$ after orienting its pole upward. A texel stores colour and radial range $R$ from its own camera $O$. Write $a=(P-O)\cdot D$ and $b^2=\lVert P-O\rVert^2-a^2$. Reproject the candidate point after each sphere intersection

$$
t' = \sqrt{\max(0,R^2-b^2)}-a,\qquad
\epsilon = |t'-t|/\max(0.03,t).
$$

Keep the lowest residual in 12 trials. The four colour taps lose weight across a 1.6–5% range mismatch. A clear upper ray sees the sky. A clear lower ray gets eight metres of water with a dark endpoint.

[The 960 × 540 pinhole check](../../tools/loft-verify/fern_bank_views.py) uses 20 mm focal length and −47.5° pitch. In the archived `shafts` frames, channel 19 classified all 518,400 flat rays correctly. Fresnel error peaked at one sRGB code with RMS 0.166. Enabling waves changed 2.301% of the mask.

| Submerged query | Rays | Geometry | Median ε | p90 | p95 | p99 |
|---|---:|---:|---:|---:|---:|---:|
| Transmitted, channel 20 | 257,417 | 90.56% | 0.030% | 0.091% | 0.651% | 16.20% |
| Reflected, channel 17 | 518,400 | 100% | 0.030% | 0.061% | 0.750% | 20.86% |

These percentiles use geometry returns decoded from 8-bit sRGB before the second-crest change. They measure iteration consistency. A low residual can still land on the wrong surface. The long tail makes leaf edges against sky a useful place to inspect motion.

The [final capture](../../out/studies/fern-bank-20261229/notes/views.txt) uses the current water search and planting. The flat mask still matches every ray. Of 257,418 queries through the surface, 94.09% return geometry. For these rays the median, 90th, 95th and 99th percentile residuals are 0.030%, 0.091%, 0.402% and 15.896%. For the 518,400 reflected queries every ray returns geometry. The corresponding figures are 0.030%, 0.091%, 2.956% and 23.074%. Changes in the set of visible surfaces affect these distributions. A correct critical angle does not guarantee a clean reflection. A single depth per direction can hide the surface needed by a ray from another origin.

## 4. What turns the water green

[The palette](../../scenes/fern_bank/valley.wgsl) assigns RGB extinction $\sigma=(1.43,0.814,1.61)$ and downwelling decay $K=(0.674,0.352,0.71)$ per metre. One metre leaves about 24%, 44% and 20% of the original red, green and blue contrast. These are artistic choices.

[The water column](../../stdlib/lighting/water_column.wgsl) weights the endpoint by $e^{-\sigma L}$ for submerged length $L$. Each illuminated interval adds its source times the integral of $\sigma e^{-\sigma s-Kh(s)}$ over submerged distance $s$ at depth $h(s)=h_0-D_y s$. For constant source this is analytic, including the limit $\sigma=K D_y$. Splitting the test rays changed summed scatter by less than $8.95\times10^{-8}$.

The first version seen from the bank took one light sample at the interface for the entire view through water. Both cameras now share a [shaft field](../../scenes/fern_bank/shaft.wgsl) that samples canopy transmission, refracted sunlight and underwater blockers in 4 cm cells. Ripple focusing approximates compression of the refracted beam. On submerged geometry channel 21 shows entry visibility, underwater visibility and a quarter of the focused gain after Fresnel loss. The camera samples up to 114 intervals over 9 m. A ray from the bank starts its integral at the surface. A submerged ray starts at the eye. A forward lobe lights the blue-green water toward the sky. A broader return with weight `.017 + .366 max(0,−d·s)²` approximates fines suspended above the sand. The pigment changes with lateral distance to the bar. Its density and colour are chosen by eye. `silt` scales the scattered light and drifting grains, leaving extinction fixed. [Spray and humid air](../../scenes/fern_bank/spray.wgsl) have separate density fields. Foam brightness and the sun glint are authored additions.

## 5. Follow a silver flank

[Three shoals](../../scenes/fern_bank/fringe.wgsl) each have nine slots for 89–142 mm dace. Set `growth=4` and `shoal=1`. The fish follow prescribed lanes with individual roll and tail phase. [Each mesh](../../stdlib/fauna/river_dace.wgsl) submits 1,152 triangles. For lateral displacement $x(s)$ along normalized arc length, five-point quadrature integrates $\sqrt{1-x'(s)^2}$ to shorten the axial projection during a stroke. The 140 mm probe measured 0.70 mm lateral amplitude at the nose and 8.15 mm at the tail base. Overlapping scale arcs perturb colour and slope. [The silver highlight](../../scenes/fern_bank/surface.wgsl) blends sky and bed light according to the reflected direction and local pigment.

**Diagnosing a white mouth.** Compare `lip` and `snout` at 736 × 414, 73 mm, zero aperture. In channel 16 the red byte identifies the surface and $(256G+B)/2048$ gives range in metres. At pixels (277,230) and (278,230), both tagged as body, codes 369 and 358 revealed a 5.37 mm jump between the far wall and near skin. Channel 11 showed reversed normals. Routing the pole through the same section calculation as the hull closed the gap. Both codes became 358 and pixel (264,232) returned the predicted nose code 361. The captures leave the cause of the missing triangles unresolved.

The lossless evidence lives under `out/studies/fern-bank-20261229/` in the study checkout. In `depth9` and `still9`, nine samples with fresh depth per pupil ray gave identical RGBA across the bank, head, swim and bay views, including the 2 mm pupil portrait.
