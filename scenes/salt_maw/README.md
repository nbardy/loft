# Salt Maw

[Art direction](NORTH_STAR.md) · [Observations](RESEARCH.md)

From the repository root, use the lab binaries for this revision. The exposure stack needs persistent targets and the render server’s raw table endpoint. An old server can reject a graph accepted by a newer CLI.

```sh
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-tools --fast
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-cli --fast
target/lab/loft check scenes/salt_maw/story.loft
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 target/lab/loft render scenes/salt_maw/story.loft --size 1280x1440 --out out/salt-maw.webp
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 target/lab/loft render scenes/salt_maw/story.loft --live action=1 --t 2.6 --size 1600x900 --out out/vent.webp
```

## Where to look

* `story.loft` is the complete render graph. `main.loft` preserves the lighter clay rig for rapid sculpting. `studio.loft` isolates the materials under neutral cards.
* `stdlib/motion/burrow.wgsl` transports the spine frame. `score.wgsl` scores this animal's 13-second take. `anatomy.wgsl` sweeps a turned-back shell and 144 low enamel plates. The same mesh drives shadow and camera.
* `stdlib/materials/continuum_tissue.loft` bakes the two physical donors. The shader takes a rest chart, footprint and tangent. `shade.wgsl` decides which tissue is exposed. `studio.wgsl` traces the slab and sphere. The shot uses rasterized shadows, GGX and an art-directed approximation to warm return and transmission.
* `stdlib/physics/sand_bed.loft` schedules a pair of independently forced beds. `sand_sample.wgsl` samples the history and evaluates gravity. `terrain.wgsl` and `grains.wgsl` share the surface. `air.wgsl` integrates a wind-blown veil up to the current depth.
* `palette.mjs` defines six colour transforms. Each maps display RGB to display RGB. The scene samples the 33³ table after exposure and compression. The exported cubes reproduce that stage at full strength. The shot also applies local red retention, grain and optional hatching separately.

## Controls

| Group | Live parameters |
| --- | --- |
| Spine | `travel` in metres, `lean` and `crown` as tangent angles from vertical, `pitch` into camera space |
| Mouth | `roll` around the axis, `reach` in metres, `bias` between valves, `notch` for the cleft, `jaw` for aperture, `teeth` for lift |
| Mantle | `shoulder`, `spacing` in metres, `weathering`, `curl`, `relief`, `pulse` |
| Camera | `yaw` and `elevation` in radians, `height` at focus in metres, `pan` and `rise` in frame heights, `closeup=1` tracks the jaw |
| Stage | `action=1` follows time, `sand=0` removes the bed, `dust` scales density, `ejecta` scales the grain splats |
| Light | `sun` and `altitude` in radians, `amber` for transmitted red, `wet` and `detail` for the finish |
| Plate | `stock=0..5` Kiln, Saffron, Salt, Carmine, Night, Silver. `strength`, `exposure` in stops, `grain`, `edition=0..2` continuous, cut, monochrome |
| Channels | 0 beauty, 1 clay, 2 pigment, 3 normal, 4 roughness, 5 sun visibility, 6 lining/lip/teeth, 7 cavity |

## Rebuild the studies

The runner uses Node built-ins, Loft's local render server, ImageMagick, cwebp and FFmpeg with SVT-AV1. The board typography uses the Mac's Avenir, Baskerville and Menlo faces. Set OUT to a fresh output path to keep previous experiments. All GPU batches below are shared, with no timing comparison.

```sh
export PATH="$PWD/target/lab:$PATH"
export OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
node "$s/palette.mjs"
node "$s/check_luts.mjs"
node "$s/experiments.mjs"
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Mouth and material sheets" node "$s/render.mjs" clay
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Pose and light studies" node "$s/render.mjs" poses second relight motion2 cuts swallow
node "$s/audit.mjs"
agent-build --light --cpu-cores 2 bash "$s/boards.sh"
```

The manifest in each folder records time, all live values and pixel dimensions. Set RESUME=1 only for an interrupted batch with identical sources. Set REPRINT=1 to remount existing plates. Historical studies describe their own revision. Replaying older poses through the latest sculpt shows the changes at matched settings.
