# Bark across scales

This plate isolates the trunk shader used at Fern Bank. Four stratified rays per pixel, a fixed seed, a 20 cm radius and an unrolled 40 cm patch give the two materials the same lighting, centre point and physical footprint. North Shore uses the same fibre generator inside its own taper, wound and moss model.

| Earlier tree_bark | fibrous_bark |
| --- | --- |
| ![Earlier blurred plates](../../docs/ravine/figures/bark-previous.webp) | ![Branching fibres and moss](../../docs/ravine/figures/bark-fibres.webp) |

## Reproduce

From the repo root with the lab CLI built, choose an actual local photo path. Append `@x,y,side` to specify a square in the original encoded pixels. The sample below uses the long-fibre study by Nathalia Arantes on Unsplash. All computations run locally. The viewer embeds the selected crops, so keep it private if the inputs are private.

```sh
mkdir -p out/bark
tools/gpu_lock.sh sh -ec '
  for f in 0 1; do
    target/lab/loft render scenes/bark_lens/main.loft --size 512x512 \
      --live fibrous=$f --out out/bark/flat-$f.png
    target/lab/loft render scenes/bark_lens/main.loft --size 512x512 \
      --live fibrous=$f --live sun_yaw=66 --out out/bark/reverse-$f.png
  done
'
uv run --script tools/loft-verify/bark_spectrum.py --out out/bark/index.html \
  "$HOME/Downloads/nathalia-arantes-33IPVbOpcn4-unsplash.jpg@380,1380,2560" \
  --pair Flat out/bark/flat-0.png out/bark/flat-1.png \
  --pair Reverse out/bark/reverse-0.png out/bark/reverse-1.png
```

The HTML file is self-contained. For numerical output use a JSON path. Add `--layers` to include the display planes for the standalone HTML reader. Pass multiple photo crops before the pairs. Click the Fourier image to isolate the corresponding spatial band in all three columns.

Set `curvature=1` and `width=.48` to test a grazing view. Change `width` in metres to inspect a smaller area at fixed resolution. Channels 1 through 5 show albedo, encoded normal, roughness, cavity and moss. For statistics use the lossless beauty renders, without any presentation compression.

## What to predict

The previous material had two linked problems. The bright, broad islands carried most of the contrast, while individual narrow fractures lost their contrast inside the island. Raising the size of a page could preserve that shape even more faithfully. A change in the physical grain field should move contrast from 16–64 px structures to 4–16 px structures, retain some small cross-grain breaks and survive a reversal of the light.

Let the normalized square have N = 512 pixels. Decode sRGB using its linear toe and power 2.4 branch. For linear RGB form

```text
L = log(0.003 + dot(rgb, (0.2126, 0.7152, 0.0722)))
W = hann(x) hann(y)
F = FFT2[W (L − sum(W L) / sum(W))] / N²
P = |F|² / mean(W²)
r = hypot(kx, ky)
E_b = sum(P for lo_b ≤ r < hi_b)
p_b = E_b / sum(E)
A_b = sum(P ((kx + i ky)/r)² in b) / E_b
D = ½ sum_b |p_b(render) − p_b(photo)|
```

The four annuli have edges 2, 8, 32, 128 and 224 cycles per crop. An edge at k corresponds to N/k pixels. The second angular moment treats flipped contrast as the same feature. Its magnitude is axial alignment, and half its phase is the grain angle from vertical. A vertical crack has a horizontal Fourier normal. An isolated sinusoid at 16 cycles gives over 99.9% power in the second band and vertical score ±0.997 when transposed. The inverse views use the original phase, mirrored borders, smooth raised-cosine transitions and a common display gain. The numbers use the windowed, hard-edged annuli above.

| 512 px crop | Log RMS | 2–8 | 8–32 | 32–128 | 128–224 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Arantes, centre | 0.976 | 22.0% | 35.0% | 36.8% | 6.2% |
| Prior, 40 cm | 0.847 | 30.4% | 58.7% | 10.8% | 0.2% |
| Fibres, 40 cm | 1.068 | 17.7% | 34.8% | 39.5% | 8.1% |

| Comparison | Previous D | New D |
| --- | ---: | ---: |
| Centre, 40 cm | .321 | .045 |
| Centre, reversed light | .323 | .082 |
| Centre, wrapped trunk including the background | .302 | .067 |
| Upper crop (0, 0, 1280), 20 cm | .343 | .121 |
| Lower crop (2240, 3968, 1216), 19 cm | .450 | .233 |

These are relative scales. No ruler appears in the photo. The two unseen regions keep the same ratio of source pixels to model width as the fitted region. They share the same photograph and are not independent species tests. Comparing those tighter crops against the unchanged 40 cm framing actually favours the previous shader. Their shares in the third band are 22% and 21%, compared to 29% and 28% in the matched new frames. The finest band still aligns too strongly in the centre view, 0.66 versus 0.45. Overall log contrast is also high. The spectrum measures the lit image and loses phase, so a low D alone cannot establish realistic fissures or recover physical depths.

## From measurements to a material

The target is a branching fibrous surface. The other six macros include other structures such as peeling sheets, horizontal wounds and moss. They are available as separate controls. An average of all seven would suppress directionality.

* Embed circumference and station as (R cos θ, R sin θ, z) and bend the angle and station with a shared, differentiable displacement. This closes the U seam and keeps the fibres moving with their trunk.
* Split bundles along narrow Gaussian troughs in two warped fields. Parent and daughter bands use transverse and longitudinal rates of (18.7, 4.15) and (78, 22) per metre. These are noise scales. They have broad spectra. They were fitted by comparing rendered images, without assuming an exact sinusoidal wavelength.
* In a footprint with field variance v, a Gaussian of squared width a has mean sqrt(a/(a+v)) exp(−f²/(2(a+v))). Differentiate that mean for resolved relief. The squared derivative uses the Gaussian with half the squared width. Subtract the resolved slope energy from the estimated second moment before adding the remainder to roughness.
* Reuse the bent field for splinters. Cross-grain breaks, worn lips and younger bark expose a mix of gray and rust. The parent and daughter depth coefficients are 7.8 and 2.05 mm before age and local modulation. These are artistic choices. Moisture and recesses favour moss. The material remains procedural and ships without photos.
* North Shore pulls screen derivatives back to the stem chart with its dual tangent basis, evaluates at up to two positions on the footprint and transforms the slope back before mixing raw moments. Its own growth pass handles moisture and moss. The fallen log and cut ends keep their separate materials.
