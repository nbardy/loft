# D01 · Certified 3D overhangs

**CPU Gate D passes on the declared suite.** Six programs occupy **96 × 64 = 6,144 bytes** including headers. Every program retains exactly four ordered axial events on a 32-pixel line plus a center ray at all four geometric prefixes. The frontmost hit, interior gap and second solid are certified independently. Metal correctness and timing belong to D02 and remain open.

[Proof plate](d01_3d_overhang_proof.webp) · [Theorem D1](D1.md) · [Metrics](metrics_d01.json) · [Per-ray brackets and outline strips](certificates.json) · [Packed table](tables/d01_programs.bin) · [WGSL](d01_overhang_sdf.wgsl)

![Front, oblique, side and depth sections](d01_3d_overhang_proof.webp)

## What changed

C3's `geometry` solves `hypot(z,e) − e − b(x,y) = 0`. It forces the two surfaces to be mirror images and the intervening solid to be one interval. Changing the relief or taking finer spline samples cannot create a second interval. This also ties side views to the same projected features. D01 evaluates spatial primitives before projection. Offset caps overhang finite hexagonal prisms, tapered tubes fork in depth, a rounded frame surrounds a cut recess, and a separate thin roll projects over a hollow vault. All three finer bands change the scalar field itself. The control disables them to preserve exact roots.

The inherited pieces are signed-distance bounds, compact polynomial smooth booleans, interval arithmetic and Lipschitz exclusion. D01 combines a fused leaf/reduction record, a self-contained per-program slope budget, independent certification of the entire ray complement and a projected-strip check that includes openings.

## Results

For the center ray, x = 0 and z decreases from +2 to −2. At the four depths below the state changes from air to solid to air to solid to air. Depths are rounded display values. Gap lower bounds are truncated down. Outline columns give upper bounds in pixels rounded up.

| Slot and program | Base / records | y | z₁ | z₂ | z₃ | z₄ | Gap ≥ | +63° | 90° |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 · Stepped basalt | 0 / 21 | .120 | .59351 | .13611 | −.13258 | −.58982 | .26869 | .01954 | .02930 |
| 1 · Forked tree | 21 / 22 | −.790 | .80004 | .47142 | −.38703 | −.74925 | .85844 | .02076 | .01832 |
| 2 · Hull intake | 43 / 18 | .240 | .61163 | .23307 | −.29571 | −.53479 | .52878 | .02930 | .01954 |
| 3 · Thin lip | 61 / 17 | .115 | .56429 | .44432 | −.14473 | −.67996 | .58904 | .01343 | .01709 |
| 4 · Rhino plate and horn | 78 / 14 | .130 | .68228 | .57905 | .27682 | −.63186 | .30222 | .01343 | .01832 |
| 5 · Torus, ball and cut | 92 / 4 | .000 | .78125 | .46875 | −.46875 | −.78125 | .93749 | .02930 | .03663 |

* **792 ray/prefix cases, 3,168 events.** Two traversals agree in count, order and overlapping enclosures. Zero unresolved cases, missed first hits or skipped gaps. Worst absolute field residual at the cone midpoints is 2.905 × 10⁻⁸ or less. Adjacent x spacing is 2.4/512. The repeated control prefixes are identical by design.
* **24 analytic stress rays.** The exact solver isolates 44 crossings and 8 even contacts, including a quartic contact and the two simultaneous crown contacts. Offsets of ±2⁻⁴² distinguish grazing, near misses and close pairs. The narrowest analytic air gap has a certified lower bound above 4.76837 × 10⁻⁷.
* **Off-grid slit.** An in-memory change to the control cutter makes a gap exactly 2⁻²¹ wide, centered at z ≈ 0.031415928. Both general traversals isolate all four events without the analytic solver. The cone and natural-interval lower bounds on the slit are 4.1723 × 10⁻⁷ and 4.7637 × 10⁻⁷ respectively. The packed table is unchanged.
* **Four open passages.** A cover of 82 closed boxes proves positive field throughout two finite-width channels between the roots and two through the intake over z ∈ [−2,2]. The smallest field lower bound exceeds 0.0002378. The full cross sections are in the `daylight` entries of the metrics.
* **152 full scanlines, 344 outline points.** The worst certified error bound is 0.036622 px at 1024 px per 2.4 model units. The comparison covers both exterior and interior boundaries on those rows at 63° and 90°. The plate uses illustrative CPU shading with filtered normals. Its pixels have no role in the measurements.
* **49,152 interval boxes** across six programs and four prefixes, seed 101. Two endpoints per box passed containment and slope checks. Five malformed inputs were rejected. [WGSL validation](wgsl_check.json) and the [offline import probe](loft_check.json) pass with zero domain-name matches, one read-only storage binding and no static diagnostics.

## D02 handoff

Use [d01_probe.wgsl](d01_probe.wgsl) and [d01_probe.loft](d01_probe.loft) as the checked import and table example. The probe only exercises the interface. Bind `D01Nodes` at group 1 binding 0 as 384 vec4f rows, little-endian binary32. The first three programs are the triptych in order. Resolve `geom::d01_base(slot)` once per instance. Pass that **record** index to `geom::d01_field(base,p,bands)` and `geom::d01_normal(base,p,bands,h)`, with bands from 1 to 4 and h positive. Use the validated table. All positions share a right-handed frame with +Y up and the front camera on +Z.

Each record has four vectors H, A, B, C. A program starts with H = (0, count including header, global L, 0), A = (twist, bend, 0, 0), B and C = (band 2, 3, 4, 0) amplitudes and frequencies respectively. Remaining records have H = (kind, op, k, 0). Op 0 pushes, 1 unions, 2 intersects, 3 subtracts the right operand. Each leaf supplies that operand directly. Kind 6 pops it from the stack for a nested reduction. Stack capacity is eight, with exactly one result. A.xyz is the center or start. C.xy tilts local y by subtracting the weighted x and z offsets.

| Kind | A.w | B.xyz | B.w |
|---|---|---|---|
| 1 · ellipsoid | 0 | semi-axes | 0 |
| 2 · rounded box | round radius | core half-size | 0 |
| 3 · tapered capsule | start radius | relative endpoint | end radius |
| 4 · hexagonal prism | field offset | apothem, half-height, 0 | 0 |
| 5 · torus around Y | minor radius | major radius, 0, 0 | 0 |

The CPU proof covers the real field defined by the packed data. WGSL evaluates in f32. `d01_step(base,f,eval_error)` needs a valid bound on position and field error in field units, plus guarded ray advancement. A zero proposal requires refinement. D02 must establish its own device arithmetic and visibility tolerances. A same-sign zero outside the analytic specialization can remain unresolved. The verifier fails on unresolved input, and a finite scanline suite cannot establish a bound on untested views.

## Reproduction

From this directory on the campaign Mac, run the following in order.

```sh
bash cpu.sh verify_d01_overhangs.py
bash cpu.sh proof_plate.py --gray
```

The wrapper uses the read-only global light-slot lock from Lane 33, lane-local scratch and scheduler records, and one CPU core. The verifier packs and reads the binary, runs both requested Loft checks, builds [the independent binary64 interval evaluator](oracle.cpp) with contraction disabled, and writes the evidence. [The exact control solver](analytic_controls.py) uses integer radicals. In `certificates.json`, the first x is the center and the next 32 are adjacent pixel centers. A bracket is [low z, high z] in front-to-back event order. Each outline row stores [y, candidate u, oracle low u, oracle high u, error bound in px]. No GPU job ran.
