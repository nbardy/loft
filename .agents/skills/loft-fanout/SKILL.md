---
name: loft-fanout
description: Design, render and critique large families of Loft visual studies from one parameterized scene. Use for fanning out ideas, batches of form, material, light or motion variants, warm-server contact sheets, toggleable galleries, and replaying a chosen tile as a shot.
---

# Fan out a Loft study

“The bottom one in that orange light” should resolve to a named design, a saved Loft render and a repeatable instant. Fan out the inputs to one scene. Keep the successful accident reproducible.

## Design the board before the controls

1. Write down the qualities worth protecting, one thing worth risking and where the difference will be visible. Save the current best with its scene revision, camera, seed, time and grade. Carry an older favorite forward as a control. A better simulation can lose the quality that made the picture work.
2. **Make the rows different ideas.** Give each a short name and a recognizable silhouette, material response or motion. A row can coordinate many controls. Spend some rows on opposing solutions and one on a strange but plausible idea. If a row needs its label to look different at thumbnail size, push it farther or give the space to another idea.
3. **Make the columns repeatable tests.** Apply the same change to every row. Include a control, broad brackets and a revealing stress case. Keep the row order on later boards. A column that changes lens, sun and grade together tests a complete look. To learn which change helped, separate them on the next board.
4. Cross only the axes that answer a question. For example, test body × relief, carry the same bodies into body × light, then body × drive at contact. A shared row connects all three boards. This gives 12 × 8 × 3 = 288 readable pictures. A full cross would cost 6,144 and obscure what changed.
5. Give every tile a stable address like `profile-L5`. Keep letters for rows and numbers for columns. Save the board revision too. When continuing, retain the old addresses and give a new cut its own directory.

## Author once

Keep geometry, materials, lighting, dynamics and image formation in one Loft scene and its imported modules. Expose mechanisms as switches and their character as bounded parameters. In Salt Maw the ridge height, handedness, pitch and wear shape the skin. A separate clutch lets us compare the same silhouette with and without torque. Make zero recover the earlier result where that has a clear meaning. Let a short loop expand choices and collect evidence. A new variant should usually be a row of data. The host only needs to assemble the board, send requests and check results.

- Use `live` for actual runtime uniforms. Pin the **union of every live key the batch touches** in the baseline of every request, even keys unused on this board. Pin camera, time, action, seed, exposure and grade unless they are an axis. Use flat names such as `screw.height_m`. A warm session can leave the last wide jaw in the next lighting test. Omitting a control retains its last value.
- Use `set` when build rows, bounds, certificates or compile-time values must change. Group these by build. A native `sheet` accepts per-view `set`. The compact plan below handles live values and time only. Treat uploaded tables, cached simulations and temporal history separately. Include all physical inputs in invalidation, and check a seek against a fresh run.
- Use native `args.sweep` for one or two scalar ranges. Read `metrics.cells[].params` to identify results. Use `args.sheet` and explicit `cols` for named bundles, art-directed order or different times. Each cell carries `label`, `t` and overrides. The label belongs to the manifest, so keep it visible in the reader.
- For new controls, check extreme, neutral, opposite extreme, then repeat neutral. If the extremes match, check binding names, branches, clamping and warnings before spending a large batch. If the neutrals differ unexpectedly, find the leaked state. Once verified, expand the full study.

## Run a bounded batch

Start in the Loft checkout. [Studies](../../../docs/STUDIES.md) covers native graphs. [The named-axis expander](../../../tools/loft-verify/salt_maw/sweep.py) already does the nested loop. Its CLI targets Salt Maw. The three functions imported below also work for other scenes. Use a fresh output directory for each revision. Here is a six-view `plan.json` to adapt.

```json
{
  "scene": "scenes/salt_maw/story.loft",
  "out_dir": "out/studies/shoulder-01",
  "live": {"shoulder":1.018, "screw.height_m":0, "sun":0.528, "seed":19, "action":1,
           "yaw":-0.068, "height":64.816, "focal_mm":47.42, "exposure":0, "stock":12},
  "axes": {
    "body": [["shoulder","screw.height_m"], ["Original",1.018,0], ["Lean",0.84,0.58], ["Armoured",1.22,1.32]],
    "light": [["sun"], ["Original",0.528], ["Cross",1.21]]
  },
  "sheets": {
    "profile": {"size":"472x486","t":3.924,"rows":"body","cols":"light","title":"Does the ridge survive crosslight?"}
  }
}
```

The first array names keys. Each following array gives a label and the matching values. Rows and columns must own disjoint keys. A `t` axis sets scene time in seconds. The expander uses single letters, so split after 26 rows. Reuse either axis across sheets. Per-sheet `live` can override the baseline.

For a new collection, save this as `batch.py` beside the plan. For existing Salt Maw plans, use [their CLI](../../../scenes/salt_maw/README.md#compare-the-studies) directly. It emits native graphs even without a GPU. In render mode, the same arguments go to one local `loft-tools serve` process, one POST per board. Keep the graphs and reports beside the WebPs.

```python
import json, sys
from pathlib import Path
from sweep import plates, post, warm

file, mode, *names = sys.argv[1:]
if mode not in ('plan', 'render'):
    raise SystemExit('batch.py PLAN.json plan|render [SHEET ...]')
plan = json.loads(Path(file).read_text())
scene = plan["scene"]
out = Path(plan["out_dir"])
out.mkdir(parents=True, exist_ok=True)
jobs = list(plates(plan, names))

def save(name, data):
    (out / name).write_text(json.dumps(data, indent=2) + "\n")

save("plan.json", plan)
for name, args in jobs:
    step = dict(id=name, tool="render", gate=True, args=args)
    save(name + ".json", dict(scene=scene, out_dir=str(out), steps=[step]))

if mode == "render":
    with warm(out, scene, jobs[0][1]["size"]) as port:
        for name, args in jobs:
            report = post(port, "/render", args)
            save(name + ".report.json", report)
            m = report.get("metrics", {})
            w, h = map(int, args["size"].split("x"))
            c = args["cols"]
            labels = [v["label"] for v in args["sheet"]]
            if (report.get("status") != "ok" or m.get("warnings") != []
                or m.get("grid") != [len(labels)//c, c]
                or m["size"] != [w*c, h*(len(labels)//c)]
                or [v["label"] for v in m["views"]] != labels):
                raise RuntimeError(f"Inspect {name}.report.json before continuing")
```

For the pilot, expect three rows by two columns, 944 × 1458. The lean shoulder in crosslight is B2. From the checkout root, with the plan and adapter there, run the planning pass first.

```sh
export PATH="$PWD/target/lab:$PATH"
export PYTHONPATH="$PWD/tools/loft-verify/salt_maw"
uv run --no-project python batch.py plan.json plan
tools/gpu_lock.sh --gpu-burst --gpu-util 30 --cpu-cores 1 --max-minutes 5 "Matched Loft studies" \
  uv run --no-project python batch.py plan.json render profile
```

Append several sheet names to share the warm session. Omit names for all. Group by scene, build, render mode and size. Restart or reload after source edits. Reserve the GPU for the batch and release it for critique. Fit the reservation to the job. Split long runs at sheet boundaries and resume only missing or failed sheets on unchanged sources. The local server counts idle time from request arrival. Budget both the HTTP and idle timeouts for the longest sheet, and close the server explicitly. The helper handles shutdown. For a single saved graph use `tools/gpu_lock.sh target/lab/loft-tools run GRAPH.json`.

## Read the actual pictures

- Predict `rows × cols` views and a `cols × tile_width` by `rows × tile_height` canvas. An 8 × 8 of 512 × 288 is 4096 × 2304. Twelve rows of eight 472 × 486 portraits make 3776 × 5832, about 84 MiB for the raw RGBA canvas alone. Verify the image decodes, dimensions, labels, counts, warnings and source revision. In shared runs use timing for scheduling only.
- First squint at the whole board. Read the silhouette, masses of light and dark, spacing and negative space. Then inspect a few full-size crops at the **same location and scale**. Look across a row to see which test reveals the form. Look down a column to see which designs benefit. If a whole column fails, investigate the common condition first.
- **Choose both a design and a shot.** A strong row survives several conditions. A single extraordinary cell can owe everything to a particular interaction. Ribbon made the rotation easy to read. The artist singled out Fossil × Sunward. In that cell the red throat glows above a nearly black belly. Keep the exact pairing, even if another row would win on average.
- Keep a strong read, an interesting departure and a useful failure. Record the address, what changed, where it shows, what it cost and what to test next. “G6 tears the spray free of the jaw but loses the right tip in glare” proposes a better follow-up than a score alone. Measure a specific concern such as clipped highlights, silhouette clearance, penetration or strain. For physics, probe the same controls and times via `/table` and `/dump`. A beautiful still cannot establish a sound contact model.
- Build the next board around the pick. Hold its strongest quality fixed, isolate the suspected cause of a weakness, and include a view or phase you did not tune. For motion, cross designs with equivalent beats such as approach, first contact, peak load and release. Also compare wall-clock time if speed itself matters. Stop when the comparison answers the question and the chosen result holds at delivery scale.

## Make selection lead straight to a shot

Give the reader the whole board, a large selected cell, row and column switches, an instant baseline comparison and the changed settings. Let one switch like “Sunward” show the same look across the **entire cast**. Keep a direct link to each cell and compare to row A under the same light or column 1 on the same body. A local HTML reader can index one WebP per board with CSS. Crop by background position and keep each tile at its original aspect ratio. See [the sheet reader](../../../tools/loft-verify/salt_maw/sheets.py) for crops, portable copies and downloadable presets. A native `trail` step suffices for simple reviews. Show earlier work alongside current results and label stills and films separately.

Export a **standalone one-frame graph** for each pick. Merge the pinned base with the cell's live values, carry its time and size, and preserve any build overrides, crop, pass settings, uploaded data and source revision. The report alone lacks the full inputs. For the live-only starter, run this from the checkout. Use `B2` for the pilot. Substitute the matching graph path and address for a larger study.

```python
import json
from pathlib import Path

path, code = Path("out/studies/shoulder-01/profile.json"), "B2"
graph = json.loads(path.read_text())
args = graph["steps"][0]["args"]
view = next(v for v in args["sheet"] if v["label"].split()[0] == code)
key = f"{path.stem}-{code}"
frame = dict(out=key+".webp", size=args["size"], t=view["t"],
             live=args["live"] | view["live"])
pick = dict(scene=graph["scene"], out_dir=str(path.parent / "picks"),
            steps=[dict(id=key, tool="render", gate=True, args=frame)])
(path.parent / (key+".json")).write_text(json.dumps(pick, indent=2)+"\n")
```

Render the exported graph and compare the result with its tile before changing anything.

In the original study [Fossil × Sunward](../../../scenes/salt_maw/screwwide.json) is `profile-L5`, row 12, column 5. In row-major order that is index `(12-1)*8+(5-1) = 92`. Saving only the row would lose the light. Among its settings are `screw.starts=-3`, `screw.height_m=1.32`, `sun=1.21`, `stock=12` and scene time 3.924 s.

To animate a pick, first render **that exact shot**. Use `start = chosen_time - frame_index / fps` with a zero-based index. With `loft-tools clip` at 24 fps, starting at 0.590666667 s puts the selected pose at frame 80, 3.333 s into the clip. Preserve aspect ratio, lens, light, motion settings and seed. Check frames on both sides of the chosen instant, contact, recovery and the full-speed clip. Keep separate frame directories for different presets. Changing a simulation or camera creates a new take.
