// From the project root, after packaging the self-contained Loft player:
// ~/.local/bin/agent-build --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-loft-check.cjs [out/fitted-loft]
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')
const {writeFileSync} = require('node:fs')
const {resolve} = require('node:path')
const {pathToFileURL} = require('node:url')
const {chromium} = require('playwright')

const file = name => resolve(process.argv[2] || 'out/fitted-loft', name)
const save = (name, base64) => writeFileSync(file(name), Buffer.from(base64, 'base64'))
const flight = [1.66,4.03,4.70,5.55,6.12,7.55,8.95,10.25,12.80,13.20,13.57,14.48]
const views = ['Aft','Glass','Collar','Rivets','Turbine','Deck','Wash','Rex','Canopy','Hangar','Gear']
const controls = ['Weathered','Chrome','Base color','Normals','Roughness','Occlusion / sun / glow',
  'Local reflections','Local bounce']
const airframe = [
  'Neck','Rake','Spine','Cover','Latch','Hinge','Vent','Head','Quarter','Brow','Blinds','Apron',
  'Landing','Shoulder','Ridge','Truss','Scoop','Fin','Bank','Tip','Vane','Elbow','Returns','Tail'
]
const sheets = {
  flight: flight.map(time => [time.toFixed(2)+' s', {time}]),
  views: [...views.map(view => [view, {view}]), ['Gear folded',{view:'Gear',fold:1}]],
  airframe: airframe.map(view => [view,{view}]),
  controls: [...controls.map((name,i) => [name, {view:'Approach',finish: Number(i===1), channel: Math.max(0,i-1)}]),
    ['Local returns disabled',{view:'Approach',local:3}]],
  transport: ['Cover','Head','Ridge','Scoop','Fin'].flatMap(view => [
    [view+' · no local return',{view,local:3}], [view+' · reflected',{view,channel:5}], [view+' · diffuse',{view,channel:6}],
    [view+' · no bounce',{view,local:2}], [view+' · no reflection',{view,local:1}], [view+' · roughness',{view,channel:3}]
  ])
}

// The callback runs while the swapchain texture is still current. Copy it
// once, then hash the unencoded bytes independently of contact sheet scaling.
async function capture({options, label, sheet, index, rows, reference}) {
  const studio = await window.loftReady
  const png = await studio.render(options, canvas => {
    const {width,height} = canvas
    if (!window.captureBuffer) {
      const pixels = document.createElement('canvas')
      pixels.width = width
      pixels.height = height
      window.captureBuffer = pixels.getContext('2d', {willReadFrequently:true})
    }
    const ctx = window.captureBuffer
    if (ctx.canvas.width!==width || ctx.canvas.height!==height) throw Error('Canvas resized during comparison')
    ctx.globalCompositeOperation = 'copy'
    ctx.drawImage(canvas,0,0)
    return reference ? canvas.toDataURL('image/png').split(',')[1] : null
  })
  const ctx = window.captureBuffer
  const {width,height} = ctx.canvas
  const pixels = ctx.getImageData(0,0,width,height).data
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256',pixels))
  const rgba = Array.from(digest, x => x.toString(16).padStart(2,'0')).join('')
  // At the bank this patch sees the turbine in the sleeve, clear of the
  // luminous disc. Returning the blue mesh pigment flips green and blue.
  if (reference) {
    const sleeve=[0,0,0]
    for (let y=775;y<820;y++) for (let x=1226;x<1237;x++) {
      const start=4*(width*y+x)
      for (let c=0;c<3;c++) sleeve[c]+=pixels[start+c]
    }
    if (!(sleeve[0]>sleeve[1] && sleeve[1]>sleeve[2]))
      throw Error('Expected warm turbine reflection at frame 492, got '+sleeve.map(x=>Math.round(x/495)))
  }
  // Measure the actual display change on a fixed lens. An incoming-light
  // debug image alone can look convincing even if Beauty ignores it.
  let difference
  if (sheet==='airframe' && ['Cover','Head','Ridge','Scoop','Fin'].includes(options.view)) {
    window.localReferences??=new Map()
    window.localReferences.set(options.view,pixels)
  }
  if (sheet==='transport' && options.local) {
    const reference=window.localReferences.get(options.view)
    let changed=0, delta=0
    for (let i=0;i<pixels.length;i+=4) {
      const r=Math.abs(reference[i]-pixels[i])
      const g=Math.abs(reference[i+1]-pixels[i+1])
      const b=Math.abs(reference[i+2]-pixels[i+2])
      delta+=r+g+b
      if (Math.max(r,g,b)>=4) changed++
    }
    difference={meanRGB8:delta/(3*width*height),fraction4:changed/(width*height)}
  }
  let min=255, max=0, total=0
  for (let i=0;i<pixels.length;i+=4) {
    const y = (54*pixels[i]+183*pixels[i+1]+19*pixels[i+2])/256
    min = Math.min(min,y)
    max = Math.max(max,y)
    total += y
  }
  // A single nonfinite tap can spread into an opaque black tile during
  // glare. Track consecutive black columns on every row, without assuming
  // that the bad rectangle aligns to a grid or starts at an 80px boundary.
  let blackTile = null
  if (options.view==='Gear' || options.view==='Hangar') {
    const heights = new Uint16Array(width)
    for (let y=0;y<height && !blackTile;y++) {
      let run=0
      for (let x=0;x<width;x++) {
        const i=4*(x+y*width)
        heights[x]=(pixels[i]|pixels[i+1]|pixels[i+2])===0 ? heights[x]+1 : 0
        run=heights[x]>80 ? run+1 : 0
        if (run>80) {blackTile=[x-80,y-80];break}
      }
    }
  }
  if (sheet) {
    const w=720, h=Math.round(w*height/width), gap=10, bar=42
    if (!index) {
      const panel = document.createElement('canvas')
      panel.width = 3*(w+gap)+gap
      panel.height = rows*(h+bar+gap)+gap
      window.sheetContext = panel.getContext('2d')
      const s = window.sheetContext
      s.fillStyle = '#10141a'
      s.fillRect(0,0,panel.width,panel.height)
      s.font = '500 21px system-ui'
      s.fillStyle = '#e0e8f2'
      s.imageSmoothingQuality = 'high'
    }
    const s=window.sheetContext
    const x=gap+(index%3)*(w+gap), y=gap+Math.floor(index/3)*(h+bar+gap)
    s.fillText(label,x+5,y+29)
    s.drawImage(ctx.canvas,x,y+bar,w,h)
  }
  return {png,rgba,blackTile,difference,size:[width,height],min,max,mean:total/(width*height)}
}

// Observe the application's own UI submissions. Wait for the real GPU
// completion promise before photographing the displayed canvas.
async function liveChecks(page, log) {
  await page.evaluate(async () => {
    const studio = await window.loftReady
    const render = studio.render.bind(studio)
    window.qaFrames = []
    studio.render = async (...args) => {
      const result = await render(...args)
      window.qaFrames.push({options:args[0],ticks:result.ticks,commands:result.commands})
      return result
    }
  })
  const canvas = page.locator('#ship')
  const cut = name => page.locator('#cuts').getByRole('button',{name,exact:true}).click()
  const frames = () => page.evaluate(() => window.qaFrames.length)
  async function observe(label, action) {
    const n = await frames()
    await action()
    await page.waitForFunction(n => window.qaFrames.length>n,n)
    const {options,ticks,commands} = await page.evaluate(() => window.qaFrames.at(-1))
    const image = await canvas.screenshot()
    const sha = createHash('sha256').update(image).digest('hex')
    console.log('UI',label,options.view,ticks,commands,sha.slice(0,16))
    assert.notEqual(sha,log.at(-1)?.sha,label+' did not change the displayed canvas')
    log.push({label,options,ticks,commands,sha})
    return options
  }
  for (const [name,view] of [['Cockpit','Deck'],['Wash','Wash'],['Rex','Rex'],['Hangar','Hangar']]) {
    const observed = await observe(name,()=>cut(name))
    assert.equal(observed.view,view)
    assert.equal(await page.inputValue('#view'),view)
  }
  for (const index of [3,1,2,0]) {
    const state=await observe('Local lighting '+index,()=>page.selectOption('#local',{index}))
    assert.equal(state.local,index)
  }
  const box = await canvas.boundingBox()
  const x = box.x+box.width/2, y = box.y+box.height/2
  const p = require('../../scenes/orbital_burn/fitted-lens.js')().pose('Hangar')
  const [,right,up] = require('../../scenes/orbital_burn/framing.js').fittedAxes(p)
  const scale = Math.min(box.width*1040/2400,box.height)/p.size
  const pan = await observe('Pan',async () => {
    await page.mouse.move(x,y)
    await page.mouse.down({button:'right'})
    await page.mouse.move(x+48,y+12)
    await page.mouse.up({button:'right'})
  })
  const pixels = axis => axis.reduce((sum,v,i)=>sum+v*(pan.aim[i]-p.aim[i])*scale,0)
  assert(Math.abs(pixels(right)+48)<.01 && Math.abs(pixels(up)-12)<.01,'Pan did not match the image scale')
  assert.equal(pan.time,log.at(-2).options.time)
  assert.equal(log.at(-1).ticks,log.at(-2).ticks)
  assert.equal(log.at(-1).commands,log.find(row=>row.label==='Hangar').commands-6,
    'Panning the hangar should reuse the light and shadow maps')
  const panned=log.at(-1).sha
  // Force a fresh light pass, then compare the full draw against the
  // camera-only update. They must have the same visible pixels.
  await observe('Pan normals',()=>page.selectOption('#channel',{index:2}))
  await observe('Pan full redraw',()=>page.selectOption('#channel',{index:0}))
  assert.equal(log.at(-1).sha,panned,'The pan reused stale illumination')
  const orbit = await observe('Orbit drag',async () => {
    await page.mouse.move(x,y)
    await page.mouse.down()
    await page.mouse.move(x+80,y+34)
    await page.mouse.up()
  })
  assert(Number.isFinite(orbit.yaw) && Number.isFinite(orbit.pitch))
  assert.deepEqual(orbit.aim,pan.aim)
  const zoom = await observe('Wheel zoom',()=>page.mouse.wheel(0,-160))
  assert(zoom.size>0 && zoom.range>0)
  const reset = await observe('Reset',()=>page.click('#reset'))
  assert.equal(reset.aim,undefined)
  assert.equal(log.at(-1).sha,log.find(row=>row.label==='Local lighting 0').sha,'Reset camera did not restore the displayed frame')
  const focus = await observe('Focus',()=>canvas.dblclick())
  assert(focus.aim?.every(Number.isFinite) && focus.range>0,'Focus missed the hull')
  const ignition = await observe('Ignition',()=>cut('Ignition'))
  assert.equal(ignition.time,1.66)
  await page.locator('summary').filter({hasText:'Fireflies'}).click()
  const rate = await observe('Fewer births',()=>page.locator('#spawnRate').press('PageDown'))
  assert(rate.controls.spawnRate<ignition.controls.spawnRate)
  const radius = await observe('Shorter radius',()=>page.locator('#radius').press('PageDown'))
  assert(radius.controls.radius<rate.controls.radius)
  assert.equal(radius.controls.spawnRate,rate.controls.spawnRate)

  const play = page.locator('#play')
  await play.click()
  assert.equal(await play.innerText(),'Pause')
  await page.waitForFunction(t=>window.qaFrames.at(-1).options.time>t,ignition.time)
  await play.click()
  assert.equal(await play.innerText(),'Play')
  const stopped = await page.inputValue('#time')
  // Allow an in-flight draw to finish, then watch three presentation slots.
  await page.evaluate(async () => {
    for(let n=0;n<3;n++) await new Promise(requestAnimationFrame)
  })
  assert.equal(await page.inputValue('#time'),stopped)
  log.push({label:'Play / pause',start:ignition.time,stopped:Number(stopped)})
}

async function main() {
  const browser = await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  const report = {chrome:browser.version(),captures:[],ui:[],errors:[]}
  try {
    const page = await browser.newPage({viewport:{width:1600,height:1000}})
    page.on('pageerror', e => {report.errors.push(e.message);console.error(e)})
    page.on('console', m => {
      if (m.type()==='error') {report.errors.push(m.text());console.error(m.text())}
    })
    await page.goto(pathToFileURL(file('index.html')).href+'?cinema=0&manual=1')
    report.adapter = await page.evaluate(async () => {
      const studio = await window.loftReady
      if (!studio || typeof studio.render!=='function') throw Error('Loft studio failed to initialize')
      const adapter = await navigator.gpu.requestAdapter()
      if (!adapter) throw Error('No WebGPU adapter')
      const {vendor,architecture,description,isFallbackAdapter} = adapter.info
      return {vendor,architecture,description,isFallbackAdapter}
    })
    report.bundleHash=await page.evaluate(async()=>{
      const {plan}=await window.loftReady
      if(plan.tables.Tree!==undefined)throw Error('Expected the Live renderer')
      return plan.sha256
    })
    console.log(report.adapter)
    assert(!report.adapter.isFallbackAdapter,'Fallback adapter')
    assert.doesNotMatch(JSON.stringify(report.adapter),/swiftshader|llvmpipe|software rasterizer/i)

    const hashes = new Map()
    async function shot(label, patch, layout={}) {
      const options = {view:'Flight',time:10.25,finish:0,channel:0,fold:0,...patch}
      const {png,...result} = await page.evaluate(capture, {label,options,...layout})
      report.captures.push({label,options,...result})
      console.log(label,result.rgba.slice(0,16),result.mean.toFixed(3),'peak',result.max,'blackTile',result.blackTile)
      assert.deepEqual(result.size,[2400,1040],label+' must match the delivery grid')
      assert(result.max>result.min,label+' produced a flat frame')
      if (result.difference) assert(result.difference.fraction4>0,label+' had no visible effect')
      if (result.blackTile) report.errors.push(label+' black 81px square at '+result.blackTile)
      // The bare chamber without coals peaked at luma 62 on this shot.
      if (options.view==='Flight' && options.time===4.03 && result.max<100)
        report.errors.push(label+' missing ember highlights, peak '+result.max)
      if (layout.reference) save('browser.png',png)
      return result.rgba
    }
    for (const [sheet,items] of Object.entries(sheets)) {
      for (const [index,[label,patch]] of items.entries()) {
        const reference = sheet==='flight' && patch.time===10.25
        const hash = await shot(label,patch,{sheet,index,rows:Math.ceil(items.length/3),reference})
        assert(!hashes.has(hash),label+' duplicated '+hashes.get(hash))
        hashes.set(hash,label)
      }
      const url = await page.evaluate(() => window.sheetContext.canvas.toDataURL('image/webp',.95))
      assert(url.startsWith('data:image/webp;base64,'))
      save('browser-'+sheet+'.webp',url.split(',')[1])
      if (sheet==='flight') {
        // Rewind through both the jump and the aperture, then advance
        // again. Compare raw delivered bytes, never lossy WebP encodings.
        for (const time of [10.25,4.03,10.25]) {
          const hash = await shot('Seek '+time,{time})
          assert.equal(hashes.get(hash),time.toFixed(2)+' s','Seek changed pixels at '+time+' s')
        }
      }
    }
    // An unwritten mip can retain light from a previous focus volume.
    // Turn every level off and return from a distant camera to the macro.
    await shot('Field off',{view:'Aft',local:3})
    const relit=await shot('Cover relit',{view:'Cover'})
    assert.equal(hashes.get(relit),'Cover','Changing cameras left stale local radiance')
    await liveChecks(page,report.ui)
    assert.deepEqual(report.errors,[])
    report.passed = true
  } catch (error) {
    report.passed = false
    report.failure = error.message
    throw error
  } finally {
    await browser.close()
    writeFileSync(file('browser-check.json'),JSON.stringify(report,null,2)+'\n')
  }
}
main().catch(error => {console.error(error);process.exitCode=1})
