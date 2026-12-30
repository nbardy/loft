# Portrait study · under the canopy

## Aim

One scout has noticed a sound at the edge of a clearing.
The near eye under the loaded brow is the point of focus.
His chin tucks, one lip curls and the far canine stays half hidden.
Backlight finds oily strands along the temples. Green skylight falls into the sockets.
Dark hair and old iron form a single shadow against the day.
Umber skin, tarnished edges and out-of-focus woodland sit in the middle.
Worn chalk, chipped enamel and the wet cornea take the light.
Quiet areas should occupy two fifths of the picture, mainly woodland, the hair mass and collar.
Keep the strongest gold for the iris.

[References](REFERENCES.md) 000 and 001 establish the cranium, compressed midface and raking forest light. Compare the profile in 058, armor overlap in 057, mouth and forehead folds in 035 and the quieter expressions in 052 and 054. The damaged white mark stays specific to the scout.

## How to inspect the result

Load [the portrait scene](../../scenes/uruk_hai/main.loft) in Loft Tools. The [capture graph](cinema.json) includes full framing (`scout`), the other cheek (`scout-alt`) and four sculpt checks (`scout-clay`).

- A useful close crop sets `height=2.26`, `focus_y=0.01`, `focus_z=0.551`, `focus_x=0`, `yaw=0.21`, `elevation=0.06` and `light=-0.73`. For the opposite side try `yaw=-0.38` with the full framing.
- Compare `channel=1` for form, `channel=5` for the key shadow, `channel=7` for the rim shadow and `channel=6` with `transport=1` for the reflection contribution. The fourth proof used the original display pass. In the current scene, channels 2 through 7 bypass bloom and film contrast. The sRGB conversion still applies.

| Pass | What I saw | Change |
| --- | --- | --- |
| Previous portrait | Parallel laces competed with the eyes. The upper and lower jaws read as separate rows of clean teeth. | Turn the cuirass away from the inclined head, compress the bite and give each crown its own center. |
| First clay | A reversed mouth aperture removed the face outside the mouth. | Negate the positive-inside gap once at the subtraction. |
| Clay from below | The lower teeth poked through beneath the lip, and the cheek hollow caught a crescent highlight. | Carry a continuous muzzle beneath the lip, constrain the roots and soften the cheek plane. |
| Profile clay | Aggressive lock warps left holes and detached clumps on the temple. | Reduce the warp frequencies, carry the nape underneath and shorten the field step near the hair. |
| First color | White paint met the lid and the crown looked serrated. The metal on the chest took too much attention. | Follow the orbit with an exclusion mask, lower the roughness contrast across the breastplate and narrow the fingers of chalk. |
| Brow bracket | Lowering the brow to −0.62 hid one pupil. Raising to +0.21 weakened the compressed expression. | Keep a modest negative offset. Refract the ray toward the iris in skull space. |
| Transport bracket | Toggling the secondary ray made a small change on a mostly rough portrait. The key angle and shadow shape made a large one. | Judge the brow and nostrils in clay and light before paying for a reflection. |
| Second color | The iris sat under the lid and iron receded, but isolated black wires projected past the temple in both the hero and opposite views. The white field still flattened the forehead. | Recess the first points of the fine strands into the main locks and drag pigment along the forehead furrows. |
| Third color | The eye glint and lopsided snarl survived a reduction to 155 × 186. The center incisors met in one large yellow slab in close-up. | Taper the cutting edge and vary tooth lengths independently. |
| Neck detail | Tiny gaps appeared between the cords and their anchors when the breastplate turned away from the eye. | Use the plate's own slope and radius to bend the lacing through the eyelets. |

## Read the fourth pass

The 620 × 744 proofs used two samples per pixel, the same camera and the same `bloom_kawase` display pass at zero exposure. A little blue scatter behind the face and a lighter hair response reduced the share of crushed-black pixels from 6.40% to 0.73%. The 95th-percentile luma moved from 0.635 to 0.620. Neither proof clipped white. These measurements describe the intermediate proofs. Use the current [capture graph](cinema.json) to judge the final grade.

The tapered incisors separate in the close crop. In the 155 × 186 thumbnail the dark socket and glint survive and the collar sits low in the image. At `yaw=1.24` the broad locks still read as heavy, solid hair behind the ear. The cords now meet the plate but follow its dents too closely. A strand coverage test and a drape between two fixed ends would target these remaining weaknesses.

## What was difficult in Loft

- **Anatomical landmarks had drifted apart.** Eye color used a second center, independent of the socket. The refit derives the orbital opening and eye shading from `socket` and `palpebral`, and drives the lip mask and the actual cut from `bite` and `aperture`. A reusable expression rig should transfer a consistent set of landmarks and their local frames into the surface shader. A library of fixed face parts would constrain the silhouette.
- **Tiny folds had no stable scale.** The normal slope now samples two tangent directions on either side of the hit. Its offset has a pixel-width floor. The portrait converts the world normal to the skull or breastplate frame, samples the height there and rotates the slope back before shading.
- **Material composition hits an interface boundary.** Loft's existing [eye model](../../stdlib/lighting/pixar_eye.loft) returns a layered `Bsdf`. The field pass consumes one `Coat`. The portrait reuses the idea of a recessed iris and casts a refracted ray toward its plane, then approximates tear film and lid shading. A second specular lobe and tangent should survive the handoff from a material to the renderer. A cornea and a hair fiber both expose the need, with different response curves.
- **The groom costs more than its silhouette suggests.** Every shadow and reflection ray revisits the locks. Dense repetition of fine, warped arc fields led to missed surfaces. The useful division here is a solid cap and broad locks for the field, plus sparse curved strands for its margin. A still cannot establish temporal stability.
- **Controls persist between studies.** Explicit focus and light settings matter when switching between a cropped detail and the full figure. A reusable study should restore the camera and material state at the beginning of each comparison.

## What belongs in the library

- Keep [sky.wgsl](../../scenes/uruk_hai/sky.wgsl) separate from [pigment](../../scenes/uruk_hai/finish.wgsl). The same `field_cinema` schedule can inspect a softly lit clearing and a ship in vacuum. The forest, warm cheek fill and simulated haze belong to this example.
- A second case for tangent-space detail is pitting on the iron. Both surfaces sample the same two-scale height relative to pixel width. A shared bump primitive should take arbitrary height samples in the caller's material frame, so a new material can reuse the math without inheriting the scout's noise.
- Before adding a grooming subsystem, compare the field and a curve implementation on a profile, a backlight and a half-resolution view. Count gaps along strands against the silhouette and check if the same shapes survive a quarter-pixel camera shift. The current wisps use a finite radius in model space.

## Reproduce the lighting comparison

Use this step in a [study graph](studies.json) to compare the two reflection settings at constant framing. The last pair changes the key direction without moving the camera. Inspect the boundary of the upper eyelid and the exposed lower canine.

```json
{
  "id": "scout_light",
  "tool": "render",
  "scene": "scenes/uruk_hai/main.loft",
  "args": {
    "size": "384x448",
    "out": "scout-light.webp",
    "live": {
      "yaw": 0.31, "elevation": -0.047, "height": 3.68,
      "focus_x": -0.041, "focus_y": -0.171, "focus_z": 0, "roll": 0,
      "channel": 0, "samples": 2, "detail": 1, "exposure": 0,
      "brow_lift": -0.23, "nose_push": -0.213, "jaw_width": 0.22
    },
    "sheet": [
      {"live": {"light": -0.91, "sun_elevation": 0.56, "transport": 0}},
      {"live": {"light": -0.91, "sun_elevation": 0.56, "transport": 1}},
      {"live": {"light": -1.36, "sun_elevation": 0.34, "transport": 1}},
      {"live": {"light": 0.714, "sun_elevation": 0.28, "transport": 1}}
    ]
  }
}
```
