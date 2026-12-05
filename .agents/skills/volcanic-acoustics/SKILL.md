---
name: volcanic-acoustics
description: Synthesize and verify movie-grade physical volcanic eruptions, lava explosions, magma bubble bursts, spatter crackles, and caldera canyon echoes in Loft Audio without speaker-blowing clipped noise.
---

# Volcanic & Pyroclastic Acoustics Craft

Use this skill whenever designing, tuning, or auditing volcanic eruptions, lava explosions, magma
fountains, pyroclastic vents, or caldera crater acoustics in `tools/loft-audio/` or `stdlib/audio/`.

## Gold Physical Architecture (Proven in `volcano.rs` v3 / `433ec80c`)

A convincing volcanic eruption is **never** a single low-passed noise bed. Real Strombolian and
lava-fountain eruptions are **four distinct, physically coupled acoustic layers** sharing one caldera
`Space`:

1. **Multi-Event Conservative Compressible Euler Gas-Slug Detonations (`Waveguide::Euler` + `Chamber` + `Valve::nozzle`):**
   - Real volcanoes erupt in **multiple violent gas-slug blasts** (e.g., primary blast at `~0.15 s`,
     secondary slug detonation at `~1.35 s`, tertiary blast at `~2.65 s` inside a 5 s shot), never one
     lonely impulse followed by static wind.
   - Preserve the **sharp supersonic N-wave shock whip-crack front** (`0.25–0.45 ms` 5–95% rise time,
     delivering genuine `500 Hz – 6 kHz` ballistic crack energy) immediately backed by a massive
     **`25–95 Hz` caldera sub-bass explosion boom** (`~60–65%` of total energy in `20–120 Hz`).
   - Verify the nonlinear-to-linear exterior handoff surface (`handoff_error <= 0.02` on two-amplitude
     Euler check) and conservative Rankine–Hugoniot shock positivity/entropy (`shock_probe`).

2. **Pressurized Viscous Magma Bubble Ruptures (`Chamber` / damped Minnaert–Helmholtz cavity):**
   - Model discrete gas slugs/bubbles swelling and violently rupturing through viscous molten basalt:
     - **Downward-chirping wet cavity *bloop-pop*** (`160–480 Hz`, `15–40 ms` damped oscillation as the
       bubble roof tears open and its neck widens).
     - **Crisp high-pressure gas-release *pfft-crack*** (`1.2–5.5 kHz`, `3–10 ms` short turbulent
       rupture transient immediately at film break).

3. **Incandescent Lava Spatter & Thermal Glass-Crust Fractures (`Body` + Poisson `Fracture`):**
   - Stochastic stream of crisp, short (`1–4 ms`) incandescent crust snaps, spatter pops, and thermal
     quench crackles (`1.5–7 kHz`) surging right behind each gas-slug explosion.
   - Keep `1.8–8 kHz` power in **`~3–8%`** (enough for unmistakable crisp lava bursts and crust snaps;
     avoid pushing `>3 kHz` so loud it sounds like dry close-mic campfire paper crinkle).

4. **Unclipped Broadband Supersonic Jet Plume + Ballistic Tephra Bomb Fallout (`Space` + `Stone`):**
   - Smooth, **NEVER hard-clipped** broadband aerodynamic jet rush (`120 Hz – 4.5 kHz`) surging behind
     each detonation and subsiding cleanly so discrete pops, shock cracks, and heavy ballistic bomb
     impacts (`40–100 Hz` crater thud + dry `500 Hz – 4.5 kHz` scoria shatter) cut through clearly
     inside the 3D caldera canyon reflections.

## Non-Negotiable Anti-Patterns (Never Regress!)

- **NEVER hard-clip low-passed noise (`.clamp(-1.0, 1.0)` on a `200 Hz` eddy filter):** That was the
  exact v2 failure mode (`volcano.rs:183` prior to `433ec80c`) — it dumps `>60%` energy into muddy
  `120–400 Hz` and sounds like blowing into a broken microphone ("speaker-blowing rubbish") with zero
  pops or bursts.
- **NEVER use global FFT-EQ (`colour()`) or copied WAV snippets** to fake spectral balance.
- **NEVER rely on a single tiny chamber impulse** (`0.052 m³` for `0.17 s`) and expect noise to carry
  the remaining 4.8 seconds.

## Real Field Reference Anchors & Quantitative Gates

Always compare renders side-by-side (spectrogram + direct ear audition) against our downloaded,
un-narrated real volcano recordings in `out/references/volcano_study/`:
- `stromboli_eruption_48k.wav` — close-up Stromboli crater eruption (`62.6%` in `20–120 Hz`, `14.7%`
  in `120–400 Hz`, sharp supersonic whip-crack shock fronts, `28 dB` HF burst crest).
- `lava_pops_48k.wav` — violent lava fountain (`38%` `20–120 Hz`, `30%` `120–400 Hz`, `19%`
  `400–1800 Hz`, `12%` `1.8–8 kHz`, continuous viscous bubble pops + crisp spatter + staccato blasts).

**Target envelope for hero `volcano_blast.wav` (48 kHz stereo, 5.0 s):**
- **Sub-bass (`20–120 Hz`):** `55–70%`
- **Low-mid (`120–400 Hz`):** `15–28%` (NEVER `>40%` muddy wind!)
- **Mid (`400–1,800 Hz`):** `5–18%`
- **Crisp bursts/spatter (`1.8–8 kHz`):** `3–9%` with distinct `0.25–0.45 ms` shock fronts and dozens
  of discrete `1.5–7 kHz` bubble/spatter burst peaks
- **Delivery & Real-Time Gates:** `<= -1.0 dBTP`, `7–16 dB` active crest (test post-AAC round-trip!),
  `>= 6 dB` binaural ILD, `0` RT heap allocs, `< 0.5 ms` p50 per 256-frame @ 48 kHz block, and
  **mandatory direct `.wav` listening before sign-off**.
