// Tiny CPU WebGPU regression scene. Run from the repo with Playwright and Chrome.
// Add --light to compare lighting only, including the cost of rejected probes.
// The same WGSL library modules are used in the field camera and orbital flight.
const {chromium}=require('playwright')
const fs=require('node:fs')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const shaders=['stdlib/render/field_geometry','stdlib/sampling/pmj02','stdlib/sampling/adaptive_film',
  'stdlib/render/field_transport','tools/loft-verify/film-study']
async function measure({code,light}){
  const a=await navigator.gpu.requestAdapter()
  if(a?.info.architecture!=='swiftshader') throw Error('This CPU test requires SwiftShader')
  const device=await a.requestDevice()
  try {
    const labels=light?['Long trace','Old film','Film','Old lookdev','Lookdev']:['Grid 64','Lookdev 4','Fixed 4','Adaptive 4','Fixed 8','Adaptive 8','Adaptive 16','Fixed 16']
    const n=160*80, total=n*labels.length, B=GPUBufferUsage
    const bytes=total*16
    const output=size=>device.createBuffer({size,usage:B.STORAGE|B.COPY_SRC})
    const image=output(bytes),calls=output(total*4)
    const dest=device.createBuffer({size:bytes+total*4,usage:B.MAP_READ|B.COPY_DST})
    const module=device.createShaderModule({code})
    const errors=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error')
    if(errors.length) throw Error(errors.map(m=>m.lineNum+' '+m.message).join('\n'))
    const pipeline=await device.createComputePipelineAsync({layout:'auto',compute:{module,entryPoint:light?'transport':'evaluate'}})
    const bind=device.createBindGroup({layout:pipeline.getBindGroupLayout(0),
      entries:[image,calls].map((buffer,binding)=>({binding,resource:{buffer}}))})
    const enc=device.createCommandEncoder(),pass=enc.beginComputePass()
    pass.setPipeline(pipeline)
    pass.setBindGroup(0,bind)
    pass.dispatchWorkgroups(20,10,labels.length)
    pass.end()
    enc.copyBufferToBuffer(image,0,dest,0,bytes)
    enc.copyBufferToBuffer(calls,0,dest,bytes,total*4)
    device.queue.submit([enc.finish()])
    await dest.mapAsync(GPUMapMode.READ)
    const data=dest.getMappedRange(), rgb=new Float32Array(data,0,total*4), queries=new Uint32Array(data,bytes,total)
    const canvas=document.createElement('canvas')
    canvas.width=164*labels.length
    canvas.height=190
    const ctx=canvas.getContext('2d')
    ctx.fillStyle='#0a101a'
    ctx.fillRect(0,0,canvas.width,canvas.height)
    ctx.fillStyle='#ead1a5'
    ctx.font='12px monospace'
    const summary=labels.map((name,k)=>{
      let rays=0,work=0,energy=0,se=0,peak=0,location=0
      const im=ctx.createImageData(160,80),cost=ctx.createImageData(160,80)
      for(let p=0;p<n;p++){
        const i=k*n+p,count=rgb[4*i+3]
        rays+=count
        work+=queries[i]
        for(let j=0;j<3;j++){
          const x=rgb[4*i+j],y=rgb[4*p+j]
          se+=(x-y)**2
          if(Math.abs(x-y)>peak){peak=Math.abs(x-y);location=p}
          energy+=x
          im.data[4*p+j]=255*(x/(1+x))**.455
          cost.data[4*p+j]=255*(light?queries[i]/600:count/[64,4,4,4,8,8,16,16][k])
        }
        im.data[4*p+3]=cost.data[4*p+3]=255
      }
      const x=2+164*k
      ctx.fillText(name,x,16)
      ctx.putImageData(im,x,22)
      ctx.putImageData(cost,x,106)
      if(!Number.isFinite(energy) || !work || !rays) throw Error('Invalid output in '+name)
      return {name,spp:rays/n,fieldCalls:work,rmse:Math.sqrt(se/(3*n)),energy,peak,at:[location%160,Math.floor(location/160),rgb[(n*k+location)*4+3]].join("/")}
    })
    if(light){
      const [reference,previous,film,oldPreview,preview]=summary
      if(preview.fieldCalls>=oldPreview.fieldCalls || Math.abs(preview.energy/oldPreview.energy-1)>.001 ||
        film.fieldCalls>=previous.fieldCalls || film.rmse>=previous.rmse ||
        Math.abs(film.energy/reference.energy-1)>.001) throw Error(JSON.stringify(summary))
    } else {
      // Removal of a refinement decision or a dropped emitter must fail this test.
      for(const [adaptive,fixed] of [[3,2],[5,4],[6,7]]) {
        if(summary[adaptive].fieldCalls>=summary[fixed].fieldCalls ||
          Math.abs(summary[adaptive].energy/summary[fixed].energy-1)>.01) throw Error(JSON.stringify(summary))
      }
      // Before the thickness probe, paired rays could both hit the thin
      // emitter and stop at two. Its worst linear error exceeded 1.55.
      if(summary[5].peak>1.3 || summary[5].rmse>=summary[2].rmse)
        throw Error('Lost thin-emitter coverage: '+JSON.stringify(summary[5]))
    }
    return {summary,webp:canvas.toDataURL('image/webp',.95).split(',')[1]}
  } finally {device.destroy()}
}
async function main(){
  const light=process.argv.includes('--light')
  const code=shaders.map(name=>fs.readFileSync(name+'.wgsl','utf8')).join('\n')
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-unsafe-webgpu',
    '--use-angle=swiftshader','--use-webgpu-adapter=swiftshader','--enable-unsafe-swiftshader','--disable-gpu-compositing']})
  try {
    const page=await browser.newPage()
    await page.goto(pathToFileURL(resolve('docs/BANDLIMIT_AND_AA.md')).href)
    const {summary,webp}=await page.evaluate(measure,{code,light})
    console.table(summary)
    const prefix=light?'out/light-study/transport':'out/film-study'
    fs.mkdirSync(light?'out/light-study':'out',{recursive:true})
    fs.writeFileSync(prefix+'.webp',Buffer.from(webp,'base64'))
    if(light) fs.writeFileSync(prefix+'.json',JSON.stringify(summary,null,2)+'\n')
  } finally {await browser.close()}
}
main().catch(error=>{console.error(error);process.exitCode=1})
