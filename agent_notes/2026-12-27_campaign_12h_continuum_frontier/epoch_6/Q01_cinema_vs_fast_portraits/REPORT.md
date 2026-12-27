# How far does light move a locked portrait?

[Elba and age 78](same_head_plate.webp) · [D06](analytic/paired.webp) · [Fits](lessons.json) · [Locks and hashes](paired_states.json) · [Predictions](DESIGN.md)

**Four 1024² CPU references at 64 spp, two 32 spp streams each.** No denoising or grade adjustment. The 8 ms Metal gate and blind verdict remain open. No GPU runs were made in this lane.

## What to transfer to E08

| Region, ranked by absolute change | Cinema − fast Y | Isolated contribution Y | Reverse RGB error reduction¹ |
|---|---:|---:|---:|
| Beard and hairline | +0.028844 | +0.064832 from ≥2 fibre encounters | 13.31% / 43.68% |
| Socket and lips | −0.026957 | +0.004280 after the first vertex | 6.07% / 8.59% |
| Skin at socket and fold | −0.024772 | −0.012858 from 3–40 mm blockers | 37.46% / 37.58% |

¹ Component RMSE against zero prediction, [Elba](component_crops/elba_reverse_ablations.webp) / [elder](component_crops/elder_reverse_ablations.webp). Gains fit only forward views. Masks and path groups overlap.

**Start with visibility.** A brightness-only fit increased Elba reverse error by 3.83%. The [directional estimate](directional.py) uses nine depth taps per lamp and RGB gains −1.073, −1.132, −1.131. Its reverse results above are exploratory because the first failure prompted the design. Avoid counting existing key shadows twice. E08 reverses subject IDs and changes the gate to 284 mm, centre and lighting. Restore the comparison rig before testing switches.

The [Elba](component_crops/elba_turn_ablations.webp) and [elder](component_crops/elder_turn_ablations.webp) crops show warmer bounce within darker cavities. Socket detail deepens but the eyes lose sparkle. Groom spacing and painted folds persist. Bright strands against a dark crown remain conspicuous. Hair split noise is 0.0522 RMS Y. Regional means do not establish pixel convergence.

## Locks and limits

| View | Q01 subject | Yaw | E07 subject | Light blend |
|---|---:|---:|---:|---:|
| Elba | 0 | +28° | 0 | 0 |
| Age 78 | 1 | +8° | 2 | 0.86 |
| Elba reverse crops | 0 | −39° | 0 | 1 |
| Age 78 reverse crops | 1 | −37° | 2 | 0.14 |

* E07 uses 318 mm at (0,274,70) mm, elevation tangent 0.044, time 0, clay 0, speech 0 and no water. Fast RGB8 matches the archive. [Both modes](primary_checks.json) agree on 96,875 projected points and 140,197 bound knots per view, with zero pigment differences at 2,074,272 opaque samples. [4,194,304 centre rays](accel/check.json) had zero owner errors and at most 0.006958 mm depth error. All 4,949,024 primary crop pixel-batches matched full-frame RGB exactly.
* [The engine](stdlib/engines/continuum_cinema.loft) packs five film rows in one binding. [The scene](q01_cinema_vs_fast_portraits.loft) supplies the posed world. [Transport](transport.inc) uses PMJ02, shadowed 100 mm discs at 1 m, power MIS, dual GGX, Snell and Fresnel, Chiang scattering, eight vertices and roulette after three. Disc radiance uses 101× the donor coefficients including E07’s 1.07 rim factor. Environment fill is approximate.
* The 21.5% skin branch uses 1.18 mm mean free flights and signed exits. Of 6,676,626 recorded exits, 71.48% exceeded 1.9 mm. Another 2,512,479 attempts (27.34%) were absorbed without a usable exit, biasing brightness downward. Filtered hair lacked a centre chord at 887 Elba and 1,396 elder pixels.
* [D06](analytic/README.md) uses the original 302 mm rig, bare and dressed. All 2,097,152 opaque depths and owners match. D08’s sculpt changes the silhouette, so the plate retains D06 fast controls.

## Reproduce from the Loft root

```bash
Q=out/campaign_12h_continuum_frontier/epoch_6/Q01_cinema_vs_fast_portraits
bash "$Q/verify.sh"                 # CPU and offline checks
```

Add `rebuild` to regenerate the tree, CPU kernels and missing films. [Raw layout and guard history](raw_film/README.md). Offline checks found no holes, 14/14 deterministic passes, 7 buffers including parameters and zero workgroup bytes. All 4,208 restart probes passed. Progressive and streamed 128 spp means agreed within 5.97 × 10⁻⁷ over 528 probes.

### Apple M4 Metal orchestrator only

```bash
bash "$Q/metal.sh" stills          # E07, Q02, Q01 lossless check
bash "$Q/metal.sh" profile         # official moving Q02 pair
bash "$Q/metal.sh" control         # standalone mode 0 diagnostic
bash "$Q/metal.sh" cinema 64       # 16 progressive batches
bash "$Q/metal.sh" cinema 128      # 32 progressive batches
bash "$Q/metal.sh" linear 64       # checked RGB f32 batch export
bash "$Q/analytic/metal.sh" 64     # D06, both states
```

[metal.sh](metal.sh) sets Metal, f32 and det-only. It uses `--live mode=1 --live spp_batch=4` and `--repeat sample_cinema..sample_cinema=16` or 32. Device byte export remains unverified. Profile uses `tools/gpu_lock.sh --zero-contention`, `--set` and no pinned time. Require three clean 300-frame blocks per subject after 30 warmups at 60 Hz. Compare the worse median rank-285 GPU span to 8 ms. Reject either load control outside (0,1.10] ms. Reuse qualifying Q02 receipts. The existing half-precision trace is ineligible. D08 owns analytic timing.

Give five independent viewers separate [unlabeled packets](review/) and [ballots](review/ballot.csv) before showing crops. Keep the key private. The audit’s model-limit verdict is overturned at 8.3 or above, supported below 7.9 and unresolved between. Require four preferences. Ratings and recovery toward 9.5 remain empty.
