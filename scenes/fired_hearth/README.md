# Fired Hearth scene studies

**[Current shot direction · The standing rider](NORTH_STAR.md)**

The commander stands with staggered feet on the low deck. He leans against one loaded rein as the rhino takes weight. Keep the pulling hand and the line visible against the dust. [Plate 07](refs/07_standing_rider_tension.jpg) sets the gesture and light.

The [art bible](ART_BIBLE.md) describes the intended army. The five study cameras below render separate subjects. The rhino has a bare standing platform, a harness and four figures for scale. The commander still has his own portrait rig.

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

The [clash study](../stormwall_clash/main.loft) is the separate crowd and ragdoll example. None of the five portraits simulates infantry contact.
