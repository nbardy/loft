# Loft bundles in a browser

Use a canvas for a standalone inspector. For mixed geometry, [the Three.js example](../../web/threejs_demo/README.md) pairs a Loft scene with a Three.js mesh on one device. The [Serenity viewer](../../scenes/orbital_burn/README.md) embeds the controls and its assets into a single offline file.

**What runs where?** A `.loft` file describes typed math, resources and a schedule. The compiler generates WGSL for typed math and also accepts authored WGSL, for example a compute kernel or a fragment shader. Both ship inside the `.loftb` bundle. Keep math in Loft when space checks, differentiation or reuse in the CPU evaluator matter. Use WGSL for GPU features such as workgroup memory, atomics and fragment derivatives. The compiler checks shader bindings and the pass graph. The stronger space and interval checks apply to typed Loft expressions.

For a small GPU operation in a typed shader or a `bake_tex` expression, a WGSL helper can sit beside Loft code. Pass the inputs explicitly as scalars or vectors. Only helpers reachable from that entry participate. A bake has no implicit view, frame uniform or scene textures inside the helper.

```loft
fn quantize(v: v2) -> v2 = wgsl(v: v2) -> v2 {
    return round(v * 255.0) / 255.0;
}
bake_tex Paint 8x8 rgba8unorm on load mips(false) (uv: v2) {
    vec4f(quantize(uv), 0.0, 1.0)
}
```

**Do I need Node?** You can build and view a standard scene without it. A `.cjs` file is a CommonJS script. Some examples use Node to build input tables, run the browser checks and package HTML. In Serenity the mesh and diffuse light transfer still come from that offline step. The live fireflies, lighting and film passes run on WebGPU.

## Spin a scene in a browser

The [inspector](index.html) uses the same `loft-runner` as native playback. Build once from the workspace root with the pinned Rust toolchain, its `wasm32-unknown-unknown` target and the wasm-bindgen CLI version in Cargo.lock (currently 0.2.130).

Check `wasm-bindgen --version` first. If it differs, install a matching copy inside the checkout and use it in this shell. The installed system copy stays untouched.

```sh
cargo install --locked --root "$PWD/out/tools" wasm-bindgen-cli --version 0.2.130 --bin wasm-bindgen
export PATH="$PWD/out/tools/bin:$PATH"
```

Once the tool versions match, build the host and a scene.

```sh
tools/dev.sh build loft-cli --fast
tools/dev.sh build loft-web --fast --target wasm32-unknown-unknown
mkdir -p out/loft-web
wasm-bindgen --target no-modules --out-dir out/loft-web target/wasm32-unknown-unknown/lab/loft_web.wasm
cp extras/loft-web/{index.html,viewer.mjs,orbit.mjs} out/loft-web/
target/lab/loft build stdlib/engines/hermit.loft --set count=1 --size 1280x800 \
  -o out/loft-web/view.loftb --manifest out/loft-web/view.json
uv run --no-project python extras/loft-web/pack.py out/loft-web/view.loftb out/scene.html
open out/scene.html
```

Open the resulting file in a WebGPU browser. Drag to orbit the authored target, right-drag to pan and scroll to zoom. Press **R** to restore the starting frame. The last command uses macOS. On other systems open the file directly. The [packer](pack.py) takes a bundle, its matching same-stem JSON and the two generated `loft_web` files in the same directory. It embeds everything, including the inspector, without Node or a server.

During iteration, skip packing and run `uv run --no-project python -m http.server 8080 --bind 127.0.0.1 --directory out/loft-web`. Open [localhost](http://127.0.0.1:8080/), change the scene path and overrides in the last build command, then reload. Only the bundle and its matching JSON need to change.

This viewer shows the scene at time zero. It expects a standard visibility pass and camera (`manifest.frame.target`). A camera edit writes the first 140 bytes of the main frame table and preserves the authored light and shadow camera. For custom schedules with separate camera or mesh tables use the canvas host below.

## Embed the viewer

Serve the files over HTTPS or localhost. Load the classic script before the module.

```html
<canvas tabindex="0" style="width:100%;object-fit:contain"></canvas>
<script src="loft_web.js"></script>
<script type="module">
  import {inspect} from './viewer.mjs'
  const inspector = await inspect(document.querySelector('canvas'), {
    manifest: 'view.json', bundle: 'view.loftb', wasm: 'loft_web_bg.wasm'
  })
  // Call inspector.reset() to reframe and await inspector.dispose() on removal.
</script>
```

## Drive a canvas with a custom schedule

The [browser loader](viewer.mjs) checks that the manifest hash matches the bundle and opens `LoftView`. For your own passes, supply the canvas and write any required tables before drawing. Use the IDs and wave numbers from this exact build.

```js
import {loadLoft} from './viewer.mjs'
const {view, plan} = await loadLoft({
  manifest: 'view.json', bundle: 'view.loftb', wasm: 'loft_web_bg.wasm'
}, canvas)
// Upload the scene's inputs here.
view.render(0)
await view.idle()
// Call view.free() when done.
```

- Upload packed rows with `view.write(plan.tables[name], bytes)` before rendering. The Uint8Array replaces bytes starting at zero. `await view.read(id, offset, length)` returns a Uint8Array. Byte offsets and lengths must be multiples of four. Omitting both reads the entire allocation. Await reads and idle calls before writing, stepping, rendering or freeing.
- `view.render(seconds, firstWave, lastWave)` submits the inclusive range, defaulting to all waves. A range ending at the last wave also copies the sRGB output to the canvas. Schedule the display pass last. Capture the canvas immediately after render in the same browser task, before yielding to the compositor.
- `view.step(count, endWave, firstTime, dt)` submits the compute prefix through endWave in one command buffer. Tick i gets time `firstTime + i * dt` in seconds, starting at i = 0. Both optional time arguments default to zero for shaders that keep their own clock. Use bounded batches and await `view.idle()` between batches to limit outstanding GPU work. Render the remaining waves with `view.render(seconds, endWave + 1)`.
- Both calls return the runner's command count. They enqueue work synchronously. `await view.idle()` waits for GPU completion. Reopen the view with a matching bundle to change resolution.

## Orbit, pan and zoom

Three.js applications can use [OrbitControls](https://threejs.org/docs/pages/OrbitControls.html) directly. A standalone page can import [orbit.mjs](orbit.mjs) without a Three.js dependency. Put `tabindex="0"` on the canvas and use `object-fit: contain` when constraining its height.

```js
import {orbitControls} from './orbit.mjs'

const navigation = orbitControls(canvas, {
  pose: () => camera,
  axes: cameraAxes,
  change(patch) {
    Object.assign(camera, patch)
    requestFrame()
  }
})
```

Supply the current `aim` as three world coordinates, `yaw`, `pitch` and `roll` in radians, a positive `near` plane, the target distance `range` and the full picture height at the target `size = 2 * range * tan(verticalFov / 2)`. The axes callback returns three unit vectors in forward, screen-right and screen-up order. A pan translates the eye and target together. The view stays centered on that new target during the next orbit. Apply the patch immediately, then coalesce redraws. See [the complete example](../../scenes/orbital_burn/fitted-studio.js) for optional `start()` and `focus(u,v)` callbacks. Focus coordinates span −1 to 1 with positive Y up. Call `navigation.cancel()` before a camera cut and `navigation.dispose()` when removing the canvas.

Drag to orbit. Right-drag or hold Shift, Ctrl or Command and drag to pan. With the canvas focused, the arrows pan, and Shift makes the step larger. Scroll or drag the middle button to dolly. Move one finger to orbit, two to pan and pinch to zoom.

## Share a device with Three.js

Use the manifest and bytes from the same build. In a project with Three.js r180, after initializing the WebAssembly bindings, create the view first.

```js
const view = await wasm_bindgen.LoftView.offscreen(...manifest.size, bytes)
const renderer = new THREE.WebGPURenderer({canvas, device: view.device, antialias: false})
await renderer.init()
renderer.setSize(...manifest.size, false)
// Import loftLayer from web/threejs_demo/runner.js and supply a directional sun.
scene.add(loftLayer({view, plan: manifest}, sun))
renderer.render(scene, camera)
```

The [adapter](../../web/threejs_demo/runner.js) sends the world camera, inverse projection-view matrix, light direction and shadow camera to the frame tables. It uses `view.texture()` for the sRGB output and `view.texture(manifest.frame.depth)` for depth. Both textures and `view.device` are borrowed WebGPU handles. Keep the view alive, avoid destroying its resources and wait for outstanding work before freeing it. The [demo](../../web/threejs_demo/README.md) uses one sample, matching sizes and standard zero-to-one depth. Three's material reads both external textures on the GPU and writes the Loft depth for occlusion. Lighting between scenes stays separate.

The optional `manifest.frame` describes the standard camera layout. Its `main` and `variants` are table IDs for 256-byte templates. `view.write(id, bytes)` updates a template and the runner stamps its clock at draw time. A GPU-generated camera can still replace the host values. The example supports a main camera and an optional directional shadow camera. A schedule with its own camera, such as Serenity's `Lens`, uses `manifest.tables` and its own projection instead.

## When to rebuild

| Change | Refresh |
| --- | --- |
| Camera input or controls | Reload the JS module or repack an offline HTML file |
| Loft schedule or WGSL | Rebuild the bundle and its matching manifest |
| Offline mesh or bake | Regenerate the affected tables and repack |
| Compiler or embedded CLI guides | Rebuild `loft-cli` |
| Runner or browser bindings | Rebuild `loft-web`, rerun the matching `wasm-bindgen` and update embedded copies |

## Chrome smoke test

With the inspector built above, run `tools/gpu_lock.sh --gpu-burst node extras/loft-web/tests/inspect.cjs` to check the camera matrices, pan distance, zoom and pixel-exact reset. The gesture tests run with `node --test extras/loft-web/tests/orbit.mjs`.

After building the CLI and bindings above, run `~/.local/bin/agent-build --gpu-burst node extras/loft-web/tests/smoke.cjs` from the workspace with Playwright and Chrome installed. The fixture increments an uploaded counter 96 times in one submission. Its two draws test 4× MSAA color and depth, an explicit resolve and a single linear-to-sRGB conversion. The expected canvas pixel is [118, 188, 255, 255] within one code value.
