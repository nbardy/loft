# A freighter in two eras

**[Watch and inspect Serenity in Loft](serenity-loft.html)** · [Build the flight](../../scenes/orbital_burn/README.md#run-the-fitted-loft-scene) · [Earlier WebGL player](serenity-ultra.html) · [Original swarm lab](serenity-ultra.html#swarm) · [Original Orbital Burn](orbital.html)

Open the downloaded file in Chrome with WebGPU. Choose **Watch film**, pause over the planet and press **Inspect frame in 3D**. Orbit and pan through the same geometry used for the 48 fps flight. **Cinema** traces reflections, diffuse bounce and thin glass on the indexed hull. **Live** uses a faster lighting approximation for moving shots. Both share the finish, firefly simulation and flight path. [How the two Loft schedules fit together](../../scenes/orbital_burn/fitted-lighting.md).

[Browse 72 full-resolution Cinema stills](serenity-closeups/index.html) or [compare 13 views at the same time and angle](serenity-closeups/index.html#compare-Neck). In the comparison menu, [Surface detail](serenity-closeups/index.html#surface-Seam) lines up normals and roughness. [Indirect light](serenity-closeups/index.html#light-Neck) isolates what the secondary rays contribute. The gallery works offline with its WebPs and needs no GPU renderer.

Open the [4K neck print](serenity-closeups/index.html#Neck) and press **Z** to see individual pixels. Drag to follow the hinges and light strip. [Follow the bank](serenity-closeups/index.html#Flight) to the [pressed hatches](serenity-closeups/index.html#Cover), [locking hardware](serenity-closeups/index.html#Keeper) and [rivet heads](serenity-closeups/index.html#Seam). Switch from [Neck](serenity-closeups/index.html#Neck) to [Rake](serenity-closeups/index.html#Rake) to move only the sun. Try the [live camera](serenity-loft.html?view=Neck) with **Full lighting** and **Direct only** at a fixed sample count.

[![The neck in close-up and in the film, with the previous release, direct light, and the full path trace](cinema/serenity-cinema-neck.webp)](serenity-closeups/index.html#compare-Neck)

The [previous airframe study](cinema/serenity-loft-airframe.webp) and [volume lighting study](cinema/serenity-loft-transport.webp) document the Live renderer before the Cinema integration. The retro and modern studies below use separate models.

[Open the local gallery](index.html) · [Render graph](cinema.json) · [Retro build](retro.md) · [Modern build](modern.md) · [Portrait](portrait.md) · [Reference log](REFERENCES.md)

![Retro Serenity, above the cloud deck](cinema/retro.webp)

![Modern Serenity beside a ringed planet](cinema/modern.webp)

These are three procedural still studies. The ship studies use the same coordinate system, dimensions, camera conventions and renderer. They have separate geometry. Look at the clearance under the neck, the spacing of the pods and the shape of each engine from the back. The ships should be recognizable with every surface replaced by clay.

## Run it

From the repository root, with the [lab builds and cwebp](../../docs/STUDIES.md) available, run the following.

```sh
tools/gpu_lock.sh target/lab/loft-tools run design_docs/screen_studies/cinema.json
```

Look in `out/cinema/release/` for the WebPs and `report.json`. The graph renders three hero stills, three matched comparisons, alternative angles, clay, reflections and lighting channels. The archived [retro](cinema/retro-key.webp) and [modern](cinema/modern-key.webp) lighting brackets, visibility experiment and first study images are separate. The gallery opens directly from disk. It includes two full-size ship renders and smaller proofs for alternate angles, the portrait and diagnostic channels. The two ship comparisons use the revised hero cameras, the portrait uses the fourth color proof, and the clay studies show earlier designs. The graph requests matched cameras and a new full-size portrait through the film pass. Click a still for full resolution. Use the arrow keys on a divider for small movements.

For a first experiment, render a single low-cost view with the CLI.

```sh
tools/gpu_lock.sh target/lab/loft render scenes/serenity_modern/main.loft \
  --live channel=1 --live yaw=1.5708 --live elevation=0 --live height=3.18 \
  --size 640x384 --out out/profile.webp
```

The three entry points are [serenity](../../scenes/serenity/main.loft), [serenity_modern](../../scenes/serenity_modern/main.loft) and [uruk_hai](../../scenes/uruk_hai/main.loft). Change `neck_rise`, `pod_offset` or `hull_width` on either ship. On the scout, try `brow_lift`, `nose_push` and `jaw_width`. Hold the key and camera fixed. Inspect a profile and reverse view before promoting an improvement in one shot.

## Why the first pass stalled

| Failure | Decisive study | What changed |
| --- | --- | --- |
| The old bridge read as a solid wedge with a white highlight. | Raise the camera, render the cheek in clay, then rotate the key. | The cheek is solid and the windshield sits inside a frame. The retro cabin uses three depths. The modern visor has a different rake and refracted interior planes. |
| Both ships risked reading as the same toy with a new paint job. | Put the profiles and sterns side by side without color. | Retro carries a docked shuttle, a squat working hull and an open cage. Modern has a scooped prow, open spars, deeper turbines and a tapering thermal core. |
| Dark stripes on an otherwise smooth panel survived changes to paint. | Check the key and rim independently. Disable reflections at fixed exposure. | An acceleration bound can determine how far to step through empty space. It must never count as a surface that casts a shadow. |
| The environment looked pasted behind a studio render. | Move the camera while keeping planet and sun directions fixed. Check the underside and reflective canopy. | A world file connects the visible sky, hemispherical fill, reflection colors and local return light. The retro sun drives both the key and the path of ocean glint. |
| A lip or eyelid could move away from its surface treatment. | Change brow height and inspect a second view at the same scale. | Shape and finish now share the eye socket and bite landmarks. The ships share section functions between geometry and markings within each scene. |
| The original display transform altered roughness and shadow plates. | Compare a constant material under different exposures and scatter settings. | Channels 2 through 7 bypass the display curve, vignette, exposure and bloom contribution. The final image still goes through the sRGB attachment. |

## Reuse the renderer

Start by copying one of the scene folders. Use relative file names in the schedule. The world is an ordinary shader include and can describe a clearing, a studio or an orbit.

```loft
use stdlib::render::field_study::{field_cinema}
use stdlib::render::bloom_kawase::{film_present}

fn lens() -> v4 { [exposure,roll,transport,sun_elevation] }
fn diagnostic() -> bool { channel >= 2.0 }
schedule Main {
  field_cinema(eye_rig, center, light_rig, form_controls, "form.wgsl", "finish.wgsl", lens, "orbit.wgsl")
  film_present(0.14, diagnostic)
}
```

The [shared pass](../../stdlib/render/field_study.loft) accepts the same six inputs as the original `field_study`, then a lens and a world. Existing studio scenes can keep `field_study` and `bloom_kawase`.

| Input | Meaning |
| --- | --- |
| `eye_rig()` | Yaw, elevation, vertical span at the aim point and camera distance. Angles are radians. +Y is up and +Z is forward. |
| `center()` | Three aim coordinates followed by the radius of a tracing sphere centered at the model origin. Leave room for every allowed shape change. |
| `light_rig()` | Channel, key azimuth, primary samples per pixel from 1 to 4, and a surface detail control. |
| `form_controls()` | Three subject parameters available in both form and finish through `sculpt()`. |
| `form.wgsl` | `field(p)` returns distance and region. For cinema, reserve zero for empty bounds. Give each physical part a nonzero region. Keep the bounds valid at every control setting. |
| `finish.wgsl` | `pigment(p,n,v,id,fp)` returns a `Coat` with linear color, unit shaded normal, roughness, metallic fraction and emission. Use the projected pixel width `fp` to fade fine relief. |
| `lens()` | Exposure in stops, roll in radians, reflection strength from 0 to 1 and key elevation in radians. |
| World file | `ground(rd,uv)` gives visible radiance. `fieldLight(n,r,rough)` sets the key color and angular spread, rim direction and color, diffuse environment and specular environment. `localRadiance(p,v,c,id,l,vis,ao)` adds a scene-specific contribution to the beauty pass. |

The [cinema lighting](../../stdlib/render/field_transport.wgsl) traces one reflected hit on glossy surfaces. A secondary hit samples its own material, orientation, environment and direct shadow. Its footprint grows with distance and roughness. Misses use the environment, and rough surfaces transition to the environment alone. Set `transport=0` for a controlled comparison. The [film display](../../stdlib/render/bloom_kawase.loft) reuses the existing downsample and upsample chain and [AgX transform](../../stdlib/post/display.loft). Raw views bypass their effect during presentation. The intermediate passes still execute.

![Material and light breakdown](cinema/channels.webp)

Read left to right across the first row, then the second.

| Channel | View | What it isolates |
| --- | --- | --- |
| 1 | Clay | Form, gaps and lighting, without the authored surface |
| 2 | Base color | Paint position and wear |
| 3 | Shaded normal | Bumps, creases and continuity |
| 4 | Roughness | Whether highlights have a material cause |
| 5 | Key visibility | Soft shadow along the sun direction |
| 6 | Reflected hit | Weighted incoming radiance of the secondary hit before the first surface's Fresnel term |
| 7 | Rim visibility | Shadow toward the kicker, black where the shaded normal faces away |
| 0 | Beauty | Combined lighting and display |

For numerical inspection use linear `ColorHdr`. The display image clips high values and WebP encoding is lossy. The original studio path supports channels 0 through 4 and has its original display behavior.

## Tests that separated the causes

- **Single-variable shadow test.** In one lit rectangle of 4,880 pixels the [early retro deck](retro.md#isolating-the-shadow-error) had 2,128 darkened pixels below a fixed display threshold. The same crop had zero after assigning empty bounds to the step-only region. On the other ship a separate [CPU probe](modern.md#checking-the-banding-diagnosis) found 316 abrupt changes of rim visibility on the revised neck. Ignoring the bounds as blockers removed all 316.
- **Raw channel invariance.** On a 319 × 179 image of the modern ship I set the roughness channel, changed scatter from zero to one, changed exposure from −3 to +3 stops, switched reflections on and moved the key. The two lossless PNGs were byte-identical. The odd image size also exercises the half-size bloom targets.
- **Studio compatibility.** I rendered the archived portrait at 272 × 316 and the archived ship at 404 × 232 through the original studio schedule before and after extracting the shared code. Both pairs of WebPs were byte-identical. These spot checks on an Apple M4 used shared GPU time. No timing comparison was made.

## Why a better model and a better engine both matter

The biggest silhouette gains came from moving actual surfaces. The mouth, turbine lips and tail slots need geometry to hold up in reverse. The most useful rendering changes crossed subjects. A glossy canopy and cornea both need coherent incident light. A cheek and a metal panel both reveal bad occlusion. Giving each light its own view made a common rendering error diagnosable.

Keep the section equations, stencil, tooth shapes, cabin layout and weather in the scenes. Keep the tracer, camera, ray footprint, shadow semantics, display bypass and [spherical sky functions](../../stdlib/lighting/celestial.wgsl) in the library. A shared glass or hair system still needs evidence from different curvatures, interiors and fiber scales. The current single `Coat` loses the independent response of a wet layer over a rough base.

## Where this still falls short

- **Images.** The interiors are projected layers. The drive has an emissive core and a local approximation to warm return. The planet uses an analytic atmosphere and procedural weather. On the scout, the groom combines solid locks and selected strands. Skin has a warm wrap term. Inspect a face crop beside the [portrait notes](portrait.md) before judging how closely it approaches a photographed actor.
- **Transport.** One secondary hit, a finite shadow budget, five ambient occlusion probes and a filtered sky approximate indirect lighting. Thin and warped fields can miss features. There is no claim of conservative distance bounds or converged global illumination.
- **Cost.** A glossy sample can take up to 242 primary field evaluations, four for the normal, five for ambient occlusion, 56 for key visibility, 24 for the rim, 52 for the reflection, four for its normal and 14 for its shadow. That sums to 401, or 1,604 for four samples. This is a bound on field calls in the pass, excluding material and world evaluation. Most rays exit early.
- **Games.** Use the still as a target. Bake the hard hull to a mesh and retain small relief in material maps. Compare that result at the same camera. For motion, supply depth, normals, material and previous-frame positions to the temporal pipeline. Test fine railings, markings, the hair edge and disocclusions. Measure frame times separately on an uncontended device. These stills establish neither stability in motion nor a frame-rate budget.
