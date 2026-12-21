# Fired Hearth scene studies

**[Current shot direction · The standing rider](NORTH_STAR.md)**

The commander stands with staggered feet on the low deck. He leans against one loaded rein as the rhino takes weight. Keep the pulling hand and the line visible against the dust. [Plate 07](refs/07_standing_rider_tension.jpg) sets the gesture and light.

Start with the [mounted scene](standing_rider.loft). See the [shot review](SHOT_REVIEW.md) for the current limits, [art bible](ART_BIBLE.md) for the army and [integration notes](../../agent_notes/2026-12-21_branch_consolidation.md) for where the studies came from.

## Reproduce the shot

For a first look, use the same gesture and light as the profile, with a 512-pixel shadow map. This single-frame command uses the untimed renderer. On Apple silicon the current CLI checks the system GPU recovery count before it saves a still. Stop on a recovery and see the [render notes](../../agent_notes/2026-12-21-metal-recoveries.md).

```sh
mkdir -p out/fired_hearth/standing_rider
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 1 --mem 1 \
  target/lab/loft render scenes/fired_hearth/standing_rider.loft \
  --size 576x240 --time 2.92 --set shadow_size=512 \
  --set camera_radius=4.84 --set aim_y=7.416 --set aim_z=0.62 \
  --set camera_height=-0.37 --set aim_x=0.09 --set key_angle=-1.76 \
  --live pose_t=0.855 --live show_scale_infantry=0 --live samples=1 \
  --live rein_load=1 --live sand_haze=1 --live air_density=1.69 \
  --live print_strength=0.86 --live print_exposure=0.56 \
  --out out/fired_hearth/standing_rider/profile_preview.webp
```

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

The [verification script](../../tools/loft-verify/first_rank.py) reads the GPU tables at 24, 30 and 60 Hz and shifts the foreleg 3 m away in a control. It compares all 73 frames of both views at 24 Hz. With `--frames` it restores the recorded node positions, velocities and body state at the requested zero-based frames. Look in `out/fired_hearth/first_rank/` for paired WebP stills. This path uses ImageMagick to reject blank frames and needs no GPU timing. Omit `--frames` for the data checks alone.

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
