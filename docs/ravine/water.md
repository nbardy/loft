[Ravine guide](README.md) · [Falling water, spray and bubbles](falls.md)

# Water that remembers where it has been

Watch where a white streak starts, how it turns at a rock and where it disappears. Then watch a reflected branch across that streak. Three different things move through the same patch of water. A disturbance travels at a wave speed, a raft travels with the surface current, and the reflection moves with the slope. Ravine gives each a different equation and ties them together at specific places.

This chapter follows the captured shader entry points. M numbers address the local [source reader](../../out/studies/ravine-20261228/index.html#7-1). Rates below are shader time increments and dimensions inferred from addressing. See the [recorded schedule](architecture.md) for the number of dispatches per frame, which varies over the flight. Numerical examples evaluate the formulas. They are independent of display exposure.

## 1. Locate the water before choosing an equation

### 1.1 A map of the interacting fields

The horizontal plane is world $x,z$, with $y$ up. A common sampled texture called `torrent` contains several rectangles, each with its own origin and units. A texel next to another rectangle can belong to a completely different time or coordinate system. The read functions clamp to half-texel centres. The feeder reverses the stored second velocity component on its way back into world space.

| Region or record | Logical extent | Scale | What it hands forward |
|---|---:|---:|---|
| Boulder channel | 112 × 208 | 16 cells/m | Elevation, two velocities, entrained fraction |
| Upper feeder | 112 × 64 | 16 cells/m | Same variables, opposite longitudinal orientation |
| Sill history | 32 × 256 per strip | 240 records/s per column | Flow and separately measured discharge |
| Feeder detail | 192 × 256 plus a history strip | 64 cells/m | Crest height, vertical speed, foam and fresh air |
| Impact | 64 × 64 | 25 cells/m | Liquid, horizontal momentum and air flux per area |
| Plunge surface | 256 × 256 | 40 cells/m | Displacement, vertical speed, foam and permeability |
| Pool film | 384 × 768 | 48 cells/m | Horizontal drift, total and young foam, separate carried coordinates |
| Riffle film | 480 × 224 | 40 cells/m | Surface current and two foam populations, axes transposed |
| Shelf | 288 × 576 | 48 cells/m | Two heights and two vertical velocities |
| Landing rings | One 6 × 5 m patch and two 3 × 4 m patches | 256 samples/m | Signed slopes and displacement |

See [M9 · field readers, 265–337](../../out/studies/ravine-20261228/index.html#9-265), [M7 · pack, 191–216](../../out/studies/ravine-20261228/index.html#7-191) and [M11 · shelf reader, 583–605](../../out/studies/ravine-20261228/index.html#11-583).

### 1.2 Follow one disturbance

The upper flow crosses a gauge. Its history launches [a sheet with a measurable flight time](falls.md#1-from-the-sill-to-the-pool). The sheet deposits impulses on the moving plunge surface. The impulse map drives a depression, a rising rim, lateral foam transport and splash launches. Farther downstream another solver carries shallow flow over mapped boulders. Shorter disturbances ride on both reaches. The architecture couples particular observables, such as discharge and incident momentum. There is no demonstrated global water inventory across all these fields.

## 2. Why a stationary pool can touch a steep rock

### 2.1 The variables that cross a cell face

Write bed elevation as $b$, surface elevation as $\eta$, depth as $h=\max(0,\eta-b)$, horizontal velocity as $\mathbf u$, and air fraction as $a$. The full precision update stores elevation and velocities. Across each face it transports

$$
Q(h)=h(1,u_x,u_z,a), \qquad
F(Q,\mathbf n)=(\mathbf u\cdot\mathbf n)Q+(0,\tfrac12gh^2\mathbf n,0).
$$

Both sides first use a common sill $s=\max(b_L,b_R)$. Reconstruct $h_i^*=\max(0,\eta_i-s)$ and take the larger signal speed $c=\max_i(|\mathbf u_i\cdot\mathbf n|+\sqrt{g h_i^*})$. The outward contribution for the cell on the left is

$$
G_L=\tfrac12(F_L^*+F_R^*-c(Q_R^*-Q_L^*))-(0,\tfrac12g(h_L^*)^2\mathbf n,0).
$$

This is a local Lax–Friedrichs flux with a hydrostatic correction. Four outward contributions update the cell by $Q'=Q-(\Delta t/\Delta x)\sum G_L$. The momentum correction represents the local bed force. [M7 · reconstruction, 17–52](../../out/studies/ravine-20261228/index.html#7-17) and [M7 · update, 106–131](../../out/studies/ravine-20261228/index.html#7-106) show both halves of the calculation.

**Check a submerged step.** Let the two beds stand at 0 and 0.2 m and both surfaces at 0.5 m. At rest both reconstructed depths are 0.3 m. The normal pressure is $9.81(0.3)^2/2=0.44145$ on each side. The subtraction cancels it. No spurious momentum launches from this face. Different air fractions can still diffuse through the numerical flux.

### 2.2 Where the physical assumptions end

The grid interval is 0.0625 m and the step is 1/240 s. The ratio $\Delta t/\Delta x=1/15$ turns a normal speed of 2 m/s at 0.25 m depth into a directional Courant number of about 0.238. This example says nothing conclusive about the largest sum of directional Courant numbers in a run.

Depth is clipped nonnegative. Dividing momentum by at least 12 mm of depth controls velocity near the dry line. A smooth mobility transition from 3 to 25 mm, depth-dependent drag and a 4.08 m/s cap dissipate energy. The two reaches have prescribed edges and separate inlet clocks. Three oscillations modulate pressure and two drive transverse eddies. At the inlet the longitudinal speed multiplier is $1+3.81\,\delta\eta$. A 1 cm rise increases that speed by 3.81%. Boundary forcing, dry-cell clipping and drag all matter when interpreting a conservation test. [M7 · supply and clocks, 54–108](../../out/studies/ravine-20261228/index.html#7-54)

### 2.3 Where the rock gets wet

A dry cell stores its own bed height. Interpolating that value straight into a neighbouring water vertex would pull the surface up the boulder. `wetState` gathers a 3 × 3 neighbourhood within the same reach. Each contributor gains weight across 8–38 mm depth and the centre gets nine times the ordinary weight. With little support the result fades toward a reference elevation 18 cm below the supplied level.

A second pass within `pack` estimates the wetting front from eight azimuths at radii 1, 3, 7 and 13 cells. The longest cardinal sample reaches 81.25 cm. Wet neighbours contribute elevation with inverse squared radius. For an obstruction rising $z$ above a 17 mm allowance at distance $r$, the blocked fraction is

$$
B=\frac{(z/r)^2}{1+(z/r)^2}=\sin^2\theta .
$$

A 45° obstruction blocks half the cosine-weighted contribution in that direction before distance attenuation. Each azimuth keeps its highest attenuated obstruction. Its immediate neighbour also supplies a separate contact term. The resulting record carries waterline, bed, broad obstruction and contact. The whitewater shader attenuates open sky by $\exp(-2.39B_\mathrm{broad}-1.11B_\mathrm{contact})$. The same bed that redirects momentum therefore darkens the thin film beside it. [M7 · wet and shore states, 133–198](../../out/studies/ravine-20261228/index.html#7-133) · [M21 · whitewater, 942–982](../../out/studies/ravine-20261228/index.html#21-942)

## 3. How the crest survives the lip

### 3.1 Measure discharge before interpolation

At row 210, columns 38–69 each write their own circular history. The gauge blends rows 210 and 211 with weight 0.172 on the latter. Packing places the newest records first and holds the oldest available sample during startup. The span of 256 ticks is about 1.067 s.

The second strip stores $q=h\max(0,-u_z)$, $h$, $q u_x$ and $-q u_z$. Take neighbouring outlets with depths 0.2 and 0 m and forward speeds 2 and 0 m/s. Interpolating their measured fluxes halfway gives 0.2 m²/s. Multiplying their separately averaged depth and speed gives 0.1 m²/s. That factor of two changes the width of the waterfall. The launch reader divides the sampled momentum by a floored flux, then applies a separate crest correction. [M7 · gauge, 96–105](../../out/studies/ravine-20261228/index.html#7-96) · [M7 · flux strip, 199–215](../../out/studies/ravine-20261228/index.html#7-199) · [M9 · launch, 346–372](../../out/studies/ravine-20261228/index.html#9-346)

### 3.2 Add a moving short-wave field

The feeder detail samples 5.5 cm upstream, downstream and across the flow. A velocity decrease along the streamline, cross-stream shear and a height difference increase the breaker response. The shader backtraces a parcel, reads its displacement and velocity, and applies a five-point Laplacian around the departure point.

For grid Laplacian $D$ without spacing factors, acceleration is $(64\cdot0.66)^2D+317(P-h)$, where $P$ is a texture-driven displacement modulated by breaker energy. Its 120 Hz Courant number is 0.352. It damps the updated velocity, advances height with that velocity and adds a small smoothing term. Air is produced preferentially on rising crests, then deposits into a slower foam population. The last 64 columns store successive launch rows at 120 Hz. The falling curtain samples the crest at the parcel’s birth time. [M9 · whitecaps, 626–690](../../out/studies/ravine-20261228/index.html#9-626)

## 4. Where the pool rises and where it sinks

### 4.1 Impact creates a pressure footprint

A submerged jet pushes the surface down. Water turning outward produces an elevated rim. `surge` converts incoming flux $J$ into a bounded core weight $1-e^{-1.773J}$. It samples another footprint 34 cm back along a regularized radial direction. A return ridge grows outside the core. The target rise includes $+0.098$ m times the rim and $-0.173$ m times the core, plus turbulent variation and aeration. A restoring term of strength 184 acts near the impact.

At 40 cells/m and 120 Hz, wave speed 1.13 m/s gives a Courant number of 0.377. Each neighbour contributes its height difference times its permeability. A closed neighbour produces no normal difference. With pressure forcing $P$, damping $\gamma$ and an edge sponge $S$ the update is

$$
v'=\frac{v+\Delta t[(40\cdot1.13)^2D+P]}{1+\gamma\Delta t},\qquad
h'=(h+\Delta t\,v'+0.036D)(1-0.14S).
$$

The wave field stays on the grid. Foam in its third channel follows backtraced drift. The sponge strengthens near the outer 34 cells so the edge of this 6.4 m simulation does not become a second shoreline. [M9 · surge, 554–624](../../out/studies/ravine-20261228/index.html#9-554)

### 4.2 Longer waves cross the shelf

Two bands use a 60 Hz staggered height and velocity update. An eastern face uses the current cell’s east coefficient, a western face uses the western neighbour’s east coefficient. Shared coefficients make paired fluxes cancel across a depth discontinuity. The supplied coefficients determine where solid boundaries occur. Each band adds restoring force, drag and three sinusoidal sources. The two carrier frequencies are $479/256$ and $648/256$ Hz, about 1.87 and 2.53 Hz. A dry corner stores a frame count modulo 60 and seconds modulo 256. The forcing repeats at that period. The water state need not repeat.

Reconstruction combines four bilinear reads with cubic B-spline weights. Smooth slopes help the reflected image survive a cell crossing. [M10 · propagate, 1–54](../../out/studies/ravine-20261228/index.html#10-1) · [M11 · shelfBands, 583–605](../../out/studies/ravine-20261228/index.html#11-583)

## 5. How foam turns into streaks and holes

### 5.1 Separate entrainment, cover and age

M7 estimates compression from negative velocity divergence and uses a Froude number $|\mathbf u|/\sqrt{g\max(0.025,h)}$. Breaking turns on between 0.72 and 1.76. For a source $S$ and escape rate $E$, the air update

$$
a'=\frac{a+\Delta t S}{1+\Delta t(S+E)}
$$

keeps a bounded input in $[0,1]$ for nonnegative rates. Constant rates approach $S/(S+E)$. The escape rate varies from 0.294 to 0.802 per second. The surface has its own velocity, cover $C$ and fresh fraction $Y$. A separate loss rate on $Y$, plus $Y\le C$, lets a raft drain while its outline remains. [M7 · entrainment, 123–131](../../out/studies/ravine-20261228/index.html#7-123)

### 5.2 Transport the outline and its internal texture together

Both 60 Hz film solvers estimate departure with a midpoint velocity. A separable four-by-four cubic reconstruction limits each interpolation between its two central samples. This suppresses ringing beside a sharp edge. It also introduces diffusion and does not guarantee that the integrated foam area stays constant.

- **Pool.** Drift responds to the impact momentum, an outward return current, eddies and the local height gradient. A wetness gradient removes the incoming normal component at banks. Convergence increases the loading of existing foam. Divergence opens holes. Older foam breaks faster with local rotation. [M9 · carryFoam, 692–806](../../out/studies/ravine-20261228/index.html#9-692)
- **Rapids.** The skin target includes 1.08–1.30 times the depth-averaged flow plus lateral agitation. A rising surface along the velocity indicates a roller. Below 21 cm clearance the velocity turns along the bank. Surface production combines entrained air, breaking, compression and vorticity. [M9 · riffles, 1058–1132](../../out/studies/ravine-20261228/index.html#9-1058)

Two more pool fields accumulate departure displacements in metres. They reset 12 ticks apart on a 24-tick cycle. At 60 Hz each lasts 0.4 s. At either reset the other field has full visual weight. Fine cells stay attached to a turning raft without accumulating unbounded stretching. Close to the camera the film perturbs normals and makes individual glints. The foam shader combines transported cover, fresh air, impact and wave height, then saturates optical coverage as layers pile up. [M21 · film coordinates, 909–938](../../out/studies/ravine-20261228/index.html#21-909) · [M23 · foam use, 2084–2088](../../out/studies/ravine-20261228/index.html#23-2084)

## 6. What reaches a pixel

### 6.1 Keep wave height and slope consistent

The common height function combines a slowly warped swell, travelling trains, a wake expanding at 1.6 m/s, shelf bands, impact displacement and landing rings. Fourteen shorter waves use $k_i=39.07\,2^{0.204i}$ and

$$
\omega_i^2=gk_i+7.25\times10^{-5}k_i^3.
$$

Wavelengths run from about 161 to 26 mm. A cosine height weighted by $A/k$ supplies a negative gradient proportional to $A\sin\phi$. This makes short waves visible in reflections with very little silhouette movement. The phase also carries a drift, texture perturbation and a local orbital displacement derived from shelf velocity divided by frequency. The analytic slope omits derivatives of these modulations.

Along the view direction the projected footprint grows at grazing angles. The shader fades each harmonic as $k$ times its directional footprint rises from 1.19 to 5.43. Mesh height uses a fixed 34 mm footprint. The normal uses distance and image height, a central difference of the long swell, the analytic short-wave slopes and the radial impact gradients. [M11 · swell, 606–655](../../out/studies/ravine-20261228/index.html#11-606) · [M11 · capillaries and normal, 656–714](../../out/studies/ravine-20261228/index.html#11-656)

### 6.2 Contact with a curling leaf

A 64 × 256 linked grid at eight cells/m narrows the search among 192 possible leaf records. The shader resolves each nearby leaf into its own longitudinal and transverse frame. It estimates the closest edge using a local tangent, limits the longitudinal correction to 0.091 of the leaf length, then evaluates the curled edge’s actual lift.

The physical length scale $\ell_c=\sqrt{\sigma/(\rho g)}$ is about 2.7 mm. For distance $d$ to the edge and projected pixel width $p$, the slope term scales as

$$
\frac{\ell_c}{w}\exp(-d/w),\qquad w=\ell_c+0.41p.
$$

Its integral along a half-line stays $\ell_c$ as the footprint broadens. Edge lift between 0.52 and 3.7 mm removes the meniscus. A separate contact shadow falls off more slowly. This approximation changes local slopes and shadow. It supplies no force to the shallow-water solver.

The surface draw preserves opaque depth for later refraction and excludes the first 6.5 cm inside the lens port. It writes an octahedral normal, a signed channel distinguishing rapid aeration from leaf shadow, and range. Those values connect the running simulation to the optical composite. [M22 · leaf shape and bins, 756–832](../../out/studies/ravine-20261228/index.html#22-756) · [M22 · contact, 834–867](../../out/studies/ravine-20261228/index.html#22-834) · [M22 · surface, 1750–1768](../../out/studies/ravine-20261228/index.html#22-1750)

The related [free-rim calculation](falls.md#3-why-a-splash-breaks-into-fingers) uses the same surface tension in a different physical regime. A thread’s radius controls its breakup time, while a floating leaf’s meniscus decays over the capillary length.
