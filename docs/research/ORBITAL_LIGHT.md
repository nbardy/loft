# Light transport and low-orbit weather

The [offline player](../../design_docs/screen_studies/orbital.html) has two render paths. Play draws a mesh with precomputed diffuse transfer. Render with Loft evaluates a procedural field, with a separate irradiance volume. Both see the same orbit and wind pattern. The [renderer guide](../ENGINE_SELECTION.md) describes the required inputs.

## Cloud detail at a grazing angle

![Matched views of the planet, rings, atmosphere and stellar background before and after the changes](ORBITAL_SKY.webp)

The two columns compare the previous player at `b73cb46b` and the revised one. Each row samples one camera ray per pixel at 600 × 260. Frames 32, 112, 231 and 327 cover the large storm, the ring crossing, the opening drive and the receding planet. Both columns use the same display curve on linear radiance. The test calls the compiled flight shader's camera and background directly. It leaves the ship, exposure ramp, shock refraction and bloom out of this comparison.

The first pass gave the atmosphere a visible blue cast all the way into the foreground and the storm was still soft. The camera was overestimating the area covered by each ray. In low orbit the distance from the eye to the near cloud deck can be a small fraction of the distance to the planet center.

For a sphere with center one unit away and radius r, let z be the cosine to its center and v the view cosine at the surface. The near range is (1 − r²) / (z + rv). For a pixel cone of width p radians, the transverse width on the unit sphere is w = p × range / r. The major axis grows as w / v. At tangency, the finite chord sets a scale of √(2w). [skyFootprint](../../stdlib/lighting/celestial.wgsl) uses the smaller of those widths. The weather shader then accounts for the longitude chart and the seven repeats of its detail map. Against central differences of the sphere hit at 3,072 interior angles across three radii, the worst relative error in the unclipped major axis was below 1.2 × 10⁻⁸ in double precision. The revised result resolves several fine fronts around the eye in the first row.

[Weather packing](../../scenes/orbital_burn/weather.js) keeps the RGB observation and stores two signed slopes in the fourth byte. At every scale, differentiate the filtered ice and cloud height, wrap longitude and clamp latitude. At lookup, project both components against the local sun tangent before bilinear interpolation. Only the direct term sees this contrast. Using the old diagonal difference as a light direction would brighten the same edge after the light turned. This is a surface relief approximation. It does not model volumetric transport between clouds.

[giantLight](../../scenes/orbital_burn/planet.wgsl) evaluates the same weather, ring eclipse and atmospheric attenuation in the primary and glossy views. Rough surfaces still converge toward a broader environment. For the haze, [shellAirMass and shellLight](../../stdlib/lighting/celestial.wgsl) use the chord through a thin, uniform spherical layer, per-channel extinction and an authored scattering source. The second pass reduced the optical depth to retain copper in the front-facing cloud bands. The lower atmosphere is darker and the limb is narrower than before.

## Work avoided

- A fully covered disk skips the stars, moon, dust and solar glare. This applied to 247,103 of the 624,000 isolated sky samples. On open sky three noise octaves drive both the stellar band and the absorbing lane. The previous two independent volumes used six.
- Each weather level uses four packed words. The old shader fetched two levels for each of three charts. The new one omits zero-weight levels and the inactive chart outside the latitude blend. At the four camera poses the predicted word loads fell from 6,000,984 to 3,966,616 (33.9% fewer). This count models the texture accesses implied by the shader at the measured camera directions. It excludes cache effects, extra arithmetic, branch divergence and the rest of the frame.
- The raw weather input stays 6,291,456 bytes and the eleven-level table stays 11,184,808 bytes. Repack the original RGB whenever changing the fourth-byte convention. Keep the packed weather and the compiled shader from the same build.

## Preview lighting

![Before and after at the same frames in the live mesh preview](ORBITAL_PREVIEW.webp)

The weathered and polished finishes use the original mesh. The first and last rows use the weathered finish. The middle two use chrome. In the second row, look at the reflected horizon on the pod and the separation between the collar ribs. The last row checks that the entire ship can shrink after a close shot without leaving the previous silhouette behind.

The [mesh bake](../../scenes/orbital_burn/transfer.cjs) sends each of the 16 solar probes only to the side of an opaque plate facing that direction. Two probes per sun position now cover eight positions. The same 32 hemispherical directions identify how much of the planet is visible, with a separate normalization per face. Two diffuse transfers carry reflected color into cavities. The [preview](../../scenes/orbital_burn/hull.js) decodes irradiance before interpolating the open and closed poses. A pair of sample rows needs a resolve and depth reset only over its covered horizontal span. The 1,252,960-byte transfer and four coverage samples per pixel are unchanged.

Projecting all vertices into a 1200 × 520 frame gives a conservative bound on the area visited by the new inner resolve loop. The bounds include one pixel of padding on every side. The previous loop covered 624,000 pixels per frame. The output bitmap still receives a whole-frame clear.

| Frame | Projected rectangle | Maximum fraction visited by the resolve loop |
| --- | ---: | ---: |
| 32 | 705 × 301 | 34.1% |
| 112 | 854 × 324 | 44.4% |
| 231 | 656 × 493 | 51.9% |
| 327 | 166 × 121 | 3.3% |

## Secondary rays at fixed sample count

![The longer trace, previous and revised film, previous and revised lookdev above lighting query counts](FIELD_LIGHT.webp)

A rejected experiment tried to lengthen individual steps using overlapping distance estimates. That shifted reflected hit locations. It reduced query counts but increased the lighting error. The accepted version keeps the sample positions and stops at the point beyond which the cone cannot overlap the scene.

[Field transport](../../stdlib/render/field_transport.wgsl) solves |p + td|² = (R + st)² for the far intersection. R includes the hit tolerance and s is the shadow cone spread, zero for a reflection. Use an origin-centered bound enclosing all blockers, including moving parts. In the still camera this is the fourth component of the aim function. Its XYZ components move the camera target. For custom callers, zero disables the sphere cut. Film can spend extra steps on a difficult path while clear rays exit earlier.

The [moving light fixture](../../tools/loft-verify/film-study.wgsl) compares two spheres and a thin, finite emitter at 160 × 80. All five variants receive the same eight shutter samples, the same geometry and the same moving key. The counter excludes primary rays. The reference extends the original march by 160 steps.

| Lighting path | Field queries | Linear RGB RMS error |
| --- | ---: | ---: |
| Long reference | 1,211,860 | 0 |
| Previous budget | 1,184,622 | 0.00006172 |
| Bounded film | 981,959 | 0.00000000351 |
| Previous lookdev | 1,180,471 | 0.00009559 |
| Bounded lookdev | 961,684 | 0.00009559 |

For this bounded scene the film path uses 17.1% fewer lighting queries and lookdev uses 18.5% fewer. The lookdev error and summed energy stayed the same. Eight samples are forced here to isolate lighting cost. The player normally caps lookdev at four. The small error is agreement with the same integrator on a longer walk. The [adaptive coverage study](ADAPTIVE_FIELD_FILM.md) uses an infinite wire and separately tests the decision to stop camera sampling.

## Reproduce

With Chrome, Playwright and the lab CLI available, run these commands from the root.

```sh
mkdir -p out/orbital-light
git show b73cb46b:design_docs/screen_studies/orbital.html > out/orbital-light/before.html
agent-build --light --cpu-cores 2 node scenes/orbital_burn/build.cjs
agent-build --light --cpu-cores 2 node tools/loft-verify/orbital-light.cjs out/orbital-light/before.html out/orbital_burn/index.html
agent-build --light --cpu-cores 2 node tools/loft-verify/film-study.cjs --light
```

The tests use Chrome's SwiftShader CPU adapter. They check linear pixels before WebP encoding and exact preview repeatability after seeking. They do not establish hardware frame time or full procedural ship quality. Use the [flight study](../../scenes/orbital_burn/README.md#compare-the-same-shot) on a hardware adapter to evaluate the full frame and motion.
