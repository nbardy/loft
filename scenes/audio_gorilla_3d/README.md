# Gorilla acoustic reference

The M0 example runs the four ordered compute passes directly on wgpu. Run from the workspace root:

```sh
~/.local/bin/agent-build --heavy --cpu-cores 2 env CARGO_BUILD_JOBS=2 tools/dev.sh build loft-verify --fast --example audio_gorilla_fdtd
~/.local/bin/agent-build --gpu-burst --gpu-util 50 target/lab/examples/audio_gorilla_fdtd --mode verify
~/.local/bin/agent-build --gpu-burst --gpu-util 50 --max-minutes 5 "two seconds of 3D acoustics" target/lab/examples/audio_gorilla_fdtd --mode roar --duration 2.0
~/.local/bin/agent-build --gpu-burst --gpu-util 50 target/lab/examples/audio_gorilla_fdtd --mode bake-ir
```

Outputs default to `/Users/nicholasbardy/git/loft/out/audio_m0_fdtd3d/`. The filmstrip shows four moments on the sagittal midline and parallel to it through one air sac. Positive pressure is orange and negative pressure is blue. The adjacent `.slice.json` supplies the `WaveSlice` table for `wave_slice_viz.loft`. The table can be replaced with successive checkpoints to animate the view.

The default spacing and simulation rate are 7.5 mm and 96 kHz. `--fine` selects 5 mm and 144 kHz. WAV delivery uses a centred 21 kHz FIR before exact integer decimation, then removes the steady gauge component and applies one stereo-linked gain. The physical source and the raw pressure data run at native rate. The paired necks between the ventricular outlet and paired sacs sets a lumped Helmholtz estimate near 150 Hz at 6 L total and about 200 Hz at 2 L. The bake retains the native clock and calibrates the reflection at the same glottal port across poses.

The `.loftir` header is 64 bytes. After it come both complete channel planes, first radiated pressure and then reflected power wave. Each plane stores jaw-major, sac-minor poses with contiguous taps. The coarse bake uses 1024 taps at 96 kHz. The fine bake uses 1536 taps at 144 kHz. This is the measured impulse data for passive reduction.

`gorilla_roar_3d.loft` describes one authored microstep using the M1 per-dispatch repeat syntax. The host must repeat the four-pass sequence in order. An individual multi-iteration dispatch repeat cannot express that dependency across passes. M0 uses the direct wgpu example for the ordered loop.
