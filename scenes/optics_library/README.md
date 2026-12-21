# Light under glass

Open `~/git/loft/out/optics_library/index.html`. It contains seven pairs and the measurement table, with no server or external assets. Use **A** for before, **B** for after, **C** for the curtain, **D** for the 8× absolute display difference, **L** for the loupe and the arrows for plates. Focus the divider to move it with the arrows.

The [Gate 2 report](../../design_docs/ASTRA_GATE2_CODE_AUDIT.md) describes the scope of each measurement. The two bridge views use the original v4 geometry and cameras. The separate quartz scene is a procedural study. Its emitter is an appearance model. The raster camera and the readback mask assume 16∶9.

## Reproduce

Run from the workspace root with the lab CLI containing PixelCtx pinning. The bridge comparison uses the primary checkout's `out/fitted-loft` and `out/serenity-studies/astra-v4` including its single bridge Extra table. The driver creates a disposable sibling graph under the worktree's ignored output directory. The legacy graph accepts string includes, so the driver supplies whole library files through the existing surface slot in that sibling. Its guarded edits abort on source drift. It never writes the locked sources.

```sh
export LOFT="$HOME/git/loft/target/lab/loft"
proof=tools/loft-verify/optics
uv run python tools/loft-verify/optics_numerical_oracle.py
agent-build --gpu-burst --cpu-cores 1 --max-minutes 5 "Two Serenity v4 views" node scenes/optics_library/bridge.cjs
agent-build --gpu-burst --cpu-cores 1 --max-minutes 5 "Matched optics" env SIZE=1600x900 SPP=192 uv run python "$proof/render.py" prism_lens glass_pane_raster metal_edges serenity_optics_study
agent-build --gpu-burst --cpu-cores 1 uv run python "$proof/render.py" light_wrap_oracle smoke furnace
agent-build --gpu-burst --cpu-cores 1 --max-minutes 5 "Linear WGSL readback" uv run --with numpy --with pillow --with wgpu==0.33.0 python "$proof/gpu.py"
output="$PWD/out/optics_library"
(
  cd "$HOME/git/loft"
  agent-build --gpu-burst "$LOFT" render scenes/smoke_fuse_post.loft --size 385x217 --out "$output/main-fused.png"
  agent-build --gpu-burst "$LOFT" render scenes/smoke_fuse_post.loft --size 385x217 --no-fuse --out "$output/main-unfused.png"
)
uv run --with numpy --with pillow python "$proof/publish.py"
uv run --with playwright python "$proof/inspect_gallery.py"
```

The comparison driver changes scene parameters in generated copies. Both prism plates trace 192 strata. Only wavelength-dependent index changes. The metal plate toggles environment Fresnel, geometric filtering and wrap together. For the temporal measurement only filtering changes. The raster control keeps the bowed surface and slab response but disables displaced taps, dispersion, frost and wrap. Oracle A uses the zero-gain fused sibling. A separate legacy render is compared before encoding. The browser check uses installed Chrome in offline mode.
