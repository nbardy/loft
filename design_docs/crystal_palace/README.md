# What the Crystal Palace film suggests for Loft

**Proposal.** Spend the next round of work on editable geometry and staging.
Test how much they improve an image before investing in another renderer.
Keep construction rules in authored Loft libraries and fitting experiments in
tools. The compiler and generic runner have no reason to know what a camera
barrel, a rib cage or an arcade is.

Open [index.html](index.html) locally to toggle grayscale, blur and quarter
size. The five timed frames come from [Thomas Ricouard’s Crystal Palace
film](https://x.com/Dimillian/status/2131468152685121921). Ricouard credits
GPT-6.3 Astra and Blender. The frames reveal the composition, but leave the
asset sources, modeling process and iteration budget unknown.

![A family entering the Crystal Palace nave](20.webp)

At 20 seconds, the white collar separates the child from the dark floor.
The figures establish a familiar height that carries down the aisle to the
statues. Blur the frame and the bright roof still draws the eye. In Loft’s
[Emerge 01 airborne shot](moai.webp), both the giant and the ridges could
be almost any size. Try placing a wind-bent pine in the foreground and
letting the giant pass behind it.

## Try the three experiments

| Study | What to change | What to check |
| --- | --- | --- |
| [Field camera](../../scenes/palace_camera/) | Barrel diameter and detail | Read screw clearances and concentricity from the compiled drawing rows. |
| [Rhino fitting](../../docs/pipeline/LOFT_TOOLS_GUIDE.md#fit-geometry-to-silhouettes) | Three proportions, then one local pull | Compare training contours and the held-out angle. The included fixture uses a known synthetic target. |
| [Glasshouse](../../scenes/palace_arcade/) | Span, construction detail and sunlight | Test the joint locations and compare four matching shots. |

The [revolved profile](../../stdlib/geometry/revolve.loft) serves both the
camera barrel and the glasshouse columns, fountain and pots. The
[arch construction](../../stdlib/geometry/arch.loft) ties each brace joint
to both ribs. The [sculpt control](../../stdlib/sdf/sculpt_pull.loft) acts
on the query point in rest space. Change the shape through compile-time
overrides so Loft recalculates conservative bounds.

### 1. Build a camera from parts

![Stepped brass lens, mounting plate and wood joints](16.5.webp)

Draw a half-section of the lens barrel and revolve it. Derive the mounting
flange, bolt circle and panel opening from the barrel radius. Change the
diameter by 20% and check that the screws still sit inside the flange and
the opening stays concentric. Compare this with a plain cylinder under the
same light. The prediction is that the rim, dark bore and shoulder highlights
will distinguish the two versions even with scratches and grain disabled.

Start with [swept sections](../../stdlib/geometry/sampled_sweep.loft) and
[analytic solids](../../stdlib/sdf/solid.loft). Use parametric surfaces for
precise profiles, signed distance fields for cuts and blends, and
[instances](../../stdlib/render/tlas_blas.loft) for repeated parts. Extract a
shared library operation once a second object needs it.

### 2. Fit the rhino to references

![Photo, Stormwall v7.3 and clay](rhino.webp)

At [e20c237a](https://github.com/nbardy/loft/commit/e20c237a), the
[body](../../scenes/stormwall_armies_v7/body.loft) exposes fold, nodule and
pleat depth. Many dimensions of the torso and [skull](../../scenes/stormwall_armies_v7/head.loft)
remain numeric literals. A search over the exposed controls has little
leverage over the shoulder slope or the length of the muzzle.

1. Collect consistent views of one animal, match pose and cameras, and
   exclude the saddle and armor. Fit two views and hold back a third.
   The single profile above is insufficient to constrain the far side.
2. Expose anatomical dimensions in small groups. Use the existing
   [render server](../../tools/loft-tools/src/serve.rs) to compare the
   hand-authored baseline with bounded derivative-free parameter search.
   Score bidirectional silhouette distances and landmark error normalized
   by body length. Reject broken contacts and intersections.
3. Compare that fit with a local deformation cage around the remaining
   errors. Preserve conservative bounds for every warp. If a feature is
   missing altogether, have the author propose a structural edit and refit.
4. Compare all three versions in clay under identical cameras and lighting.
   Predict lower contour error on the held-out view with no new contact
   failures. Check several poses and judge the pictures blind. A better
   training silhouette alone earns no promotion.

The [earlier fitting and cage proposals](../../docs/pipeline/IDEAS_AND_RESEARCH.md)
supply the starting point. The search changes the geometry program.
Raymarching is one way to evaluate it. With a reference surface, directly
score sampled points and normals before spending time on full renders.

### 3. Build one glasshouse bay and repeat it

In the [arcade](13.5.webp), capitals meet arches and the brass boss sits
at the crossing of the braces. Make those relationships survive a span
change. Repeat one bay 40 times, stage the [fountain and palms](31.5.webp)
and use artwork for [stained glass medallions](37.5.webp).

Render the four combinations of plain or articulated geometry and flat sky
or raking sun with haze. Lock exposure, framing and material assignments.
Predict that lighting wins at thumbnail size and articulation wins in a
close crop. Move sideways for ten seconds to check shimmer, parallax and
glass reflections. Compare the four clips blind. If the lit, detailed
version still fails, isolate the visible failure before changing transport.

## Where we went backwards

The [meta-engine retrospective](../meta_engine.md) records two traps.
[549c9492](https://github.com/nbardy/loft/commit/549c9492) suppressed material
contrast along with noise. [9ac5a5a9](https://github.com/nbardy/loft/commit/9ac5a5a9)
made artificial fracture patterns easier to see under improved lighting.
Keep the geometry, material and lighting comparisons separate so each
change can be judged on its own.

The reference plates above predate these experiments. The Loft plates are from
the existing Stormwall v7.3 profile comparison and Emerge 01 six-shot sheet.
