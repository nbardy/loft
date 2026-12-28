# Fern Bank numerical probes

From the Loft root with a lab build of loft-tools, run both commands in sequence.

```sh
tools/gpu_lock.sh target/lab/loft-tools dump scenes/fern_bank/verify/main.loft \
  --size 16x16 --skip-render --table Measurements=out/studies/fern-bank/checks.f32
uv run --no-project tools/loft-verify/fern_bank.py out/studies/fern-bank/checks.f32
```

A single dispatch writes 42,424 float4 pairs (1,357,568 bytes). The
scorer checks every value for finiteness, prints bounds and exits nonzero on a miss.

* Check both standalone bridge key 17 and the valley key 117961 (scene seed
  17 plus 184 × 641). For each, expect 12,288 finite triangles with positive
  area, downward caps, unit vertex normals and exact position and normal
  agreement on all paired edges. Include the periodic wrap and fold each
  buried fan into adjacent pairs. At 64 roots per bridge expect no more
  than 8 µm of position error and 0.00003 of normal error.
* For an orthographic view down local −Z, intersect each submitted triangle
  with horizontal scan lines. The innermost hits across the whole depth
  give the clear widths. Before relief the opening is 1.48 m wide at Y=0.
  Expect about 1.35, 1.15 and 0.55 m after relief at local heights 0, 0.6
  and 0.9 m, and about 1.14 m of clearance above Y=0 at X=0.18 m. These
  measurements exclude the riverbed, other stones and plants.
* At 32,768 signed coordinates with independent seeds the cubic lattice
  field should retain mean squares .160354 for value and .584715 for
  each derivative within 4%. A centred 1/1024 step checks the gradient.
* Each of 256 binary blocks should match the mean first hit on 24 directed axial
  rays. RGB identifies the child coordinates so swapped colors are observable.
* At 128 equator nodes, fixing joint strength at one and changing only fill
  should raise unfiltered dry relief by 3.60 mm and cavity from 0.50 to 1.
* For both forms 2 and 3 the stone should close at all 972 shared edge samples. At 256 roots
  on both triangle orientations, position should agree within 2 µm and the
  unit normal within 0.00003 of normalized barycentric interpolation.
* Compare analytic normals to centred differences at two spacings. Keep
  stencils agreeing within 0.10°. On form 3 also skip points where opposing
  one-sided estimates differ by over 0.50° across a facet edge. Require at
  least 120/128 and 70/128 retained respectively, with at most 0.25° error.
* At the front centre of form 2 the joint should retreat 187.97 mm from the cleaved
  block. Five rows higher the overhang should face down with normal Y below −0.6.
* At the same bearing on form 3 the wall plane wins. Coarse, middle and fine
  chip values of −0.404169, −0.092601 and 0.208987 give 684.435 mm before
  spalling. The chisel removes a fraction
  `0.125 × (1 − 0.19/4 + 0.49 × 0.486521) × (0.64 + 0.36 × 0.678919)`.
  Expect a 13.166% recess to 594.326 mm, with opposite slopes one row either side.
* For the 48 sector directions, cosine convolution should scale constant,
  linear and trace-free quadratic terms by 1, 2/3 and 1/4 respectively.
* Compare 128 crust gradients with 61 µm centred differences at footprints
  of 0–56 mm. Above 46 mm both relief and gradient should vanish. At 80 wet
  and dry sites, check the film normal, roughness and slope left after
  subtracting the fraction of rock slope followed by the film.
