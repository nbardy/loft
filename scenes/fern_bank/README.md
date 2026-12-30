# Fern Bank

A procedural limestone gorge, close studies and an immersed camera. The [rendering notes](../../docs/ravine/loft-fern-bank.md) explain how the rock, plants, daylight and water fit together. The [verification notes](verify/README.md) describe the numerical limits. No downloaded assets are needed to render the scene.

## Around the bend

![Afternoon light behind the crossing](../../docs/ravine/figures/fern-bend.webp)

Run this from the repository root. The original shot remains the default. This view holds the camera above the pool with an exposed bank on the right and a narrower approach to the source.

```sh
mkdir -p out/fern-bank
tools/gpu_lock.sh target/lab/loft render scenes/fern_bank/main.loft \
  --size 2304x1296 --repeat open_sample..remember=33 --live pixel_width=0.174078 \
  --live meander=1 --live cascade=.91 --live skylight=1 --live patina=.94 \
  --live silt=1.89 --live season_s=2.34 --live aperture_mm=3 --live sun_power=1.5 \
  --live air=1.24 --live width=12.210921 --live yaw=3.195578 --live pitch=.425848 \
  --live focal_mm=23.8 --live aim_x=.73 --live aim_y=1.37 --live aim_z=-4.23 \
  --live sun_yaw=-108 --live sun_pitch=61 --live seed=12 \
  --out out/fern-bank/bend.webp
```

For a 960 × 540 comparison use 9 samples and `pixel_width=0.333333`. To see another distribution of trees and light, change seed to 73, sun yaw to −104, pitch of the sun to 62, season time to 1.32, cascade to .84 and air to 1.53.

* `meander` reshapes the sand and fractured ledges, opens the glade behind the arch and moves the plants that root in those surfaces. Use 0 or 1 for the two layouts. A change invalidates geometry and shadow caches. The tilted shelves and chipped sill are also in the reflected and shadow views.
* `cascade` adds a second strand, drifting foam, droplets, impact spray and mist. For launch speed v and drop y, age is 2y/(v + √(v² + 2gy)). Evaluating each parcel at shutter time minus age gives the lower sheet its own stretching pattern.
* `skylight` moves the canopy opening and its lighting target together. The light on the river, airborne mist and wet rocks depends on the openings in the actual scene.
* `patina` varies exposed stone, moss, wet specular response and leaf age. Above 0.5 the trunks switch to [procedural fibrous bark](../bark_lens/README.md). To compare the two bark shaders in isolation use the dedicated study there.

On a Vast RTX 4080 Super with Vulkan, both 960 × 540 nine-sample images reproduced the same PNG hash across two runs each. With all four controls zero, 7 of 518,400 default pixels differed from the initial frame by a single 8-bit level. These checks establish repeatability on that device. They do not establish a speedup or cross-device equality.

Three independent model reviewers preferred the Ravine reference to the pre-polish view at 960 × 540. Two preferred that Loft view to the earlier Fern Bank. A last reviewer ranked the reference, the smaller broken palm crowns, the earlier large crowns, then the original view. Rock faces and moss still need more irregular transitions. Keep the earlier view available as a control.

## First picture

From the Loft root with the lab binaries already built, use the following commands on the shared Mac. Elsewhere use the same Loft commands with the local binary paths and the appropriate device reservation.

```sh
mkdir -p out/fern-bank
scene=scenes/fern_bank/main.loft
tools/gpu_lock.sh --gpu-burst --gpu-util 45 --cpu-cores 1 \
  target/lab/loft render "$scene" --size 1280x720 \
  --repeat open_sample..remember=9 --live pixel_width=0.333333 \
  --out out/fern-bank/approach.webp
```

The default input opens the wide set. For a quick single ray omit both `--repeat` and `--live pixel_width=…`. For the large still use `--size 2304x1296 --repeat open_sample..remember=33 --live pixel_width=0.174078 --live aperture_mm=3.34`. Each eye sample has its own offset, lens position and spray time. The centre sample is instantaneous. Each additional group spans symmetric times within a 10 ms shutter for the falling water, its reflection, spray and foam. The rest of the scene stays at the central instant. Use `1 + 4k` samples to complete the quarter turns. The `pixel_width` parameter sets the primary material and wave footprint in output pixels. The curtain uses at least 0.605 of a pixel to keep the smallest beads soft. Start with `1/√N` for N rays. Reducing it on a single ray will alias fine structure.

The horizontal sensor is 36 mm wide. The focus plane passes through `aim_x,y,z` in metres. Camera distance in metres is `width × focal_mm / 36`. The eye is the aim plus this distance times `(sin yaw cos pitch, sin pitch, cos yaw cos pitch)`. All angle inputs are in degrees. `aperture_mm` is a diameter. Positive pitch puts the eye above the aim. Change `season_s` to move the wind, shoals, water and spray. The same time and seed reproduce a pose.

### Other views

Use one `--live name=value` per input. These settings are overrides of the default wide view. Set `subject` from the first column. The film script contains [five complete moving examples](render_motion.py).

| Subject | Aim (x, y, z) m | Width m | Yaw, pitch | Focal mm | Additional inputs |
|---|---|---:|---|---:|---|
| 5 · Waterline | .22929, 3.08579, −4.69634 | 10.6 | 3.12, −33.08 | 18 | `aperture_mm=1` |
| 5 · Sky through water | .0299, 2.02446, −2.17105 | 5.382 | 5.4, −47.5 | 20 | `sun_yaw=-93 sun_pitch=75 sky=1.382` |
| 5 · Shoal | .40318, −.42127, −1.16594 | 1.44 | −103.2, −6.6 | 28 | `sun_yaw=19 sun_pitch=47.162 sky=1.382` |
| 5 · Orchid | .21232, .778, 1.7978 | .354 | 9, 31 | 78 | `sun_yaw=-49 sun_pitch=69.3 aperture_mm=11.346` |
| 0 · Small creek | .08, .53, .02 | 2.67 | 20, 12 | 47 | `sun_yaw=-68 sun_pitch=41 sky=1 air=1 openings=1` |
| 1 · Isolated block | 0, .32, 0 | 2.69 | 24, 16 | 47 | `growth=0 channel=2 form=2` |
| 2 · Fern | 0, .32, 0 | 1.7 | 24, 16 | 47 | `sun_yaw=-68 sun_pitch=41` |
| 3 · One frond | .335, .276, .227 | .965 | −30, 65 | 47 | `sun_yaw=-67 sun_pitch=21` |
| 4 · Mineral section | 0, 0, 0 | .096 | 0, 0 | 47 | `growth=0 finish=1 fill=0` |

[The rendered study](../../out/studies/fern-bank-20261229/index.html) includes a point inspector for the approach and [the exact still inputs](../../out/studies/fern-bank-20261229/shots.json). These local outputs are optional.

The same camera can move above and below the pool. The secondary projections switch at the mean water plane. Avoid parking the pupil exactly on it. Setting `surface_waves=0` isolates flat water. `shoal=0` removes the fish and `silt=0` removes suspended particles. `stop` offsets exposure in stops. `directionality=0` removes directional variation in the broad probe reconstruction. It leaves direct sunlight and local opening lights in place. For an isolated probe test set `openings=0` as well.

### Inspect a frame

The complete channel list is next to [the live inputs](main.loft). Inspect masks and IDs with a single ray and output a PNG.

| `channel` | What to look for |
|---|---|
| 0, 1, 2 | Beauty, opaque silhouette, neutral clay |
| 3, 4, 5 | Body pigment, perturbed normal, roughness |
| 6, 7, 8 | Direct, indirect, linear output without the display curve |
| 9, 10, 11 | Material class, film / growth or veins / cavity loss, geometric normal |
| 12, 13 | Clear solar visibility, finite surface shading |
| 14 | Water path divided by 2.5 m, Fresnel weight, visibility |
| 15 | Contribution of the six local light projections |
| 16 | Surface identity in red, range in metres given by `(256 G + B)/2048` on the exact PNG bytes |
| 17 | Above water, initial mirror miss / final sky weight / queried. Below, radial residual / missing geometry / queried |
| 18 | Sunlight filtered through one earlier leaf |
| 19, 20 | Submerged total reflection / Fresnel / interface and transmitted sky / radial error / queried |
| 21 | Refracted sun entry / last span visibility / relative gain divided by four |

Lighting views isolate the solid surfaces. Adding their display values does not reconstruct the developed image. Water, mist and the nonlinear display curve come later.

## Film and sound

The film runs at 24 fps for 432 frames. The first frame of each shot is 0, 108, 180, 276 or 348. End indices are exclusive. Each frame has a PNG for lossless review and a JSON record of its exact inputs. [The script](render_motion.py) starts one loopback `loft-tools serve` process per requested range. It keeps a persistent scene between frames and resets all inputs on every request. It stops on invalid values or server warnings.

Render one shot at a time, with separate resource reservations. The example below renders the opening. Change `--first` and `--end` to the successive cut boundaries for the other four shots. The oscillator seed and stereo mix are independent of render order.

```sh
tools/gpu_lock.sh --gpu-util 45 --cpu-cores 1 --mem 2 \
  uv run --no-project scenes/fern_bank/render_motion.py \
  --first 0 --end 108 --out out/fern-bank/frames
~/.local/bin/agent-build --light --cpu-cores 1 \
  uv run --script scenes/fern_bank/render_sound.py --out out/fern-bank
```

The underwater side view uses a lower sun for the silver scales. Time runs at 54–78% of model speed, with cuts between poses. The [water sound](render_sound.py) synthesises air entrainment, bubble resonances, the direct sound and short reflections at each ear. Its relative levels interpolate between representative listener positions. The reflections and source strengths are estimates. There are 2,000 stereo samples per video frame at 48 kHz.

After all five ranges have been rendered, encode the sequence.

```sh
~/.local/bin/agent-build --light --cpu-cores 2 ffmpeg -loglevel error \
  -framerate 24 -i out/fern-bank/frames/f%04d.png \
  -i out/fern-bank/fern_bank_3d.wav -filter_threads 1 \
  -vf scale=iw:ih:in_range=full:out_range=tv:out_color_matrix=bt709 \
  -colorspace bt709 -color_primaries bt709 -color_trc iec61966-2-1 -color_range tv \
  -c:v libsvtav1 -preset 10 -crf 42 \
  -svtav1-params lp=2 -pix_fmt yuv420p -c:a aac -b:a 192k \
  -movflags +faststart out/fern-bank/matrix.mp4
~/.local/bin/agent-build --light --cpu-cores 1 ffmpeg -loglevel error \
  -i out/fern-bank/matrix.mp4 -c copy \
  -bsf:v av1_metadata=color_primaries=1:transfer_characteristics=13:matrix_coefficients=1:color_range=tv \
  -color_primaries bt709 -color_trc iec61966-2-1 -colorspace bt709 \
  -movflags +faststart+write_colr out/fern-bank/fern-bank.mp4
```

The source PNGs use sRGB. Encode their bytes with the BT.709 matrix at video range. The installed encoder carried that matrix into AV1 but left the primaries and transfer function unspecified. The second command writes those tags into the AV1 sequence and MP4 container without another compression pass. See the [film measurements](../../docs/ravine/loft-fern-bank.md#44-how-many-rays-do-we-need).

**Depth must clear for each ray.** The render CLI accepts `--repeat`. The server path expands the five eye passes in a temporary copy of the Loft schedule and gives each pass group its own depth target. Reusing the same depth attachment kept the nearest silhouette from earlier rays. The colour readers ignore empty pixels behind a cleared depth. The WGSL modules are unchanged during staging.

## Verify

The [probe guide](verify/README.md) covers the numerical checks. From the project root, capture and score the surface views with a prebuilt CLI.

```sh
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 1 \
  uv run --script tools/loft-verify/fern_bank_views.py \
  --loft target/lab/loft --out out/fern-bank/views
```

Omit `--loft` to rescore saved PNGs. The views test partial leaf transmission, Fresnel and total internal reflection at a flat surface, and missing material IDs on leaves at the shore. The numeric probes do not approve a picture.
