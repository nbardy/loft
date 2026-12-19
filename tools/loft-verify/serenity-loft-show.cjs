// After packaging show.html, from the project root:
// ~/.local/bin/agent-build --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-loft-show.cjs [out/fitted-loft]
const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const {readFileSync,writeFileSync,mkdtempSync,unlinkSync,rmdirSync} = require('node:fs')
const {tmpdir} = require('node:os')
const {resolve} = require('node:path')
const {pathToFileURL} = require('node:url')
const {chromium} = require('playwright')

const file = name => resolve(process.argv[2] || 'out/fitted-loft',name)
const frame = 492, time = frame/48
const trace = JSON.parse(readFileSync(file('flight.json')))

async function photograph(page, name) {
  // Some cwebp builds reject a bare "-" input filename.
  const bytes = await page.screenshot({fullPage:true})
  const dir = mkdtempSync(resolve(tmpdir(),'loft-shot-'))
  const input = resolve(dir,'frame.png')
  writeFileSync(input,bytes)
  try {
    execFileSync('cwebp',['-quiet','-m','1','-q','95','-o',file(name),input])
    console.log('Saved',name)
  } finally {
    unlinkSync(input)
    rmdirSync(dir)
  }
}

// Sample the decoded video and the live submission at native resolution.
// Avoid CSS scaling, player overlays and screenshots in codec measurements.
function compareFrame(index) {
  const source=window.livePixels, movie=window.moviePixels
  const crops={
    80:{Chamber:[880,360,640,320]},
    252:{Throat:[996,172,768,658],Glass:[1704,280,300,358]},
    492:{Glass:[738,366,320,160],Hull:[1100,216,320,160],Pod:[1510,622,320,160],
      Neck:[1470,280,358,144],Fin:[440,324,364,181]},
    528:{Neck:[1468,274,382,144],Glass:[490,380,340,260]}
  }[index]
  function measure([left,top,width,height]){
    const luma=(data,i)=>.299*data[i]+.587*data[i+1]+.114*data[i+2]
    let error=0,energy=0,cross=0
    for(let y=top;y<top+height;y++)for(let x=left;x<left+width;x++){
      const i=4*(y*2400+x)
      error+=Math.abs(source[i]-movie[i])+Math.abs(source[i+1]-movie[i+1])+Math.abs(source[i+2]-movie[i+2])
      if(x===left || y===top)continue
      // Same two-axis fit as serenity-compare.py.
      for(const j of [i-4,i-4*2400]){
        const delta=luma(source,i)-luma(source,j)
        energy+=delta*delta
        cross+=delta*(luma(movie,i)-luma(movie,j))
      }
    }
    return {mae:error/(3*width*height),lumaGradientGain:energy?cross/energy:null}
  }
  return Object.fromEntries(Object.entries({Frame:[0,0,2400,1040],...crops}).map(([k,rect])=>[k,measure(rect)]))
}

// Verify the actual MP4 offered by the dialog against this exact probe.
function probe() {
  const movie = file('flight.mp4')
  assert.equal(createHash('sha256').update(readFileSync(movie)).digest('hex'),trace.movieHash)
  const {streams} = JSON.parse(execFileSync('ffprobe',['-v','error','-show_entries',
    'stream=codec_name,codec_type,width,height,avg_frame_rate,nb_frames,duration,sample_rate,channels',
    '-of','json',movie]))
  const v = streams.find(s=>s.codec_type==='video')
  const a = streams.find(s=>s.codec_type==='audio')
  assert(v?.codec_name==='av1' && v.width===2400 && v.height===1040 && +v.duration===18 &&
    v.avg_frame_rate==='48/1' && +v.nb_frames===864,'Unexpected picture format or timing')
  assert(a?.codec_name==='aac' && a.channels===2 && +a.sample_rate===48000 &&
    Math.abs(+a.duration-18)<=1/48000,'Expected continuous stereo score')
  return streams
}

async function main() {
  const report = {frame,time,streams:probe(),source:trace.rgbaSHA256[frame],errors:[]}
  const browser = await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try {
    report.chrome = browser.version()
    const page = await browser.newPage({viewport:{width:1600,height:1120},offline:true})
    const url = pathToFileURL(file('show.html'))
    // Offline mode alone still lets a loose .wasm, mesh or movie load from
    // the build directory. Only the document may come from disk.
    page.on('request',request=>{
      const asset=new URL(request.url())
      if(asset.protocol==='blob:'||asset.protocol==='data:')return
      if(asset.protocol==='file:'&&asset.pathname===url.pathname)return
      report.errors.push('External resource in standalone viewer '+asset.href)
    })
    page.setDefaultTimeout(60000)
    page.on('pageerror',e=>report.errors.push(e.message))
    page.on('console',msg=>{if(msg.type()==='error') report.errors.push(msg.text())})
    // Change the lens, finish and lighting before the handoff, then select a
    // different swarm preset so a stale simulation cannot pass this test.
    url.search = 'view=Rex&time=1.66&finish=1&channel=2&local=3'
    await page.goto(url.href,{timeout:120000})
    console.log('Opened offline page in Chrome',report.chrome)
    report.adapter = await page.evaluate(async () => {
      const studio = await window.loftReady
      if(!studio?.render) throw Error('Missing live Loft renderer')
      const adapter = await navigator.gpu.requestAdapter()
      if(!adapter) throw Error('Missing WebGPU adapter')
      const {vendor,architecture,description,isFallbackAdapter} = adapter.info
      window.liveFrames = []
      const render = studio.render.bind(studio)
      // Observe only UI submissions. Never request another render to
      // compute the hash, which would bypass the inspect handler.
      studio.render = async (options,capture,interactive) => {
        let pixels
        const result = await render(options,canvas=>{
          const copy=document.createElement('canvas')
          copy.width=canvas.width
          copy.height=canvas.height
          const ctx=copy.getContext('2d',{alpha:false,willReadFrequently:true})
          ctx.drawImage(canvas,0,0)
          pixels=ctx.getImageData(0,0,copy.width,copy.height).data
          window.livePixels=pixels
          return capture?.(canvas)
        },interactive)
        const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256',pixels))
        const rgba = Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('')
        window.liveFrames.push({options,rgba,samples:studio.sampleCount})
        return result
      }
      return {vendor,architecture,description,isFallbackAdapter}
    })
    assert(!report.adapter.isFallbackAdapter)
    assert.deepEqual(await page.evaluate(()=>JSON.parse(document.getElementById('exposures').textContent)),trace.samples)
    console.log('Initial scene ready',report.adapter)
    assert.doesNotMatch(JSON.stringify(report.adapter),/swiftshader|llvmpipe|software rasterizer/i)
    const clocks = page.locator('summary').filter({hasText:'Fireflies'})
    await clocks.click()
    await page.selectOption('#pattern','Spiral')
    await page.waitForFunction(speed=>window.liveFrames.at(-1)?.options.controls.speed===speed,
      require('../../scenes/orbital_burn/fireflies.js').fireflyPatterns.Spiral.speed,{timeout:90000})
    report.before = await page.evaluate(()=>window.liveFrames.at(-1).options)
    assert.equal(report.before.view,'Rex')
    assert.equal(report.before.local,3)
    assert.equal(report.before.controls.speed,require('../../scenes/orbital_burn/fireflies.js').fireflyPatterns.Spiral.speed)
    await clocks.click()
    await page.click('#watch')
    await page.waitForFunction(()=>{
      const v=document.getElementById('recording')
      if(v.error) throw Error(v.error.message)
      return !v.paused && v.currentTime>.25 && v.readyState>=2 && v.getVideoPlaybackQuality().totalVideoFrames>1
    })
    report.playback = await page.evaluate(async t=>{
      const video=document.getElementById('recording')
      video.pause()
      const {videoWidth,videoHeight,duration,currentTime,webkitAudioDecodedByteCount} = video
      const {totalVideoFrames,droppedVideoFrames} = video.getVideoPlaybackQuality()
      const download=document.getElementById('download')
      if(!video.closest('dialog').open || !video.src.startsWith('blob:') || download.href!==video.src)
        throw Error('Movie and download must share the packaged blob')
      const mp4=await (await fetch(download.href)).arrayBuffer()
      const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',mp4))
      const movieHash=Array.from(digest,b=>b.toString(16).padStart(2,'0')).join('')
      // A presentation queued before pause can still report its timestamp.
      video.requestVideoFrameCallback(function presented(_,meta){
        if(meta.mediaTime<t-.5/48) video.requestVideoFrameCallback(presented)
        else window.seekFrame=meta.mediaTime
      })
      video.currentTime=t
      return {videoWidth,videoHeight,duration,currentTime,totalVideoFrames,droppedVideoFrames,
        webkitAudioDecodedByteCount,movieHash}
    },time)
    assert.equal(report.playback.movieHash,trace.movieHash)
    assert.equal(report.playback.videoWidth,2400)
    assert.equal(report.playback.videoHeight,1040)
    assert(Math.abs(report.playback.duration-18)<1/48)
    await page.waitForFunction(()=>{
      const v=document.getElementById('recording')
      return !v.seeking && v.readyState>=2 && window.seekFrame!==undefined
    })
    report.mediaTime = await page.evaluate(()=>window.seekFrame)
    assert.equal(Math.round(report.mediaTime*48),frame,'Decoder did not display frame 492')
    await page.mouse.move(2,2)
    await photograph(page,'theater.webp')
    await page.click('#inspect')
    await page.waitForFunction(({t,n})=>{
      const last=window.liveFrames.at(-1)
      return last?.options.time===t && last.options.view==='Flight' && !last.options.motion && last.samples===n
    },{t:time,n:trace.samples[frame]},{timeout:180000})
    report.inspected = await page.evaluate(()=>{
      if(document.getElementById('theater').open || !document.getElementById('recording').paused)
        throw Error('Movie did not close and pause')
      return {...window.liveFrames.at(-1),preset:document.getElementById('pattern').value}
    })
    const {options,preset,rgba} = report.inspected
    assert.deepEqual([options.view,options.time,options.finish,options.channel,options.local,preset],
      ['Flight',time,0,0,0,'Ripple'])
    assert.deepEqual(options.controls,require('../../scenes/orbital_burn/fitted-lens.js')().settings)
    assert.equal(rgba,report.source,'Live inspection differs from the pre-encode source')
    console.log('Reproduced the raw orbit frame after changing camera, finish, channel and swarm')
    await page.mouse.move(2,2)
    await photograph(page,'show.webp')

    // Cover ignition, glass and the first sample of the 11 s segment.
    // Seek into each frame, then go backwards to the bank for the picker.
    report.decoded={}
    for(const index of [80,252,528,frame]){
      await page.click('#watch')
      await page.evaluate(i=>{
        const video=document.getElementById('recording')
        video.pause()
        window.seekFrame=undefined
        video.requestVideoFrameCallback(function presented(_,meta){
          if(Math.round(meta.mediaTime*48)===i)window.seekFrame=i
          else video.requestVideoFrameCallback(presented)
        })
        video.currentTime=(i+.25)/48
      },index)
      await page.waitForFunction(i=>window.seekFrame===i,index)
      await page.evaluate(()=>{
        const canvas=document.createElement('canvas')
        canvas.width=2400
        canvas.height=1040
        const ctx=canvas.getContext('2d',{alpha:false,willReadFrequently:true})
        ctx.drawImage(document.getElementById('recording'),0,0)
        window.moviePixels=ctx.getImageData(0,0,2400,1040).data
      })
      await page.click('#inspect')
      await page.waitForFunction(({i,n})=>{
        const last=window.liveFrames.at(-1)
        return Math.abs(last?.options.time*48-i)<1e-8 && !last.options.motion && last.samples===n
      },{i:index,n:trace.samples[index]},{timeout:180000})
      const replay=await page.evaluate(()=>window.liveFrames.at(-1))
      assert.equal(replay.rgba,trace.rgbaSHA256[index],'Incorrect frame after seek to '+index)
      report.decoded[index]=await page.evaluate(compareFrame,index)
      console.log('Matched frame',index,report.decoded[index])
      if(index===80)report.ignition=replay
    }

    // The preview navigates to a fresh renderer. Inspect its initial UI
    // state rather than submitting another frame with the expected camera.
    const full = await page.evaluate(async ()=>(await window.loftReady).plan)
    assert.equal(full.sha256,trace.bundleHash)
    // An embedded thumbnail must open the corresponding full-resolution
    // camera. A static picture can look right even with the old rig.
    await page.click('#browse')
    const names=await page.locator('#views [data-camera]').evaluateAll(async buttons=>{
      await Promise.all(buttons.map(button=>button.querySelector('img').decode()))
      return buttons.map(b=>b.dataset.camera)
    })
    assert.deepEqual(names.sort(),Object.keys(require('../../scenes/orbital_burn/fitted-lens.js')().views).sort())
    const qa=JSON.parse(readFileSync(file('cinema-check.json')))
    for(const view of ['Ring','Hinge','Vane','Wash','Rex','Flight']){
      if(view!=='Ring')await page.click('#browse')
      await page.click('#views [data-camera="'+view+'"]')
      await page.waitForFunction(name=>{
        const last=window.liveFrames.at(-1)
        return last?.options.view===name && !last.options.motion && last.samples===24
      },view,{timeout:180000})
      const inspected=await page.evaluate(()=>window.liveFrames.at(-1))
      assert.equal(inspected.options.time,time)
      assert.equal(inspected.rgba===report.source,view==='Flight')
      if(view!=='Ring'&&view!=='Flight'){
        assert.equal(inspected.rgba,qa.captures.find(c=>c.label===view).rgba,
          view+' changed between the full-resolution study and the offline camera picker')
      }
    }
    report.cameras=names
    await page.locator('#ship').focus()
    await page.keyboard.press('Shift+ArrowRight')
    await page.waitForFunction(()=>window.liveFrames.at(-1).options.aim!==undefined)
    const framing=await page.evaluate(async()=>(await window.loftReady).cameraEdits())
    assert.equal(framing.aim.length,3)
    await Promise.all([
      page.waitForURL(url=>url.searchParams.get('preview')==='1',{timeout:120000}),
      page.selectOption('#grid','preview')
    ])
    report.preview = await page.evaluate(async ()=>{
      const {plan,cameraEdits}=await window.loftReady
      const canvas=document.getElementById('ship')
      return {size:[canvas.width,canvas.height],passes:plan.passes,hash:plan.sha256,
        framing:cameraEdits(),
        grid:document.getElementById('grid').value,view:document.getElementById('view').value,
        time:Number(document.getElementById('time').value)}
    })
    const preview=report.preview
    assert.deepEqual(preview.size,[960,416])
    assert.deepEqual(preview.passes,full.passes)
    assert.deepEqual(preview.framing,framing,'Resolution switch lost the pan')
    assert.deepEqual([preview.grid,preview.view,preview.time],['preview','Flight',time])
    await page.mouse.move(2,2)
    await photograph(page,'preview.webp')
    // Change the renderer in the UI, after a pan and resolution change.
    // Check both the GPU pass list and a restored edit, so a selector
    // which merely relabels the same graph cannot pass.
    await page.selectOption('#samples','8')
    await page.locator('summary').filter({hasText:'Light & lens'}).click()
    await page.locator('#sun').fill('38')
    await page.locator('#raw').check()
    await page.waitForFunction(()=>document.getElementById('progress').textContent==='8 spp')
    const mode=async value=>{
      await Promise.all([
        page.waitForURL(u=>u.searchParams.get('cinema')===value,{timeout:120000}),
        page.selectOption('#engine',{index:Number(value)})
      ])
      const info=await page.evaluate(async()=>{
        const {plan,edits}=await window.loftReady
        const {aim,sun,raw,samples}=edits()
        return {size:plan.size,hash:plan.sha256,view:document.getElementById('view').value,aim,sun,raw,samples,
          traced:plan.passes.some(p=>p.name==='trace_mesh'),visible:!document.getElementById('grain').hidden}
      })
      assert.deepEqual(info.size,[960,416])
      assert.deepEqual(info.aim,framing.aim)
      assert.deepEqual([info.view,info.sun,info.samples,info.raw],['Flight',38,'8',1])
      assert.equal(info.traced,value==='1')
      assert.equal(info.visible,info.traced)
      return info.hash
    }
    const fast=await mode('0'),cinema=await mode('1')
    assert.notEqual(fast,cinema)
    assert.equal(cinema,preview.hash)
    await page.waitForFunction(()=>document.getElementById('progress').textContent==='8 spp')
    const [download]=await Promise.all([page.waitForEvent('download'),page.click('#save')])
    const still=readFileSync(await download.path())
    assert.equal(still.toString('ascii',8,12),'WEBP')
    report.switch={fast,cinema,stillBytes:still.length}
    console.log('Engine, camera and light edits survived the round trip. Saved the preview.')
    assert.deepEqual(report.errors,[])
    report.passed=true
    console.log(report)
  } catch (error) {
    report.passed=false
    report.failure=error.message
    throw error
  } finally {
    await browser.close()
    writeFileSync(file('show-check.json'),JSON.stringify(report,null,2)+'\n')
  }
}
main().catch(e=>{console.error(e);process.exitCode=1})
