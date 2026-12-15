// Chrome regression for double gamma, lost table writes and accidentally replayed waves.
const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {readFileSync} = require('node:fs')
const {resolve} = require('node:path')
const {chromium} = require('playwright')

const file = name => resolve('out/loft-web', name)
const asset = name => readFileSync(file(name), 'base64')
async function smoke() {
  execFileSync(process.env.LOFT || 'target/lab/loft', [
    'build', resolve(__dirname, 'smoke.loft'), '--size', '64x32',
    '-o', file('smoke.loftb'), '--manifest', file('smoke.json')
  ], {stdio:'inherit'})
  const manifest = JSON.parse(readFileSync(file('smoke.json')))
  const browser = await chromium.launch({channel:'chrome', headless:true})
  try {
    const page = await browser.newPage()
    page.on('pageerror', console.error)
    await page.route('http://localhost/', route =>
      route.fulfill({contentType:'text/html', body:'<canvas width="64" height="32"></canvas>'}))
    await page.goto('http://localhost/')
    await page.addScriptTag({path:file('loft_web.js')})
    const result = await page.evaluate(async ({wasm, bytes, manifest}) => {
      const adapter = (await navigator.gpu.requestAdapter()).info
      const decode = base64 => Uint8Array.from(atob(base64), c => c.charCodeAt(0))
      await wasm_bindgen({module_or_path:decode(wasm)})
      const canvas = document.querySelector('canvas')
      let submissions = 0
      const submit = GPUQueue.prototype.submit
      GPUQueue.prototype.submit = function(...args) {
        submissions++
        return submit.apply(this,args)
      }
      const view = await wasm_bindgen.LoftView.open(canvas, decode(bytes))
      const id = manifest.tables.Tracked
      view.write(id, new Uint8Array(new Uint32Array([1]).buffer))
      const before = submissions
      const steps = view.step(96, manifest.passes[0].wave, 0, 1/96)
      const batches = submissions - before
      const count = new Uint32Array((await view.read(id)).buffer)[0]
      const draws = view.render(1, manifest.passes[1].wave)
      // Capture synchronously. A compositor frame can retire the swapchain before idle.
      const target = document.createElement('canvas').getContext('2d')
      target.drawImage(canvas, 0, 0)
      const pixel = [...target.getImageData(3,3,1,1).data]
      await view.idle()
      const full = view.render(2)
      await view.idle()
      const next = new Uint32Array((await view.read(id,0,4)).buffer)[0]
      view.free()
      return {adapter:[adapter.vendor, adapter.architecture], steps, batches, count, draws, pixel, full, next}
    }, {wasm:asset('loft_web_bg.wasm'), bytes:asset('smoke.loftb'), manifest})
    console.log(result)
    const {steps, batches, count, draws, pixel, full, next} = result
    assert.deepEqual([steps, batches, count, draws, full, next], [96, 1, 97, 2, 3, 98])
    assert(pixel.every((n,i) => Math.abs(n - [118,188,255,255][i]) <= 1))
  } finally {
    await browser.close()
  }
}
smoke().catch(e => { console.error(e); process.exitCode = 1 })
