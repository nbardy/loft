# Gas giant weather bake

[weather.c](weather.c) evaluates the belts and turbulent cloud deck once. The result is a material in planet coordinates. The camera, key, silhouette, atmosphere and shadows can change independently.

From the repository root on macOS or Linux, use a C11 compiler and the system math library.

```sh
mkdir -p out/orbital_burn/weather
cc -std=c11 -O2 -ffp-contract=off scenes/orbital_burn/weather.c -lm -o out/orbital_burn/weather/bake
out/orbital_burn/weather/bake > out/orbital_burn/weather/weather.rgb
```

The output has 2,048 × 1,024 texels and exactly 6,291,456 bytes. Read three consecutive unsigned bytes per texel in scanline order, divide by 255 and keep the three values linear. There is no header or row padding.

| Channel | Meaning | Mean in the reviewed bake |
| --- | --- | ---: |
| Red | Belt brightness including broad eddies and fine jet streaks | 0.532 |
| Green | High ice, storm walls and broken filaments for pale highlights or local relief | 0.152 |
| Blue | Blend weight toward cooler mineral hues, from copper to slate | 0.325 |

Sample around the longitude with wrap, and down the colatitude with clamp. The north pole is at v = 0. Texel centers are at (i + 0.5, j + 0.5) divided by the dimensions. The big copper oval sits near (0.515, 0.595) and the paler storm near (0.602, 0.438). For a close detail, point the camera at the dark, narrow shear front between those two systems.

## What the study changed

The predicted visual failure was a polished wood pattern if every band got the same distortion. A broad copper eye should stay legible on a 600-pixel disk while fine cloud edges break up at native resolution.

1. The first pass pushed latitudinal stripes through sixteen elliptical swirls and a curl field. The big oval read clearly on a sphere. On a close crop its wall was too smooth.
2. A second pass added two scales of small vortices. Their circular outlines repeated visibly across the planet.
3. Moving the small rotations into the middle of the seven backward trajectory steps let the shear stretch and break them. Extra ice forms along selected jet streaks. This kept the big eye while turning the surrounding curls into irregular filaments. Use this bake for a fixed weather system that turns with the planet. It does not evolve over the course of a shot.

In the final raw material, adjacent columns differed on average by 4.18 byte values inside the image and by 3.72 across the wrap. Both outer latitude rows were constant across all longitudes. Two consecutive runs were byte-identical with Apple Clang on the test Mac. Other math libraries can round transcendental functions differently.

## Film color

The [mesh preview](horizon.js) uses the same weather data for a blue atmosphere and pale sunlit ice. Cloud relief shades the warm tops and leaves gaps over a dark blue deck. The field renderer retains its own palette. The [tracking study](lighting.md) integrates the rotating planet over the exposure while holding focus on the ship.

## Lighting the packed map

Run [packWeather](weather.js) on the raw RGB. The packed table has eleven levels. The low and high nibbles of alpha are the east and south components of the negative height gradient respectively, with 8 representing zero. Project them onto the local sun before filtering. The camera and glossy rays use the same light and different pixel footprints. Earlier players stored one diagonal difference in alpha, so regenerate weather.bin together with the shader plan. See the [matched orbital views](../../docs/research/ORBITAL_LIGHT.md).
