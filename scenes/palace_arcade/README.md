# The iris court

A 180 m winter garden photographed looking down the nave. The eye tracks from
−2.6 to +2.6 m at 0.52 m/s, 1.56 m above the floor. The first pot occludes the
next palm. Watch the parallax of those leaves against the wall roundels, the
small gold buttons against the sky, and the grazing reflections along the roof.

![Same view under flat and raking light with both levels of construction](comparison.webp)

Rows compare simple and braced arches. Columns compare diffuse sky with
raking sunlight and haze. At this scale the shaft of light across the floor
and the receding ribs give the strongest depth cues. Look overhead for the
smaller difference made by the braces and brass joints. The repeated palms
and flat color on the planters still read as stylized.

## Construction

The angular station in [arch.loft](../../stdlib/geometry/arch.loft) drives
both the roof skin and the tubular ribs. Each of 40 units owns its leading
cross frame, 4.5 m of glazing and the longitudinal bars up to the next frame.
The inner rail springs at 4.8 m. Its foot and the outer rail's foot are 690 mm
apart across an 860 mm wide capital. The swept column shifts outwards by
360 mm as it flares. Both rails fall inside the abacus at every allowed span.

Changing `span` moves the posts, bearings, glazing and plant pots together.
The outer radius is always the inner radius plus 690 mm. A brace crossing is
not halfway along either rod. For inner endpoints A and B and outer scale k,
solving A + u(kB − A) = B + u(kA − B) gives u = 1/(1+k). Each bay has eight
of these panels. All 320 bosses use that construction.

The model is generated at vertex fetch for the shadow map and the view.
The same budget of 49,154 quads covers both variants. Disabled parts collapse
to degenerate triangles. The turned fountain uses a 24-segment section and 16
parabolic jets. The eight-petal iris is original vector artwork evaluated on
the glazing. Pane reflections approximate the opposite ribs with a periodic
environment. Glass does not refract or trace the rest of the scene. Haze is
exponential distance attenuation beyond a clear 10 m foreground. The projected shadow map concentrates on
the foreground and fades out down the aisle.

## Paired captures

Plates require cwebp. Clips require ffmpeg with the libsvtav1 encoder.
Run from the checkout root. Set `LOFT` to override the binary, and `OUT` for
a fresh output directory. The span check measures the construction analytically
at −20%, nominal and +20%. It does not read back the rendered mesh.

```sh
uv run --script scenes/palace_arcade/check_span.py
target/lab/loft check scenes/palace_arcade/main.loft
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --max-wait 3 scenes/palace_arcade/capture.sh plates
tools/gpu_lock.sh scenes/palace_arcade/capture.sh clips
```

The first filename digit switches from simple posts and one arch to turned
capitals, a second rib, braces and bosses. The second switches from diffuse
sky to low sun and haze. Existing surfaces keep the same materials, lens and
exposure. Plates are 1440 × 810 at 3 s. Clips cover frames 0 through 239 at
24 fps, 768 × 432. A four-sample linear resolve precedes the AgX curve.

Predict a larger lighting difference at quarter size and a larger geometry
difference on a near truss crop. For blind review, shuffle the files under
opaque names before opening, keep the mapping separate, then rank depth
readability and joint clarity separately. Score shimmer on the glazing bars
during playback before revealing the key.
