# Field camera

Six slotted heads seat on a turned brass flange at the front of a cherry and walnut field camera. The lens board is a rounded box with a cylindrical cut. The rear standard, bellows folds and focusing rails give the barrel a scale reference. This is an exterior study. The blue-black objective is a reflective surface with no optical simulation.

![Four field camera renders with matched lighting](comparison.webp)

The upper pair compares a plain 90 mm cylinder with the stepped 90 mm
objective. Below are the 72 and 108 mm variants. The lip and two shoulder
bands catch separate highlights while the mounting screws stay on the flange.

From the repository root, run the CPU fit check, then photograph the stepped objective and its cylinder control.

```sh
target/lab/loft check scenes/palace_camera/main.loft --offline
uv run --no-project python scenes/palace_camera/verify.py
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 bash -ec '
  for pair in 90:0 90:1 72:1 108:1; do
    stem=out/camera_${pair%:*}_${pair#*:}
    target/lab/loft still scenes/palace_camera/main.loft "$stem.png" \
      --size 1440x1152 --t 2.1 --set diameter="${pair%:*}" --set detail="${pair#*:}"
    cwebp -quiet -q 95 "$stem.png" -o "$stem.webp"
  done'
```

Both versions use the same flange, barrel length, brass, exposure, sky, sun and camera. No grain or scratches. The plain control has a solid brass end. This comparison includes the bore lining and glass. It cannot isolate shading from shape inside the bore.

## Fit

![Compiled camera mount faces and axial profiles for all three diameters](sections.webp)
`diameter` is in mm. The nominal barrel radius R sets the panel opening (0.91R), shoulder (1.08R), screw centers (1.285R), screw heads (0.08R radius), flat seat (1.45R) and outer edge (1.49R). The full edge and shoulder each leave 0.125R. The outer rounding reduces usable flat seat clearance to 0.085R.

The checker reads the compiled LOFTB001 drawing rows for Board, Turned and Screw in declaration order. It checks the six locations and seating depth, concentricity, matching panel and throat radii, clearance on both sides, and continuity of the detailed section. Values below are millimetres.

| Barrel Ø | Opening radius | Axis offset | To flat edge | To shoulder | To full edge |
|---:|---:|---:|---:|---:|---:|
| 72 | 32.760 | 0.000 | 3.060 | 4.500 | 4.500 |
| 90 | 40.950 | 0.000 | 3.825 | 5.625 | 5.625 |
| 108 | 49.140 | 0.000 | 4.590 | 6.750 | 6.750 |

## Reuse

Import `stdlib::geometry::revolve::{revolve_z, pitch_circle}`. A span takes a start, quadratic handle and end in (radius, axial distance). The midpoint handle makes an exact straight line. Share endpoints and align handles for smooth transitions, or split at a sharp shoulder. Each span uses Loft's native surface grid and differentiated normals. The 6 × 128 grid costs 1,536 triangles per span, 35,328 for the complete turned assembly and 9,216 for the control. The maximum circular chord sag at 108 mm is under 0.025 mm. `pitch_circle` returns a local XY offset at a phase measured in turns.
