# V03 · Under the canopy

[Proof plate](v03_silvan_profile_proof.webp) · [Hero](proof/hero.webp) · [Profile](proof/profile.webp) · [Scene](v03_silvan_profile.loft) · [Metrics](metrics_v03.json)

V02 is the archived Metal capture. V03 is a CPU replay of the scene's WGSL functions, packed meshes, ordered fibers and half-float color targets. Metal subpixel snapping, live p95 and an independent visual score remain open. The archived 60-frame V02 run measured **4.80 ms median and 5.81 ms p95** on uncontended Apple M4 Metal.

## How to read the fit

| 29° trace | V02 RMS | V03 RMS | Reduction |
|---|---:|---:|---:|
| Nasal bridge to underside | 7.64 px | 3.83 px | 49.9% |
| Far cheek to chin | 20.80 px | 4.20 px | 79.8% |

[Photographic traces](proof/curves.webp) show V02 on the left and V03 on the right. Gold follows the supplied still. Cyan follows the projected mesh. Both share a frozen 29° camera, 0.68 photo pixels per scene pixel from the outer canthi and one eye-midpoint registration. The nose follows the midsagittal crest to its underside. The far lower contour follows the rightmost triangle intersections from photo row 440 through 585. Compare 65 equally spaced arc fractions per trace. These are in-sample errors against manual landmarks. The nose ridge is estimated from a light-to-shadow turn and the photograph supplies no 75° depth ground truth.

At 75° inspect the profile and clay together. The tip receded 4.16 mm. Bridge deviation from a straight chord fell from 1.85 to 0.77 mm RMS. Between the midplane samples nearest depths 110 and 78 mm, the underside now rises 2.38 mm toward the throat. It previously dropped 9.04 mm.

## What changed

- The refit preserves V02's local relief, raises the cheek, rolls the parted lip edges and carries the jaw into the neck along the sternocleidomastoid. Freckles, grazing fuzz and woven collar stitches break up the broad planes. Two pixels span 0.566 mm at the face, so the smallest detail is filtered.
- The eyes use E06's approach to lid contact. The convex corneas meet recessed pink ducts and curved tear surfaces. The lids carry 186 upper and 102 lower curved lashes across both eyes. Another 648 fibers form the brows.
- The scalp fades to zero density around the ear. The alternating braid stays within 6.72 mm of the scalp. Two loose locks frame the cheeks. The 35° ear retains V02's measured cartilage paths. At 55° the backlight raised mean linear red by 0.175 in the upper ear and 0.032 at the root, including rim light.

## Offline checks

Both [WGSL validation](wgsl.json) with holes forbidden and [Loft offline validation](check.json) passed. All ten passes declare `det`. Peak usage is four storage buffers per stage, 0 B workgroup memory and 45.41 MiB in tables. The schedule retains a dedicated 1024² `rgba16f` Fiber target. Geometry fell from 219,065 to 193,984 body triangles and 120,621 to 99,211 groom triangles.

The two hero replays matched bit for bit. All ten replays completed without fragment pool overflow. In the hero frame, 594 pixels showed tear film or duct and 21 showed a bright corneal glint. The groom checks found zero ear contacts and zero scalp crossings along the first 10 mm of 1,085 forehead guides.

**Review at native size.** Some crown strands and the far tendril still form more regular groups than in the photograph. The 75° clay view shows slight shadow banding beneath the jaw.

## Reproduce

Run from the repository root with the local campaign data and built Loft CLI. The offline script uses the single-core light slot for every Python job.

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/V03_silvan_profile
bash "$D/verify.sh"
```

### Metal orchestrator only

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/V03_silvan_profile
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[metal.sh](metal.sh) locks each job and creates a fresh evidence folder inside V03. Capture writes five time-zero frames and a second plate. Profile requires an exclusive window, currently disabled by the host's shared policy. Each of three blocks per yaw uses Apple M4 Metal, det-only f32, 1024², immediate timestamps, 30 warmup and 300 measured frames with the 60 Hz clock advancing. Every block must be uncontended and its 285th sorted GPU frame span must be below 6 ms. See `metal/profile.*/timings.json` after profiling.
