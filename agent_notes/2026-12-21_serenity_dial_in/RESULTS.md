# Serenity Dial-In v3

Open `~/git/loft/out/serenity-studies/astra-v3/index.html`. The
[rebuild notes](../../scenes/serenity_studies/astra_v3/README.md) list the
drivers and the source of each control. The review uses the prebuilt lab
runner, shared GPU slots and H.264 at 24 fps. These are study renders.

## Orbit

In the first night pass, the mountains read more clearly than the shoreline.
The final pass separates the glint on open water from the light on the shelf,
follows the relief field into the passes and leaves openings in the cloud
decks. Compare the foreground snow against the ISS Alps reference, then open
the daylight 41 plate to follow the bay. Sampling the flight rays gives
39.3% cloud cover at a 1% opacity threshold, before ship occlusion.

At 1200 × 520 the green arc measures 5.94 px at the center of the portrait
and 6.36 px normal to the arc above the bow. Both use the full width at half
maximum of green minus the average of red and blue. The flight arc runs
slightly wide. The port lights remain visible below the neck.

For 44 the first attempt inherited the pale equator in the current 37.
The archived 37 at `92f70308` has the rust-colored curls seen in the
approved image. The separate weather function restores that pattern.
The wider sample footprint applies only to 44.

## Cabin

The new watch set splits the brow and consoles around a corrugated spine
and three stacked cases. Compared with bridge reference 3 the opening lens
is more centered, with stronger blue light on the painted steel. This leaves
both stations and the depth of the center well visible. The oblique view
shows where each console turns inward. A second pass closed the floor gap,
cleared protruding supports and lit the ribs.

The grip, LAUNCH legend and three dinosaurs stayed in frame with clear
sightlines across all 127 poses. All use 43. The encoded movie has 127
distinct decoded frames. The largest frame-to-frame change occurs at 124,
when the lever reaches ignition.

## Sight glass

The insert integrates emitting gas and absorbing soot along the refracted
ray. A burning fragment leaves material at its earlier positions on each
side of a bounce. In frames 72–78 a lower-wall scrape flashes and turns
upward while its wake still leads back to the point of impact. In frame
74, 32 pixels reach maximum red and retain detail in green and blue.
No pixel reaches full white in any of the 96 lossless frames.

The strap covers the tube at 36. The extra close-up holds the simulation
at 36 under the camera from 74. The movie keeps the original dolly. It
reuses 44 offscreen frames from 6.3 after checking the glass was outside
the view and matching frames 0, 36 and 46 exactly. The exterior uses a
cheaper version of the flow in the sloping bore.

## Boost

The first pass curled the whole plume into sharp points. The revised
version keeps the root narrow and lets the radius grow up to 2.85× with
distance and parcel age. A less distorted outer layer carries the vapor.
After the flame dies a transparent copper wake remains visible at 15.3 s,
fades substantially by 15.6 s and clears by 16 s. The far curls still look
slightly stylized at full size.

The ignition flash could clip after compositing even when the jet alone
was well exposed. The staged variant now rolls off just the brightest
part of the combined flash. At 2400 × 1040, counting any RGB channel at
254 or 255 in the lossless output gives these results.

| Measurement | final | final-tamed | final-staged |
| --- | ---: | ---: | ---: |
| Clipped at 13.2 s | 3.3723% | 3.2665% | 0.0000% |
| Clipped at 14.2 s | 1.1282% | 0.0257% | 0.0024% |
| Red exceeds blue by 48 codes at 14.7 s | 0.50% | 0.50% | 15.40% |

The split uses the archived lossless tamed frames at the same 60 sample
times, including the five common frames before ignition. The highest
clipping fraction in the staged sequence was 0.0497% at 12.967 s. The
composer now checks the limit on every staged frame and still.

The first H.264 conversion overshot the bright edges where the flame
and core share a chroma sample. Reserving 16 codes of headroom above
the knee for staged video only brought the maximum across 60 decoded
frames down to 0.0771% in the lower panel and 0.0729% in the solo.
The composer decodes and checks each movie before publishing it.

## Verification

- The 43 existing presets match the `6cec2803` RGBA hashes in bare
  renders at 10.25 s. IDs 0–34 ran at 360 × 156 and 35–42 at 1200 × 520.
  Preserving the original pixel cone calculation in the shared loop
  removed one changed channel each in presets 41 and 42.
- Integrated renders of all three jet variants at 13.2 and 14.2 s matched
  all six comparison plates exactly at 2400 × 1040.
- All 203 JS and CJS files passed syntax checks. The prebuilt Loft binary
  and Naga accepted 12 study graphs with 492 module instances and 126
  distinct expanded WGSL sources, including both sight glass renderers.
- Chrome decoded the 21 comparisons, seven references and four movies
  locally. Both dividers, the three single views, A/C, the 2.5× loupe,
  keyboard navigation, shot links and a 390 px mobile layout passed.
  The browser loaded all 74 assets without a missing file.
