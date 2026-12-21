# Serenity, frame 84 and feed-line study

Run these from the checkout root. Both scripts acquire the shared Mac GPU through
`agent-build --gpu-burst`, run the prebuilt `~/git/loft/target/lab/loft`, retain
lossless plates under `out/aaa-serenity` and publish WebP q95 to
`~/git/loft/out/optics_library_aaa`.

```sh
node scenes/optics_aaa/serenity/bridge.cjs fast aaa reflection transmission
node scenes/optics_aaa/serenity/tube.cjs fast aaa reflection transmission
```

## Bridge

The bridge requires the fitted tables under `~/git/loft/out/fitted-loft`
and the original Astra v4 Extra table under
`~/git/loft/out/serenity-studies/astra-v4/work/bridge/tables`. The script
poses both hinges and appends a threaded BVH over 107,951 opaque triangles
to an isolated copy. The same radar and amber instrument charts shade
the primary and reflected CRTs. The amber dial pairs with the green scope on
the navigator's desk. The gauge needle and circular divisions should
reverse in the upper left pane.

This is a hybrid Cinema study. Primary coverage, the two jittered MSAA
exposures, planet and film use the original v4 raster graph. It is assembled
under `out/` to preserve the locked inputs. Fast traces the mirror ray through
the cabin and estimates desk return from a line practical. AAA splits the
front and rear reflections of a 2.6 mm parallel slab across exposures,
including lateral displacement. Glass and column paths follow up to four
opaque intersections with a simplified secondary material model. The column
uses a shadow ray to the desk practical and samples glossy and diffuse return.
Secondary rays see the posed Extra set only. The 32 mm gasket treatment is
shared. Reflection and transmission controls isolate the pane contributions
and keep the cockpit visible.

## Quartz

The feed line is a separate close-up built from analytic turned parts.
The tube has a 20 mm outer radius and a 2.58 mm wall. Each interface updates
the current medium, so a central ray crosses air, quartz, the emitting bore,
quartz again and air. A collimated reflection should split at the rim and
show two interruptions across the front. The gas recipe follows the swirl,
wall shear and flame-sheet approach of `inserts/pipe-embers.wgsl`. Three
samples of the same reaction field approximate a line emitter for the fittings.

AAA uses 16 progressive batches of four rays, 48 gas steps and up to ten
surface events. Dispersion uses wavelength-dependent Snell angles with RGB
emission. Fast uses two taps, 12 steps and a terminal studio reflection on
metal. Both use a frozen gas field. Reflection isolates studio returns and
transmission retains the fire, direct metal light and rear panel. The
display-referred controls include the film and are not additive layers.
