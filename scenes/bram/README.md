# Bram on the ferry

A seated performance study for the line “I missed my daughter.” The scene runs through Loft's existing compiler and Metal runner. The release contains no body weights, voice recording or generated poses. The local review folder keeps these outside Git.

## Reproduce

From the repository root, point LOFT at a recent Loft CLI with binary table uploads. The default is target/lab/loft. If needed, build with `tools/dev.sh build loft-cli --fast --bin loft`.

```sh
export OUT="$PWD/out/bram"
mkdir -p "$OUT"
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.12 \
    --with numpy --with scipy tools/loft-verify/mhr/pack.py "$OUT"
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 uv run --no-project --with pillow \
    tools/loft-verify/mhr/review.py "$OUT"
```

The default bake makes a silent head turn with a blink. The packer downloads two hash-pinned MHR archives on first use. Allow about 800 MB in the output directory for the expanded model and tables. Pass `--assets DIR` to reuse a folder containing common.zip, lod1.zip and lod1.npz. Supply `--identity PATH` for 45 whitespace-separated identity coefficients. The costume, groom masks, eye sockets and contact checks in this shot were built for the default body. Extreme shapes may need refitting.

For speech, provide a 16 kHz mono signed 16-bit WAV of at most 3.2 seconds at `$OUT/line.wav`. The two ONNX files must stay together. The model weights amount to about 404 MB. The example below downloads them for local inference. No voice data leaves the machine.

```sh
mkdir -p "$OUT/model"
for f in wav2arkit_cpu.onnx wav2arkit_cpu.onnx.data; do
    curl -fLsS "https://huggingface.co/myned-ai/wav2arkit_cpu/resolve/main/$f" -o "$OUT/model/$f"
done
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.12 \
    --with numpy --with scipy --with onnxruntime tools/loft-verify/mhr/pack.py "$OUT" \
    --model "$OUT/model/wav2arkit_cpu.onnx" --wav "$OUT/line.wav"
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 uv run --no-project --with pillow \
    tools/loft-verify/mhr/review.py "$OUT"
tools/gpu_lock.sh --gpu-burst --max-minutes 5 "Render the 96-frame acting test" --cpu-cores 2 \
    uv run --no-project --with pillow tools/loft-verify/mhr/review.py "$OUT" --clip
~/.local/bin/agent-build --light --cpu-cores 2 tools/loft-verify/mhr/encode.sh "$OUT"
cp scenes/bram/review.html "$OUT/index.html"
```

Run stills and the clip in sequence. They share the camera table. The clip driver renders each frame in a fresh process to exercise random access. It makes no throughput claims. The review MP4 uses AV1 and AAC.

## What runs where

- The offline Python packer evaluates forward kinematics, fits the limbs with bounded least squares and samples the local rotations. It maps a subset of Wav2ARKit mouth controls to MHR and adds an authored blink, brow movement and head turn.
- Import `use stdlib::motion::mhr::{mhr}` and call `mhr(Motion)` in a schedule. The GPU computes 3,000 sparse ReLU activations, gathers XYZ corrections per vertex, applies all active facial coefficients and skins each point against up to eight joints. Each Body row holds the posed XYZ in centimetres and the magnitude of the neural offset in bind space. The MHR module has no dependency on the portrait.
- Motion contains 96 frames of 588 float4 rows at 30 Hz, sampled by nearest frame with clamped endpoints. Each frame starts with 750 pose features padded to 752 floats, 72 expression weights and 127 row-major 3×4 skinning matrices. The last row is padding. Rest has six float4 rows per point containing position, sparse start, eight joint indices, eight weights, sparse count and padding. Offsets and Encoder hold the first layer in compressed row order. Basis holds 1,483,992 nonzero XYZ vectors with their hidden-unit indices. Expressions is vertex-major, then expression, then XYZ.
- The portrait computes smooth normals after deformation, attaches 36,000 procedural ribbons to moving triangles, and draws a shadow map, eyes, scarf, coat and distant harbor. Lens holds yaw in radians, target height, half-height and a correction heat-map switch.

## Review limits

The hand target is the midpoint of wrist and middle knuckle in boat coordinates. The pose is fitted once. The arm and rail share a frame, and the camera sways. This does not test active balance or collision response on a moving deck. The forearm check samples nearest vertices, not triangle intersections. The groom follows the skin. The coat is an offset surface with a procedural weave. Neither uses a cloth solver. The harbor is a shader backdrop. The shot is separate from the RomsChild executable.

The audit compares all 18,439 Body rows to NumPy on frames 0, 14, 38 and 70. A missing reference or a difference at or above 0.001 cm in any component fails. The CPU and GPU share the packer's weights and joint transforms. This catches gather, indexing, expression, time and matrix-layout errors. It does not prove parity with Meta's full training or PyTorch pipeline. The ablation zeros only the 750 features, retaining skinning and facial animation.

## Sources

[Momentum Human Rig](https://github.com/facebookresearch/MHR) by Meta Platforms, Inc. and affiliates, Apache 2.0. See mhr/_model.py and mhr/io.py for the pose feature and layer conventions. The packer copies LICENSE.txt from the release beside the tables. [Wav2ARKit CPU](https://huggingface.co/myned-ai/wav2arkit_cpu) is optional. See its model card and upstream dependencies for terms. The review uses the Mac's Daniel voice as a local timing guide.
