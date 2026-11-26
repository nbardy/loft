#!/bin/sh
# job 1: pixel stills, the AOV views of the unfurred scenes, and the moving-camera profiles of the pelt variants (new engine)
cd "$(dirname "$0")"
P="python3 perf5.py"
$P still rounds/r17 perf5/png r17_q3 q3_fur
$P still rounds/r17 perf5/png r17_face face_fur
$P still rounds/r18 perf5/png s1_q3 q3_s1
$P still rounds/r18 perf5/png s1_face face_s1
for a in sdf_steps overdraw lipschitz_ratio; do
  $P still rounds/r18 perf5/png base_q3 q3_r08 $a
  $P still rounds/r18 perf5/png base_face face_r08 $a
done
$P profile perf5/orbit_r18 perf5/prof q3_r08 face_r08 q3_s1 face_s1 q3_new face_new q3_lite face_lite q3_head face_head
