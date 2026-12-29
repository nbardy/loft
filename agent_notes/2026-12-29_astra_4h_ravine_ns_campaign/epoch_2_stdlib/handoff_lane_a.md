# Lane A · Opaque botany and chlorophyll

All six §2.1 structs and 26 function signatures match the frozen contract. The fixture calls all 26. Both libraries are binding-free. Their only import is `noise/value3.wgsl`, deduplicated by Loft. The legacy 589 lines of `gorge_flora.wgsl` are byte-identical (27,664 bytes, SHA-256 `32173086bac70f1b59108c33f92dea2a93918b08a1333269760af03f75ec4540`).

| WGSL scope | Raw lines | Nonblank | Unique trimmed nonblank incl. comments |
|---|---:|---:|---:|
| New rooted_sprays | 316 | 308 | 264 |
| Appended gorge_flora | 104 | 102 | 91 |
| Additions together | 420 | 410 | 353 |
| Both complete files plus value3 | 1,029 | 965 | 859 |

Against the old gorge_flora alone the transitive delta is +440 raw, +430 nonblank, +369 unique. The added source has 20 ascending smoothsteps and zero bindings, atomics, holes, derivatives, implicit sampling, discard or unguarded normalizations.

## CPU receipts

```sh
d=out/astra_4h_ravine_ns/epoch_2/lane_a
target/lab/loft wgsl-check --forbid-holes --json "$d/test_lane_a.wgsl"
target/lab/loft check "$d/test_lane_a.loft" --offline --json --precision f32
target/lab/loft check scenes/ravine_loft/ravine_loft.loft --offline --json --precision f32
target/lab/loft check scenes/north_shore_v7/north_shore_v7.loft --offline --json --precision f32
target/lab/loft wgsl-check --forbid-holes --json stdlib/botany/rooted_sprays.wgsl stdlib/botany/gorge_flora.wgsl
uv run --offline --no-cache --no-project --no-config "$d/verify_math.py"
node "$d/verify_geometry.mjs"
node "$d/verify_surface.mjs"
```

Every command exited 0. WGSL passed 1/1 fixture with five entries and 2/2 standalone libraries with no entries. JSON receipts are in the fixture directory. All offline checks returned `ok=true` with no diagnostics or spatial warnings.

| Receipt | Modules | det=true passes | Max shmem | Max storage/stage | CPU ms |
|---|---:|---:|---:|---:|---:|
| fixture.json | 3 | 3/3 | 0 B | 1 | 38.24 |
| ravine.json | 8 | 8/8 | 0 B | 0 | 201.26 |
| north_shore.json | 7 | 7/7 | 0 B | 0 | 121.39 |

- Fixture ABI `ccd2067d327e324449625b6a78829a098ff7d14fa35bbb036817bc0f60704d40`
- Fixture body `309c3d67ca0169175ae35b1c141b92a1803546fe79a61409ad6ee1307f04b754`
- CPU WGSL interpretation measured 918 positive-area triangles, zero sampled seam gap and maximum root-to-chord error 1.64e−8 m. Across 64 probes, HDR signs round-tripped including black, bark wrap error was zero and habitat differed from Lane C by at most 2.98e−7. Fixture-local `cpu.mjs` corrects the interpreter's unsigned shifts and products.
- Double-precision equations gave maximum bark slope error 4.06e−9 and wind residual 3.04e−11. Across all 256 chromas, shade reached 80–85.7143° and sun 78–85.7143°. D<3 is neutral and 4 maps to 3. Both sun examples matched (200,241,117) and (224,253,165).

## Integration

- `FloraVertex` has six named fields occupying eight words, reflected offsets 0/12/16/20/24/28, stride 32. Use full oct16×2 axes, amplitude in attr.x and identical `rs_bent` in both projections. Pass the normalized high byte as age, with the parent species there for organ 18.
- `rs_bough` has no species argument. Reserve high seed byte 6 for bamboo, 10 for redwood, 0 for crown/rim. The §2.4 keys for tips 12–17 already include the 1.44 blade multiplier. Pass shared Bishop seams to adjoining limb spans. Feather uses three triangular spans (nine faces) plus eight opposite-hand diamonds. Supply metric shoot height and signed height above mean water.
- Apply analytic bark or the material page once. Decode the unfiltered center tag before AA and use absolute RGB for lighting reads. Apply hue lock last on exposed living pixels. Scene wiring, GPU sign preservation, adapter rounding, motion and timings remain for integration. No GPU work ran here.
