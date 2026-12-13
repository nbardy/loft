// From the repository root after scenes/orbital_burn/build.cjs. Supply the
// two local offline players in order, e.g. a saved baseline and a candidate.
// Software adapter only. These are image and work checks, never GPU timings.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const fs=require('node:fs')
const output='out/orbital-light'
const shots=[32,112,231,327]
const width=600,height=260

// Append a test entry point to the player's actual flight module. It calls
// only the camera and sky. No hull queries, fake lighting or volume bake.
const probe=`
@group(0) @binding(1) var<storage,read_write> plates:array<vec4f>;
@compute @workgroup_size(8,8)
fn atmosphereStudy(@builtin(global_invocation_id) id:vec3u) {
    if any(id.xy>=frame.size.xy) {return;}
    setup(frame.eye.w);
    filmMode=2;
    let size=vec2f(frame.size.xy);
    let uv=(vec2f(id.xy)+.5-.5*size)*vec2f(1,-1)/size.y;
    let ray=viewRay(uv);
    let disk=skySphere(ray,vec3f(0,-1,0),.936,max(.0005,pixelAngle()*.61));
    let rgb=background(ray);
    // Predict weather loads from sample support. One bilinear lookup
    // reads four words. This does not estimate texture cache misses.
    var reads=0.;
    if disk.w>0. {
        let n=inertial(disk.xyz);
        let y=clamp(dot(n,normalize(vec3f(.55,.195,.812))),-.999999,.999999);
        let nv=saturate(dot(disk.xyz,-ray));
        let width=pixelAngle()*(1.-.936*.936)/(.936*(-ray.y+.936*nv));
        let fp=width*inverseSqrt(max(nv*nv,.5*width));
        let lod=log2(max(.001,fp*326.*inverseSqrt(max(.05,1.-y*y))));
        reads=select(4.,8.,lod>0. && lod<10.);
        if abs(y)<.993 {
            let v=fract(6.*(.5-.31830989*asin(y)-.44)+.595);
            let s=min(v,1.-v);
            let level=lod+log2(7.);
            reads+=select(4.,8.,level>0. && level<10.)*select(1.,2.,s>.115 && s<.36);
        }
    }
    plates[id.y*frame.size.x+id.x]=vec4f(rgb,reads+select(0.,100.,disk.w==1.)+select(0.,1000.,disk.w>.0001));
}`
async function capture({width,height,shots,probe}) {
  const adapter=await navigator.gpu.requestAdapter()
  if(adapter?.info.architecture!=='swiftshader') throw Error('Expected the SwiftShader CPU adapter')
  const device=await adapter.requestDevice()
  try {
    const {plan}=await program()
    const code=plan.modules.find(m=>m.name==='flight').wgsl+'\n'+probe
    const module=device.createShaderModule({code})
    const issues=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error')
    if(issues.length) throw Error(issues.map(e=>e.lineNum+' '+e.message).join('\n'))
    const pipe=await device.createComputePipelineAsync({layout:'auto',compute:{module,entryPoint:'atmosphereStudy'}})
    const B=GPUBufferUsage, size=width*height*16
    const buffer=(size,usage)=>device.createBuffer({size,usage})
    const uniform=buffer(256,B.UNIFORM|B.COPY_DST)
    const disk=buffer(weather.byteLength,B.STORAGE|B.COPY_DST)
    const output=buffer(size,B.STORAGE|B.COPY_SRC)
    const destination=buffer(size,B.COPY_DST|B.MAP_READ)
    device.queue.writeBuffer(disk,0,weather)
    const groups=[[uniform,output],[disk]].map((list,i)=>device.createBindGroup({layout:pipe.getBindGroupLayout(i),
      entries:list.map((buffer,binding)=>({binding,resource:{buffer}}))}))
    const frame=new Uint32Array(64)
    frame[40]=width;frame[41]=height
    const result=[]
    const view=document.createElement('canvas')
    view.width=width;view.height=height
    const ctx=view.getContext('2d',{alpha:false}), image=ctx.createImageData(width,height)
    const rgb=x=>255*(x/(.42+x))**.54
    const pixels=()=>view.toDataURL('image/png')
    for(const index of shots) {
      new Float32Array(frame.buffer)[35]=index/24
      device.queue.writeBuffer(uniform,0,frame)
      const enc=device.createCommandEncoder(),pass=enc.beginComputePass()
      pass.setPipeline(pipe)
      groups.forEach((b,i)=>pass.setBindGroup(i,b))
      pass.dispatchWorkgroups(Math.ceil(width/8),Math.ceil(height/8))
      pass.end()
      enc.copyBufferToBuffer(output,0,destination,0,size)
      device.queue.submit([enc.finish()])
      await destination.mapAsync(GPUMapMode.READ)
      const data=new Float32Array(destination.getMappedRange())
      let linear=0,planet=0,opaque=0,reads=0
      for(let j=0;j<data.length;j+=4) {
        const flags=data[j+3]
        if(flags%1000>=100)opaque++
        if(flags>=1000)planet++
        reads+=flags%100
        for(let c=0;c<3;c++) {
          const v=data[j+c]
          if(!Number.isFinite(v)||v<0) throw Error('Invalid sky radiance at '+index+' / '+j)
          linear+=v
          image.data[j+c]=rgb(v)
        }
        image.data[j+3]=255
      }
      destination.unmap()
      if(linear<=0||!planet||!opaque) throw Error('Missing atmosphere at '+index)
      ctx.putImageData(image,0,0)
      const sky=pixels(),chrome=index===112||index===231
      preview(index/24,Number(chrome))
      ctx.drawImage(canvas,0,0,width,height)
      result.push({index,chrome,sky,mesh:pixels(),linear:linear/(3*width*height),planet,opaque,reads})
    }
    // A close shot followed by a distant one can leave stale pixels in
    // the span-limited resolve. Revisiting the first frame must be exact.
    preview(shots[0]/24,0)
    ctx.drawImage(canvas,0,0,width,height)
    if(pixels()!==result[0].mesh) throw Error('Seek changed the preview')
    return result
  } finally { device.destroy() }
}
async function sheet({sets,width,height,kind}) {
  const board=document.createElement('canvas')
  board.width=(width+6)*sets.length+6
  board.height=32+(height+6)*sets[0].length
  const ctx=board.getContext('2d')
  ctx.fillStyle='#080e16';ctx.fillRect(0,0,board.width,board.height)
  ctx.font='14px monospace';ctx.fillStyle='#ddc9a6'
  for(const [k,set] of sets.entries()) {
    const x=6+(width+6)*k
    ctx.fillText((k?'After':'Before')+'     '+(kind==='sky'?'Orbital sky  /  linear-light study':'Mesh preview  /  weathered and chrome'),x,21)
    for(const [j,shot] of set.entries()) {
      const im=new Image()
      im.src=shot[kind]
      await im.decode()
      ctx.drawImage(im,x,32+j*(height+6))
    }
  }
  return board.toDataURL('image/webp',.95).split(',')[1]
}
async function main(){
  const files=process.argv.slice(2)
  if(files.length!==2) throw Error('Pass two offline player HTML paths, baseline first')
  fs.mkdirSync(output,{recursive:true})
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-unsafe-webgpu',
    '--use-angle=swiftshader','--use-webgpu-adapter=swiftshader','--enable-unsafe-swiftshader','--disable-gpu-compositing']})
  try {
    const p=await browser.newPage(),sets=[]
    p.on('pageerror',e=>console.error(e.message))
    for(const f of files) {
      await p.goto(pathToFileURL(resolve(f)).href)
      await p.waitForFunction(()=>!document.querySelector('#play').disabled)
      const set=await p.evaluate(capture,{width,height,shots,probe})
      console.table(set.map(({sky,mesh,index,chrome,linear,planet,opaque,reads})=>({
        index,chrome,linear,opaque,predictedReads:sets.length?reads:24*planet
      })))
      sets.push(set)
    }
    const sum=(key,k=1)=>sets[k].reduce((n,s)=>n+s[key],0)
    console.log('Predicted weather word loads across the four views:',24*sum('planet',0),'→',sum('reads'))
    console.log('Opaque disk pixels:',sum('opaque'),'of',width*height*shots.length)
    for(const kind of ['sky','mesh']) {
      const encoded=await p.evaluate(sheet,{sets,width,height,kind})
      fs.writeFileSync(output+'/'+kind+'.webp',Buffer.from(encoded,'base64'))
    }
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
