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

## Slipstream

[Screening room](../../../out/sandworm_atlas/slipstream.html) · [Wide camera](../../../scenes/salt_maw/slipstream.json) · [Two leads](../../../scenes/salt_maw/valves.json)

Take 6 prescribes constant arc speed. The centre travels 2.10 m per simulation step and 1.05 m per film frame. The original left-handed lead is −14.4 m per turn, so the shaft rotates −26.25 degrees per film frame. The 10.5 m pitch comparison at the same speed gives −12 degrees per frame. Start count and pitch set the angle directly. The motor limits in the previous takes have no role here. Each point along the 192 m trunk follows the same path with a delay given by its distance behind the head divided by speed. Its spine spans 208 m including the extra 16 m for the open jaw.

The trajectory has a parabolic shape and constant speed along it. It is an authored motion with one-way sand response. The head station and roll columns in fossil.csv describe the pose. The motor columns remain zero. Use the values under min_mps, max_mps and rpm in checks.json to check speed. The verification also measures chord speeds across all 321 spine nodes and rejects any reversal, drift from the lead or excessive jaw displacement.

```sh
export PATH="$PWD/target/lab:$PATH" OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
v=tools/loft-verify/salt_maw
d="$OUT/glide"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --script "$v/crossing.py" "$s/slipstream.json" "$d/meter"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/slipstream.json" "$OUT/tmp/glide2"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/valves.json" "$OUT/tmp/glide4"
agent-build --light --cpu-cores 2 uv run --offline --script "$v/crossing_sound.py" "$s/slipstream.json" "$d/meter" "$d"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$OUT/tmp/glide2" "$d"
cp "$v/slipstream.html" "$OUT/"
agent-build --light --cpu-cores 2 bash -ec '
cd "$OUT"
export MAGICK_THREAD_LIMIT=1
magick montage tmp/glide4/{fossil,ribbon}-0052.png -tile 2x1 -geometry +0+0 -quality 95 glide/paired.webp
ffmpeg -v error -y -threads 1 -framerate 24 -i tmp/glide4/fossil-%04d.png -threads 1 -framerate 24 -i tmp/glide4/ribbon-%04d.png -filter_complex_threads 1 -filter_complex "[0:v][1:v]hstack=inputs=2[film]" -map "[film]" -pix_fmt yuv420p10le -c:v libsvtav1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -g 1 -movflags +faststart glide/paired.mp4 >checks/glide-pair.log 2>&1
ffmpeg -v error -threads 1 -xerror -i glide/paired.mp4 -f null -
ffprobe -v error -show_entries stream=duration,nb_frames glide/paired.mp4
magick tmp/glide2/cross-0054.png -quality 95 glide/breach.webp
magick montage tmp/glide2/cross-0{028,048,089,119,133,183,252,302}.png -tile 4x2 -geometry 590x+1+1 -background "#110f15" -quality 95 glide/flow.webp'
```

The three-camera contact sheet at glide/mouth.webp is an archived study.

## Keel

Take 7 uses the Slipstream camera and timing. The jaw holds a fixed bank angle of 0.35 rad. Each station follows its own local turn through the two banks. A cubic ramp over 42 m, scaled to 28 m, has a peak derivative of one. At 25.2 m/s with three starts and 63 m pitch, the peak is 8 rpm and the change is 53.33° per bank. The collar attenuates the roll between 62 and 16 m behind the jaw. In checks.json, rpm is the signed peak measured from the sampled spine for this take. The CSV roll column still tracks the head.

The material chart drives launch impulses. Flight packets carry the integer mass through drag, gravity and deposition. Lateral scatter happens before solving the landing. Four optical fragments travel in balanced pairs around each resolved clod. They do not add mass or solve mutual collisions. The 1.15 m pre-lift and soft limit on bed height are display choices. The body follows the supplied path, with no feedback from the bed into the spine.

Start with the raw Slipstream frames in tmp/glide2 for the matched cut.

```sh
export PATH="$PWD/target/lab:$PATH" OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
v=tools/loft-verify/salt_maw
d="$OUT/keel"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --script "$v/crossing.py" "$s/keel.json" "$d/meter"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/keel.json" "$OUT/tmp/keel"
agent-build --light --cpu-cores 2 uv run --offline --script "$v/crossing_sound.py" "$s/keel.json" "$d/meter" "$d"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$OUT/tmp/keel" "$d"
cp "$v/keel.html" "$OUT/"
agent-build --light --cpu-cores 2 bash -ec 'cd "$OUT"
export MAGICK_THREAD_LIMIT=1
magick tmp/keel/cross-0062.png -quality 95 keel/breach.webp
magick montage tmp/{glide2,keel}/cross-0054.png -tile 2x1 -geometry 960x+0+0 -quality 95 keel/both.webp
magick montage tmp/keel/cross-0{032,044,054,075,119,135,151,173}.png -tile 4x2 -geometry 570x+1+1 -background "#110f15" -quality 95 keel/sand.webp
ffmpeg -v error -y -threads 1 -framerate 24 -i tmp/glide2/cross-%04d.png -threads 1 -framerate 24 -i tmp/keel/cross-%04d.png -filter_complex_threads 1 -filter_complex "[0:v][1:v]hstack=inputs=2,scale=1920:480:out_color_matrix=bt709[film]" -map "[film]" -frames:v 336 -pix_fmt yuv420p10le -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -g 1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -movflags +faststart keel/both.mp4 >checks/keel-pair.log 2>&1
ffmpeg -v error -threads 1 -xerror -i keel/both.mp4 -f null -
ffprobe -v error -show_entries stream=duration,nb_frames keel/both.mp4'
```

Local render record for story.loft with keel.json and its cross lens on Apple M4, shared GPU allocation 48%, one CPU core. The 336 frame requests at 1280 × 640 reported p95 520.09 ms under shared load. No timing comparison was made.

## Breaker

[Film and comparisons](../../../out/sandworm_atlas/breaker.html) · [Loft preset](../../../scenes/salt_maw/breaker.json)

The initial 21 exposures compared the rolling rim, combined field and curved strands with curl and shear. The archived sheet lives in breaker/study.webp. It predates the low impact roll. The middle column held detail against the dark trunk. The final shot uses model 4 from the bronze cone, with an additional sheet at the receiving bank.

The grain packets are unchanged. The added fine dust uses an analytic volume evaluated at the current time. The pose and distance along the plume give a release age. Elapsed time since first impact controls the receiving sheet. The last station leaving the opening determines when its supply ends. Each bank can continue to roll as the other one opens. The lighting pass integrates both this density and the packet field toward the sun. The extra dust is an optical approximation and contributes no simulated mass.

Use bank_dust to adjust both openings and the ground roll. Use shoulder_dust for the hollow cone behind the jaw. Both default to zero. Return to keel.json to reset the four wake controls as well. Camera, timing and stereo are shared with Keel. The paired encoding uses the original lossless frames of each take.

```sh
export PATH="$PWD/target/lab:$PATH" OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
v=tools/loft-verify/salt_maw
mkdir -p "$OUT/breaker"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/breaker.json" "$OUT/tmp/breaker"
cp "$OUT/keel/crossing.wav" "$OUT/breaker/"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$OUT/tmp/breaker" "$OUT/breaker"
agent-build --light --cpu-cores 2 bash -ec 'cd "$OUT"
export MAGICK_THREAD_LIMIT=1
magick tmp/breaker/cross-0062.png -quality 95 breaker/breach.webp
magick montage tmp/{keel,breaker}/cross-0062.png tmp/{keel,breaker}/cross-0095.png tmp/{keel,breaker}/cross-0184.png -tile 2x3 -geometry 840x+1+1 -background "#130f10" -quality 95 breaker/preview.webp
magick montage tmp/{keel,breaker}/cross-0062.png -tile 2x1 -geometry 960x+0+0 -quality 95 breaker/both.webp
magick montage tmp/breaker/cross-0{035,062,095,145,184,244,303,335}.png -tile 4x2 -geometry 570x+1+1 -background "#110f15" -quality 95 breaker/sand.webp
ffmpeg -v error -y -threads 1 -framerate 24 -i tmp/keel/cross-%04d.png -threads 1 -framerate 24 -i tmp/breaker/cross-%04d.png -filter_complex_threads 1 -filter_complex "[0:v][1:v]hstack=inputs=2,scale=1920:480:out_color_matrix=bt709[film]" -map "[film]" -frames:v 336 -pix_fmt yuv420p10le -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -g 1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -movflags +faststart breaker/both.mp4 >checks/breaker-pair.log 2>&1
ffmpeg -v error -threads 1 -xerror -i breaker/both.mp4 -f null -
ffprobe -v error -show_entries stream=duration,nb_frames breaker/both.mp4'
cp "$v/breaker.html" "$OUT/"
```

Verification on Apple M4 under a shared 48% GPU allocation, one CPU core, story.loft at 1280 × 640. The 21 exploratory stills, 336 final frames and 4 Keel control frames gave p95 render reports of 1062.3, 843.2 and 927.4 ms respectively. These measurements are contended. Resetting the controls matched the archived Keel RGB at frames 40 and 199. At frames 62 and 150, four and two pixels respectively differed by one code value at most. The reset is visually close but not bit-identical. Breaker changed 12.35% of frame 62 and 33.96% of frame 199 by at least eight code values in one or more channels relative to the archived Keel capture. These figures measure the sensitivity of the image, not the physical volume of the plume.

## Sirocco

Breaker lost contrast where the shadowed shoulder and the wake overlapped. Sirocco keeps separate weights for the direct sun, sky and a broad warm fill through the same dust grid. The third term approximates scattered light. The surface heave is procedural. The launch packets and bed changes use the swept plates and their depth below the surface. The prescribed path keeps sand resistance from stalling the animal.

Switching off only the extra overhead transfer in the meter gives 305 m³ issued by scene time 2.50 s. With it enabled the tally is 970 m³ on the same spine. These are cumulative launch volumes, so a grain that lands and launches again can contribute twice.

Run from the checkout with the existing atlas for the earlier film, lighting boards and cone study. Both cameras cut at scene time 4.25 s. The close camera starts six frames later than the wide, so trim a quarter second from the wide soundtrack.

```sh
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH" OUT="$PWD/out/sandworm_atlas"
s=scenes/salt_maw
v=tools/loft-verify/salt_maw
d="$OUT/sirocco"
mkdir -p "$d" "$OUT/checks"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --script "$v/crossing.py" "$s/sirocco.json" "$d/meter"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/sirocco.json" "$OUT/tmp/sirocco"
tools/gpu_lock.sh --gpu-util 48 --cpu-cores 1 uv run --offline --no-project python "$v/negative.py" "$s/sirocco_front.json" "$OUT/tmp/sirocco-front"
agent-build --light --cpu-cores 2 uv run --offline --script "$v/crossing_sound.py" "$s/sirocco.json" "$d/meter" "$d"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$v/screening.py" "$OUT/tmp/sirocco" "$d"
cp "$v/sirocco.html" "$OUT/"
cp "$s/sirocco_front.json" "$d/front.json"
agent-build --light --cpu-cores 2 bash -ec '
set -e
export MAGICK_THREAD_LIMIT=1
cd "$OUT"
magick tmp/sirocco/cross-0072.png -quality 95 sirocco/shoulder.webp
magick montage tmp/{breaker,sirocco}/cross-0026.png tmp/{breaker,sirocco}/cross-0052.png tmp/{breaker,sirocco}/cross-0072.png tmp/{breaker,sirocco}/cross-0155.png -tile 2x4 -geometry 900x+1+1 -background "#201510" -quality 95 sirocco/paired.webp
set -e
cd "$OUT"
export MAGICK_THREAD_LIMIT=1
magick tmp/sirocco-front/face-0049.png -quality 95 sirocco/hero.webp
magick montage tmp/sirocco-front/face-00{08,16,21,26,31,37,46,55}.png -tile 4x2 -geometry 592x+1+1 -background "#201510" -quality 95 sirocco/crest.webp
ffmpeg -v error -y -threads 1 -framerate 24 -i tmp/sirocco-front/face-%04d.png -threads 1 -framerate 24 -start_number 78 -i tmp/sirocco/cross-%04d.png -ss 0.25 -i sirocco/crossing.wav -filter_complex_threads 1 -filter_complex "[0:v]trim=end_frame=72,setpts=PTS-STARTPTS[close];[1:v]setpts=PTS-STARTPTS[wide];[close][wide]concat=n=2:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]" -map "[film]" -map 2:a -r 24 -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -g 1 -preset 10 -crf 42 -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 -movflags +faststart sirocco/Crest.mp4 >checks/crest-cut.log 2>&1
ffmpeg -v error -threads 1 -xerror -i sirocco/Crest.mp4 -f null -
ffprobe -v error -show_entries stream=duration,nb_frames,width,height,channels sirocco/Crest.mp4'
```

Apple M4, shared 48% GPU allocation, one CPU core. Contended p95 reports for story.loft with each capture’s plan.json overrides were sirA (24 frames, 931.2 ms), sirB (15 frames, 952.7 ms), sirocco (336 frames, 804.0 ms), sirocco-front (84 frames, 1172.3 ms).
