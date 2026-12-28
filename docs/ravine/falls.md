[Ravine guide](README.md) · [Water, waves and foam](water.md)

# From a pulse at the lip to a ring in the pool

Follow one bright fold down the falls. Its width changes, the water behind it goes dark, a fan leaves the pool near its foot, threads separate into drops and bubbles return to the surface. Each transition needs a little information from the previous one. The captured shaders tell us exactly which information crosses many of these boundaries.

| Visible feature | State carried forward | Where to look |
|---|---|---|
| A crest stretching down the fall | Discharge, launch velocity, air and birth time | [Sheet](#1-from-the-sill-to-the-pool) |
| A dark band through the fall and a disturbed pool | Two different reductions of the same parcels | [Footprints](#2-where-the-sheet-casts-a-shadow-and-where-it-hits) |
| A splash separating into beads | Launch event, strand length, radius and material share | [Rims](#3-why-a-splash-breaks-into-fingers) |
| The white core under the impact | Velocity, gas fraction, bubble area and depth | [Plume](#4-what-drives-the-underwater-plume) and [bubbles](#5-from-entrained-air-to-individual-bubbles) |
| A drop hitting a ledge, then a ripple | Event time, contact position, radius and speed | [Flight](#6-where-the-spray-lands) and [rings](#7-how-one-drop-makes-many-rings) |

Numbers below use metres and seconds. Worked examples evaluate the equations with illustrative inputs. The links locate shader definitions in the capture. The [pipeline ledger](architecture.md) gives dispatch counts. The original host mesh construction and clean timing are unavailable.

## 1. From the sill to the pool

### 1.1 A history becomes a shape

At age $a$, look up the [lip gauge](water.md#31-measure-discharge-before-interpolation) at birth time $b=t-a$. The 240 Hz history spans about 1.07 seconds. A second 120 Hz record supplies crest height and vertical speed. The shader extrapolates the crest with $0.61a$ times vertical speed limited to ±0.244 m/s. It divides measured momentum by discharge with a 0.021 denominator floor, bounds the downstream component to 1.19–1.976 m/s before adding fluctuations, floors the adjusted discharge per width at 0.009 m²/s and caps air at 0.91.

Perturbations use transverse position and **birth time**. Two evaluations of a travelling fold therefore see the same random inputs. The history lookup clamps at its ends. Very old parcels cannot recover an arbitrarily old launch.

[M7 · gauge, 199–215](../../out/studies/ravine-20261228/index.html#7-199) · [M9 · launch, 346–372](../../out/studies/ravine-20261228/index.html#9-346)

### 1.2 Stretch, shear and fold

The mesh labels each point with transverse coordinate $x=u-0.5$ and flight age $a=4.1v-3$. Negative ages blend into the feeder. The positive-age path uses the reference mesh plus launch height, notch and velocity corrections. Its ballistic part corresponds to a drop of $0.21a+4.905a^2$. With downstream speed $w$ and discharge per width $q$, the column depth is

$$
H(a)=\frac{q}{\sqrt{w^2+(0.21+9.81a)^2}}.
$$

At $q=0.323$ and $w=1.6$, depth falls from 200 mm at release to 39.3 mm at 0.8 s. A packed coordinate stores the square root of relative depth. Squaring it gives the fraction of $H$ to move inward along the normal. Different layers then shear in different directions. A second displacement grows with age and depends on launch coordinates, so the sheet can billow and overlap.

The normal at a fold compares neighbours **at one instant**. Moving along the sheet changes birth time. Following a droplet holds birth time fixed. The two derivatives have different jobs. The normal uses transverse offsets ±0.0087 and age offsets ±5.8 ms, with orientation checked against the rest normal.

[M14 · foldSheet, 560–603](../../out/studies/ravine-20261228/index.html#14-560) · [M22 · sheetNormal and flow, 1353–1405](../../out/studies/ravine-20261228/index.html#22-1353)

### 1.3 Local thinning controls what survives rasterization

For screen coordinates $i,j$, world position $p$, lip width $W$ and nominal ballistic speed $s$, relative thickness is

$$
T=\min\left(1.37,\quad S\,W s\,
\frac{|\det\partial(x,a)/\partial(i,j)|}
{\max(10^{-14},|\partial_i p\times\partial_j p|)}\right).
$$

Supply $S$ blends from 1 to $q/0.323$. Both areas refer to the same screen footprint. If a fold doubles world area at fixed material area, uncapped thickness halves. This detects extra stretch beyond the smooth ballistic change already represented by $H$.

A thresholded coverage field opens holes. Fragments below 0.018 fill disappear. Near the lip, feeder foam and slopes blend into falling-sheet detail over roughly 0.11 s. One target carries an octahedral normal, packed air and fill at five bits each, and range. Another retains $x,a,T$ and launch air. A crest and a falling fold at equal elevation remain distinguishable.

Separate edge threads shrink approximately as $\sqrt{w/s}$. A wavelength of nine rest radii sets the disturbance along a ligament, with frequency limited to 71 Hz. Birth phase keeps the disturbance moving with the water.

[M22 · jetPhase, 744–749](../../out/studies/ravine-20261228/index.html#22-744) · [M22 · ligament, 1262–1298](../../out/studies/ravine-20261228/index.html#22-1262) · [M22 · filmThickness and jetSurface, 1407–1487](../../out/studies/ravine-20261228/index.html#22-1407)

## 2. Where the sheet casts a shadow and where it hits

### 2.1 Project parcels onto a moving surface

M14 evaluates the fold again for volume samples. A parcel represents $V=q\,\Delta X\,\Delta a$ using a stored measure. Beginning at 0.8 s, parcels within $B=0.156$ m vertically of the plunge surface contribute to a 64 × 64 map at 4 cm spacing. Let $h$ be height above that surface, $d=0.21+9.81a$ downward speed, $v_y$ pool velocity upwards and $u$ average horizontal drift. The estimated crossing and flow contribution are

$$
X_c=X+u h/d,\qquad Q=V\max(0,d+v_y)\frac{1-|h|/B}{B}.
$$

The tent integrates to one over $[-B,B]$. With steady relative speed and dense sampling, a crossing contributes its volume once when integrated over time. A rising pool intercepts more water. The horizontal projection uses the simpler ballistic speed.

Four integer atomics add $2^{24}Q(1,u_x,u_z,\mathrm{air})$ after rounding. A 9 × 9 Gaussian with 6 cm standard deviation spreads the result and a factor 625 converts per-cell flow to flow per area. The normalization includes weights outside the finite map, so border impacts lose influence. These channels drive the [pool response](water.md#41-impact-creates-a-pressure-footprint), splash launches and underwater injection.

[M14 · intercept, deposit and spread, 674–754](../../out/studies/ravine-20261228/index.html#14-674)

### 2.2 Integrate light through the same geometry

The optical pass multiplies volume by a churn factor limited to 0.24–1.44, distributes it among eight cells of a sheared 64 × 192 × 48 grid and counts 16,384 units per nominal 61 mL cell. This extra weighting affects light independently of the impact budget.

Eight lanes each read six cells of a column. Sharing section totals lets each cell recover near and far thicknesses $N,F$ including half its own density $d_c$ on each side. Four stored channels are

$$
(e^{-1.56N},\sqrt{d_c},e^{-1.46F},1-e^{-0.47(N+F)}).
$$

A thin bright edge and a thick backlit core can share a surface normal and still transmit different light. Rebounding fans get a separate overhead field. A 32 × 40 sample pattern per fan deposits into 2 cm cells on a 192 × 64 × 128 grid. A transverse filter gives the centre half the weight and four neighbours one eighth each. A vertical scan in four 16-row sections yields overhead attenuation including $e^{-2.51A}$ for accumulated material above.

[M14 · coordinates, 605–615](../../out/studies/ravine-20261228/index.html#14-605) · [M14 · transmit, 756–794](../../out/studies/ravine-20261228/index.html#14-756) · [M14 · loft and overhead, 796–868](../../out/studies/ravine-20261228/index.html#14-796)

## 3. Why a splash breaks into fingers

### 3.1 Keep the launch event fixed

Each seed cycles every 0.58–1.297 s. Seven candidate locations compete by incident volume. At step $i$ a candidate replaces the current choice with probability $Q_i/\sum_{j\le i}Q_j$. Multiplying by its later survival probabilities gives final probability $Q_i/\sum_jQ_j$. A strong jet can originate several fans. Low total supply suppresses fan power.

The selected foot and launch velocity persist for that cycle. The velocity scale $\sqrt{2g\Delta h}$ comes from fall height, modified by local current, foam drift, wave speed and seeded scatter. A later wave can pass underneath without dragging the fan along. Across the fan, correlated variations of release delay and velocity seed fingers. The retracting film uses the capillary speed scale $\sqrt{2\sigma/(\rho H)}$, about 0.38 m/s at 1 mm thickness.

[M9 · splashClock and freeFan, 478–534](../../out/studies/ravine-20261228/index.html#9-478) · [M9 · rebound, 808–852](../../out/studies/ravine-20261228/index.html#9-808)

### 3.2 Resolve just the rim

One 256-lane group follows a 254 mm material interval. The spacing $\Delta s=0.254/255$ is about 0.996 mm. Seven smoothing passes with weights $(1,2,1)/4$ precede peak detection. Quadratic interpolation places the peaks between samples. The shader bounds the list at 32 sites and supplies a central site if none qualify.

The group replays up to 188 ms in 64 steps, activating each element only after birth. For neighbour vectors $d_l,d_r$, define $\ell_i=\sqrt{|d_i|^2+(0.86\Delta s)^2}$ and $L=(\ell_l+\ell_r)/2$. Radius and restoring acceleration follow

$$
r=r_0\sqrt{\Delta s/L},\qquad
a_\sigma=\frac{\sigma}{\rho rL}
\left(\frac{d_l}{\ell_l}+\frac{d_r}{\ell_r}\right).
$$

Straight symmetric neighbours cancel. Stretching thins the thread while keeping $r^2L$ fixed. Neighbour velocity differences damp oscillation. Each active step accumulates $\Delta t/\max(0.001,\sqrt{\rho r^3/\sigma})$. At $r=2$ mm, $\rho=998$ and $\sigma=0.072$, one capillary time is 10.5 ms. Coupling fades between 1.3 and 5.3 accumulated times. Beyond the replay budget beads continue under free acceleration.

[M9 · capillarity, 854–921](../../out/studies/ravine-20261228/index.html#9-854) · [M9 · strand integration, 922–988](../../out/studies/ravine-20261228/index.html#9-922)

### 3.3 Give the separated bead a volume

Adjacent sites share material with complementary weights. Each site averages centre and velocity by supplied volume and estimates how much the neck can retain. Retained stock is limited to 1.37 times the reconstructed neck demand and bounded by available material after release. Stock is counted in volume divided by $\pi$. A remainder $M$ gives sphere radius $(3M/4)^{1/3}$.

The draw path reconstructs thread and bead. The bead oscillation uses $\omega^2=8\sigma/(\rho R^3)$ with the full site radius floored at 1.42 mm. Keeping the clock tied to unsplit stock avoids sudden changes during transfer. Axial stretch $s$ and two transverse factors $s^{-1/2}$ multiply to one. This is a local volume argument. The fan launch model has no demonstrated matching debit from the pool.

[M9 · partition, 989–1056](../../out/studies/ravine-20261228/index.html#9-989) · [M22 · rim geometry, 1301–1339](../../out/studies/ravine-20261228/index.html#22-1301)

## 4. What drives the underwater plume

### 4.1 Drag air down and let it escape

The underwater coordinates span 4 × 2.5 × 3.75 m at 16 samples/m, implying 64 × 40 × 60 cells. A 1/60 s predictor traces a midpoint departure for velocity. Gas has its own upward slip $0.235+0.142\alpha$ for local gas fraction $\alpha$. Buoyancy contributes $7.9\alpha$ to vertical acceleration. Near the top 17 cm the incident field supplies downward forcing and entrainment. Gas retention of 0.979 per step alone implies a half-life of about 0.54 s. Transport, injection and escape change the visible lifetime.

[M11 · coordinates, 784–805](../../out/studies/ravine-20261228/index.html#11-784) · [M11 · plume update, 989–1038](../../out/studies/ravine-20261228/index.html#11-989)

### 4.2 Why the pressure stencil matters

The shader stores positive-face velocities. In an open interior cell the forward gradient $G_xP=P_{i+1}-P_i$ and backward divergence $D_xu=u_i-u_{i-1}$ compose to the ordinary three-point second difference. Adding three axes gives six neighbours. The potential absorbs the time and spatial scale. Warm start at 0.973 times the old potential, relax and project with

$$
P' = 0.174P+0.826\,\frac{\sum_{n=1}^6 P_n-Du^*}{6},
\qquad u'=u^*-GP.
$$

Thus $Du'=Du^*-DGP$ is exactly the residual in the fully open interior. A closed neighbour contributes the central potential, partial openness interpolates, and the top has zero potential. Projection masks faces and copies gas unchanged. Across the recorded run each P24 divergence dispatch was followed by five P25 relaxation dispatches and one P26 projection. The [trace](architecture.md) gives no measured residual. Semi-Lagrangian interpolation can diffuse gas even with a converged pressure solve.

[M12 · divergence, relax and project, 1–54](../../out/studies/ravine-20261228/index.html#12-1)

## 5. From entrained air to individual bubbles

### 5.1 Distinct lifetimes and shapes

Index boundaries separate 36,000 large-bubble slots, further launch-history slots through 144,000, and a population drawing five candidates weighted by liquid and gas. These are allocation rules conditional on dispatch size. A bubble can initially descend with the injected flow, drift, rise and fragment. Hydrostatic pressure $p=101325-9790\min(0,y)$ changes radius as $p^{-1/3}$. At 2 m below the reference level the radius is about 94.3% of its surface value.

The shape forcing compares inertia and buoyancy to surface tension through $\mathrm{We}=2\rho r v_{\rm slip}^2/\sigma$ and $\mathrm{Bo}=4\rho gr^2/\sigma$. An analytically advanced damped oscillator uses $\omega_0^2=12\sigma/(\rho r^3)$. Small bubbles below 0.72 mm remain round. A 0.395 minimum aspect ratio bounds distortion. Vertical support of the deformed bubble determines when it reaches the interface. A separate 36,000-slot cap range can then drift and drain on the surface.

[M11 · populations, 762–837](../../out/studies/ravine-20261228/index.html#11-762) · [M11 · deformation, 839–880](../../out/studies/ravine-20261228/index.html#11-839) · [M11 · trajectories and caps, 881–995](../../out/studies/ravine-20261228/index.html#11-881)

### 5.2 Give a cloud an optical footprint

At 32 samples/m, a second volume receives each bubble’s projected area distributed trilinearly. For aspect ratio $q$ and symmetry axis $n$ the area is $\pi r^2 q^{-2/3}\sqrt{q^2+(1-q^2)n_y^2}$. A sphere gives $\pi r^2$ from every direction. Local area density $A$ drives clustering $C=1-e^{-3.31A}$ and extinction $0.92A+\alpha(0.78+16.9C)$. Column integration provides both directions of attenuation. This couples individually resolved bubbles to the brightness of the surrounding cloudy water.

[M15 · interceptLight and column integration, 706–786](../../out/studies/ravine-20261228/index.html#15-706)

## 6. Where the spray lands

### 6.1 Overhang trajectories and collisions

Two of every five spray seed indices select an overhang path. The flight law approximates drag independently on horizontal and vertical components. With $k=0.000216/r$, terminal speed $v_T=\sqrt{g/k}$ and $\tau=v_T/g$, the vertical solution uses a tangent before the apex and a hyperbolic tangent after it, both timed from the apex. Horizontal travel includes $\log(1+kut)/k$ and wind drift.

A stackless traversal skips missed subtrees and tests displaced triangles against flight chords. At 1/56 s, gravity alone gives maximum chord sag $g\Delta t^2/8=0.391$ mm. Drag changes that estimate. Pool intersection uses a plane at $y=0$. A wall hit can generate a rough rebound gated by Weber number over 21–123. The second flight uses a simpler drag solution and 15 bisections over 0.93 s, roughly 28 μs final interval. A second blocking wall suppresses the landing speed. Event storage preserves the previous landing as well as the current one.

[M16 · flight and sweep, 97–157](../../out/studies/ravine-20261228/index.html#16-97) · [M16 · bounce and collision, 178–258](../../out/studies/ravine-20261228/index.html#16-178) · [M16 · event cache, 271–308](../../out/studies/ravine-20261228/index.html#16-271)

### 6.2 Short-lived breaking-wave spray

M19 has a different source. Upper and lower groups probe nearby wave state at offsets including ±6.3 cm, mixing crest change with fresh foam. Drag is integrated in steps at most 1/120 s. After a 31 ms grace period a drop submerged by its radius can retire. Lifetime is limited to 0.689 s. This allows a breaking crest to shed small fast highlights away from the main waterfall.

[M19 · breakWave and advanceSpray, 763–860](../../out/studies/ravine-20261228/index.html#19-763)

## 7. How one drop makes many rings

### 7.1 Precompute the radial impulse response

A gravity–capillary disturbance disperses. M17 samples 192 wavenumbers $k_j=6(j+1/2)$ rad/m with $\omega_j^2=gk_j+7.25\times10^{-5}k_j^3$. A 128-point angular quadrature over a quadrant yields the circular average $J_0(kr)$ and its radial derivative. The reference height kernel is

$$
-1.6\times10^{-8}\sum_j 6\,J_0(k_jr)\,k_j^2
\frac{\sin(\omega_jt)}{\omega_j}
\exp[-k_j^2(0.0034^2/2+2\nu t)],
\qquad \nu=2.7\times10^{-6}.
$$

The Gaussian footprint suppresses tiny scales at birth. Viscous damping progressively removes high frequencies. The coefficient agrees with momentum $I$ of a 2 mm radius water drop at 3 m/s, since $I/(2\pi\rho)=2r^3v/3=1.6\times10^{-8}$. The lookup table carries both displacement and slope at 1 mm radial and 1/512 s temporal spacing.

[M17 · impulse response, 1–49](../../out/studies/ravine-20261228/index.html#17-1)

### 7.2 Stamp only credible impacts

M18 combines seep timing and a 10,400-slot range of cached flights, checking for a valid positive landing speed. Seep cycles leave at least 138 ms beyond flight. Relative momentum $(r/0.002)^3 v/3$ is capped at 5.3, attenuated exponentially by foam and air, and faded with age. Action below 0.032 is culled. Ring centres drift by $0.74ut$ with the current. The footprint radius is limited to 287 mm and the packet tapers near its moving boundary.

At the centre the shader adds a nonlinear cavity and collapse jet with scales

$$
R=(0.126r^3v^2/g)^{1/4},\qquad
\tau_c=\sqrt{R/(g+0.0000725/R^2)}.
$$

The reference drop gives $R\approx5.52$ mm and $\tau_c\approx21.3$ ms. The depression peaks near $0.69\tau_c$, the narrower upward jet near $2.04\tau_c$. Both use $(1-x)e^{-x}$ with $x=(d/w)^2$ at radial distance $d$. The integral over an infinite plane is $\pi w^2\int_0^\infty(1-x)e^{-x}dx=0$. The raised collar compensates the centre. Clipping at pool edges or finite support weakens this identity. The fragment returns negative horizontal derivatives, height and absolute slope for surface reconstruction.

[M18 · touchdown, 620–677](../../out/studies/ravine-20261228/index.html#18-620) · [M18 · release and ringWave, 679–754](../../out/studies/ravine-20261228/index.html#18-679)

## 8. What survives into the draw

### 8.1 Bound the work per particle

M13 rejects distant candidates beyond 8.2 m and assigns visible items to 4,096 logarithmic depth bins. Atomic increments give ranks within bins. A 256-lane scan handles 16 bins per lane, then a scatter uses prefix offsets and ranks. The indirect draw uses six vertices per instance. Sorting is approximate inside a bin. M21 reconstructs distinct cohorts and accounts for projected motion during shutter exposure.

[M13 · binning and scatter, 100–167](../../out/studies/ravine-20261228/index.html#13-100) · [M21 · particleAt, 1385–1699](../../out/studies/ravine-20261228/index.html#21-1385) · [M21 · projection, 1713–1777](../../out/studies/ravine-20261228/index.html#21-1713)

### 8.2 Preserve interfaces and motion

M21 intersects a ray with a deformed bubble. Two Fresnel factors yield a transmission term $(1-F_1)(1-F_2)/(1-F_1F_2)$, the sum of repeated internal returns under fixed interface factors. Total internal reflection needs separate handling. Surface caps use two spherical constructions with a 2:1 radius ratio and a reflected path. Particle outputs include motion and depth.

M22 handles the rebounding film, beads, detached water and a mirrored fall. It retains coverage, normals and velocity for later composition and bounds the work following internal ray exits. The downstream optics can therefore distinguish a transparent gap, a moving film, a trapped air interface and a dense column at the same apparent brightness.

[M21 · bubbles and caps, 1863–2035](../../out/studies/ravine-20261228/index.html#21-1863) · [M22 · film and beads, 1489–1606](../../out/studies/ravine-20261228/index.html#22-1489) · [M22 · tears, 1607–1731](../../out/studies/ravine-20261228/index.html#22-1607) · [M22 · mirroredFall, 1769](../../out/studies/ravine-20261228/index.html#22-1769)
