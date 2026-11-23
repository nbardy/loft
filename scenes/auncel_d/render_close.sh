# The strings up close: idle at the kerb (rim camera), or the Radius (sweep camera). PART from the environment.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b14; mkdir -p $O
s0=$(date +%s)
if [ "$PART" = idle ]; then $LOFT $RIM --set cam_h=400 clip $SCENE --out $O/idle --size 640x400 --frames 48 --fps 12 --start 1 2>&1 | tail -3
else $LOFT $SWEEP --set cam_h=400 clip $SCENE --out $O/radius$PART --size 640x400 --frames 96 --fps 24 --start $PART 2>&1 | tail -1; fi
echo "$PART $(( $(date +%s) - s0 ))s"
