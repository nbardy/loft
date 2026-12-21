# Attempt 10: the slack test (bob) at the rim, and the per-frame cost late in the fight.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b09; mkdir -p $O
s0=$(date +%s); $LOFT $RIM --set bob=0.12 --set cam_h=400 clip $SCENE --out $O/bob --size 640x400 --frames 72 --fps 24 --start 1 2>&1 | tail -1; echo "bob 72 frames $(( $(date +%s) - s0 ))s"
s0=$(date +%s); $LOFT $GAME --set cam_h=400 clip $SCENE --out $O/late4 --size 640x400 --frames 4 --fps 12 --start 75 2>&1 | tail -1; echo "late 4 frames $(( $(date +%s) - s0 ))s"
