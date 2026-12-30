# Design goal: audio physics

Read [PHILOSOPHY.md](../PHILOSOPHY.md) first. Alongside [render.md](render.md) (render & light) and
[motion.md](motion.md) (motion), this is the design goal and verified numerical specification for
**Loft's third sub-meta-engine: physical audio**.

> **Audit provenance:** Audited from first principles by **GPT-6.2 Astra** (numerical stability, CFL,
> discrete work balance, passive model-order reduction, shock physics) and **Gemini 4 Neon** (Loft
> `crates/` pass-graph & ABI audit). Every stability bound and port equation below is derived, not
> estimated.

Prior empirical evidence: `car_self_driving/projects/loft_audio_core` (`v0 -> v6` motorsport acoustics),
`car_self_driving/key_learnings/audio_vr_rig.md`, `design_docs/audio_meta_engine.md`, and the
Grounded v3 real-gorilla / rock-impact reference study (`out/references/gorilla_study/`).

---

## 1. Two ends, one physical system

Just as [render.md](render.md) pairs a **path-traced reference mode** with a **real-time renderer judged
against it**, Loft Audio pairs two execution tiers backed by the **exact same 3D Loft geometry,
materials, motion rig, and physical laws**:

- **Reference / Film Mode (Tier 1 — "Path-Traced Sound", GPU 3D Volumetric Physics):**
  Staggered pressure–flow 3D FDTD (`p, u_x, u_y, u_z`) carved directly from the 3D Loft SDF (3D gorilla
  lungs, trachea, paired laryngeal air sacs, jaw, obsidian skull, caldera walls), two-way coupled at
  declared port planes to micro-scale nonlinear boundary ODEs (two-mass true + false vocal folds,
  choked vents, Hertzian impacts) with an **exact discrete work balance**. High-amplitude volcanic
  blasts use conservative compressible Euler finite volumes. Runs offline on GPU as the **physical
  ground-truth oracle**.
- **Load-Time Precompute & Passive Model-Order Reduction (Tier 2 — "Baked Acoustics", GPU at build/load):**
  Drives Tier 1 with calibrated power waves across frozen articulation poses (`jaw_drop`, air-sac
  inflation) to extract **one common-coordinate, contractive state-space realization** certified under
  a single Lyapunov metric $P \succ 0$ (plus centerline SDF area functions $A(x, q)$, solid modes, and
  3D scene ray-reflection atlases).
- **Game / Real-Time Mode (Tier 3 — "Game Speed", `<0.5 ms` CPU or Batched GPU):**
  Runs the exact same micro-scale nonlinear boundary ODEs (zero heap allocations, L1-resident) coupled
  to the certified Tier-2 passive state-space load for `<0.5 ms` per 256-sample block (`48 kHz`,
  `5.333 ms` block duration → `0.977 µs` per `96 kHz` microstep) on CoreAudio / WASAPI / Apple Vision
  Pro — and runs batched across GPU threads for parallel inverse parameter fitting.

Move a wall, widen the gorilla's jaw, enlarge a laryngeal air sac, deepen an obsidian fissure, or
reshape a volcanic vent in `.loft` → **both the rendered pixels and the physical sound change together**.

---

## 2. Five stateful primitives + one power-conserving junction contract

All four flagship domains compose cleanly from **five stateful primitives** in `stdlib/audio/` joined
by one stateless **power-conserving `Junction` contract** (exchanging $pQ$ at acoustic ports, $Fv$ at
mechanical ports, and mass/momentum/total energy at hot-gas ports; lossless acoustic junction enforces
common $p$ and $\sum Q_i = 0$; ideal fluid–solid transformer enforces $F = A p,\ Q = A v$):

| Primitive | Physics & state | Gorilla roar & chest beat | Volcanic lava explosion | Human singing | Motorsport engines (`loft_audio_core`) |
|---|---|---|---|---|---|
| **`Chamber`** | 0D compressible pressure/mass ODE `(P, T, m)` (unconditionally stable semi-implicit backward-Euler) + Helmholtz compliance | Lungs, ventricular pocket $C_v$, **inflatable laryngeal air sacs (2–6 L)** | Pressurized magma/gas reservoir, bursting lava bubble pocket | Lungs, subglottal cavity, nasal/sinus cavities | Cylinders (absolute thermodynamic $P$), plenums, ITB port stubs, mufflers |
| **`Valve`** | Zero-storage or nonlinear boundary oscillator / orifice / contact: `(x, v)`, regularized orifice flow, bounded Reynolds-gated $k_j \ge 0$ jet fluctuations | **2-mass true + separate false (ventricular) folds** in series + Hertzian knuckle impact | Rupture / choked sonic throat orifice + bursting crust film | Smooth body-cover / 2-mass vocal folds (pitch, vibrato tension actuator, register) | Intake/exhaust valves, throttle butterfly, wastegate, Stribeck tire slip, flywheel backlash |
| **`Waveguide`** | Staggered 3D FDTD `(p, u_f)` (Tier 1), 1D bidirectional Kelly–Lochbaum duct, or **conservative compressible Euler FV** for strong shocks | Trachea + pharynx/mouth + air-sac T-branch (or 3D head/neck/air-sac FDTD) | Conservative Euler shock tube / vent + linear handoff surface | Trachea + vowel vocal tract + variable velopharyngeal nasal branch (poles + antiresonances!) | Hot mean-flow intake trumpets, staggered exhaust headers, crossover pipes, Levine–Schwinger tailpipe |
| **`Body`** | Prewarped/exact-mapped modal solid bank `(f_k, Q_k, \phi_k)` (rate-invariant `<0.5 Hz`) + force-rate brittle fracture cascade | Tissue, obsidian skull & chest plates (no invented cavity tone on solid slabs!), basalt ground | Caldera crust fracture, seismic Rayleigh wave, falling tephra impacts | Chest & cranial bone conduction | Donnell–Mushtari pipe-wall shells, carbon cockpit panels, rubber marble wheel-well pings |
| **`Space`** | 3D geometric ray acoustics (slew-clamped delays `c = 343 m/s`, ISO 9613-1 air absorption) + diffuse FDN + stereo-linked dynamics + SOFA HRTF | 3D caldera crater-wall reflections (reflection-only return past wave-solver handoff!) | Wide canyon/valley acoustic echoes + atmospheric attenuation | Concert hall / cathedral early reflections + diffuse tail | 6-ray VIR pit-wall echoes, cockpit firewall transmission, 21-stem Vision Pro spatial |

---

## 3. Verified 3D FDTD numerics, CFL bounds & hardware reality

### 3.1 Exact CFL stability and integral decimation pairings
For uniform air at $c = 343\;\text{m/s}$, $h = \Delta t$, $d = \Delta x$, Courant number $S = c h / d$,
the staggered pressure–flow leapfrog satisfies:
$$\sin^2(\omega_h h / 2) = S^2 \sum_{j=1}^{3} \sin^2(k_j d / 2), \qquad S < 1/\sqrt{3} \approx 0.57735.$$

**Strict rule:** Any configuration with $S \ge 1/\sqrt{3}$ (such as `dx = 5 mm` at `96 kHz`, where
$S = 0.71458$ and $3 S^2 = 1.532 > 1$) MUST be rejected before dispatch. Only integral-decimation
pairings to `48 kHz` are permitted for reference runs:

| Grid & pitch | CFL min rate | Selected rate & step | $S$ | 1% / 2% phase-speed band | Gcell updates / audio s |
|---|---:|---:|---:|---:|---:|
| $64^2 \times 96,\ d = 7.5\;\text{mm}$ | $> 79.2125\;\text{kHz}$ | **`96 kHz`** ($10.4167\;\mu\text{s}$, `2×`) | `0.47639` | `4.05 / 5.71 kHz` | `37.749` |
| $96^2 \times 128,\ d = 5.0\;\text{mm}$ | $> 118.8187\;\text{kHz}$ | **`144 kHz`** ($6.9444\;\mu\text{s}$, `3×`) | `0.47639` | `6.07 / 8.57 kHz` | `169.869` |

- **Why staggered `(p, u_x, u_y, u_z)` over scalar 2-buffer `p`:** Storing face volume flow
  $u_f = A_f v_f$ exposes the conjugate variables ($\text{Pa}$ and $\text{m}^3/\text{s}$) directly at
  anatomy ports, enforces exact zero flux on closed rigid faces, and gives an auditable discrete energy
  ledger. Keep scalar 2-buffer `p` only as a frozen-box comparator.
- **Honest Apple M4 bandwidth budget (measured before claiming speedup):** Four staggered `f32` fields
  occupy `6.29 MB` (`64×64×96`) / `18.87 MB` (`96×96×128`) before masks/probes. At `32–48 B/cell-step`
  on base M4 (`120 GB/s` DRAM), uncached streaming bounds are `~10–15 s` (coarse) and `~45–68 s`
  (fine) per audio second; cache reuse may beat DRAM bounds while dispatch barriers may add overhead.
  Always report chip SKU and separate stencil-only, coupled, and end-to-end timings.
- **Exterior absorbing boundaries:** Allocate explicit exterior padding (e.g., 12 sponge cells outside
  the interior anatomy box) with a **graded cubic dissipative sponge** on **both** pressures and face
  flows: $\sigma(s) = \sigma_{\max}(s/L)^3$, $G = C \sigma$, $R = L_f \sigma$. Target reflected
  amplitude $\le -40\;\text{dB}$ over the declared band/incidence range (upgrade to qualified staggered
  acoustic PML only if the sponge misses this gate).

### 3.2 Two-way coupled discrete equations with exact work balance (GPU & CPU parity)
Let $D$ be signed cell–face incidence (positive into cell), $C_i = V_i/(\rho_i c_i^2) > 0$,
$L_f = \rho_f \ell_f / A_f > 0$, and normalized port weights $w$ ($\sum_i w_i = 1$) used identically
for flow injection and pressure gathering:

$$L \frac{u' - u}{h} = -D^\top p - R \bar u, \qquad
  C \frac{p' - p}{h} = D u' + w Q - G \bar p, \qquad
  p_g = w^\top \bar p.$$

Split the pressure step into a free predictor $p_*'$ and an **exact same-step impedance relation**
(eliminating lagged-mouth Nyquist instability):
$$H = \frac{C}{h} + \frac{G}{2}, \qquad
  p_*' = H^{-1}\!\left[\left(\frac{C}{h} - \frac{G}{2}\right)p + D u'\right], \qquad
  e = \tfrac{1}{2} w^\top(p + p_*'), \qquad
  z = \tfrac{1}{2} w^\top H^{-1} w,$$
$$\boxed{p_g = e + z Q, \qquad p' = p_*' + H^{-1} w Q.}$$

**Exact grid energy & cut-cell CFL identity:**
$$E_g = \tfrac{1}{2} p^\top C p + \tfrac{1}{2} u^\top L u - \tfrac{h}{2} p^\top D u, \qquad
  E_g' - E_g = h\!\left[p_g Q - \bar u^\top R \bar u - \bar p^\top G \bar p\right],$$
with $E_g > 0$ strictly when $h\|C^{-1/2} D L^{-1/2}\|_2 < 2$ (merge tiny SDF cut-cell slivers
conservatively; freeze geometry per reference bake).

**Coupled two-stage larynx (true folds + ventricular pocket $C_v$ + false folds):**
With positive mass $M$, damping $F \succeq 0$, convex collision potential
$U(x) = \tfrac{1}{2}(x-x_0)^\top K (x-x_0) + \sum_i \frac{k_i}{\alpha_i+1}[-g_{0i}-n_i^\top x]_+^{\alpha_i+1}$,
and matched force/swept-flow transducer matrix $B, B^\top$:
$$x' = x + h v', \qquad M\frac{v' - v}{h} + F v' + \nabla U(x') = B d, \qquad Q = q + B^\top v',$$
$$d_j = r_j q_j + k_j q_j |q_j| \iff q_j = \frac{2 d_j}{r_j + \sqrt{r_j^2 + 4 k_j |d_j|}} \quad (\text{and } q_j = 0 \text{ at exact closure}),$$
$$C_v \frac{p_v' - p_v}{h} = Q_{\text{true}} - Q_{\text{false}}, \qquad
  d_{\text{true}} = p_{\text{lung}} - p_v', \qquad
  d_{\text{false}} = p_v' - (e + z Q_{\text{false}}).$$

**Turbulent glottal jet:** Modulate orifice loss $k_j \ge 0$ with bounded, seeded, Reynolds-gated
fluctuations (guarantees zero output at zero drive and strict passivity). Solve `(v', p_v', Q_false)`
by bounded damped Newton; check physical residual work before commit.

**Guaranteed discrete work inequality:**
$$\Delta\!\left(E_g + \tfrac{1}{2} v^\top M v + U + \tfrac{1}{2} C_v p_v^2\right)
  \le h\, p_{\text{lung}} Q_{\text{true}}
  - h\!\left[\bar u^\top R \bar u + \bar p^\top G \bar p + v'^\top F v' + \sum_j d_j q_j\right].$$

**GPU execution order (single-writer, zero cross-workgroup race):**
1. Face flow pass (`u -> u'`),
2. Free pressure predictor pass (`p -> p_*'`),
3. Single port workgroup: gather `(e, z)`, solve simultaneous `(v', p_v', Q_false)` Newton system,
4. Pressure correction (`p' = p_*' + H^{-1} w Q_false`) & mic probe commit.

---

## 4. Certified passive Tier-1 → Tier-2 → Tier-3 precompute

### 4.1 Power-wave baking from frozen Tier-1 poses
Freeze port plane, orientation, reference area $A_{\text{ref}}$, clock, and reference impedance
$Z_0 = \rho c / A_{\text{ref}}$ across poses. Define power waves:
$$a = \frac{p_g + Z_0 Q}{2\sqrt{Z_0}}, \qquad b = \frac{p_g - Z_0 Q}{2\sqrt{Z_0}}, \qquad p_g Q = a^2 - b^2.$$
Drive a unit discrete impulse $a[n] = \delta[n]$ through a matched source ($Q = (2\sqrt{Z_0} a - e)/(Z_0 + z)$)
at each resting pose vertex to record $r_{\text{in}}[n] = b[n]$ (glottal reflection) and calibrated
receiver transfer $h_{\text{rad}}[n] = y[n]$ (incident wave → receiver pressure in Pa).

### 4.2 Why naive pose crossfading fails & the certified state-space replacement
Crossfading individually passive filters can create energy (counterexample: switching from `0.9` on
sample 0 to `0.9 z^{-1}` on sample 1 returns energy `0.9^2 + 0.9^2 = 1.62 > 1`).

**Mandatory Tier-2 realization:** Fit all serialized pose vertices $i$ into **one common-coordinate
contractive state-space model** sharing one state vector $s$ and one common positive-definite storage
metric $P \succ 0$:
$$\begin{bmatrix} s' \\ b \end{bmatrix} = T_i \begin{bmatrix} s \\ a \end{bmatrix}, \quad
  T_i = \begin{bmatrix} A_i & B_i \\ C_i & D_i \end{bmatrix}, \quad
  y = C_{y,i} s + D_{y,i} a, \qquad
  T_i^\top \operatorname{diag}(P, 1) T_i \preceq (1 - \epsilon) \operatorname{diag}(P, 1).$$

By convexity of the squared $H$-norm, **any** bilinear pose interpolation $T = \sum_i \lambda_i T_i$
($\lambda_i \ge 0, \sum \lambda_i = 1$) satisfies the exact same contractivity bound on every sample,
even under rapid live jaw/air-sac motion. Same-step load presented to the Tier-3 valve:
$$\boxed{p_g = \frac{2\sqrt{Z_0}}{1 - D} C s + Z_0 \frac{1 + D}{1 - D} Q,}$$
with $1 - D$ bounded away from zero, state $s$ advanced once per microstep, and anti-aliasing
decimation placed **downstream** of the closed feedback loop.

### 4.3 Strong volcanic shocks (compressible Euler finite volume)
A `10 kPa` pressure is only a warning; real shock formation distance is
$x_s \simeq \rho_0 c_0^3 / (\beta \omega \hat p)$ ($\beta = (\gamma+1)/2$). Strong volcanic blasts
use conservative compressible Euler finite volumes $U = (\rho, \rho \mathbf{u}, E)$,
$p = (\gamma - 1)(E - \tfrac{1}{2}\rho |\mathbf{u}|^2)$ with positivity-preserving shock-capturing
flux and CFL governed by $|u_j| + c$, handing off to linear `Space` on an exterior surface where a
two-amplitude check confirms linear scaling.

---

## 5. Minimal generic Loft runner seam (`crates/` red lines)

Auditing `crates/` (`24,666` raw lines across 13 crates) shows Loft **already implements** almost all
machinery needed:
- **`PassRun::PassLoop { max_iters, cond_buf: None, body }`** already exists in `loft-ir`, `loft-format`,
  and `loft-runner` (`Order::Repeat`), coalescing repeated compute passes into a **single
  `wgpu::ComputePass` inside one `wgpu::CommandEncoder`** with zero host round-trips.
- **`Runner::export_buffer` and `loft_runner::read_buffer`** already exist with `COPY_SRC | COPY_DST`.
- **Exact generic additions (~135 LOC in `crates/`, zero audio hardcoding, zero grammar/IR changes):**
  1. Expose `repeat: N` (`1..=1_000_000`) on `dispatch(...)` and `compute(...)` in `loft-passes`
     (`authored_compute.rs`, `frame_pass.rs`, `program.rs`, `bundle.rs`) with monotonic child `PassId`s
     and coalesced timestamp counting in `loft-cli`/`loft-native`.
  2. Add `read_buffer_f32` (`loft-runner/src/readback.rs`), `encode_compute` (`loft-runner/src/frame.rs`),
     `Loaded::read_table_f32` (`loft-native/src/lib.rs`), and generic `loft-tools dump` CLI
     (`tools/loft-tools/src/dump.rs`, exporting `.f32` / `.wav` / `.json`).
- **CPU/GPU parity:** Keep `crates/` free of audio runtime callbacks; Tier-3 real-time CPU execution
  lives in `tools/loft-audio/` (zero-alloc pure Rust `std`, embeddable in games/Vision Pro) with
  equation-vector parity tests against the WGSL laws in `stdlib/audio/`.
- **Bidirectional Loft 3D ↔ Audio contract:** Unchanged `stdlib/audio/signal.loft` (`AudioSignal {
  rumble_signal, roar_peak_signal, impact_shock, padding }`) for Audio → GPU shader control;
  `ControlStream`, `ContactEvents`, and `GeometryProbes` for 3D → Audio.

---

## 6. Verification & non-negotiable acceptance gates

1. **Zero-Cheat Physical Honesty:** No global FFT-EQ (`colour()`) masking, no LPF masking of open-air
   blowouts, no copied reference audio snippets inside procedural emitters.
2. **M0 — Numerical Reference Gate:**
   - Reject CFL-violating grid/rate pairs (`5 mm @ 96 kHz`) before dispatch.
   - Rigid box & terminated tube recover discrete analytical mode frequencies to **`<= 0.2%`**.
   - Exact discrete work ledger verified against `f64` (report `f32` residual relative to stored + exchanged energy).
   - Exercise closure, silence, collision, reverse flow, and **`1 Pa` raw-substep closed-port alternation**
     (the donor ITB regression check).
   - Exterior sponge reflection **`<= -40 dB`** over declared band/incidence (or publish excluded angles).
   - Measure clean Apple M4 wall time on fixed-pose 3D gorilla head (stencil-only, coupled, end-to-end).
3. **M1 — Loft Composition Gate:**
   - Run the same kernels via authored `.loft` `repeat: N` (`1, 2, 3, 4000` iters) matching explicit
     expansion bit-for-bit on final state, probe order, and `f32` readback bytes; verify existing scene gates.
4. **M2 — Passive Reduction & Real-Time Gate:**
   - Certify every serialized pose under common $P \succ 0$ (`T_i^T H T_i <= (1-eps) H`); reproduce and
     reject the `0.9 / 0.9 z^-1` naive crossfade counterexample in tests.
   - Held-out pose accuracy vs Tier 1: **`<= 2%` formant frequency error**, **`<= 2 dB` radiated passband
     magnitude error**, **`<= 1` sample direct arrival error**; score nasal antiresonances separately.
   - Real-time benchmark: 1 complete voice at **256 frames @ 48 kHz (`5.333 ms` block)** under
     **`0.5 ms` compute budget (`0.977 µs / 96 kHz microstep`)** — report p50 / p99.9 / max, cold first
     callback, zero RT allocations, and deadline misses.
5. **M3 — Four-Domain & Delivery Gates:**
   - **Gorilla + Obsidian:** isolated rock strike verified by impulse/position/fracture (zero invented
     cavity tone on solid slabs); roar onset, air-sac resonance, and alternate false-fold closures tested.
   - **Human Singing:** F1/F2 vowel formants, nasal zeros (antiresonances), vibrato rate/depth.
   - **Volcanic Explosion:** conservative Euler shock-tube Rankine–Hugoniot speed, positive density/energy,
     entropy increase, and linear-handoff two-amplitude check.
   - **Motorsport Engine:** open-air ITB `1 Pa` raw-state regression before cockpit filtering.
   - **Prewarped/exact pole invariance:** `< 0.5 Hz` drift across `44.1 / 48 / 96 kHz`.
   - **Delivery & Ear-in-the-Loop:** `<= -1.0 dBTP`, profile-checked crest, `< 25 Hz <= 2.5%`
     infrasound, `1/12`-oct mono-fold cancellation `<= 6 dB`, `>= 6 dB` binaural ILD, reopened
     post-AAC decode check (`tools/audio_qa/audit_audio.py --ref <mix.wav> --ref-mode codec`),
     metric characterization & blind multi-stem `shared_cavity_mode` clustering
     (`tools/audio_qa/audit_audio.py --profile blast|voice|engine|ambient --characterize`,
     calibrated via `tools/audio_qa/validate_audit_corpus.py`, see
     [tools/audio_qa/README.md](../../tools/audio_qa/README.md)), plus direct audition of dry,
     spatial return, and mastered `.wav` side-by-side against real references in
     `out/references/gorilla_study/` and `out/references/volcano_study/`.
6. **Inverse Physical Parameter Fitting:** Optimize physical biomechanical/geological parameters (never
   raw waveforms) within physical bounds against real reference recordings via multi-resolution STFT +
   modulation roughness loss.

---

## 7. Not goals

- A DAW, sampler, MIDI sequencer, or licensed sample-library player.
- Hardcoding creature, vehicle, or instrument logic inside Loft's Rust compiler/runner (`crates/`).
- Claiming speed or realism before measuring on uncontended hardware and listening with ears on raw/mastered `.wav`s.
