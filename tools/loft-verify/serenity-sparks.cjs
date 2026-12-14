// Fast path proof. Run after scenes/orbital_burn/build.cjs. A dropped tile
// bit hides a moving emitter without a shader error, especially as the lens moves.
// Compare the actual flight functions against exhaustive masks *before* bloom.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const probe=`
@group(0) @binding(1) var<storage,read_write> plate:array<vec4f>;
@compute @workgroup_size(8,8)
fn sparkStudy(@builtin(global_invocation_id) id:vec3u) {
    if any(id.xy>=frame.size.xy) {return;}
    let size=vec2f(frame.size.xy);
    let uv=(vec2f(id.xy)+.5-.5*size)*vec2f(1,-1)/size.y;
    let t=frame.eye.w+frame.eye.x;
    setup(t);
    setupDrive(t);
    let ray=viewRay(uv);
    let rd=normalize(ray+vec3f(waveGeometry(ray).xy,0.));
    var lining=0.;
    let lip=cam.eye.xy+rd.xy*((-2.252-cam.eye.z)/max(.001,rd.z));
    let inside=t<4. || (t<7.15 && rd.z>0. && length(lip)<.080);
    if inside {lining=intakeLight(rd).r;}
    var light=firelight(uv,rd,1.e6,select(0.,-1.,inside));
    if frame.eye.y>0. {
        let shift=paneShift(rd,normalize(cam.up*.9-rd),1.46,.009);
        quartzShift=shift-rd*dot(shift,rd);
        light=firelight(uv,rd,5.93,7.);
    }
    plate[id.y*frame.size.x+id.x]=vec4f(light,lining);
}`
async function study(probe) {
  const adapter=await navigator.gpu.requestAdapter()
  if(adapter?.info.architecture!=='swiftshader') throw Error('Expected the SwiftShader software adapter')
  const device=await adapter.requestDevice()
  try {
    const {plan}=await program()
    const code=plan.modules.find(m=>m.name==='flight').wgsl+'\n'+probe
    const module=device.createShaderModule({code})
    const issues=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error')
    if(issues.length) throw Error(issues.map(e=>e.lineNum+' '+e.message).join('\n'))
    const pipe=await device.createComputePipelineAsync({layout:'auto',compute:{module,entryPoint:'sparkStudy'}})
    const B=GPUBufferUsage,w=240,h=104,size=w*h*16
    const buffer=(size,usage)=>device.createBuffer({size,usage})
    const uniform=buffer(256,B.UNIFORM|B.COPY_DST)
    const swarm=buffer(1048576,B.STORAGE|B.COPY_DST)
    const chamber=buffer(chamberMap().byteLength,B.STORAGE|B.COPY_DST)
    const output=buffer(size,B.STORAGE|B.COPY_SRC)
    const destination=buffer(size,B.COPY_DST|B.MAP_READ)
    device.queue.writeBuffer(chamber,0,chamberMap())
    const groups=[[uniform,output],[swarm,chamber]].map((list,i)=>device.createBindGroup({
      layout:pipe.getBindGroupLayout(i),
      entries:list.map((buffer,j)=>({binding:2*i+j,resource:{buffer}}))
    }))
    const view=new Uint32Array(64), floats=new Float32Array(view.buffer)
    view[40]=w;view[41]=h
    async function measure(table) {
      device.queue.writeBuffer(swarm,0,table)
      const enc=device.createCommandEncoder(), pass=enc.beginComputePass()
      pass.setPipeline(pipe)
      groups.forEach((b,i)=>pass.setBindGroup(i,b))
      pass.dispatchWorkgroups(Math.ceil(w/8),Math.ceil(h/8))
      pass.end()
      enc.copyBufferToBuffer(output,0,destination,0,size)
      device.queue.submit([enc.finish()])
      await destination.mapAsync(GPUMapMode.READ)
      const data=new Float32Array(destination.getMappedRange()).slice()
      destination.unmap()
      return data
    }
    const report=[]
    for(const [frame,phase,glass=false] of [[21,-.95],[71,.91],[72,0],[96,-.95],[101,.91],[104,0],[144,.95],[213,-.88],[213,-.88,true],[230,0],[247,.91],[255,0],[298,.91],[312,.94],[315,-.94],[326,0]]) {
      floats[35]=frame/24
      floats[32]=phase*.00875
      floats[33]=Number(glass)
      device.queue.writeBuffer(uniform,0,view)
      const data=packSwarm(frame/24,w,h), bits=new Uint32Array(data.buffer)
      const count=bits[0],words=Math.ceil(count/32),occupied=8+3*(16+8*count)
      // Query the empty wake after a dense exposure using the same buffer.
      if(frame===326 && count) throw Error('Drive still populated after venting')
      const masks=bits.subarray(occupied+512,occupied+512+words*512)
      let visits=0
      for(const mask of masks) for(let m=mask;m;m&=m-1) visits++
      const tagged=await measure(data)
      masks.fill(0xffffffff)
      bits.fill(1,occupied,occupied+512)
      if(count%32) for(let i=words-1;i<masks.length;i+=words) masks[i]=(2**(count%32))-1
      const all=await measure(data)
      let peak=0,flux=0,wall=0
      for(let i=0;i<all.length;i++) {
        peak=Math.max(peak,Math.abs(tagged[i]-all[i]))
        if(i%4!==3) flux+=all[i]
        else wall+=all[i]
      }
      // The feed stays in view through the throat and nozzle reveal.
      if(frame<=144 && !count) throw Error('Feed stopped at frame '+frame)
      if(!(peak<=1.e-5 && (count ? flux>0 : flux===0) && (frame>144 || wall>0))) throw Error(JSON.stringify({frame,peak,flux,wall}))
      report.push({frame,glass,count,peak,flux,visits:visits/512})
    }
    return report
  } finally {device.destroy()}
}
async function main() {
  const browser=await chromium.launch({channel:'chrome',headless:true,args:[
    '--enable-unsafe-webgpu','--use-angle=swiftshader','--use-webgpu-adapter=swiftshader',
    '--enable-unsafe-swiftshader','--disable-gpu-compositing'
  ]})
  try {
    const page=await browser.newPage()
    page.setDefaultTimeout(120000)
    page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text().slice(0,512))})
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href)
    await page.evaluate(async()=>{await ready;if($('play').disabled) throw Error($('status').textContent)})
    console.table(await page.evaluate(study,probe))
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
