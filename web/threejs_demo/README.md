# Loft × Three.js

Use a real Three.js `PerspectiveCamera` and `OrbitControls` to inspect a Loft scene. The crab and the sand are drawn by the current Loft runner in WebAssembly. Three.js r180 draws the blue cube. The two renderers share a WebGPU device, camera, directional light and depth convention.

## Run from the workspace root

Use the pinned Rust toolchain, the `wasm32-unknown-unknown` target, the matching wasm-bindgen CLI from Cargo.lock (0.2.130), pnpm and Chrome with WebGPU.

```sh
tools/dev.sh build loft-cli --fast
tools/dev.sh build loft-web --fast --target wasm32-unknown-unknown
mkdir -p web/threejs_demo/generated
wasm-bindgen --target no-modules --out-dir web/threejs_demo/generated target/wasm32-unknown-unknown/lab/loft_web.wasm
cp extras/loft-web/{viewer.mjs,orbit.mjs} web/threejs_demo/generated/
target/lab/loft build stdlib/engines/hermit.loft --set count=1 --size 1280x800 \
  -o web/threejs_demo/generated/hermit.loftb --manifest web/threejs_demo/generated/hermit.json
pnpm --dir web/threejs_demo install --frozen-lockfile
uv run --no-project python -m http.server 8080 --bind 127.0.0.1 --directory web/threejs_demo
```

Open [the local demo](http://127.0.0.1:8080/) in Chrome. Drag to orbit, right-drag or Shift-drag to pan and scroll to dolly. On touchscreens, one finger orbits and two fingers pan and zoom. Use **Reset view** to return to the initial camera. Try **In front**, **Intersecting** and **Behind** to see depth compositing. **Sun** moves the source in both renders. The page draws on demand.

## Integrate

[demo.js](demo.js) sets up the Three.js camera. The shared [loader](../../extras/loft-web/viewer.mjs) checks the bundle and [runner.js](runner.js) adapts the standard camera tables. Load the classic `loft_web.js` script first. The three URLs below can also be data URLs in a self-contained file.

```js
import * as THREE from 'three/webgpu'
import {OrbitControls} from 'three/addons/controls/OrbitControls.js'
import {loadLoft} from './generated/viewer.mjs'
import {loftLayer} from './runner.js'

const loft = await loadLoft({
  manifest: './generated/hermit.json',
  bundle: './generated/hermit.loftb',
  wasm: './generated/loft_web_bg.wasm'
})
const renderer = new THREE.WebGPURenderer({canvas, device: loft.view.device, antialias: false})
await renderer.init()
renderer.setSize(...loft.plan.size, false)
scene.add(loftLayer(loft, sun))
const controls = new OrbitControls(camera, canvas)

function draw() {
  renderer.render(scene, camera)
}
controls.addEventListener('change', draw)
draw()
```

Supply a Three.js scene, perspective camera and directional light. Set the shadow camera's orthographic bounds to enclose your subject. Both draws use the same projection and WebGPU 0–1 depth. A full-screen triangle reads the color and depth through two `ExternalTexture` bindings. The material writes actual scene depth and leaves Three's background visible through misses. Three handles display color. The objects occlude each other. Shadow maps and indirect lighting remain separate.

Keep both backing sizes equal. Resize the CSS canvas freely. To change the backing resolution, rebuild the Loft bundle and prepare the adapter again. This example uses a single full-canvas viewport, standard depth, one sample and no tone mapping. The layer represents the entire Loft scene in shared world coordinates. Move the camera to inspect it. To transform a specific Loft object, update its Loft table. Schedules with their own camera layout need a matching table writer, as in [Serenity](../../scenes/orbital_burn/fitted-lens.js).

The layer borrows GPU textures from the view. When retiring it, remove it from the scene, wait for the shared queue to finish, then dispose of its material and free the view. Keep the borrowed textures alive until the last draw. Check the depth texture declaration in [runner.js](runner.js) when upgrading Three.

## Check

With Playwright available, run `tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node web/threejs_demo/check.cjs` after building. The check serves files locally, compares both producers in isolation, tests the depth order at all three cube positions and checks the camera, light and reset. It exits after closing Chrome. The [browser guide](../../extras/loft-web/README.md) covers standalone embedding and host responsibilities.
