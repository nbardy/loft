# GPU karst mesh baker · Wave 1 decision and Wave 2 contract

Astra-W1-1 · 29 December 2026 · inspected at `72e1bb98` · proposal for `stdlib/geometry/karst_mesh_bake.wgsl`

**Bake a closed boundary with known topology.** Give a cliff a returning lip, a bridge an actual tunnel and a boulder a different set of finite cleavage planes. Solve the base signed fields on charts, displace the charts in three dimensions and weld by integer address **before** evaluating the field. One invocation owns each final position. A second pass gathers the triangles around that vertex. Every view, root and light donor reads the same vertex and quad tables.

| Decision for Wave 2 | Consequence |
|---|---|
| Three recipes, two topologies and one pull path | Boxes for walls and cleaved blocks, a doubly periodic grid for a pierced solid. The passage survives a change of tier. No volume scan or allocation order enters the topology. |
| One scene layout dispatch, two library dispatches, all `pass … on load` | No CPU mesh build or readback in the render path. The bake needs no atomics, barriers, subgroups, `var<workgroup>`, derivatives or clocks. **0 LOC in `crates/`.** Require `det: true` and **0 B** workgroup memory on every entry. |
| One 32 B vertex per welded point and one 16 B index record per quad | The 42-piece reference layout gives **150,112 / 501,152 / 2,004,608 triangles**. Count **4.59 / 15.30 / 61.18 MiB** including scratch even if the runner retains it all. There is no 75 MiB scene ceiling. |
| Static density chosen by `MESH_TIER`, independent counts per piece | One algorithm on M4 and RTX. Increase a single shoulder's axis counts without changing the arch or the evaluator. Rebuild the layout and dependents on a structural edit. |

This is the high-resolution displaced-patch route. It covers a specified number of holes, ledges and blocks. It does **not** polygonize an arbitrary black-box field or discover topology changes. Wave 1 evidence below consists of source inspection, existing plates and small in-memory CPU calculations. The timing estimates in section 5 are hypotheses. Section 6 separates the CPU results from the tests still needed for compilation, replay, geometry and the finished pictures.

## 1. What exists and where to intervene

**Reference evidence.** [Terrain sections 1–2, 4](../../../docs/ravine/terrain.md) separates silhouette, attribute payload, local parallax and grain. [Architecture sections 1.1–1.3, 5](../../../docs/ravine/architecture.md) reports 49,468,587 index references in 104 P44 terrain draws in frame 3, 43,120,308 for P42 shadow solids and 11,674,605 for P47 mirrored terrain. The named overhang triangle buffer requested 18,867,648 B. Neither index width, unique cliff triangles, peak residency nor the upstream mesher can be recovered from those numbers alone. The archive contains bindings and shaders, no original Rust baker. The useful target is that a moving eye, a shadow and a mirror all see the rock interpose. A 22-step plus four-refinement carbonate search over 21–55 mm can only change relief within that outline.

### Existing machinery worth carrying forward

Paths in the tables are relative to the repository root. Line numbers refer to the inspected revision.

| Source | Implemented behavior | Reuse or missing contract |
|---|---|---|
| `stdlib/domains/bedded_rock.wgsl:35–120,152–170,175–315,317–341` | `br_bevel`, direction-dependent plane support, split crowns and tetrahedral `br_chips`, partly filled recesses, secondary spalls and an invertible bedding shear. `br_corner` corrects normals for the homogeneous support, radius change, unequal radii and shear. Integer-centred cube faces meet. `bedrock_anchor` follows the submitted diagonal. | Keep the beveled plane math, chip interpolation principle, joint semantics and exact roots. Form 3 already gives broken stone. `36r²` submitted corners for `12r²` triangles repeatedly evaluate shared points. This topology cannot create a through-hole. |
| `stdlib/domains/rock_bridge.wgsl:10–57,65–106` | Independent polygonal inner/outer distances, positive section scale, cross fracture, chipped soffit, wrapped ring, buried end caps. 96×64 quads, 36,864 corners, 12,288 triangles, separate root lookup. | Fern Bank already has a real passage. The sweep ends in two feet. The proposed block has a continuous buried sill connecting them, a closed through-bore and scalable inner, outer and end surfaces. Do not count the old capped sweep as genus one. |
| `scenes/fern_bank/cliffs.wgsl:4–49,51–129` | `split_bed` uses `.121x+y−.168z+.16a+.047b+.29` and three levels per 2.445 m. `face_cut` cuts three chip scales, slot, shelf and lips. The fall has a throat, projecting sill and tooth. `cut_shoulder` shears X by a function of Y,Z with determinant one. | A wall `x(y,z)` can overhang vertically, but a line parallel to X sees just one wall point. The rear has the analogous Z restriction. Compose two shears to turn the face back on itself. The bridge's shading chart at lines 22–30 approximates the cuts in `rb_surface`, omitting e.g. its `.018×grit` term. Share a single joint evaluator. |
| `scenes/fern_bank/grow.wgsl:39–125`, `banks.wgsl:21–100`, `valley.wgsl:25–98,113–155` | Two 144×192 wall grids, 128×96 rear, independent bridge. `living_rock` grows a real moss pad. 144 small 12²-per-face shelves use 746,496 corners. The toe gets a denser floor grid. `on_bar`, `anchor` and `shelf_site` seat against the actual triangles. | Keep deterministic placement and substrate contact. Separate overlapping pieces have no common welded boundary. A separate plant layer can change the silhouette. If it moves host vertices, do that before normal gathering and anchoring. |
| `stdlib/domains/plunge.wgsl:1–31,122–140,270–342`, `scenes/fern_bank/valley.wgsl:3–5` | Ballistic water, spray density, foam and slopes share a lip, width, reach and level. Fern Bank uses `(−.91,2.56,−11.50)`, .436 m and .732 m. | It supplies no solid. The scene owns a release constraint and keeps the carved sill and water in the same frame. Ravine has its own `LIP=(−.42,3.14,−17.4)` and .95 m width. |
| `stdlib/materials/karst.wgsl:130–205,263–292,300–355`, `scenes/fern_bank/surface.wgsl:102–205` | Separate crust height/gradient, shared habitat, footprint-filtered seams and pockets, lost slope energy, film and moss. | Retain bare rock between colonies. Reuse the local joint tuple and separate film. Filtered tilt and horizons cannot excavate a window. |
| `stdlib/sdf/sculpt.loft:6–35,319–342`, `shape_detail.loft:21–45,89–116,135–194` | Frame construction, smooth socket subtraction, absolute-value softening, plates, chisel, curvature masks and a returning fold. | Inherit sign and slope discipline. A warped fold is a signed field. Six distance taps on an arbitrary warped field do not give the curvature of the triangles. |
| `stdlib/sdf/fluted_lock.wgsl:1–24`, `pagoda_roof.wgsl:1–17` | A raised rib gets an independent closest point. Shell and fascia distances stay distinct. | Keep the inner reveal independent of the exterior and calculate both sides of a lip. These are shape examples, no mesh output. |
| `stdlib/mesh/mesh.loft:23–74`, `mesh_surface.wgsl:11–65`, `mesh_sweep.wgsl:9–97` | 24×24 sheets and 20×16 transported sweeps with common eye/shadow evaluation via `vertex_index`. | Reuse vertex pulling and separate projections. The expensive chart and displaced normals currently run per draw on those paths. |
| `stdlib/geometry/mesh_bake.loft:49–85,127–158`, `surface_nets.wgsl:44–86,100–130` | A real GPU Surface Nets extractor already exists. It consumes `SdfGrid`, averages crossings, projects on a trilinear interpolant, emits quads and finalizes indirect arguments. | The return values of `atomicAdd` at 69 and 116 choose row order. Even exact integer sums cannot make those addresses stable. The schedule reserves cubic worst-case storage. At 128³ the triangle table alone is `6·128³·16 = 192 MiB`. Keep this path intact for its users. |

[Loft stone section 3](../../../docs/ravine/loft-stone.md) explicitly dates its warnings to an earlier working copy. Both current scenes have pole fans. The old open-ring diagnosis and double-cavity line numbers must not drive this build.

### Current scene evidence and the first crop

- **Ravine.** [Gorge lines 6–63, 137–190, 203–291](../../../scenes/ravine_loft/ravine_gorge.wgsl) already bake `rgba32f` rest pairs on load. Two 120×80 walls, 64² rear, 48×32 spine sweep, six 40×33 and twelve 32×17 boulders, 72 small 12×9 cobbles and a 176×224 bed use 86,185 terrain records and 509,952 draw corners. The fourth norm applies only to rock 6. The hard maximum, `max(.65,k)`, periodic cuts and one-grid-step normal stencil can exaggerate a shoulder. Some long edges can also be contacts between pieces.
- **North Shore.** [World lines 55–80, 168–226, 295–359, 459–468](../../../scenes/north_shore_v7/world_passes.wgsl) and [site lines 130–137, 193–229](../../../scenes/north_shore_v7/site_common.wgsl) already have rake, planes, chipped relief, a buried toe, a shrine seat and a .34 facet mix. Six stones have 32 sectors × (19 side bands + one fan pair), twelve have 16 × (11 + one), together 12,288 triangles. `fault` repeats every `2/3.35 ≈ .597 m` vertically without warp. It drives displacement, pigment, roughness and visibility. `BEDDING_STRENGTH=.55` already reduced the tyre effect according to the [4C audit](../../2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md). Prevent regression by limiting cuts to one flank in the stone's own fabric. Keep the shrine level.
- **Filtering.** [Habitat pages lines 12–45, 54–79](../../../stdlib/materials/habitat_pages.wgsl) use one scalar footprint and a blended projection. At 720 high, 43° vertical FOV and **eye depth** 2.82 m, `fp=2z tan(21.5°)/(720√max(.12,|n·v|))` is 3.086 mm face-on and 7.967 mm at .15. Moss texels are 1 mm. The respective continuous mip requests are 1.076 and 2.444 after bias. The 96×32 nap in `habitat_bake.wgsl` adds directionality. Extra triangles alone cannot recover rejected frequencies.

**CPU check of the [archived cam1 view](../../../out/astra_4h_ravine_ns/final_renders/ravine_loft_cam1.png).** Projecting a possible plane switch onto the picture does not establish visibility. I reconstructed the 18 old boulder grids in double precision, including `rock_slot`, `grain3`, `stratum` and the fan-equivalent 00–11 triangles. I intersected 78 centre rays with those triangles and kept the nearest positive range. The ray is `normalize(f + tan(21.5°)·((x+.5−640)r+(360−y−.5)u)/360)` with `f,r,u` from `ravine_common.wgsl:66–76` at `cam=1,dolly=0`. Selected hits below are above water. This is a boulder-only approximation with no plants, walls, water, optical lift or post. The float hash and GPU rasterization can shift edge pixels.

| Pixel above → below, top-left origin | Rock index and range in metres above → below | Interpretation to test |
|---|---|---|
| (100,490) → (100,510) | 2 at 1.795 → 1 at 1.638 | Two rocks exchange visibility. |
| (300,460) → (300,490) | 2 at 2.010 → 1 at 1.554 | The near crown needs its own relief. |
| (400,470) → (400,490) | 3 at 2.186 → 1 at 1.523 | A single normal blend on rock 3 cannot remove the occlusion. |
| (500,440) → (500,490) | 3 at 2.313 → 3 at 2.214 | Dominant support changes from `f.z` to `f.x` across these triangles. Isolate a same-piece ridge here. |

Use a flat object-ID and linear-range pass to challenge this assignment first. The [parallel crease analysis](../wave1_helium/13_forensics_ravine_cam1.md) motivates testing rock 3. Protect **1, 2, 3 and cam2's 6** at hero density. Keep intentional occlusion, interrupt long regular ridges and give moss a physical edge. [North Shore cam0](../../../out/astra_4h_ravine_ns/final_renders/ns_v7_cam0.png) needs broad quiet facets around the lantern as a control.

## 2. Wave 2 interface and execution

The scene exposes `param mesh_tier: u = 1 in 0..2`. Treat it as structural. Pass that same value to the scene plan and library WGSL `override MESH_TIER: u32 = 1u;`. Evaluate counts in Loft at stage 0. A shader override cannot resize a table. Reject an out-of-range integer or a mismatch between the selected manifest and shader at scene validation, even if the host can clamp a parameter. The following is a proposed schedule fragment. The scene supplies `plan`, its descriptor constants and the draw shaders. The shared types and address functions may live in a binding-free `karst_mesh.wgsl` imported by both the baker and the reader. Keep the two compute entries in the requested file.

~~~loft
use wgsl "../../stdlib/geometry/karst_mesh_bake.wgsl" as kb override { MESH_TIER: mesh_tier }
use wgsl "terrain_plan.wgsl" as plan override { MESH_TIER: mesh_tier }
param mesh_tier: u = 1 in 0..2
fn terrain_quads(t: u) -> u = if t == 0u { 75056u } else if t == 1u { 250576u } else { 1002304u }
struct KarstPiece {
  first_v:u, first_q:u, flags:u, seed:u, nx:u, ny:u, nz:u, pitch:i,
  cx:i, cy:i, cz:i, sx:i, sy:i, sz:i, tan_half:i, sine:i
}
struct KarstPoint { x:i, y:i, z:i, chart:u }
struct KarstQuad { a:u, b:u, c:u, d:u }
struct TerrainVertex { x:f, y:f, z:f, ax:i, ay:i, az:i, shape:u, chart:u }

schedule terrain_load(q) {
  table(Pieces, row: KarstPiece, capacity: 42)
  table(RawRock, row: KarstPoint, capacity: q + 82u)
  table(RockQuads, row: KarstQuad, capacity: q)
  table(Terrain, row: TerrainVertex, capacity: q + 82u)
  pass terrain_plan on load writes [Pieces as OutPieces] {
    dispatch(plan::kb_plan, 1)
  }
  pass terrain_shape on load reads [Pieces] writes [RawRock as OutRaw, RockQuads as OutQuads] {
    dispatch(kb::kb_shape, (q + 209u) / 128u)
  }
  pass terrain_finish on load reads [Pieces, RawRock, RockQuads] writes [Terrain as OutTerrain] {
    dispatch(kb::kb_finish, (q + 209u) / 128u)
  }
}
~~~

Call `terrain_load(terrain_quads(mesh_tier))` before dependent passes in `Main`. Draw `vertices: 6u * terrain_quads(mesh_tier)` for this stream. Here `209=82+127`. Other inventories replace 42 and 82 with `piece_count` and `2·closed_box_count`. Scene constants are deliberately outside the generic library.

**Why this works with today's runner.** `authored_compute.rs:109–117,184–227,377–414,586–616` in `crates/loft-passes/src` checks integer capacities, dispatch extents in workgroups, linked entry profiles, reflected array stride, groups and aliases. Use `dispatch(alias::entry, groups)`. An unqualified string dispatch has different determinism provenance. `loft-parse/src/ast.rs:444` defaults passes to Det. Check the actual report instead of adding a fictitious `det: true` clause. `loft-runner/src/initialize.rs:19–46,188–197` and `encode.rs:676–722` give ordinary load triggers a first eligible encode and mark them done. The separate initializer-only load path can miss these passes in a timing capture. Include the first ordinary encode. Use static tables throughout and count scratch in retained allocation.

### WGSL records and callable surface

~~~wgsl
struct KarstPiece {
    first_v: u32, first_q: u32, flags: u32, seed: u32,
    nx: u32, ny: u32, nz: u32, pitch: i32,
    cx: i32, cy: i32, cz: i32, sx: i32, sy: i32, sz: i32,
    tan_half: i32, sine: i32,
}
struct KarstPoint { x: i32, y: i32, z: i32, chart: u32 }
struct KarstQuad { a: u32, b: u32, c: u32, d: u32 }
struct TerrainVertex {
    x: f32, y: f32, z: f32, ax: i32, ay: i32, az: i32,
    shape: u32, chart: u32,
}
struct KarstHit { p: vec3f, ng: vec3f, nf: vec3f, uv: vec2f, kc: vec2f, piece: u32, tri: u32 }

override MESH_TIER: u32 = 1u;
@group(1) @binding(0) var<storage, read> Pieces: array<KarstPiece>;
@group(1) @binding(1) var<storage, read> RawRock: array<KarstPoint>;
@group(1) @binding(2) var<storage, read> RockQuads: array<KarstQuad>;
@group(2) @binding(0) var<storage, read_write> OutRaw: array<KarstPoint>;
@group(2) @binding(1) var<storage, read_write> OutQuads: array<KarstQuad>;
@group(2) @binding(2) var<storage, read_write> OutTerrain: array<TerrainVertex>;
~~~

Exact signatures below omit bodies. `kb_plan` lives in the scene module with `@group(2) @binding(0) var<storage,read_write> OutPieces: array<KarstPiece>;`. Implement the common structs, boundary addressing and joint math once. The scene plan, shape and pull shaders must import only the resources and overrides they actually need. For a separate pull module bind `Pieces, RockQuads, Terrain` read-only at group 1 slots 0, 2, 3. When merging with an existing shader, assign free slots in that module once. Names must match the pass or its aliases. Keep the original flora bindings out of the separate rock draw.

~~~wgsl
@compute @workgroup_size(64) fn kb_plan(@builtin(global_invocation_id) g: vec3u)
@compute @workgroup_size(128) fn kb_shape(@builtin(global_invocation_id) g: vec3u)
@compute @workgroup_size(128) fn kb_finish(@builtin(global_invocation_id) g: vec3u)

fn kb_rank(d: KarstPiece, ijk: vec3u) -> u32
fn kb_unrank(d: KarstPiece, local_v: u32) -> vec3u
fn kb_quad(d: KarstPiece, local_q: u32, piece: u32) -> KarstQuad
fn kb_wall(d: KarstPiece, ijk: vec3u) -> vec3i
fn kb_bore(d: KarstPiece, ij: vec2u) -> vec3i
fn kb_block(d: KarstPiece, ijk: vec3u) -> vec3i
fn kb_joint(d: KarstPiece, xy: vec2i) -> vec4i
fn kb_warp(d: KarstPiece, p: vec3i) -> vec3i
fn kb_unwarp(d: KarstPiece, world_ticks: vec3i) -> vec3i
fn kb_vertex(d: KarstPiece, global_v: u32) -> TerrainVertex
fn kb_pull(vertex_index: u32) -> KarstHit
fn kb_anchor(piece: u32, face: u32, uv: vec2f) -> KarstHit
~~~

**Layout.** All storage members are four-byte scalars. Little-endian strides are 64, 16, 16 and 32 B respectively. `KarstHit` is a function value only. Flags bits 0–1 select Wall=0, Bore=1, Block=2, 3 invalid. Bit 2 enables weathering, bit 3 adds a yaw half-turn, bits 4–5 echo the tier, bits 6–15 are zero, bits 16–31 hold the scene's semantic ID. Keep the semantic ID independent of the descriptor slot. The seed is explicit and invariant across tiers.

| TerrainVertex offset | Payload and decoder |
|---|---|
| 0, 4, 8 | Rest XYZ in world metres. The canonical discrete surface is in ticks of `1/8192 m`. Store `f32(tick)·2⁻¹³` with `abs(tick) ≤ 2²⁴−1`. Conversion is exact. A single initial rounding of a real coordinate costs at most 61.036 µm. Each later rounded operation has its own error. |
| 12, 16, 20 | Exact signed integer oriented double-area sum of the incident triangles. Normalize after conversion to `vec3f` for `ng`. This retains the geometric vector, avoids a pole codec and leaves intentional hard shading to `nf`. |
| 24 | Low signed 16 bits are curvature in 1/256 m⁻¹. Decode with `extractBits(bitcast<i32>(shape),0u,16u)`. Upper 16 bits are UNORM cavity **amount**, zero in the clear. |
| 28 | `i + (j<<10) + (k<<20)` on the canonical parameter grid. Each axis ≤1023. Bits 30–31 encode Valid=0, LayoutError=1, EdgeBounds=2, Degenerate=3. A bore stores `(i,j,0)`. The face selects two axes after lookup, so a shared corner never needs competing UVs. |

Quad words in `(00,10,11,01)` order hold four global indices in their low 24 bits. A's high byte is the chart face, B's is the descriptor slot, C/D high bytes are zero. Always mask **before** indexing. Require `V ≤ 2²⁴` and at most 256 pieces per stream. The quad table is a storage fetch, never a native index buffer with embedded flags.

## 3. How to emit a closed mesh without a scan

### 3.1 Layout, dispatch and welding

For each piece let `X,Y,Z` be its three subdivision counts. For a box boundary define `Q=2(XY+YZ+ZX)`, `V=Q+2`. For a bore take `Z=0, Q=V=XY`. Each has `T=2Q` triangles, `E=3Q` undirected edges. The layouts are independent of the field samples.

1. **Plan.** Lane `p<P_count` reads scene constants for piece `p`. Sum the analytic `(V,Q)` of all smaller piece numbers, in order, to form `first_v,first_q`. At `P_count=42` this is only 861 earlier-piece visits. No lane reads another lane's output. A sum of class totals plus in-class offset gives the identical result. Emit exactly one descriptor per lane. Use bounded integer parameters for position, size and orientation, with no runtime trig. For more than 64 pieces launch `ceil(P_count/64)` groups. The scene owns the plan and capacity expressions.
2. **Shape.** Lane `g.x<V_total` finds the last descriptor with `first_v≤g.x` by upper-bound search over a strictly increasing list (at most six comparisons for 42). Set `l=g.x−first_v`. Decode the boundary coordinate and evaluate its position once. Write `OutRaw[g.x]`. If `l<Q_piece`, also write `OutQuads[first_q+l]` from address arithmetic only. The two extra box lanes still emit positions. `kb_wall`, `kb_bore` and `kb_block` return **base** ticks. A single exhaustive dispatch classifies the flags and sets the coefficients for `kb_warp`. Never read this dispatch's output.
3. **Finish.** A later dispatch with the same vertex bounds and descriptor search reads sealed `RawRock` and `RockQuads`. Each lane gathers its own incident triangles and writes exactly one `OutTerrain[g.x]`. The dispatch boundary supplies the global dependency. No vertex scatters to a neighbour. Keep every live word initialized and guard the padded tail before accessing storage.
4. **Validate.** Before a build, reject unknown kinds, nonpositive extents, inconsistent prefixes, tier mismatches, bad divisibility and sums exceeding capacities. In each entry check `arrayLength`, piece span and flags before indexing. For an invalid assigned lane write a zero payload with the named error bits and reject the fixture. Guard invalid neighbors and zero-area results too. Readers clip invalid primitives and diagnostics count them. A shortened capacity or wrong dispatch must fail the independent count audit even if no error row fits. Never truncate a component or silently choose a cheaper tier.

**Box rank.** `kb_rank` returns a local index. Add `first_v` once. With `A=(X+1)(Y+1)`, `L=2(X+Y)` and integer node `(i,j,k)` on the boundary,

~~~text
k=0 or Z    rank = [k=Z] A + i + (X+1) j
0<k<Z       rank = 2A + (k−1)L + p
            p = i                           if j=0
                X+1+i                       if j=Y
                2(X+1)+2(j−1)+[i=X]        otherwise, require i=0 or X
~~~

Thus `2A+(Z−1)L=Q+2`. Invert the first two planes by quotient and remainder. Otherwise divide `l−2A` by L for `k−1,p`. For `p<2(X+1)` take `i=p mod (X+1), j=Y·[p≥X+1]`. Else subtract `2(X+1)` and use `j=1+floor(p/2), i=X·(p mod 2)`. No floating equality or distance weld.

**Box faces.** Enumerate faces `−X,+X,−Y,+Y,−Z,+Z`. Face `f` fixes axis `a=f/2` at 0 or its maximum by parity. On a positive face take `b=(a+1)%3, c=(a+2)%3`. Swap b,c on a negative face. For `D=(X,Y,Z)` each face owns `D[b]D[c]` consecutive quads with b fastest. Subtract the preceding face areas to unrank. The oriented corner offsets in `(b,c)` are `00,10,11,01`. Their common rank function welds edges and corners. Winding follows `e_b × e_c`.

**Bore.** Face 6 has rank `i+Xj` with both axes reduced modulo their counts. Use the same quad order and wrap only the indices. There are no duplicate endpoint rows. In both topologies the two triangles are `(a,b,c),(a,c,d)`. A shorter-diagonal heuristic would change root semantics, so the split is fixed.

**Gather.** For a box enumerate only faces containing the node, in face order. For each, consider the four cell origins `(u−1,v−1),(u,v−1),(u−1,v),(u,v)` within its rectangle. For a bore wrap these four origins. Read each such quad once. Visit its two triangles in order and keep only triangles containing the lane's vertex. Cyclically rotate each to put that vertex first. Counting the outgoing edge of each rotated triangle visits every one-ring neighbour once. Interior valence is six, box corners and edges have at most eight by construction.

### 3.2 Exact arithmetic and adaptive detail

Use right-handed local metres with +Y up and +Z toward open air. The following equations define the **discrete** result. Integer positions are in ticks `S=8192` per metre. Fractions use `U=4096`. A length written in metres in an integer formula means round it to ticks once. Plane coefficients and counts are plain integers.

~~~text
R(n,d) = sign(n) floor((abs(n)+floor(d/2))/d)      d>0, halves away from zero
M(x,t) = R(x t,U)                                 multiply by a fraction
L(a,b,i,n) = a + R((b−a)i,n)                     interpolate endpoints
sat(t) = clamp(t,0,U)
ramp(x,w) = sat(R(U x,w))                         w>0
tent(x,w) = ramp(w−abs(x),w)
modp(x,n) = ((x % n)+n)%n                        nonnegative remainder
~~~

Use unsigned magnitude for the rounding bias, exclude INT_MIN, and validate every signed product/sum with a checked 64-bit CPU twin before lowering to i32. In particular bound magnitude of an operand times U by `2³¹−1`, keep centre translation out of local products and prove the area bounds below. Seed additions and hash arithmetic are intentionally modulo 2³². For negative inputs, `bits` is `bitcast<u32>`. Spell integer powers as multiplies, never float `pow`. Use explicit vector components for integer cross products. The only float math in the bake converts ticks to an exact dyadic position. Existing `br_wave`, `rb_turn`, filtered texture samples and float normalization stay off this exact path. This is a new integer implementation of the inherited geometric principles. It does not promise identical images across different drivers.

**Faceted field.** Import the existing `hash_u` mixer from `stdlib/noise/value3.wgsl:2–5`. The lattice interpolant below is the triangular analogue of `br_chips`. All hashes take u32 bit patterns, including for negative cells. For integer `a,b`, seed `s` and positive power-of-two period `λ`,

~~~text
u = a + R(b,4) + (s & (λ−1))
v = b − R(a,4) + ((s >> 16) & (λ−1))
r = modp(u,λ)             t = modp(v,λ)
i = (u−r)/λ               j = (v−t)/λ
H(i,j) = i32(hash_u(s XOR (bits(i)·0x8da6b343) XOR (bits(j)·0xd8163841)) >> 19) − U
a0 = H(i,j)               a2 = H(i+1,j+1)
a1 = H(i+1,j) if r≥t, otherwise H(i,j+1)
N(a,b,s,λ) = R((λ−max(r,t))a0 + abs(r−t)a1 + min(r,t)a2, λ)
~~~

The weights sum to λ. `−4096≤N≤4095`, including at negative lattice boundaries. The diagonal is continuous before rounding. Break alignment across octaves by swapping the two arguments for odd j. Define `P=16384` for wall and bore. For a block let `P` be the largest power of two ≤ `clamp(4·min(sx,sy,sz),2048,16384)`. Use `h=d.pitch` in ticks. The reference plan uses the following nominal pitch, with ceiling division for every fraction.

| Piece | h |
|---|---|
| Wall | `max(2sx/X,(sy+2S)/Y)` |
| Bore | `max(18·max(sx,sy)/X,8·max(sx,sy,sz)/Y)` |
| Block | `max(2sx/X,2sy/Y,2sz/Z)` |

~~~text
λj = P >> j,  j=0…5
gj = ramp(λj−2h,2h)
sj = hash_u(s + 0x9e3779b9·(j+1))
C(a,b,s) = Σ M(M(R(λj,16),gj), N(ordered(a,b,j),sj,λj))
~~~

Skip zero weights. The unfiltered upper bound on the summed amplitude is `63P/512`, or 246.094 mm for P=2 m. This gate is a sampling heuristic for piecewise-linear chips, not a spectral proof. Nominal pitch is not the length of every final edge. The profile grid further concentrates rows near the lip. A single pitch per piece prevents a chart seam from changing the octave set. Density stays fixed as the camera moves. To refine a connected part change its shared axis counts, never just one face's edge.

### 3.3 Three base surfaces

**Wall.** Start on the boundary of `[−sx,sx] × [−2S,sy] × [−sz,0]`, `sy>9S/8, sz≥3S/2`. Use L along X and Z. Along Y use piecewise L on these pairs of chart row and height. Require Y divisible by 16.

~~~text
row      0       3Y/16      4Y/16      5Y/16     6Y/16       Y
height  −2S        0         3S/16       3S/4       9S/8       sy
~~~

In continuous coordinates this base is the zero boundary of the maximum of six signed plane distances. `F<0` inside. The warp below creates an underside with a return. Rotate the same local chart to either bank. Keep the exposed side's +Z toward the channel. The rear release is an authored landmark, with its origin, bed tilt and any support constraints resolved before baking.

**Block.** For each axis form `D_a=L(−U,U,i_a,N_a)`, so `max(abs(D))=U`. Use axial planes in order `+16e_x,−16e_x,+16e_y,−16e_y,+16e_z,−16e_z` followed by 12 oblique planes. For axis `a=0,1,2` take `b,c` cyclic. For `k=0…3` choose signs `σ=2(k&1)−1, τ=2((k>>1)&1)−1` and `m=hash_u(seed+101+4a+k)`. The normal coefficients in cyclic order are

~~~text
A[a] = σ (11 + (m & 3))
A[b] = τ ( 9 + ((m >> 2) & 3))
A[c] = ((m >> 4) & 7) − 3
~~~

Cast masked bits to signed before subtraction. In normalized coordinates `p=(x/sx,y/sy,z/sz)` the sharp field is `max_j(dot(Aj,p)−16)`. Each term divided by `length(Aj / radii)` is a signed plane distance in metres. In the sharp case a ray has a closed-form first outward root. Give the plane switches a small finite bevel using the `br_bevel` polynomial, keeping the rest of each plane flat.

~~~text
B(a,b) = max(a,b) + R(max(0,U−abs(a−b))²,4U)
m = fold B over dot(Aj,D) in the stated order, starting with the first term
q_a = R(16 U D_a,m)
p0_a = M(s_a,q_a)
~~~

Here `m≥16U`, `abs(16 U D_a)≤268435456`. The smooth support defines the homogeneous field `F(p)=ρ m(U p/ρ)/(16U)−1` for `ρ=||p||∞>0`, `F(0)=−1`, with the real-valued version of B. Its radial root precedes the two explicit rounding steps above. There is no latitude pole or global ellipsoid blend. On an axial ray the axial plane wins by at least 2U and the unweathered coordinate is exactly its half extent. At `D=(U,U,0)` one positive oblique plane contributes at least 20U, so each of those normalized coordinates is at most `3277/U`. A face centre, shoulder and cut corner are distinct even with all noise off.

**Bore.** Use `X` divisible by 8 and `Y` divisible by 4. The following example inside and outside polygons are CCW around the local origin. Their coordinates multiply `(sx,sy)/8` componentwise with R. Take `sx=sy=S, sz=3S/4` for the control.

~~~text
I = [(8,0),(6,7),(1,10),(−6,8),(−9,0),(−8,−8),(0,−9),(7,−8)]
O = [(16,0),(13,12),(2,17),(−11,15),(−17,0),(−16,−13),(0,−15),(15,−14)]
~~~

For CCW polygon A define `d_A(p)=max_e dot((e.y,−e.x),p−tail(e))/length(e)` over directed edges e. The solid field is `max(d_O,−d_I,abs(z)−sz)`. X indexes the eight equal-count perimeter sectors. Use integer L from vertex `floor(8i/X)` to its successor, including wrap, with `i mod (X/8)` in-sector. For that sample the Y loop traverses four strips of `Y/4` cells each, using L on the endpoints

~~~text
(O,+sz) → (I,+sz) → (I,−sz) → (O,−sz) → (O,+sz).
~~~

Unranking a bore is `i=l%X, j=l/X, k=0`. The first strip faces +Z, the second into air in the bore, the third −Z, the fourth outward. The minimum signed determinant of the perimeter tangent and inward spoke over the four corners of each unscaled front sector is 38 in polygon units². The bilinear determinant is affine in the two parameters, so the continuous front map stays oriented. Recheck the rounded triangles. Bury the lower connector below the floor and preserve a ray corridor through both reveals. The bridge is a single genus-one component. No black alpha mask, disconnected lintel, end cap or rear wall may fill the path.

### 3.4 A folded ledge, an interrupted fault and one material joint

All operations below use local ticks. The weathering flag switches off fine cuts, secondary shear and bed dip for analytical controls. The wall's fold remains. Let `x,y,z` be the base point. Define `kb_joint` on **base** `(x,y)` so every z in a column receives the same first shear. Use `s=d.seed`, `a=N(x,0,s+17,P)`, `b=N(x,0,s+31,P/2)`.

~~~text
ybed = y + M(P/32,a) + M(P/128,b)
wall/bore     d0 = closest signed residual of ybed to {0,4514,13361} mod 20029
block         d0 = ybed − M(R(sy,4), i32(hash_u(s+3)>>19)−U)
open = ramp(b+U/2,U)
fill = ramp(a+U/2,U)
wear = sat(U/2+R(a−b,4))
k = min(sx,2S)
window = tent(x−R(k,4), k)
open = M(open,window)
J = (d0,open,fill,wear)
~~~

For each level l the residual is `modp(ybed−l+10014,20029)−10014`. Choose the smallest absolute residual, earlier level on a tie. These ticks approximate Fern Bank's succession. On loose stone one displaced, finite joint replaces every repeated world-height ring. Opening vanishes outside the window. The Z cut translates an entire column. On paired front and back points this first shear moves the two surfaces together, preserving column thickness. The second shear, dip and projection can still produce a visible ring, so check the final contours. Add one younger, arrested diagonal cut.

~~~text
w = P/16
gain = ramp(2w−2h,2h)
slot = M(M(tent(d0,w),open), U−M(3727,fill))
trace = x − R(3y,8) + M(P/32,b)
crosscut = M(tent(trace,w),tent(y−P/8,P/4))
D(x,y) = C(x,y,s) − M(M(R(P,12),gain),slot) − M(M(P/16,gain),crosscut)

lip(y) = clamp(4y,0,3S/4) − clamp(2(y−3S/4),0,3S/4)
extent(x) = ramp(3S−abs(x),S)
z1 = z + M(lip(y),extent(x)) + D(x,y)
x1 = x + R(C(y,z1,s+811),3)
y1 = y − R(3 max(0,z1),4) + M(x1,−496) + M(z1,688)
~~~

Only the Wall uses the lip and the `−3/4` droop. Bore and Block set both terms to zero. With weathering disabled take D, the secondary C and both dip terms as zero. Compute per-kind coefficients once at the dispatcher. The base handlers themselves need no type tests. A placement rotation may be specified by the integer pair `(T,B)=round(U·(tan(θ/2),sin θ))`, `|θ|≤π/2`, supplied by the scene. Apply `x←x−M(z,T)`, `z←z+M(x,B)`, `x←x−M(z,T)` in sequence to `(x1,z1)`. Apply the optional XZ half-turn and add the integer centre. This convention sends local +X toward +Z for a positive yaw.

**Inverse and proof.** Undo translation and half-turn, then undo the three yaw shears in reverse order with opposite signs. Subtract the known Y displacement using `x1,z1`, then X using `y,z1`, then Z using `x,y`. This recovers the exact integer base vertex. In real arithmetic every shear `p↦p+eᵢ f(p_others)` has determinant one wherever differentiable and inverse by subtraction. Even at a kink the map stays one-to-one. The composed field is `F_base(warp⁻¹(p))`, with negative interior. Its magnitude is **not** a certified sphere-tracing step. This proof does not cover the straight chords between rounded samples. Validate the final triangles separately.

**Three-hit witness.** On a clean wall at x=0, z=0 before warping, `0<y<3/16 m` gives `(y1,z1)=(−2y,4y)`. Its front normal is `normalize(0,−4,−2)`. At `y1=−3/16 m` a ray toward −Z crosses the front at `z1=.75,.375,0 m`, then exits the back at `−sz/S`. The middle hit faces down and toward the wall. A single-valued height map along Z loses two crossings. A crest ray at `z1=.375 m` directed upward from below the lip meets the down-facing surface before the crown. The grid includes all fold knots at every tier.

## 4. Geometry, chart and material handoff

### 4.1 Finish from the submitted surface

For the cyclically ordered triangle `(p,q,r)` in ticks set `e=q−p, f=r−p`. Accumulate `A=Σ(e×f)`, `E=Σe` and `D₂=Σ dot(e,e)`. The sums run over incident triangles. The vertex stores A exactly. The reader's two geometric normals are `ng=normalize(vec3f(A))` and `nf=normalize(cross(q−p,r−p))` for the actual triangle. Use the latter for plane tests and a flat facet diagnostic. Keep ng for habitat and continuous bevels. Do not flip a misoriented triangle to conceal a winding defect.

For the packed statistics, scale A by a common binary shift until its largest absolute component is in `[8192,16383]`. Right-shift magnitudes and restore signs, or left-shift for small values. Call this vector B. Compute `m=floor(sqrt(dot(B,B)))` by 16 fixed unsigned integer square-root steps, `nᵢ=R(U Bᵢ,m)`. A zero A, zero face cross product, missing ring or zero D₂ is an error.

~~~text
H = −dot(n,E)
κ = 2S H / (U D₂)                         signed normal curvature proxy, 1/m
K = clamp(R(1024 H,D₂),−32767,32767)       Q8.8, positive convex
c = max over e of R(max(0,dot(n,e)), abs(ex)+abs(ey)+abs(ez))
C = R(65535 c,U)                           UNORM16, positive concave
shape = (bits(K) & 65535) OR (u32(C) << 16)
~~~

A sphere of radius R metres has `−2 n_unit·e = |e|²/(S R)` in ticks with the exact radial normal, hence `κ=1/R` before discretization. This is a directional average on an irregular ring. C measures the steepest neighbouring rise in the L1 metric, **not** hemispheric visibility. Use it for shelter, deposits and the probability of growth. Keep physical shadowing separate.

**Integer proof.** Require `max(abs(edge component))≤8192` ticks on every edge, including the diagonal. Check before multiplication. With at most eight incident triangles, `|Aᵢ|≤16·8192²=1,073,741,824`, `D₂≤24·8192²=1,610,612,736`, `|H|≤24·4096·8192=805,306,368`. Also `dot(B,B)≤3·16383²`. Do **not** form `1024 H` in i32. For `a=abs(H), b=D₂` take unsigned `q=a/b,r=a%b`. If `q≥32` saturate. Otherwise repeat ten times `r←2r; q←2q+[r≥b]; r←r−b[r≥b]` in that order, then add `[2r≥b]`, clamp and restore sign. Twice the remainder fits u32. For the other products use the preflight bound in section 3.2. Extract `C` with `shape >> 16u`, multiply by `1/65535`, and divide the signed K by 256 when forming `kc`.

### 4.2 Pull, unwrap and attach

For vertex index v use `q=v/6, t=2q+[v%6≥3]` and local corner `[0,1,2,0,2,3][v%6]`. Decode face and piece from the **quad**, never from an interpolated ID. For a box read the two grid coordinates selected by the face's b,c axes, divided by `D[b],D[c]`. Thus the same corner can have valid UVs in three local charts. For the bore reconstruct the corner from the quad's 00 indices plus its unreduced offset before dividing by X,Y. E.g. the last U interval interpolates `(X−1)/X → 1`, never back to 0. Repeat only after interpolation. Use flat integer IDs and perspective-correct rest attributes.

A single global nonsingular 2D flattening of a closed boulder is impossible. The seamless contract is an **atlas with exact transitions**. Keep the common integer coordinates on box edges. Neighbour charts select their own axes from them. Metric pigment, fissures and roots live in continuous 3D rest space. A 2D atlas texture needs gutters filled from the adjacent chart with its actual edge order. Never mix two UV pairs before sampling. For triplanar material weights take `w_i=n_i⁴/Σn_j⁴`, whose denominator for a unit normal is at least 1/3. Mix projected gradients in one tangent frame. The surface remains continuous at the three-way tie.

For `kb_anchor` use the owning face rectangle and grid sizes `(Nu,Nv)`. Clamp box UVs, take positive fractional parts on a periodic bore. Let `st=uv·(Nu,Nv)`, `ij=min(floor(st),(Nu−1,Nv−1))` and `(s,t)=st−ij`. Resolve the same quad as the raster path.

| Address | Triangle and ordered weights |
|---|---|
| `s≥t`, including the diagonal | `(a,b,c)` with `(1−s,s−t,t)` |
| `s<t` | `(a,c,d)` with `(1−t,s,t−s)` |

Interpolate **stored** positions, normalized vertex normals and decoded K,C. Normalize the weighted normal, preserve the flat triangle normal and return `tri=2q+[s<t]`. An anchor at an exact periodic endpoint uses the first cell. A ceiling root uses the underside chart or the correct folded row. Never reproject it to the topmost height. Tier changes rebuild the face/UV-to-triangle relation from semantic anchors.

**Practical material boundary.** Use `kb_unwarp` to evaluate `kb_joint` at the original substrate coordinate. At vertices this is exact. For a continuous sample use the real extension of the same piecewise equations in the material or interpolate the local chart and evaluate the joint there. Convert `(d0,open,fill,wear)` to `(d0/S,open/U,fill/U,wear/U)`. The first component is a signed bed ordinate. For a physical seam width use `d_m=(d0/S)/max(ε,||∇_world(d0/S)||)` and project the corresponding unit gradient into the tangent plane. Compute the gradient of the continuous extension through **all** inverse shears, or use symmetric metric taps on the same residual branch. At a nearest-level switch choose the nearer seam first and hold its level for the taps.

`karst` currently assumes a mean dip internally (`karst.wgsl:202–207,263–268`). For exact joint tilt, rotate the mineral frame to the local bed or pass the actual seam gradient to an additive helper. Feeding just the tuple preserves placement but leaves an approximate tilt. Keep gravity, water clearance and humidity in world space. Retain the existing `karst_habitat` contract for both growth and shading, use a shared smooth normal for texture weights, and put physical moss clusters on `kb_anchor` points. A folded moss pad that changes the substrate must be part of the position pass, then rechecked.

The mesh owns the opening, shape chips and silhouettes. `karst_crust` owns separate millimetre relief. An unresolved term can enter a filtered material as a residual only once. For a common slope model with geometry gain g use `(1−g)s` as the missing slope and `(1−g)² Cov(s)` for its variance. Do not add a second full-strength copy. Combine moments in one basis and fold lost variance once, `r_eff⁴=r⁴+½ tr(Cov)`. Keep the film's slope and visibility separate. For a grazing crop compare the current scalar mip with a major-axis multi-tap footprint at fixed geometry. A colour change cannot be counted as mesh relief.

### 4.3 Migration hazards

- **Scene ownership.** Replace the old draw ranges, including shadow, instead of appending both shells. In Ravine the replaced pair interval is `[39424,78080)` (231,936 corners). Keep the floor, small cobbles and branch records. If compacting the remaining draw, map a new pair `j≥39424` to old pair `j+38656`. In Shore the two groups cover `[24576,30720)` (36,864 corners). Preserve the different old eye and shadow endpoints and skip these pairs in both. Shore takes the block recipe for its own inventory. The reference gorge's wall and arch are not mandated Shore objects.
- **Roots and water.** Preserve the semantic rock permutation at `ravine_gorge.wgsl:6–33` and `north_shore_v7/site_common.wgsl:193–228`. Reauthor `understory.wgsl:32–51` and `planting.wgsl:149–157,367–383,411–434` to piece/face/UV. A longitude is not a cube U. For an old seed site use a nearest-point query against that same piece's triangle set, breaking squared-distance ties by smaller triangle ID. Persist the face coordinates, then use `kb_anchor`. Keep Shore rock 0's level shrine seat and buried toe as scene constraints applied **before** finish. Reject a floating base. Match the wave obstacle centres and validate the water contour. Ravine's `ravine_water_and_post.wgsl:140–156` still uses a bed-only meniscus. A pale waterline sliver may survive a perfect mesh.
- **Transport.** A radial proxy in `ravine_gorge.wgsl:322–365` or `world_passes.wgsl:235–248` cannot represent a returning wall or bore. Use actual triangles for shadow, mirror, submerged and coverage passes. Share their triangle reader with a coverage implementation like `fern_bank/transport.wgsl:21–65`. Keep a zero-rank empty check before subtracting one. The 10+22 bit ranking requires `sum(all registered triangles)≤4,194,303`. Tier 2 leaves **2,189,695** IDs for everything else. [Existing Fern Bank](../../../docs/ravine/loft-fern-bank.md) has only 511 free. Never append here. Replace ranges and recount or split coverage streams and resolve their winning ranks with an explicit stream/ID tie-break. The packed rank belongs to transport, independent of the baker's index width.
- **Spillway.** Reserve the water path in the scene plan. At the release, align a grid break to the authored lip, suppress disruptive chips inside the release width with a continuous transition, and constrain the outlet row to the same water datum. Check for a connected aperture with the actual triangles. Keep a protruding side tooth outside this corridor. Carry the true rest Y through optical lift and apply apparent height only to camera projection. Keep any site-specific tooth, shrine and placement code out of `crates/` and out of the generic shape handlers. A site modifier beyond the stated invertible warps needs its own inverse or retained pre-modifier chart and the same fold tests.

## 5. MESH_TIER allocation and cost

This is one budgeted **rock-only** reference inventory. The scene manifests own transforms, seeds and class assignments. The class order below is the binary-search order. Blocks with dimensions r³ use r subdivisions on each of three axes of the boundary, with zero interior cells emitted. Ultra doubles each High axis. Counts are integers, independent of rejection, camera and seed.

| Piece slots | Count | Tier 0 Fast M4 | Tier 1 High M4 | Tier 2 Ultra RTX | T0 / T1 / T2 triangles, class total |
|---|---:|---|---|---|---:|
| 0–1 side walls | 2 | 88×48×8 | 160×96×12 | 320×192×24 | 42,496 / 147,456 / 589,824 |
| 2 rear wall | 1 | 64×48×8 | 112×80×12 | 224×160×24 | 15,872 / 45,056 / 180,224 |
| 3 pierced arch | 1 | 112×48 | 192×80 | 384×160 | 10,752 / 30,720 / 122,880 |
| 4 rock 2 | 1 | 48×32×44 | 88×56×80 | 176×112×160 | 20,224 / 65,792 / 263,168 |
| 5–6 rocks 1, 3 | 2 | 36×24×32 | 64×40×56 | 128×80×112 | 22,272 / 67,072 / 268,288 |
| 7 rock 6 | 1 | 40×24×36 | 72×44×66 | 144×88×132 | 13,056 / 43,296 / 173,184 |
| 8–21 other stones by ascending ID | 14 | 10³ | 20³ | 40³ | 16,800 / 67,200 / 268,800 |
| 22–41 broken ledges | 20 | 6³ | 12³ | 24³ | 8,640 / 34,560 / 138,240 |

| Tier | Quads Q | Welded V | Edges E | Triangles | Draw corners | Groups per shape or finish | Idle tail |
|---|---:|---:|---:|---:|---:|---:|---:|
| 0 | 75,056 | 75,138 | 225,168 | 150,112 | 450,336 | 588 | 126 |
| 1 | 250,576 | 250,658 | 751,728 | 501,152 | 1,503,456 | 1,959 | 94 |
| 2 | 1,002,304 | 1,002,386 | 3,006,912 | 2,004,608 | 6,013,824 | 7,832 | 110 |

With `41` genus-zero components plus one genus-one component, `V−E+T=82`, `V=Q+82`. Raising a single box X count by one costs `ΔQ=2(Y+Z), ΔT=4(Y+Z)`. Raising a bore X by eight costs `ΔT=16Y`. This is the granular control. Maintain the shared count at both sides of every seam. Recompute suffix bases, groups, capacities and draw counts together. An old descriptor address is not stable across tiers.

| Tier | Vertex B | Quad B | Plan B | Scratch B | Mesh + plan MiB | All four tables B / MiB |
|---|---:|---:|---:|---:|---:|---:|
| 0 | 2,404,416 | 1,200,896 | 2,688 | 1,202,208 | 3.441 | 4,810,208 / 4.587 |
| 1 | 8,021,056 | 4,009,216 | 2,688 | 4,010,528 | 11.476 | 16,043,488 / 15.300 |
| 2 | 32,076,352 | 16,036,864 | 2,688 | 16,038,176 | 45.887 | 64,154,080 / 61.182 |

`B_mesh=32V+16Q+64P_count`. `B_alloc=B_mesh+16V`. MiB means 2²⁰ bytes. The largest individual binding is 30.590 MiB. An expanded Tier 2 corner table would be **183.53 MiB** at 32 B per corner, beyond Loft's portable 128 MiB binding (`crates/loft-ir/src/execution.rs:22`). Check actual adapter limits, reflected storage slots per stage, u32 byte products, dispatch dimensions and the transport ID space. A library bake uses three storage bindings in shape and four in finish. Account for any fixed group-0 storage plus other resources after linking. For larger inventories partition at whole components and rebase indices per draw. The table totals exclude the old bed, plants, textures, shadows, material banks, GI, render targets, driver overhead and readback. If retained, count them separately. A prior scene target of 75 MiB is explicitly superseded here.

### Timing hypotheses, milliseconds

These are **planning assumptions** for a falsifiable first run, with no device measurement or advertised peak rate implied. Units below are decimal. For a simple implementation, count one raw centre read per vertex, four 16 B reads per quad (one by each corner), and two raw neighbour reads per incident triangle per vertex. Each triangle is visited by three lanes.

~~~text
shape writes             16V + 16Q
finish reads and writes  16V + 4Q·16 + 6Q·2·16 + 32V
B = 64V + 272Q           25,224,064 / 84,198,784 / 336,779,392 bytes
t_bake = τ + V/(10⁶r) + B/(10⁶b)
t_pull = 12Q/(10⁶c)
~~~

τ covers one short plan and dispatch costs. r is assumed million finished vertices/ms for arithmetic, b is effective GB/s for these logical accesses and c is assumed million pulled corners/ms. B excludes descriptor searches, cache-line amplification, caching and spills. The additive model ignores overlap and folds those effects into effective rates. `t_pull` is the **gross** eye plus shadow vertex budget, without fragment work, old draw subtraction, other views or a guarantee of linear scaling.

| Device scenario | Assumed (τ, r, b, c) | Tier 0 bake / pull | Tier 1 bake / pull | Tier 2 bake / pull |
|---|---|---:|---:|---:|
| Apple M4 Metal | .075, .10, 50, 1.2 | 1.33 / .75 | 4.27 / 2.51 | 16.83 / 10.02 |
| RTX 4080 SUPER Vulkan | .045, .40, 240, 4.0 | .34 / .23 | 1.02 / .75 | 3.95 / 3.01 |
| RTX 4090 Vulkan | .045, .55, 320, 5.5 | .26 / .16 | .76 / .55 | 2.92 / 2.19 |

**Expected steady bake dispatch count and cost are zero.** Geometry reads recur in each draw. Start with Tier 1 for the picture comparison and Tier 0 for the M4 throughput control. A full Tier 2 M4 submission risks consuming most of the frame on vertices. On a clean device time separately the bundle/pipeline setup, first ordinary encode with the three load passes, first draw, then steady draws. Match labels to actual executed commands. Record adapter, backend, overrides, allocation, cache state and contention. Use 20 new instances for warm-pipeline bake p50/p95 and at least 60 steady frames per view at 1280×720, fixed time and `f32`. Use the project's GPU lock and exclusive zero-contention timing lane only in a later GPU-authorized wave. Do not compare the old contended Ravine timing with a clean result. If clean median bake or isolated pull exceeds twice the forecast, reject the model and measure descriptor loads, integer divisions and repeated corner fetches separately. This table is not a frame-rate receipt.

## 6. CPU falsification and stop conditions

### Checks completed for this note

An in-memory JS enumerator used the address equations above. It traversed **one representative per class and tier** (24 grids, 793,642 vertices and 1,587,200 triangles, excluding multiplicities), plus a 2×3×4 boundary control. For each vertex it checked `rank(unrank(i))=i` and nonzero incidence. For every directed triangle edge it found exactly one reverse. Observed valences were 4–6 for box grids, 6 for bores. The 2×3×4 control gave V=54, T=104, χ=2. These results validate the combinatorics, independently of any WGSL.

A separate CPU position calculation used the stated discrete equations, seed 17, weathering on, zero centre, identity yaw, no site modifiers. The six fixtures below at all three tiers covered **1,490,592 triangles**. Every triangle had nonzero area. Every quad's two oriented normals had positive dot product. All 18 meshes had positive signed volume. Side p95 uses lengths `(ab,bc,cd,da)` for each quad. All-edge p95 adds `(ac,ac)` to that list. Both count with multiplicity, sort the whole piece, select zero-based element `floor(.95 n)` and report millimetres. The max column covers every edge including diagonals, in ticks. These observations do not establish absence of intersections between nonadjacent triangles.

| Fixture, (sx,sy,sz) in metres | Side p95 mm, T0 / T1 / T2 | All-edge p95 mm, T0 / T1 / T2 | Max abs component, T0 / T1 / T2 |
|---|---:|---:|---:|
| Side wall (12.7,12,2) | 367.78 / 184.96 / 92.99 | 442.37 / 232.31 / 116.88 | 3358 / 1765 / 917 |
| Bore (1,1,.75) | 133.99 / 78.13 / 39.12 | 179.79 / 106.32 / 53.05 | 1798 / 1071 / 540 |
| Block 2 (1.6704,1.0368,1.5264) | 70.48 / 38.96 / 19.50 | 96.90 / 53.56 / 26.84 | 821 / 475 / 248 |
| Block 1 (1.2064,.7488,1.1024) | 69.85 / 39.90 / 19.96 | 94.68 / 54.53 / 27.33 | 773 / 505 / 268 |
| Block 3 (1.0904,.6768,.9964) | 63.16 / 36.10 / 18.08 | 85.76 / 49.35 / 24.71 | 775 / 472 / 247 |
| Block 6 (1.4152,.8784,1.2932) | 73.22 / 40.20 / 20.19 | 101.17 / 55.82 / 27.99 | 853 / 530 / 266 |

**Where 4 cm holds.** After rounding radii and taking ceilings, Tier 1 pitches for rocks 2, 1, 3 and 6 are 313, 323, 292 and 328 ticks. The last is 40.039 mm. Three of four side p95 values meet 40 mm. None of the four all-edge p95 values do. Tier 2 brings all four below 28 mm. For tighter crops, double the affected hero's three counts, budget the extra quads explicitly and remeasure. The 40 mm criterion is a diagnostic, not a global restriction. The clean wall witness at x=0 returned the same four Z ticks `6144,3072,0,−16384` at all three resolutions.

### Wave 2 acceptance procedure

Implement an independent CPU oracle in `tools/loft-verify/` when code work opens. Follow the [Fern Bank probe/scorer split](../../../scenes/fern_bank/verify/README.md). For every tier run the analytical controls, the seed-17 fixtures, `seed ∈ {0,1,65535,0xffffffff}` on reduced components and all production descriptors. Fail by piece, node, triangle, equation and observed value. A screenshot is insufficient for these checks.

1. **Manifest and byte layout.** Generate the high-precision counts from the dimension table without reading shader prefixes. Assert the exact row totals, byte sizes, final offsets, 128-lane group counts and tails above. Decode little endian `<7I9i` for the plan, `<4I` for quads, `<3iI` for scratch and `<3f3i2I` for vertices. Verify every chart bit, valid flag, masked index and semantic ID. Check that every live output address has exactly one owner. A fixture with X=1024, Y=47 on a wall, a bore with X=111, bad tier, capacity minus one, or a total transport ID of 4,194,304 must be rejected before render.
2. **Arithmetic.** Run the reference with wide checked products. Require no signed overflow or invalid divisor. Test `R(±1,2)=±1`, `modp(−1,8)=7`, `N(0,0,0,1024)=−4096` and `N(−174,75,22,1024)=281`. Verify the negative-cell and tied-diagonal branches. For every vertex demand `unwarp(warp(p0))=p0`, `8192·rest=raw.xyz` exactly, and finite coordinates with no negative zeros. Compare the long division against arbitrary-precision `round(1024H/D₂)` including saturation and near-maximum remainders.
3. **Topology.** Enumerate every directed half-edge and its reverse by **integer ID**. Require no self-edge, duplicate oriented triangle, isolated point or repeated triangle index. Check a single cyclic link at every vertex, per-piece connectedness, χ=2 for walls/blocks and χ=0 for each pierced solid. Confirm `sum dot(p0,cross(p1,p2))/6>0` per closed component using local origin and wide accumulators. Test all twelve box seams and both periodic wraps by comparing the actual indices and stored payloads. A deliberately reversed face or duplicated seam vertex must fail.
4. **Geometry.** Require all edge components ≤8192 ticks, every face and ring area nonzero, and no nonadjacent self-intersections. Test potentially overlapping triangle pairs with a CPU AABB hierarchy, wide orientation predicates, coplanar 2D edge tests and point containment. Adjacent pairs may meet only in their shared simplex. Report intentionally buried contacts between different pieces separately. A positive total volume or consistent half-edges alone cannot pass this check.
5. **Known sections.** With weather off and centre/yaw zero, cast the wall ray from `(0,−3/16,2)` toward −Z. Merge coincident triangle hits at shared edges, require four depths `1.25,1.625,2,4 m` within one tick and `nf.y<−.89` on the return. Use the side wall and bore dimensions in the fixture table. On the clean bore cast 81 +Z-to−Z lines over `(i/16,j/16) m`, `i,j=−4…4`, from z=2. Expect no hit. At `(±1.5,0)` and `(0,1.75)` require exactly two crossings at z=±.75 m. From the origin along +X require `1,2 m`. Repeat the aperture test with all neighbours present, only above the ground. A flat rear occluder is a failed opening. For blocks test all six axial rays and the oblique bound in section 3.3, plus a disabled-weather plane control.
6. **Normals and masks.** Recompute full area sums directly from the triangle list and compare every component bit for bit. Check `abs(length(ng)−1)≤2e−6` after decoding and both normals finite. For a +Z planar fan expect `K=C=0`. With four CCW neighbours at `(±1024,0,z),(0,±1024,z)` ticks about the origin, expect `(K,C)=(255,0)` at z=−64 and `(−255,3856)` at z=+64. Check the unused chart/error bits do not leak into UV. Compare geometry without smoothing against a separate bevel-normal image.
7. **Anchors and seams.** On each chart test corners, wraps, the midpoint of every boundary edge and 1,024 stratified UVs. Include exactly `s=t` and `s=t±2⁻¹⁵` in interior cells. Compare selected triangle and barycentrics to an independent 2D triangle solve. At an edge tie enforce the stated ownership. For positions within 32 m require ≤10 µm error per component versus double-precision interpolation of the stored triangle, normalized ng dot ≥.99999 on regular faces and zero gap in common rest endpoints. Assert a wrapped triangle spans at most one cell along each periodic axis. A swapped diagonal must move a nonplanar control and fail. Check every grounded clast straddles the submitted bed, every shrine support lies within one tick of its intended plane, and every root keeps its declared signed offset from its supporting triangle.
8. **Visual falsification on CPU.** Produce depth, semantic ID, flat normal and silhouette from the same indexed triangles for cam0/1/2, a side-lit return and the submerged view. Repeat after a ±.15 m dolly. At the four cam1 pixel pairs above classify ID edges separately from same-ID ridge lines. In the clean clay pass require the return and the clear path to exist in depth, shadow and mirror. For Shore test the isolated block at angles `2πi/128`, `0≤i<128`. Define `lo=max(bed_y,uncut_min_y)` and `hi=uncut_max_y` in the placed, uncut control. Use 64 heights `lo+(hi−lo)(.2+.6(j+.5)/64)`, `0≤j<64`. Cast horizontal rays from the centre XZ and compare outermost positive ranges with both joint cuts enabled and disabled, keeping identical chips and dip. Count each missing comparison as an error to inspect. Report the maximum fraction of the 128 bearings with inward motion over 10 mm at a common height. Reject a new ≥75% ring over two consecutive rows. Inspect overlaid silhouettes as well, since projected overlap can mimic a ring.
9. **Later integration gate.** Verify linked modules offline with `wgsl-check --forbid-holes` and `check --offline --json`. Require zero errors, 100% `det: true`, 0 B workgroup memory, no clock reads, and no unrelated Rust changes. On authorized hardware dump all four tables after the first ordinary encode. Require byte equality against the integer oracle and across two fresh loads per tier and adapter. Sweep camera, time and wetness and require unchanged table hashes with no bake commands on later frames. Compare back-to-back lossless RGBA hashes for **every** matched camera on each adapter. Report cross-adapter image differences independently. A static determinism flag is not a replay measurement.
10. **Isolate the picture change.** Hold exposure, lens, seed, lighting, tide and time fixed. Compare legacy, new clay, new rock with the old material, new rock with corrected footprint, then rooted moss. Review native crops of the left shoulder, foreground crown, wet rim, bore soffit and shrine support. If the line follows an ID boundary, fix placement or silhouette first. If it follows the normal on one piece, inspect support bevel width and facet weighting. If only the moss pass smears, change the footprint or tuft geometry. Keep the waterline case separate. Report misses alongside wins.

**Wave 2 freeze recommendation.** Lock the table words, oriented rank, anchor diagonal, semantic ID mapping, tier manifest and signed-field fixtures together. Start the picture probe with rocks 1–3, the folded section and the bore. They distinguish contact, a same-piece crease and genuine negative space before spending a full scene's draw budget.
