# R01 · Within-group population

[Proof plate](r01_population_4x4_proof.webp) · [Measurements](metrics_r01.json) · [Math and limits](METHODS.md) · [Live controls](LIVE.md) · [Offline audits](checks/scene_checks.json)

**CPU geometry and Loft offline checks pass. M4 execution and the 12 ms portrait gate remain open.** The proof plate is a CPU triangle raster of the exported meshes. No Metal device was used in this lane.

## The population

Each recipe produces four maximally separated anchor faces within a finite 16-candidate design. Four additional continuous depth fields vary the forehead, lateral ridge, temples and asymmetry. An eight-level grid on each field gives 4,096 distinct bare geometries per anchor, or **16,384 per recipe**. These are real variations with the same motion certificate. Nearby samples can differ subtly. The 2 mm gate covers the six pairs of anchor faces in each row.

| Recipe | Bytes | Smallest face RMS | Smallest exterior RMS | Portrait |
|---|---:|---:|---:|---|
| [Orc](recipes/orc.json) | 510 | 5.462 mm | 5.473 mm | [Open](r01_orc_0.loft) |
| [High Elf](recipes/elf.json) | 504 | 5.538 mm | 5.611 mm | [Open](r01_elf_0.loft) |
| [Masculine Black Hero](recipes/black_hero.json) | 507 | 5.571 mm | 5.488 mm | [Open](r01_black_hero_0.loft) |
| [Nordic Hero](recipes/nordic_hero.json) | 511 | 5.477 mm | 5.443 mm | [Open](r01_nordic_hero_0.loft) |

[The 4×4 sheet](r01_population_4x4.loft) uses the table order above. Set `expr` to 0 for neutral, 1 for blink, 2 for smile or 3 for roar. Change `amount` from 0 to 1 to traverse a certified path. `shape` selects a column within a row and `style` selects a separate palette and groom. Set `clay=1` to remove the optical cues. All four depth controls can move together at any integer shape setting. Fractional changes of anchor are previews with no contact guarantee.

The plate shows the front neutral, a 12° alternate view smiling or roaring, and a uniform clay and closed-lid strip. Each heatmap samples the 3D difference at corresponding points after a rigid fit. The 35,480-triangle face mask excludes hair, eyes, dental shells and tusks. A second score uses 67,602 exterior triangles. Independent three-point quadrature reproduced all 24 face scores within 4.61 × 10⁻¹² mm.

## What is shared

[population_engine.py](population_engine.py) uses 32 supported directions of the original 253-mode GNM v4 basis. The weight file is pinned, with 46 vertex groups and all 383 expression rows. The projector has rank 27 in every recipe. Maximum absolute entry of CP is 9.55 × 10⁻¹⁵, maximum relative metric adjoint error 2.21 × 10⁻¹⁵. [selection.json](selection.json) records every chosen coefficient and the finite measurement checks. The four projection archives contain the full candidate distance matrices.

The [R02 High Elf](../R02_continuum_recipe/recipes/high_elf.json) supplied the seed, taper, cheek and nose inputs, brow arch, first palette and several finish controls. I adapted its crown and ear extension to this carrier and framing. These are R01 generator inputs. They require a field mapping to use R02's compiled material ABI.

The recipes contain the seed, group coefficients, anatomical parameters, palette and finish presets. The byte count excludes shared code, the GNM weights, the derivative tables, the replay archive and caches. The shader reads **49,638,864 bytes of precomputed input files** across the set. These include actual mesh positions and normals at four knots per person. The shared draw does the interpolation, applies all four shape fields, recomputes shadow visibility and evaluates short procedural hair coverage, pigment and lighting. The default draw is 68.80 MiB of declared tables for the sheet or 48.68 MiB for a portrait.

The full signed basis is callable through [sample.py](sample.py) on CPU. The GPU control exposes the four named states and their neutral chords. It does not evaluate arbitrary 383-way mixtures. The common anatomy inherits G2's reconstructed mouth and eye liners, 5.5 mm globe retraction and smaller teeth and tongue. The two tusks are separate closed enamel shells moving with the lower lip in the named poses. They are visually seated guards without anatomical roots. The procedural groom represents short surface coverage, including fades and beard variation. It has no long fibers.


## Certification

The first design produced a repeatable dental cap contact in four neutrals and compressed the infraorbital patch into itself late in several roars. [First run](first_named.json) preserves the failures. I changed the identity chart to carry both arches and the tongue with a common translation, evaluated the cheek field at moving positions on the named poses and reduced the individual field range. The revised meshes retain the full group-specific warp.

All **48 named sweeps** and 16 neutral assemblies have zero unresolved or colliding triangle pairs. These include ocular shells, returns, lips, tongue, upper and lower arches, caps and both extra shells where present. The worst common-X seal across 32 eyes is **0.142225 mm**. Smile corners rise at least 3.581 mm, and the central lip landmarks open at least 48.165 mm. There were 795 initial projected reversals on the named paths. The 14 corrected nodes have 0 remaining, with peak repair 1.484 mm and minimum ratio 0.0007831. The smallest positive areas are thin, so these results should not be extrapolated to further deformations.

**All 12,256 corrected signed chords preserve nonzero motion, with zero projected reversals and zero unresolved or colliding pairs.** Both signs of each original unit mode are evaluated, including iris dilation and the tongue. Before correction there were 2,945 projected reversals. The calculation covers 1,070,193,920 face intervals before static elimination. [Motion checks](certify.py) store a quadratic minimum and contact counts per chord. [Regression fixtures](regression.json) include trajectories that collide with clear endpoints. See [the method](METHODS.md) for interval coverage and [named.json](named.json) for individual witnesses.

Of the signed chords, 3,026 needed corrections. The largest single vertex correction was 9.154 mm. The smallest peak travel across the final chords was 0.03627 mm and the minimum projected area ratio was 0.004181. The final sweeps tested 24,710,770 disjoint triangle pairs, 40,240,108 hinges and 1,054,884 opposite edges, with 137,146 time subdivisions. All 273 neutral neck weld sites agreed exactly across all 16 heads.

Motion preservation has a cost. The initial solve shortened 250 chords globally. [Local repair](local_repair.py) restored movement away from the contact witnesses and passed a fresh sweep for all 250. Mean relative displacement error on that subset fell from 0.772 to 0.361. The most constrained input, negative tongue mean on head 9, retains **12.16%** of its original Euclidean displacement norm, up from 0.85%. Its peak travel is 2.29 mm versus 9.23 mm raw. The guarantee is that every direction remains active. Some motions change substantially. [The full comparison](local_repair.json) records the affected probes.

The four additional continuous fields are certified by a common projection region and normal bounds over every corrected trajectory. They leave the eyes and weld untouched. The minimum lower bound on the changed triangles' projected ratios is 0.06998. The largest added displacement is 5.669 mm and the largest fixed-frame facial RMS from an anchor is 0.894 mm rounded up. The triangle inequality therefore leaves **at least 3.675 mm between variants of different anchors in the same recipe**. Within one anchor the smallest four-witness maximum-norm separation on the host-decoded float32 grid is 0.32926 mm. This last number measures local geometric distinctness, with no 2 mm RMS or perceptual guarantee on neighboring grid points.

## Reproduction

From the R01 folder use the single-core wrapper. The complete CPU and offline run is `./reproduce.sh`. It rebuilds the numerical helpers, regenerates the controls and archives, reruns the collision and identity gates, and writes the plate and metrics. It takes the host light lock read-only and keeps writable scheduler and uv metadata under the lane. The smaller commands below use the existing artifacts.

```sh
./cpu.sh sample.py elf 4242 --mode 351 --weight -1
./cpu.sh sample.py orc 12000 --expr 3 --weight 0.75
./cpu.sh score.py
```

Sample numbers 0 through 16,383 select an anchor and a four-digit base-eight depth code. Each export rechecks its requested chord and prints the corresponding live identity controls. The example mode command uses the CPU replay path. The portrait's `expr` remains a named state selector.

## Apple M4 orchestrator

The five [offline audits](checks/scene_checks.json) cover 20 deterministic passes, at most five storage buffers per stage, 0 B workgroup memory, no species identifiers, alphabetical parameters and no double-slash scene comments. The WGSL check forbids holes. The table round trip has zero position or relief bit mismatches. These checks cannot establish adapter compatibility or GPU latency.

Use `bash metal.sh capture` and `bash metal.sh timing` from this directory. The [driver](metal.sh) expands these across the entire roster, verifies input hashes and stores each run in a new directory. It rejects contention. [Live controls and audit](LIVE.md) describe the decoded pixel tests. For direct capture and a single profile block use the following commands from R01.

```sh
export PATH="$HOME/.local/bin:$PATH"
ROOT=$(cd ../../../.. && pwd)
command -v agent-build
"$ROOT/tools/gpu_lock.sh" --cpu-cores 1 -- "$ROOT/target/lab/loft" render \
  "$PWD/r01_population_4x4.loft" --size 2048x2048 --variant det-only --time 0 \
  --live expr=3 --live amount=1 --out "$PWD/roar.png"
"$ROOT/tools/gpu_lock.sh" --zero-contention --cpu-cores 1 --timing-json "$PWD/gate.json" -- \
  "$ROOT/target/lab/loft" profile "$PWD/r01_elf_0.loft" --size 1024x1024 \
  --set expr=3 --set forehead=1 --set ridge=1 --set temple=1 --set asymmetry=-1 \
  --time 0 --variant det-only --timestamps immediate --warmup 30 --frames 300 \
  --json "$PWD/profile.json"
```

Acceptance requires three clean blocks per portrait and pose. Sort 300 elapsed frame spans from earliest timestamp to latest, take sample 285 and report the median of the three block values. The target is ≤12 ms. The sheet has its own scope. Device pixels, elapsed times, the device's response to the controls and visual approval all remain open.
