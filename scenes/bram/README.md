# Bram on the ferry

A seated performance study for the line “I missed my daughter.” The scene runs through Loft's existing compiler and Metal runner. The release contains no body weights, voice recording or generated poses. The local review folder keeps these outside Git.

## Reproduce

Use the Loft root. Build with `tools/dev.sh build loft-cli --fast --bin loft` if needed. Set LOFT to the executable if it is outside target/lab. Use a new output directory per take. The script gates every resource-intensive step, runs the reference comparisons and renders stills. With a line and speech model it also produces 96 frames, an AV1 clip and a review page.

```sh
export OUT="$PWD/out/bram"
tools/loft-verify/mhr/study.sh "$OUT"
```

For speech supply mono, signed 16-bit PCM at 16 kHz lasting at most 3.2 seconds. Set MHR_ASSETS to a folder with common.zip, lod1.zip and lod1.npz for cache reuse. Otherwise the packer fetches hash-checked MHR v1.2.2 data. No voice data leaves the machine.

```sh
export OUT="$PWD/out/bram-voiced"
mkdir -p "$OUT/model"
for f in wav2arkit_cpu.onnx wav2arkit_cpu.onnx.data; do
    curl -fLsS "https://huggingface.co/myned-ai/wav2arkit_cpu/resolve/48b7d27a147d4dfcce4c8225b11209ce4cd76e05/$f" -o "$OUT/model/$f"
done
tools/loft-verify/mhr/study.sh "$OUT" /path/to/line.wav "$OUT/model/wav2arkit_cpu.onnx"
```

Optional comparisons use previous.webp (old portrait) and gltf/poses.webp ([sample importer](../../extras/loft-gltf/CHARACTER.md)). For [Blender or Alembic grooms](../../tools/loft-verify/mhr/GROOM.md), replace the Groom input after packing and repeat the render step. An alternate identity in pack.py takes 45 floating-point values. Large changes require refitting the masks, clothing and eyes.

## What runs where

- The offline Python packer evaluates forward kinematics, fits the limbs with bounded least squares and samples the local rotations. It maps a subset of Wav2ARKit mouth controls to MHR and adds an authored blink, brow movement and head turn.
- Import `use stdlib::motion::mhr::{mhr}` and call `mhr(Motion)` in a schedule. The GPU computes 3,000 sparse ReLU activations, gathers XYZ corrections per vertex, applies all active facial coefficients and skins each point against up to eight joints. Each Body row holds the posed XYZ in centimetres and the magnitude of the neural offset in bind space. The MHR module has no dependency on the portrait.
- Motion contains 96 frames of 588 float4 rows at 30 Hz, sampled by nearest frame with clamped endpoints. Each frame starts with 750 pose features padded to 752 floats, 72 expression weights and 127 row-major 3×4 skinning matrices. The last row is padding. Rest has six float4 rows per point containing position, sparse start, eight joint indices, eight weights, sparse count and padding. Offsets and Encoder hold the first layer in compressed row order. Basis holds 1,483,992 nonzero XYZ vectors with their hidden-unit indices. Expressions is vertex-major, then expression, then XYZ.
- The portrait computes smooth normals after deformation, attaches 48,000 curved fibers to moving triangles, and draws a shadow map, eyes, scarf, coat and distant harbor. Lens holds yaw in radians, target height, half-height and a correction heat-map switch.

## Hair, face and cloth

The groom table has eight float4 rows per fiber. The first carries the face index, two barycentrics and a group number. Seven rows carry rest offsets in cm and full diameters in cm. The compute pass writes eight pairs of position/diameter and color/group. Each of the shadow and color passes consumes 48,000 × 7 × 6 vertices. Antialiasing integrates strand coverage perpendicular to the fiber. Optical thickness is added into a cleared floating-point target and resolved over opaque depth. Mixed-color compositing and depth-only fiber shadows are approximate. Skin uses a depth-gated radial screen filter on the lit surface, including highlights, with the Cycles Burley profile. Eyes refract to a procedural iris. No lightstage textures or professional groom are supplied.

The panel has nine pinned roots and 180 moving vertices. The CPU integrates at 60 Hz. For each of eight iterations per substep, compare a diagonally scaled energy descent to the NeDO direction scaled by its learned log-step update. Keep an improving proposal or remain still. Reset history each substep. A fixed 12 iterations of local/global length projection and a seated coat contact proxy follow. The first soft-only test stretched up to 56.55%. Increasing stiffness and adding the projection reduced maximum absolute strain to 6.16% in the hybrid, 6.37% for classical descent. Both variants use the projection. The hybrid accepted 1,101 learned proposals out of 1,536. Those numbers describe this take, without any speed comparison or physical ground truth.

The three-pass WGSL graph takes CPU-normalized nine-channel features, row-major weights and eight or fewer neighbors per vertex. The prediction table has 189 direction rows followed by one global control. It is audited separately against the CPU bake. Replays read cached Scarf positions. Collision energy, acceptance, state history and contact projection are still CPU tasks.

To independently compare with the checkpoint author's code, run the optional pinned reference check. It fetches and verifies network.py and state.py before importing them in an isolated temporary package.

```sh
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.12 \
    --with torch --with numpy tools/loft-verify/mhr/cloth_reference.py "$OUT"
```

## Review limits

The hand target is the midpoint of wrist and middle knuckle in boat coordinates. The pose is fitted once. The arm and rail share a frame, and the camera sways. This does not test active balance or collision response on a moving deck. The forearm check samples nearest vertices, not triangle intersections. The groom follows the skin with an inextensible wind deflection. Hair has no history or inter-strand collisions. The coat is an offset surface with a procedural weave. Only the hanging scarf panel is simulated. The harbor is a shader backdrop. The shot is separate from the RomsChild executable.

The audit compares all 18,439 Body rows to NumPy on frames 0, 14, 38 and 70. A missing reference or a difference at or above 0.001 cm in any component fails. The CPU and GPU share the packer's weights and joint transforms. This catches gather, indexing, expression, time and matrix-layout errors. It does not prove parity with Meta's full training or PyTorch pipeline. The ablation zeros only the 750 features, retaining skinning and facial animation.

The additional audits checked 192,000 roots and 1,344,000 segment lengths across the same four poses within 0.001 cm. On ticks 0, 86 and 191 the neural GPU heads agreed with the local PyTorch implementation within 0.0002 per component. A second check compared 12 sequential unclamped proposals on free vertices against upstream NeDO. The maximum absolute update component difference was 8.10e-10 m or less. No claim of parity with upstream CUDA collision or energy evaluation is implied.

## Sources

[NeDO](https://github.com/zhojyu/nedo) 2026-12-05 checkpoint, fetched by SHA-256 in scarf.py. The study uses the forward optimizer against a different energy. See [third-party notices](../../stdlib/THIRD_PARTY_LICENSES.md). [Research survey](../../docs/CHARACTER_RESEARCH.md) · [Implementation plan](../../docs/CHARACTERS.md).


[Momentum Human Rig](https://github.com/facebookresearch/MHR) by Meta Platforms, Inc. and affiliates, Apache 2.0. See mhr/_model.py and mhr/io.py for the pose feature and layer conventions. The packer copies LICENSE.txt from the release beside the tables. [Wav2ARKit CPU](https://huggingface.co/myned-ai/wav2arkit_cpu) is optional. See its model card and upstream dependencies for terms. The review uses the Mac's Daniel voice as a local timing guide.
