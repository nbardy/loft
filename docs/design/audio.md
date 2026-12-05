# Design goal: audio physics

Read [PHILOSOPHY.md](../PHILOSOPHY.md) first. Alongside [render.md](render.md) (render & light) and
[motion.md](motion.md) (motion), this is the design goal and architecture specification for **Loft's
third sub-meta-engine: physical audio**.

It answers four concrete questions:
1. How to build one unified **physical acoustic meta-engine** inside Loft's philosophy without bloating `crates/`.
2. How **GPU 3D volumetric physics** ("expensive perfect sound") and **CPU/precomputed real-time physics** ("game speed") work together as **two ends of one system**.
3. How the exact same 5 primitives cover **gorilla roars & chest beats**, **volcanic lava explosions**, **human singing**, and **motorsport engines** (`car_self_driving`).
4. How we verify physical truth, numerical stability, and perceptual realism so we never ship synthetic buzz or FFT-EQ fakes.

Prior empirical evidence: `car_self_driving/projects/loft_audio_core` (`v0 -> v6` motorsport acoustics),
`car_self_driving/key_learnings/audio_vr_rig.md`, `design_docs/audio_meta_engine.md`, and the
Grounded v3 real-gorilla / rock-impact reference study (`out/references/gorilla_study/`).

---

## 1. Two ends, one physical system

Just as [render.md](render.md) pairs a **path-traced reference mode** with a **real-time renderer judged
against it**, Loft Audio pairs two execution tiers backed by the **exact same 3D Loft geometry,
materials, motion rig, and physical laws**:

- **Reference / Film Mode (Tier 1 — "Path-Traced Sound", GPU 3D Volumetric Physics):**
  Full 3D acoustic wave-equation FDTD / nonlinear Euler–Burgers simulation carved directly from the 3D
  Loft SDF (3D gorilla lungs, trachea, paired laryngeal air sacs, moving jaw, obsidian skull, volcanic
  conduit, caldera walls), two-way coupled to micro-scale nonlinear boundary ODEs (colliding vocal
  folds, choked vents, Hertzian impacts). Runs offline on GPU at ~2–30 s per audio second. Zero
  hand-tuned spectral approximations — this is the **physical ground-truth oracle**.
- **Load-Time Precompute & Model-Order Reduction (Tier 2 — "Baked Acoustics", GPU at build/load):**
  Uses Tier 1 on the actual 3D Loft SDF to bake compact, exact reduced-order operators once per asset
  or scene (seconds on GPU): multi-pose 3D cavity transfer & input-impedance tables, 1D centerline area
  functions $A(x, q)$, solid elastodynamic modal tables, and 3D scene ray-reflection atlases.
- **Game / Real-Time Mode (Tier 3 — "Game Speed", `<0.5 ms` CPU or Batched GPU):**
  Runs the exact same 96 kHz micro-scale nonlinear boundary ODEs (zero heap allocations, L1-resident)
  coupled to Tier-2 precomputed 3D operators for `<0.5 ms` per audio block in CoreAudio / WASAPI /
  Apple Vision Pro / interactive games — and runs **batched across 1,024+ voices on GPU** for crowded
  scenes or parallel inverse parameter fitting.

Move a wall, widen the gorilla's jaw, enlarge a laryngeal air sac, deepen an obsidian fissure, or
reshape a volcanic vent in `.loft` → **both the rendered pixels and the physical sound change together**.

---

## 2. Five universal primitives (one algebra across all four domains)

All four flagship domains share the same five composable physical operators in `stdlib/audio/`:

| Primitive | Physics & state (96 kHz substeps) | Gorilla roar & chest beat | Volcanic lava explosion | Human singing | Motorsport engines (`loft_audio_core`) |
|---|---|---|---|---|---|
| **`Chamber`** | 0D compressible pressure/mass ODE `(P, T, m)` (semi-implicit backward-Euler, unconditionally A/L-stable) + Helmholtz compliance | Lungs, subglottal cavity, **giant inflatable laryngeal air sacs (2–6 L)** | Pressurized magma/gas reservoir, bursting lava bubble pocket | Lungs, subglottal cavity, nasal/sinus cavities | Cylinders, shared/2-DOF coupled plenums, ITB port stubs, muffler chambers |
| **`Valve`** | Nonlinear boundary oscillator / orifice / contact: `(x, v)`, compressible orifice flow $\dot{m}(\Delta P, A)$, Reynolds-gated turbulent jet, collision / stick-slip | **2-mass true + heavy false (ventricular) vocal folds** (chaotic bifurcation!) + Hertzian knuckle impact | Choked supersonic vent orifice + bursting magma crust film | Smooth body-cover / 2-mass vocal folds (pitch, vibrato, register, breathiness) | Intake/exhaust valves, throttle butterfly, wastegate, Stribeck tire slip, flywheel backlash |
| **`Waveguide`** | 1D bidirectional Kelly–Lochbaum / nonlinear Burgers duct `(p+, p-)` + area-scattering T-junctions + Levine–Schwinger open-end radiation, **or** 3D FDTD voxel grid | Trachea + animated `jaw_drop` pharynx/mouth + air-sac T-branch (or 3D head/neck/air-sac FDTD) | Volcanic conduit + shock-steepening blast tube + rock fissure vents (or 3D vent+crater FDTD) | Trachea + vowel-shaped vocal tract + velopharyngeal nasal branch | Intake trumpets, staggered exhaust headers, crossover pipes, tailpipe radiation |
| **`Body`** | Sample-rate-invariant TPT trapezoidal modal solid bank `(f_k, Q_k, \phi_k)` + force-rate brittle granular fracture cascade | Obsidian skull & chest-plate conduction, basalt Rayleigh ground wave, brittle gravel scatter | Caldera crust fracture, seismic tremor, falling pyroclastic tephra impacts | Chest & cranial bone conduction | Donnell–Mushtari titanium pipe-wall shells, carbon cockpit panels, rubber marble wheel-well pings |
| **`Space`** | 3D geometric ray acoustics (slew-clamped speed-of-sound delays `c = 343 m/s`, ISO 9613-1 air absorption) + diffuse FDN tail + stereo-linked dynamics + SOFA HRTF | 3D caldera crater-wall slap-backs + ash attenuation + stereo camera mic | Wide canyon/valley acoustic echoes + atmospheric blast propagation | Concert hall / cathedral / studio early reflections + lush diffuse tail | 6-ray VIR pit-wall echoes, cockpit firewall transmission, 21-stem Vision Pro spatial |

---

## 3. Hardware reality: GPU vs. CPU and why precompute bridges them

Be honest about what each processor is physically good at — never force one algorithm onto the wrong hardware:

### 3.1 Why 3D volumetric wave physics belongs on the GPU (and is slow on CPU)
A `64 × 64 × 96` 3D FDTD grid (`393,216` voxels, `dx = 7.5 mm`, clean up to `~5.5–6 kHz` — covering
`>97%` of real gorilla roar and volcanic blast energy) running at `96 kHz` (`dt = 10.4 µs`) requires
`37.7 billion` voxel updates per second of audio:
- **CPU (1 core):** ~`0.5–1.0 B` updates/s → **40–80× slower than real time** (`40–80 s` per audio second, worse for larger grids).
- **Apple M4 GPU:** `p_curr` + `p_prev` + static/dynamic SDF wall mask = **`~4.7 MB` total**, which fits
  inside Apple Silicon's on-chip System Level Cache. At `150–250 GB/s` effective cache bandwidth with
  batched substeps in one `wgpu` command encoder → **`~2–5 seconds` per second of true 3D volumetric audio**.
- A high-resolution **`96 × 96 × 128` grid** (`1.18M` voxels, `dx = 5 mm`, valid up to `~8.5 kHz` for
  human singing & bright transients) is `~14 MB` → **`~15–30 seconds` per second of audio** on M4 GPU.
- **Two-way micro-to-macro coupling stays on GPU:** sub-millimeter boundary physics (2-mass vocal folds,
  choked vent, Hertzian contact) executes inside the same GPU substep loop on 1 thread at the glottis /
  vent / contact voxels, reading real 3D back-pressure and injecting nonlinear volume velocity +
  turbulent jet noise directly back into the 3D FDTD grid (**zero CPU–GPU round-trips**).

### 3.2 Why single-voice real-time game audio belongs on the CPU (and batched sweeps on GPU)
- **Hard real-time audio (`<5 ms` callback latency at 60–120 FPS):** A single nonlinear voice (2-mass
  folds + 1D Burgers duct + precomputed 3D cavity transfer + modal bank) fits in **`<32 KiB` of L1 CPU
  cache** and runs in **`<0.2–0.5 ms` per 256-sample block** on 1 CPU core with zero GPU frame
  contention and zero CoreAudio/WASAPI jitter.
- **Massive voice batches / inverse parameter fitting:** When simulating **1,024–4,096 independent
  voices in parallel** (e.g., CMA-ES optimization fitting biomechanical parameters to a real reference
  WAV, or a huge battlefield of fracturing rocks), running the exact same scalar ODEs across GPU threads
  beats CPU by **20–50×**.

### 3.3 How load-time precompute turns Tier-1 3D GPU physics into Tier-3 game speed
Linear passive 3D wave propagation inside a complex cavity (a gorilla head, nasal sinus, laryngeal air
sac, obsidian skull, exhaust muffler, or caldera canyon) obeys superposition. Therefore:

1. **Multi-Pose 3D Cavity Impulse Bake (GPU, once per asset — ~2–5 s):**
   At build/load time, Tier 1 fires a single band-limited impulse from the glottis/vent inside the 3D
   Loft SDF across `K` key articulation poses (e.g., `8` values of `jaw_drop` × `4` air-sac inflation
   states). It records:
   - **Mouth-to-far-field transfer IR** $h_{\text{rad}}(t; \text{jaw}, V_{\text{sac}})$ (capturing true
     3D diffraction around teeth, lips, cheek pouches, sinuses, and skull ridges!), and
   - **Glottal input-impedance reflection kernel** $r_{\text{in}}(t; \text{jaw}, V_{\text{sac}})$ (so
     the real-time Tier-3 vocal folds feel **exact 3D acoustic back-pressure** from the throat and air
     sacs without marching 393k voxels!).
   Total baked table size: **`~150–300 KB`**. At runtime, Tier 3 convolves the live nonlinear glottal
   flow with the smoothly crossfaded pose IR via zero-latency partitioned FIR / rational IIR in **`<0.15 ms`**.
2. **3D SDF Area-Function Slicing (GPU/CPU build — `<50 ms`):**
   Slices the exact centerline cross-sectional area curve $A(x, q)$ directly from the 3D Loft anatomy
   SDF to parameterize fast 1D nonlinear Burgers / Kelly–Lochbaum waveguides (used when high-pressure
   nonlinear wave steepening matters at game speed, e.g., loud roars, WOT exhaust, volcanic blasts).
3. **3D Solid Modal Extraction (build — `<1 s`):**
   Derives dominant flexural/bulk modes $(f_k, Q_k, \phi_k(\mathbf{x}))$ from Loft stone/skull/chassis
   dimensions and continuum elastic properties `(E, ρ, ν)` so impacts radiate differently depending on
   exact strike location and slab geometry.
4. **3D Scene Ray-Bounce Atlas (GPU build or low-rate update):**
   Traces acoustic rays against the Loft scene SDF/BVH to populate early wall-reflection taps (distance,
   delay, incidence direction, wall material absorption) and diffuse tail decay for `Space`.
5. **High-Amplitude Nonlinear Shocks (`P > 10 kPa`, e.g., Volcanic Blasts):**
   Where 3D superposition breaks down (supersonic shockwaves), **Film Mode** runs Tier-1 nonlinear 3D
   Euler/Burgers directly on GPU, while **Game Mode** uses a pre-baked nonlinear shock-steepened near-field
   blast kernel fed into the linear far-field 3D canyon reflection atlas.

---

## 4. Keeping Loft's core tiny (`crates/` red lines)

Per `AGENTS.md` and [PHILOSOPHY.md](../PHILOSOPHY.md):
- **NEVER hardcode audio concepts** (`GorillaLarynx`, `Volcano`, `Reverb`, `Engine`, `AudioClip`) into
  `crates/`. Total Rust core stays within its `~10k LOC` budget.
- **Only two completely generic GPU compute primitives** are needed in Loft's `wgpu` runner (equally
  valuable for cloth, fluid, hair, and rigid-body substeps):
  1. **Batched pass substepping (`repeat: N` / ping-pong bind swap):** execute a `dispatch` pass `N`
     times inside a single `wgpu` command encoder without host round-trips (enables `4,000` 96 kHz FDTD
     substeps per `1/24 s` movie frame at near-zero dispatch overhead).
  2. **Typed `f32` storage-buffer readback/export:** cleanly dump raw `f32` sample buffers (virtual
     microphones, baked impulse responses, pressure probes) to `.wav` or binary tables without packing
     floats into PNG pixels.
- **Shared math, two targets (Loft CPU Twin ↔ WGSL):**
  Every micro-scale physical law in `stdlib/audio/` (`chamber_step`, `two_mass_folds`, `orifice_flow`,
  `burgers_step`, `hertz_contact`, `tpt_svf`, `levine_schwinger`) is written as pure, zero-allocation
  scalar/vector `f32` math so the exact same law runs in:
  - **WGSL** (Tier-1 GPU 3D FDTD coupled boundary + batched GPU parameter fitting), and
  - **Native CPU Rust** (Tier-3 `<0.5 ms` real-time CoreAudio / WASAPI / Vision Pro runtime, unifying
    cleanly with `car_self_driving/projects/loft_audio_core`).
- **All domain recipes live in uncapped, forkable `stdlib/audio/`:**
  - `stdlib/audio/core/` — `chamber`, `valve`, `waveguide`, `fdtd3d`, `body`, `space`, `signal`
  - `stdlib/audio/bio/` — `gorilla_anatomy`, `two_mass_folds`, `human_singer`, `chest_beat`
  - `stdlib/audio/geology/` — `volcano_vent`, `obsidian_impact`, `granular_fracture`, `caldera_space`
  - `stdlib/audio/machines/` — `thermo_engine`, `itb_trumpet`, `tire_stribeck`, `cockpit_space`

---

## 5. Bidirectional 3D–Audio Scene Contract

Geometry, motion, and sound share one typed boundary (extending `design_docs/audio_meta_engine.md`):

- **Loft 3D → Audio (Geometry & Motion Drive Sound):**
  - `ControlStream`: continuous rig channels (`jaw_drop`, `mouth_open`, `chest_expand`, `subglottal_effort`, `pitch_hz`, `throttle`, `rpm`).
  - `ContactEvents`: deduplicated event ID, emission timestamp, world position, surface normal, normal impulse (`N·s`), patch duration, tangential slip speed, and continuum material IDs `(E, ρ, ν, damping)`.
  - `GeometryProbes`: 3D anatomy SDF handle (for Tier-1 FDTD or Tier-2 pose bake), centerline area curves $A(x, q)$, cavity volumes, slab dimensions, and 3D scene SDF/BVH ray-reflection hits.
- **Audio → Loft 3D (Sound Drives Rendering — already wired in `stdlib/audio/signal.loft`):**
  - `AudioSignals`: frame-synchronized physical bands (`rumble_signal`, `roar_peak_signal`, `impact_shock`, `subglottal_pressure`) feeding GPU shaders to drive carved-crack lava ignition, caldera dust plumes, ember gusts, and camera tremor.
- **Live 3D Acoustic Visualization (Loft Debug AOV):**
  Because Tier-1 3D FDTD pressure lives in a standard Loft GPU storage/3D buffer, any scene can raymarch
  a live cross-section of acoustic pressure waves inflating the gorilla's laryngeal air sacs, reflecting
  off the palate, and erupting out of the open jaw.

---

## 6. Verification, inverse parameter fitting & non-negotiable guardrails

No audio synthesis change is accepted without passing **all five verification layers**:

1. **Zero-Cheat Physical Honesty Gate:**
   - **NEVER** slap a global FFT equalizer (`colour()`) over synthetic pulses to game band-power checks.
   - **NEVER** mask open-air distortion or Nyquist aliasing behind an enclosed/cockpit low-pass filter.
   - **NEVER** copy or loop raw recorded waveform snippets inside procedural emitters.
2. **Numerical Stability & Invariance Gates** *(harvested from `car_self_driving/key_learnings/audio_vr_rig.md`)*:
   - **Closed-valve `1 Pa` perturbation test:** raw substep wave variables (before decimation/averaging)
     must decay monotonically — zero hidden Nyquist limit cycles.
   - **Sample-rate invariance:** modal and oscillator poles must drift `< 0.5 Hz` across `44.1 / 48 / 96 kHz`
     (exact bilinear / TPT trapezoidal integration, never raw Euler).
   - **Burgers anti-overturning guard:** clamp nonlinear characteristic-speed slope (`|∂τ/∂n| < 0.35`).
   - **Stereo-linked dynamics:** peak/soft-clipping uses shared `e = max(|L|, |R|)` preserving `>= 6 dB`
     binaural ILD; never mono-sum out-of-phase paired cavities/banks.
   - **Delivery integrity:** finite samples, `<= -1.0 dBTP` true peak, `7–16 dB` crest factor, zero clicks
     at seeks/loops, verified after final `aac` H.264 mux decode.
3. **Tier-3 vs. Tier-1 Ground-Truth Oracle Gate:**
   Every Tier-3 real-time precomputed voice is measured directly against its Tier-1 full 3D GPU FDTD
   reference (multi-resolution STFT error, group delay, formant peak accuracy, air-sac resonance depth).
4. **Inverse Physical Parameter Fitting (Against Real Recordings):**
   Instead of hand-guessing 25 biomechanical or geological constants, run automated optimization
   (batched GPU CMA-ES / multi-resolution STFT + modulation roughness + harmonic-to-noise ratio loss)
   on the **physical parameters** against real-world reference clips (`out/references/`) — keeping the
   waveform 100% pure physics while matching real nature.
5. **Mandatory Ear-in-the-Loop Gate:**
   Direct audition of dry source, spatial return, and mastered stereo `.wav` side-by-side against real
   references before claiming progress.

---

## 7. Phased build roadmap

- **M0 — 3D GPU Mock Gorilla Vertical Slice (Prove the Breakthrough First):**
  Build a standalone `64 × 64 × 96` 96 kHz `wgpu`/WGSL 3D FDTD solver carved from a **3D anatomical
  gorilla SDF** (lungs + trachea + giant paired laryngeal air sacs + pharynx + animated `jaw_drop` +
  obsidian skull), two-way coupled at the glottis voxels to a **2-mass true + false vocal-fold chaotic
  collision ODE + turbulent jet**. Measure exact M4 wall time, render a 3D pressure-wave cross-section,
  and audition the raw 48 kHz `.wav` against `gorilla_roar_FvpCY5DyLR0.wav`.
- **M1 — Generic Loft Runner Support + `stdlib/audio/` Primitives:**
  Add generic `repeat: N` substep loops and typed `f32` buffer readback to Loft's runner (`~50–100 LOC`,
  zero audio hardcoding in `crates/`). Land the 5 composable primitives in `stdlib/audio/core/`.
- **M2 — Tier-1 → Tier-2 Precompute Bake → Tier-3 `<0.5 ms` Real-Time CPU Playback:**
  Bake multi-pose 3D head/air-sac transfer IRs & glottal input-impedance tables on GPU in ~3 s; run
  the exact same chaotic larynx in real-time CPU Rust (`<0.5 ms/block`) and verify against Tier-1 FDTD.
- **M3 — Prove All Four Flagship Domains on One Library:**
  1. **Gorilla Roar + Obsidian Chest Beat + Caldera** (wired into `scenes/monolith_golem/epic_movie.loft`),
  2. **Volcanic Lava Explosion / Pyroclastic Vent** (nonlinear 3D shock + caldera echoes),
  3. **Human Singing** (smooth body-cover folds + dynamic vowel tract + nasal sinus + concert hall),
  4. **Car Engine** (clean modular port of `car_self_driving`'s `engine_thermo` + `cockpit_acoustics`).
- **M4 — Batched GPU Inverse Parameter Fitting & Live Visual Coupling:**
  Fit biomechanical/geological parameters automatically via 1,024-voice GPU sweeps against real field
  recordings, and stream physical `AudioSignals` straight back into Loft's multi-bounce HDR shaders.

---

## 8. Not goals

- A DAW, sampler, MIDI sequencer, or licensed sample-library player.
- Hardcoding creature, vehicle, or instrument logic inside Loft's Rust compiler/runner (`crates/`).
- Claiming realism from spectral histograms or FFT-EQ tricks when the ears say it sounds synthetic.
