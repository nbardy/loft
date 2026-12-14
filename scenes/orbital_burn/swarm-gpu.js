// The same Loft schedule can run without a canvas for flight verification.
async function makeSwarm(device) {
  const {plan,draw}=JSON.parse(new TextDecoder().decode(await unpack(data.swarm)))
  const B=GPUBufferUsage, S=GPUShaderStage
  const sizes={Dials:1044,Vessel:40,Flies:3072*36,Inbox:3072*32,Cells:4096,Sprites:3072*16}
  const buffers={}
  for(const [label,words] of Object.entries(sizes)) {
    buffers[label]=device.createBuffer({label,size:words*4,usage:B.STORAGE|B.COPY_DST|
      (label==='Vessel'?B.INDIRECT|B.COPY_SRC:label==='Sprites'?B.COPY_SRC:0)})
  }
  // A single explicit layout also covers passes that use a subset of the
  // tables. Entries and dispatch extents come from the compiled graph.
  const entries=new Map()
  for(const {Authored:p} of plan.passes) for(const [group,binding,key] of p.named_bindings) {
    if(group!==1 || !buffers[key] || (entries.has(binding) && entries.get(binding)!==key))
      throw Error('Unexpected swarm binding '+key)
    entries.set(binding,key)
  }
  const globals=device.createBindGroupLayout({entries:[]})
  const layout=device.createBindGroupLayout({entries:Array.from(entries,([binding,key])=>({
    binding,visibility:S.COMPUTE,buffer:{type:key==='Dials'?'read-only-storage':'storage'}
  }))})
  const pipelineLayout=device.createPipelineLayout({bindGroupLayouts:[globals,layout]})
  const group0=device.createBindGroup({layout:globals,entries:[]})
  const group1=device.createBindGroup({layout,entries:Array.from(entries,([binding,key])=>({
    binding,resource:{buffer:buffers[key]}
  }))})
  const modules=plan.modules.map(m=>device.createShaderModule({label:m.name,code:m.wgsl}))
  const passes=await Promise.all(plan.passes.map(async({Authored:p})=>{
    const cs=p.run.Compute
    const pipeline=await device.createComputePipelineAsync({label:p.label,layout:pipelineLayout,
      compute:{module:modules[p.module],entryPoint:cs.entry}})
    return {pipeline,extent:cs.extent.Groups}
  }))
  const input=new Float32Array(sizes.Dials)
  function reset(enc) {
    for(const [key,buffer] of Object.entries(buffers)) if(key!=='Dials') enc.clearBuffer(buffer)
  }
  function advance(enc,ticks,dials,lens,stroke=[],brush=null,clocks=false,held=false,fraction=1) {
    const {spawnRate,speed,radius,pull,echoes,flight=false,lead=0,
      bias=fireflyPatterns.Ripple.bias,spin=fireflyPatterns.Ripple.spin}=dials
    const {roll,tangent}=lens
    const n=Math.min(stroke.length,256)
    input.set([spawnRate,speed,radius,pull,+echoes,+flight,lead,n,
      Math.cos(roll),Math.sin(roll),tangent,76,+clocks,...(brush||[-1000,-1000]),+held,(1-fraction)/96,bias,spin])
    // Retain the endpoints even when a tablet produced >256 samples.
    for(let i=0;i<n;i++) {
      input.set(stroke[Math.floor(i*stroke.length/n)][0],20+4*i)
      input.set(stroke[Math.floor((i+1)*stroke.length/n)-1][1],22+4*i)
    }
    device.queue.writeBuffer(buffers.Dials,0,input,0,20+4*n)
    // Each dispatch sees the previous dispatch's writes. Only the brush
    // impulse requires a pass boundary to clear its segment count.
    function chain(steps) {
      const pass=enc.beginComputePass()
      pass.setBindGroup(0,group0)
      pass.setBindGroup(1,group1)
      for(let i=0;i<steps;i++) for(const {pipeline,extent} of passes) {
        pass.setPipeline(pipeline)
        pass.dispatchWorkgroups(...extent)
      }
      pass.end()
    }
    if(n && ticks>1) {
      chain(1)
      enc.clearBuffer(buffers.Dials,28,4)
      ticks--
    }
    if(ticks) chain(ticks)
  }
  return {advance,reset,buffers,draw}
}

async function liveSwarm(canvas,update,fail) {
  const adapter=await navigator.gpu?.requestAdapter()
  if(!adapter) throw Error('WebGPU unavailable')
  const device=await adapter.requestDevice()
  let closed=false, epoch=0, pending=0, reading=false, last=-Infinity
  const lost=e=>{if(!closed) fail(e)}
  device.lost.then(info=>lost(Error(info.message || 'Device disconnected')))
  device.addEventListener('uncapturederror',e=>lost(e.error))
  try {
    device.pushErrorScope('validation')
    const sim=await makeSwarm(device)
    const context=canvas.getContext('webgpu'),format=navigator.gpu.getPreferredCanvasFormat()
    const module=device.createShaderModule({label:'Chamber',code:sim.draw})
    const B=GPUBufferUsage, S=GPUShaderStage, map=chamberMap()
    const intake=device.createBuffer({size:map.byteLength,usage:B.STORAGE|B.COPY_DST})
    device.queue.writeBuffer(intake,0,map)
    const {Dials,Vessel,Sprites}=sim.buffers
    const lighting=await device.createComputePipelineAsync({layout:'auto',
      compute:{module,entryPoint:'illuminate'}})
    const lampGroup=device.createBindGroup({layout:lighting.getBindGroupLayout(0),
      entries:[Dials,Vessel,Sprites,intake].map((buffer,i)=>({binding:[0,1,2,4][i],resource:{buffer}}))})
    const inputs=[Dials,Vessel,Sprites,intake]
    const layout=device.createBindGroupLayout({entries:inputs.map((_,binding)=>({
      binding,visibility:[S.VERTEX|S.FRAGMENT,S.VERTEX|S.FRAGMENT,S.VERTEX,S.FRAGMENT][binding],
      buffer:{type:'read-only-storage'}
    }))})
    const group=device.createBindGroup({layout,entries:inputs.map((buffer,binding)=>({binding,resource:{buffer}}))})
    const pipelineLayout=device.createPipelineLayout({bindGroupLayouts:[layout]})
    const render=(vertex,fragment,blend)=>device.createRenderPipelineAsync({layout:pipelineLayout,
      vertex:{module,entryPoint:vertex},fragment:{module,entryPoint:fragment,targets:[{format,blend}]}})
    const add={srcFactor:'one',dstFactor:'one'}
    const [room,stars,glass]=await Promise.all([render('screen','chamber'),
      render('mote','lantern',{color:add,alpha:add}),render('strike','discharge',{color:add,alpha:add})])
    const stats=device.createBuffer({size:32,usage:B.COPY_DST|B.MAP_READ})
    const error=await device.popErrorScope()
    if(error) throw error
    context.configure({device,format,alphaMode:'opaque'})
    function reset() {
      const enc=device.createCommandEncoder()
      sim.reset(enc)
      device.queue.submit([enc.finish()])
      epoch++
      last=-Infinity
    }
    function frame(now,ticks,...args) {
      if(pending>=2) return false
      const enc=device.createCommandEncoder()
      sim.advance(enc,ticks,...args)
      const lamps=enc.beginComputePass()
      lamps.setPipeline(lighting)
      lamps.setBindGroup(0,lampGroup)
      lamps.dispatchWorkgroups(16,8)
      lamps.end()
      const pass=enc.beginRenderPass({colorAttachments:[{view:context.getCurrentTexture().createView(),
        loadOp:'clear',storeOp:'store',clearValue:[0,0,0,1]}]})
      pass.setBindGroup(0,group)
      pass.setPipeline(room)
      pass.draw(3)
      pass.setPipeline(stars)
      pass.drawIndirect(Vessel,0)
      pass.setPipeline(glass)
      pass.drawIndirect(Vessel,0)
      pass.end()
      const poll=!reading && now-last>=100
      if(poll) enc.copyBufferToBuffer(Vessel,0,stats,0,32)
      device.queue.submit([enc.finish()])
      pending++
      device.queue.onSubmittedWorkDone().then(()=>pending--,lost)
      if(poll) {
        last=now
        reading=true
        const sequence=epoch
        stats.mapAsync(GPUMapMode.READ).then(()=>{
          const data=stats.getMappedRange()
          if(!closed && epoch===sequence) update(new Uint32Array(data)[1],new Float32Array(data)[6],new Float32Array(data)[7])
          stats.unmap()
          reading=false
        }).catch(lost)
      }
      return true
    }
    return {frame,reset,close(){closed=true;device.destroy()}}
  } catch(e) {
    closed=true
    device.destroy()
    throw e
  }
}
