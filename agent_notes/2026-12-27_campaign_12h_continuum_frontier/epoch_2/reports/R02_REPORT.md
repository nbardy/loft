# R02 · One shader, four recipes

[Proof plate](r02_continuum_recipe_proof.webp) · [Measurements](metrics_r02.json) · [Schema and ABI](SCHEMA_v1.md) · [Authoring schema](recipe_schema.json) · [Prediction](PREDICTION.md)

The independent recipe author supplied [High Elf](recipes/high_elf.json) against a fixed list of physical parameters and seven bounded controls. All four inputs use the same compiler. No shader text, asset locator, private mesh, custom texture, or per-recipe auxiliary file is legal. Each binary includes its solved RGB cavity response.

| Input | UTF-8 bytes | Private bytes | Compiled bytes | Table |
|---|---:|---:|---:|---|
| [High Elf](recipes/high_elf.json) | 1,150 | 0 | 592 | [r0](tables/r0.bin) |
| [Orc Warlord](recipes/orc_warlord.json) | 1,164 | 0 | 592 | [r1](tables/r1.bin) |
| [Masculine Black hero](recipes/masculine_black_hero.json) | 1,160 | 0 | 592 | [r2](tables/r2.bin) |
| [Nordic hero](recipes/nordic_hero.json) | 1,163 | 0 | 592 | [r3](tables/r3.bin) |

The largest sum of source and output is 1,756 bytes even if charged together. The 592-byte table has 160 bytes of parameters, 96 bytes of selected slider values and bounds, and 336 bytes of computed response. The source and binary hashes, including both rebuilds, are in the [ledger](metrics_r02.json). Shared geometry and guide data are counted separately there. Every actor reads exactly the same shared files.

## Reproduce on the CPU

Run from this lane in the original workspace.

```sh
./cpu.sh verify_r02_recipe.py
./cpu.sh compile_recipe.py recipes/high_elf.json --individual 7 --set brow_arch=3.2 --out tables/custom.bin
```

[The wrapper](cpu.sh) requests a single light core with agent-build and uses uv with NumPy, SciPy and Pillow. In the read-only scheduler environment it holds the host light lock and keeps queue metadata and uv writes in this lane. Rebuilding shared geometry requires the local GNM v4 archive, A4 pinned stencil, B2 neutral and blink nodes, and lid indices. The verifier records all four input hashes. The two supplied Loft scenes are self-contained within the lane after table generation.

[The CPU renderer](cpu_draw.py) binds only the installed SwiftShader software library. It refuses a non-CPU device. Naga translates the four verbatim module bodies and the unmodified caller to SPIR-V. A single pipeline draws all portraits and reads back the sRGB buffer. The replayed High Elf front frame must match bit for bit after the swaps. The plate downsamples the square captures by two and adds text and plots, with no painted corrections. The separate [control sheet](checks/closure_gaze_population.webp) shows neutral, full closure and gaze movement at left, then the other two 40° portraits. Python evaluates analytical references independently of the draw.

No hardware GPU work was performed. Metal image equivalence, timing and memory residency on a device remain unmeasured. The CPU runner depends on this Mac's local Naga CLI, SwiftShader dylib and fonts. Its explicit software implementation differs from the Metal backend and Loft's resource setup.

## Interface checks

[Scene A](r02_high_elf.loft) and [scene B](r02_orc_swap.loft) differ only by the path of the 37-row Recipe table. The comparison removes exactly that one path and checks the remaining text for equality. Both use the same [caller](portrait.wgsl) and the same four transitive dependencies. The verifier inspects Loft's resolved imports and hashes the bytes of every input. It checks the entire shader graph and both scene bodies against a published case-insensitive forbidden-token pattern, and rejects double-slash scene comments.

Both offline checks report one deterministic draw, four author buffers, five including live controls, zero workgroup bytes, no diagnostics and no spatial warnings. The libraries have no bindings. [WGSL check](checks/wgsl.json) · [First scene](checks/r02_high_elf.json) · [Swap](checks/r02_orc_swap.json)

Both scenes and the CPU draw share the combined WGSL SHA-256 `b925dc7290966a052c68c6c2fe4f877c2ddf6255aa50939eef5acfac7f40fdcc`. The hash covers the module bytes in import order and the full caller, joined by a single LF between files.

| Immutable module | SHA-256 |
|---|---|
| [shape_sdf](stdlib/continuum/shape_sdf.wgsl) | `f9b7756299c611258e6437798d977fe3f3cbef3bef5382ff4ccacbec8636628a` |
| [surface_v2](stdlib/continuum/surface_v2.wgsl) | `b032d183a31256a8a324f228e028e2f6522aa149f42f83a518a5bd337d4bf0fe` |
| [lighting_mb](stdlib/continuum/lighting_mb.wgsl) | `370f257e215c8c149f40c428fe02d977fea0c1c9a31a6bbfe29fc465c5ccd258` |
| [groom_v5_dual](stdlib/continuum/groom_v5_dual.wgsl) | `9618797e9107bc5b8c09ef77e08d9a72d3d2699e47af80a304649b453ddd5ae0` |

[Compiler faults](recipe_faults.py) rejected 56 of 56 invalid inputs with typed errors. The probes include duplicate JSON and TOML keys, nonfinite values, an unknown sidecar, wrong units, changed or reordered anchors, invalid margins, precision collapse, energy overflow and out-of-group values. A multibyte TOML comment checks the actual byte boundary. Both formats passed at 4,095 bytes and failed at 4,096. All seven upper-end overrides changed exactly their designated scalar before the port bank. Only melanin also changed the solved lining. Eight individually seeded samples replayed identically across formats.

## Measured physical fixtures

| Library | Reference result | CPU WGSL cross-check |
|---|---|---|
| Shape | 132 bracketed roots, minimum transverse derivative 0.6520, 15 connected edges, pin height 0 mm | Max field error 0.000193 mm |
| Surface | 228-byte operator, maximum furnace 0.981787 across 35 material/view pairs with 13,824 directions each, reciprocity error 1.71e−13 | Port error 2.98e−7. Maximum π BRDF error 0.000219 |
| Lighting | Dense solve error 1.34e−15, disc integration error 4.45e−16, moving white peak 1.0 | Maximum paired/disc error 3.01e−6 and glaze error 5.89e−5 |
| Groom | 10–90 widths 2, 4 and 6 mm, transfer matrix error 3.58e−16, order reversal changes linear Y by 0.222, white peak 1.0 | Maximum transport/grade error 8.88e−8 |

[Probe WGSL](probes.wgsl) uses a 128² RGBA32F target. The last 122 rows integrate π BRDF over a uniform projected hemisphere at the High Elf's compiled finish. The resulting linear furnace RGB is (0.55746, 0.39558, 0.33439). Neither exposure nor display clipping enters the furnace. The four plots show a torus section, azimuth-averaged RGB against increasing cosine, a moving straight-edge disc integral and graded occupancy. Fixture thresholds are executable in [shape](shape_fixture.py), [surface](surface_fixture.py), [optics](optics_fixture.py) and [the verifier](verify_r02_recipe.py).

The High Elf's stretched pinnae reach 127.26 mm absolute X. Supporting planes bound the separation of 71,162 skin triangles from both spherical globes throughout the linear blink. The [slider bound](SCHEMA_v1.md#rest-atlas-and-protected-geometry) accounts for every simultaneous combination within each recipe's seven intervals. The rim and all 1,714 weld-band vertices have zero slider displacement.

| Input | Maximum common-X lid gap, mm | Minimum nominal clearance bound, mm | Minimum full-range clearance bound, mm |
|---|---:|---:|---:|
| High Elf | 0.08712 | 3.01026 | 3.01007 |
| Orc Warlord | 0.08662 | 3.01836 | 3.01817 |
| Masculine Black hero | 0.08658 | 3.01443 | 3.01425 |
| Nordic hero | 0.08646 | 3.01338 | 3.01321 |

Gaps are rounded up and clearances down to five decimal places. The requested blink limit is 0.12 mm and clearance is 0.28 mm. The check applies to this shared carrier and its prescribed closure. It excludes arbitrary blends, the full 383-mode expression basis, hair collisions and the population lane's pairwise identity gate.

## Scope and lineage

This is a lane-local mirror for promotion. The GNM groups and physical chart roles follow the [bridge](../../gnm_hybrid_swarm/neon_2_gnm_continuum_semantic_bridge.md). The carrier uses the pinned interpolation and common-X method from [G2](../../gnm_hybrid_swarm/astra_g2_diffusion_gnm_bridge/REPORT.md), with analytic replacements for the ocular surfaces, a shared tapered helix map, and a straight reference closure. The substrate and binary16 cavity record come from A02. D02 supplies the overhang and distance-bound approach, C02 the rest-space fold and connected-bank construction, and A03 the conditional return. The two-port ordering follows B02. These files implement reduced, composable versions of those physical operators.

The portrait uses a two-patch reciprocal solve and a straight-edge projected-disc approximation. Visibility is estimated locally. It has no live scene-wide visibility trace. The three scatter lengths soften the terminator locally. The shape library's solid-field certificate is exercised on the section fixture. The draw uses the GNM exterior with relief slopes and a prescribed rest stress field. Ordered two-stream transport shades the swept ribbons. Short cuts use the graded root field. This is a stylized studio preview. It does not reproduce a full angular scattering bank, a full garment mesh, or a dynamic production rig.

## Orchestrator-only M4 Metal run

Run the following from the Loft workspace root on the M4 when GPU work is authorized. The commands render the same square framing and live values as the plate. Each still is a q95 WebP. The final two commands demonstrate the other binary swaps without any shader edits.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/R02_continuum_recipe
mkdir -p "$D/metal"
tools/gpu_lock.sh bash -eu -c '
  d="$1"
  draw_portrait() {
    scene="$1"
    view="$2"
    output="$3"
    shift 3
    target/lab/loft render "$d/$scene.loft" --size 1088x1088 --variant det-only \
      --live closure=0 --live direction=0 --live light=-0.5 --live "yaw=$view" \
      "$@" --out "$d/metal/$output.webp"
  }
  draw_portrait r02_high_elf 0 front
  draw_portrait r02_high_elf 0.6981317008 three_quarter
  draw_portrait r02_high_elf 1.5707963268 profile
  draw_portrait r02_orc_swap 0.6981317008 swap
  draw_portrait r02_high_elf 0.6981317008 masculine --table "Recipe=$d/tables/r2.bin"
  draw_portrait r02_high_elf 0.6981317008 nordic --table "Recipe=$d/tables/r3.bin"
' r02 "$D"
```

To recheck without any hardware draw, run these commands from the same workspace root.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/R02_continuum_recipe
target/lab/loft wgsl-check --forbid-holes --json "$D/stdlib/continuum" "$D/portrait.wgsl" "$D/probes.wgsl"
target/lab/loft check "$D/r02_high_elf.loft" --offline --json
target/lab/loft check "$D/r02_orc_swap.loft" --offline --json
```
