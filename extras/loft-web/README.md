# Loft bundles in a browser

This canvas host runs the same `loft-runner` as native playback. It needs a WebGPU browser and a WGSL bundle. Build from the workspace root with the wasm-bindgen CLI version in Cargo.lock (currently 0.2.130).

```sh
tools/dev.sh build loft-web --fast --target wasm32-unknown-unknown
wasm-bindgen --target no-modules --out-dir out/loft-web target/wasm32-unknown-unknown/lab/loft_web.wasm
tools/dev.sh run loft-cli -- build "$SCENE" --size 1280x800 \
  -o out/loft-web/view.loftb --manifest out/loft-web/view.json
```

Serve the output over HTTPS or localhost. Load the classic script before the module. Use the manifest from this exact bundle, since table IDs and wave numbers depend on lowering.

```html
<canvas></canvas>
<script src="loft_web.js"></script>
<script type="module">
  await wasm_bindgen({module_or_path: 'loft_web_bg.wasm'})
  const manifest = await (await fetch('view.json')).json()
  const bytes = new Uint8Array(await (await fetch('view.loftb')).arrayBuffer())
  const canvas = document.querySelector('canvas')
  ;[canvas.width, canvas.height] = manifest.size
  const view = await wasm_bindgen.LoftView.open(canvas, bytes)
  try {
    console.log(view.render(0), 'Loft commands')
    await view.idle()
  } finally {
    view.free()
  }
</script>
```

- Upload packed rows with `view.write(manifest.tables[name], bytes)` before rendering. The Uint8Array replaces bytes starting at zero. `await view.read(id, offset, length)` returns a Uint8Array. Byte offsets and lengths must be multiples of four. Omitting both reads the entire allocation. Await reads and idle calls before writing, stepping, rendering or freeing.
- `view.render(seconds, firstWave, lastWave)` submits the inclusive range, defaulting to all waves. A range ending at the last wave also copies the sRGB output to the canvas. Schedule the display pass last. Capture the canvas immediately after render in the same browser task, before yielding to the compositor.
- `view.step(count, endWave, firstTime, dt)` submits the compute prefix through endWave in one command buffer. Tick i gets time `firstTime + i * dt` in seconds, starting at i = 0. Both optional time arguments default to zero for shaders that keep their own clock. Use bounded batches and await `view.idle()` between batches to limit outstanding GPU work. Render the remaining waves with `view.render(seconds, endWave + 1)`.
- Both calls return the runner's command count. They enqueue work synchronously. `await view.idle()` waits for GPU completion. Reopen the view with a matching bundle to change resolution.

## Chrome smoke test

After building the CLI and bindings above, run `~/.local/bin/agent-build --gpu-burst node extras/loft-web/tests/smoke.cjs` from the workspace with Playwright and Chrome installed. The fixture increments an uploaded counter 96 times in one submission. Its two draws test 4× MSAA color and depth, an explicit resolve and a single linear-to-sRGB conversion. The expected canvas pixel is [118, 188, 255, 255] within one code value.
