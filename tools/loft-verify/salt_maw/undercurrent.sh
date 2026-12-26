#!/usr/bin/env bash
# Run at the repository root. All stages write to the primary output tree.
# The scheduler owns each batch separately. An interrupted exposure is resumable.
set -euo pipefail
tools=tools/loft-verify/salt_maw
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
export UV_OFFLINE=1
out=${1:-out/sandworm_atlas/undercurrent}
mkdir -p "$out"
out=$(cd "$out" && pwd)
cut=undercurrent
film=Undercurrent
if [[ ${out##*/} == cataract ]]; then
    cut=cataract
    film=Cataract
fi
plan="scenes/salt_maw/$cut.json"
light=(agent-build --light --cpu-cores 2 --max-wait 60)
interactive=(tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.6 --max-wait 60 --max-minutes 5 "Matched Loft stills for the two banks")
render=(tools/gpu_lock.sh --gpu-util 45 --cpu-cores 1 --mem 1.8 --max-wait 60)
py=(uv run --no-project python)
publish() { "${light[@]}" "${py[@]}" "$tools/${cut}_review.py" "$out"; }
if [[ $cut == cataract ]]; then
    "${py[@]}" "$tools/check_clods.py" >"$out/clods.json"
    "${py[@]}" "$tools/cataract_review.py" "$out"
fi
if [[ ! -f "$out/audio/ledger.json" ]]; then
    "${interactive[@]}" uv run --script "$tools/check_undercurrent.py" "$out" --plan "$plan"
fi
if [[ ! -f "$out/audio/Undercurrent.json" || "$out/audio/ledger.json" -nt "$out/audio/Undercurrent.wav" ]]; then
    "${light[@]}" uv run --script "$tools/undertow_sound.py" "$out/audio" --ledger "$out/audio/ledger.json"
fi
# Reset every varied parameter on the warm server. Reuse seven frames
# from the final film. Identical exposure makes a valid wipe.
"${interactive[@]}" "${py[@]}" - "$tools" "$out" "$plan" <<'PY'
from pathlib import Path
import json
import sys
sys.path.insert(0,sys.argv[1])
from negative import SCENE, warm, expose
out = Path(sys.argv[2])
plan = json.loads(Path(sys.argv[3]).read_text())
folder = out/'frames'
folder.mkdir(exist_ok=True)
receipt = folder/'plan.json'
if receipt.exists() and json.loads(receipt.read_text()) != plan:
    raise ValueError('Use a fresh output folder for a new cut')
receipt.write_text(json.dumps(plan,indent=2)+'\n')
control = out/'control'
control.mkdir(exist_ok=True)
hero = dict(plan, size='3200x1600',
            live=plan['live'] | dict(rays=32, reflection_rays=24, arc_rays=15), shots=[])
with warm(folder, SCENE, plan['size']) as port:
    for q, times in zip(plan['shots'], [[53], [0,40,64,91,165,224]], strict=True):
        for i in times:
            name = q['name']+str(i)
            reference = control/(name+'-0000.png')
            switches = ('clod_share','shell_wear','throat_growth','plume_roll','pearl','patina','bank_break') if out.name=='cataract' else ('sand_current','wet_enamel')
            baseline = plan['live'] | dict.fromkeys(switches,0)
            if not reference.exists() or reference.read_bytes()[-8:] != bytes.fromhex('49454e44ae426082'):
                expose(port,folder,baseline,dict(q,name='reference'),i,plan['size'],q['samples'],True)
                (folder/f'reference-{i:04}.png').replace(reference)
            expose(port,folder,plan['live'],q,i,plan['size'],q['samples'],True)
            if name == 'face53':
                t = q['start']+i/plan['fps']
                hero['shots'].append(dict(q,name=name,start=t,end=t+1/plan['fps'],frames=1,samples=6,shutter_deg=24))
(out/'hero.json').write_text(json.dumps(hero,indent=2)+'\n')
PY
publish
"${render[@]}" "${py[@]}" "$tools/negative.py" "$out/hero.json" "$out/hero"
publish
# Preview frames are kept. A time-limited run may resume exactly where it
# stopped. A failed shader, blocked queue or stalled batch must surface.
for pass in 1 2 3 4 5 6; do
    before=$(find "$out/frames" -name '*.png' | wc -l)
    code=0
    "${render[@]}" "${py[@]}" "$tools/negative.py" "$plan" "$out/frames" || code=$?
    if [[ $code == 0 ]]; then break; fi
    [[ $code == 75 && $(find "$out/frames" -name '*.png' | wc -l) -gt $before ]] || exit "$code"
done
[[ $code == 0 ]] || exit "$code"
"${light[@]}" ffmpeg -nostdin -v error -y -threads 1 -framerate 24 -i "$out/frames/face-%04d.png" \
    -threads 1 -framerate 24 -i "$out/frames/cross-%04d.png" -i "$out/audio/Undercurrent.wav" \
    -filter_complex_threads 1 -filter_complex '[0:v]trim=end_frame=72,setpts=PTS-STARTPTS[f];[1:v]trim=end_frame=276,setpts=PTS-STARTPTS[w];[f][w]concat=n=2:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]' \
    -map '[film]' -map 2:a -t 14.5 -r 24 -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -preset 10 -crf 42 \
    -svtav1-params lp=2:tune=0 -movflags +faststart "$out/encoding.mp4"
ffprobe -v error -show_streams -of json "$out/encoding.mp4" > "$out/streams.json"
"${py[@]}" - "$out/streams.json" <<'PY'
import json
import sys
v,a=json.load(open(sys.argv[1]))['streams']
assert (v['codec_name'],int(v['nb_frames']),v['width'],v['height']) == ('av1',348,1440,720)
assert (a['codec_name'],int(a['sample_rate']),a['channels']) == ('aac',48000,2)
assert all(abs(float(stream['duration'])-14.5)<.025 for stream in [v,a])
PY
mv "$out/encoding.mp4" "$out/$film.mp4"
publish
