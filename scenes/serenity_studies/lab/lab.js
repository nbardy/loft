// The firefly lab. Needs: labSettings (settings.js), variantsModule, data (build.cjs). One global, `lab`, for the checks.
'use strict'
const S=labSettings(variantsModule)
const $=id=>document.getElementById(id)
const el=(tag,attrs={},...kids)=>{
  const e=document.createElement(tag)
  for(const [k,v] of Object.entries(attrs)) {
    if(k==='class')e.className=v
    else if(k.startsWith('on'))e[k]=v
    else if(v!==false&&v!==null&&v!==undefined)e.setAttribute(k,v===true?'':v)
  }
  e.append(...kids.flat().filter(k=>k!==null&&k!==undefined))
  return e
}
async function unpack(b64) {
  const bytes=Uint8Array.from(atob(b64),c=>c.charCodeAt(0))
  const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))
  return new Uint8Array(await new Response(stream).arrayBuffer())
}

// ---- state & persistence ------------------------------------------------------------
const STORAGE_KEY='serenity-firefly-lab-v1'
const PRESETS_KEY='serenity-firefly-lab-presets-v1'
const V3_STATE=S.recipeState('owner-snap')
function loadPresets() {
  try {
    const raw=localStorage.getItem(PRESETS_KEY)
    const arr=raw?JSON.parse(raw):[]
    return Array.isArray(arr)?arr.filter(x=>x&&typeof x.name==='string'&&x.state):[]
  } catch(e) { return [] }
}
function savePresets(arr) {
  try { localStorage.setItem(PRESETS_KEY,JSON.stringify(arr)) } catch(e) {}
}
let customPresets=loadPresets()
function loadLocal() {
  try {
    const raw=localStorage.getItem(STORAGE_KEY)
    if(!raw)return null
    const parsed=JSON.parse(raw)
    if(!parsed||typeof parsed!=='object')return null
    return {
      state:S.sanitizeState(parsed.state),
      slotB:parsed.slotB?S.sanitizeState(parsed.slotB):null,
      lastRecipe:typeof parsed.lastRecipe==='string'?S.RECIPES.find(r=>r.slug===parsed.lastRecipe)||null:null,
    }
  } catch(e) { return null }
}
function saveLocal() {
  try {
    localStorage.setItem(STORAGE_KEY,JSON.stringify({state,slotB,lastRecipe:lastRecipe?lastRecipe.slug:null}))
    const elS=$('save-state');if(elS)elS.textContent='Saved locally'
  } catch(e) {}
}
function clearLocal() {
  try {
    localStorage.removeItem(STORAGE_KEY)
    const elS=$('save-state');if(elS)elS.textContent='Defaults (cleared)'
  } catch(e) {}
}
const hasHash=location.hash.replace(/^#/,'').length>0
const restored=!hasHash?loadLocal():null
let state=hasHash?S.fromHash(location.hash):(restored?restored.state:{...V3_STATE,cues:[]})
let slotB=restored?restored.slotB:null   // a second whole setting to flip to
let hold=null           // 'film' | 'v3' | 'B' while a key is held
let paused=false
const effective=()=>{
  const keep={view:state.view,clock:state.clock}
  if(hold==='film')return {...S.FILM,...keep}
  if(hold==='v3')return {...V3_STATE,...keep}
  if(hold==='B'&&slotB)return {...slotB,...keep}
  return state
}

// ---- GPU: the Loft plan, run as swarm-gpu.js runs the original -----------------------
const WORDS={Dials:272*4,Vessel:40,Flies:3072*36,Inbox:3072*128,Cells:4096,Sprites:3072*20,Trace:2048*8}
async function makeSim(device,bundle) {
  const {plan,record}=bundle
  const B=GPUBufferUsage,SH=GPUShaderStage
  const buffers={}
  for(const [label,words] of Object.entries(WORDS)) {
    buffers[label]=device.createBuffer({label,size:words*4,usage:B.STORAGE|B.COPY_DST|B.COPY_SRC|(label==='Vessel'?B.INDIRECT:0)})
  }
  const history=device.createBuffer({label:'History',size:1024*32*4,usage:B.STORAGE|B.COPY_DST|B.COPY_SRC})
  const angles=device.createBuffer({label:'Angles',size:1024*32*4,usage:B.STORAGE|B.COPY_DST|B.COPY_SRC})
  const authored=plan.passes.map(p=>p.Authored).filter(p=>p&&['feed','drift','signal','collect'].includes(p.label))
  if(authored.length!==4)throw Error('The plan lacks the four swarm passes')
  const entries=new Map()
  for(const p of authored)for(const [group,binding,key] of p.named_bindings) {
    if(group!==1||!buffers[key]||(entries.has(binding)&&entries.get(binding)!==key))throw Error('Unexpected swarm binding '+key)
    entries.set(binding,key)
  }
  const readOnly=key=>key==='Dials'||key==='Trace'
  const globals=device.createBindGroupLayout({entries:[]})
  const layout=device.createBindGroupLayout({entries:Array.from(entries,([binding,key])=>({
    binding,visibility:SH.COMPUTE,buffer:{type:readOnly(key)?'read-only-storage':'storage'}}))})
  const group0=device.createBindGroup({layout:globals,entries:[]})
  const group1=device.createBindGroup({layout,entries:Array.from(entries,([binding,key])=>({binding,resource:{buffer:buffers[key]}}))})
  const modules=plan.modules.map(m=>device.createShaderModule({label:m.name,code:m.wgsl}))
  const pipelineLayout=device.createPipelineLayout({bindGroupLayouts:[globals,layout]})
  const passes=await Promise.all(authored.map(async p=>({
    pipeline:await device.createComputePipelineAsync({label:p.label,layout:pipelineLayout,
      compute:{module:modules[p.module],entryPoint:p.run.Compute.entry}}),
    extent:p.run.Compute.extent.Groups})))
  // The recorder reads Vessel and Flies and fills the history the strip is drawn from.
  const recLayout=device.createBindGroupLayout({entries:[
    {binding:0,visibility:SH.COMPUTE,buffer:{type:'read-only-storage'}},
    {binding:1,visibility:SH.COMPUTE,buffer:{type:'read-only-storage'}},
    {binding:2,visibility:SH.COMPUTE,buffer:{type:'storage'}},
    {binding:3,visibility:SH.COMPUTE,buffer:{type:'storage'}}]})
  const recGroup=device.createBindGroup({layout:recLayout,entries:[buffers.Vessel,buffers.Flies,history,angles].map((buffer,binding)=>({binding,resource:{buffer}}))})
  const recorder=await device.createComputePipelineAsync({label:'record',
    layout:device.createPipelineLayout({bindGroupLayouts:[globals,recLayout]}),
    compute:{module:device.createShaderModule({label:'record',code:record}),entryPoint:'record'}})

  function reset(enc) {
    for(const [key,buffer] of Object.entries(buffers))if(key!=='Dials')enc.clearBuffer(buffer)
    enc.clearBuffer(history)
    enc.clearBuffer(angles)
  }
  // One dispatch chain per tick; each dispatch sees the previous one's writes.
  function advance(enc,ticks) {
    const pass=enc.beginComputePass()
    pass.setBindGroup(0,group0)
    for(let i=0;i<ticks;i++) {
      pass.setBindGroup(1,group1)
      for(const {pipeline,extent} of passes) {
        pass.setPipeline(pipeline)
        pass.dispatchWorkgroups(...extent)
      }
      pass.setPipeline(recorder)
      pass.setBindGroup(1,recGroup)
      pass.dispatchWorkgroups(1)
    }
    pass.end()
  }
  return {buffers,history,angles,reset,advance}
}

function decodeArms(bytes) {
  const head=new Float32Array(bytes.buffer,bytes.byteOffset,8)
  const [nv,nt,lx,ly,lz,sx,sy,sz]=head
  const q=new Int16Array(bytes.buffer,bytes.byteOffset+32,nv*5)
  const idx=new Uint16Array(bytes.buffer,bytes.byteOffset+32+nv*10,nt*3)
  const v=new Float32Array(nv*8)
  for(let i=0;i<nv;i++) {
    v[8*i]=lx+(q[5*i]+32767)/65534*sx
    v[8*i+1]=ly+(q[5*i+1]+32767)/65534*sy
    v[8*i+2]=lz+(q[5*i+2]+32767)/65534*sz
    v[8*i+3]=q[5*i+3]/32767
    v[8*i+4]=q[5*i+4]/32767
  }
  return {v,idx,count:nt*3}
}

// ---- cameras ---------------------------------------------------------------------------
// Keys [t, eye, target, vertical field in degrees, roll] from ../camera/paths.js: round 3's `close` for beside
// (held at its 5 s key), the round 1 orbit; after the last key the camera holds.
const PATHS={
  beside:[[0,[-.95,.1,-1.88],[0,0,-1.68],30,0],[2.5,[-.94,0,-1.95],[0,0,-1.69],30,0],[5,[-.93,-.1,-2.02],[0,0,-1.7],30,0]],
  orbit:[[0,[.62,.68,-2.55],[0,0,-1.85],40,.1],[2.7,[-.05,.92,-2.6],[0,0,-1.85],40,0],[5.4,[-.85,.45,-2.62],[0,0,-1.85],40,-.1]],
}
const user={yaw:0,dolly:1}
const sub=(a,b)=>a.map((x,i)=>x-b[i])
const norm=v=>{const n=Math.hypot(...v)||1;return v.map(x=>x/n)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
function cameraAt(view,t,aspect) {
  let eye=[0,0,-2.19],target=[0,0,0],fov=2*Math.atan(.83)*180/Math.PI,roll=0
  if(view==='axis')target=[0,0,-1]
  else {
    const keys=PATHS[view]
    let i=0
    while(i<keys.length-2&&t>=keys[i+1][0])i++
    const [a,b]=[keys[i],keys[i+1]]
    const u=Math.max(0,Math.min(1,(t-a[0])/(b[0]-a[0]))),w=u*u*(3-2*u)
    const mix=(p,q)=>p.map((x,k)=>x+(q[k]-x)*w)
    eye=mix(a[1],b[1]);target=mix(a[2],b[2]);fov=a[3]+(b[3]-a[3])*w;roll=a[4]+(b[4]-a[4])*w
    // Drag turns the camera round the bulb's axis; the wheel moves it in and out.
    const c=Math.cos(user.yaw),s=Math.sin(user.yaw)
    const off=sub(eye,target)
    eye=[target[0]+user.dolly*(off[0]*c-off[1]*s),target[1]+user.dolly*(off[0]*s+off[1]*c),target[2]+user.dolly*off[2]]
  }
  const f=norm(sub(target,eye))
  const side=norm([-f[2],0,f[0]]),up=cross(side,f)
  const c=Math.cos(roll),n=Math.sin(roll)
  return {eye,f,r:side.map((v,i)=>c*v+n*up[i]),u:up.map((v,i)=>c*v-n*side[i]),tanY:Math.tan(fov*Math.PI/360)}
}

// ---- the lab -----------------------------------------------------------------------------
const lab={}
window.lab=lab
async function boot() {
  const canvas=$('view'),stage=$('stage')
  const adapter=await navigator.gpu?.requestAdapter()
  if(!adapter)throw Error('WebGPU is not available in this browser')
  const device=await adapter.requestDevice()
  let closed=false
  const fail=e=>{if(closed)return;closed=true;showError(e)}
  device.lost.then(i=>fail(Error(i.message||'GPU device lost')))
  device.addEventListener('uncapturederror',e=>{console.error(e.error.message);showError(e.error)})
  device.pushErrorScope('validation')
  const bundle=JSON.parse(new TextDecoder().decode(await unpack(data.swarm)))
  const sim=await makeSim(device,bundle)
  const arms=decodeArms(await unpack(data.arms))
  const B=GPUBufferUsage,SH=GPUShaderStage
  const format=navigator.gpu.getPreferredCanvasFormat()
  const context=canvas.getContext('webgpu')
  context.configure({device,format,alphaMode:'opaque'})
  const cam=device.createBuffer({size:16*16,usage:B.STORAGE|B.COPY_DST})
  const armV=device.createBuffer({size:arms.v.byteLength,usage:B.STORAGE|B.COPY_DST})
  device.queue.writeBuffer(armV,0,arms.v)
  const armI=device.createBuffer({size:Math.ceil(arms.idx.byteLength/4)*4,usage:B.INDEX|B.COPY_DST})
  device.queue.writeBuffer(armI,0,arms.idx)
  const module=device.createShaderModule({label:'lab',code:bundle.draw})
  const info=await module.getCompilationInfo()
  for(const m of info.messages)if(m.type==='error')throw Error(`lab.wgsl ${m.lineNum}:${m.linePos} ${m.message}`)
  const ro=(binding,visibility,type='read-only-storage')=>({binding,visibility,buffer:{type}})
  const VF=SH.VERTEX|SH.FRAGMENT
  const layoutA=device.createBindGroupLayout({entries:[ro(0,VF),ro(1,VF),ro(3,SH.VERTEX)]})
  const layoutB=device.createBindGroupLayout({entries:[ro(0,VF),ro(1,VF),ro(2,SH.VERTEX),
    {binding:4,visibility:SH.FRAGMENT,texture:{sampleType:'depth'}}]})
  const layoutC=device.createBindGroupLayout({entries:[{binding:5,visibility:SH.FRAGMENT,texture:{sampleType:'unfilterable-float'}}]})
  const lay=l=>device.createPipelineLayout({bindGroupLayouts:[l]})
  const HDR='rgba16float'
  const add={srcFactor:'one',dstFactor:'one'}
  const additive={color:add,alpha:add}
  const pipe=(layout,vertex,fragment,extra={},blend=additive,fmt=HDR)=>device.createRenderPipelineAsync({layout:lay(layout),
    vertex:{module,entryPoint:vertex},fragment:{module,entryPoint:fragment,targets:[{format:fmt,blend:blend??undefined}]},...extra})
  const [armPipe,gasPipe,guidePipe,emberPipe,strikePipe,presentPipe]=await Promise.all([
    pipe(layoutA,'arm','armColor',{depthStencil:{format:'depth32float',depthWriteEnabled:true,depthCompare:'less'}},null),
    pipe(layoutB,'full','gas'),
    pipe(layoutB,'guide','guideLight',{primitive:{topology:'line-list'}}),
    pipe(layoutB,'mote','emberLight'),
    pipe(layoutB,'strike','emberLight'),
    pipe(layoutC,'full','present',{},null,format)])
  const error=await device.popErrorScope()
  if(error)throw error
  const bufferEntry=(binding,buffer)=>({binding,resource:{buffer}})
  const groupA=device.createBindGroup({layout:layoutA,entries:[bufferEntry(0,cam),bufferEntry(1,sim.buffers.Vessel),bufferEntry(3,armV)]})
  let target=null,groupB=null,groupC=null
  function resize() {
    // Device pixels, but never taller than 960 (the looks are heavy per pixel); width follows so the aspect holds.
    const k=Math.min(window.devicePixelRatio||1,2,960/Math.max(1,stage.clientHeight))
    const w=Math.max(64,Math.round(stage.clientWidth*k)),h=Math.max(64,Math.round(stage.clientHeight*k))
    if(target&&canvas.width===w&&canvas.height===h)return
    canvas.width=w;canvas.height=h
    target?.hdr.destroy();target?.depth.destroy()
    const hdr=device.createTexture({size:[w,h],format:HDR,usage:GPUTextureUsage.RENDER_ATTACHMENT|GPUTextureUsage.TEXTURE_BINDING})
    const depth=device.createTexture({size:[w,h],format:'depth32float',usage:GPUTextureUsage.RENDER_ATTACHMENT|GPUTextureUsage.TEXTURE_BINDING})
    target={hdr,depth,hdrView:hdr.createView(),depthView:depth.createView()}
    groupB=device.createBindGroup({layout:layoutB,entries:[bufferEntry(0,cam),bufferEntry(1,sim.buffers.Vessel),
      bufferEntry(2,sim.buffers.Sprites),{binding:4,resource:target.depthView}]})
    groupC=device.createBindGroup({layout:layoutC,entries:[{binding:5,resource:target.hdrView}]})
  }
  new ResizeObserver(resize).observe(stage)
  resize()

  // ---- stepping ----
  let tick=0,debt=0,epoch=0,prev=performance.now(),pending=0,neighbours=null
  let tickLog=[],fpsLog=[],gpuLog=[]
  let live={alive:0,alignment:0,opening:0,heat:0,light:0,pressure:0,hinge:0,births:0}
  const stripSpan=1024
  const strip={rings:new Float32Array(stripSpan*20),ticks:new Int32Array(stripSpan),fire:new Uint8Array(stripSpan),glow:new Float32Array(stripSpan),ang:new Float32Array(stripSpan*32),latest:0,seen:0}
  // The loop's strip sweeps like a scope: column x is film time x/96 s, overwritten run after run.
  const sweep={rings:new Float32Array(S.LOOP*20),ang:new Float32Array(S.LOOP*32),fire:new Uint8Array(S.LOOP),glow:new Float32Array(S.LOOP),run:new Int32Array(S.LOOP).fill(-1),current:0,cursor:-1}
  function upload(s,at) {device.queue.writeBuffer(sim.buffers.Dials,0,S.dials(s,at))}
  function restart() {
    epoch++
    const s=effective()
    const enc=device.createCommandEncoder()
    sim.reset(enc)
    device.queue.submit([enc.finish()])
    tick=0;debt=0;strip.latest=0;strip.seen=0;strip.ticks.fill(-1)
    const lead=device.createCommandEncoder()
    upload(s,0)
    sim.advance(lead,S.LEAD)
    device.queue.submit([lead.finish()])
    tick=S.LEAD
    neighbours=null
    sweep.cursor=-1
  }

  // ---- read-backs ----
  const readA=device.createBuffer({size:256+2*1024*128,usage:B.COPY_DST|B.MAP_READ})
  const readB=device.createBuffer({size:3072*80,usage:B.COPY_DST|B.MAP_READ})
  let readingA=false,readingB=false,lastA=-1e9,lastB=-1e9
  function parseA(data,sequence) {
    if(sequence!==epoch)return
    const u=new Uint32Array(data),f=new Float32Array(data)
    live={alive:u[1],births:u[5],alignment:f[6],light:f[7],opening:f[8],heat:f[9],pressure:f[11],hinge:f[26]}
    const base=64 // 256 bytes in words
    for(let r=0;r<1024;r++) {
      const w=base+r*32,t=u[w]
      if(t===0||t<=strip.seen)continue
      const slot=t%stripSpan
      strip.ticks[slot]=t
      for(let k=0;k<20;k++)strip.rings[slot*20+k]=f[w+12+k]
      strip.fire[slot]=u[w+3]?1:0
      strip.glow[slot]=f[w+4]
      const wa=32832+r*32
      for(let k=0;k<32;k++)strip.ang[slot*32+k]=u[wa+k]/4096
      strip.latest=Math.max(strip.latest,t)
      const x=t-S.LEAD-1
      if(x>=0&&x<S.LOOP) {
        for(let k=0;k<20;k++)sweep.rings[x*20+k]=f[w+12+k]
        for(let k=0;k<32;k++)sweep.ang[x*32+k]=strip.ang[slot*32+k]
        sweep.fire[x]=u[w+3]?1:0;sweep.glow[x]=f[w+4];sweep.run[x]=epoch;sweep.cursor=x
      }
    }
    strip.seen=strip.latest
  }
  function parseB(data,count,sequence) {
    if(sequence!==epoch)return
    const f=new Float32Array(data),R=effective().radius
    const xs=[],inner=[],rim=[]
    for(let i=0;i<count;i++) {
      const b=20*i
      if(f[b+7]>.5)continue
      const x=f[b],y=f[b+1],z=f[b+2]
      const share=Math.hypot(x,y)/Math.max(.05,(()=>{const u=Math.max(0,Math.min(1,(-z-1.354)/.845));return .433-.075*u-.264*u*u})())
      xs.push(x,y,z);inner.push(share<.33);rim.push(share>.66)
    }
    const n=xs.length/3,near=new Uint16Array(n),R2=R*R
    for(let i=0;i<n;i++)for(let j=i+1;j<n;j++) {
      const dx=xs[3*i]-xs[3*j],dy=xs[3*i+1]-xs[3*j+1],dz=xs[3*i+2]-xs[3*j+2]
      if(dx*dx+dy*dy+dz*dz<R2){near[i]++;near[j]++}
    }
    const mean=flag=>{let s=0,c=0;for(let i=0;i<n;i++)if(flag[i]){s+=near[i];c++}return c?s/c:null}
    neighbours={inner:mean(inner),outer:mean(rim),radius:R,n}
  }

  restart()

  // ---- drawing ----
  const camData=new Float32Array(64)
  function draw(enc,lag) {
    const s=effective()
    const w=canvas.width,h=canvas.height
    const t=(tick-S.LEAD)/96
    const cm=cameraAt(s.view,t-0,w/h)
    const side=s.view==='axis'?0:1
    const armOpen=s.arms??live.opening
    const mid=[0,0,-1.75]
    const d0=cm.f[0]*(mid[0]-cm.eye[0])+cm.f[1]*(mid[1]-cm.eye[1])+cm.f[2]*(mid[2]-cm.eye[2])
    camData.set([...cm.eye,cm.tanY, ...cm.r,w/h, ...cm.u,h/520, ...cm.f,lag,
      w,h,t-lag,performance.now()/1000, s.look,side,s.size,s.gain,
      s.cue,s.strike,s.gas,s.local, s.haze,armOpen,d0,1, {both:0,clock:1,wave:2}[s.show],0,0,0, s.fizzAmount,s.fizzRate,s.sparks,s.fizzCool])
    device.queue.writeBuffer(cam,0,camData)
    const a=enc.beginRenderPass({colorAttachments:[{view:target.hdrView,clearValue:[.004,.005,.008,1],loadOp:'clear',storeOp:'store'}],
      depthStencilAttachment:{view:target.depthView,depthClearValue:1,depthLoadOp:'clear',depthStoreOp:'store'}})
    if(side) {
      a.setPipeline(armPipe);a.setBindGroup(0,groupA);a.setIndexBuffer(armI,'uint16');a.drawIndexed(arms.count)
    }
    a.end()
    const b=enc.beginRenderPass({colorAttachments:[{view:target.hdrView,loadOp:'load',storeOp:'store'}]})
    b.setBindGroup(0,groupB)
    b.setPipeline(gasPipe);b.draw(3)
    b.setPipeline(guidePipe);b.draw(14*48*2+16*14*2+16)
    b.setPipeline(emberPipe);b.drawIndirect(sim.buffers.Vessel,0)
    b.setPipeline(strikePipe);b.drawIndirect(sim.buffers.Vessel,0)
    b.end()
    const c=enc.beginRenderPass({colorAttachments:[{view:context.getCurrentTexture().createView(),loadOp:'clear',storeOp:'store',clearValue:[0,0,0,1]}]})
    c.setPipeline(presentPipe);c.setBindGroup(0,groupC);c.draw(3)
    c.end()
  }

  function frame(now) {
    requestAnimationFrame(frame)
    if(closed)return
    const dt=Math.min(.125,(now-prev)/1000);prev=now
    fpsLog.push(now);while(fpsLog.length&&now-fpsLog[0]>1000)fpsLog.shift()
    if(pending>=3)return
    if(!paused)debt=Math.min(12,debt+dt*96)
    const ticks=paused?0:Math.floor(debt)
    const enc=device.createCommandEncoder()
    if(ticks>0) {
      upload(effective(),tick)
      sim.advance(enc,ticks)
      tick+=ticks;debt-=ticks
      tickLog.push([now,ticks]);while(tickLog.length&&now-tickLog[0][0]>1000)tickLog.shift()
      if(effective().clock==='loop'&&tick>=S.LEAD+S.LOOP)restart()
    }
    draw(enc,paused?0:(1-debt)/96)
    const pollA=!readingA&&now-lastA>=100,pollB=!readingB&&now-lastB>=600
    if(pollA){enc.copyBufferToBuffer(sim.buffers.Vessel,0,readA,0,160);enc.copyBufferToBuffer(sim.history,0,readA,256,131072);enc.copyBufferToBuffer(sim.angles,0,readA,256+131072,131072)}
    if(pollB)enc.copyBufferToBuffer(sim.buffers.Sprites,0,readB,0,3072*80)
    device.queue.submit([enc.finish()])
    pending++
    const t0=performance.now()
    device.queue.onSubmittedWorkDone().then(()=>{pending--;gpuLog.push([ticks,performance.now()-t0]);if(gpuLog.length>240)gpuLog.shift()},fail)
    const seq=epoch
    if(pollA){
      lastA=now;readingA=true
      readA.mapAsync(GPUMapMode.READ).then(()=>{parseA(readA.getMappedRange().slice(0),seq);readA.unmap();readingA=false}).catch(e=>{readingA=false;fail(e)})
    }
    if(pollB){
      lastB=now;readingB=true
      const count=live.alive
      readB.mapAsync(GPUMapMode.READ).then(()=>{parseB(readB.getMappedRange().slice(0),count,seq);readB.unmap();readingB=false}).catch(e=>{readingB=false;fail(e)})
    }
  }
  requestAnimationFrame(frame)

  // ---- for the checks: exact ticks, no drawing, a read-back of the whole swarm ----
  async function identity(K,s=S.FILM,want={flies:true,history:false}) {
    paused=true
    await device.queue.onSubmittedWorkDone()
    epoch++
    const enc=device.createCommandEncoder()
    sim.reset(enc)
    device.queue.submit([enc.finish()])
    upload(s,0)
    const run=device.createCommandEncoder()
    sim.advance(run,K)
    const vb=device.createBuffer({size:160,usage:B.COPY_DST|B.MAP_READ})
    const fb=device.createBuffer({size:3072*144,usage:B.COPY_DST|B.MAP_READ})
    const hb=device.createBuffer({size:131072,usage:B.COPY_DST|B.MAP_READ})
    run.copyBufferToBuffer(sim.buffers.Vessel,0,vb,0,160)
    run.copyBufferToBuffer(sim.buffers.Flies,0,fb,0,3072*144)
    run.copyBufferToBuffer(sim.history,0,hb,0,131072)
    device.queue.submit([run.finish()])
    await Promise.all([vb.mapAsync(GPUMapMode.READ),fb.mapAsync(GPUMapMode.READ),hb.mapAsync(GPUMapMode.READ)])
    const out={vessel:Array.from(new Uint32Array(vb.getMappedRange().slice(0)))}
    if(want.flies)out.flies=Array.from(new Uint32Array(fb.getMappedRange().slice(0)))
    if(want.history)out.history=Array.from(new Uint32Array(hb.getMappedRange().slice(0)))
    vb.destroy();fb.destroy();hb.destroy()
    tick=K;strip.latest=0;strip.seen=0
    return out
  }
  Object.defineProperties(lab,Object.getOwnPropertyDescriptors({S,restart,identity,get tick(){return tick},get live(){return live},get neighbours(){return neighbours},
    get state(){return state},setPaused(p){paused=p;if(!p)prev=performance.now()},
    rates(){return {fps:fpsLog.length,ticksPerSecond:tickLog.reduce((a,[,n])=>a+n,0)}},
    gpuMs(){const g=gpuLog.map(x=>x[1]).sort((a,b)=>a-b);return g.length?{median:g[g.length>>1],p95:g[Math.floor(.95*(g.length-1))]}:null},
    strip,sweep,get epoch(){return epoch},get slotB(){return slotB},adapter:adapter.info?{vendor:adapter.info.vendor,architecture:adapter.info.architecture,description:adapter.info.description}:null}))
  return {restart,strip,sweep,get epoch(){return epoch},get live(){return live},get neighbours(){return neighbours},rates:lab.rates,get tick(){return tick}}
}

// ---- UI ---------------------------------------------------------------------------------------
const f2=(v,d=2)=>Number(v).toFixed(d)
const LOG=(min,max)=>({to:v=>1000*Math.log(v/min)/Math.log(max/min),from:p=>min*Math.pow(max/min,p/1000)})
const LIN=(min,max)=>({to:v=>1000*(v-min)/(max-min),from:p=>min+(max-min)*p/1000})
const FILM=S.FILM
// kind: live (read by the passes every tick), seed (only embers born afterwards), draw (picture only).
const CONTROLS=[
  {group:'Clocks',items:[
    {key:'spawnRate',label:'Spawn rate',scale:LIN(0,140),round:1,film:()=>FILM.spawnRate,kind:'new embers',
      fmt:v=>`${f2(v,0)} /s`,line:'How many embers are fed in each second: the crowding. Only new embers feel a change.'},
    {key:'speed',label:'Clock speed',scale:LOG(.05,1.5),round:.01,film:()=>FILM.speed,kind:'live',
      fmt:v=>`${f2(v)} Hz · ${f2(1/v,1)} s apart`,line:'How often an ember flashes on its own. Faster is busier; the wave keeps its own speed.'},
    {key:'radius',label:'Neighbour radius',scale:LOG(.02,.25),round:.001,film:()=>FILM.radius,kind:'live',
      fmt:v=>f2(v,3),line:'How far a flash is felt. Below about 0.05 a wave cannot carry; above 0.15 everything joins.'},
    {key:'pull',label:'Pull',scale:LIN(0,.1),round:.001,film:()=>FILM.pull,kind:'live',
      fmt:v=>`${f2(v*100,1)} % of phase`,line:'How hard a neighbour\'s flash drags a clock forward. At 0 nothing synchronises.'}]},
  {group:'Wave',items:[
    {key:'bias',label:'Lean',scale:LIN(0,.6),round:.01,film:()=>FILM.bias,kind:'live',
      fmt:v=>f2(v),line:'How much faster the wave runs toward one side of the chamber than the other.'},
    {key:'spin',label:'Lean turns',scale:LIN(-3,3),round:.05,film:()=>FILM.spin,kind:'live',
      fmt:v=>`${f2(v)} rad/s`,line:'How fast that favoured side turns round the axis. Negative turns the other way.'},
    {key:'stretch',label:'Wave speed',scale:LOG(.05,2.5),film:s=>S.frontSpeed({...s,stretch:null}),kind:'live',
      get:s=>S.frontSpeed(s),set:v=>1/(1.09*v),reset:null,round:.01,
      fmt:v=>`${f2(v)} u/s · ${f2(S.CROSS/v)} s to cross`,line:'How fast ignition runs outward, as units per second and as seconds from the axis to r = 0.315.'},
    {key:'cap',label:'Relay cap',scale:LIN(4,127),round:1,film:()=>FILM.cap,kind:'live',
      fmt:v=>`${f2(v,0)} ticks · ${f2(v/96)} s`,
      line:s=>S.longestHop(s)>s.cap?`Too short: the longest hop needs ${S.longestHop(s)} ticks, so the front is being clamped.`
        :'The longest wait before a relayed flash lands. Raise it when a slow wave stops short.',warn:s=>S.longestHop(s)>s.cap},
    {key:'quantum',label:'Relay clock',scale:LIN(1,24),round:1,film:()=>FILM.quantum,kind:'live',
      fmt:v=>v<=1?'smooth':`${f2(v,0)} ticks · ${f2(96/v,0)} Hz steps`,line:'1 is smooth. Larger makes the front advance in discrete shells.'},
    {key:'pilot',label:'Pilot core',scale:LIN(.03,.3),round:.001,film:()=>.059,kind:'live',
      get:s=>s.pilot??.059,reset:null,fmt:v=>f2(v,3),line:'Radius of the axis core the pilot ignites. Widen it when the axis is sparse.'}]},
  {group:'Signal',items:[
    {key:'signal',label:'Signal speed',scale:LOG(.05,20),round:.01,film:()=>20,kind:'live',reset:null,
      get:s=>s.signal??20,set:v=>v>=19?null:v,
      fmt:(v,s)=>s.signal===null?'instant (film)':`${f2(Math.max(v,S.signalLimit(s.radius)),2)} u/s`,
      line:s=>{const lim=S.signalLimit(s.radius),v=s.signal===null?null:Math.max(s.signal,lim)
        return v===null?`Instant: every neighbour inside the radius feels a flash on the next tick, near or far. Slowest allowed at this radius: ${f2(lim,3)} u/s.`
          :`A nudge takes ${f2(s.radius/v,2)} s to cross one radius and ${f2(S.CHAMBER/v,1)} s to cross the chamber. Slowest allowed here: ${f2(lim,3)} u/s.`}},
    {key:'dist',label:'Wave measures distance',scale:LIN(0,1),round:.05,film:()=>0,kind:'live',
      fmt:v=>v===0?'from the axis (film)':v>=1?'true distance':`${f2(v*100,0)} % true distance`,
      line:'0: the relay delay follows how far out the receiver is from the axis (film). 1: the true distance between the two embers, so a wave can run round the glass.'}]},
  {group:'Flash',items:[
    {key:'flashEnergy',only:'one',label:'Flash energy',scale:LIN(.2,1.5),round:.05,film:()=>1,kind:'live',fmt:v=>f2(v),
      line:'One flash: what every flash adds to the drive (pressure, light, heat). The film pays .76 for a clock flash and .24 for an ignition; with the wave resetting clocks, .6 gives about the film\'s pressure.'},
    {key:'flashLevel',only:'one',label:'Flash brightness',scale:LIN(.3,1),round:.01,film:()=>.7,kind:'live',fmt:v=>f2(v),line:'One flash: how bright an ember flashes at its peak (the film\'s two sources run .46 to .84).'},
    {key:'flashSpread',only:'one',label:'Flash spread',scale:LIN(0,.4),round:.01,film:()=>.12,kind:'live',fmt:v=>f2(v),line:'One flash: how much brighter the flighty embers flash than the steady ones.'},
    {key:'linger',label:'Glow linger',scale:LIN(.3,4),round:.05,film:()=>FILM.linger,kind:'live',
      fmt:v=>`${f2(v)}× · ${f2(S.lingerToTenth(v))} s to a tenth`,line:'How long a flash takes to fall dark. Shorter is a more obvious blink; the wave is unchanged.'},
    {key:'fuelBase',only:'film',label:'Clock flash level',scale:LIN(0,1),round:.01,film:()=>.46,kind:'live',reset:null,get:s=>s.fuelBase??.46,fmt:v=>f2(v),
      line:'How bright an ember\'s own clock flash is (soft orange). 0 silences the clock flashes and leaves only the wave.'},
    {key:'fuelSpread',only:'film',label:'Clock flash spread',scale:LIN(0,.5),round:.01,film:()=>.12,kind:'live',reset:null,get:s=>s.fuelSpread??.12,fmt:v=>f2(v),
      line:'How much brighter the flighty embers flash than the steady ones: 0 makes every clock flash equal.'},
    {key:'waveGain',only:'film',label:'Wave ignition level',scale:LIN(0,1.5),round:.01,film:()=>.84,kind:'live',reset:null,get:s=>s.waveGain??.84,fmt:v=>f2(v),
      line:'How bright the ignition wave makes an ember (gold). 0 removes the wave\'s light; the wave still travels and syncs.'}]},
  {group:'Where they sit',items:[
    {key:'edge',label:'Spread edge',scale:LIN(.4,4),round:.01,film:()=>.69,kind:'seed',reset:null,get:s=>s.edge??.69,
      marks:[[1.3,'soft'],[2,'even'],[3,'rim']],
      fmt:v=>{const n=[[.69,'film'],[1.3,'soft'],[2,'even'],[3,'rim']].find(([x])=>Math.abs(x-v)<.02);return f2(v)+(n?' · '+n[1]:'')},
      line:'Where embers sit across the disc (density goes as r^(edge−2)). Only embers born from now follow it: Re-seed to see all of it.'}]},
  {group:'How it is seen',items:[
    {key:'gas',label:'Glass gas',scale:LIN(0,1.5),round:.05,film:()=>1,kind:'draw',fmt:v=>`${f2(v)}× film`,line:'How much of the glass\'s own gas glow is drawn.'},
    {key:'local',label:'Gas near fire only',scale:LIN(0,1),round:.05,film:()=>0,kind:'draw',fmt:v=>f2(v),line:'1 keeps the gas only around the burning clusters; 0 is a haze through the whole bulb.'},
    {key:'haze',label:'Cluster haze',scale:LIN(0,1.5),round:.05,film:()=>1,kind:'draw',fmt:v=>f2(v),line:'The soft glow round each cluster of fire.'},
    {key:'fizzAmount',look18:true,label:'Fizzle amount',scale:LIN(0,1),round:.05,film:()=>.6,kind:'draw',fmt:v=>f2(v),line:'How strongly a dying ember sputters. 0 is a smooth burn. Look: fizzle.'},
    {key:'fizzRate',look18:true,label:'Fizzle rate',scale:LOG(.3,3),round:.05,film:()=>1,kind:'draw',fmt:v=>`${f2(v)}×`,line:'How fast the sputter flickers (about 5 to 25 times a second at 1×). Look: fizzle.'},
    {key:'sparks',look18:true,label:'Sparks',scale:LIN(0,1),round:.05,film:()=>.6,kind:'draw',fmt:v=>f2(v),line:'Fine sparks thrown in the first quarter second after a flash. Look: fizzle.'},
    {key:'fizzCool',look18:true,label:'Colour cooling',scale:LOG(.4,3),round:.05,film:()=>1,kind:'draw',fmt:v=>`${f2(v)}×`,line:'How fast the burn cools from white-gold through orange to deep red: higher stays hot longer. Look: fizzle.'},
    {key:'size',label:'Ember size',scale:LIN(.5,2.5),round:.05,film:()=>1,kind:'draw',side:true,fmt:v=>`${f2(v)}×`,line:'Side views only. Scales the ember and its look.'},
    {key:'gain',label:'Ember brightness',scale:LIN(.3,4),round:.05,film:()=>1,kind:'draw',side:true,fmt:v=>`${f2(v)}×`,line:'Side views only.'},
    {key:'cue',label:'Depth cue',scale:LIN(0,2),round:.05,film:()=>0,kind:'draw',side:true,fmt:v=>f2(v),line:'Nearer embers larger and brighter, farther ones smaller. 0 is none.'},
    {key:'strike',label:'Glass strikes',scale:LIN(.3,4),round:.05,film:()=>1,kind:'draw',side:true,fmt:v=>`${f2(v)}×`,line:'Brightness of the marks where embers hit the glass.'},
    {key:'arms',label:'Arms open',scale:LIN(0,1),round:.01,film:()=>0,kind:'draw',side:true,reset:null,
      get:s=>s.arms??(window.lab.live?window.lab.live.opening:0),
      fmt:(v,s)=>s.arms===null?`as in film · ${f2(v)} now`:f2(v),line:'Side views. 0 closed, 1 fully swung. As in film follows the swarm\'s own opening.'}]},
]
const sliders=new Map()
function snap(c,v) {
  const r=c.round?Math.round(v/c.round)*c.round:v
  return c.round>=1?r:+r.toFixed(4)
}
function buildSlider(c) {
  const id='c-'+c.key
  const input=el('input',{type:'range',id,min:0,max:1000,step:1,'aria-describedby':id+'-line'})
  const out=el('output',{for:id})
  const line=el('p',{class:'line',id:id+'-line'})
  const reset=el('button',{class:'film',type:'button',title:'Back to the film\'s value','aria-label':'Reset '+c.label+' to the film'},'film')
  const marks=el('div',{class:'marks','aria-hidden':'true'})
  const film=el('i',{class:'tick film-tick'})
  marks.append(film,...(c.marks||[]).map(([v,name])=>el('i',{class:'tick named',style:`left:${c.scale.to(v)/10}%`},el('b',{},name))))
  const get=c.get||(s=>s[c.key])
  const write=v=>{
    const x=snap(c,v)
    setState({[c.key]:c.set?c.set(x):x})
  }
  input.oninput=()=>write(c.scale.from(+input.value))
  input.onkeydown=e=>{
    const d={ArrowLeft:-1,ArrowDown:-1,ArrowRight:1,ArrowUp:1}[e.key]
    if(!d||e.metaKey||e.ctrlKey||e.altKey)return
    e.preventDefault()
    input.value=Math.max(0,Math.min(1000,+input.value+d*(e.shiftKey?40:8)));input.oninput()
  }
  reset.onclick=()=>setState({[c.key]:c.reset===undefined?c.film(FILM):c.reset})
  const row=el('div',{class:'ctl'+(c.side?' side':''),'data-key':c.key},
    el('label',{for:id},el('span',{class:'name'},c.label),el('span',{class:'tag'},c.kind)),out,
    el('div',{class:'track'},input,marks),reset,line)
  sliders.set(c.key,{c,input,out,line,reset,film,row,get})
  return row
}
function refreshSliders() {
  const s=state
  for(const {c,input,out,line,reset,film,row,get} of sliders.values()) {
    const v=get(s)
    if(!input.matches(':active'))input.value=Math.round(c.scale.to(Math.max(c.scale.from(0),Math.min(c.scale.from(1000),v))))
    out.textContent=c.fmt(v,s)
    const fv=c.film(s)
    film.style.left=c.scale.to(fv)/10+'%'
    line.textContent=typeof c.line==='function'?c.line(s):c.line
    line.classList.toggle('warn',!!(c.warn&&c.warn(s)))
    const isFilm=c.reset===null?s[c.key]===null:S.same(s[c.key],c.film(FILM))
    reset.style.visibility=isFilm?'hidden':'visible'
    row.classList.toggle('dim',(!!c.side&&s.view==='axis')||(c.only==='film'&&s.behaviour==='one')||(c.only==='one'&&s.behaviour!=='one')||(!!c.look18&&s.look!==18))
  }
}
function buildChoice(c) {
  const note=el('p',{class:'line'},c.note)
  const group=el('div',{class:'chips',role:'radiogroup','aria-label':c.label})
  const buttons=c.items.map(item=>{
    const b=el('button',{type:'button',role:'radio','aria-checked':false,class:'chip'},item.name)
    b.onclick=()=>setState(item.patch)
    group.append(b)
    return b
  })
  const custom=el('span',{class:'custom'},'custom')
  const row=el('div',{class:'choice','data-id':c.id},el('div',{class:'head'},el('span',{class:'name'},c.label),custom),group,note)
  return {row,refresh:()=>{
    const a=S.activeItem(state,c)
    buttons.forEach((b,i)=>b.setAttribute('aria-checked',i===a))
    custom.style.visibility=a<0?'visible':'hidden'
  }}
}
const choiceRows=[]
function buildCues() {
  const inputs=[0,1,2,3].map(i=>el('input',{type:'number',min:0,max:7,step:.05,placeholder:'—','aria-label':'Pilot cue '+(i+1)+', film seconds'}))
  const apply=()=>setState({cues:inputs.map(i=>i.value).filter(v=>v!=='').map(Number).filter(v=>v>=0&&v<=7).sort((a,b)=>a-b).slice(0,4)})
  inputs.forEach(i=>i.onchange=apply)
  const row=el('div',{class:'ctl cues'},el('label',{},el('span',{class:'name'},'Pilot cues'),el('span',{class:'tag'},'live')),
    el('output',{},'s'),el('div',{class:'cue-inputs'},inputs),
    el('p',{class:'line'},'Film seconds at which the pilot fires. Empty means the periodic pilot (every clock period); times replace it until the last one.'))
  return {row,refresh:()=>{inputs.forEach((i,k)=>{if(document.activeElement!==i)i.value=state.cues[k]??''})}}
}

// ---- the glow-curve editor: brightness against time, a log vertical scale so the low tail is readable ------------
// x is sqrt(time) over 0 to 2 s (the attack stays draggable); y is log from 0.3 % to 100 %.
function buildCurveEditor() {
  const NS='http://www.w3.org/2000/svg'
  const W=480,H=232,X0=48,X1=468,Y0=12,Y1=196,TMAX=2,BMIN=.003
  const xOf=t=>X0+(X1-X0)*Math.sqrt(Math.max(0,Math.min(TMAX,t))/TMAX)
  const tOf=x=>TMAX*Math.pow(Math.max(0,Math.min(1,(x-X0)/(X1-X0))),2)
  const yOf=b=>Y0+(Y1-Y0)*(1-Math.log10(Math.max(b,BMIN)/BMIN)/Math.log10(1/BMIN))
  const bOf=y=>BMIN*Math.pow(1/BMIN,1-(Math.max(Y0,Math.min(Y1,y))-Y0)/(Y1-Y0))
  const svgEl=(tag,attrs={},text)=>{const e=document.createElementNS(NS,tag);for(const [k,v] of Object.entries(attrs))e.setAttribute(k,v);if(text!==undefined)e.textContent=text;return e}
  const svg=svgEl('svg',{viewBox:`0 0 ${W} ${H}`,class:'curve-svg',role:'group','aria-label':'Glow curve: brightness against time'})
  for(const [b,label] of [[1,'100 %'],[.5,'50 %'],[.1,'10 %'],[.01,'1 %']]) {
    svg.append(svgEl('line',{x1:X0,x2:X1,y1:yOf(b),y2:yOf(b),class:'grid'}),svgEl('text',{x:X0-6,y:yOf(b)+4,class:'axis',['text-anchor']:'end'},label))
  }
  for(const t of [0,.05,.1,.25,.5,1,2]) {
    svg.append(svgEl('line',{x1:xOf(t),x2:xOf(t),y1:Y0,y2:Y1+4,class:'grid'}),svgEl('text',{x:xOf(t),y:Y1+19,class:'axis',['text-anchor']:t===0?'start':t===2?'end':'middle'},t+' s'))
  }
  const film=svgEl('path',{class:'film-path'}),live=svgEl('path',{class:'live-path'})
  svg.append(film,live)
  const pathFor=(c,linger)=>{
    let d=''
    for(let i=0;i<=200;i++){const x=X0+(X1-X0)*i/200;d+=(i?'L':'M')+x.toFixed(1)+' '+yOf(S.glowAt(c,tOf(x),linger)).toFixed(1)}
    return d
  }
  film.setAttribute('d',pathFor(null,1))
  const handles={}
  const names={attack:'Attack: time to peak',knee:'Knee: where the fast drop ends and the tail takes over',tail:'Tail: time to 1 %'}
  for(const key of ['attack','knee','tail']) {
    const h=svgEl('circle',{r:9,class:'handle',tabindex:0,role:'slider','aria-label':names[key],'data-h':key})
    handles[key]=h;svg.append(h)
  }
  const cur=()=>state.curve
  function move(key,t,b) {
    const c={...cur()}
    if(key==='attack')c.attack=Math.max(.005,Math.min(.2,t))
    if(key==='knee'){c.kneeT=t;c.kneeK=Math.max(.03,Math.min(.6,b))}
    if(key==='tail')c.tail1=Math.min(TMAX,t)
    c.attack=+c.attack.toFixed(4);c.kneeT=+c.kneeT.toFixed(3);c.kneeK=+c.kneeK.toFixed(3);c.tail1=+c.tail1.toFixed(3)
    if(S.curveValid(c))setState({curve:c})
  }
  const toSvg=e=>{const r=svg.getBoundingClientRect();return [(e.clientX-r.left)*W/r.width,(e.clientY-r.top)*H/r.height]}
  for(const [key,h] of Object.entries(handles)) {
    h.addEventListener('pointerdown',e=>{e.preventDefault();e.stopPropagation();h.setPointerCapture(e.pointerId);h.dataset.drag='1'})
    h.addEventListener('pointermove',e=>{
      if(!h.dataset.drag||!cur())return
      const [x,y]=toSvg(e);move(key,tOf(x),bOf(y))
    })
    h.addEventListener('pointerup',()=>{delete h.dataset.drag})
    h.addEventListener('keydown',e=>{
      const c=cur();if(!c)return
      const d={ArrowLeft:-1,ArrowDown:-1,ArrowRight:1,ArrowUp:1}[e.key]
      if(!d)return
      e.preventDefault()
      const horizontal=e.key==='ArrowLeft'||e.key==='ArrowRight'
      const step=e.shiftKey?16:4
      const t0=key==='attack'?c.attack:key==='knee'?c.kneeT:c.tail1
      if(horizontal)move(key,tOf(xOf(t0)+d*step),c.kneeK)
      else if(key==='knee')move(key,c.kneeT,c.kneeK*Math.pow(1.08,d*(e.shiftKey?3:1)))
    })
  }
  const outs={}
  const readRow=el('dl',{class:'readouts'})
  for(const [k,label] of [['peak','to peak'],['half','to half'],['tenth','to 10 %'],['percent','to 1 %']]) {
    outs[k]=el('dd',{});readRow.append(el('div',{},el('dt',{},label),outs[k]))
  }
  const numInputs={}
  const numRow=el('div',{class:'curve-nums'})
  const numDefs=[
    ['attack','Attack (ms)',5,200,1,c=>Math.round(c.attack*1000),(c,v)=>({...c,attack:v/1000})],
    ['kneeT','Knee (ms)',25,1800,5,c=>Math.round(c.kneeT*1000),(c,v)=>({...c,kneeT:v/1000})],
    ['kneeK','Knee (%)',3,60,1,c=>Math.round(c.kneeK*100),(c,v)=>({...c,kneeK:v/100})],
    ['tail1','Tail 1% (ms)',130,2000,10,c=>Math.round(c.tail1*1000),(c,v)=>({...c,tail1:v/1000})],
  ]
  for(const [k,label,min,max,step,get,apply] of numDefs) {
    const inp=el('input',{type:'number',min,max,step,'aria-label':label})
    inp.onchange=()=>{
      const c=cur();if(!c)return
      const v=Number(inp.value);if(!Number.isFinite(v))return
      const next=apply(c,v)
      if(S.curveValid(next))setState({curve:next})
      else {toast('Curve constraint violated (attack < knee < tail1)');refresh()}
    }
    numInputs[k]={inp,get}
    numRow.append(el('label',{},label,inp))
  }
  const wave=el('input',{type:'range',min:1,max:3,step:.05,id:'c-wave','aria-label':'How many times longer the wave ignition lasts than the clock flash'})
  const waveOut=el('output',{for:'c-wave'})
  wave.oninput=()=>{if(cur())setState({curve:{...cur(),wave:+wave.value}})}
  const start=el('button',{type:'button',class:'act',onclick:()=>setState({curve:{...S.CURVES.ownerSnap},linger:1})},'Edit as a curve')
  const off=el('button',{type:'button',class:'act',onclick:()=>setState({curve:null})},'Back to the film\'s envelope')
  const fmt=t=>!isFinite(t)?'—':t<.1?`${(t*1000).toFixed(0)} ms`:t<1?`${(t*1000).toFixed(0)} ms`:`${t.toFixed(2)} s`
  const row=el('div',{class:'ctl curve','data-key':'curve'},
    el('label',{},el('span',{class:'name'},'Glow curve'),el('span',{class:'tag'},'live')),
    el('p',{class:'line'},'How an ember\'s light rises and falls after a flash: brightness against time, log scale so the low tail shows. Faint grey is the film. Drag the handles or type exact ms / % below.'),
    svg,numRow,readRow,
    el('div',{class:'wave'},el('label',{for:'c-wave'},'Wave ignition lasts'),wave,waveOut),
    el('div',{class:'row2'},start,off))
  return {row,refresh:()=>{
    const c=cur()
    row.classList.toggle('off',!c)
    row.querySelector('.wave').style.display=state.behaviour==='one'?'none':''
    numRow.style.display=c?'':'none'
    start.hidden=!!c;off.hidden=!c
    for(const h of Object.values(handles))h.style.display=c?'':'none'
    const lingerOnly=c?1:state.linger
    live.setAttribute('d',pathFor(c,state.linger))
    const r=S.readouts(c,state.linger),f=S.readouts(null,1)
    for(const k of Object.keys(outs))outs[k].textContent=fmt(r[k])+(S.same(r,f)?'':'\nfilm '+fmt(f[k]))
    if(c) {
      for(const {inp,get} of Object.values(numInputs))if(document.activeElement!==inp)inp.value=get(c)
      handles.attack.setAttribute('cx',xOf(c.attack));handles.attack.setAttribute('cy',yOf(1))
      handles.knee.setAttribute('cx',xOf(c.kneeT));handles.knee.setAttribute('cy',yOf(c.kneeK))
      handles.tail.setAttribute('cx',xOf(c.tail1));handles.tail.setAttribute('cy',yOf(.01))
      handles.attack.setAttribute('aria-valuetext',fmt(c.attack))
      handles.knee.setAttribute('aria-valuetext',`${fmt(c.kneeT)}, ${(100*c.kneeK).toFixed(0)} %`)
      handles.tail.setAttribute('aria-valuetext',fmt(c.tail1))
      wave.value=c.wave;waveOut.textContent=`×${c.wave.toFixed(2)} (film about 1.7)`
    }else{waveOut.textContent='needs a curve';wave.value=1.7}
    wave.disabled=!c
  }}
}
let cueRow,curveEditor
let hashTimer=0
function setState(patch) {
  state={...state,...patch}
  // The nudge delay may not wrap the 128-tick inbox ring: refuse speeds under the limit for this radius.
  if(state.signal!==null&&state.signal<S.signalLimit(state.radius)-1e-9) {
    state.signal=Math.ceil(S.signalLimit(state.radius)*1000)/1000
    toast(`Signal speed held at ${state.signal} u/s: slower would wrap the 128-tick ring at this radius`)
  }
  saveLocal()
  refresh()
}
function refresh() {
  refreshSliders()
  choiceRows.forEach(c=>c.refresh())
  cueRow.refresh()
  curveEditor.refresh()
  seenButtons.forEach(([b,v])=>b.setAttribute('aria-pressed',S.matches(state,v.patch)))
  const active=S.RECIPES.find(r=>S.matches(state,r.patch))
  recipeButtons.forEach(([b,r])=>b.setAttribute('aria-pressed',r===active))
  $('recipe-line').textContent=active?`${active.slug}: ${active.line}`:lastRecipe?`${lastRecipe.slug}, edited: ${lastRecipe.line}`
    :'Pick a starting point; every slider and toggle below stays editable. The view is yours: a recipe may suggest one.'
  clearTimeout(hashTimer)
  hashTimer=setTimeout(()=>history.replaceState(null,'','#'+S.toHash(state)),250)
  $('stage').dataset.view=state.view
  $('describe').textContent=S.describe(state)
  $('b-state').textContent=slotB?'B kept':'B empty'
}
const seenButtons=[],recipeButtons=[]
let lastRecipe=restored?restored.lastRecipe:null
let toastTimer=0
function toast(text) {
  const t=$('toast');t.textContent=text;t.classList.add('on')
  clearTimeout(toastTimer);toastTimer=setTimeout(()=>t.classList.remove('on'),2600)
}
function showError(e) {
  const box=$('error');box.hidden=false
  box.textContent=(e&&e.message)||String(e)
  console.error(e)
}
async function copySettings() {
  const text=S.toVariant(state)
  const full=S.describe(state)+'\n\n'+text+'\n\nlink: '+location.href.split('#')[0]+'#'+S.toHash(state)
  $('copied').value=full
  let ok=false
  try {await navigator.clipboard.writeText(full);ok=true} catch(e) {}
  if(!ok) {$('copied').select();try{ok=document.execCommand('copy')}catch(e){}}
  toast(ok?'Copied: '+S.describe(state):'Could not copy: select the text below')
}
function renderCustomPresets() {
  const list=$('preset-list')
  if(!list)return
  list.innerHTML=''
  if(!customPresets.length) {
    list.append(el('span',{style:'font-size:13px;color:var(--mute)'},'No saved snapshots yet — tweak sliders and click Save.'))
    return
  }
  for(const [idx,p] of customPresets.entries()) {
    const loadBtn=el('button',{type:'button',title:S.describe(S.sanitizeState(p.state))},p.name)
    loadBtn.onclick=()=>{lastRecipe=null;setState(S.sanitizeState(p.state));toast('Loaded snapshot: '+p.name)}
    const delBtn=el('button',{type:'button',class:'del','aria-label':'Delete '+p.name,title:'Delete snapshot'},'×')
    delBtn.onclick=()=>{customPresets.splice(idx,1);savePresets(customPresets);renderCustomPresets();toast('Deleted snapshot: '+p.name)}
    list.append(el('span',{class:'preset-pill'},loadBtn,delBtn))
  }
}
function buildUI() {
  const quick=$('quick'),sl=$('sliders')
  for(const c of S.CHOICES) {const r=buildChoice(c);choiceRows.push(r);quick.append(r.row)}
  const openGroups=new Set(['Pattern & timing','Flash & glow'])
  for(const g of CONTROLS) {
    const h=el('h2',{},g.group)
    const sec=el('section',{class:'group'+(openGroups.has(g.group)?'':' collapsed')},h)
    h.onclick=()=>sec.classList.toggle('collapsed')
    for(const c of g.items) {
      sec.append(buildSlider(c))
      if(c.key==='pilot')sec.append((cueRow=buildCues()).row)
      if(c.key==='linger')sec.append((curveEditor=buildCurveEditor()).row)
      if(c.key==='linger')sec.append(el('p',{class:'line mix'},'Soft orange: each ember\'s own clock flashing. Gold: the ignition wave sweeping out from the axis on the pilot\'s beat. The curve above is the clock flash; the wave\'s glow has the same shape stretched by "Wave ignition lasts ×" (1.7 in the film), so gold lingers longer than orange unless that is set to 1.'))
    }
    if(g.group==='Where they sit')sec.append(el('button',{type:'button',class:'act',onclick:()=>lab.restart()},'Re-seed (restart, same seed)'))
    sl.append(sec)
  }
  for(const r of S.RECIPES) {
    const badge=r.badge?`★ ${r.badge}`:r.recommended?'★ recommended':null
    const b=el('button',{type:'button',class:'chip','aria-pressed':false,title:r.line},r.slug,badge?el('span',{class:'star'},badge):null)
    b.onclick=()=>{lastRecipe=r;setState(r.patch)}
    $('recipe-chips').append(b);recipeButtons.push([b,r])
  }
  renderCustomPresets()
  $('preset-save').onclick=()=>{
    const inp=$('preset-name')
    const name=(inp.value||'').trim()||`tune-${customPresets.length+1}`
    const existing=customPresets.findIndex(x=>x.name===name)
    const entry={name,state:{...state},savedAt:new Date().toISOString()}
    if(existing>=0)customPresets[existing]=entry
    else customPresets.unshift(entry)
    savePresets(customPresets);renderCustomPresets();inp.value=''
    toast('Saved snapshot: '+name)
  }
  $('preset-import').onclick=()=>{
    const raw=prompt('Paste a Firefly Lab link (or #hash) to load:')
    if(!raw)return
    const idx=raw.indexOf('#')
    const hash=idx>=0?raw.slice(idx):raw
    const loaded=S.fromHash(hash)
    lastRecipe=null;setState(loaded);toast('Imported settings from link')
  }
  const seen=$('seen')
  for(const v of [S.OWNER,...S.SEEN]) {
    const b=el('button',{type:'button',class:'chip',title:v.line,'aria-pressed':false},v.name)
    b.onclick=()=>setState(v.patch)
    seen.append(b);seenButtons.push([b,v])
  }
  $('restart').onclick=()=>lab.restart()
  $('pause').onclick=()=>{paused=!paused;lab.setPaused(paused);$('pause').setAttribute('aria-pressed',paused)}
  $('copy').onclick=copySettings
  $('keep').onclick=()=>{slotB={...state};saveLocal();toast('Kept as B (saved): hold B to flip to it');refresh()}
  const holdButton=(id,what)=>{
    const b=$(id)
    const on=e=>{e.preventDefault();startHold(what)},off=()=>endHold(what)
    b.addEventListener('pointerdown',on);b.addEventListener('pointerup',off);b.addEventListener('pointerleave',off);b.addEventListener('pointercancel',off)
  }
  holdButton('hold-v3','v3');holdButton('hold-film','film');holdButton('hold-b','B')
  $('load-v3').onclick=()=>{
    const r=S.RECIPES.find(x=>x.slug==='owner-snap')
    lastRecipe=r||null;setState({...V3_STATE,cues:[]});toast('Loaded Baseline v3 pick (owner-snap + fizzle + rim)')
  }
  $('reset-all').onclick=()=>{
    state={...S.FILM,cues:[]};slotB=null;lastRecipe=null;clearLocal()
    clearTimeout(hashTimer);history.replaceState(null,'',location.pathname+location.search)
    refresh();toast('Reset to film defaults (saved settings cleared)')
  }
  document.addEventListener('keydown',e=>{
    if(e.metaKey||e.ctrlKey||e.altKey||/^(INPUT|TEXTAREA)$/.test(e.target.tagName)&&e.target.type!=='range')return
    if(e.repeat)return
    const k=e.key.toLowerCase()
    if(k==='r')lab.restart()
    else if(k==='p')$('pause').click()
    else if(k==='v')startHold('v3')
    else if(k==='f')startHold('film')
    else if(k==='b')startHold('B')
    else if(k==='k')$('keep').click()
    else if(k==='c')copySettings()
    else if(k==='1')setState({view:'axis'})
    else if(k==='2')setState({view:'beside'})
    else if(k==='3')setState({view:'orbit'})
  })
  document.addEventListener('keyup',e=>{const k=e.key.toLowerCase();if(k==='v')endHold('v3');if(k==='f')endHold('film');if(k==='b')endHold('B')})
  window.addEventListener('blur',()=>{endHold('v3');endHold('film');endHold('B')})
  // Drag turns a side view round the bulb; wheel zooms; double click resets.
  const stage=$('stage');let drag=null
  stage.addEventListener('pointerdown',e=>{drag=[e.clientX,user.yaw];stage.setPointerCapture(e.pointerId)})
  stage.addEventListener('pointermove',e=>{if(drag)user.yaw=drag[1]-(e.clientX-drag[0])*.006})
  stage.addEventListener('pointerup',()=>{drag=null})
  stage.addEventListener('wheel',e=>{e.preventDefault();user.dolly=Math.max(.4,Math.min(2.5,user.dolly*Math.exp(e.deltaY*.001)))},{passive:false})
  stage.addEventListener('dblclick',()=>{user.yaw=0;user.dolly=1})
}
function startHold(what) {
  if(what==='B'&&!slotB){toast('Nothing kept as B yet: press K to keep the current setting');return}
  hold=what
  $('banner').textContent=what==='film'?'The film\'s original settings':what==='v3'?'Baseline v3 (owner-snap + fizzle)':'B'
  $('banner').hidden=false
  $('hold-'+(what==='film'?'film':what==='v3'?'v3':'b')).setAttribute('aria-pressed',true)
}
function endHold(what) {
  if(hold!==what)return
  hold=null;$('banner').hidden=true
  $('hold-'+(what==='film'?'film':what==='v3'?'v3':'b')).setAttribute('aria-pressed',false)
}

// ---- the strip: ring brightness against time, axis at the top, glass at the bottom ------------
// One time-against-something map. src 'rings': 14 radial rings (axis top), with the glow line and pilot marks.
// src 'ang': 32 angles round the rim (outer half of the wall), brightness against time.
function drawMap(L,cv,src,R,rowH) {
  const ctx=cv.getContext('2d')
  const W=cv.width,H=cv.height,span=768,bottom=R*rowH
  const stride=src==='rings'?20:32
  ctx.fillStyle='#101112';ctx.fillRect(0,0,W,H)
  // Columns of the picture, from the scrolling history or from the loop's sweep.
  const col=new Float32Array(span*R),glow=new Float32Array(span),fire=new Uint8Array(span),has=new Uint8Array(span),old=new Uint8Array(span)
  const loop=effective().clock==='loop'
  let first=0
  if(loop) {
    const sw=L.sweep
    for(let x=0;x<span;x++) {
      if(sw.run[x]<0)continue
      has[x]=1;old[x]=sw.run[x]!==L.epoch;glow[x]=sw.glow[x];fire[x]=sw.fire[x]
      for(let r=0;r<R;r++)col[r*span+x]=sw[src][x*stride+r]
    }
  }else{
    const {ticks,latest}=L.strip
    if(!latest)return
    // Left-aligned until the first full window, then scrolling.
    first=Math.max(1,latest-span+1)
    for(let x=0;x<span;x++) {
      const t=first+x,slot=((t%1024)+1024)%1024
      if(ticks[slot]!==t)continue
      has[x]=1;glow[x]=L.strip.glow[slot];fire[x]=L.strip.fire[slot]
      for(let r=0;r<R;r++)col[r*span+x]=L.strip[src][slot*stride+r]
    }
  }
  // Rings are each normalised to themselves (the radial wave is a front across rings); angles share one scale.
  const p=new Float32Array(R);let top1=0
  for(let r=0;r<R;r++) {
    const row=[];for(let x=0;x<span;x++)if(has[x])row.push(col[r*span+x])
    row.sort((a,b)=>a-b)
    p[r]=row.length?row[Math.floor(.99*(row.length-1))]:0;top1=Math.max(top1,p[r])
  }
  const img=new ImageData(span,R)
  for(let r=0;r<R;r++) {
    const d=(src==='rings'?Math.max(p[r],.25*top1):top1)+1e-4
    for(let x=0;x<span;x++) {
      const o=4*(r*span+x)
      img.data[o+3]=255
      if(!has[x])continue
      const g=Math.pow(Math.min(1,col[r*span+x]/d),.6)*(old[x]?.4:1)
      img.data[o]=255*Math.min(1,3*g);img.data[o+1]=255*Math.max(0,Math.min(1,3*g-1));img.data[o+2]=255*Math.max(0,Math.min(1,3*g-2))
    }
  }
  const off=new OffscreenCanvas(span,R);off.getContext('2d').putImageData(img,0,0)
  ctx.imageSmoothingEnabled=false
  ctx.drawImage(off,0,0,W,bottom)
  if(src==='rings') {
    // Total glow underneath and a mark where the pilot fires.
    let gmax=1e-6
    for(let x=0;x<span;x++)if(has[x])gmax=Math.max(gmax,glow[x])
    ctx.strokeStyle='#ffaa3c';ctx.lineWidth=1.5;ctx.beginPath()
    for(let x=0;x<span;x++) {
      const y=bottom+34-28*(has[x]?glow[x]/gmax:0)
      x?ctx.lineTo(x/span*W,y):ctx.moveTo(0,y)
    }
    ctx.stroke()
    ctx.fillStyle='#78c8ff'
    for(let x=0;x<span;x++)if(has[x]&&fire[x]&&!old[x]) {const X=x/span*W;ctx.beginPath();ctx.moveTo(X-5,0);ctx.lineTo(X+5,0);ctx.lineTo(X,8);ctx.fill()}
  }
  ctx.font='20px ui-monospace,Menlo,monospace';ctx.fillStyle='#b8b3aa';ctx.strokeStyle='#ffffff30';ctx.lineWidth=1
  // Seconds: film time in the loop; in the scrolling view, seconds since the restart.
  const base=loop?0:first-S.LEAD
  for(let sec=Math.ceil(base/96);sec<=(base+span)/96;sec++) {
    const X=(sec*96-base)/span*W
    ctx.beginPath();ctx.moveTo(X,0);ctx.lineTo(X,bottom+4);ctx.stroke()
    ctx.fillText(sec+' s',X+4,bottom+(src==='rings'?34:20))
  }
  if(loop&&L.sweep.cursor>=0) {
    const X=(L.sweep.cursor+1)/span*W
    ctx.strokeStyle='#ffffffc0';ctx.beginPath();ctx.moveTo(X,0);ctx.lineTo(X,bottom);ctx.stroke()
  }
  ctx.fillStyle='#ffffffb0'
  if(src==='rings'){ctx.fillText('axis',6,22);ctx.fillText('glass',6,bottom-6)}
  else{ctx.fillText('rim: 0°',6,22);ctx.fillText('360°',6,bottom-6)}
}
const drawStrip=L=>{drawMap(L,$('strip'),'rings',14,8);drawMap(L,$('rim'),'ang',32,3)}

function drawNumbers(L) {
  const live=L.live,n=L.neighbours,r=L.rates()
  const t=(L.tick-140)/96
  $('n-time').textContent=f2(t,2)+' s'
  $('n-alive').textContent=String(live.alive)
  $('n-sync').textContent=live.alive?Math.round(100*live.alignment)+' %':'—'
  $('n-in').textContent=n&&n.inner!==null?f2(n.inner,1):'—'
  $('n-out').textContent=n&&n.outer!==null?f2(n.outer,1):'—'
  $('n-rate').textContent=`${r.fps} fps · ${r.ticksPerSecond} ticks/s`
  $('hud').textContent=`${state.view} view · clock ${state.clock}${paused?' · paused':''}`
}

async function main() {
  buildUI()
  refresh()
  if(restored){const elS=$('save-state');if(elS)elS.textContent='Restored from browser';toast('Restored your saved curve & settings')}
  try {
    const L=await boot()
    $('loading').hidden=true
    Object.assign(lab,{restart:L.restart,set:setState})
    setInterval(()=>{drawStrip(L);drawNumbers(L);refreshSliders()},100)
  } catch(e) {
    $('loading').hidden=true
    showError(e)
  }
}
main()
