// From the workspace root, after compiling the fitted bundle and browser bindings:
// ~/.local/bin/agent-build --gpu-burst node tools/loft-verify/serenity-score.cjs [out/fitted-loft]
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const {readFileSync,writeFileSync} = require('node:fs')
const {resolve} = require('node:path')
const {chromium} = require('playwright')
const assert = require('node:assert/strict')

const file = name => resolve(process.argv[2] || 'out/fitted-loft',name)
const sound = resolve('scenes/orbital_burn/sound.js')
const dialRows = Array.from(require('../../scenes/orbital_burn/fitted-lens.js')().dials())
const digest = bytes => createHash('sha256').update(bytes).digest('hex')

async function capture() {
  const plan=JSON.parse(readFileSync(file('cinema.json')))
  const bytes=readFileSync(file('cinema.loftb'))
  assert.equal(digest(bytes),plan.sha256,'Rebuild the bundle and manifest together')
  const prefix=plan.passes.slice(0,4)
  assert.deepEqual(prefix.map(p=>p.name),['feed','drift','signal','collect'])
  const browser=await chromium.launch({channel:'chrome',headless:true})
  try {
    const page=await browser.newPage()
    page.on('pageerror',console.error)
    page.on('console',m=>console.error(m.text()))
    await page.route('http://localhost/',route=>
      route.fulfill({contentType:'text/html',body:'<canvas></canvas>'}))
    await page.goto('http://localhost/')
    await page.addScriptTag({path:resolve('out/loft-web/loft_web.js')})
    await page.addScriptTag({path:sound})
    const result=await page.evaluate(async ({wasm,bundle,plan,endWave,dialRows})=>{
      const decode=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0))
      await wasm_bindgen({module_or_path:decode(wasm)})
      const info=(await navigator.gpu.requestAdapter()).info
      const canvas=document.querySelector('canvas')
      ;[canvas.width,canvas.height]=plan.size
      const view=await wasm_bindgen.LoftView.open(canvas,decode(bundle))
      try {
        const dials=new Float32Array(1044)
        dials.set(dialRows)
        view.write(plan.tables.Dials,new Uint8Array(dials.buffer))
        const rows=await captureScore(view,plan,endWave)
        await view.idle()
        return {rows,adapter:[info.vendor,info.architecture,info.description],dials:Array.from(dials.slice(0,20))}
      } finally { view.free() }
    },{plan,dialRows,endWave:prefix.at(-1).wave,bundle:bytes.toString('base64'),
      wasm:readFileSync('out/loft-web/loft_web_bg.wasm','base64')})
    return {...result,bundleHash:plan.sha256,prefix}
  } finally { await browser.close() }
}

async function main() {
  const {rows,...trace}=await capture()
  assert.equal(rows.length,18*96+1)
  const events=index=>rows.reduce((sum,r)=>sum+r[index].length,0)
  const flashes=events(4), strikes=events(5)
  assert(flashes && strikes && rows.some(r=>r[0]>=.8),'Missing drive events')
  const replay=JSON.stringify(rows)
  writeFileSync(file('replay.json'),replay)
  execFileSync(process.execPath,[sound,file('score.wav'),file('replay.json')],{stdio:'inherit'})
  const audio=readFileSync(file('score.wav'))
  assert.equal(audio.length,44+18*48000*4)
  const report={...trace,hz:96,ticks:rows.length,flashes,strikes,firstFlash:rows.findIndex(r=>r[4].length),
    firstStrike:rows.findIndex(r=>r[5].length),replayHash:digest(replay),scoreHash:digest(audio)}
  writeFileSync(file('score.json'),JSON.stringify(report,null,2)+'\n')
  console.log(report)
}
main().catch(error=>{ console.error(error); process.exitCode=1 })
