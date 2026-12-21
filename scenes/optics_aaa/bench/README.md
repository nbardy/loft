# Optical bench

From the checkout root, run `uv run --no-project tools/loft-verify/optics/bench_aaa.py aaa fast caustic`.
The script acquires a GPU burst for each render. The default output directory
is `~/git/loft/out/optics_library_aaa`. Lossless intermediates stay in
`out/bench_aaa`. The two views share a camera, focus plane, exposure,
depth-gated wrap and film curve. The caustic view isolates the condenser
contribution including secondary paths.

The 190 × 61 × 48 mm bracket carries four hollow tubes in stepped ferrules.
The 50 mm gauge on the face has 1 mm graduations. The polished green glass
rests on the 20 mm tile grid. The checker is visible through the glass,
while its upper facet reflects the tubes.

The condenser launches 2,097,152 packets in 256 bands. The unperturbed
550 nm ray enters the front plane at (19, 28.8, 79) mm with direction
proportional to (0.675, −0.126, −1). Snell refraction through the two
parallel faces gives (56.13, 21.87, 4) mm on the front steel. The finite
stop also lights the stepped facets. The 64 × 60 mm receiver covers the
front face between x = 18 and 82 mm. Only its flat, oxide-bearing surface
reads the chart. The eye estimator excludes the condenser.

The 96-sample mode samples wavelength-dependent refraction, RGB Beer
attenuation and anisotropic GGX paths with up to 12 events. The 4-sample
mode uses a representative green IOR, deterministic transmission and
four stratified GGX normals. It approximates remote reflections with
studio cards and limits non-glass continuation to two surfaces. The
rough receiver uses a wider depth and normal guided reconstruction.
These are sample settings. The shared GPU runs do not certify frame time.
