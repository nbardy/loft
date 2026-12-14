# Serenity under inspection

Follow the raised spine from the pilot’s glass to the engine collar. Give the high shoulder the strongest sweep of light.
In orbit, tip the camera across the dorsal plates so the two pods separate in depth.
Let the near pod cross the limb. Leave the nose clear of the brightest cloud bank.
In the hangar, one long ceiling light should travel across several connected plates as the camera turns.
A red maintenance light catches their lower edges. Blue light from the bay doors fills the recesses.
Keep three value groups. Machinery sits in shadow, painted plates hold the middle values and narrow reflections reach white.
Leave the upper wall and the apron quiet. Together they should cover at least two fifths of the frame.
Work with gunmetal, weathered titanium, oxide, cold glass, warm brass and the blue of the reflected sky.
Let long paint edges survive a thumbnail. Reserve individual screws, inspection marks and scratches for a closer look.
Keep the weathered and nickel treatments on the same set of hinges, panels and glass.

## Compare the three shots

These links lead to the supplied Star Citizen stills. The renders in the [gallery](../../design_docs/screen_studies/index.html#hangar) use the original Loft model, procedural weather and materials. The reference images stay outside the repository.

| Reference | What to look for in Loft | What still differs |
| --- | --- | --- |
| [Ship in the bay](https://variety.com/wp-content/uploads/2018/11/star-citizen.jpg?w=1000&h=667&crop=1&resize=1920%2C1280) | Open [Hangar](../../design_docs/screen_studies/serenity-ultra.html#hangar). Switch to Chrome, choose Shoulder and rotate slowly. Follow one reflection from the bright nacelle lip onto the dull cowling. Three-quarter shows the contact shadows and the work lamp reflected behind the forward strut. | The reference has more depth behind the ship. The browser draws procedural wall panels, haze and lights. Only the ship and landing gear are modeled as meshes. |
| [Bank over the cloud deck](https://preview.redd.it/hot-take-galaxy-design-makes-more-sense-than-any-other-ship-v0-jw87jdg5ws0i1.jpeg?width=1080&crop=smart&auto=webp&s=8b81012bfdafc089d997f83e688cc1454df44876) | In the [high view](../../design_docs/screen_studies/cinema/serenity-tracking-high.webp), follow the sun along the upper spine and check whether both pods still read against the ice. | The long neck and the gaps in the cage stay visible. The reference has larger uninterrupted dark surfaces and finer detail along the outer edges. |
| [Low tracking pass](https://static0.thegamerimages.com/wordpress/wp-content/uploads/2023/03/a-black-spaceship-traveling-through-space-in-star-citizen.jpg?q=70&fit=crop&w=825&dpr=1) | In the [low view](../../design_docs/screen_studies/cinema/serenity-tracking-low.webp), compare the sharp panel seams with the diagonal streaks in the cloud layer. Look through the open arms at the orange core. | The tracking camera holds the ship at a single pose. The streaks come from the rotating planet. The reference has denser atmospheric detail. |

### How the views were made

The first hangar pass lost the boundary between the dark neck and floor. A cooler pool of light behind the forward strut, a warm reflection on the service track and an overhead depth map separate the feet from their shadows. The [inspection shader](inspection.frag) samples slope and roughness at the projected footprint. The [deck](apron.frag) samples a blurred mirror view. Both sample the same [bay lights](bay.glsl).

The original stance put the hull origin 1.19 model units above the deck. The retractable tripod lowers that to 0.88. Each foot shrank from 0.316 × 0.436 to 0.198 × 0.260. In **Undercarriage**, press **G** twice during the lift to see the same linkage take the weight again. The motion check samples 97 poses for floor clearance, unit normals, stable indices, joint continuity and stowed height. It does not test internal bay collisions.

Under the hangar lights, brushed plates stretch the highlights across the grain. A 12-sample depth pass darkens joints at two radii, 0.011 and 0.037 model units. It sees only the surfaces facing the camera. The filtered deck reflection uses the same moving gear. In both [flight finishes](hull.js), the highlight direction follows the cage arms as they open. The planet now casts blue light back onto the underside in place of the old copper tint.

**High aft** starts the hangar at the high study’s yaw, pitch, roll and camera distance. The landing gear needs a little extra space under the ship. Cold light through the aft hatch outlines the rolled metal, with a softer blue return on the apron. Rotate down to **Three-quarter** to see how the floor cuts off that reflection. This is a live WebGL view with no movie compression.

**High orbit** and **Low orbit** are separate lighting studies. They sample the simulation at 5.29 and 5.87 seconds with their own cameras. At the higher angle, the strong sun rakes across the dorsal panels and the planet reflects blue under the near pod. Backlit gas separates both nozzles from the cloud layer. As the ship banks, the sky exposure grows from zero to 104 ms. Only the planet moves through that shutter. The hull keeps the same four staggered coverage samples per pixel as the other mesh shots.

For the reference still, [the study](../../tools/loft-verify/serenity-tracking.cjs) draws the moving sky at successive times and averages the results in linear display light. The [movie](preview.js) projects the planet’s rotational velocity at each pixel and filters along the resulting path in up to three passes of four taps. Both draw the sharp hull after the sky. In the film the sky shutter rises to 60 ms as the pods appear. The optional [field render](camera.wgsl) follows the same flight path, with its own ray and shutter sampling.

## One continuous take

The first pulse lights the rings head-on. The camera begins turning at 2.04 s and rising at 2.62 s. By the second pulse at 4 s it looks about 13° off axis. The left edge of the rim crosses the planet first. The camera clears the collar, passes the opening arms and reaches a high rear view of the whole ship around 10.3 s. The drive lights at 13 s. The ship accelerates away, leaving the pressure wave behind.

The [mesh preview](preview.js) and [field pass](camera.wgsl) measure signed distance to the nozzle lip at z = −2.252. The eye starts at −2.19. At four seconds the eye is 0.016 units from the lip along the tilted viewing direction. Projecting all four corner rays onto the plane still puts them within the 0.080-radius hole. Over the next two seconds the distance increases exponentially to 1.277. The curves on either side match the endpoint velocities. The ship and the camera share a single clock. The high and low orbit studies and the cockpit inspection remain accessible from the gallery.

The [continuity check](../../tools/loft-verify/serenity-tracking.cjs) follows both pods, the drive and the bow at 48 Hz, including either side of the former cuts. On a 1200 × 520 frame, the near pod moved 1.28, 3.97 and 8.53 pixels across the former cuts at 3, 4⅓ and 6 seconds. At 10.625 seconds it moved 0.51 pixels. A projected point can lie outside the frame.

The table below records the earlier transition from a sequence of cuts to the first continuous take (5065d845). Downsample each frame to 600 × 260 with area filtering, compute luma with RGB weights 0.299, 0.587 and 0.114, then average the absolute difference from the preceding frame over the image. The figures below are 8-bit levels. Bright fireflies, cloud motion and the four-second change in sampling resolution can also move this number. Use it to locate sudden edits and check those frames by eye.

| Frame at 48 fps | Time | Earlier film (7117d286) | Continuous take |
| ---: | ---: | ---: | ---: |
| 144 | 3 s | 49.15 | 3.10 |
| 192 | 4 s | 19.32 | 2.78 |
| 208 | 4⅓ s | 38.02 | 1.74 |
| 288 | 6 s | 56.27 | 3.10 |

In that take the change at frame 510 (10.625 s) is 6.71 levels. Its two neighbors measure 6.39 and 6.64. The camera moves faster there than it did in the previous take, with continuous motion across the frame.

Tracking the pod alone missed a cropped arm. Projecting every vertex at 289 poses between 7 and 13 seconds caught the tip extending 23.2 pixels below the frame at 9.17 seconds. The revised lens opens a little wider through the bank and aims lower until the tips clear. The earlier orbit in this version gives a minimum border of 53.9 pixels on the 1200 × 520 preview grid. This measurement uses the moving mesh including the skids. The field render uses the same lens with slightly different geometry.

After [building the player](README.md#reproduce), run the following from the checkout root.

~~~sh
node tools/loft-verify/serenity-gear.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-hangar.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-tracking.cjs
~~~

Look in `out/serenity-hangar/` for seven paired views, two retracted views and the drag and zoom checks. The two pairs in `out/orbital_burn/tracking/` use suffix 0 for weathered and 1 for chrome. These are visual comparisons. A still cannot establish game frame rate or rank two engines.
