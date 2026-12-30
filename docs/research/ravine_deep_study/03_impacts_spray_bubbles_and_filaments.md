# 03 — Ravine Deep Study: Bubble Illumination, Overhang Impacts, Dispersion Rings, Spray, Resolved Bubbles & Falling Filaments (Modules M15–M19, M21–M22)

**Date:** 2026-12-28  
**Author:** `@fusion-strategist`  
**Scope:** Hierarchical, equation- and line-cited technical manual covering Ravine's coupled impact-to-optics subsystem across **7 captured WGSL modules**:
- **M15** (`gpu15.wgsl`, 34,525 B, 786 lines): *Bubble illumination* (`interceptLight`, `bubbleLight`)
- **M16** (`gpu16.wgsl`, 10,585 B, 308 lines): *Overhang collision* (`collide`)
- **M17** (`gpu17.wgsl`, 1,909 B, 49 lines): *Impulse response* (`modes`, `integrate`)
- **M18** (`gpu18.wgsl`, 31,739 B, 754 lines): *Impact rings* (`release`, `ringWave`)
- **M19** (`gpu19.wgsl`, 37,659 B, 860 lines): *Breaking spray* (`advanceSpray`)
- **M21** (`gpu21.wgsl`, 95,520 B, 2,124 lines): *Particles and bubbles* (`particle`, `sorted`, `mist`)
- **M22** (`gpu22.wgsl`, 82,309 B, 1,801 lines): *Falling water and filaments* (`flow`, `surface`, `curtain`, `filaments`, `mirroredFall`, `mirroredSpray`)

**Primary Sources Verified (Read-Only):** [`modules.tsv`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/modules.tsv), [`flight.json`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/flight.json), [`wgsl/gpu15.wgsl`–`gpu22.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/), and [`agent_notes/2026-12-28_ravine.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_ravine.md).

---

## 1. Top-Level Architecture: The Unified Disturbance-to-Optics Chain

Rather than treating splashes, bubbles, waterfalls, rings, and mist as isolated particle effects, Ravine binds **M15–M19 and M21–M22** into one physically coupled pipeline where **a single launch time, radius, and velocity** simultaneously drives:

1. **Exact cliff-overhang interception & secondary rebound (`M16`)** with persistent two-slot strike memory (`hit`, `last`) so water rings outlive the droplet slot that spawned them.
2. **Pre-integrated deep-water gravity–capillary dispersion (`M17`)** baked once at load time into an `864 KiB` inverse-Hankel table (`waveKernel`), then superposed per landing into a `27 MiB` multi-pool ring atlas (`M18`) that feeds **both** camera water normals (`M22`) and refracted solar caustics (`M8`).
3. **Projected-area-weighted bubble radiative transfer (`M15`)** where each submerged air inclusion splats its oblate-spheroid optical cross-section (`r²`) rather than particle count into a `128×80×120` volume shared with `M21` bubble ray-optics.
4. **Multi-regime optical rendering (`M21`, `M22`)** that adapts fidelity to camera resolution: distant bubbles/droplets blend into extinction volumes, nearby bubbles trace analytic entry/exit refractions & TIR across 8–16 shutter-stratified samples (`M21`), surface caps solve two-sphere Laplace curvature (`R_dome = 2 R_bowl`), and falling waterfall sheets decompose into coherent refracting curtains (`curtain`), additive order-independent thin films/ligaments/oscillating glass beads (`filaments`), and reflected copies (`mirroredFall`, `mirroredSpray`).
5. **Dual-output range-preserving temporal handoff (`M21` `mist`):** Particle passes alpha-blend RGB radiance into target 0 while preserving destination alpha (scene range!), and simultaneously accumulate motion vectors, particle distance, and coverage into target 1 so `M24` temporal history can track dominant spray without ghosting stationary rock.

```mermaid
flowchart TD
    subgraph LOAD["Load-Time Bake (Frame 0 Once)"]
        M17A["M17 modes (24×48×1 WG)<br/>192 k-modes × 384 (r,t)"] --> M17B["M17 integrate (36×48×1 WG)<br/>waveKernel 288×384 RGBA16F (864 KiB)"]
    end

    subgraph SIM["Per-Frame Simulation & Accumulation (97/97 Post-Startup Frames)"]
        M16["M16 collide (163×1×1 WG)<br/>10,400 swept cliff arcs -> SplashFlight"] --> M18["M18 release/ringWave<br/>14,485 instanced quads -> 27 MiB ring atlas"]
        M17B --> M18
        M19["M19 advanceSpray (97×1×1 WG)<br/>12,400 breaking-wave drops"]
        M15A["M15 interceptLight (3600×1×1 WG)<br/>460,800 bubbles -> r² area grid (4.69 MiB)"] --> M15B["M15 bubbleLight (16×30×1 WG)<br/>Vertical extinction + bounce -> deepShadow"]
    end

    subgraph RENDER["View-Dependent Geometry & Optical Passes"]
        M18 --> M22S["M22 surface / curtain / mirroredFall"]
        M22F["M22 filaments (4× RGBA16F additive)<br/>& mirroredSpray"]
        M15B --> M21["M21 particle / sorted -> mist<br/>Dual-output (light+range-keep, motion+cov)"]
        M16 --> M21
        M19 --> M21
    end
```

### Subsystem Execution & Memory Summary (`flight.json`)

| Module | Pipe(s) | Entry Points | Cadence (98 Frames: 0 = Startup, 1–97 = Live) | Key GPU Buffers / Textures |
|---|---|---|---|---|
| **M15** | `35`, `36` | `interceptLight`, `bubbleLight` | Every frame (`98/98`): `3600×1×1` (`@128`), `16×30×1` (`@8×4×8`) | `Resolved bubbles` `31,795,200 B` (`496,800` × `64 B`), `Bubble projected area` `4,915,200 B` (`128×80×120` `u32`), `deepShadow` `128×272×128` `rgba8unorm` (`17.00 MiB`, shared) |
| **M16** | `37` | `collide` | Every frame (`98/98`): `163×1×1` (`@64`, `10,400` slots) | `Overhang triangles` `18,867,648 B` (`393,076` × `48 B` BVH), `Splash flights` `1,830,400 B` (`10,400` × `176 B`) |
| **M17** | `38`, `39` | `modes`, `integrate` | **Startup only (`1/98`)**: `24×48×1`, `36×48×1` (`@8×8`) | `Circular wave modes` `1,179,648 B` (`192×384` `vec4f`), `waveKernel` `288×384` `rgba16f` (**`864 KiB`**) |
| **M18** | `40` | `release`, `ringWave` | Every frame (`98/98`): `draw(6, 14485)` additive `RGBA16F` | `Wet cliff overhangs` `130,720 B` (`4,085` seeps), `Ripples from falling drops` `1536×2304` `rgba16f` (**`27.00 MiB`**) |
| **M19** | `41` | `advanceSpray` | Every frame (`98/98`): `97×1×1` (`@128`, `12,400` slots) | `Breaking wave spray` `595,200 B` (`12,400` × `48 B`) |
| **M21** | `57`, `58` | `particle`/`mist`, `sorted`/`mist` | `57`: `98/98` (3 draws/fr); `58`: `drawIndirect` on **2/97** live frames (`70, 71`) | `Bubble distance bins` `3,702,784 B`, `Bubble draw order` `1,843,216 B`; Dual-output `rgba16f` targets |
| **M22** | `53–56`, `59` | `flow` + `surface`, `curtain`, `mirroredFall`, `mirroredSpray`, `filaments` | Live: `surface` `71/97` (up to `15,800,736` idx), `curtain` `82/97` (`1,040,616` idx), `mirroredFall` `30/97` (`116,220` idx), `mirroredSpray` `30/97` (`1,539,606` idx), `filaments` `32/97` (`12,501,870` idx) | 4× `rgba16f` additive `Transmission` attachments for `filaments`; 2× `rgba16f` for `curtain`; `Splash rim trajectories` `512×384` `rgba16f` |

---

## 2. Module M15 — Bubble Illumination (`gpu15.wgsl`)

### 2.1 Pipeline & Data Structures
- **Volume Grid (`gpu15.wgsl:L632-L633, L689-L690`):** Covers the plunge basin `basinOrigin = (-3.75, -2.5, -25.0) m`, `basinSize = (4.0, 2.5, 3.75) m` at `32 cells/m` (**`3.125 cm` voxels**), giving `cloudGrid = vec3u(128, 80, 120)` (`1,228,800` voxels).
- **Atomic Accumulation Buffer (`area`, `buf 20`):** `1,228,800 × u32` (`4,915,200 B`), fixed-point scale `scaleArea = 4096.0` (`L702`).
- **Packed 3D Radiance Target (`radiance` / `deepShadow`, `tex 42`):** Written at offset `cloudOffset = (0, 192, 0)` inside the shared `128×272×128` `rgba8unorm` (`17.00 MiB`) 3D texture (`L633, L783`).
- **Bubble Population (`specks`, `buf 14`):** `496,800` `Bubble` records (`64 B` each: `p, age`, `v, radius`, `strain: vec4f`, `previous: vec4f`). `largeBubbles = 36,000` (`L683`) are reserved at the end for surface caps; `interceptLight` processes the `460,800` submerged bubbles (`id.x < arrayLength(&specks) - largeBubbles`, `L706`), divided into `primaryBubbles = 144,000` (`4 × largeBubbles`) and `316,800` finer micro-bubbles.

### 2.2 Granular Math, Constants & WGSL Citations

#### Pass 1: Projected-Area Splatting (`interceptLight`, `gpu15.wgsl:L704-L735`)
Instead of counting particles, Ravine deposits the **true overhead projected geometric cross-section per unit volume** ($\text{m}^2/\text{m}^3 = \text{m}^{-1}$):
1. **Oblate Spheroid Area Factor (`L675-L680, L723-L725`):** Each bubble encodes deformation `strain.xyz` giving polar/equatorial aspect ratio $q = \max(0.395,\, 1 - \|\text{strain.xyz}\|)$ along symmetry axis $\hat{a} = \text{polarAxis}(b)$. A volume-preserving oblate spheroid ($a^2 c = r^3 \Rightarrow a = r q^{-1/3}, c = r q^{2/3}$) viewed from vertical overhead direction $\hat{y}$ presents projected area $\pi r^2 \cdot F_{\text{area}}$, where:
   $$
   F_{\text{area}} = q^{-2/3}\sqrt{q^2 + (1 - q^2)\,a_y^2} \quad\text{(`L725`)}
   $$
   A horizontally flattened bubble ($a_y \approx 1, q < 1$) therefore intercepts $q^{-2/3} > 1$ more overhead light than a sphere of identical volume!
2. **Fade & Population Weight (`L713-L726`):**
   - Lifetime (`L685-L688`): `large` (`slot < 36,000`) = `8.0 s`; secondary primary (`36,000..143,999`) = `0.413 + 1.71·hash`; micro (`>= 144,000`) = `0.218 + 0.897·hash`.
   - Temporal envelope: $\text{opacity} = \operatorname{ramp}(0, 0.033, \text{age}) \cdot \operatorname{ramp}(T, 0.83 T, \text{age})$.
   - Scaling: $\text{fraction} = 0.82$ (primary) or $0.301$ (micro); volumetric rate $\text{rate} = \text{fraction}\cdot\text{opacity}\cdot 4096 \cdot (\pi \cdot 32^3) \cdot r^2 \cdot F_{\text{area}}$ (`L726`).
3. **Trilinear Atomic Deposition (`L727-L734`):** Splat across the $2\times 2\times 2$ voxel neighborhood using `(1-f, f)` weights (`atomicAdd`), eliminating grid-crossing pops.

#### Pass 2: Vertical Extinction & Multi-Scatter Bounce (`bubbleLight`, `gpu15.wgsl:L737-L786`)
Dispatched as `16×30×1` workgroups of `(8, 4, 8)` (`256` threads = `8×4` horizontal columns × `8` vertical segments of `10` cells = `80` cells tall):
1. **Horizontal 5-Tap Binomial Filter (`L749-L756`):** Each voxel averages $4\times$ center plus its 4 horizontal neighbors (`±x`, `±z`) divided by `8 * scaleArea`, yielding resolved area density $\sigma_{\text{res}}$ (`L756`).
2. **Resolved + Unresolved Micro-Bubble Coupling (`L759-L761`):** Samples continuous entrained air volume fraction $\phi_{\text{air}}$ (`waterVolume.w`) and boosts its extinction where resolved swarms cluster:
   $$
   \text{clustering} = 1 - e^{-3.31\,\sigma_{\text{res}}}, \qquad \sigma_t = 0.92\,\sigma_{\text{res}} + \phi_{\text{air}}\,(0.78 + 16.9\,\text{clustering}) \quad\text{(`L759-L760`)}
   $$
3. **Workgroup Vertical Prefix Integration (`L763-L785`):** Sums cell optical depth $\Delta\tau = \sigma_t / 32$ across each 10-cell strip into `var<workgroup> intervals: array<f32, 256>`, barriers once, accumulates optical depth from top down (`upper`) and total column optical depth (`entire`), then marches downward storing four physically distinct channels into `rgba8unorm` (`L779-L783`):
   $$
   \tau_{\text{up}} = \text{upper} + \frac{\sigma_t}{64}, \qquad \tau_{\text{down}} = \max(0,\, \text{entire} - \tau_{\text{up}})
   $$
   $$
   \text{R (sky)} = e^{-0.664\,\tau_{\text{up}}}, \qquad \text{G} = \sqrt{\frac{\sigma_{\text{res}}}{2.5}}, \qquad \text{B} = \sqrt{\frac{\sigma_t}{12}}, \qquad \text{A (bounce)} = e^{-0.156\,\tau_{\text{up}}}\bigl(1 - e^{-0.96\,\tau_{\text{down}}}\bigr)
   $$
   Notice the `sqrt` encoding in `G/B` (decoded as `2.5*sq(q.g)` and `12.*sq(q.b)` in `clusterAt`, `L642`) doubles precision at wispy plume fringes, and the **asymmetric diffuse attenuation** ($0.664$ direct sky vs. $0.156$ diffuse return from bubbles *below* via $1 - e^{-0.96\tau_{\text{down}}}$) produces the luminous turquoise under-glow of deep waterfall plunge clouds!

---

## 3. Modules M16–M18 — Overhang Collisions, Dispersion Table & Impact Rings

### 3.1 M16: Swept Overhang Collision & Persistent Strike Memory (`gpu16.wgsl`)
- **Purpose:** Traces **`10,400`** splash droplets leaving the waterfall impact bowl (`2` out of every `5` spray instances: `seed = (slot/2)*5 + 3 + slot%2`, `L275`), intersecting them against the displaced wet-cliff overhang BVH (`cliff`, `393,076` `FaceNode`s, `18.0 MiB`) and launching a secondary rebound bead on violent rock hits.
- **Stackless Skip-Pointer BVH Traversal (`sweepSheet`, `gpu16.wgsl:L101-L143`):** Each `FaceNode` stores an AABB `(a, b)`, subtree skip index `after`, and leaf triangle count `count`, followed inline by `count` triangles stored as `(v0, e1, e2)`. On AABB miss, `i = box.after` skips the entire subtree with **zero per-thread stack**. As hits narrow `best`, subsequent box tests dynamically clip against `[0, best]`.
- **Analytic Quadratic-Drag Primary Arc (`evaluateArc`, `gpu16.wgsl:L164-L174`):** Decouples vertical and horizontal quadratic drag with drag coefficient $k = 0.000216 / r$, terminal velocity $v_T = \sqrt{g/k}$, period $P = v_T/g$, and launch angle $\theta = \operatorname{atan}(h/v_T)$ (`L282-L287`). With $x = t/P - \theta$:
  $$
  y(t) = \frac{1}{k}\ln\!\left(\frac{\cos(\min(0,x))}{\cosh(\max(0,x))\cos\theta}\right), \quad v_y(t) = -v_T\begin{cases}\tan x & x \le 0 \\ \tanh x & x > 0\end{cases}
  $$
  $$
  \mathbf{s}(t) = \mathbf{o} + \hat{\mathbf{a}}\!\left(\frac{\ln(1 + k v_0 t)}{k} + 0.427\,t\right), \quad \mathbf{v}_{xz}(t) = \hat{\mathbf{a}}\!\left(\frac{v_0}{1 + k v_0 t} + 0.427\right)
  $$
  The $+0.427\text{ m/s}$ drift models outward air rushing away from the impact bowl. Total flight lifetime is closed-form: $T = P(\theta + \operatorname{asinh}(h/v_T))$ (`L286`).
- **Swept Chord Intersections (`firstStrike`, `gpu16.wgsl:L220-L243`):** Subdivides the flight into `ceil(arc.life * 56)` segments (`~18 ms` step, keeping chord sag `< 1 mm`) so fast droplets never tunnel through thin overhang shelves.
- **Weber-Number Secondary Cliff Splashing (`cliffSplash`, `gpu16.wgsl:L176-L218`):** On a rock hit with normal impact speed $v_n = \max(0, -\mathbf{n}\cdot\mathbf{v})$, evaluates the physical Weber number (water $\sigma/\rho = 7.25\times 10^{-5}\text{ m}^3/\text{s}^2$):
  $$
  \text{We} = \frac{2 r v_n^2}{7.25 \times 10^{-5}}, \qquad \text{split} = \operatorname{ramp}(21,\, 123,\, \text{We}) \quad\text{(`L179-L180`)}
  $$
  Below `split < 0.064 + 0.49·rough`, the drop stays on the cliff wall (feeding the wet film). Above threshold, it ejects a smaller rebound bead (`size = r·(0.317 + 0.198·split - 0.079·rough)`) with linearized closed-form drag (`ejected`, `L85-L94`, $\text{drag} = \max(0.124,\, 0.000216\sqrt{v_0^2 + g\max(0,y_0)}/\max(1.3\times 10^{-4}, r))$), solves water landing time via 15 bisection steps on `[0, 0.93 s]` (`L196-L201`), and sweeps `ceil(duration * 51)` secondary segments against the cliff (`L203-L212`). Only unobstructed water landings record `speed > 0` so only water strikes spawn rings!
- **Event-Cached Dual-Strike Persistence (`collide`, `gpu16.wgsl:L294-L306`):** Each `SplashFlight` (`176 B`) retains both `hit` (current event) and `last` (previous event). `firstStrike` runs **only when `hit.event != event`**, rotating `last = hit` so rings from the prior drop finish expanding cleanly after the slot recycles!

### 3.2 M17: Load-Time Gravity–Capillary Dispersion LUT (`gpu17.wgsl`)
Rather than integrating oscillatory wave modes per fragment, **M17** runs **once at startup** (`Frame 0`, `modes` `24×48×1` + `integrate` `36×48×1`) to precompute the exact linearized deep-water impulse response of a Gaussian pressure pulse ($\eta'' + \omega^2 \eta = -k p/\rho$, `gpu17.wgsl:L1-L49`):
- **Physical Constants (`L8-L12`):** `bands = 192` wavenumbers, $\Delta k = 6\text{ m}^{-1}$ ($k_i = (i + 0.5)\cdot 6 \in [3, 1149]\text{ m}^{-1}$), Gaussian footprint $\sigma = 3.4\text{ mm}$, effective viscosity $\nu = 2.7\times 10^{-6}\text{ m}^2/\text{s}$, surface tension $\gamma/\rho = 0.0725 / 1000 = 7.25\times 10^{-5}\text{ m}^3/\text{s}^2$.
- **Exact Dispersion & Bessel Basis (`modes`, `L19-L33`):** For $r = j\cdot 1\text{ mm}$ ($j \in [0, 287]$) and $t = j / 512\text{ s}$ ($j \in [0, 383]$, spanning `0..0.75 s`):
  $$
  \omega(k) = \sqrt{k\left(g + \frac{\gamma}{\rho}k^2\right)}, \qquad T(k,t) = k^2 \exp\!\left(-k^2\bigl(\tfrac{1}{2}\sigma^2 + 2\nu t\bigr)\right)\frac{\sin(\omega t)}{\omega}
  $$
  Evaluates $J_0(kr)$ and $\frac{\partial}{\partial r}J_0(kr) = -k J_1(kr)$ via 128-point midpoint quadrature over $\phi \in [0, \pi/2]$ (`L26-L29`):
  $$
  J_0(kr) = \frac{1}{128}\sum_{m=0}^{127}\cos(kr\cos\phi_m), \qquad \partial_r J_0(kr) = -\frac{1}{128}\sum_{m=0}^{127}k\cos\phi_m\sin(kr\cos\phi_m)
  $$
- **Inverse Hankel Reduction (`integrate`, `L37-L48`):** Contracts all 192 modes into `waveKernel` (**`288×384` `RGBA16F` = `864 KiB`**, `tex 43`), storing `(η, ∂η/∂r)` scaled by reference drop transfer `transfer = -1.6e-8 * stepK` (calibrated to a `2 mm` radius drop entering at `3 m/s`, `L46`).

### 3.3 M18: Instanced Impact Rings, Cavity Collapse & Worthington Jet (`gpu18.wgsl`)
Each frame, pipe 40 executes `draw(6, 14485)` with additive `RGBA16F` blending (`src=one, dst=one`) into the **`1536×2304` `RGBA16F` (`27.00 MiB`)** ring atlas (`tex 44`), mapped to three `256 px/m` world zones (`wavePool`, `L319-L323`): plunge `[-4.5,-25]` (`6×5 m`), mid `[-3,-7.5]` (`3×4 m`), upper `[-3,3.5]` (`3×4 m`).
- **Dual Event Sources (`touchdown`, `L645-L671`):**
  - Slots `0..10,399` (`10,400`): M16 `flights`, choosing the most recent water-touching strike (`hit` or `last`) with `speed > 0` and gating by local plunge turbulence `ramp(0.19, 0.61, plungeState(root).b)`.
  - Slots `10,400..14,484` (`4,085`): Overhang `seeps` (`dripEvent`, `L617-L631`) with steady supply rate `(0.071 + 2.2·supply²)(0.6 + 0.94a)`, formation `fill` phase, and analytic free-fall arrival `(v.y + sqrt(v.y² + 19.62 s.y)) / 9.81`.
- **Impulse Scaling, Foam Damping & Advection (`release`, `L688-L716`):**
  - Momentum scales as **$r^3 \cdot v_n$** normalized to the M17 reference drop (`2 mm`, `3 m/s`):
    $$
    M = \left(\frac{r}{0.002}\right)^3 \frac{v_n}{3}, \qquad \text{clear} = \exp(-2.87\,\text{air} - 1.32\,c_{\text{total}} - 2.42\,c_{\text{white}}) \quad\text{(`L691-L696`)}
    $$
    Foam rafts and entrained air aggressively damp short ripples! Inactive or weak rings (`t < 0` or `action < 0.032`) collapse off-screen (`vec4f(2,2,0,1)`).
  - Active quads bound the exact group-velocity wavefront: $\text{limit} = \min(0.287,\, \max(0.026 + 0.431 t,\, 3.8 R_{\text{cav}}))$ (`L705`) and advect downstream at **`0.74 × current.xy * t`** (`L707`)!
- **Near-Field Cavity Collapse & Central Worthington Jet (`cavitySize`, `dimple`, `ringWave`, `L676-L754`):**
  - Cavity radius & capillary–gravity collapse timescale (`L676-L681`):
    $$
    R_{\text{cav}} = \left(\frac{0.126\,r^3 v_n^2}{g}\right)^{1/4}, \qquad \tau_{\text{cav}} = \sqrt{\frac{R_{\text{cav}}}{g + 7.25\times 10^{-5}/R_{\text{cav}}^2}}
    $$
  - Inside `age = t / τ_cav < 3.78` and `r < 3.8 R_cav`, superposes a zero-net-volume Mexican-hat dimple `(1 - x)e^{-x}` (`L720-L724`) for both the expanding cavity depression (peak at `age = 0.69`, depth `-0.431`) and the upward Worthington rebound jet (peak at `age = 2.04`, height `+0.896`, narrower width `0.53 R_cav`), while attenuating the linear Hankel far-field (`1 - 0.81·collapse - 0.23·jet`) (`L741-L750`)!
  - Outputs **`vec4f(-dh_x, -dh_z, η, |∂η/∂r|)`** (`L753`), summed additively across all overlapping rings.

---

## 4. Module M19 — Breaking Wave Spray (`gpu19.wgsl`)

- **Pool Layout (`advanceSpray`, `gpu19.wgsl:L825-L860`):** `12,400` `SprayDrop` records (`48 B` each: `p, age`, `v, radius`, `previous, opacity`, `595,200 B` total, `buf 25`), dispatched as `97×1×1` workgroups (`@128`). Partitioned into **`9,200` lower rapids** (`slot < 9200`) and **`3,200` upper feeder** (`slot >= 9200`), grouped into `3,100` families of **4** (`1` leading drop + `3` lighter lateral satellites, `member = slot % 4`).
- **Hydraulic-Jump Trigger (`breakWave`, `L768-L823`):** Computes local streamwise velocity deceleration (`loss = dot(before.yz - after.yz, dir)` across `±6.3 cm`), positive hydraulic head rise (`head = after.x - before.x`), wave crest elevation (`rise`), and surface air/film (`air = sat(1.17·film + 0.82·water.w)`):
  $$
  \text{breaker} = \operatorname{ramp}(0.028, 0.67, \text{loss} + 3.41\,\text{head}), \qquad \text{power} = (0.081 + 0.34\,\text{air} + 0.47\,\text{breaker} + 0.43\,\text{crest})\operatorname{ramp}(0.29, 1.47, |\mathbf{v}|)
  $$
  Launches stochastically when `hash < ramp(0.146, 0.546, power)` (`L804-L805`), storing exact `previous = p` before each integration frame for motion vectors.
- **Semi-Implicit Quadratic-Drag Substepping (`L843-L858`):** Steps at `<= 1/120 s` (`steps = max(1, ceil(dt * 120))`) with `drag = (0.000216 / r) * |v|`, updating $\mathbf{v}^{n+1} = (\mathbf{v}^n - g h \hat{\mathbf{y}})/(1 + \text{drag}\cdot h)$ and midpoint position $\mathbf{p}^{n+1} = \mathbf{p}^n + \tfrac{1}{2}h(\mathbf{v}^{n+1} + \mathbf{v}^n)$, killing drops on water re-entry (`p.y < jumpLevel(p.xz) - r` after `age > 0.031 s`) or `age > 0.689 s`.

---

## 5. Module M21 — Particles, Resolved Bubbles & Dual-Output Mist (`gpu21.wgsl`)

### 5.1 Unified 10-Family Particle Dispatcher (`particleAt`, `gpu21.wgsl:L1497-L1786`)
Both `particle` (pipe `57`, direct instanced draws) and `sorted` (pipe `58`, `drawIndirect` via M13's 4,096-bin radix-sorted `Bubble draw order` on frames `70, 71`) invoke the same `particleAt(i, index)` vertex function spanning **10 distinct physical particle families**:

| Index Range | Count | Family & Physics Source | `kind` (`attr.w`) |
|---|---:|---|---|
| `0..25,999` (`%5 < 3`) | `15,600` | Waterfall ligament satellite chains (`launch` + `resist` entrained-air drag) | `-1` (shed) |
| `0..25,999` (`%5 >= 3`) | `10,400` | Primary impact-bowl splash flights (`M16` `flights`) | `-1` (shed) |
| `26,000..35,799` | `9,800` | Underwater suspended organic silt illuminated by caustic `waveBundle` | `+1` (bubble/silt) |
| `35,800..71,799` | `36,000` | **Floating surface bubble caps** (`capParticle`, `L1429-L1471`, `R_dome = 2 R_bowl`) | **`+3`** (cap) |
| `71,800..84,199` | `12,400` | Hydraulic-jump breaking spray (`M19` `streamSpray`) | `-1` (shed) |
| `84,200..99,439` | `15,240` | Splash-fan rim droplets (`ejection`, 127 fan seeds) | `-1` (shed) |
| `99,440..124,015` | `24,576` | Waterfall sheet-fold tearing chains (`3,072 × 8`, `attached` + `resist`) | `-1` (shed) |
| `124,016..584,815` | `460,800` | **Plunge-pool entrained bubbles** (`plume`, `M11/M15` `bubbles` + `clusterAt`) | **`2..2.41`** (gas) |
| `seepStart..+20,424` | `20,425` | `4,085` overhang drips (`seeps`, `kind=-1`) + `16,340` (`4×`) crown/jet droplets (`kind=-2`) | `-1` / `-2` |
| `reboundStart..+10,399` | `10,400` | Cliff-rebound secondary beads (`M16` `ejected`) | `-1` (shed) |
| `risingStart..` | var. | Gravel-bed rising bubble trains (families of 5, hydrostatic Boyle expansion `(1 - 0.097 y)^(-1/3)`) | **`2..2.41`** (gas) |

All particles apply a physical **`5.94 mm` camera aperture** focused at `4 m` (`coc = 0.00297 * res.y * 0.866 * |1/dist - 0.25|`, `L1721`), spreading defocused energy (`sq(size/rad)`) and elongating quads along camera-relative motion blur (`shutter ∈ [1.2, 3.4] ms`, `L1716-L1747`).

### 5.2 Nearby Resolved Oblate Bubble Entry/Exit Ray Optics (`bubbleSample`, `gpu21.wgsl:L1870-L1932`)
For submerged gas bubbles (`kind > 1.5`), Ravine resolves **exact entry and exit surface normals** on an oblate ellipsoid $\mathbf{x}^T \mathbf{M}\mathbf{x} = 1$, where $\mathbf{M} = \mathbf{I} + \mathbf{h}\mathbf{h}^T$ (`metric`, `L1863`) and $\mathbf{h} = \hat{\mathbf{p}}_{\text{view}}\sqrt{q^{-2}-1}$ (`L1735`):
1. **Analytic Entry & Exit Intersection (`L1875-L1893`):** Intersects view ray $\mathbf{d}=(0,0,1)$ with the ellipsoid (`entry`), computes water→air entry normal $\mathbf{n}_1 = \widehat{\mathbf{M}\mathbf{x}_1}$ ($\eta = 1.333$), refracts into air (`inside`), computes exact internal chord length $c = -2(\mathbf{t}\cdot\mathbf{M}\mathbf{x}_1)/(\mathbf{t}\cdot\mathbf{M}\mathbf{t})$ (`L1891`), finds exit normal $\mathbf{n}_2 = \widehat{\mathbf{M}(\mathbf{x}_1 + c\mathbf{t})}$, and refracts air→water ($\eta = 0.75019$, `transmittedRay`).
2. **Exact Fresnel Series + TIR Ring (`L1899-L1913`):** Sums the full internal reflection geometric series $T = (1 - F_1)(1 - F_2)/(1 - F_1 F_2)$, transitions smoothly into Total Internal Reflection at critical angle $\sin\theta_c = 1/1.333 = 0.75019$ (`tir`, `L1900`), and adds the bright bright-band critical-angle ring `line = exp(-((i - 0.736)/width)²)` (`L1910`).
3. **Environment Coupling for Resolved Bubbles (`resolved = ramp(1.77, 6.42, radius_px) * focus`, `L1914-L1928`):** When a bubble spans `> 1.77 px`, `bubbleLight` (`L1810-L1859`) refracts upward rays through the live moving surface into the `canopy` stereographic sky dome (including `surfaceFoam` froth!), reprojects downward rays into the `scene` bed buffer, and marches **4 exponential steps (`localRadiance`, `L1791-L1808`)** through M15's `clusterAt` bubble volume!
4. **8–16 Zero-Covariance Space–Time Shutter Samples (`L2047-L2074`):** Integrates `bubbleSample` across the motion-blurred shutter span `[lo, hi]` using an 8-point zero-pairwise-covariance aperture pattern (`(1,3), (-5,-5), (7,-1), ...`) so slanted highlights keep identical width regardless of bubble direction, then attenuates behind the opaque plume using `history` veil depth (`L2066-L2072`).

### 5.3 Two-Sphere Laplace Surface Caps (`capParticle` + `throughCap`, `gpu21.wgsl:L1429-L1471, L1940-L2039`)
Floating surface bubbles (`kind > 2.5`) obey Young–Laplace pressure equilibrium: because the upper film has **two** air/water interfaces while the submerged bowl has **one**, the dome curvature radius is **exactly twice** the bowl radius (`curvature = 2` vs `1`, `L1983`). Both spherical caps share the water contact circle (`ring = 0.977 - 0.237·exp(-Bo)`, Bond number $Bo = (r/l_c)^2$, $l_c = 2.715\text{ mm}$, `L1462-L1463`) while preserving gas volume `pow(4/volume, 1/3)` (`L1469`). `throughCap` (`L1940-L1973`) traces **2 internal bounces** between the upper dome (double-interface film reflectance $R_{\text{film}} = 2R/(1+R)$) and lower bowl, switching cleanly between above-water and underwater camera views (`under = a.ellipsoid.w < 0`).

### 5.4 Dual-Output Range-Preserving Mist Blend (`mist`, `gpu21.wgsl:L1934-L1937` & `flight.json` pipes `57–58`)
```wgsl
@fragment fn mist(a:Drop)->Composite{
    let light=dropLight(a);
    return Composite(light, vec4f(a.travel, a.attr.x, sat(light.a)));
}
```
Look at the **asymmetric hardware blend states** verified in `flight.json` (`pipes 57 & 58`):
- **`@location(0) light` (`rgba16float`):** `color = src-alpha · src + (1 - src-alpha) · dst`, **`alpha = zero · src + one · dst`!**
  - Standard over-blends spray/bubble RGB into the scene while **preserving destination alpha untouched** (which holds the opaque/water range needed by downstream passes!).
- **`@location(1) particles` (`rgba16float`):** `color = src-alpha · src + (1 - src-alpha) · dst`, **`alpha = one · src + (1 - src-alpha) · dst`!**
  - Simultaneously blends the particle's 2D screen motion vector `a.travel` (`rg`) and distance `a.attr.x` (`b`), while accumulating total transparent coverage $\alpha_{\text{new}} = \alpha_{\text{src}} + (1 - \alpha_{\text{src}})\alpha_{\text{dst}}$ in `a`! Downstream temporal history (`M24`) checks this coverage to follow dominant spray/droplets without smearing stationary cliff rock behind them.

---

## 6. Module M22 — Falling Water, Coherent Curtains & Additive Thin Filaments (`gpu22.wgsl`)

### 6.1 Unified Vertex Deformer (`flow`, `gpu22.wgsl:L1372-L1403`)
A single vertex shader `flow` drives all 5 pipelines (`surface`, `curtain`, `mirroredFall`, `mirroredSpray`, `filaments`) by switching on vertex color tags `a.tint`:
1. **Pool & Rapids Surface (`tint.a < 0.01`, `L1375-L1381`):** Evaluates `surfaceHeight(p.xz)` (`swellHeight + ringWaves + capillaries`) plus `riffleLevel(p.xz)` for `z > 7.23 m`. (Notice `flight.json`: the opening frame draws **`15,800,736` indices** in pipe `53` `surface` alone!)
2. **Ejection Fans, Solved Rims & Quadrupole-Oscillating Pinch Drops (`tint.r < 0.5`, `eject`, `L1340-L1354`):**
   - `tint.g > 0.5`: `leadingEdge` (`L1301-L1313`) reads the 256-point solved rim trajectory from `torrent` (`rimRow = 1296`) and extrudes a variable-radius liquid tube.
   - `tint.g > 0.1`: `pinchDrop` (`L1315-L1338`) reads severed drop records (`rimRow + 256`) and animates Rayleigh **quadrupole surface-tension oscillation** along the severed neck axis:
     $$
     \omega = \sqrt{\frac{8\sigma}{\rho r^3}}, \qquad s(t) = \exp\!\bigl(0.434\cos(\omega t)\,e^{-4.73 t}\bigr) \quad\text{(`L1328-L1330`)}
     $$
     Deforming the unit sphere volume-preservingly ($\mathbf{u} = s\,\mathbf{n}_\parallel + s^{-1/2}\mathbf{n}_\perp$, exact inverse-transpose normal)!
   - Else: `ejection` (`L650-L663`) evaluates the stretching splash sheet with Taylor–Culick retraction speed $v_r = \sqrt{2\sigma/(\rho h)}$ (`L635`) and rim pull offsets.
3. **Rayleigh–Plateau Stretching Ligaments (`tint.b > 0`, `ligament`, `L1262-L1298`):** Contracts cross-section by mass conservation ($r \propto \sqrt{v_z / |\mathbf{v}|}$), grows capillary pinch-off instability at wavelength $\lambda \approx 9 r_0$ on timescale $\tau = \sqrt{\rho r^3 / \sigma}$ (`L1283`) using a **constant birth-phase carrier frequency** (preventing phase drift over long runtimes!), and necks strands into trains of beads.
4. **Main Waterfall Curtain (`L1387-L1403`):** Queries M7's 256-row sill history `launch(x, born)` at the parcel's birth time `-time`, applies `foldSheet` thickness conservation $h(t) = Q / |\mathbf{v}(t)|$ (`L697`), and computes finite-difference streamwise normals (`sheetNormal`, `L1361-L1370`) comparing adjacent release times at the same instant.

### 6.2 Five Specialized Optical Fragment Stages (`gpu22.wgsl`)

| Pipeline / Entry | Targets & Blend | Core Optical Mechanism |
|---|---|---|
| **`53` `surface`** (`L1750-L1768`) | `1× rgba16f` opaque | Writes `(octNormal, foam_or_-leafContact, range)` for the pool & rapids. Skips waves behind opaque depth (`L1753`) and clips rays inside the `67 mm` lens port (`t < 0.065`, `L1757`). Adds `leafContact` capillary meniscus slope (`L1764-L1766`). |
| **`54` `curtain`** (`L1422-L1491, L1746`) | `2× rgba16f` opaque (`face`, `inlet`) | Tracks dynamic Jacobian sheet thinning `filmThickness = supply · |∂(x,age)/∂(px,py)| · W · v / |dpdx × dpdy|` (`L1410-L1416`) to tear thin holes (`fill < 0.018` discards). Packs `(air, fill)` losslessly into `fp16` `[2, 4)` via `jetPhase = 2 + (round(31·air) + 32·round(31·fill))/512` (`L751-L753`), while `inlet` preserves `(x, age, thickness, air)` for `M23` refraction. |
| **`59` `filaments`** (`L1493-L1732`) | **`4× rgba16f` additive (`one, one`)** (`optics`, `velocity`, `orientation`, `bead`) | Order-independent weighted accumulation of thin ribbons, ligaments, splash fans, and **`glassBead` oscillating droplets (`L1560-L1606`)**! `glassBead` executes an exact **3-bounce internal ray trace** inside the deformed quadrupole ellipsoid (`beadMap`, `L1544`) with air/water TIR and dynamic waterfall curtain occlusion (`beadLight`). Thin sheets accumulate `(τ, w·L, w·t, w)`, velocity moment `(v, rebound)·w`, and clear-interface orientation moment `n·w` for `M23`'s `dispersed` pass! |
| **`55` `mirroredFall`** (`L1769-L1799`) | `1× rgba16f` opaque | Renders the waterfall and breaking rapids into the reflection/canopy map using `jetRadiance` (`L1180-L1241`, 6-step internal extinction march along refracted ray through `jetField` + parallax-corrected `plungeLight` cube probes!) and `whitewater`. |
| **`56` `mirroredSpray`** (`L1519-L1541`) | `1× rgba16f` alpha-RGB / keep-A | Evaluates the identical `opticalFilm` shader (`L1523`) for reflected spray/beads, converting optical depth $\tau_x$ to opacity $1 - e^{-1.36\tau_x}$ and refracting/reflecting `plungeLight` on clear films (`clear > 0.013`). |

---

## 7. What Ravine Does Exceptionally Well (and Lessons for Loft)

1. **One Event Drives Every Modality (Zero Visual Contradiction):** A single droplet's `(position, radius, v_n, launch_time)` drives its cliff bounce (`M16`), its exact gravity–capillary ring wave (`M17/M18`), its splash-crown/Worthington jet droplets (`M21`), and — because `M18`'s ring atlas feeds both `waterNormal` and `M8`'s solar refraction — its **reflected sky warp and moving underwater caustic simultaneously**.
2. **Pre-Integrated Physics Replaces Per-Pixel Heuristics:** Baking 192 damped gravity–capillary Hankel modes once into `864 KiB` (`M17`) and scaling by physical $r^3 v_n$ + cavity collapse (`M18`) yields unmistakably real water ripples at trivial fragment cost — far better than stacked sine waves.
3. **Projected-Area Radiative Coupling (`M15`) & Adaptive Optical Fidelity (`M21`):** Weighting bubble extinction by true oblate-spheroid cross-section (`r² · F_area`) and seamlessly escalating from volume mist → analytical disk → 8–16-sample entry/exit ellipsoid ray-tracing + two-sphere Laplace caps as camera resolution permits keeps energy continuous across zoom.
4. **Dual-Output Range-Preserving Transparent Blending (`M21` `mist`):** Blending particle RGB with `alpha: (zero, one)` preserves scene range in target 0 while target 1 accumulates motion vectors and coverage — solving transparent temporal anti-aliasing in one pass. *(Actionable Loft takeaway from `2026-12-28_ravine.md`: Loft's `crates/loft-runner` already supports per-target write masks, though `loft-passes` exposes one blend mode — exposing per-target write masks avoids extra passes for transparent temporal history.)*
5. **What NOT to Copy Blindly:** Ravine's raw triangle budget (`15.8M` indices for `surface` + `12.5M` for `filaments` + `18 MiB` overhang BVH + `27 MiB` ring atlas) is heavy single-scene brute force. Loft should adopt the **mathematical contracts** (`M17` `864 KiB` Hankel LUT, `M18` $r^3 v_n$ ring superposition, `M15` `r²` area weighting, `M21` dual-output range-preserving mist & entry/exit bubble optics, `M22` Rayleigh–Plateau & quadrupole drop oscillation) on top of Loft's lean, economical geometry and composable `stdlib/` shaders.
