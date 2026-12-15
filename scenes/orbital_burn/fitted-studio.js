// The host supplies input rows and chooses waves. Drawing and clock evolution
// both go through the same compiled schedule as the native renderer.
const byId=id=>document.getElementById(id)
const canvas=byId('ship'), statusLine=byId('status')
const rig=fittedRig(), clamp=(x,lo,hi)=>Math.max(lo,Math.min(hi,x))
const query=new URLSearchParams(location.search)
const first={view:query.get('view')||'Flight',time:Number(query.get('time')??10.25),
  finish:Number(query.get('finish')??0),channel:Number(query.get('channel')??0),local:Number(query.get('local')??0)}
async function unpack(key,hash) {
  const s=inputs[key]
  const zipped=Uint8Array.fromBase64?Uint8Array.fromBase64(s):Uint8Array.from(atob(s),c=>c.charCodeAt(0))
  delete inputs[key]
  const stream=new Blob([zipped]).stream().pipeThrough(new DecompressionStream('gzip'))
  const bytes=new Uint8Array(await new Response(stream).arrayBuffer())
  const stride=strides[key]
  const data=stride?new Uint8Array(bytes.length):bytes
  if(stride){
    let src=0
    for(let c=0;c<stride;c++)
      for(let i=c;i<data.length;i+=stride)data[i]=bytes[src++]
  }
  if(hash){
    const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',data))
    if(Array.from(digest,v=>v.toString(16).padStart(2,'0')).join('')!==hash)throw Error('Corrupt '+key)
  }
  return data
}

async function openScene(){
  if(!navigator.gpu)throw Error('WebGPU is unavailable. Open this file in a WebGPU browser with hardware acceleration enabled.')
  const end=plan.passes.find(p=>p.name==='collect').wave
  ;[canvas.width,canvas.height]=plan.size
  await wasm_bindgen({module_or_path:await unpack('wasm')})
  statusLine.textContent='Preparing '+plan.passes.length+' Loft passes…'
  const gpu=await wasm_bindgen.LoftView.open(canvas,await unpack('bundle',plan.sha256))
  const write=(name,data)=>gpu.write(plan.tables[name],new Uint8Array(data.buffer,data.byteOffset,data.byteLength))
  let vertices,corners,gear,fold
  for(const [name,hash] of Object.entries(assets.hashes)){
    statusLine.textContent='Loading '+name.toLowerCase()+'…'
    const data=await unpack(name,hash)
    write(name,data)
    if(name==='Vertices')vertices=new Float32Array(data.buffer)
    if(name==='Corners')corners=new Uint32Array(data.buffer)
  }

  const mutable={Vessel:160,Flies:3072*144,Inbox:3072*32*4,Cells:4096*4,Sprites:3072*64}
  let ticks=0, previous='', last
  async function advance(target,controls){
    const dials=rig.dials(controls)
    const key=dials.join()
    // A seek must also discard delayed, not-yet-delivered flashes.
    if(target<ticks||key!==previous){
      if(ticks)for(const [name,size] of Object.entries(mutable))write(name,new Uint8Array(size))
      write('Dials',dials)
      previous=key
      ticks=0
    }
    while(ticks<target){
      const count=Math.min(target-ticks,96)
      gpu.step(count,end)
      ticks+=count
      if(ticks<target)await gpu.idle()
    }
  }
  async function render(options={},capture){
    const {view='Flight',time=10.25,channel=0,controls={...rig.settings},...lens}=options
    if(!Number.isFinite(time)||time<0||time>18)throw Error('Expected time from 0 to 18 seconds')
    const p={...rig.pose(view,time),...lens,pass:channel}
    const rows=rig.pack(p,...plan.size)
    await advance(rig.steps(time),controls)
    if(p.fold!==fold){
      fold=p.fold
      gear=rig.gearRows(fold)
      write('Gear',gear)
    }
    write('Lens',rows)
    const commands=gpu.render(time,end+1)
    // Capture before yielding. The browser retires the canvas texture at
    // the next presentation, even if we are still waiting for GPU completion.
    const result=capture?capture(canvas):{ticks,commands}
    await gpu.idle()
    last=p
    return result
  }

  // A single click tests posed triangles. Read only the opening and pressure,
  // never the swarm. This path is absent during orbit, playback and export.
  async function focus(u,v){
    const p=last
    const drive=await gpu.read(plan.tables.Vessel,32,16)
    const [opening,,,pressure]=new Float32Array(drive.buffer,drive.byteOffset,4)
    const mesh=new Float32Array(11*assets.vertices),ranges=[]
    const points=new Float32Array(6*(assets.vertices+gear.length/16))
    for(let i=0;i<assets.vertices;i++){
      const k=16*i,j=11*i
      mesh[j]=vertices[k];mesh[j+1]=vertices[k+1];mesh[j+2]=vertices[k+2]
      const hinge=vertices[k+15],c=vertices[k+11],s=vertices[k+14],r=ranges.at(-1)
      if(!r||r.hinge!==hinge||r.c!==c||r.s!==s)ranges.push({hinge,c,s,start:i,end:i+1})
      else r.end++
    }
    poseHull(mesh,ranges,opening,points,pressure)
    if(p.hangar)for(let i=0;i<gear.length/16;i++){
      const j=6*(assets.vertices+i)
      points[j]=gear[16*i];points[j+1]=gear[16*i+1];points[j+2]=gear[16*i+2]
    }
    const [f,r,t]=fittedAxes(p),eye=p.aim.map((x,i)=>x-f[i]*p.range)
    const ray=f.map((x,i)=>x+(r[i]*u*canvas.width/canvas.height+t[i]*v)*p.size/(2*p.range))
    const distance=pickHull(points,corners,eye,ray,p.near)
    if(!distance)return {}
    return {aim:eye.map((x,i)=>x+ray[i]*distance),range:distance,size:p.size*distance/p.range}
  }
  return {render,focus,plan}
}

function controlsFor(studio){
  const time=byId('time'),view=byId('view'),finish=byId('finish'),channel=byId('channel')
  const pattern=byId('pattern'),play=byId('play'),local=byId('local')
  for(const k in rig.views)view.add(new Option(k,k))
  for(const k in fireflyPatterns)pattern.add(new Option(k,k))
  let settings={...rig.settings},state={...first},adjust={},playing=false,origin
  let busy=false,dirty=false,pick,save=false
  const sliders=[]
  const pose=()=>({...rig.pose(state.view,state.time),...adjust})
  const stop=()=>{playing=false;play.textContent='Play'}
  const refresh=()=>{
    time.value=state.time
    byId('stamp').textContent=state.time.toFixed(2)+' s'
    view.value=state.view
    finish.selectedIndex=state.finish
    channel.selectedIndex=state.channel
    local.selectedIndex=state.local
    const p=pose()
    for(const f of sliders)f(p)
  }
  async function draw(){
    dirty=true
    if(busy)return
    busy=true
    try{
      do{
        dirty=false
        if(pick){
          const coords=pick
          pick=null
          Object.assign(adjust,await studio.focus(...coords))
        }
        refresh()
        const capture=save
        save=false
        const result=await studio.render({...state,...adjust,controls:{...settings}},capture?c=>c.toDataURL('image/webp',.95):null)
        if(capture){
          const a=document.createElement('a')
          a.download='Serenity-'+state.view+'-'+state.time.toFixed(3)+'.webp'
          a.href=result
          a.click()
        }
      }while(dirty)
      statusLine.textContent=''
    }catch(e){stop();fail(e);throw e}finally{busy=false}
  }
  function select(camera,second=state.time){
    stop();adjust={}
    state.view=camera;state.time=second
    draw()
  }
  view.onchange=()=>select(view.value)
  byId('reset').onclick=()=>select(state.view)
  byId('save').onclick=()=>{stop();save=true;draw()}
  time.oninput=()=>{stop();state.time=+time.value;draw()}
  channel.onchange=()=>{state.channel=channel.selectedIndex;draw()}
  local.onchange=()=>{state.local=local.selectedIndex;draw()}
  finish.onchange=()=>{state.finish=finish.selectedIndex;draw()}
  const tick=async now=>{
    if(!playing)return
    state.time=clamp((now-origin)/1000,0,18)
    await draw()
    if(state.time>=18)stop()
    if(playing)requestAnimationFrame(tick)
  }
  const start=()=>{
    if(playing)return stop()
    if(state.time>=18)state.time=0
    playing=true;play.textContent='Pause'
    origin=performance.now()-1000*state.time
    requestAnimationFrame(tick)
  }
  play.onclick=start
  byId('begin').onclick=()=>{select('Flight',0);start()}
  for(const [label,camera,t] of [['Ignition','Flight',1.66],['Reveal','Flight',7.55],['Orbit','Flight',10.25],
    ['Jump','Flight',13.2],['Rivets','Rivets'],['Ring','Ring'],['Cockpit','Deck'],['Wash','Wash'],['Rex','Rex'],['Hangar','Hangar']]){
    const b=document.createElement('button')
    b.textContent=label
    b.onclick=()=>select(camera,t)
    byId('cuts').append(b)
  }
  function slider(panel,key,name,min,max,step){
    const label=document.createElement('label'),input=document.createElement('input'),output=document.createElement('output')
    label.textContent=name
    Object.assign(input,{type:'range',min,max,step,id:key})
    label.append(input,output)
    byId(panel).append(label)
    const clock=panel==='clocks'
    sliders.push(p=>{
      const value=Number((clock?settings:p)[key])
      input.value=value
      output.value=Number(value.toFixed(4))
      label.hidden=key==='fold'&&!p.hangar
      label.style.display=label.hidden?'none':''
    })
    input.oninput=()=>{
      stop()
      if(clock){settings[key]=+input.value;pattern.selectedIndex=-1}
      else adjust[key]=+input.value
      draw()
    }
  }
  for(const args of [['sun','Sun',-180,180,1],['exposure','Exposure',.05,3,.01],['aperture','Aperture',0,.6,.001],
    ['bus','Instruments',0,2,.01],['power','Engine',0,2,.01],['world','City lights',0,1,1],['fold','Retract',0,1,.005]])slider('optics',...args)
  for(const args of [['spawnRate','Births / s',1,140,1],['speed','Clock Hz',.01,2,.005],['radius','Radius',.002,.45,.001],
    ['pull','Nudge',0,.12,.001],['bias','Asymmetry',0,.7,.01],['spin','Spin',-3,3,.01],['echoes','Echoes',0,1,1]])slider('clocks',...args)
  pattern.onchange=()=>{stop();settings={...fireflyPatterns[pattern.value],echoes:pattern.value==='Ripple'||fireflyPatterns[pattern.value].echoes};draw()}
  let drag
  canvas.onpointerdown=e=>{stop();canvas.setPointerCapture(e.pointerId);drag={x:e.clientX,y:e.clientY,...pose()}}
  canvas.onlostpointercapture=()=>{drag=null}
  canvas.onpointermove=e=>{
    if(!drag)return
    const scale=3/canvas.clientHeight
    adjust.yaw=drag.yaw-(e.clientX-drag.x)*scale
    adjust.pitch=clamp(drag.pitch+(e.clientY-drag.y)*scale,-1.57,1.57)
    draw()
  }
  canvas.onwheel=e=>{
    e.preventDefault();stop()
    const p=pose(),range=clamp(p.range*Math.exp(clamp(e.deltaY,-200,200)*.002),.006,24)
    Object.assign(adjust,{range,size:p.size*range/p.range,near:Math.min(p.near,range*.04)})
    draw()
  }
  canvas.ondblclick=e=>{
    const r=canvas.getBoundingClientRect(),s=Math.min(r.width/canvas.width,r.height/canvas.height)
    pick=[(2*(e.clientX-r.left)-r.width)/(canvas.width*s),(r.height-2*(e.clientY-r.top))/(canvas.height*s)]
    draw()
  }
  document.onkeydown=e=>{
    if(e.code==='KeyH')document.body.classList.toggle('clean')
    if(e.target!==document.body)return
    if(e.code==='Space'){e.preventDefault();start()}
    if(e.code==='ArrowLeft'||e.code==='ArrowRight'){
      e.preventDefault();stop()
      state.time=clamp(state.time+(e.code==='ArrowLeft'?-1:1)/48,0,18)
      draw()
    }
  }
  byId('info').textContent=plan.size.join(' × ')+' · 2 projections × 4 MSAA · '+plan.sha256.slice(0,10)
  return draw()
}
function fail(e){statusLine.textContent='Loft could not render this frame.\n'+String(e)}
window.loftReady=openScene().then(async studio=>{await controlsFor(studio);return studio})
window.loftReady.catch(fail)
