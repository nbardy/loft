# Photograph B · inversion

Run the full study from the repository root. The script generates the matched
Loft schedules under `out/ball_aaa`, checks the white pencil, and publishes
the two exposures and four diagnostics as WebP q95. Use `--preview fast aaa`
after the script path for smaller, unpublished trials.

```sh
~/.local/bin/agent-build --gpu-share uv run --with pillow tools/loft-verify/optics/ball_aaa.py
```

The camera is at (0, 109, 557) mm. A shifted 117 mm high image plane passes
through the centre of the 80 mm ball, 40 mm above the origin. The burner at
(−84, 0, −240) mm puts the upright fork to the left of the ball. Follow the
burner lip to find the inverted fork on the right inside the image. A second,
much thinner orange line follows the outside of the left rim.

For the N-BK7 d line, f = nR / [2(n − 1)] = 58.70 mm. A beam passing through
the centre and crossing the table 42.96 mm from contact therefore focuses
on the table to first order. The test uses a 1 mm diameter white beam and
reads back the complete 512² scalar flux plane as binary pixels. At the
48 mm photographic aperture, spherical aberration makes an asymmetric pool
around the focus. The key contributes only through that chart.

Both modes march the same frozen 3D gas on direct and specular paths.
The gas uses Wien emission with soot extinction. Three luminous points
approximate its direct spill, with visibility from the ball. The AAA camera
splits specular paths and samples diffuse returns through the ball's solid
angle. The diagnostic views overlap. Reflection shows front reflections,
transmission includes internal ghosts, caustic isolates the first diffuse
receiver, and indirect shows diffuse continuation at higher gain. Fast uses
two rotated subpixel samples, RGB wavelengths, one internal ghost and an
approximate hemisphere return. The 256-band chart is baked on load for both.
