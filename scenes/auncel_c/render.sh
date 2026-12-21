#!/bin/sh
# Final clips, part 2: Radius (49 to 62 s), Unfolding (61 to 77 s), Spill wide (75 to 92 s), 8 fps.
L=~/git/_wt/loft-bin/loft-c3660843-auncel
S=scenes/auncel_c/main.loft
O=out/auncel_c/final
T="/usr/bin/time -p"
$T $L --set view=4 --set px_h=400 clip $S --out $O/radius --size 640x400 --frames 104 --fps 8 --start 49 2>&1 | grep -E "^real|rror"
$T $L --set view=4 --set px_h=400 clip $S --out $O/unfold --size 640x400 --frames 128 --fps 8 --start 61 2>&1 | grep -E "^real|rror"
$T $L --set view=4 --set px_h=400 clip $S --out $O/spill --size 640x400 --frames 136 --fps 8 --start 75 2>&1 | grep -E "^real|rror"
