# Bake a DNA performance for Loft

## Plan and acceptance test

Use Epic's MIT [OpenRigLogic](https://github.com/EpicGames/OpenRigLogic) unchanged as the offline authority for joint, blend shape, neural and animated material channels. Evaluate all coupled controls with one call per pose. Bake a portable float4 table for random access by frame. A native adapter avoids a PyTorch dependency and SWIG builds. Keep both the upstream source and any DNA outside the engine. Pose generation, mesh skinning and materials remain separate stages.

Use the upstream synthetic DNA 2.8 reader via a real binary write and read. At LOD 0 there should be ten joints, two blend shapes, two animated maps and eight ML controls. With ctrl0 = 0.75, ctrl1 = 0.5, ctrl2 = 0.25, ctrl3 = 0.5, expect products 0.375 and 0.125 and map values 0.625 and 0.5. Verify a neutral → driven → neutral sequence returns byte-identical endpoints. This catches swapped raw channels, PSD and map layout mistakes, disabled inference, and stale state. Omitted raw inputs must preserve rig defaults, including quaternion w = 1. A malformed column must fail before publishing a bake.

## Run

From the Loft root on a little-endian Mac with CMake 3.24+, Ninja, a C++17 compiler and uv installed, run

```sh
export DNA_OUT="$HOME/git/loft/out/characters-dna"
~/.local/bin/agent-build --cpu-cores 3 tools/loft-verify/dna/build.sh "$DNA_OUT"
"$DNA_OUT/build/loft-dna" my-character.dna
"$DNA_OUT/build/loft-dna" my-character.dna take.csv "$DNA_OUT/take-01"
```

Each frame starts with a fresh RigInstance, sharing one immutable compiled rig. The pinned SDK computes ML before PSD. The synthetic network reads two PSD slots, so a reused instance leaks the preceding pose into the current evaluation. We match the result of a fresh SDK evaluation at each time, including arbitrary seeks. This is an offline policy, not a live animation benchmark.

The first invocation builds and tests using a hash-pinned SDK. The second lists available raw names, indices and defaults. The third writes to a **new** directory. The input is plain unquoted CSV with a header of unique raw names in any order and one row of finite numeric values per frame. Use the rig's own legal ranges. No conversion from ARKit is implied. Example using the synthetic fixture only

```csv
ctrl1,ctrl0,ctrl3,ctrl2
0,0,1,0
0.5,0.75,0.5,0.25
0,0,1,0
```

This fixture maps neutral GUI inputs to ctrl3 = 1. For this rig only, setting all four raw controls to zero produces an invalid ML quaternion. The adapter rejects any non-finite rig output.

## Output

- `Neutral.bin` stores each local neutral joint as three float4 rows. They hold translation, Euler rotation, and scale, each in XYZ order with zero padding.
- `Pose.bin` stores frame-major joint **deltas** in the same layout, then packed scalar blocks for blend shapes, animated maps and ML activations. Each block starts on a fresh float4 row with trailing zero padding. Upload using Loft's binary `--table` arguments. For frame i use row i × stride + block offset + channel / 4, lane channel % 4 for a scalar block.
- `layout.tsv` records frame stride and block offsets in float4 rows, names, joint parents, units and the original DNA coordinate conventions. Axis, sequence and sign values correspond to [tdm::Types](https://github.com/EpicGames/OpenRigLogic/blob/994deb4aca3bd455729b4719b3e2ec91d0b83401/include/tdm/Types.h). Rows are frame indices. The caller owns playback rate.

This evaluates the character's LOD 0 behavior. It does not extract or draw geometry, compose joints, infer blend shapes from video, remap controls to the MHR face or distribute MetaHuman content. Apply the rig's neutral transformations and deltas according to the source rig's conventions before skinning. Never upload local deltas as world matrices. Epic [distinguishes the MIT library from licensed characters and animation](https://github.com/EpicGames/OpenRigLogic/issues/1). Keep the accompanying MIT notice with any distributed binary.

The optional transport check reads both tables through Loft and verifies scale padding, frame stride, neutral recovery, PSD, map and ML channels on the GPU. Use a recent CLI with binary table uploads.

```sh
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 uv run --no-project --with pillow \
    tools/loft-verify/dna/verify.py "$DNA_OUT/build" target/lab/loft
```
