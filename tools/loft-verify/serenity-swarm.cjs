// Run after scenes/orbital_burn/build.cjs. The default uses SwiftShader.
// Pass --hardware for the browser's native adapter. Readback here is for
// verification only. The lab draws directly from the same resident buffers.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')

async function study(hardware) {
  function check(ok,message) {
    if(!ok) throw Error(message)
  }
  const adapter=await navigator.gpu?.requestAdapter()
  check(adapter,'WebGPU unavailable')
  const {architecture,vendor,description}=adapter.info
  check((architecture==='swiftshader')!==hardware,'Unexpected adapter '+architecture)
  const device=await adapter.requestDevice()
  let problem
  device.addEventListener('uncapturederror',e=>{problem=e.error})
  device.lost.then(info=>{problem=Error(info.message||'Lost WebGPU device')})
  try {
    const sim=await makeSwarm(device)
    const {Vessel,Sprites}=sim.buffers
    const read=device.createBuffer({size:Vessel.size+Sprites.size,usage:GPUBufferUsage.COPY_DST|GPUBufferUsage.MAP_READ})
    const feed={spawnRate:80,speed:.8,radius:.22,pull:.035,echoes:false,flight:false,lead:0}
    const lens={roll:0,tangent:1.5}
    let tick=0, maxAlignmentError=0
    function reset() {
      const enc=device.createCommandEncoder()
      sim.reset(enc)
      device.queue.submit([enc.finish()])
      tick=0
    }
    async function advance(ticks,settings=feed,stroke=[]) {
      while(ticks>0) {
        const n=Math.min(24,ticks), enc=device.createCommandEncoder()
        sim.advance(enc,n,settings,lens,stroke,null,false)
        device.queue.submit([enc.finish()])
        tick+=n
        ticks-=n
        stroke=[]
        if(tick%192<n) await device.queue.onSubmittedWorkDone()
        if(problem) throw problem
      }
    }
    async function sample() {
      const enc=device.createCommandEncoder()
      enc.copyBufferToBuffer(Vessel,0,read,0,Vessel.size)
      enc.copyBufferToBuffer(Sprites,0,read,Vessel.size,Sprites.size)
      device.queue.submit([enc.finish()])
      await read.mapAsync(GPUMapMode.READ)
      const bytes=read.getMappedRange().slice(0)
      read.unmap()
      if(problem) throw problem
      const words=new Uint32Array(bytes), f=new Float32Array(bytes)
      const count=words[1], births=words[5], alignment=f[6], pressure=f[11]
      check(words[4]===tick && (!tick || words[0]===6) && !words[2] && !words[3],
        'Bad draw or tick '+words.slice(0,6)+' at '+tick)
      check(count<=2666 && count<=births,'Impossible population '+count)
      const sprites=new Float32Array(bytes,Vessel.size,count*16)
      check(sprites.every(Number.isFinite) && f.slice(6,24).every(Number.isFinite),'Non-finite state at '+tick)
      check(pressure>=0 && pressure<=1,'Pressure out of bounds')
      let x=0,y=0
      const ids=new Set()
      for(let i=0;i<sprites.length;i+=16) {
        const phase=sprites[i+8], id=sprites[i+9]
        check(phase>=0 && phase<1 && id>0 && id<=births && !ids.has(id),'Bad phase or ID '+id)
        ids.add(id)
        x+=Math.cos(2*Math.PI*phase)
        y+=Math.sin(2*Math.PI*phase)
      }
      const error=Math.abs(alignment-Math.hypot(x,y)/Math.max(1,count))
      maxAlignmentError=Math.max(maxAlignmentError,error)
      check(error<.0001,'Alignment error '+error+' at '+tick)
      return {count,births,alignment,pressure,ids,sprites,opening:f[8],power:f[10],
        state:words.subarray(0,Vessel.size/4+count*16)}
    }
    function identical(a,b) {
      return a.state.length===b.state.length && a.state.every((v,i)=>v===b.state[i])
    }

    // Observe an actual flash. Check the *next* step against all pairs,
    // independent of the GPU's insertion order and cell boundaries.
    reset()
    check((await sample()).count===0,'Reset retained motes')
    await advance(240)
    const start=await sample()
    check(start.count>=200 && start.count<=224 && start.pressure>0,'Feed or flash charge inactive')
    let before=start, contacts=0, early
    const p=before.sprites
    for(let n=0;n<24 && (!contacts || n<4);n++) {
      const a=before.sprites
      await advance(1)
      const after=await sample(), b=after.sprites
      for(let i=0;i<a.length;i+=16) {
        let hits=0
        for(let j=0;j<a.length;j+=16) {
          if(i===j || a[j+10]!==0) continue
          const d=Math.hypot(a[i]-a[j],a[i+1]-a[j+1],a[i+2]-a[j+2])
          if(d<feed.radius) hits++
        }
        contacts+=hits
        const receptive=(a[i+10]+1/96)*feed.speed>=.15
        const next=a[i+8]*(1+feed.pull)**(receptive?hits:0)+feed.speed/96
        check(Math.abs(b[i+8]-(next>=1?0:next))<.0001,'Wrong phase after '+hits+' flashes on '+a[i+9])
      }
      if(n===3) early=after
      before=after
    }
    check(contacts>0,'No direct signals observed')

    // Turn reflections on from a known state. No echo may arrive in the
    // first four steps. Then at least one clock must differ from control.
    await advance(272-tick)
    const dry=await sample()
    reset()
    await advance(240)
    check(identical(start,await sample()),'Reset did not replay the same state')
    const wet={...feed,echoes:true}
    await advance(4,wet)
    check(identical(early,await sample()),'An echo arrived before its travel delay')
    await advance(28,wet)
    const reflected=await sample()
    const echoChanges=[...dry.ids].filter((_,i)=>dry.sprites[16*i+8]!==reflected.sprites[16*i+8]).length
    check(echoChanges>0,'No delayed reflections received')

    // Aim at a real projected position. Verify the entire affected set
    // against the post-motion positions, including the swept segment.
    reset()
    await advance(240)
    const scale=520/(lens.tangent*(p[2]+2.19))
    const u=600-p[0]*scale, v=260-p[1]*scale
    await advance(1,feed,[[[u-80,v],[u+80,v]]])
    const dragged=await sample()
    reset()
    await advance(241)
    const untouched=await sample()
    let changed=0
    for(let i=0;i<untouched.sprites.length;i+=16) {
      const a=untouched.sprites, b=dragged.sprites
      const s=520/(lens.tangent*(a[i+2]+2.19))
      const dx=Math.max(0,Math.abs(600-a[i]*s-u)-80), dy=260-a[i+1]*s-v
      const hit=a[i+8]!==b[i+8]
      check(hit===(dx*dx+dy*dy<76*76),'Stroke footprint mismatch for '+a[i+9])
      if(hit) changed++
    }
    check(changed && changed<untouched.count,'Drag did not scatter a local subset')

    // Eight natural cycles. Average the last two at ten points per
    // cycle, using the independently checked alignment from the GPU.
    async function synchrony(settings) {
      await advance(720-tick,settings)
      let sum=0
      for(let i=0;i<20;i++) {
        await advance(12,settings)
        sum+=(await sample()).alignment
      }
      return sum/20
    }
    const coupled=await synchrony(feed)
    const full=await sample()
    const off={...feed,spawnRate:0}
    await advance(96,off)
    const survivors=await sample()
    check(survivors.count>full.count/2 && [...survivors.ids].every(id=>full.ids.has(id)),
      'Stopping feed replaced or cleared the population')
    await advance(16*96,off)
    const empty=await sample()
    check(!empty.count && empty.births===full.births && empty.pressure<full.pressure,'Drain failed')
    await advance(96)
    const fresh=await sample()
    check(fresh.count && [...fresh.ids].every(id=>id>full.births),'Re-feed reused an expired ID')
    reset()
    const control=await synchrony({...feed,pull:0})
    check(coupled>.7 && control<.2,'Clock alignment '+JSON.stringify({coupled,control}))

    reset()
    // Sample the actual compacted swarm. A painted screen-space ripple
    // would leave the first high-energy ticks in the outer bands empty.
    const first=[0,0,0]
    let central=0, strikes=0, maxWallError=0, ripple
    for(let n=208;n<=300;n+=4) {
      await advance(n-tick,fireflyPatterns.Ripple)
      const {sprites,count}=await sample()
      if(n===236) ripple=sprites
      for(let j=0;j<sprites.length;j+=16) {
        const r=Math.hypot(sprites[j],sprites[j+1])
        if(sprites[j+15]<.5) {
          const u=(-sprites[j+14]-1.354)/.845
          const error=Math.abs(Math.hypot(sprites[j+12],sprites[j+13])-(.433-.075*u-.264*u*u))
          maxWallError=Math.max(maxWallError,error)
          check(error<1e-5,'Strike off wall by '+error+' at tick '+n)
          strikes++
        }
        if(n===216 && r<.059) central+=1/count
        // A recent independent pulse can be brighter than the pilot.
        // After 7% of a .32 Hz cycle, its tail alone cannot reach .19.
        if(sprites[j+3]<.19 || sprites[j+8]<.07) continue
        const band=r<.059?0:r>.226?2:r>.105 && r<.175?1:-1
        if(band>=0 && !first[band]) first[band]=n
      }
    }
    check(strikes>0,"No strikes reached glass")
    check(central>.15 && first[0]>=216 && first[0]<=224 && first[1]>first[0] && first[2]>first[1] && first[2]>=first[0]+20,
      'Invalid core launch '+JSON.stringify({central,first}))

    reset()
    // The two presets differ only in their relay delays. A stale Dials
    // upload would leave every coal equally bright halfway to the rim.
    await advance(236,fireflyPatterns.Radial)
    const radial=(await sample()).sprites
    let shifted=0
    for(let i=0;i<Math.min(ripple.length,radial.length);i+=16) {
      if(ripple[i+9]===radial[i+9] && Math.abs(ripple[i+3]-radial[i+3])>.1) shifted++
    }
    check(shifted>0,'Directional ripple had no effect on resident fireflies')

    // Compare both optical calculations on the very same GPU state.
    // Independent simulations can drift, even with the same feed settings.
    const motes=new Float32Array(radial.length/2)
    for(let i=0;i<radial.length;i+=16) motes.set(radial.subarray(i,i+8),i/2)
    const cpu=chamberLighting(orbitCamera(0,1200,520,{motes}))
    const gpu=device.createBuffer({size:chamberMap().byteLength,usage:GPUBufferUsage.STORAGE|GPUBufferUsage.COPY_SRC})
    const pipe=await device.createComputePipelineAsync({layout:'auto',
      compute:{module:device.createShaderModule({code:sim.draw}),entryPoint:'illuminate'}})
    const enc=device.createCommandEncoder(),lamp=enc.beginComputePass()
    lamp.setPipeline(pipe)
    lamp.setBindGroup(0,device.createBindGroup({layout:pipe.getBindGroupLayout(0),
      entries:[sim.buffers.Dials,Vessel,Sprites,gpu].map((buffer,i)=>({binding:[0,1,2,4][i],resource:{buffer}}))}))
    lamp.dispatchWorkgroups(16,8)
    lamp.end()
    enc.copyBufferToBuffer(gpu,chamberOffset*4,read,0,cpu.byteLength)
    device.queue.submit([enc.finish()])
    await read.mapAsync(GPUMapMode.READ)
    const fields=new Uint32Array(read.getMappedRange(),0,cpu.length)
    let lightingError=0
    for(let i=0;i<cpu.length;i++) lightingError=Math.max(lightingError,
      Math.abs((cpu[i]&65535)-(fields[i]&65535)),Math.abs((cpu[i]>>>16)-(fields[i]>>>16)))
    read.unmap()
    gpu.destroy()
    check(cpu.some(x=>x>>>16) && lightingError<=4,'Chamber light error in 16-bit levels '+lightingError)

    reset()
    const flight={...fireflyPatterns.Ripple,flight:true,lead:140,echoes:true}
    await advance(flight.lead+12*96,flight)
    const charged=await sample()
    await advance(2*96,flight)
    const vented=await sample()
    check(charged.count>0 && charged.pressure>0 && charged.opening>0,'Launch vessel did not charge')
    check(!vented.count && vented.power===1 && vented.pressure<charged.pressure,'Launch did not vent')
    return {adapter:{architecture,vendor,description},contacts,echoChanges,changed,coupled,control,maxAlignmentError,central,first,shifted,lightingError,strikes,maxWallError,
      population:{live:full.count,drained:empty.count,fresh:fresh.count},
      launch:{before:charged.count,after:vented.count,pressure:[charged.pressure,vented.pressure]}}
  } finally {device.destroy()}
}

// The clock meter can work with a broken indirect draw. Compare the same
// exposure with and without the clock arcs in the actual GPU attachment.
async function verifyDraw() {
  const canvas=document.createElement('canvas')
  canvas.width=1200
  canvas.height=520
  let error
  const live=await liveSwarm(canvas,()=>{},e=>{error=e})
  try {
    const photos=[]
    // Compare the same subframe twice around a half-tick presentation.
    // Only the first submission advances physics. No camera motion here.
    for(const [ticks,clocks,fraction] of [[96,false,1],[0,true,1],[0,false,.5],[0,false,1]]) {
      while(!error && !live.frame(0,ticks,{spawnRate:80,speed:.8,radius:.22,pull:.035,echoes:false},
                     {roll:0,tangent:1.5},[],null,clocks,false,fraction)) await new Promise(requestAnimationFrame)
      if(error) throw error
      // Read before the browser presents and clears its swapchain.
      // An unpresented WebGPU canvas can be blank when composited on
      // software. Decode a lossless snapshot of this exact submission.
      const capture=new Image()
      capture.src=canvas.toDataURL()
      await capture.decode()
      const ctx=document.createElement('canvas').getContext('2d')
      ctx.canvas.width=1200
      ctx.canvas.height=520
      ctx.drawImage(capture,0,0)
      photos.push(ctx.getImageData(0,0,1200,520).data)
    }
    if(error) throw error
    let arcs=0
    for(let i=1;i<photos[0].length;i+=4) if(photos[1][i]>photos[0][i]+64) arcs++
    if(arcs<300) throw Error('Missing indirect sprites, lit arc pixels '+arcs)
    let moving=0
    for(let i=0;i<photos[0].length;i+=4) {
      if(photos[0][i]!==photos[3][i]) throw Error('Presentation mutated physics')
      if(Math.abs(photos[0][i]-photos[2][i])>8) moving++
    }
    if(!moving) throw Error('GPU ignored the subframe offset')
    return {arcPixels:arcs,movingPixels:moving}
  } finally {live.close()}
}

async function main() {
  const hardware=process.argv.includes('--hardware')
  const args=hardware?[]:['--enable-unsafe-webgpu','--use-angle=swiftshader',
    '--use-webgpu-adapter=swiftshader','--enable-unsafe-swiftshader','--disable-gpu-compositing']
  const browser=await chromium.launch({channel:'chrome',headless:true,args})
  try {
    const page=await browser.newPage()
    page.setDefaultTimeout(120000)
    page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text().slice(0,512))})
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href)
    await page.evaluate(async()=>{await ready;if($('play').disabled) throw Error($('status').textContent)})
    const result=await page.evaluate(study,hardware)
    Object.assign(result,await page.evaluate(verifyDraw))
    console.log(JSON.stringify(result,null,2))
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
