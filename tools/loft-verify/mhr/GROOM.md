# Bram's groom

## Design and acceptance

Keep the attachment on the same rest triangle as the skin. Draw roots from a surface area distribution without replacement. Use softly shaped hairlines and connect the sideburns through the temples. Sweep crown curves over an ellipsoid, ease the nape to a short crop, and bring the beard in under the jaw. A coherent wave across adjacent hairs makes locks. Independent variation breaks up the tips.

The target is 29,000 scalp hairs, 15,000 beard hairs including sideburns, 2,700 mustache hairs and 1,300 eyebrows. Each hair occupies eight float4 rows. Row zero holds triangle index, barycentrics B and C, then group (1 to 4, in that order). Each later row holds a rest-space vector from the root in centimeters and the local diameter in centimeters. The GPU supplies the root and rotates each vector with the triangle. At 48,000 hairs the byte count must be 6,144,000. Check that all roots are distinct, each lies inside its triangle, every segment has positive length, and tip diameters shrink.

Blender and Alembic are offline sources. Read a named curve object from a file in the neutral pose, convert to Y-up centimeters, resample each fiber to eight points by arc length and bind it to the nearest triangle. Reject coordinate or identity mismatches exceeding the bind tolerance. The same table can later accept a neural model's strands without a model-specific shader.

## Import a fitted style

Start with a packed Bram folder. Keep the source groom on the neutral head with curves running root to tip and coordinates in Blender's world space (+Z up and −Y forward). Evaluate enough hairs for the selected group. Realize instances and resample splines to open polylines before export. The importer reads control points, not spline basis functions. It picks a deterministic subset when the source contains more than the requested count. It reads one group per invocation. Groups are `scalp`, `beard`, `mustache` and `eyebrows`.

From the repository root, set OUT to the packed table directory and STYLE to a .blend or .abc file. An input unit of one meter requires 100 centimeters per unit. Use the actual object name in Blender. For a groom carrying explicit point radii in the geometry's own units, replace `--diameter-mm 0.082` with `--radius`. Apply non-uniform transforms before using radii. Radius values on old Blender splines often represent a multiplier. For those use the measured diameter override, which generates a taper.

```sh
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.11 \
    --with bpy==5.0.1 --with 'numpy<2' tools/loft-verify/mhr/curves.py \
    "$OUT" "$STYLE" "$OUT/scalp.bin" --object Scalp --group scalp \
    --cm-per-unit 100 --diameter-mm 0.082
```

Use the new file as the Groom table in the render command. Other groups retain their original bytes. A root over 3 mm away from the mesh fails conversion. This tests fit, not anatomical placement. Inspect both the hairline and the underlying painted scalp mask when changing styles. The named group applies to the entire object. Separate mixed-group caches in Blender first.

## Checks

```sh
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.12 \
    --with numpy tools/loft-verify/mhr/curves_check.py "$OUT"
~/.local/bin/agent-build --light --cpu-cores 2 uv run --no-project --python 3.11 \
    --with bpy==5.0.1 --with 'numpy<2' tools/loft-verify/mhr/curves_roundtrip.py "$OUT"
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 uv run --no-project --with pillow \
    tools/loft-verify/mhr/roots_check.py "$OUT"
```

The round trip generates a synthetic group on 1,300 eyebrow roots. For both formats it checks XYZ orientation, diameter, unit conversion and untouched groups. The GPU check compares each root against both the moving body and CPU reference poses and tests all seven segment lengths against their rest values. Red marks detachment, blue marks stretch, magenta marks both. Length preservation does not rule out wrong tangents or intersections. Inspect silhouettes too.
