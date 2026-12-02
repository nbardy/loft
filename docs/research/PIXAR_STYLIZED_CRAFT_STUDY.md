# Four finishes for the block golem

## V2 refinement checkpoint

The metal study uses the rc20 scenes and the pinned lab binaries. Clay and ceramic now share the library’s irregular polycrystal bisectors on a bent chart. The clay face carries an adze scoop, wire rake, thumb impression and 3.5 mm flame incision. Gouache sweeps across panel edges and breaks away at chipped lips. Felt gathers crossed tufts into 390 and 535 mm color zones. The wax has amber and burnt-honey growth layers and a 4.65 mm incised flame.

### Three completed native rounds

The first round removed the continuous courses but gave the 1800 mm felt only 39.0% meso power. Shorter folds and crossed locks restored 76.3% in round two. The third round shifted the broad clay wash into hue, strengthened its adze planes and softened the wax body highlights. The table records the complete third-round plate. Subsequent native tool-width and placement sheets are scored separately.

| Finish | Round 3 meso power, 480 / 1800 mm (%) | V1 maximum FFT peak, 480 / 1800 mm (×) | Round 3 maximum FFT peak, 480 / 1800 mm (×) |
| --- | ---: | ---: | ---: |
| Clay | 71.34 / 76.79 | 260.06 / 2848.33 | 16.31 / 16.95 |
| Gouache | 71.49 / 67.79 | 94.34 / 379.46 | 8.95 / 13.74 |
| Felt | 91.18 / 76.33 | 13.58 / 71.42 | 11.46 / 11.09 |
| Wax | 84.24 / 74.48 | 11.78 / 35.12 | 6.76 / 17.09 |

Each cell is 1200² at the same chart origin. Decode the lossless pixels to linear Rec.709 luminance and take the central 1080². Remove the Hann-weighted mean and apply a separable Hann window. Integrate 30–250 mm power relative to all non-DC power. For each individual-bin maximum in the same band, compare to the median power within max(1.5 bins, 10% of radius) and 60° of its conjugate axis. Exclude the two-bin skirts around both peaks. Use the full annulus when fewer than 24 sector samples survive.

### Optical probes and final selection

On the fourth-round source the largest 1200² to 300² linear specular shift across all twelve cells is 0.86%. The golden-hour felt rim averages 0.0674 with sheen and 0.0369 with it disabled. With wax SSS weight 0.87 and clear to cloudy radii of 11.4 to 4.6 mm, the thin and thick wedge bands transmit 0.1082 and 0.0221 linear luminance (4.90×). Both bands return zero with SSS disabled.

The gouache brush-width, felt and wax-polish selections have each passed the 12× individual-bin limit at 480 and 1800 mm. Clay placement and the combined final plate still need native confirmation. The labeled third-round matrix, lighting and comparison proofs are in `$OUT/evidence/r3/review-exports/`. Both production smoke scenes passed `loft check` and all 698 fixtures gave the expected result in Earley and llguidance.

## V1 archive

The open flame cuts shallowly into the cheek block and glows honey-gold in the wax. Under the film key, the same sphere shows a broad limestone shoulder, a narrow reflection across painted teal, and a soft green wool crown. The back rim separates the wool silhouette and lights the thin end of the wax wedge. At 1800 mm the wax reads as variegated stone. The flame is clearest at character and hand-lens widths.

### Measured scale response

| Finish | 30–250 mm power, 480 / 1800 mm (%) | 1–8 mm power, 96 / 480 / 1800 mm (%) | 4× specular drift, 96 / 480 / 1800 mm (%) |
| --- | ---: | ---: | ---: |
| Clay stone | 76.9 / 70.8 | 24.1 / 3.6 / 1.6 | 0.07 / 0.31 / 0.07 |
| Gouache ceramic | 83.0 / 77.3 | 1.7 / 1.8 / 1.5 | 0.06 / 0.44 / 0.36 |
| Plush felt | 94.1 / 90.7 | 1.9 / 0.7 / 0.2 | 0.42 / 0.40 / 0.38 |
| Wax rune | 82.8 / 73.8 | 2.3 / 1.6 / 0.8 | 0.28 / 0.06 / 0.28 |

Each 1200² cell shares the origin, exposure and lighting. Pixel pitches are 0.080 / 0.400 / 1.500 mm. Bake pitches are 0.078125 / 0.390625 / 1.464844 mm across the 1.25× overscan. Decode the lossless photographs to linear Rec.709 luminance, inset each edge 5%, subtract the Hann-weighted mean, apply a separable Hann window and divide radial-band Fourier power by total non-DC power. All eight wider cells exceed 65%. Inverting the studio tone curve before the same calculation yields 71.12–94.05% with zero clipped channels.

For drift, isolate GGX, coat and fibre reflection before display mapping. Compare area-weighted means over the same central rectangle at 1200² and 300². The largest absolute change divided by the native mean is 0.44% against a 1.5% limit. At 96 mm the albedo-only 1–8 mm band spans 0.051 / 0.026 / 0.044 / 0.053 peak-to-peak linear luminance in row order, measured in the central half of the windowed interior.

### Optical controls

- **Clay and glaze.** EON diffuse leaves the rake and fingerprint legible on the stone. Ceramic coat coverage reaches 0.58 at roughness 0.34, falling to zero on bisque. Under the film key the inner sphere averaged 0.0681 linear luminance with coat and 0.0594 with coat disabled at fixed base roughness.
- **Felt.** Olive seams warm the mint crowns. The OpenPBR LTC fibre lobe uses roughness 0.57. Golden-hour sphere pixels with geometric N·V below 0.40 averaged **0.0825 with sheen and 0.0409 without**. The corresponding inner-sphere means were 0.0374 and 0.0280.
- **Wax.** SSS weight is 0.87, radius is 8.5–12.5 mm and emission is zero. Front-face wedge bands 3.8–6.6 and 12.4–15.2 mm thick transmitted **0.1350 and 0.0371**, a **3.64×** ratio. Both returned 0.0000 with zero SSS. Fixing radius at 8 and 14 mm moved thick-band transmission from 0.0232 to 0.0534. The metric integrates the traced oblique light path. For a quiet honey face the variance fold predicts roughness 0.18715 / 0.18737 at nominal stratum pitches 0.04 / 0.08 mm. The measured minima were 0.18717 / 0.18735.

### Six native Metal rounds

1. The first arches repeated on every panel. Ceramic reached only 58.7% / 63.1% meso power.
2. Varied block lengths, opened the flame carving and replaced alternating jade stripes with cloud pockets. Ceramic still spent 34.5% of its 480 mm power on 8–30 mm details.
3. Lowered and widened the ceramic bevel and deepened the teal stroke. Meso power rose to 83.0% / 77.6%. Bent wool staples still looked like rows of stitches.
4. Crossed the staples and moved the wax carving 17 mm toward the visible sphere face. The flat studio's grazing strip exposed excessive scratches.
5. Shortened and localized the frosting, separated olive from mint and bounded roughness in the deepest tuck.
6. The brush chart restarted at tile edges and drove a narrow stripe to roughness 1.0. Continuous physical coordinates for the fired-clay grain brought native ceramic roughness to 0.470–0.600 while the paint still ends at the bevel.

Reviewed quarter-size and grayscale sheets and 1:1 center crops [505,695) × [505,695) across all widths. The native reference was the amber eye and dark socket in the Queue 9 comparison, [342,545) × [239,414) of the 2048 × 1024 plate. It supplied the value hierarchy. Its physical width is unknown.

The rc17 binaries rendered checked scenes in serialized Apple M4 Metal bursts capped at 90 seconds. The flat controls are `specimen` and `width_mm`. The lighting columns use `light_rig` 2, 1 and 3. Round graphs, native crops and probes are in `$OUT/evidence/`. Both smoke scenes passed `loft check`. All 686 Earley and llguidance fixtures matched expectation. Two stock jade views and flamed granite matched rc17 pixel-for-pixel. Coastal granite differed by one 8-bit channel level at one of 102,400 pixels.
