#!/bin/sh
# batch.sh: one GPU job that runs, in order, the r05 and r06 sheets, the warmed profiles that answer the cost questions,
# and the three clips. Everything inside one slot (FUR_SHEET_IN_SLOT and CLIP_IN_SLOT stop the tools queuing again).
# Usage: batch.sh  (submits itself with agent-build --gpu --max-minutes 30)
set -u
cd "$(dirname "$0")"
here=$(pwd)
if [ -z "${BATCH_IN_SLOT:-}" ]; then
  BATCH_IN_SLOT=1 exec "$HOME/.local/bin/agent-build" --gpu --max-wait 480 --max-minutes 30 "whiskers batch: sheets r05 r06, 8 warmed profiles, 3 clips" sh "$here/batch.sh"
fi
export FUR_SHEET_IN_SLOT=1 CLIP_IN_SLOT=1 SHEET_TOPIC=boss SHEET_REF=none
LOFT="$HOME/git/loft/target/release/loft"
PROF="$HOME/git/loft/out/meta/boss/whiskers/prof"
mkdir -p "$PROF"
for r in r05 r06; do
  touch "rounds/$r/.frozen"
  uv run --no-project --with pillow "$HOME/git/loft/out/meta/fur/harness/sheet.py" "rounds/$r" whiskers "$r"
done
prof() { ( cd "$(dirname "$1")" && "$LOFT" profile "$here/$1" --size 960x720 --frames 120 --json "$PROF/$2.json" ) ; }
prof rounds/r04/snort.loft r04_snort
prof rounds/r04/looped.loft r04_looped
prof rounds/r06/comb.loft r06_comb
prof rounds/r04/rest.loft r04_rest
prof rounds/r04/snort_s1k.loft r04_snort_s1k
prof rounds/r05/b_base.loft r05_b_base
prof rounds/r05/b_looped.loft r05_b_looped
prof rounds/r06/clip_ball.loft r06_clip_ball
uv run --no-project --with pillow python3 clip.py rounds/r06/clip_pair.loft pair 60
uv run --no-project --with pillow python3 clip.py rounds/r06/clip_muzzle.loft muzzle 60
uv run --no-project --with pillow python3 clip.py rounds/r06/clip_ball.loft ball 60
