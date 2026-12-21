#!/usr/bin/env bash
# Join encoded segments, then decode the full film before extracting stills.
set -euo pipefail
out="${OUT:-out/sandworm_atlas}"
name=$1
fps=24
n=$(node -p 'require(process.argv[1]).length' "$out/$name/manifest.json")
[[ $n -ge 8 ]]
if [[ -f "$out/$name/concat.txt" ]]; then
    ffmpeg -nostdin -y -hide_banner -loglevel error -f concat -safe 1 -i "$out/$name/concat.txt" \
        -c:v copy -movflags +faststart "$out/$name.mp4"
fi
ffprobe -v error -threads 2 -select_streams v:0 -count_frames -show_entries stream=codec_name,width,height,r_frame_rate,nb_read_frames,pix_fmt,duration -of json "$out/$name.mp4" > "$out/$name/stream.json"
node --input-type=module - "$out/$name/stream.json" "$n" "$fps" <<'JS'
import fs from 'node:fs'
const [file,n,fps]=process.argv.slice(2)
const [s]=JSON.parse(fs.readFileSync(file)).streams
console.log(s)
if(s.codec_name!=='av1'||s.pix_fmt!=='yuv420p'||Number(s.nb_read_frames)!==+n||Math.abs(s.duration-n/fps)>.001)throw Error('Bad clip')
JS
stride=$((n/8))
# Some local FFmpeg builds decode WebP but ship without the encoder.
ffmpeg -nostdin -loglevel error -threads 2 -i "$out/$name.mp4" \
    -filter_threads 2 -vf "select='eq(mod(n,$stride),$((stride/2)))',scale=480:-2,tile=4x2:padding=4:color=0x191513" \
    -frames:v 1 -threads 2 -c:v png -f image2pipe - | magick -limit thread 2 png:- -quality 95 "$out/$name-strip.webp"
node tools/loft-verify/salt_maw/check_clip.mjs "$name"
if [[ -f "$out/$name/bounds-0.json" ]]; then
    node tools/loft-verify/salt_maw/check_path.mjs "$name"
    case "$name" in
      draught|descent) UNCROPPED=1 node tools/loft-verify/salt_maw/check_framing.mjs "$name";;
    esac
fi
