#!/bin/sh
# batch2.sh: the final batch, one GPU job: the r08 sheet (clip scenes as stills and the landing frame), warmed profiles of the
# r07 and r08 scenes, and the two final clips.
set -u
cd "$(dirname "$0")"
here=$(pwd)
if [ -z "${BATCH_IN_SLOT:-}" ]; then
  BATCH_IN_SLOT=1 exec "$HOME/.local/bin/agent-build" --gpu --max-wait 480 --max-minutes 25 "whiskers batch2: sheet r08, 7 warmed profiles, 2 clips" sh "$here/batch2.sh"
fi
export FUR_SHEET_IN_SLOT=1 CLIP_IN_SLOT=1 SHEET_TOPIC=boss SHEET_REF=none
LOFT="$HOME/git/loft/target/release/loft"
PROF="$HOME/git/loft/out/meta/boss/whiskers/prof"
mkdir -p "$PROF"
touch rounds/r08/.frozen
uv run --no-project --with pillow "$HOME/git/loft/out/meta/fur/harness/sheet.py" rounds/r08 whiskers r08
prof() { ( cd "$(dirname "$1")" && "$LOFT" profile "$here/$1" --size 960x720 --frames 120 --json "$PROF/$2.json" ) ; }
prof rounds/r07/snort.loft r07_snort
prof rounds/r07/comb.loft r07_comb
prof rounds/r07/looped.loft r07_looped
prof rounds/r07/rest.loft r07_rest
prof rounds/r07/b_patch.loft r07_b_patch
prof rounds/r07/b_rows.loft r07_b_rows
prof rounds/r08/clip_ball2.loft r08_clip_ball2
uv run --no-project --with pillow python3 clip.py rounds/r08/clip_muzzle3.loft muzzle3 60
uv run --no-project --with pillow python3 clip.py rounds/r08/clip_ball2.loft ball2 60
