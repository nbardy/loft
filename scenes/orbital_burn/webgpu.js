// Execute the compiled Main schedule unchanged. The weather volume is uploaded
// once and the camera-independent radiance field survives cuts and seeking.
async function makeFilm({plan,slots}, weather, width, height, samples, chrome=0) {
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
    const controls=new Float32Array(Math.max(...slots)+4)
    slots.forEach((at,i)=>{controls[at]=[samples,.15,1,.42,chrome][i]})
    const uniform=buffer(frame.byteLength,B.UNIFORM|B.COPY_DST)
    const params=buffer(controls.byteLength,B.STORAGE|B.COPY_DST,controls)
    const buffers={
      Weather:buffer(weather.byteLength,B.STORAGE|B.COPY_DST,weather),
      HullBounce:buffer(128*128*128*4,B.STORAGE)
    }
    const pitch=Math.ceil(width/64)*256
    const cpu=buffer(pitch*height,B.COPY_DST|B.MAP_READ)
    const scale={ColorHdr:1,Swapchain:1,BloomHalf:2,BloomQuarter:4,BloomEighth:8,
      BloomSixteenth:16,BloomUpEighth:8,BloomUpQuarter:4,BloomUpHalf:2}
    const images={}, views={}
    for (const [key,k] of Object.entries(scale)) {
      const final=key==='Swapchain'
      images[key]=device.createTexture({
        label:key,size:[Math.ceil(width/k),Math.ceil(height/k)],
        format:final?'rgba8unorm-srgb':'rgba16float',
        usage:T.RENDER_ATTACHMENT|(final?T.COPY_SRC:T.TEXTURE_BINDING)
      })
      views[key]=images[key].createView()
    }
    views.HdrSample=views.ColorHdr
    const passes=[]
    for (const {Authored:p} of plan.passes) {
      const label=p.label, module=device.createShaderModule({label,code:plan.modules[p.module].wgsl})
      const cs=p.run.Compute, fs=p.run.FullScreen
      const target=fs?.targets.colors[0]
      const program=cs
        ? await device.createComputePipelineAsync({label,layout:'auto',compute:{module,entryPoint:cs.entry}})
        : await device.createRenderPipelineAsync({label,layout:'auto',vertex:{module,entryPoint:fs.vertex},
            fragment:{module,entryPoint:fs.fragment,targets:[{format:images[target].format}]}})
      // Only the flight entry point reads group 0. Other stages still need
      // an empty group in slot zero because their textures live in slot one.
      const globals=label==='flight' ? [{binding:0,resource:{buffer:uniform}},{binding:2,resource:{buffer:params}}] : []
      const resources=[...p.bindings,...(p.named_bindings||[])].map(([group,binding,key])=>{
        if (group!==1 || !(views[key] || buffers[key])) throw Error('Unexpected shader input '+key)
        return {binding,resource:views[key]||{buffer:buffers[key]}}
      })
      const groups=[globals,resources].map((entries,index)=>
        device.createBindGroup({layout:program.getBindGroupLayout(index),entries}))
      passes.push({program,groups,cs,fs,target})
    }
    let baked=false
    async function render(t) {
      if (problem) throw problem
      new Float32Array(frame)[35]=t
      device.queue.writeBuffer(uniform,0,frame)
      const enc=device.createCommandEncoder()
      for (const {program,groups,cs,fs,target} of passes) {
        if (cs && baked) continue
        const pass=cs ? enc.beginComputePass() : enc.beginRenderPass({colorAttachments:[
          {view:views[target],loadOp:'clear',storeOp:'store',clearValue:[0,0,0,1]}
        ]})
        pass.setPipeline(program)
        groups.forEach((group,index)=>pass.setBindGroup(index,group))
        if (cs) pass.dispatchWorkgroups(...cs.extent.Groups)
        else pass.draw(fs.targets.vertices)
        pass.end()
      }
      enc.copyTextureToBuffer({texture:images.Swapchain},{buffer:cpu,bytesPerRow:pitch},[width,height])
      device.queue.submit([enc.finish()])
      await cpu.mapAsync(GPUMapMode.READ)
      try {
        if (problem) throw problem
        const pixels=new Uint8ClampedArray(cpu.getMappedRange())
        const out=new ImageData(width,height)
        for (let y=0;y<height;y++)
          out.data.set(pixels.subarray(y*pitch,y*pitch+width*4),y*width*4)
        baked=true
        return out
      } finally { cpu.unmap() }
    }
    return {render,close:()=>device.destroy()}
  } catch (error) {
    device.destroy()
    throw error
  }
}
