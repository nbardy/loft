// Use the Main passes and a tiled compute entry for long exposures. Weather is uploaded
// once and the camera-independent radiance field survives cuts and seeking.
async function makeFilm({plan,slots,pairs}, weather, width, height, samples, chrome=0, {inspect=false}={}) {
  if (!navigator.gpu) throw Error('Open this file in a WebGPU browser to bake the film.')
  const adapter = await navigator.gpu.requestAdapter()
  if (!adapter) throw Error('No WebGPU adapter is available.')
  const device = await adapter.requestDevice()
  let problem
  device.addEventListener('uncapturederror',event=>{ problem=event.error })
  device.lost.then(info=>{ problem=Error(info.message || 'Graphics device disconnected') })
  try {
    const B=GPUBufferUsage, T=GPUTextureUsage
    function buffer(size,usage,data) {
      const result=device.createBuffer({size,usage})
      if (data) device.queue.writeBuffer(result,0,data)
      return result
    }
    const frame=new ArrayBuffer(256), words=new Uint32Array(frame)
    words[40]=width
    words[41]=height
    const beta=slots.length===10
    // Fixed four-sample fragments with secondary shadows can exhaust a
    // Metal command buffer even on a small scissor. Split at a pair.
    const paired=samples>4 || (beta && samples>1)
    const controls=new Float32Array(Math.max(...slots)+4)
    const defaults=[samples,.15,1,.42,chrome,samples<=4?1:2,.85,1,1,1]
    slots.forEach((at,i)=>{controls[at]=defaults[i]})
    const uniform=buffer(frame.byteLength,B.UNIFORM|B.COPY_DST)
    const params=buffer(controls.byteLength,B.STORAGE|B.COPY_DST,controls)
    const buffers={
      Stock:buffer(174762*20,B.STORAGE|B.COPY_DST,rolledStock().pack()),
      Weather:buffer(weather.byteLength,B.STORAGE|B.COPY_DST,weather),
      HullBounce:buffer(128*128*128*4,B.STORAGE),
      Swarm:buffer(4096,B.STORAGE|B.COPY_DST),
      Chamber:buffer(chamberMap().byteLength,B.STORAGE|B.COPY_DST,chamberMap())
    }
    if(beta){
      buffers.Wear=buffer(349525*4,B.STORAGE|(inspect?B.COPY_SRC:0))
      buffers.WearMoments=buffer(4097*16,B.STORAGE)
    }
    const pitch=Math.ceil(width/64)*256
    const guidePitch=Math.ceil(width/32)*256
    const cpu=buffer((pitch+(inspect?guidePitch:0))*height,B.COPY_DST|B.MAP_READ)
    const scale={ColorHdr:1,Swapchain:1,BloomHalf:2,BloomQuarter:4,BloomEighth:8,
      BloomSixteenth:16,BloomUpEighth:8,BloomUpQuarter:4,BloomUpHalf:2}
    const images={}, views={}
    for (const [key,k] of Object.entries(scale)) {
      const final=key==='Swapchain'
      images[key]=device.createTexture({
        label:key,size:[Math.ceil(width/k),Math.ceil(height/k)],
        format:final?'rgba8unorm-srgb':'rgba16float',
        usage:T.RENDER_ATTACHMENT|(final?T.COPY_SRC:T.TEXTURE_BINDING)|(inspect && key==='ColorHdr'?T.COPY_SRC:0)|
          (paired && key==='ColorHdr'?T.STORAGE_BINDING:0)
      })
      views[key]=images[key].createView()
    }
    views.HdrSample=views.ColorHdr
    const tile=paired ? buffer(16,B.UNIFORM|B.COPY_DST) : null
    const origin=new Uint32Array(4)
    const passes=[]
    let rebindSwarm
    for (const {Authored:p} of plan.passes) {
      const label=p.label, split=label==='flight' && paired
      const code=plan.modules[p.module].wgsl
      const module=device.createShaderModule({label,code:split?code+'\n'+pairs:code})
      if(inspect) {
        const errors=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error')
        if(errors.length)throw Error(label+' '+errors.map(m=>m.lineNum+' '+m.message).join('\n'))
      }
      const cs=p.run.Compute, fs=p.run.FullScreen
      const target=fs?.targets.colors[0]
      const program=cs || split
        ? await device.createComputePipelineAsync({label,layout:'auto',compute:{module,entryPoint:split?'pairFilm':cs.entry}})
        : await device.createRenderPipelineAsync({label,layout:'auto',vertex:{module,entryPoint:fs.vertex},
            fragment:{module,entryPoint:fs.fragment,targets:[{format:images[target].format}]}})
      // Only the flight entry point reads group 0. Other stages still need
      // an empty group in slot zero because their textures live in slot one.
      const globals=label==='flight' ? [{binding:0,resource:{buffer:uniform}},{binding:2,resource:{buffer:params}}] : []
      const resources=()=>[...p.bindings,...(p.named_bindings||[])].map(([group,binding,key])=>{
        if (group!==1 || !(views[key] || buffers[key])) throw Error('Unexpected shader input '+key)
        return {binding,resource:views[key]||{buffer:buffers[key]}}
      })
      const groups=[globals,resources()].map((entries,index)=>
        device.createBindGroup({layout:program.getBindGroupLayout(index),entries}))
      if(split) {
        // PairRecord is 80 bytes of film state and 16 bytes of sparse stars.
        groups.push(device.createBindGroup({layout:program.getBindGroupLayout(2),entries:[
          {binding:0,resource:{buffer:buffer(128*32*96,B.STORAGE)}},
          {binding:1,resource:views.ColorHdr},
          {binding:2,resource:{buffer:tile}}
        ]}))
      }
      if(label==='flight') rebindSwarm=()=>{
        groups[1]=device.createBindGroup({layout:program.getBindGroupLayout(1),entries:resources()})
      }
      passes.push({program,groups,cs,fs,target,split})
    }
    let baked=false
    async function render(t, options={}) {
      if (problem) throw problem
      const n=options.samples ?? samples
      const quality=options.quality ?? (options.adaptive===false?3:n<=4?1:2)
      let changed=false
      if(beta){
        for(const [j,key] of ['wear','strips','shadows','bounce'].entries()){
          const word=slots[6+j],value=Math.fround(options[key]??defaults[6+j])
          if(controls[word]!==value){controls[word]=value;changed=true}
        }
      }
      if (changed || n!==controls[slots[0]] || quality!==controls[slots[5]]) {
        controls[slots[0]]=n
        controls[slots[5]]=quality
        device.queue.writeBuffer(params,0,controls)
      }
      new Float32Array(frame)[35]=t
      device.queue.writeBuffer(uniform,0,frame)
      const swarm=packSwarm(t,width,height)
      if(swarm.byteLength>buffers.Swarm.size) {
        // Grow only the streaming table, preserving the expensive hull bake.
        buffers.Swarm.destroy()
        buffers.Swarm=buffer(2**Math.ceil(Math.log2(swarm.byteLength)),B.STORAGE|B.COPY_DST)
        rebindSwarm()
      }
      device.queue.writeBuffer(buffers.Swarm,0,swarm)
      // Only the 32 KiB lighting tail changes. Share one light solve
      // across the shutter while sampling the moving coals at each knot.
      if(t<7.16) device.queue.writeBuffer(buffers.Chamber,chamberOffset*4,
        chamberLighting(orbitCamera(t,width,height)))
      let enc=device.createCommandEncoder()
      for (const {program,groups,cs,fs,target,split} of passes) {
        if (cs && baked) continue
        // A dense spark field plus a full 16-sample still can lose the
        // device on Metal in one draw. Bound each submission, keeping
        // pixel coordinates, the HDR target and the final bloom intact.
        const fieldInView=t>=4 && t<14.575
        // At the iris a single tile can contain both the entire swarm and
        // its reflections. Limit the worst tile, not the average frame.
        // Each beta receiver can trace eight shadow segments and another
        // four at its reflected hit. Bound the work between queue fences.
        const budget=beta ? (fieldInView?4:16)*1024
          : fieldInView ? (t<9.5?32:96)*1024 : 256*1024
        const tiled=split || target==='ColorHdr' && width*height*n>budget
        const rows=tiled ? 32 : height
        const cols=split ? (beta && fieldInView?(samples<=4?32:64):128) : tiled ? 32*Math.max(1,Math.floor(budget/(32*rows*n))) : width
        for(let y=0;y<height;y+=rows) for(let x=0;x<width;x+=cols) {
          for(let pair=0;pair<(split?Math.ceil(n/2):1);pair++) {
            const first=x===0 && y===0 && pair===0
            // Submit the independent indirect bake before the first tile.
            if(!first || (tiled && !baked)) {
              device.queue.submit([enc.finish()])
              await device.queue.onSubmittedWorkDone()
              if(problem) throw problem
              if(options.cancelled?.()) throw new DOMException('Render cancelled','AbortError')
              enc=device.createCommandEncoder()
            }
            if(split) {
              origin[0]=x; origin[1]=y; origin[2]=pair
              device.queue.writeBuffer(tile,0,origin)
            }
            const pass=cs || split ? enc.beginComputePass() : enc.beginRenderPass({colorAttachments:[
              {view:views[target],loadOp:first?'clear':'load',storeOp:'store',clearValue:[0,0,0,1]}
            ]})
            pass.setPipeline(program)
            groups.forEach((group,index)=>pass.setBindGroup(index,group))
            if(split) pass.dispatchWorkgroups(cols/8,rows/8)
            else if(cs) pass.dispatchWorkgroups(...cs.extent.Groups)
            else {
              if(tiled) pass.setScissorRect(x,y,Math.min(cols,width-x),Math.min(rows,height-y))
              pass.draw(fs.targets.vertices)
            }
            pass.end()
          }
        }
      }
      enc.copyTextureToBuffer({texture:images.Swapchain},{buffer:cpu,bytesPerRow:pitch},[width,height])
      if(inspect) enc.copyTextureToBuffer({texture:images.ColorHdr},
        {buffer:cpu,offset:pitch*height,bytesPerRow:guidePitch},[width,height])
      device.queue.submit([enc.finish()])
      await cpu.mapAsync(GPUMapMode.READ)
      try {
        if (problem) throw problem
        const pixels=new Uint8ClampedArray(cpu.getMappedRange())
        const out=new ImageData(width,height)
        for (let y=0;y<height;y++)
          out.data.set(pixels.subarray(y*pitch,y*pitch+width*4),y*width*4)
        if(inspect) {
          // Read the pre-bloom linear signal and the actual sample count.
          const data=new Float16Array(pixels.buffer,pitch*height)
          out.counts=new Uint8Array(width*height)
          out.energy=0
          for(let y=0;y<height;y++) for(let x=0;x<width;x++){
            const i=y*guidePitch/2+4*x
            const count=data[i+3]
            if(!Number.isInteger(count)) throw Error('Invalid film sample count')
            out.counts[y*width+x]=count
            out.energy+=.2126*data[i]+.7152*data[i+1]+.0722*data[i+2]
          }
          if(!Number.isFinite(out.energy)) throw Error('Nonfinite radiance')
        }
        baked=true
        return out
      } finally { cpu.unmap() }
    }
    // Inspect the actual shader output only after the two deposit passes.
    // Ordinary playback never copies these mips back from the GPU.
    async function readWear(){
      if(!inspect || !beta || !baked)throw Error('Render an inspected beta frame before reading Wear')
      const readback=buffer(buffers.Wear.size,B.MAP_READ|B.COPY_DST)
      try {
        const command=device.createCommandEncoder()
        command.copyBufferToBuffer(buffers.Wear,0,readback,0,readback.size)
        device.queue.submit([command.finish()])
        await readback.mapAsync(GPUMapMode.READ)
        return new Uint8Array(readback.getMappedRange().slice(0))
      }finally{readback.destroy()}
    }
    return {render,readWear,adapter:[adapter.info?.vendor,adapter.info?.architecture,adapter.info?.description].filter(Boolean).join(' '),close:()=>device.destroy()}
  } catch (error) {
    device.destroy()
    throw error
  }
}
