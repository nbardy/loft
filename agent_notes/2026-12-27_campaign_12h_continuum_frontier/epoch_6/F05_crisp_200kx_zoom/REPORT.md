# F05 · From arch to splinter

[5 s zoom](zoom.mp4) · [Scale plate](scale_plate.webp) · [Scene](f05_crisp_200kx_zoom.loft) · [Registration](registration.json) · [Measurements](metrics_f05.json)

**Metal p95 remains open.** This lane ran no GPU work. The 10 ms limit applies to the full moving 1536 × 1024 scene. M09’s 4.333 / 5.303 ms result was for a smaller standalone workload.

## CPU results

[WGSL](wgsl.json) and [offline](offline.json) passed. All 7 passes are deterministic. Peak storage is 6 tables plus the live parameters, with 0 B of workgroup memory and zero species tokens. The proof uses Naga to lower the same WGSL functions to f32 host arithmetic, with contraction off.

| Check | Measured |
|---|---|
| [Pin](pin.csv) at 1,025 settings | Wall 8548 throughout. Maximum drift 0.000000855 px at the pin and 0.000310 px at two offset points |
| [Clock](clock.csv) at 60 Hz | 301 instants including the join, 0 mm loop error, maximum relative field error 4.33 ppm |
| Visibility and light | 0 disagreements in 125,100 sampled comparisons with unbinned traversal, including repeated poses |
| Fixed tangent patches, 4× pitch | Mean linear specular drift 0.09645% at 12.8 mm and 0.04053% at 100 µm, without occluders |
| Inside the split | All 256 transverse rays hit the bed. 122 crossed air gaps with a median thickness of 20.25 µm |
| Coverage RMS against 16 × 16 samples | Point → five rays at 2 mm, 447 µm and 100 µm respectively, 0.229 → 0.076, 0.228 → 0.082 and 0.220 → 0.083 |
| 0.02% field step at 100 µm | RMS luminance change fell from 0.335 to 0.104 at 3,493 changing edge pixels, down 69.0% |

The three 447 µm seeks agreed byte for byte before encoding. Reversing the key at all six widths preserved owner IDs. The plate compares F04 and F05 at native pixels, x in [350, 1062) and y in [328, 864). [Clay](cpu/clay.webp), [opposing light](cpu/reverse.webp) and [point sampling](cpu/filter_off.webp) share the 100 µm camera.

The [AV1 replay](movie.json) decoded all 300 frames at 60 fps. With `zoom_t=-1`, wall 8548 held the pin in every source frame. Across [149 push and return pairs](motion.csv), the largest mean absolute difference before compression was 0.240 on the 0–255 scale. Within 447 µm it was 0.0122. The stream ripples follow time independently, and f32 rounding can give opposite frames slightly different field widths.

## Registration and coverage

The 20 m shot keeps F04’s W03 guide 6, layout, phase 0.81 and pin (706.5, 596.5). [The mount](register.py) replaces all 2,254 local sweeps with 652 M09 profiles. Their grain follows the old split. The central 15 fluted walls and 180 splinters preserve every vertex byte. The outer courses bend at the bevel and the free ends stagger. Owner 8000 forms the dark bed. A separate f64 station solve picks wall 8548.

Every pixel has a central perspective ray. The film width W in mm is 20000 × 200000⁻ᵗ, with eye distance 95 + 0.37 W. The local ray starts on that same focal plane in 4 µm units. Eye depth orders the section and the arch before shading. Manual t runs from 0 to 1. A negative control eases the folded 5 s clock with a cubic so both turns have zero velocity.

F05 projects the refitted M09 hierarchy into 192 × 128 eye tiles of 8 × 8 pixels and 192 × 192 light bins. At reference 64 or outside the lamp grid it walks the complete hierarchy. At 20 mm, tighter corner tests reduced eye tiles needing this fallback from 821 to 176. At 100 µm neither grid overflowed. Q02 provides the schedule, section projection tests, concave cap parity, sweep intersections and film response. A raking local key follows the same angular control as the cathedral sun. The reflection and sun charts are reduced to save work. Main visibility and lighting stay at 1536 × 1024.

Across owner changes four additional subrays estimate coverage. They reuse nearby linear shading with matching IDs and shade newly exposed local hits. A 3 × 3 filter reduces isolated bright facets within one owner. The point control disables coverage and slope filtering. F04’s eight-mode chart carries discarded slope covariance into the normalized specular density, including the cross term. The tear uses the same functions at 32× frequency.

The cut still has an angular shoulder at 20 mm. The finest glints can break into dots near 2 mm. Sampling checks cover the tested poses and rays only.

## Reproduce from the checkout root

Keep the adjacent Q02 lane in place. The CPU proof needs Naga, Clang, FFmpeg and a uv environment with NumPy and Pillow. Set `F05_ENV` to override the installed environment.

```bash
F=out/campaign_12h_continuum_frontier/epoch_6/F05_crisp_200kx_zoom
target/lab/loft wgsl-check --forbid-holes --json "$F/f05_crisp_200kx_zoom.wgsl"
target/lab/loft check --offline --json "$F/f05_crisp_200kx_zoom.loft"
bash "$F/cpu.sh" -u verify.py
bash "$F/cpu.sh" -u movie.py 0 150
bash "$F/cpu.sh" -u movie.py 150 150
bash "$F/cpu.sh" -u movie.py
```

## Metal orchestrator only

[metal.sh](metal.sh) records exact argv and source hashes in fresh subdirectories. Use an exclusive timing window on Apple M4. The shared policy currently pauses exclusive jobs.

```bash
set -eu
F=out/campaign_12h_continuum_frontier/epoch_6/F05_crisp_200kx_zoom
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
C=$(bash "$F/metal.sh" capture)
bash "$F/cpu.sh" plate.py "$C"
V=$(bash "$F/metal.sh" movie)
T=$(bash "$F/metal.sh" timing)
cmp "$C/inputs.sha256" "$V/inputs.sha256"
cmp "$C/inputs.sha256" "$T/inputs.sha256"
cat "$T/timing.json"
```

The timing arm runs this command in each new output directory, with `i` from 1 through 3 and `T` absolute.

```bash
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$T/zoom.$i.gate.json" -- \
  env HOME="$T" target/lab/loft profile "$PWD/$F/f05_crisp_200kx_zoom.loft" \
  --size 1536x1024 --precision f32 --variant det-only --timestamps immediate \
  --warmup 30 --frames 300 --json "$T/zoom.$i.json" \
  --set clay=0 --set filter_on=1 --set key_az=0 --set zoom_t=-1
```

Score the span from earliest start to latest end across all passes. Take rank 285, then the median of three clean p95s. Require ≤10 ms, stable shader hashes, both contention flags false, no overlapping PIDs and both load controls in (0, 1.10] ms.
