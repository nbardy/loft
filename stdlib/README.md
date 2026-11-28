# Loft standard library

Every source file gets `TAU`, `Sun`, `Sky` and the schedule functions `cull_indirect`,
`tile_classify`, `tonemap` and `tonemap_aces` from [core.loft](core.loft). The prelude also
loads `lighting::emitters`, `sky::environment` and `post::display` for renderer defaults and callbacks,
along with `sdf::solid`, `noise::value`, `materials::bsdf`, `geometry::analytic`, `geometry::layout`,
`frames::transport`, `motion::solve`, `integrators::direct` and `styles::woodblock`. The current
compiler resolves public stock names in loaded modules by bare name. Use explicit imports to record
a file's dependencies or to choose a qualified implementation.

```loft
use stdlib::engines::woodblock
use stdlib::shapes::primitives::{Capsule, GlossBead}

build {
  emit Capsule(a: [-0.4, 0, 0]@World, b: [0.4, 0, 0]@World, r: 0.16m, albedo: [0.43, 0.14, 0.05])
  emit GlossBead(c: [0, 0.26, 0]@World, r: 0.14m, albedo: [0.82, 0.60, 0.24])
}
```

An unaliased module import uses the last path segment as its qualifier. Use `as` to choose a qualifier,
`::{name, other}` to select named exports or `::*` for all public declarations in a module. `pub` marks
exports. Private declarations and import bindings are scoped to their file.

The compiler finds `stdlib/` at the nearest workspace ancestor with `Cargo.toml`. Each modern import
resolves a single `.loft` file. A `self::` path starts beside the importing file. Each module contributes
its declarations once, and only the entry file's anonymous `build` blocks run. A scene with a complete
schedule uses it. Otherwise a directly imported public engine schedule supplies the frame, with
Realtime as the default. Conflicting engine selections and module cycles produce diagnostics.

A schedule with parameters inlines its steps at each call. Stock frame passes use `pass` blocks
with `dispatch(template, entry, invocation_count, hole: value)` and
`draw(template, vertex, fragment, hole: value)` to fill WGSL template holes.

## Directory map

| Path | Contents |
| --- | --- |
| [engines/](engines/) | Render schedules such as Realtime, Woodblock, Reference and SpectralCaustic. Legacy gate scenes keep their paths for [engines/gates.json](../engines/gates.json), and Act and Roam retain compatibility exports here. |
| [shapes/](shapes/) | Stock drawable kinds and reusable shape parts. |
| [sdf/](sdf/) | Signed distance bounds, solids (`sphere`, `capsule`, `round_box`, `round_cone`, `taper`, `bezier_taper`, `shell`, `plane_cut`), marks and smooth composition. |
| [geometry/](geometry/) | Analytic intersections, mesh assets, Surface Nets SDF-to-mesh baking (`mesh_bake.loft`), 8x8 octahedral impostors (`impostor.loft`), growth, shells, sweeps and layout. |
| [foliage/](foliage/) | Procedural branching trees, smooth-union foliage crowns, two-sided subsurface leaf BSDFs and scatter instance rows (`trees.loft`). |
| [materials/](materials/) | BSDF lobes (`bsdf.loft`, including bump-mapped `ggx_bump`, `coat_bump`, `sheen_bump`), chitin recipes (`chitin.loft`) and automotive/road surface recipes (`automotive.loft`: clearcoat metallic, Fresnel glass, heated brake rotors, wet asphalt). |
| [lighting/](lighting/) | Emitters, world queries, two-cascade shadow projection and rotated Vogel PCF sampling ([csm.loft](lighting/csm.loft)). |
| [sculpt/](sculpt/) | Sparse residual bricks, replayable brush operators, live point stamps and trilinear Lipschitz certification. |
| [integrators/](integrators/) | Direct lighting and ReSTIR reservoir sampling. |
| [sky/](sky/) | Environment light, sky colour and background. |
| [post/](post/) | Display transforms and paper grain. |
| [styles/](styles/) | Shading and pigment recipes. |
| [motion/](motion/) | Act and Roam, body plans, gait laws, solvers, springs and audits. |
| [noise/](noise/) | Value noise (`value.loft`), cellular noise (`cellular.loft`), and domain-warped 3D bump/pattern helpers (`pattern.loft`: `warped_fbm`, `cloth_bump`, `feather_bump`, `stone_bump`, `hammered_bump`). |
| [math/](math/) | Sampling utilities. |
| [physics/](physics/) | Particle simulation and sorting kernels. |
| [frames/](frames/) | Transport along frames. |
| [core/](core/) | Shared WGSL pass templates and fragments. |
| [migration/](migration/) | Legacy observation and coverage adapters. |

## GPU bakes and sculpt strokes

**Surface Nets.** Run `BakeMeshSurfaceNets` with a one-row `BakeUniform` and
`(dim + 1)³` signed distances in `SdfGrid`, ordered X fastest. Supply a positive
cell size, the world-space minimum corner, a material ID, and vertex and triangle
limits. The `bake_dim` schedule parameter sizes the tables (default 32 cells per
axis). Use `1 <= dim <= bake_dim`. For a full mesh, allow up to `dim³` vertices
and `6 * dim * (dim - 1)²` triangles. Keep the surface inside the sampled box
for a closed mesh. Capacity exhaustion drops whole quads. Atomic allocation
makes row order unspecified. Start with zero allocation counters. Finalization
resets them for the next bake. Bind `MeshVertices` at 32-byte stride (position,
U, normal, V), `MeshIndices` as uint32 indices and `MeshIndirect` as a 20-byte
indexed indirect draw. Include vertex, index and indirect usages respectively
when allocating draw buffers. `MeshTris` retains the per-triangle material ID.
[Loft tables and schedule](geometry/mesh_bake.loft) · [WGSL](geometry/surface_nets.wgsl)

**Octahedral impostors.** `BakeImpostorAtlas` takes the same vertex and tagged
triangle formats, a material-indexed RGBA8 table (red in the low byte), and an
`ImpostorBake` row with the enclosing sphere, positive tile and grid sizes, and
live triangle count. The standalone bake tests the input triangles per texel.
An 8×8 grid of 32-pixel tiles fills the default 256² atlas. Keep
`grid_size * tile_size <= impostor_atlas_size`. Output rows are tightly packed
with that product as their pitch. Transparent black marks a miss. Hits store
material RGBA8 followed by two UNORM8 full-sphere Y-up octahedral coordinates
and a high UNORM16 depth. Multiply decoded depth by the sphere diameter for
distance from the tile camera plane. Tile Y increases downwards.
[Frame selection and tables](geometry/impostor.loft) · [WGSL](geometry/impostor_bake.wgsl)

**Live sculpt.** Run `SculptStroke` once per stamp. Upload disjoint 512-voxel
ranges and matching base SDF samples, set the active header bit, and set editable
voxel masks to 1. The 48-byte stamp uses sculpt-local space, a positive radius and
RGBA8 paint. Modes 0 through 5 are add, carve, smooth, inflate, flatten and
paint. Add, carve and inflate use a displacement strength. Smooth, flatten and
paint use a blend weight in [0, 1]. Flatten takes a unit plane normal and signed
offset from the stamp center. Paint blends toward the supplied roughness bias.
Each workgroup snapshots one brick for six-neighbor smoothing with clamped faces.
Modified bricks increment their generation and set the dirty bit. The following
pass measures edge slopes using the actual voxel spacing and clears the bit
when the brick-local trilinear bound is ready. A tracer using that bound must
use a clean brick, limit steps to its domain and handle transitions between bricks.
Use finite samples and positive normal-float spacing. An unrepresentable bound
leaves the dirty bit set.
[Brick tables and schedule](sculpt/brick_field.loft) · [Brush records](sculpt/brushes.loft) · [Stamp](sculpt/brush_apply.wgsl) · [Certification](sculpt/lipschitz_cert.wgsl)

## Fork a renderer or tune a gait

Save the scene above as `scenes/harbor/main.loft` and copy the renderer and its pigment.

```sh
mkdir -p scenes/harbor/ink
cp stdlib/engines/woodblock.loft scenes/harbor/render.loft
cp stdlib/styles/woodblock.loft scenes/harbor/ink/woodblock.loft
```

In `scenes/harbor/render.loft`, change `use stdlib::styles::woodblock as ink` to
`use self::ink::woodblock as ink` and change the pigment in the copied `woodblock_pigment`.
Select `use self::render` in the scene and inspect the linked shader with `loft show`.

For a different foot lift, pass `swing_lift: 0.185m` to `walker`, `walker_plan` or `trunk_plan`.
The default is `0.115m`. Tidal Fork uses the higher lift with the stock `step` and `present`
laws and the same planted check as Tidal. The single-row and split-row layouts share the
touchdown and swing pose math while retaining their own laws, write sets and checks.
Pass `crab_details: false` for a plain torso. The default silhouette comes from
[shapes/crab.loft](shapes/crab.loft), which can be forked as a shape part.
The added row fields and shared helpers change the motion module and may change cached check
and trace identities.

## Migration aliases

The loader maps `std::geom` to geometry, frames and solid SDF exports, `std::light` to the world,
emitters, sky, direct lighting and BSDF exports, and `std::noise` to value noise. `std::math`,
`std::color` and `std::quant` retain their intrinsic spellings. For new source, call language
intrinsics such as `dot4_i8` directly. The old `engines::realtime`, `engines::woodblock`,
`engines::reference` and `engines::spectral_caustic` imports resolve to their recipes in
`stdlib/engines/`. See [REFERENCE.md](REFERENCE.md) for the tagged legacy source index.
