# Partner handoff v2 · Run 6 embedded contact repair

**Review as an offline correction.** Keep the incoming iterate and both proposed endpoints. This work never updates the partner archive. The witness result prioritizes geometric feasibility. The hybrid spends two projected Newton steps improving an isotropic elastic surrogate and then restores the same geometric constraints.

## Decision and measurements

The 15 retained volumes contain 954,864 cell instances. The seed alone removed all 294 inversions. The additional contact stage brought the fixed-patch dental count from **208 to zero** and the worst unmasked dense penetration from **0.8975 mm to zero**. Both new arms pass all 15 cases on positive orientation, exact five-region and hot volumes, fixed and loose lip tests, and opening. The worst absolute regional error is below 4.46 × 10⁻¹² percent. The largest mean opening drift is 0.07822 mm and the largest mean target error is 0.450 mm. Individual pair drift peaks at 0.31911 mm. The worst remaining native lip-in-lip value is 0.12051 mm after projection and 0.10978 mm after the hybrid, both within the 0.15 mm criterion.

**Hold production adoption.** The full skin and lining have 8,261 dental crossing pairs on input, 8,288 after point repair, 8,262 after witness projection and 8,241 after the hybrid. All 15 poses still intersect. Of these pairs, 2,100 are on faces with no nonzero embedding coefficient on any final mobile node. Under that mask, the three vertices and the entire face stay fixed. The archive contains 7,707 sheet pairs already at rest when summed across the pose instances. Separate intended gum interfaces from unwanted intrusion before enlarging the contact domain. Do not declare a whole-head pass.

The [attachment ledger](run6_attachments.csv) identifies 123 moved held-node instances out of 85,407. The prior point repair accounts for 96. All three Orc 2 poses required the same nine additional gum pins, IDs **348, 405, 471, 545, 556, 578, 629, 647 and 724**. The hybrid adds no further releases. Nine edge-node changes were inherited from the point repair, on Orc 2 pucker and Orc 3 compression. The largest held movement is 5.398 mm. Compare the two new states against Elf pucker especially, where individual skin displacement reaches 8.977 mm for projection. Reversed outer normals total 137 incoming, 140 with point repair, 140 with witnesses and 142 after refinement.

The hybrid lowers surrogate energy on 15/15 by a median paired 6.93%, but it costs more and adds two reversals in aggregate. For geometry review start with the witness state. For mechanics review inspect both. Minimum whole-sheet exposed tusk gaps are 0.1462 mm incoming, 0.1514 mm witness and 0.1415 mm hybrid. The existing tusks were clear before repair. All reported solves used a single shared CPU core.

## Files and scope

- [Comparison plate](r1_partner_visual_proof.webp) shows three real archive inputs with identical cameras per row and matching sagittal sections. [The control plate](r1_control_visual_proof.webp) belongs to a different benchmark. Neither the Human smile nor Orc 17 is in Run 6.
- [Endpoint ledger](run6_endpoints.csv) gives four rows per case. [Metrics](metrics_lane_19.json) contains individual pin IDs, errors, poses, counts, hashes and the separate 115-endpoint study. Pose names are the exact Run 6 stems, including spaces.
- Under `states/`, each `<case>.npz` stores `seed`, `x_witness`, `newton`, `x_hybrid`, `free` and full drawn positions `witness` and `hybrid`. All coordinates are millimetres. Only the witness and reprojected hybrid are final candidates. Intermediate Newton positions need not meet the volume or opening tests.
- `<case>.trace.json` contains the original repair stages, extra releases, every accepted directional fraction and measured determinant discrepancy, and both Newton iterations. `<case>.json` is the independent rescore. The input `X`, `R0`, `N1`, `held`, `bone`, `edge`, `hot`, `tet`, `pairs` and `target` remain in the read-only Lane 5 final-save captures. The skin-only archive lacks the interior degrees of freedom.

## Integration contract

Preserve the partner's order, original masks and units. Releasing an attached flesh node is a change of boundary condition and requires an anatomical review. The solver never translates teeth or tusks to obtain clearance. For a policy that forbids moving **any** held flesh point, reject every pose with an all-held inverted cell before spending time on projection. Ten poses already have this obstruction.

1. Read the captured last iterate with [run6_data.py](run6_data.py). Its `Replay` verifies the partner source hash and mesh digest, reproduces the positive-rest mask `volume(R0) > 1e-3` mm³, matches the stored tetrahedron order, and compares the skin to `lip_pairs.npz`. Do not re-lift skin vertices or reconstruct the volume by inverse interpolation.
2. Keep all 84 upper-minus-lower opening vectors before the partner's crossing mask. The relevant operator is `S = B[a] - B[b]` on the two unmasked lists in embedding order. The visible target includes the fixed skin offset. For candidate `Y`, use `candidate[p] = copied[p] + B @ (Y - N1)`. Do not add this term to the incoming repaired skin again.
3. In [partner_run6_continuous.py](partner_run6_continuous.py), `positive_seed` invokes Lane 5's actual repair with original eligible samples. Preserve the original hot subset throughout. `Projector.project(seed, True)` adds the witness stage, allowing limited releases. It enforces both the five patch sums and the sixth overlapping hot sum, keeping the seed's seam vectors through an SVD basis. The approximately 0.045 mm target margin absorbs residuals of the regularized plane solve. It is not a guaranteed clearance on the full head.
4. Use the same free mask for Newton and `project(z, False)`. The Newton merit sees the five regions and sampled barriers. Both the hot integral and opening are hard again in the final projection. Score both saved proposals with [run6_score.py](run6_score.py). No proposal bypasses the scorer.

For a single inspection, run the following inside this lane. This reads the existing bundle and verifies the drawn skin and original opening drift.

```bash
bash cpu.sh - <<'PY'
import json
import numpy as np
from run6_data import ROOT, Replay, norm, sha

tag = "Orc 2 snarl 1.5"
r = Replay(tag)
folder = ROOT / "states"
f = folder / (tag + ".npz")
record = json.loads((folder / (tag + ".json")).read_text())
assert sha(f) == record["state_sha256"]
with np.load(f) as z:
    for name in ("witness", "hybrid"):
        y = z["x_" + name]
        assert norm(r.surface(y) - z[name]).max() < 1e-9
        assert norm(r.S @ (y-r.X)).mean() <= .5
        print(name, record["results"][name]["held_ids"])
PY
```

## How to read a pass

The 0.5 mm limits apply to two **means of pair-vector lengths**. The first is drift from the incoming opening vectors and the second is discrepancy from the scaled anatomical target. A maximum over individual pairs is separately recorded. The six volume sums use signed tetrahedral volumes. A separate minimum determinant test prevents cancellation from disguising an inversion.

Contact has four distinct scopes. The native check uses loose vertices, loose-face centers, rest-side eligibility per dental arch, exposed bent tusks and the partner's lip-in-lip heuristic. The fixed 33,312-point grid uses 1,388 faces without a rest exemption. The expanded loose grid samples every fully loose face with the same 24 barycentric locations. Both lip domains additionally undergo proper triangle-pair crossing and whole-triangle tusk tests. The final audit checks **all 24,820 skin and mouth-lining faces**, including attachments and faces beyond the simulated lip block. Never shorten “zero fixed-patch crossings” to “the head is collision free.”

The tusk test starts at sample 4 of each 25-point polyline, consistent with the buried-root exclusion in e20. It minimizes distance minus interpolated radius over every exposed segment and triangle. Native depth uses the closest axis parameter. The continuous envelope may flag overlap that this point rule misses. Static proper crossings omit tangencies and coplanar coincidences. The partner lip heuristic does not prove absence of self-contact.

For attachments, `held_ids` lists all original held nodes displaced by more than 1e−10 mm, counted separately for each pose. `bone_held_ids` and `edge_held_ids` are subsets that can overlap. For the two new arms, `moved_since_seed_ids` isolates the contact stage's additional held motion. The pose-level IDs are in original zero-based material-node order. The same node can occur in three poses. `surface_flips` uses the partner's outer-triangle test against rest. A rotated triangle can fail this dot-product test without a negative volume.

## Reproduction

The lane is designed for the shared Mac with the existing NumPy, SciPy, Pillow and Warp CPU installations. All generated state, compiler caches, Warp JIT and scheduler bookkeeping stay here. The wrapper takes the shared light-slot lock, restricts BLAS to one core, and runs `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python` in offline mode. The helper compiles the read-only Lane 11 proximity source into the lane-local cache. No partner save call runs.

```bash
# In the Lane 19 directory. A fresh solve writes this lane's outputs.
bash cpu.sh partner_run6_continuous.py "Orc 2 snarl 1.5"
# Resume any missing poses and rebuild the joined metrics and CSV.
bash finish.sh
# Rebuild both plates after the three illustrated cases have been scored.
bash cpu.sh render_proof.py partner control
```

A full numerical replay is `bash cpu.sh partner_run6_continuous.py` with no case argument, or pass each subset of quoted case stems in separate batches on a busy host. Then run `bash cpu.sh collect.py`. The join checks all 15 captures and endpoint digests, both iterations, orientation, integrals, opening and the archived controlled comparisons. It rejects a changed solver hash. The joined metrics are a local verification artifact. Distribution of the head model, partner captures and numerical bundles is outside the scope of this handoff.
