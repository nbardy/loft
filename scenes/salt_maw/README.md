# Salt Maw

[Rift · film and comparisons](../../out/sandworm_atlas/saltwind/Rift.html) · [Physical and visual references](RIFT.md) · [Shot settings](rift.json)

[Tide · watch the breach](../../out/sandworm_atlas/tide/Tide.html) · [Frame by frame](../../out/sandworm_atlas/tide/Breakout.html) · [Research trail](../../out/sandworm_atlas/tide/Research.html) · [Contact, granular collapse and lighting](TIDE.md) · [Shot settings](tide.json)

[Drawdown · first contact](../../out/sandworm_atlas/drawdown-master.html) · [The moving dune and cloud](DRAWDOWN.md) · [Shot settings](drawdown.json)

[Cataract · review and concept plates](../../out/sandworm_atlas/cataract.html) · [Solid sand, curled plumes and growth](CATARACT.md) · [Shot settings](cataract.json)

[Undercurrent · motion and sound](../../out/sandworm_atlas/undercurrent.html) · [Sand, optics and branch review](UNDERCURRENT.md) · [Shot settings](undercurrent.json)

[Inward · fangs and the dune](../../out/sandworm_atlas/inward.html) · [Shot notes](INWARD.md) · [Settings](inward.json)

[Raking light · three high-resolution stills](../../out/sandworm_atlas/raking_light.html) · [Lighting and resolution tests](RAKING_LIGHT.md) · [Settings](raking_light.json)

[Afterwind](../../out/sandworm_atlas/afterwind.html) · [Film](../../out/sandworm_atlas/afterwind/Afterwind.mp4) · [Transport and lighting](EDDY.md) · [Shot settings](afterwind.json)

[Unified sand and light transport plan](SAND_TRANSPORT.md) · [Learned pressure solver results](SAND_SOLVERS.md)

[Sirocco](../../out/sandworm_atlas/sirocco.html) · [Close to wide](../../out/sandworm_atlas/sirocco/Crest.mp4) · [Full crossing](../../out/sandworm_atlas/sirocco/Sirocco.mp4) · [Loft settings](sirocco.json)

[Breaker](../../out/sandworm_atlas/breaker.html) · [The cone wake on the worm](../../out/sandworm_atlas/breaker/Breaker.mp4) · [Keel and Breaker](../../out/sandworm_atlas/breaker/both.mp4) · [Loft settings](breaker.json)

[Sand physics literature and matched wake tests](SAND_LITERATURE.md) · [Illustrated review](../../out/sandworm_atlas/sand-research.html) · [Isolated cone](../../out/sandworm_atlas/wind.html)

[Keel](../../out/sandworm_atlas/keel.html) · [Held head and bank-driven twist](../../out/sandworm_atlas/keel/Keel.mp4) · [Side by side with Slipstream](../../out/sandworm_atlas/keel/both.mp4)

[Slipstream](../../out/sandworm_atlas/slipstream.html) · [One uninterrupted pass](../../out/sandworm_atlas/glide/Slipstream.mp4) · [Matched spiral studies](../../out/sandworm_atlas/glide/paired.mp4)

[Undertow in Oasis](../../out/sandworm_atlas/undertow.html) · [Uncut entry](../../out/sandworm_atlas/undertow/wide.mp4) · [Render notes](../../tools/loft-verify/salt_maw/CROSSING.md#undertow)

[The Crossing](../../out/sandworm_atlas/flight.html) · [Film and LUTs in one file](../../out/sandworm_atlas/Fossil-Flight.html) · [Study wall](../../out/sandworm_atlas/flight-studies.html) · [Eight camera moves](crossing.json) · [Render notes](../../tools/loft-verify/salt_maw/CROSSING.md)

[Early and current portraits](../../out/sandworm_atlas/gallery.html) · [Portable HTML](../../out/sandworm_atlas/Salt-Maw.html) · [Art direction](NORTH_STAR.md) · [Study notes](RESEARCH.md) · [Results](../../out/sandworm_atlas/trail.html)

Three tongues around a dark throat. Keep the recessed rows of enamel quiet. Save the brightest light for the sky at the horizon and the wet edge of the high tongue.

## Render in Loft

Use the repository root and the local Loft tools. On this Mac run GPU work through the project lock.

```sh
s=scenes/salt_maw
target/lab/loft check --offline "$s/story.loft"
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 1 \
  target/lab/loft render "$s/story.loft" --time 3.924 --size 967x995 --out out/maw.webp
```

Time zero is the dune before it opens. The frame at 3.924 seconds holds the high tongue against the sky. At 7.42 seconds the lip presses on the bank. At 8.924 seconds the sand runs down the throat.

## Compare the studies

Open [Twelve bodies](../../out/sandworm_atlas/screw.html) to change the relief across the entire cast. [The earlier 768 frames](../../out/sandworm_atlas/sheets.html) keep the silhouette, flesh, camera and spray comparisons. Each frame saves a native `loft-tools run` graph. Rendering stays in [story.loft](story.loft) and its WGSL modules. The offline editions need no server.

Make a new row in [screwwide.json](screwwide.json) under `axes.body`. The first line lists the live Loft keys. Each following line is a name and the values in that order. A column can vary a different group of settings. The tool rejects a shared axis key or a missing reset value. [bodywide.json](bodywide.json) and [flowwide.json](flowwide.json) use the same layout. Expand a sheet to its native graph with `--plan-only`, or run one warm local server for a batch.

```sh
export PATH="$PWD/target/lab:$PATH"
v=tools/loft-verify/salt_maw
s=scenes/salt_maw
d=out/sandworm_atlas
mkdir -p "$d/screwwide"
cp "$s/screwwide.json" "$d/screwwide/"
for group in profile finish bite
do
  tools/gpu_lock.sh --gpu-burst --gpu-util 27 --cpu-cores 1 --max-minutes 5 "Compare the twelve bodies" \
    uv run --no-project "$v/sweep.py" "$s/screwwide.json" "$group"
done
tools/gpu_lock.sh --gpu-burst --gpu-util 12 --cpu-cores 1 \
  uv run --no-project "$v/turns.py" "$d/screwwide"
uv run --no-project "$v/sheets.py" "$d" "$v/twelve.json"
```

To keep both portrait boards warm, pass `profile finish` as two names in a single invocation. The server takes one POST per sheet, retains the compiled scene at each size and closes after the batch. `screw.pitch_m` is the distance between lands. `screw.starts` is a signed integer. Their product is ideal feed in metres per turn. `screw.height_m` controls the relief, `screw.rake` the front slope, `screw.cuts` the interruptions and `screw.twin` the second raised edge. Set `screw.engage=1` on the dive to couple spin and digging. With this clutch engaged a smooth shaft cannot advance. `screw.rpm` is a speed limit. `screw.grip` sets the fraction available before wear and packing losses. See [the contact model](reaction.wgsl) and [power transfer](../../stdlib/physics/screw_feed.wgsl).

### Early views

```sh
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 1 --max-minutes 5 "Study the rising jaw" \
  target/lab/loft-tools run scenes/salt_maw/studies.json
```

Open [the Loft report](../../out/sandworm_atlas/loft/trail.html). The first grid changes width across the row and taper down the column. The second moves the light inside the pad. The last shows twelve moments of the breach on a fixed camera. The entire shot list is in [studies.json](studies.json).

The graph keeps the last live settings between shots of the same size. A new comparison resets every control changed by the previous grid. Otherwise the last wide jaw carries into every lighting comparison.

Two more shot lists run with the same command. Substitute [movement.json](movement.json) for [four views of the action](../../out/sandworm_atlas/movement/trail.html), or [membrane.json](membrane.json) for [the light passing through the lip](../../out/sandworm_atlas/membrane/trail.html).

In the movement study the bank camera moves into the throat for the third sheet. Keep the feeding and pressure settings from the second sheet. For the dive the camera returns to the bank and the feeding stops.

[clearance.json](clearance.json) returns to the [wide cameras](../../out/sandworm_atlas/clearance/trail.html). The second sheet frames both halves of the dive. The third keeps the camera so low that the foreground starts to hide the impact.

For the light study, compare the same portrait with the wet cover absent and present. In the large grid, coverage increases to the right and thickness increases down the page. In the detail sheet, read each row as a separate question about coverage, thickness, position of the red pad or width and strength of the ridge. The grouped live controls are `membrane.coverage` and `membrane.thickness_mm`.

For the four approved prints run [looks.json](looks.json). These settings affect the whole exposed image. Keep exposure at zero and strength at one. Camera uses stock 13, Silver 5, Azurite 11 and Umber 12. [Four prints](../../out/sandworm_atlas/Four-Prints.zip) includes the original portraits and the four cubes for another editor. [Under the arch](underlap.json) compares two paths through the material. [The hinge](stance.json) checks the little hook as all three tongues open.

Run [resistance.json](resistance.json) to see the original timed descent, a stopped jaw and a working bore on the same clock. Set `drive.power_mw` to zero to test the support, change `drive.packing` for the bearing strength, or set `drive.archive` to one to recover the timed descent. At 10 seconds the first two cases should disagree visibly.

Open [Dust in motion](../../out/sandworm_atlas/wind.html). Run [spindrift.json](spindrift.json) for the four views of the test cone. [tumult.json](tumult.json) holds the desert camera still for a comparison on the body. In both scenes set `wake.model` to 1 for strands, 2 for rolling sheets, 3 for staggered pockets or 4 for their combination. Zero preserves the earlier drifting noise. In the tunnel set `wake.speed` to zero and vary `spin_rad_s` to see a frozen plume from different sides.

## Source

| Scene | What to change |
| --- | --- |
| [story.loft](story.loft) | The whole performance, including the sand, lighting and print. |
| [cone.loft](cone.loft) | The volume around a bronze test body. |
| [contact.loft](contact.loft) | Independent 120 Hz contact and excavation study. [turns.py](../../tools/loft-verify/salt_maw/turns.py) supplies seven live vectors for the coupled dive. A three-row input still runs the unthreaded cutter. |
| [main.loft](main.loft) | The clay study. Adjust reach, jaw and roll to compare three-quarter silhouettes. |
| [studio.loft](studio.loft) | Isolate Continuum tissue on a curved sample under studio light. |
| [bed.loft](bed.loft) | Study the two openings, wind and returning grains on their own. |
| [response.loft](response.loft) | Measure the sound of the cavity. |

The [earlier study archive](../../tools/loft-verify/salt_maw/README.md) contains independent measurements, batch recipes and the publisher for the offline HTML collection. Rendering these scenes needs only Loft.
