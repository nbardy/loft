# Fern Bank numerical probes

From the Loft root with a lab build of loft-tools, run both commands in sequence.

```sh
tools/gpu_lock.sh target/lab/loft-tools dump scenes/fern_bank/verify/main.loft \
  --size 16x16 --skip-render --table Measurements=out/studies/fern-bank/checks.f32
uv run --no-project tools/loft-verify/fern_bank.py out/studies/fern-bank/checks.f32
```

A single dispatch writes 4,380 pairs of float4 (140,160 bytes). The scorer checks
every value for finiteness, prints bounds and exits nonzero on a miss.

* Each of 256 binary blocks should match the mean first hit on 24 directed axial
  rays. RGB identifies the child coordinates so swapped colors are observable.
* At 128 equator nodes, fixing joint strength at one and changing only fill
  should raise unfiltered dry relief by 3.60 mm and cavity from 0.50 to 1.
* The 80-cell stone should close at all 972 shared edge samples. At 256 roots
  on both triangle orientations, position should agree within 2 µm and the
  unit normal within 0.00003 of normalized barycentric interpolation.
* On the same full-detail surface, compare the analytic normal with centred
  differences at two spacings. Require at least 120 of 128 pairs to agree
  within 0.10° before scoring those points against a 0.25° maximum error.
* At the front centre the open joint should retreat 187.97 mm from the cleaved
  block. Five rows higher the overhang should face down with normal Y below −0.6.
