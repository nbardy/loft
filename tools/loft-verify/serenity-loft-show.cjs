// After packaging show.html, from the project root:
// ~/.local/bin/agent-build --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-loft-show.cjs [out/fitted-loft]
const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const {readFileSync,writeFileSync} = require('node:fs')
const {resolve} = require('node:path')
const {pathToFileURL} = require('node:url')
const {chromium} = require('playwright')

const file = name => resolve(process.argv[2] || 'out/fitted-loft',name)
const frame = 492, time = frame/48
const trace = JSON.parse(readFileSync(file('flight.json')))

async function photograph(page, name) {
  const png = await page.screenshot({fullPage:true})
  execFileSync('cwebp',['-quiet','-q','95','-o',file(name),'-'],{input:png})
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
    const page = await browser.newPage({viewport:{width:1600,height:1120}})
    page.on('pageerror',e=>report.errors.push(e.message))
    page.on('console',msg=>{if(msg.type()==='error') report.errors.push(msg.text())})
    // Change all four camera controls before the handoff, then select a
    // different swarm preset so a stale simulation cannot pass this test.
    const url = pathToFileURL(file('show.html'))
    url.search = 'view=Rex&time=1.66&finish=1&channel=2'
    await page.goto(url.href,{timeout:120000})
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
      studio.render = async (options,capture) => {
        let pixels
        const result = await render(options,canvas=>{
          const copy=document.createElement('canvas')
          copy.width=canvas.width
          copy.height=canvas.height
          const ctx=copy.getContext('2d',{alpha:false,willReadFrequently:true})
          ctx.drawImage(canvas,0,0)
          pixels=ctx.getImageData(0,0,copy.width,copy.height).data
          return capture?.(canvas)
        })
        const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256',pixels))
        const rgba = Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('')
        window.liveFrames.push({options,rgba})
        return result
      }
      return {vendor,architecture,description,isFallbackAdapter}
    })
    assert(!report.adapter.isFallbackAdapter)
    assert.doesNotMatch(JSON.stringify(report.adapter),/swiftshader|llvmpipe|software rasterizer/i)
    const clocks = page.locator('summary').filter({hasText:'Fireflies'})
    await clocks.click()
    await page.selectOption('#pattern','Spiral')
    await page.waitForFunction(()=>window.liveFrames.length>0)
    report.before = await page.evaluate(()=>window.liveFrames.at(-1).options)
    assert.equal(report.before.view,'Rex')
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
    await page.waitForFunction(t=>window.liveFrames.at(-1)?.options.time===t,time)
    report.inspected = await page.evaluate(()=>{
      if(document.getElementById('theater').open || !document.getElementById('recording').paused)
        throw Error('Movie did not close and pause')
      return {...window.liveFrames.at(-1),preset:document.getElementById('pattern').value}
    })
    const {options,preset,rgba} = report.inspected
    assert.deepEqual([options.view,options.time,options.finish,options.channel,preset],['Flight',time,0,0,'Ripple'])
    assert.deepEqual(options.controls,require('../../scenes/orbital_burn/fitted-lens.js')().settings)
    assert.equal(rgba,report.source,'Live inspection differs from the pre-encode source')
    await page.mouse.move(2,2)
    await photograph(page,'show.webp')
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
