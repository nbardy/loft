# The Crossing

[Screening room](../../../out/sandworm_atlas/flight.html) · [Film](../../../out/sandworm_atlas/flight/The-Crossing.mp4) · [Cut](../../../scenes/salt_maw/crossing.json) · [Camera and print tests](../../../out/sandworm_atlas/flight-studies.html)

The film follows Fossil L5. `action=5` gives it a 26-second event in [story.loft](../../../scenes/salt_maw/story.loft). The edit keeps 462 frames at 24 fps. [crossing.json](../../../scenes/salt_maw/crossing.json) records every in and out point, frame count, shutter angle, lens position and print setting. Every out point is exclusive. Frame centres land half a frame into each interval.

## Undertow

[Watch the Oasis print](../../../out/sandworm_atlas/undertow.html) · [Continuous entry](../../../out/sandworm_atlas/undertow/wide.mp4) · [Render plan](../../../scenes/salt_maw/undertow.json)

The old spring returned part of the initial dent while the motor came up to speed. The head moved backwards. For the new take, the drag time is 0.95 seconds. Integrating the incoming speed times exponential decay gives 17.34 m of passive carry in one second at this angle. The driven stroke adds to that distance independently. This is a reduced model of entry. The drive ledger accounts for motor work only. A locked drive still coasts. Set `jump.drag_s` to zero for the original spring. The new check measures the actual leading station at 12 Hz so a backwards slide fails even when the drive reports a positive stroke.

Above 1.5, `palate` raises paired banks of muscle on the inside of each valve. The same coordinates control transmitted colour and wet highlights. The new print uses Oasis at full strength.

Use the settings below from the repository root with the atlas and the impulse responses in place. Each batch skips complete frames. Keep the two output paths separate from the original film.

```sh
export PATH="$PWD/target/lab:$PATH" OUT="$PWD/out/sandworm_atlas"
v=tools/loft-verify/salt_maw
s=scenes/salt_maw
d="$OUT/undertow"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --script "$v/crossing.py" "$s/undertow.json" "$d/meter"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/undertow_entry.json" "$OUT/tmp/entry"
agent-build --light --cpu-cores 2 ffmpeg -v error -threads 1 -framerate 24 -i "$OUT/tmp/entry/wide-%04d.png" -filter_threads 1 -pix_fmt yuv420p10le -c:v libsvtav1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -movflags +faststart "$d/wide.mp4"
magick -limit thread 1 "$OUT/tmp/entry/wide-0021.png" -quality 95 "$d/wide-poster.webp"
for shot in ridge crown span impact screw plates sluice return
do
  tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/undertow.json" "$OUT/tmp/oasis" "$shot" || break
done
agent-build --light --cpu-cores 1 uv run --offline --script "$v/crossing_sound.py" "$s/undertow.json" "$d/meter" "$d"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$OUT/tmp/oasis" "$d"
agent-build --light --cpu-cores 1 uv run --offline --no-project python "$v/flight.py" "$OUT" --undertow
```

## Make a shot

Run from the Loft root with the existing lab binaries. Use a fresh folder for each changed plan or scene revision. The warm server remembers overrides. Each camera in the plan restates the entire set of controls it can change. The rail translates the world mark in metres, changes the orbit angle in radians and moves the lens by changing the height of the frame. Each shutter sample evaluates its own rail and surface.

```sh
export PATH="$PWD/target/lab:$PATH"
export OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
v=tools/loft-verify/salt_maw
negative="$OUT/tmp/crossing"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/crossing.json" "$negative" crown --check --luts
```

With `--check` the renderer exposes five frames per shot at production settings. With no name it visits every shot. With `--first` and `--count` it renders a window within the named shot. Existing complete frames are skipped. Keep one GPU reservation per shot on a shared machine. A partial exposure starts again at its first tap. `--luts` writes the red-fastest, 10-bit table that Loft samples into four 33³ .cube files.

```sh
for shot in ridge crown span impact screw plates sluice return
do
  tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/crossing.json" "$negative" "$shot" || break
done
```

## Inspect the motion

[forge.json](../../../scenes/salt_maw/forge.json) tests all 26 seconds from one camera. It shares the film's physical inputs. The 14 comparisons use the GPU tables of that same graph. In particular a stopped or reversed auger should leave the bank indented, with zero *powered* travel. The contact energy, delay before engagement and paid motion are separate quantities. `drive.twist` controls the torsional response of the exposed length. Set it to zero to keep identical rigid rotation all along the free span.

```sh
tools/gpu_lock.sh --gpu-util 43 --cpu-cores 1 loft-tools run "$s/crossing_wide.json"
tools/gpu_lock.sh --gpu-util 36 --cpu-cores 1 uv run --offline --script "$v/crossing.py" "$s/forge.json" "$OUT/spillway/meter07"
tools/gpu_lock.sh --gpu-util 40 --cpu-cores 1 uv run --offline --no-project python "$v/sweep.py" "$s/equinox.json" prints wind
tools/gpu_lock.sh --gpu-util 40 --cpu-cores 1 uv run --offline --no-project python "$v/sweep.py" "$s/resistance.json" torque
```

[RESEARCH.md](../../../scenes/salt_maw/RESEARCH.md) records the earlier geometries. The archive includes earlier revisions. In particular the `cinema` sheets use the lens pass before terrain and recoil changed. A preset loaded on a newer surface preserves the controls and may yield a different image.

## Sound and negative

The stereo score reads the edit clock and the measured screw angle, torque, aperture, and launch and landing rates. It uses the archive's `acoustics/{seed,breach,release,sky,dive}.{json,bin}` responses for the throat colour. Those recordings are from related jaw poses. The valley reflections are simulated as delayed, filtered returns. The render has two short time elisions and a slower apex. The silent wide film plays the physical clock straight through.

```sh
agent-build --light --cpu-cores 1 uv run --offline --script "$v/crossing_sound.py" "$s/crossing.json" "$OUT/spillway/meter07" "$OUT/flight"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$negative" "$OUT/flight"
```

The wide plan writes its intermediate movie and PNG sequence to `tmp/flight`. Encode the screening copy of this take from the PNGs.

```sh
agent-build --light --cpu-cores 2 ffmpeg -v error -threads 1 -framerate 24 -i "$OUT/tmp/flight/wide/frame_%04d.png" -filter_threads 1 -pix_fmt yuv420p -c:v libsvtav1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -movflags +faststart "$OUT/flight/wide.mp4"
```

The screening copy uses 10-bit AV1 with stereo AAC. Individual Loft frames are 8-bit RGBA after colour development. The encoder assembles them by hard link, checks the order, verifies the track lengths, decodes both streams and pulls the start, centre and exit of every shot into a [continuity sheet](../../../out/sandworm_atlas/flight/continuity.webp). The original RGBA frames are also available in [flight/frames](../../../out/sandworm_atlas/flight/frames/).

## Rebuild the review pages

The pages expect the existing atlas, including the archive boards, the earlier LUTs, the wide study and the two selected stills. `flight.py` builds a linked page and a standalone page with the videos, grade comparisons, settings and measurements embedded. The captions and readouts read saved measurements only.

```sh
uv run --offline --no-project python "$v/sheets.py" "$OUT" "$v/landing.json"
agent-build --light --cpu-cores 1 uv run --offline --no-project python "$v/flight.py" "$OUT"
```
