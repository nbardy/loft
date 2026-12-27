# Under the Root Cathedral · W06

[Scene](w06_flagship_living_world.loft) · [Proof plate](hero.webp) · [Five-second take](crossing.mp4) · [Path controls](path_controls.json) · [Metrics](metrics_w06.json)

**1536 × 1024 CPU preview. Metal timing and visual acceptance remain open.** The replay translates the scheduled WGSL to f32 with perspective rasterization and half-float targets. All [120 distinct AV1 source frames](clip_receipt.json) at 24 Hz returned both reflections. The light tests sample 60 Hz.

## What to inspect

- [Wide](proof/wide.webp) shows bent distant trunks, a continuous rear arch, wet mossy basalt and two boot wakes. Each sole sits 14 mm below the waterline.
- [Portrait](proof/portrait.webp) and [clay](proof/clay.webp) share a lane-local head. The mouth corners differ by 0.011 mm in height, with a central gap of 0.23 mm. A raised undercoat and 736 fine roots fill the hairline. Splines round the shoulders. Some side locks still look ribbon-like.
- [Bank](proof/bank.webp) shows a tapered jaw, swept horns and an articulated tail. One clock drives the analytic flight geometry, sun chart and reflections. The scout competes in the same eye depth test. The 12-band pane product converts to RGB once. Overlapping membranes share the first sheet depth for their combined attenuation.

## Evidence

[WGSL](wgsl.json) and [offline checks](offline.json) passed. All 17 passes declare determinism. Peak storage is five buffers including live parameters, with 0 B shared memory, zero species tokens and a dedicated `rgba16f` Fiber target. The Q02, K02 and A06 modules match their donors.

| CPU test | Result |
|---|---|
| Phase 0.5, direct loss above 0.02 behind spars | 51,028 cheek and 7,149 ear pixels in portrait. The wide effect is small at 22 cheek and 36 stream pixels. |
| First clear over 300 poses | 58 cheek, 49 ear and 102 stream releases matched the control immediately. Tests use fixed receiver sites and require a clear 5 × 5 neighborhood. |
| [Mirror](proof/no_mirror.webp) | 15,373 scout and 27,217 membrane samples returned. Removing flight from the mirror changed 34,850 pixels, zero above water. |
| [Shutter](proof/shutter.webp) | Zero direct residual. Camera hits matched across controls. Repeated wide RGB matched byte for byte. |
| Flight | Lowering the bank corrected a 121 mm wingtip intersection. Minimum sampled spar clearance to fixed sweeps was 3.71 mm over 301 poses. All 108,360 panel probes hit. |

V04's contended 12.775 ms wide p95 included landscape shading in the mirror pass. W06 separates it. Only visible water triggers reflected traversal, giving 526,788 rays in wide and zero in portrait. Base air steps fell 64% to 3,964,928 before edge and figure work. A 1.5 ms saving remains unverified.

## Commands from the checkout root

```bash
W=out/campaign_12h_continuum_frontier/epoch_6/W06_flagship_living_world
bash "$W/cpu.sh" verify.py
```

Add `--stills` to skip the clip. The verifier runs `wgsl-check --forbid-holes` and `check --offline --json`. [Shots](shots.tsv) records clay, phase, view and wing mode. Views 0–2 select wide, portrait and bank. Wing modes 0–2 select transmission, opacity and removal from the sun path.

### Apple M4 Metal · orchestrator only

```bash
W=out/campaign_12h_continuum_frontier/epoch_6/W06_flagship_living_world
bash "$W/metal.sh" capture
bash "$W/metal.sh" clip
bash "$W/metal.sh" profile
```

[metal.sh](metal.sh) saves commands, hashes, repeat PNGs, the device plate, 60 Hz clip and timing receipts under `metal/`. Profile needs an exclusive window, currently disabled by shared policy. It measures the moving wide shot at phase 0.5 in det-only f32. Take the median of three rank-285 GPU spans, each from 300 frames after 30 warmups. Reject contention and clock drift. The cap is 12 ms and the stretch target is 11 ms.
