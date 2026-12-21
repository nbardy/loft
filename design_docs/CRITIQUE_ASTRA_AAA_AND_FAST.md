# Astra optics · Why the glass is hard to see

**Build the light landing on the table first.** The prism already spends 192 paths per pixel looking for colour in the glass.
The shader gives that light nowhere to land. More samples would give us a cleaner picture of the same mistake.
The bridge has the opposite problem. There is a convincing room, but the glass barely reflects anything we recognize in it.
Keep these plates as engineering controls. Lead the next gallery with a clear prism casting a spectrum and a ball turning fire upside down.

I inspected the six lossless B plates at native size. They match the primary checkout’s gallery evidence byte for byte.
The four studies are 1600×900. Both v4 views are 1200×520 at frame 84. **Gallery A/B switches individual effects or groups of effects within each renderer.**
File references below are relative to [optics_library](../scenes/optics_library/) and [inserts](../scenes/serenity_studies/inserts/).

## 1. What failed in the pictures

### Dispersion · incomplete light transport and an unhelpful composition

- **`prism_lens-b.png`** looks like three product swatches suspended above black acrylic. The centre reads as two rainbow decals joined by a black zipper.
  The cyan disc on the left bends a few streaks. There is no recognizable object to invert. The emerald steals the darkest and brightest facets.
- The disc is a clipped biconvex N-BK7 lens. In `prism_lens.wgsl:31–65` the lens, prism and block clear the floor by 160, 65 and 140 mm respectively in metre units. They really do float.
- The colour is earned. `pl_trace_wavelength` samples Fresnel reflection, refraction and total internal reflection (TIR), with Beer attenuation over travelled distance and up to eight events.
  The weak link is what those rays see. `pl_env_radiance` mirrors two angular slits via `abs(rd.x)`. The symmetric fans are views of a distant source through different faces.
- At lines 230–236 the floor flips the ray’s Y component and applies an arbitrary grazing gain. It can mirror a prism but cannot display diffuse irradiance, a contact shadow or a projected spectrum.
  There is no finite beam, diffuse bounce or receiving surface shader. The title “The split beam” promises a photograph this graph cannot take.
- The generated B graph overrides 16 to 192 samples. Lines 289–319 compute one pixel-centre direction outside the loop and reuse the same seeds across pixels.
  That is 276.48 million primary paths with **one spatial sample per pixel**. The stepped top edge survives. Interpolating already-attenuated RGB anchors also approximates spectral absorption.

### Serenity · separate the centre post, the windscreen and the quartz tube

- **`bridge-wide-b.png`** has the best art direction here. Leather, amber switches and the little dinosaurs give scale. Keep them.
  The right chair back falls into black, cool trim competes with the screens, and the ribbed post dies into a nearly black sill. The windows read as holes.
- **`cockpit-wide-planet-b.png`** is the gallery’s “Column”. City lights and green limb dominate. The broad blue-black spine divides the picture without catching a recognizable desk or gauge reflection.
  Across the whole wide shot only 2.44% of pixels change by more than eight codes, versus 6.57% here. In the latter’s post crop the 95th percentile change is just **2 codes**.
  I measured the largest absolute 8-bit RGB channel change per pixel on PNG A/B, using `x=[520,680), y=[80,295)` from the top left for the crop. This measures visibility of the edit.
- Calling this 1-spp raster misses the cause. `extras_scene.loft` declares **two 4× MSAA exposures**. `extras.loft` draws sky, fittings and alpha glazing, then resolves through forward film.
  Coverage helps silhouettes. It cannot generate an off-camera reflection. The single-sample contact depth also cannot describe every covered edge.
- Follow `surface.wgsl` from `shade` through `bridgeLight` to `watchLight` (716, 458, 289). The opaque bridge returns early, before the general indirect shading below.
  A masked strip stands in for desk bounce, `watchCrevice` paints rib occlusion and `watchVeil` adds glare. `extras-surface.wgsl` gives Extra vertices constant transfer. The graph’s radiance volume alone proves little here.
- Read `bridge.cjs` alongside lines 750–811. B adds normal filtering, an 18 mm slab at 532 nm, perimeter dust and depth wrap. It still blends over the sky.
  The reflected source is orbital radiance plus authored highlights and sill colours. The exterior in `sky-cockpit.wgsl` has its own heading and planet setup. There is no ray back to that amber gauge.
- **`serenity_optics_study-b.png`** is a separate single-centre-ray SDF render. Its orange double squiggle looks printed on red plastic. Broken ribs and icy, stippled collar undersides make it look cheap.
  `serenity_optics_study.wgsl:294–322` really bends RGB at 145 and 133 mm radii, then samples `ser_ember_core` once, 115 mm into the bore. No volume integral, far wall or reflected machinery.
  Worse, `mix(refl,thru,trans)` assigns even absorbed energy to reflection. The bright blue stripe is added by hand. Three unshadowed lights and a sky lookup cannot put the filament into the collar.

### Metal and pane · useful torture tests, weak hero shots

- **`metal_edges-b.png`** has good steel and brass highlight widths. The magenta test rod wins the composition, hairline chrome breaks up, and the four counterbores reflect the same bright bands like punched foil.
  `metal_edges.wgsl:181–188,253–281` shades the floor from the backdrop and the metal from analytic lights and cards. No bracket shadow, mutual reflection or socket visibility. Grain is a hash of world height.
  Keep the anisotropic GGX and conductor Fresnel. The [73.2% reduction in temporal error](ASTRA_GATE2_CODE_AUDIT.md) is meaningful for that horizontal test. Filtering a lobe cannot cover a missed rod.
- **`glass_pane_raster-b.png`** reads as a red slash across a reticle. The broad pale stripe and evenly frosted rectangle say “overlay”. The sharp ticks and comb give little depth information.
  The graph deliberately pushes 135 mm of flint, a 280 mm bow and frost density 2.5. The frame and rod are quads. Even the floor’s reflected bars are procedural paint.
  `fs_glass_pane` projects a local slab exit and validates four opaque taps per colour. That solves foreground leakage. A single depth layer cannot reveal hidden scenery or trace a curved rear face.

## 2. AAA bake · one optical bench, two photographs

Use metres in transport. Lay 20 mm warm porcelain and charcoal checks into honed slate. Leave a pale matte strip crossing the spectrum, with a single fine engraved scale.
Give the slate a broad grazing reflection and the glass a narrow one. Use a tall side softbox, a smaller overhead rectangle and a black flag cutting one rim.
Make the boxes finite emitters seen by all rays. Keep white highlights below the shoulder until the last display pass. Turn wrap and bloom off during lighting approval.

### Photograph A · the rainbow belongs on the bench

1. Mount one clear 60° flint prism with 40 mm equilateral sides by its ends. Show the triangular end, a polished face and a thin bevel in three-quarter view. Keep the clamp outside the beam.
2. Send a horizontal white beam along +X through a 1 mm high × 12 mm wide slit, half-divergence ≤0.05°. Put the entry midpoint at (0,210) mm in the vertical XY section.
   Set the inward entry normal 60° below +X and the outward exit normal along +X. The exit face is vertical at x=17.32 mm. This turns the current sideways split down onto y=0.
3. With the shader’s Cauchy fit (nd=1.7847, Vd=25.76), compute r=asin(sin(60°)/n), δ=asin(n sin(60°−r)).
   The ray exits at y=210−17.32 tan(60°−r) mm and lands at x=17.32+y cot δ. These are predictions for the central ray, before beam width or lens blur.
4. At 450 / 532 / 650 nm expect δ=71.91° / 68.20° / 65.51° and **x=82.4 / 97.1 / 108.3 mm**. Blue lands nearer the stand. The visible separation is about 26 mm.
   Frame that patch at ≥100 pixels across. A plane prism separates angles without focusing a broad source. Widen the slit and the colours overlap. Keep the fill off the receiver with a flag.
5. Let the cast shadow and white entrance glint identify the source. Only show a beam in air if a weak scattering medium earns it. The glass should still read as clear in monochrome.

### Photograph B · the inverted flame

1. Rest an 80 mm N-BK7 ball on a check boundary. Put a small burner 240 mm behind its centre, slightly off-axis. Frame the upright forked tip beside its inverted image and leave the ball’s bottom visible.
2. For R=40 mm and n=1.5168 the paraxial focal length nR/[2(n−1)] is 58.70 mm from centre, 18.70 mm beyond the surface.
   Aim a separate collimated white key through the centre, arcsin(40/58.70) ≈ 42.96° down toward camera-right. Expect focus √(58.70²−40²) ≈ 42.96 mm from contact. Test with a 1 mm pencil before opening the stop.
   The extended flame gives a broad warm return. The small key makes the hard focus. Keep a faint grazing flame reflection distinct from the inverted transmitted tip and a restrained chromatic fringe.
3. Adapt the 3D sheet and soot field in `inserts/pipe-embers.wgsl::combustion`. Advect a forked hot sheet upward inside a bounded volume. Derive spectral emission j and extinction σ from temperature and soot.
   March only the intersected segment, including reflected and refracted rays. Per step add T·j·(1−exp(−σΔs))/σ, using T·j·Δs at zero extinction, then update T. Freeze time during accumulation.
4. Sample luminous cells by emitted power for spill onto slate and metal, including visibility and transmittance. Exclude matching direct volume emission on diffuse continuations if sampled explicitly. Preserve it on specular rays.

### GPU passes · 0 LOC in `crates/`

Keep cameras, mounts, material values, light spectra and receiver transforms in `scenes/optics_library/`. Put reusable WGSL and Loft schedules in `stdlib/render/` and `stdlib/engines/`.
Borrow the medium stack and deposit/gather pattern from [spectral_path.wgsl](../stdlib/render/spectral_path.wgsl) and [spectral_caustic.loft](../stdlib/engines/spectral_caustic.loft).
Their default 65,536 photons over 128² texels × four bands average one launch per bin before misses. A 4 m chart has 31.25 mm texels. Our entire blue-to-red spread fits in one texel width.

1. **Clear and launch.** Use a local 128×32 mm receiver at 512×128 texels, centred on each predicted footprint. Clear 256 wavelength planes of atomic u32 flux, 64 MiB total.
   Launch 8,192 equal-power rays per plane, 2,097,152 total, in 64-thread groups. Stratify the aperture and angular cone. Use common 380–780 nm bin centres for light and camera.
2. **Trace.** Share analytic sphere, convex face clipping and plane tests. Use [glass.wgsl](../stdlib/materials/glass.wgsl) in importance mode from lights and radiance mode from the eye.
   Carry one wavelength, outward geometric normals and a medium stack. Update on transmission only. Sample Fresnel once, reflect on TIR and multiply by exp(−σₐ(λ)·distance) inside each medium.
   Fit σₐ(λ)=−ln(Tbulk(λ))/d from internal transmission at known thickness d. Exclude face losses. As a sanity check, normal-incidence single-face reflectance should be 4.22% for the ball and 7.94% for the flint at the d line.
3. **Deposit.** Stop at the first opaque hit. Only transmitted chains reaching the designated matte receiver splat to four neighbours with normalized tent weights. Count escaped, blocked and out-of-chart power.
   For smooth glass with stochastic Fresnel, surviving relative power ≤1. At scale 65,536 even all 8,192 rays in one texel sum to ≤2²⁹. Clear between batches and merge means in f32.
4. **Gather.** Multiply decoded sums by source spectral power per nm divided by launches per plane and texel area. No second incidence cosine. Multiply irradiance by the diffuse BRDF ρ(λ)/π at the hit.
   Reserve that transmitted key-to-diffuse path for the map. Exclude its duplicate from eye tracing. Keep unobstructed direct light, glossy reflection and later diffuse bounces. Never add the map over the finished image.
5. **Integrate.** Jitter subpixels independently of wavelength using pixel-scrambled PMJ. Sample boxes explicitly, combine with BSDF hits by multiple importance sampling, and follow diffuse and glossy continuations.
   Start with 12 events and compensated roulette after four. Track depth truncation. Accumulate signed `glass_spectral_weight_ee` contributions in f32 before gamut mapping. Avoid Cinema’s per-sample positive clamp here.
   For the directly visible matte patch, integrate all planes once into a sharp linear plate with the actual tile reflectance. Replace that term only. Through glass, gather at the path wavelength.
6. **Budget.** Bake once per optical setup. Start at 960×540 × 32 paths, then 1600×900 × 256 (368.64M camera paths), in progressive batches. Use 16×16 tiles to prioritize noisy rims and indirect light.
   Compare independent half-bakes. Double photon density and halve texel pitch in a cropped reference to expose splat bias. Denoise indirect diffuse only. Keep the caustic, reticle and specular edges sharp.

### Cinema Serenity · make the room visible in the glass

- Fork [orbital_burn/cinema.loft](../scenes/orbital_burn/cinema.loft) at the scene level. Reuse its indexed BVH, refit, split accumulation and film. Freeze frame 84 with both `watch.cjs` cameras.
  Include posed `Extra` triangles, glazing, `extraPlace`, cabin deformation and `extrasCut` in all ray queries. Verify silhouettes against raster before lighting. The fitted hull tree alone misses the set.
- Carry `finish.wgsl` rest charts and projected ray footprints into hits. Separate dielectric blue paint, rubbed exposed steel, matte gasket and satin ribs. Let one warm desk reflection cross the lower ribs under cool earthshine.
- `cinema_surface.wgsl` resumes a sheet ray along its original direction. Add a solid-interface event for the two windscreen faces, intersect the seal, reuse the planet orientation on escape and let reflected rays find CRTs, amber gauges and chair backs.
  A flat parallel pane offsets nearby objects and preserves distant star directions. Resist bending the horizon. Sample practical emitters with shadow rays and trace 6–10 events without adding `watchLight`, baked bounce or AO again.
- For the separate quartz close-up trace air → quartz → gas → quartz → air, integrate the bore between hits and let copper and ribs see the same fire. A dark seal and one hot broken reflection will sell wall thickness.

## 3. Fast must hold up with the divider hidden

- **Bench.** Resolve the spectral bake to a mipmapped linear irradiance atlas for neutral checks. Project in bench coordinates before shading. Camera motion costs a lookup. Moving glass or light invalidates it.
  For dragging, recompute a 16-band reduced map or project slit footprints from the two Snell solves. Conserve integrated power as width changes. Refresh the full bake on release.
- **Glass.** Trace analytic entry and exit in RGB, with Fresnel, Beer and one internal reflection. For quartz use separate F·reflection and (1−F)·Beer·(1−F₂)·transmission terms. March a cached 3D flame in 8–16 steps on both reflected and transmitted rays.
- **Coverage.** Give SDF silhouettes two rotated subpixel samples, four at depth or normal breaks. For the pane resolve four jittered colour/depth pairs after refraction. Keep per-tap rejection. Filter ticks and checks by footprint.
  Keep the bridge’s existing MSAA. Filter subpixel grooves and specular normals, then reject temporal history at disocclusions and moving highlights. Never blur the whole post to hide sparkle.
- **Light and stock.** Bake static diffuse return including Extra geometry. Replace overlapping fake fills. Prefilter local probes with the `ibl_octa.loft` pattern and render a clipped planar cabin reflection per windscreen side.
  Mount tubes in the bracket with dark ferrule seats, turned grain in part space and a grazing box across the chamfer. Use a thinner raked pane with recessed seals and asymmetric grime. Keep both red rods in QA only.
- **M4 target, unmeasured.** Aim for 1280×720 p95 ≤16.7 ms, allocating 6 ms opaque, 5 glass and volume, 3 lighting and reflections, 2.7 resolve and film. Reduce probe update frequency before sacrificing edge coverage.
  Profile 300 warmed frames per scene under `agent-build --zero-contention` and `tools/gpu_lock.sh`. Report adapter, overrides, p95, peak memory and bake time separately. No timing claim follows from these stills.

## Release the pair when the cause is visible

Lock camera, exposure and film across Fast and AAA. Show both at normal size, then crops and separate reflection, transmission, indirect and caustic passes.
With fixed index the fan must collapse. With the beam blocked the patch must vanish. Check monochromatic centroids within 1 mm and integrated deposited flux within 1% of accepted flux.
Move the burner and watch the inverted fork track oppositely. Kill one CRT and lose its reflection and spill. Dolly past the post and check for crawling ribs, detached highlights and foreground leaks.
If a viewer still needs the difference loupe to find the glass, change the light placement and framing before buying another sample.
