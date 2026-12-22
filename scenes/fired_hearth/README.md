# Fired Hearth scene studies

**[Current shot direction · The standing rider](NORTH_STAR.md)**

The commander stands with staggered feet on the low deck. He leans against one loaded rein as the rhino takes weight. Keep the pulling hand and the line visible against the dust. [Plate 07](refs/07_standing_rider_tension.jpg) sets the gesture and light.

Start with the [mounted scene](standing_rider.loft). See the [shot review](SHOT_REVIEW.md) for the current limits, [art bible](ART_BIBLE.md) for the army and [integration notes](../../agent_notes/2026-12-21_branch_consolidation.md) for where the studies came from.

## Watch the saddle take weight

[Scrub the mounted stride](review/stride/index.html). The profile and both saddle cameras follow the same 24 poses. **Deepest compression** stops on the front girth. **Peak bulge** follows the raised edge beside it. Use the arrows for individual frames. The cross-section samples geometry on the near flank, 2.19 m down the arc.

The mounted field defaults to `pad_motion=1`. Set it to `0` for the earlier fit and sway. The same control reaches the camera, light pass, stitching and feather roots. The existing [saddle shots](saddle.json) accept this additional live parameter. For the closest comparison use the first shot at `pose_t=0.125`, set `aim_y=5.038`, `lens=0.559` and track with `aim_z=0.255+1.94*(pose_t-0.855)`. Evaluate the expression before passing the setting. The review uses one camera sample and a 320 px CPU shadow buffer. Use at least 512 for the scene's native shadow setting.

The [coupled response](../../stdlib/motion/springs.loft) is a periodic solution. [Saddle fitting](colossal_rhino_deck.loft) maps it onto the moving hide. It does not retain a deformation after the stride stops. [Measurements and limits](../../docs/research/DEFORMABLE_SURFACES.md#mounted-stride-results) cover the actual contact samples and the next test.

## Compare saddle finishes

[Compare the satin and worn leather](review/satin/index.html). Drag the divider over the mounted girths, shoulder or buckle to compare with the previous render. **Compare finishes** puts the two new treatments under the same sun. Scroll down for the four-sample profile, lamp sweep, camera turn, reflection cards and twelve diagnostic views.

[Compare lamp positions 1 and 4](review/satin/index.html#grain) before and after reducing broad variation on the fresh hide. [Try the pad cross-section](review/satin/index.html#pad) to paint travel limits, redistribute the load and compare the full solve with a small lookup table. This separate experiment does not change the mounted geometry.

Read the [cloth research and mounted experiment plan](../../docs/research/DEFORMABLE_SURFACES.md) for the scarf comparison, moving pad, strap contact and simulation cache.

The [interactive optics sketch](review/leather.html) isolates one flat patch. See [math and measurements](../../design_docs/leather.md) for the implementation and its limits. The [previous gallery](review/saddlery/index.html) preserves the original light and saddle controls at `cae58155`.

Render the [six close views](saddle.json), [wind profile](saddle_profile.json) and [strip study](../fibre_study/satin.json) from the repository root on a healthy GPU.

```sh
tools/gpu_lock.sh target/lab/loft-tools run scenes/fired_hearth/saddle.json
tools/gpu_lock.sh target/lab/loft-tools run scenes/fired_hearth/saddle_profile.json
tools/gpu_lock.sh target/lab/loft-tools run scenes/fibre_study/satin.json
```

The [mounted shader](standing_rider_finish.wgsl) estimates diffuse and reflected light near the saddle. It samples six directions at roughly 34, 107 and 335 mm, up to 18 field queries per shaded sample in that region. The central normal and the same six directions estimate how much sky the leather can reflect towards the eye. Each obstruction uses a representative material colour and the existing sun shadow map. The [bench](../fibre_study/study.wgsl) traces one secondary ray per sample. The gallery uses CPU previews of Loft’s compiled shaders. Native Metal cost and appearance remain unverified.

Both finishes use chestnut leather with the same grain, light and lens. Set `wear` to 0.035 and `scuff` to 0.018 for fresh wax. For the dry field finish, use 0.96 and 0.98 respectively. These two live controls leave the donor textures intact. The shot keeps the existing intermediate defaults. Changing `variant` or `seed` rebuilds the material.

The [wooden base](colossal_rhino_deck.loft) has a shorter front and a carved underside. Its flat upper face stays fixed relative to the boots. The pad uses the distance to the moving hide and the clearance under the base. It thins under each strap and gathers at the sides. The keeper, buckle, rivets and punched holes share the same curved coordinates in both lighting passes. The loose edge follows a damped load response. The folds are procedural.

## Reproduce the shot

Start with the [first-rank check](../../tools/loft-verify/first_rank.py). One GPU slot covers the contact tests, a wide view, the pull and release in profile, and the landing at frame 22 through both the shaded and skeleton cameras.

```sh
tools/gpu_lock.sh --gpu-burst --gpu-util 25 --cpu-cores 1 --mem 1 --max-wait 60 \
  uv run --script tools/loft-verify/first_rank.py --review
```

Open `out/fired_hearth/first_rank/review/`. The two profile images differ only in `rein_load`. The landing restores the exact simulation clock and joints from a continuous take. The five WebP files are staged until every render succeeds. This uses the untimed renderer, one sample and 512-pixel shadows. On Apple silicon the current CLI checks the system GPU recovery count before it saves a still. Stop on a recovery and see the [render notes](../../agent_notes/2026-12-21-metal-recoveries.md).

The larger [camera graph](rider.json) uses hardware timing. It saves a wide frame, a broadside view, a three-quarter portrait, six beats of one stride and three light directions in `out/fired_hearth/standing_rider/`.

```sh
tools/gpu_lock.sh target/lab/loft-tools run scenes/fired_hearth/rider.json
```

Hold camera time fixed while changing `pose_t`. The near forefoot plants at 0.79. The rider takes weight at 0.852. Use `--live rein_load=0` to relax his shoulders and `--live rein_load=1` to take up the line. `sand_haze` blends the warm background and moving banks of dust. `print_strength=0` removes the print blend at the same exposure. The light sheet also disables the rim. The rider and the animal share the same camera and shadow geometry.

## See where a rank would meet the animal

[Contact study](contact_study.loft) holds a stock ragdoll standing and queries the animal at 257 stride phases and 121 lateral offsets. The horizontal axis runs from phase 0 to 1. From bottom to top the distance to the right of centre runs from 0 to 3 m. Grid lines mark a quarter stride and 0.5 m. A red cell means a sampled joint centre has entered the surface. Amber marks a possible graze within the joint radius. The blue region is clear at the sampled joints. Feet and sword tip are excluded.

```sh
tools/gpu_lock.sh target/lab/loft render scenes/fired_hearth/contact_study.loft \
  --size 1028x484 --live rank_z=2.85 --out out/fired_hearth/contact.webp
tools/gpu_lock.sh target/lab/loft-tools dump scenes/fired_hearth/contact_study.loft \
  --size 514x242 --live rank_z=2.85 --table Clearance=out/fired_hearth/contact.json
```

Each group of four floats in `Clearance` holds the minimum field value minus node radius, minimum field value, and the two winning node indices. Phase varies fastest. The field approximates distance, so use the first overlap to stage the shot. Subsequent samples assume the soldier stayed in place. No impulse is applied.

## Watch the handoff

[First rank](first_rank.loft) draws the moving bones and collision surfaces. [First rank camera](first_rank_camera.loft) puts the same three bodies under the mounted rhino. The camera and light trace the soldiers from the solver’s node table. The four marching escorts in the portrait are absent here. One character occupies each lane through the whole fall.

Both views use [the same simulation](first_rank_sim.loft). Start at zero and advance consecutive frames. A first render at a late time starts a fresh pose. A jump back or a gap longer than 0.25 s resets the state. In this study the walk lasts one second and holds at the end so the figures can settle. Use the regular clip path on a device with working GPU timestamps.

```sh
tools/gpu_lock.sh target/lab/loft clip scenes/fired_hearth/first_rank_camera.loft \
  --frames 73 --fps 24 --size 832x468 --live samples=1 --out out/fired_hearth/first_rank_camera.mp4
tools/gpu_lock.sh uv run --script tools/loft-verify/first_rank.py --frames 15 17 22
```

The [verification script](../../tools/loft-verify/first_rank.py) reads the GPU tables at 24, 30 and 60 Hz and shifts the foreleg 3 m away in a control. It compares all 73 frames of both views at 24 Hz. With `--frames` it restores the recorded node positions, velocities and body state at the requested zero-based frames. Look in `out/fired_hearth/first_rank/` for paired WebP stills. This path uses ImageMagick to reject blank frames and needs no GPU timing. Omit both `--frames` and `--review` for data checks alone.

Read `reconstructed_first_touch` to see which joint triggered the fall. The script samples the exported capsule motion against the stationary pose at 240 Hz. The GPU keeps only the largest impulse in the frame, reported under `strongest_at_wake`. The end time of that frame is `wake_s`. These events can be separated by several physics steps.

The head, shoulders and clothing are drawn over the skeleton. The four moving capsules approximate the near leg only. The small shields stay attached to the arms and do not yet block contact. See the [take measurements](SHOT_REVIEW.md#what-happened-in-the-take) for what changed on impact.

## Separate portrait controls

The [unmounted camera](colossal_rhino.loft) has a bare deck and four marching figures for scale. The commander keeps his own detailed portrait rig.

| Entry | What to inspect |
| --- | --- |
| [Colossal rhino](colossal_rhino.loft) | The 6.5 m hump, paired horns, load folds and foot plants. The platform anchor lives in [the deck module](colossal_rhino_deck.loft). |
| [Commander](lion_commander.loft) | Face, mane, grip and layered armour in the standing pose |
| [Ranks](lion_ranks.loft) | Individual troop silhouettes and clothing. [Lights](lion_ranks.lights.json) |
| [War beasts and artillery](war_beasts_artillery.loft) | Silhouettes, saddles, timber and cast hardware |
| [Sovereign](porcelain_sovereign.loft) | Ceramic, gold repair seams and smoke. [Lights](porcelain_sovereign.lights.json) |

Run [the portrait graph](portraits.json) from the repository root with `tools/gpu_lock.sh target/lab/loft-tools run scenes/fired_hearth/portraits.json`. It supplies each light table on the relevant step, so the shared empty strokes file can stay neutral. For just the rhino use the following camera.

```sh
tools/gpu_lock.sh target/lab/loft render scenes/fired_hearth/colossal_rhino.loft \
  --time 1.87 --size 1920x1080 --set camera_radius=15.95 --set aim_y=3.64 \
  --set aim_z=1.85 --set camera_height=-2.52 --set key_angle=0.23 \
  --live pose_t=0.70 --live samples=2 --out /tmp/colossal_rhino.png
```

Hold time fixed when changing the stride. Time drives the orbit. `pose_t` from 0 to 1 traverses one 1.94 m step cycle and repeats the leg pose at a new location. A continuous walk needs accumulated root travel. Set `show_scale_infantry=0` to isolate the animal. Set `inspect_mode` to 1 for curvature, 2 for principal direction or 3 for the relief delta. For a material check move `key_angle` to 1.38, then disable the rim with `rim_gain=0`.

The [clash study](../stormwall_clash/main.loft) is the separate crowd and ragdoll example. The five portraits and the mounted camera have no live infantry collisions.
