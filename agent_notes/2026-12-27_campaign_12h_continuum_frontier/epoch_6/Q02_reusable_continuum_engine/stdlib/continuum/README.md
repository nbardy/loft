# Continuum imports

Import the modules a caller uses from this directory. Each file is independent and binding-free. The caller owns all tables, textures, entry points and dispatch dimensions. The two scenes use the same [schedule](../engines/continuum_hero_engine.loft) and [resolve functions](../engines/resolve.wgsl).

## SHA-256 and promotion matrix

Each row pins the bytes of one file, including comments and line endings. The CPU column identifies distinct callers run at full resolution. The next column lists additional callers whose scheduled entry points reach the module in the offline checks. An OPEN row still needs device parity and quiet timing evidence. No Metal runs are counted here.

| Module | SHA-256 | CPU replay | Additional offline callers | Promotion |
|---|---|---|---|---|
| `load.wgsl` | `886a6ddc984073a756faf0e71df3ad7dc422c2cc3ab2f5a72f616cfaa797be54` | portrait, world, D06 | M05, C05, L01, S02 | OPEN |
| `attachment.wgsl` | `5c2c3aaa302d3f3389d35f42751a03423b036271f740bfd1d97ba90dce71bbf0` | portrait, world | C05, R04, L01, S02 | OPEN |
| `water_film.wgsl` | `968b9421e92e86b4224f1e902c47690cca5251daf4e67bd0bf42ccf46f1d51a9` | portrait, world, M09 | S02, B07, D07 | OPEN |
| `section.wgsl` | `f17e6b4559b08c0b7c6b3b74e34b1f3955c14c7bb3023733cef006b2ffff0236` | world, M09 | L01 | OPEN |
| `implicit.wgsl` | `412acc57780b9b85dd29ac4931b455244dbd4ae0ce68e813a007c79f57a5121b` | world, D06 | L01 | OPEN |
| `corrective.wgsl` | `db161883a2de51872643577b6de872624e071a1c8c2726d3fcd5c879a2d680c5` | portrait, D06 | L01 | OPEN |

[imports.json](../../imports.json) records donor digests, ordered scene imports and table sizes. [consumer_matrix.json](../../consumer_matrix.json) identifies functions reached by each caller. Run `bash cpu.sh verify.py` from Q02 to compare the current bytes against both records.

## Calling conventions

- **Load** uses consistent caller lengths and dimensionless shortening. Pass the same rest chart and its posed chords to `load_metric` before applying the normal offset. `load_free` limits shortening to the available direction. The file matches E07, S02, D06 and L01 byte for byte.
- **Attachment** interpolates the same material point in one parent frame. Use the same units for both endpoints. `visible_chord` takes positive distance toward the eye. The file matches E07, S02 and L01 byte for byte.
- **Water film** combines M09, D07, B07 and S02. Feed receiver dose to `coverage`, `capillary` and `uptake`. Supply two slope widths to `highlight`. `film_fresnel(c)` uses 0.02037 at normal incidence. `film_reflectance(c,f0)` preserves K02’s 0.0204. `film_square` avoids a collision with the implicit module. The inventory returns litres and the propagation functions use metres and seconds. The staged D07 caller uses the shared `bell`, and B07 calls `film_square`.
- **Implicit** keeps D06’s compact C² cubic, analytic gradients and interval bounds. `restrictLine` returns the vertex, minimum, quadratic coefficient and tag. `extent` solves the support interval. Bound lanes are lower, upper, first endpoint and second endpoint. Reverse the first pair for negative weights. L01’s `implicit_bracket` encloses two supports and `implicit_tile8` accepts conservative projected radii including the blend margin. A parallel ray on a slab face stays inside. The scalar field is unsuitable for distance stepping.
- **Corrective** uses the D06 and L01 copy of N01 bytes `[24576,69888)` from `corrective.bin`, exactly 45,312 bytes (44.25 KiB, 2,832 little-endian `vec4f` rows). For term `k` in 0…11, read four-row blocks at `8*k`, `8*k+4` and `96+4*k` into `n01_product`. Group four drive rows and three product rows. For knot `i` in 0…95 and group `j` in 0…6, `n01_read` consumes columns starting at `144+384*j+i` with stride 96. Outputs are transverse mm, normal mm, radians and width mm. The weights SHA-256 is `24950ec2cb2354a79fe9b38b515d29302ab41444f9ad853e096f8e8544ce8be6`.

## Section queries

**L01 intervals** start outside with a forward unit direction and increasing distance in mm. Fill a zero-initialized `SectionEvents` using `section_event` or `section_band`, with owner, material and partner IDs. Process coincident signs together. Repeated `section_span(&q)` calls return 1 for an occupied span, 0 for done, −1 for unbalanced winding and −2 for overflow. Eight raw events fit. Discard an invalid query and trace exhaustively.

**M09 traversal** retains the full 764-line donor’s projected search, analytic pieces, exclusions and span logic. Its `SectionLine.d` points toward the observer and traversal proceeds in decreasing signed t. Multiply by `section_row(atlas,4).w` for mm. The caller supplies unfiltered `rgba32f` rows at 1024 texels per row. Each of the two 128 × 128 tile banks reserves one header plus 63 references per tile.

Call `section_bin_projected(atlas,&rows,tile,f)` with a function-local `array<vec4f,64>` and store the populated prefix. A negative header invalidates all partial references. `section_tiled_contact(atlas,bins,ray,low,tile)` then calls `section_first_contact` exhaustively. Use `section_atlas_span(atlas,ray,limit)` for cuts. See the [M09 caller](../../witnesses/M09/m09.wgsl) for the texture writes and the [world caller](../../world.wgsl) for direct use of the sweep and normal functions.
