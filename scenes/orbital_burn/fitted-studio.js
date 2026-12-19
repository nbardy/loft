// The host supplies input rows and chooses waves. Drawing and clock evolution
// both go through the same compiled schedule as the native renderer.
const byId=id=>document.getElementById(id)
const canvas=byId('ship'), statusLine=byId('status')
const rig=fittedRig(), clamp=(x,lo,hi)=>Math.max(lo,Math.min(hi,x))
const query=new URLSearchParams(location.search)
const cinema=plan.tables.Tree!==undefined
const first={view:query.get('view')||'Flight',time:Number(query.get('time')??10.25),
  finish:Number(query.get('finish')??0),channel:Number(query.get('channel')??0),local:Number(query.get('local')??0)}
async function unpack(key,hash) {
  const s=inputs[key]
  const zipped=Uint8Array.fromBase64?Uint8Array.fromBase64(s):Uint8Array.from(atob(s),c=>c.charCodeAt(0))
  delete inputs[key]
  const stream=new Blob([zipped]).stream().pipeThrough(new DecompressionStream('gzip'))
  const bytes=new Uint8Array(await new Response(stream).arrayBuffer())
  const stride=strides[key]
  const stock=key==='Stock'
  const data=stride?new Uint8Array(stock?stockBytes:bytes.length):bytes
  if(stride){
    if(!stock)for(let i=1;i<bytes.length;i++)bytes[i]+=bytes[i-1]
    let src=0
    for(let c=0;c<stride;c++)
      for(let i=c;i<bytes.length;i+=stride)data[i]=bytes[src++]
    if(stock){
      if(!globalThis.Float16Array)throw Error('The metal atlas needs a browser with Float16Array support.')
      reduceScoreLevels(new Float16Array(data.buffer,scoreOffset))
    }
  }
  if(hash){
    const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',data))
    if(Array.from(digest,v=>v.toString(16).padStart(2,'0')).join('')!==hash)throw Error('Corrupt '+key)
  }
  return data
}

async function openScene(){
  if(!navigator.gpu)throw Error('WebGPU is unavailable. Open this file in a WebGPU browser with hardware acceleration enabled.')
  const wave=name=>plan.passes.find(p=>p.name===name).wave
  const end=wave('collect'),glass=wave('glass_light'),contact=wave('contact_depth')
  const close=cinema?null:wave('close_depth')
  const start=cinema?wave('open_exposure'):null
  const trace=cinema?wave('trace_mesh'):null
  const accumulate=cinema?wave('expose_mesh'):null
  ;[canvas.width,canvas.height]=plan.size
  await wasm_bindgen({module_or_path:await unpack('wasm')})
  statusLine.textContent='Preparing '+plan.passes.length+' Loft passes…'
  const gpu=await wasm_bindgen.LoftView.open(canvas,await unpack('bundle',plan.sha256))
  const write=(name,data)=>gpu.write(plan.tables[name],new Uint8Array(data.buffer,data.byteOffset,data.byteLength))
  let vertices,corners,gear,fold
  for(const [name,hash] of Object.entries(assets.hashes)){
    if(cinema&&name==='Transfer')continue
    statusLine.textContent='Loading '+name.toLowerCase()+'…'
    const data=await unpack(name,hash)
    write(name,data)
    if(name==='Vertices')vertices=new Float32Array(data.buffer)
    if(name==='Corners')corners=new Uint32Array(data.buffer)
  }

  if(cinema){
    statusLine.textContent='Indexing '+(corners.length/3).toLocaleString()+' triangles…'
    write('Tree',fittedTree(vertices,corners,rig.gearRows(0)))
  }
  let sampleCount=0,imageKey
  const mutable={Vessel:160,Flies:3072*144,Inbox:3072*32*4,Cells:4096*4,Sprites:3072*64}
  let ticks=0, previous='', last,lighting,crop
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
    if(cinema){
      const {samples=1,reset=false,depth=5,pupil=true,raw=false}=options
      if(!Number.isInteger(samples)||samples<1||samples>65536)throw RangeError('Expected 1 to 65536 samples')
      if(!Number.isInteger(depth)||depth<1||depth>5)throw RangeError('Expected 1 to 5 path vertices')
      const frame=new Float32Array(52)
      const moving=!!options.motion
      frame.set(rows)
      // Physical pupil sampling and the post lens are mutually exclusive.
      if(pupil){frame[2]=0;frame[3]=0;frame[48]=p.aperture*.026}
      frame[47]=moving?(canvas.width>1200?4:2):1
      frame[49]=+raw;frame[50]=depth
      // These values only develop an already exposed image. Compare the
      // denoiser on identical paths and re-enable either bounce instantly.
      const image=frame.slice()
      image[43]=image[49]=0
      const key=previous+'/'+image.join()
      const changed=reset||key!==imageKey
      if(changed)sampleCount=0
      frame[46]=Number(changed)
      let commands=0
      write('Lens',frame)
      if(changed)commands+=gpu.render(time,end+1,start-1)
      const height=canvas.height,strip=canvas.width>1200&&!moving?160:height
      while(sampleCount<samples){
        commands+=gpu.render(time,start,trace-1)
        for(let y=0;y<height;y+=strip){
          frame[44]=y;frame[45]=Math.min(height,y+strip)
          write('Lens',frame)
          commands+=gpu.render(time,trace,trace)
          if(strip<height&&((y/strip)&1))await gpu.idle()
        }
        commands+=gpu.render(time,trace+1,accumulate)
        sampleCount++
        frame[46]=0
        if(sampleCount<samples){
          write('Lens',frame)
          if(strip<height||(sampleCount&1)===0)await gpu.idle()
        }
      }
      commands+=gpu.render(time,accumulate+1)
      const result=capture?capture(canvas):{ticks,commands,samples:sampleCount}
      await gpu.idle()
      last=p;imageKey=key
      return result
    }
    write('Lens',rows)
    // Changing the eye cannot change the swarm, bulb irradiance or sun
    // shadow. The specular response inside the bore still follows the eye.
    // Lens[9].xyz is the snapped close shadow window. Repaint it on a
    // crop change. Contact depth and the focus volumes always follow.
    const lightKey=[previous,time,view,p.pass,p.power,p.sun,p.fold,p.flying,p.hangar].join('/')
    const windowKey=rows.subarray(36,39).join()
    let commands=0,firstWave=end+1
    if(lightKey===lighting){
      if(p.flying)commands+=gpu.render(time,glass,glass)
      firstWave=windowKey===crop?contact:close
    }
    commands+=gpu.render(time,firstWave)
    // Capture before yielding. The browser retires the canvas texture at
    // the next presentation, even if we are still waiting for GPU completion.
    const result=capture?capture(canvas):{ticks,commands}
    await gpu.idle()
    last=p;lighting=lightKey;crop=windowKey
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
  return {render,focus,plan,get sampleCount(){return sampleCount}}
}

function controlsFor(studio){
  const time=byId('time'),view=byId('view'),finish=byId('finish'),channel=byId('channel')
  const pattern=byId('pattern'),play=byId('play'),local=byId('local')
  for(const k in rig.views)view.add(new Option(k,k))
  for(const k in fireflyPatterns)pattern.add(new Option(k,k))
  let settings={...rig.settings},state={...first},adjust={},playing=false,origin
  // Camera and light edits survive a grid or engine change. Leave all
  // unedited properties under the control of the authored camera path.
  const cameraKeys=['aim','yaw','pitch','roll','range','size','near']
  const preset=query.get('pattern')||'Ripple'
  if(!Object.hasOwn(fireflyPatterns,preset))throw Error('Unknown firefly preset '+preset)
  pattern.value=preset
  if(preset!=='Ripple')settings={...fireflyPatterns[preset]}
  for(const key of cameraKeys)if(query.has(key)){
    const values=query.get(key).split(',').map(Number)
    if(values.length!==(key==='aim'?3:1)||!values.every(Number.isFinite)||
      (['range','size','near'].includes(key)&&values[0]<=0))throw Error('Invalid camera '+key)
    adjust[key]=key==='aim'?values:values[0]
  }
  const engine=byId('engine'),samples=byId('samples'),raw=byId('raw'),pupil=byId('pupil')
  engine.selectedIndex=Number(cinema)
  byId('grain').hidden=byId('process').hidden=!cinema
  raw.checked=query.get('raw')==='1'
  pupil.checked=query.get('pupil')!=='0'
  if(query.has('samples')){
    samples.value=query.get('samples')
    if(!samples.value)throw Error('Unknown sample target')
  }
  studio.cameraEdits=()=>Object.fromEntries(cameraKeys.filter(k=>k in adjust).map(k=>[k,adjust[k]]))
  studio.edits=()=>({
    ...adjust,...(pattern.value?{pattern:pattern.value}:settings),
    samples:samples.value,raw:+raw.checked,pupil:+pupil.checked,cinema:engine.selectedIndex
  })
  if(cinema){
    local.options[1].text='No glossy bounce'
    local.options[2].text='No diffuse bounce'
    local.options[3].text='Direct only'
    local.title='Keep direct light fixed and isolate the two indirect components'
    channel.options[4].text='Surface / sun'
    channel.options[5].text='Glossy bounce'
    channel.options[6].text='Diffuse bounce'
  }
  engine.onchange=()=>{
    const params=new URLSearchParams({...state,...studio.edits()})
    for(const key of ['preview','manual'])if(query.has(key))params.set(key,query.get(key))
    location.search=params
  }
  let busy=false,dirty=false,pick,save=false,refine,resetSamples=false,navigation
  // The public capture API and interactive refinements use one GPU queue.
  // A programmatic render takes over until the next UI gesture. Without
  // this, a scheduled sample can write the old lens during a long export.
  let auto=false,tail=Promise.resolve(),moving=false,settle
  const still=()=>{clearTimeout(settle);moving=false}
  function navigate(){
    if(cinema){
      clearTimeout(settle)
      moving=true
      settle=setTimeout(()=>{moving=false;draw()},180)
    }
    draw()
  }
  const paint=studio.render
  studio.render=(options,capture,interactive=false)=>{
    if(!interactive){auto=false;dirty=false;still();navigation?.cancel();clearTimeout(refine);stop()}
    const task=tail.then(()=>paint(options,capture))
    tail=task.catch(()=>{})
    return task
  }
  samples.onchange=()=>{resetSamples=studio.sampleCount>+samples.value;draw()}
  raw.onchange=pupil.onchange=()=>draw()
  const sliders=[]
  const pose=()=>({...rig.pose(state.view,state.time),...adjust})
  const schedule=()=>{
    clearTimeout(refine)
    if(auto&&!playing&&!moving&&!document.hidden&&!document.querySelector('dialog[open]')&&studio.sampleCount<+samples.value)
      refine=setTimeout(()=>draw(true),studio.sampleCount===1?260:18)
  }
  const stop=()=>{playing=false;play.textContent='Play';schedule()}
  document.addEventListener('visibilitychange',schedule)
  document.addEventListener('close',schedule,true)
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
  async function draw(more=false){
    clearTimeout(refine)
    if(more&&(!auto||playing||moving||document.hidden||document.querySelector('dialog[open]')))return
    if(!more)auto=cinema&&!query.has('manual')
    dirty=true
    if(busy)return
    busy=true
    try{
      do{
        dirty=false
        if(pick){
          const coords=pick,original=adjust
          pick=null
          const patch=await studio.focus(...coords)
          // A reset, another drag or a camera cut can precede the readback.
          if(adjust===original)Object.assign(adjust,patch)
        }
        refresh()
        const capture=save
        save=false
        const target=more?studio.sampleCount+1:1
        const reset=resetSamples
        resetSamples=false
        more=false
        const result=await studio.render({...state,...adjust,samples:target,reset,motion:cinema&&(playing||moving)&&!capture,
          raw:raw.checked,pupil:pupil.checked,controls:{...settings}},
          capture?c=>c.toDataURL('image/webp',.95):null,true)
        if(capture){
          const a=document.createElement('a')
          a.download='Serenity-'+state.view+'-'+state.time.toFixed(3)+'.webp'
          a.href=result
          a.click()
        }
      }while(dirty)
      statusLine.textContent=''
      if(cinema){
        byId('progress').textContent=(playing||moving)?'Moving':studio.sampleCount+' spp'
        schedule()
      }
    }catch(e){stop();fail(e);throw e}finally{busy=false}
  }
  function select(camera,second=state.time){
    stop();still();navigation.cancel();pick=null;adjust={}
    state.view=camera;state.time=second
    draw()
  }
  // Movie inspection and saved cameras restore one coherent exposure.
  // Firing six individual DOM handlers can submit intermediate lenses.
  studio.inspect=(camera,second,count)=>{
    samples.value=String(count)
    if(!samples.value)throw RangeError('Unknown inspection sample count')
    resetSamples=studio.sampleCount>count
    state.finish=state.channel=state.local=0
    settings={...rig.settings}
    pattern.value='Ripple'
    raw.checked=false
    pupil.checked=true
    select(camera,second)
  }
  view.onchange=()=>select(view.value)
  byId('reset').onclick=()=>select(state.view)
  byId('save').onclick=()=>{stop();still();navigation.cancel();save=true;draw()}
  time.oninput=()=>{stop();state.time=+time.value;navigate()}
  channel.onchange=()=>{state.channel=channel.selectedIndex;draw()}
  local.onchange=()=>{state.local=local.selectedIndex;draw()}
  finish.onchange=()=>{state.finish=finish.selectedIndex;draw()}
  const tick=async now=>{
    if(!playing)return
    state.time=clamp((now-origin)/1000,0,18)
    await draw()
    if(state.time>=18){stop();if(cinema)draw()}
    if(playing)requestAnimationFrame(tick)
  }
  const start=()=>{
    if(playing){stop();if(cinema)draw();return}
    if(state.time>=18)state.time=0
    clearTimeout(refine)
    still();navigation.cancel()
    playing=true;play.textContent='Pause'
    origin=performance.now()-1000*state.time
    requestAnimationFrame(tick)
  }
  play.onclick=start
  byId('begin').onclick=()=>{select('Flight',0);start()}
  for(const [label,camera,t] of [['Ignition','Flight',1.66],['Reveal','Flight',7.55],['Orbit','Flight',10.25],
    ['Jump','Flight',13.2],['Neck','Neck'],['Cover','Cover'],['Latch','Latch'],['Rivets','Rivets'],['Ring','Ring'],['Cockpit','Deck'],['Wash','Wash'],['Rex','Rex'],['Hangar','Hangar']]){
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
    if(query.has(key)){
      const v=Number(query.get(key))
      if(!Number.isFinite(v)||v<min||v>max)throw Error('Invalid control '+key)
      if(clock){settings[key]=v;pattern.selectedIndex=-1}
      else adjust[key]=v
    }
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
      else adjust={...adjust,[key]:+input.value}
      navigate()
    }
  }
  for(const args of [['sun','Sun',-180,180,1],['exposure','Exposure',.05,3,.01],['aperture','Aperture',0,.6,.001],
    ['bus','Instruments',0,2,.01],['power','Engine',0,2,.01],['world','City lights',0,1,1],['fold','Retract',0,1,.005]])slider('optics',...args)
  for(const args of [['spawnRate','Births / s',1,140,1],['speed','Clock Hz',.01,2,.005],['radius','Radius',.002,.45,.001],
    ['pull','Nudge',0,.12,.001],['bias','Asymmetry',0,.7,.01],['spin','Spin',-3,3,.01],['echoes','Echoes',0,1,1]])slider('clocks',...args)
  pattern.onchange=()=>{stop();settings={...fireflyPatterns[pattern.value],echoes:pattern.value==='Ripple'||fireflyPatterns[pattern.value].echoes};draw()}
  navigation=orbitControls(canvas,{
    pose,axes:fittedAxes,start:stop,minDistance:.006,maxDistance:24,
    damping:true,dampingFactor:.14,keys:'shift-arrows',trackpadPan:'auto',
    change(patch){
      pick=null;adjust={...adjust,...patch}
      if(cinema){clearTimeout(settle);moving=true}
      draw()
    },
    onSettle(){if(moving){still();draw()}},
    focus(u,v){still();pick=[u,v];draw()}
  })
  document.onkeydown=e=>{
    if(e.ctrlKey||e.metaKey||e.altKey)return
    if(e.code==='KeyH')document.body.classList.toggle('clean')
    if(e.target!==document.body&&e.target!==canvas)return
    if(e.code==='KeyR')select(state.view)
    if(e.code==='Space'){e.preventDefault();start()}
    if(!e.shiftKey&&(e.code==='ArrowLeft'||e.code==='ArrowRight')){
      e.preventDefault();stop()
      state.time=clamp(state.time+(e.code==='ArrowLeft'?-1:1)/48,0,18)
      draw()
    }
  }
  byId('info').textContent=plan.size.join(' × ')+(cinema?' · Path tracing · 5 vertices · ':' · 2 projections × 4 MSAA · ')+plan.sha256.slice(0,10)
  return draw()
}
function fail(e){statusLine.textContent='Loft could not render this frame.\n'+String(e)}
window.loftReady=openScene().then(async studio=>{await controlsFor(studio);return studio})
window.loftReady.catch(fail)
