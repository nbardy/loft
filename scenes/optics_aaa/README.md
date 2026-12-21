# Light in glass

Open `~/git/loft/out/optics_library_aaa/index.html` directly. All 24 WebP
images are embedded. Drag the divider or use **A**, **C**, **F** and **L** for
AAA, compare, Fast and loupe. The diagnostics isolate paths or change an
optical property. They share the camera but can overlap after film.

## Use the chart

The [Loft schedule](../../stdlib/render/caustic_splat.loft) allocates and clears
one 4 MiB receiver once. A scene supplies its launch distribution and geometric
intersections so it can share them with the eye renderer. See the
[prism](prism/main.loft), [ball](ball/main.loft) and [steel](bench/main.loft).
For an existing wavefront queue, use [the queue fixture](../../tools/loft-verify/optics/caustic_queue.loft).

1. Call `caustic_chart(CausticBins)` and dispatch an on-load source kernel.
   Use up to 32,768 groups of 64. The low eight bits of the launch number
   index uniform 380–780 nm strata. Stratify the aperture independently.
2. Use `interface_ray` with unit travel direction, unit normal facing the
   ray origin and incident and transmitted indices. Its fourth component
   is the transmitted importance factor, including the Fresnel probability.
   A negative value means continue along the returned TIR direction with
   unit interface weight. Apply Beer attenuation once per interior segment.
3. At the first diffuse receiver after transmission, call `deposit` using
   normalized coordinates. Keep the packet weight between zero and one,
   including the relative source spectrum. Factor out peak source power.
   Misses still count toward the launch denominator. The chart stores signed
   Rec.709 values and an independent scalar flux channel for neutral packets.
   Queue input uses scalar packets and the same deposit function.
4. Read `CausticBins as CausticRead`. Multiply `irradiance(uv, power, area,
   launches)` by the receiver BRDF. Area is the full rectangle, in squared
   scene units. Power sets the scale of the launch integral before the
   relative spectrum. The projected density already includes foreshortening.
   Keep this transmitted source out of the eye emitter estimator. Ordinary
   studio light, reflection and secondary diffuse transport remain separate.
   The eye can move freely. Reload when the light, glass or receiver moves.

## Photograph A

The 40 mm triangle has an inward entrance normal 60° below horizontal and
an exit normal along +X. The slit centre strikes at (0, 210) mm. For each
index n, the interior ray travels downward at b = 60° − asin(sin(60°)/n).
It reaches the vertical face at y = 210 − 10√3 tan b. The expected detector
position is 10√3 + y cot(asin(n sin b)). The detector covers [40,120) mm by
[−10,10) mm, giving pitches of 0.15625 and 0.0390625 mm. The camera integrates
signed spectral weights for the prism and uses RGB directly for the primary
opaque surfaces. The chart is already integrated over wavelength. This is
an approximation for a second dispersive interaction with the reflected map.

The eye integrator splits Fresnel paths. Its matched air endpoints cancel
the radiance index factors. It follows up to 12 events, samples a soft key
and diffuse continuations, and explicitly samples the receiver for the post.
The controlled studio uses a flag, empirical fill and a bound on bright
indirect returns. Fast uses two RGB triplets over glass, four opaque samples,
a hard key shadow and a hemisphere estimate. The beam has zero divergence.
The slit glint represents scatter at the polished entrance.

The [ball](ball/README.md), [bench](bench/README.md) and
[Serenity](serenity/README.md) notes document their own approximations.
The bridge keeps the v4 primary draw and traces the posed set for the glass
and column. Its scratch graph reuses the legacy include mechanism. No locked
file is modified.

## Reproduce from the workspace root

Use the supplied prebuilt CLI and the primary checkout's archived v4 tables
and optics evidence. The bench and Serenity drivers acquire their own slots.
All profiles use shared hardware. The reported p95 values exclude the load
bake and 30 warm-up frames. The bridge requires external tables unsupported
by the profile command.

```sh
export LOFT="$HOME/git/loft/target/lab/loft"
proof=tools/loft-verify/optics
gate="$HOME/.local/bin/agent-build"
"$gate" --gpu-burst --max-minutes 5 "Spectrometer" uv run --with pillow python "$proof/prism_aaa.py" measure fast aaa caustic reflection transmission indirect fixed
"$gate" --gpu-burst --max-minutes 5 "Ball lens" uv run --with pillow python "$proof/ball_aaa.py"
uv run python "$proof/bench_aaa.py" fast aaa caustic
node scenes/optics_aaa/serenity/tube.cjs fast aaa reflection transmission
node scenes/optics_aaa/serenity/bridge.cjs fast aaa reflection transmission
uv run python "$proof/profile_aaa.py"

"$gate" --gpu-burst node scenes/optics_library/bridge.cjs
"$gate" --gpu-burst --max-minutes 5 "Legacy controls" env SIZE=1600x900 SPP=192 uv run python "$proof/render.py" prism_lens glass_pane_raster metal_edges serenity_optics_study
"$gate" --gpu-burst uv run python "$proof/render.py" light_wrap_oracle smoke furnace
"$gate" --gpu-burst "$LOFT" render "$proof/caustic_queue.loft" --size 8x8 --out out/optics_aaa/queue.png
uv run --with pillow python -c 'from PIL import Image; assert Image.open("out/optics_aaa/queue.png").convert("RGB").getextrema()==((255,255),)*3'
"$LOFT" wgsl-check --forbid-holes stdlib/render/caustic_splat.wgsl scenes/optics_aaa "$proof/caustic_queue.wgsl"
uv run tools/wgsl_lint.py --forbid-holes stdlib/render/caustic_splat.* scenes/optics_aaa "$proof"/caustic_queue.*
uv run --with pillow --with playwright python "$proof/publish_aaa.py"
```
