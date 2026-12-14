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

The two tracking stills are separate camera studies. They use the flight mesh and four-pose bake at 5.29 and 5.87 seconds. The study adds light behind the auxiliary nozzles and changes the camera height, roll and shutter. Both use the same planet radius. For the low shot, the renderer averages the moving sky in linear display light over 104 ms, then draws the hull once. The 18-second films have their own orbit camera and engine effects.

After [building the player](README.md#reproduce), run the following from the checkout root.

~~~sh
node tools/loft-verify/serenity-gear.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-hangar.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-tracking.cjs
~~~

Look in `out/serenity-hangar/` for six paired views, two retracted views and the drag and zoom checks. The two pairs in `out/orbital_burn/tracking/` use suffix 0 for weathered and 1 for chrome. These are visual comparisons. A still cannot establish game frame rate or rank two engines.
