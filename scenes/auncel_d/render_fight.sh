# One chunk of the fight from the game camera, 640x400 at 12 fps. START and N from the environment;
# clip writes its frames only at the end, so each chunk must finish inside gpu.sh's 180 s.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b06; mkdir -p $O
s0=$(date +%s); $LOFT $GAME --set cam_h=400 clip $SCENE --out $O/chunk_$START --size 640x400 --frames $N --fps 12 --start $START 2>&1 | tail -1; echo "chunk $START $(( $(date +%s) - s0 ))s"
