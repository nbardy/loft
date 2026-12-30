# Ravine, from the shape of the valley to a single pixel

A close reading of [Ravine](https://ravine.diffusion-0070.chatgpt.site/) for Loft. Based on the live application captured on 28 December 2026. The five reference images come from that run. The visual judgments and worked examples are ours.

[Chapter map](#3-descend-through-the-implementation) · [Cliff shape](terrain.md) · [Materials](materials.md) · [Plants](vegetation.md) · [Lighting](light.md) · [Pipeline ledger](architecture.md)

![A narrow waterfall framed by dark banks. The creek turns past a lit sand shelf and disappears behind the moss in front.](figures/approach.webp)

**What makes this particular place convincing?** Cover the waterfall with a fingertip. The picture still tells you where the water came from. Overlapping cliffs pinch the channel in the distance. A broken line of pale rocks and sand turns toward you. A close bank cuts off the near end. Uncover the fall. One thin column of white connects the daylight above, deep shade behind and broken reflection below. Very little of the image has to be white for the eye to follow it.

That relationship repeats at smaller scales. A rock has a silhouette, beds, fissures, mineral fill, damp margins and growth. A fissure can be open and dark or filled and raised. A leaf has a pose in a clump, a front and a back, a skeleton, small veins and an uneven film of water. The renderer keeps enough of these distinctions alive for the same place to make sense from above and below.

## 1. Read the whole frame first

### 1.1 A legible sequence of spaces

| Distance in this view | Where to look | What separates it from the next plane |
|---|---|---|
| Within reach | Bottom left cushion and fern overlapping the water | The crop cuts through large forms. Small shoots break the crest. Dark leaves below a bright lip make the lip feel thick. |
| Near bank | Lower right cobbles and ribbon of damp sand | The spacing, size and angle of stones change. A shallow amber edge gives way to deep green. The viewer gets a scale for the channel. |
| Bend | Sunlit sand under the overhang just right of centre | A rock interrupts the shore. A dark arch opens behind it. There are two plausible paths through the scene, along the bank and up the water. |
| Pool | Quiet water immediately below the white fall | The flanking walls converge. A narrow, interrupted vertical glint locates the impact without drawing a stripe all the way forward. |
| Far wall and canopy | Grey-green air over the fall | Little of the far wall has hard local contrast. A diagonal branch crosses the brighter air. The eye can put this space behind the banks. |

The nearest mass on the left is low and blunt. On the right it is tall and fringed. One bank projects while the other recedes. Compare the negative shapes of the narrow slot above the pool, the low hole under the rock to its right and the wide wedge of open water at the bottom.

### 1.2 Value, hue and the direction of daylight

* **Large values.** Dark walls enclose a lighter vertical opening. Small pockets of near-black sit under leaves and shelves. They have a roof, an edge and a lighter surface nearby that explains the occlusion. Haze preserves a readable far plane in the middle.
* **A route through the light.** Follow the sky at the top, haze, white fall, flickering reflection, sand, then the lit foreground moss. The highlights vary in width, sharpness and colour. Their arrangement suggests an opening overhead with intermittent access to it down the bank. [Lighting](light.md) separates measured visibility from other terms that help give this impression.
* **Green has several roles.** The pool is dark blue-green, the lit shallows olive, shaded foliage cooler and yellow-green shoots brightest. Stone includes warm mineral faces and cooler shadow. Ochre sand is a large, quiet opposing colour. Pink flowers appear in tiny, separated groups on the left.
* **Places to rest.** A smooth reach of water sits beside a dense fringe of stones. Mist softens the finest edges behind the fall. Against those patches even a small broken fern outline is visible. Raising local contrast everywhere would spend that difference.

### 1.3 Shape has a hierarchy of its own

| Family | Large outline | Secondary construction | Small marks that belong to it |
|---|---|---|---|
| Cliff | Stepped ledges, undercuts, interrupted crest | Inclined beds, blocks with different spans, recesses around roots | Dark joints, pale raised seams, pinholes, mineral flecks |
| Bank | Wedge tapering into the pool | Pockets of sand around sized, flattened stones | Contact shade, individual chips, small stones in larger gaps |
| Moss | Rounded cushions over ledges | Uneven colonies with projecting rims | Crowns, upright tips, fine differences in freshness |
| Plants | Arch, fan, hanging strand, tuft, upright spear | Stems carry a succession of differently oriented blades | Midrib, lateral branches, loops, damage, dew |
| Water | Channel, pool, descending sheet | Curled edges, strands, impact cavity, spreading disturbances | Air, crest film, glints and refracted patches of sun |

The first column can be judged from a binary silhouette. The last two depend increasingly on viewpoint, light and motion. A height search inside a rock shader can move a vein relative to a chip as you walk. The outer profile of the cliff must already be present in the geometry.

## 2. Change the viewpoint

### 2.1 Look across the crown

![Backlit foliage around an irregular opening in the sky, branches and softened trees behind.](figures/swim.webp)

The dark curved branch from the upper right carries scale across the opening. Light gets through the broad leaves beside it while the interior of the crown remains dark. Fine compound fronds give a different edge from the large blades at the lower right. Farther away many small overlaps merge into a soft crown with a distinct outer contour.

![A closer view of leaves crossing the sky. The rib, spots, smaller stems and differently lit faces are visible.](figures/rise.webp)

At upper right, one cluster gives several readings of the same illumination. A lifted tip glows, a folded blade turns darker, a stem cuts a narrow silhouette, and small discoloured areas stay attached to the blade. Open sky runs very bright in this view. Some detail there is lost. The useful test is whether the adjoining leaves still separate.

### 2.2 Go under the surface

![A bright rippled ceiling over a blue-green channel between a dark boulder and a stand of long leaves.](figures/bank.webp)

The upper opening becomes a ceiling. The dark path now leads down and away to the left of the plant mass. Look at three edges in succession — the close rock against open water, the pointed blades overlapping one another, and distant growth dissolving into teal. Water changes the visibility of a shape as a function of the path to it. The ceiling retains a much sharper, mobile reflection.

![Near leaves dominate the underwater camera. A large soft broad blade overlaps a fan of thin bright blades.](figures/pool.webp)

Distinct blade shapes and ribs survive, but the leaf almost touching the camera is soft. These 960 × 540 captures cannot establish how much of that is focus, texture resolution, temporal filtering or scale. A feature appearing in source does not guarantee a visible payoff in every shot.

## 3. Descend through the implementation

Each chapter goes from the visible job to fields, formulas, constants and limits. The module numbers are local to this capture.

| Question | Chapter | Where to look |
|---|---|---|
| What has to be solid, and how does a surface acquire depth? | [Cliffs, gravel, timber and wet margins](terrain.md) | M20, terrain and geology |
| Where do the small shapes and correlated material channels come from? | [Fifteen material pages, gradients and two volumes](materials.md) | M1–5 |
| Why do the plants read as different living forms? | [Plant structure, growth, optics and motion](vegetation.md) | M0, M20 |
| How does one opening in the canopy affect different surfaces? | [Visibility, directional light and air](light.md) | M6, M20 |
| What sets the direction, speed and memory of the water? | [Channels, waves, foam and capillarity](water.md) | M7, M9–10 |
| How does a falling sheet turn into spray, rings and submerged air? | [Falls and the plunge pool](falls.md) | M11–19, M21–22 |
| How can the same water be a window, a mirror and a source of light? | [Refraction, caustics and participating media](optics.md) | M8, M23 |
| How do moving subpixel details survive the final image? | [History, exposure, port and lens](camera.md) | M24–26 and the browser loop |
| Which pieces actually ran, how often, and at what resolution? | [Execution order, every pipeline and resource sizes](architecture.md) | M0–28 and the WebGPU trace |

### 3.1 Follow three things across those boundaries

1. **One mineral seam.** A competition between neighbouring seeds defines a narrow boundary. A slower varying field determines how much of it filled in. That changes height, cavity and inclusion together. A view-dependent search finds the layer seen by the eye. Nearby heights test whether light reaches it. A wet coat can then pick up a bright image of the fall. See [material construction](materials.md) and [rock shading](terrain.md).
2. **One moving frond.** A displacement field is sampled across a plant. The renderer also has its earlier state. Bent geometry contributes outlines and shadows. The sides of a blade sample different illumination. The final pixel needs a plausible earlier location to retain the fine edge. See [vegetation](vegetation.md), [light](light.md) and [history](camera.md).
3. **One disturbance.** A point of contact can seed a ring indexed by radius and age. A surface slope changes the reflected direction and the direction sunlight takes into the water. A submerged surface can receive that concentrated light through intervening water. See [impact](falls.md), [waves](water.md) and [optics](optics.md). This is a chain of coupled approximations. No persistent identity for a particular molecule is implied.

### 3.2 Where the image gets its softness and direction

The stills invite two questions. Can more exposure make a shaded object describe the opening above it? Can more samples make every surface pleasantly detailed? The equations separate several effects that look similar in one frame.

| Inspect this difference | Operation in Ravine | What a change to it would affect |
|---|---|---|
| Two sides of a leaf below a gap | [Directional sky moments](light.md#13-store-the-opening-independently-of-the-reflected-colour) depend on the receiving normal. In the ideal open hemisphere example the shaped sky term is about .538 facing up and .034 facing down. | A global exposure multiplier scales both sides together. Only the lighting and material terms can explain their relative brightness before the display curve. |
| A dark hollow under the overhang versus the farther slot above the pool | [Depth-resolved air](light.md#42-beams-occupy-space) adds light along a segment and removes the part behind the first obstacle. | A dark patch can remain dark at close range while a distant patch at the same exposure takes on the colour of the air. |
| Distant pores versus a sharp silhouette | [Footprint-dependent slopes](materials.md#4-how-small-features-retire-with-distance) are rebuilt from filtered heights. [Moss geometry](vegetation.md#5-bridge-the-distance-from-rock-color-to-moss-silhouettes) separately changes how the crest is drawn. | Reducing slope amplitude quiets small reflections. It cannot remove an oversized notch in the profile. |
| A moving glint versus a stationary grain | [Mirror filtering](optics.md#31-recover-parallax-then-limit-the-damage-from-missing-geometry) depends on reflected path. [History](camera.md#3-history) depends on motion, range, resampling and medium. | Stable detail can use 93.2% history in the worked case. A sample crossing the waterline can lose all history. The same nominal frame count gives unequal reuse. |
| Fine contrast versus random variation | [Film](camera.md#6-film) enhances local contrast, diffuses selected signals and adds a small final dither. | A still cannot distinguish residual sampling variance from texture, sharpening or intentional dither. That would require a fixed-view sequence and measurements before and after the final pass. |

These are deductions from the reference. They do not establish the source of a defect in a different renderer.

## 4. Reading the evidence

**Image observations** describe the five live frames, including our interpretation of composition. **Shader facts** refer to the assembled WGSL submitted by the application. **Trace facts** describe recorded API calls, descriptors and entry points. **Worked examples** evaluate the equations under stated inputs. Distances and times use the shader's conventions. Where physical units are inferred, the formulas are the stronger evidence.

In the equations, `sat(x)` clamps to [0,1], `mix(a,b,t) = a + t(b−a)`, and `fract(x) = x−floor(x)`. For the common cubic ramp, `t = sat((x−a)/(b−a))` and `R(a,b,x) = t²(3−2t)`, also written `S`. Reversed endpoints in a custom ramp make a descending transition. A dot denotes an inner product. Componentwise colour products and exponentials are frequent. A mip level is a prefiltered image at half the preceding linear resolution. Index 0 is the finest. Distinguish normalized texture coordinates, cell coordinates, world distances, pixels and display colour.

The reference is the [public app](https://ravine.diffusion-0070.chatgpt.site/), its [browser loop](https://ravine.diffusion-0070.chatgpt.site/main.js), [bindings](https://ravine.diffusion-0070.chatgpt.site/pkg/ravine.js) and [compiled application](https://ravine.diffusion-0070.chatgpt.site/pkg/ravine_bg.wasm). The original Rust project, mesh authoring tools and art briefs were unavailable. Geometry observations stop at the image, submitted buffers and visible shader operations. We cannot recover authorial intent or the exact CPU placement algorithm from those.

**Optional local evidence.** Links into the [shader reader](../../out/studies/ravine-20261228/index.html) use `#module-line`. It and the [command log](../../out/studies/ravine-20261228/flight.json) live in the capturing checkout's ignored `out/studies/ravine-20261228/`. A clean checkout includes the figures, formulas, entry names, source coordinates and [complete pipeline ledger](architecture.md). It can be read without the capture archive. No renderer changes or performance claims are part of this study.
