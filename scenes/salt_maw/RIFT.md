# Salt Maw · Rift

Start with the [art direction](NORTH_STAR.md). Look along the upper edge of the dune just before the lip arrives. A loose surface should run into the bite, a few threads of fine sand should cross the flow and only then should the sun find the cloud. Keep a clear interval between each of the three valves. Follow the long teeth into shadow. Save the brightest light for airborne sand.

## What to look at

* [Costa and colleagues, figures 4 and 7](https://caee.webhost.utexas.edu/prof/zornberg/pdfs/AJ/Costa_Zornberg_Bueno_Costa_2009.pdf) show how a failure surface grows from a moving support's corner toward its centre. Watch the edges when the dune loses support. The experiment used a deep rectangular trapdoor. The moving jaws have different geometry and loading.
* [Marston and colleagues, high-speed impact movies](https://www.cambridge.org/core/journals/journal-of-fluid-mechanics/article/abs/evolution-of-fluidlike-granular-ejecta-generated-by-sphere-impact/FFC3CE9E74A37F37D6143A82946CF364) show a thin curtain of grains as it opens. Follow the lower edge as it falls against the spray. [Granular flow around an obstacle](https://www.cambridge.org/core/journals/journal-of-fluid-mechanics/article/subcritical-and-supercritical-granular-flow-around-an-obstacle-on-a-rough-inclined-plane/BD51A85B4FCD3E3563DBAEEE21E305C6) gives a separate reference for how the moving bank splits around the shoulder.
* [Nabipour's camel mouth photographs, figures 3–4](https://camelsandcamelids.com/public/uploads/journal-manuscript/PG%20123-129%20Gross%20and%20histological%20study.pdf#page=3) show pointed cheek papillae aimed into the pharynx. Borrow the direction for the lining. Leave the rolled lip broad and the opening dark.
* [Pangolin scale measurements](https://pmc.ncbi.nlm.nih.gov/articles/PMC7426448/) distinguish countable grooves from wear. Preserve a broad intact patch next to a damaged edge. [Blender Studio on procedural wrinkles](https://studio.blender.org/blog/procedural-wrinkles/) is a useful comparison for dividing large deformation from smaller shading features.

## How the shot works

The same moving mesh drives the jaw opening, contact and visible relief. `scutes` raises irregular shields on a 49.152 m wrapping chart. Thirteen per turn and a nominal 4.9 m course leave about 18 columns and ten rows per shield. In the lip the change follows the rounded return so its two sides meet. Relief falls with the square of local stretch during closure. The same material address gives the exposed edge lighter wear and lets the sheltered side catch a share of the released grains. Changing the sculpt invalidates the cached contact history.

`avalanche` uses the existing 24 Hz, 0.72 m support grid. Given the four outgoing face speeds, sum their positive outward components and multiply by loose depth and the time step divided by cell width. Compare that transported thickness to the measured fall of the support after subtracting material entering the throat. Use the greater signal to show small, surface-bound grains. Six cohorts of four per cell fit in the spare part of the 73,728-slot cap buffer. A growing detached layer takes priority. Height comes from the triangle under the sample including the signed cut. Only the detached layer owns airborne mass.

The dust pass redirects alternate emission samples along pressure drops. It keeps their birth times and area, and bounds their launch speed by the original carrier speed. The coarse plume still comes from the shot's transport model. The remaining turbulent detail comes from the existing advected field. The tracers and narrow jets are a visual reconstruction from that solution. They do not resolve individual grain collisions or feed additional forces back into the trajectory.

The Oasis grade follows scene lighting. `mineral_light` carries measured sky colour into the bank and reflects sunlight from a filtered mineral fraction. `bounce_card` adds an off-camera, finite light source for the portrait. It is a studio lighting choice. The field of reflected light is separate from the LUT. `fiber_breaks` interrupts the finer marks on the hide. Surface slope that becomes too fine to sample contributes to roughness.

## Reproduction

Use a fresh directory for each change to a shader. The resumable negative checks the shot plan but cannot detect edits to the shader text. With the existing Loft tools built, run from the repository root on the Mac.

```sh
tools/loft-verify/salt_maw/drawdown.sh out/sandworm_atlas/rift-master --rift
tools/loft-verify/salt_maw/drawdown_detail.sh out/sandworm_atlas/rift-master --rift
```

The shot uses [rift.json](rift.json) in [story.loft](story.loft). Keep [saltwind.json](saltwind.json) as the control. `check_undercurrent.py` measures the full transfer history, `check_skin.py` checks the return to the original cached surface, and `check_avalanche.py` isolates the spray and tracer changes. For a mesh comparison export both plans with `negative.py PLAN DIR --pose 28 46 110` and run `check_scutes.py CONTROL_DIR CANDIDATE_DIR`. The comparison can detect a local inversion. A distant intersection between unrelated triangles needs a separate collision test.

## Evidence from the screening render

On a dedicated RTX 2080 Ti under Vulkan, the 1920 × 960 film covers 348 frames starting at scene time 1.25 s. The opening takes five exposures per frame, the portrait four and the crossing two. The grade is Oasis throughout. The 96 fps study uses 124 new exposures at 1536 × 768, each with two shutter samples. The six 3072 × 1536 prints use eight samples and a 10° shutter, centred on frames 20, 28, 46, 110, 144 and 165.

The rejected render had broad yellow spots on the shaded face. At the centre of frame 16, 16,726 sliding samples represented 1.002 m² of projected area before lighting. Keeping their positions but reducing the above-surface fraction brought that to 0.174 m². The moving bed now carries the visible streaks. The detached cap still carries 0.582 m³ in that sample. Over the whole crossing 280.12 m³ leaves the opening through the mouth. The first and last intake times are 0.625 and 1.125 s into the film.

Raising the shoulders requested 44,840 more packet slots than the time-reserved pool could supply at the old 21 L target. With the 30 L target, 134,296 parcels cover 15,900 active source cells across time with zero coalesced slots. Every source retained its volume, and 6,870 parcels were held by the creature before release. This is a coarser sampling of each large transfer. The 147,456-slot pool stays fixed.

An early cut reached into the moving muscle at row 427 and rolled one triangle back across its neighbours at frame 28. A shorter taper now finishes within nine rows of the lip. Comparing the three measured poses against Saltwind found zero new local reversals across 276,000 triangles per pose. The 95th percentile change across the roll at frame 46 was 29 cm. The camera stayed identical. Switching off the plates restored the support table word for word.

The production review uses [rift.html](../../tools/loft-verify/salt_maw/rift.html) as its offline template. The comparison uses the finished Saltwind frames, a rejected early exposure and both earlier Cycles poses. The timings and exposure changes are intentional. A change in texture contrast between these films includes the effect of motion blur. The shaded region on the sliding face at frame 16 measures 0.061 to 0.136 stops RMS in the 3–25 pixel band, using a Hann window on the rectangle from (210, 580) to (640, 784). A separate check on flat specimens measured a maximum 3.11% change in mean specular response when shrinking by four in each dimension.
