'use strict'
;(()=>{
const $=id=>document.getElementById(id)
const film=$('film'),stage=$('shape'),graph=$('graph'),timer=$('time')
const loaded=new Map(),sources=window.motionData.takes
const min=Math.min,max=Math.max,round=Math.round
const clamp=(x,a,b)=>min(b,max(x,a))
const colors=['#f9deab','#e98354','#83bfca','#c5a3bb','#a1a78c']
const moments=[
 [[0,'Under the dune'],[36,'First lift'],[61,'Shoulder'],[94,'Hang'],[147,'Turn'],[172,'Contact'],[212,'Funnel'],[238,'Grip'],[295,'Release']],
 [[0,'Under the dune'],[36,'First lift'],[61,'Shoulder'],[94,'Hang'],[125,'Fold'],[158,'Arch'],[186,'Impact'],[224,'Under'],[304,'Settle']]
]
const defaults=()=>({yaw:-.128,pitch:.158,size:99,centre:[-7,14,0],mesh:false,through:true,follow:false})
const options=new URLSearchParams(location.hash.slice(1))
function option(key,init,lo,hi){
   const v=Number(options.get(key))
   return options.has(key)&&Number.isFinite(v)?clamp(v,lo,hi):init
}
let index=options.get('take')==='descent'?1:0
let pose={...defaults(),yaw:option('yaw',-.128,-31,31),pitch:option('pitch',.158,-1.46,1.46),
   size:option('height',99,38,192),through:options.get('ground')!=='solid',mesh:options.get('grid')==='1',follow:options.get('follow')==='1'}
let readings,rig,values,player,mode=round(option('plot',0,0,4)),number=round(option('frame',94,0,311)),epoch=0
let playing=false,movie=true,requested=0,token=0,muted=true
const note=msg=>{$('error').hidden=!msg;$('error').textContent=msg}
const active=(id,on)=>$(id).setAttribute('aria-pressed',String(on))
const setChoice=(id,k)=>$(id).querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.n===k)))
function link(){
    const hash='#take='+rig.name+'&frame='+number+'&plot='+mode+'&yaw='+pose.yaw.toFixed(4)+'&pitch='+pose.pitch.toFixed(4)+
       '&height='+pose.size.toFixed(2)+(pose.through?'':'&ground=solid')+(pose.mesh?'&grid=1':'')+(pose.follow?'&follow=1':'')
    $('position').href=hash
    if(!playing&&location.hash!==hash)history.replaceState(null,'',hash)
}
function configure(){
    setChoice('actions',index);setChoice('views',mode)
    active('through',pose.through);active('visible',!pose.through)
    active('follow',pose.follow);active('net',pose.mesh)
    $('under').hidden=!pose.through
}
async function load(data){
    if(loaded.has(data.name))return loaded.get(data.name)
    if(!globalThis.DecompressionStream)throw Error('The motion table needs a browser that can unpack zlib data.')
    const pending=(async()=>{
      await new Promise((yes,no)=>{
         const script=document.createElement('script')
         script.src=data.name+'.js'
         script.onload=()=>{script.remove();yes()}
         script.onerror=()=>no(Error('The motion stream could not open. Extract both films and the motion folder.'))
         document.head.appendChild(script)
      })
      const bytes=atob(window.motionData[data.name])
      delete window.motionData[data.name]
      const u8=new Uint8Array(bytes.length)
      for(let i=0;i<bytes.length;i++)u8[i]=bytes.charCodeAt(i)
      const stream=new Blob([u8]).stream().pipeThrough(new DecompressionStream('deflate'))
      const a=new Uint8Array(await new Response(stream).arrayBuffer())
      if(a.length!==2*data.stride*data.frames)throw Error('Short motion record')
      return MotionStream.decode(a,data.frames,data.grid.body)
    })()
    loaded.set(data.name,pending)
    try{return await pending}catch(e){loaded.delete(data.name);throw e}
}
function draw(f=number){
    if(!values||!player)return
    const eye={...pose,tips:mode===4}
    if(pose.follow){eye.centre=rig.readings[Math.floor(f)].slice(3,6);eye.size=pose.size*.63}
    const ppm=player(values,rig,f/24,eye)
    $('metre').hidden=false
    const ruler=ppm*10>stage.clientWidth*.22?5:10
    $('metre').style.width=(ruler*ppm)+'px'
    $('metre').textContent=ruler+' m'
    stage.dataset.frame=number
    stage.dataset.take=rig.name
}
function chart(){
    const {mass,readings}=rig
    const oral=[
       ['Lip',0],['First turn',9],['Middle',10],['Collar',11],['Trunk',12]
    ].map(([label,j])=>[label,readings.map(a=>a[j])])
    const target=[
       ['How the mouth opens','m²',oral,
          'Follow the narrowing passage','Measure each ring in the direction it faces. The yellow line follows the inner edge of the lip. The other four sections step farther into the throat. An opening can keep moving when the top of the animal has almost stopped.'],
       index===0?['A mouthful of sand','m³',[['Taken from the bank',mass.debit],['Across the rim',mass.inlet],['Into the trunk',mass.gut]],
          'Three different times','A packet leaves the bank, takes the path to the nearest opening and passes along a sixteen metre section of the gullet. Watch the delay between the three curves. Each one carries 780 cubic metres.']:
          ['A second shower','m³',[['Lifted at impact',mass.dive],['Landed',mass.rain]],
          'The sand finishes the gesture','The impact lifts a second load at the far bank. The space between the curves is still in flight. The outer edge of the body slips away before the last of it comes down.'],
       ['Pressure on the bank','%',[['Feeding',null],['Dive',null]].map(([label],i)=>{
           const values=sources[i].mass.work,peak=max(...values)
           return [label,values.map(v=>v*100/peak)]
        }),'Compression and release','Compare the timing of each course at the same instant. Each curve is the sum of squared indentation depth, scaled to its own maximum. A narrow peak means brief pressure. Absolute forces cannot be read from this plot.'],
       ['At the first vent','m³',[['Displaced',mass.launch],['Returned',mass.coarse.map((v,k)=>v+mass.fine[k])]],
       'The skin carries part of the load','The sand leaves the bed before some of it comes away from the neck. The gap between the two curves includes both carried and airborne material. Each event has a source and a dated return.'],
       ['Three tips on the lip','m',rig.valves.passes.map((v,i)=>[['Saddle','Roll','Hook'][i],v.radius]),
       'The hook opens first','The coloured marks follow three patches of skin on the roll. Measure how far the inner edge reaches from the centre of the mouth in its own plane. The three crests come within an eighth of a second. Try Follow lip and step through the hang one frame at a time.']
    ][mode]
    $('heading').textContent=target[0]
    $('context').textContent=target[3]
    $('note').textContent=target[4]
    const lines=target[2]
    const peak=max(...lines.map(([,values])=>max(...values)))
    const step=peak<=14?2:peak<=120?25:peak<=400?100:peak<=900?200:400
    const high=Math.ceil(peak/step)*step
    const legend=lines.map(([title],i)=>{
       const span=document.createElement('span'),value=document.createElement('output')
       span.textContent=title+'  '
       span.style.color=colors[i]
       span.append(value)
       return span
    })
    $('legend').replaceChildren(...legend)
    return {lines,legend,unit:target[1],high,step}
}
function paintTrack(){
    if(!readings)return
    const {lines,legend,unit,high,step}=readings
    const c=graph.getContext('2d'),w=graph.clientWidth,h=graph.clientHeight
    const dpr=Math.min(devicePixelRatio,2)
    if(graph.width!==round(w*dpr)||graph.height!==round(h*dpr)){graph.width=round(w*dpr);graph.height=round(h*dpr)}
    c.setTransform(dpr,0,0,dpr,0,0)
    c.clearRect(0,0,w,h)
    const x=f=>54+(w-82)*f/312
    const y=v=>h-32-(h-55)*v/high
    c.font='12px Menlo,monospace'
    c.textAlign='right'
    c.fillStyle='#c5ad95'
    c.strokeStyle='#4a392f'
    c.lineWidth=1
    for(let v=0;v<=high;v+=step){
       c.beginPath();c.moveTo(x(0),y(v));c.lineTo(x(312),y(v));c.stroke()
       c.fillText(v,x(0)-10,y(v)+4)
    }
    c.textAlign='center'
    for(let t=0;t<=13;t+=w<600?2:1)c.fillText(t+'s',x(24*t),h-9)
    c.strokeStyle='#c7a774'
    c.beginPath();c.moveTo(x(number),10);c.lineTo(x(number),h-29);c.stroke()
    lines.forEach(([,a],i)=>{
       const v=a[number]
       c.strokeStyle=colors[i];c.lineWidth=2
       c.beginPath()
       a.forEach((d,k)=>c.lineTo(x(k),y(d)))
       c.stroke()
       c.fillStyle=colors[i]
       c.beginPath();c.arc(x(number),y(v),4,0,2*Math.PI);c.fill()
       legend[i].lastChild.textContent=v.toFixed(1)+' '+unit
    })
}
function update(){
    const g=rig.readings[number],m=rig.mass
    $('clock').textContent=(number/24).toFixed(3)+' s'
    $('frame').textContent=String(number+1).padStart(3,'0')+' / 312'
    $('altitude').textContent=g[1].toFixed(1)+' m'
    $('area').textContent=g[0].toFixed(1)+' m²'
    $('firstMass').textContent=(index?m.dive:m.inlet)[number].toFixed(1)+' m³'
    $('lastMass').textContent=(index?m.rain:m.gut)[number].toFixed(1)+' m³'
    timer.value=number
    const current=moments[index].findLastIndex(([n])=>n<=number)
    Array.from($('events').children).forEach((e,j)=>e.classList.toggle('on',current===j))
    paintTrack()
    if(!playing)link()
}
function snap(){
    if(movie&&film.readyState>0){
       // Pick a point inside this video sample. Exact frame boundaries
       // can round down to the preceding AV1 timestamp in a browser.
       const t=(number+.17)/24
       if(Math.abs(film.currentTime-t)>.001)film.currentTime=t
    }
}
function hold(){
    token++
    playing=false
    film.pause()
    $('play').textContent='Play'
    if(requested)cancelAnimationFrame(requested)
    requested=0
}
function seek(i){
    hold()
    number=clamp(round(i),0,311)
    snap()
    update();draw()
}
function playback(){
    if(!playing)return
    const stamp=movie?film.currentTime*24:(performance.now()-epoch)*.024*Number($('rate').value)
    if(stamp>=312||movie&&film.ended){seek(311);return}
    const next=clamp(Math.floor(stamp+.0001),0,311)
    if(next!==number){number=next;update()}
    draw(clamp(stamp,0,311))
    requested=requestAnimationFrame(playback)
}
async function play(){
    if(playing){seek(number);return}
    if(number===311)seek(0)
    playing=true
    const run=++token
    $('play').textContent='Pause'
    if(movie){
       film.playbackRate=Number($('rate').value)
       film.muted=muted
       try{await film.play()}catch(e){
           if(run!==token)return
           if(e.name==='NotSupportedError')unavailable()
           else{hold();$('videoError').hidden=false;$('videoError').textContent='Play was paused. Try again with sound off.';return}
       }
    }
    if(run!==token)return
    epoch=performance.now()-number/(.024*Number($('rate').value))
    playback()
}
function unavailable(){
   if(movie&&playing)epoch=performance.now()-number/(.024*Number($('rate').value))
   movie=false
   $('audio').disabled=true
   $('videoError').hidden=false
   $('videoError').textContent='AV1 playback is unavailable here. The measured stage and clock can still run. The full film is linked below.'
}
async function select(i){
    hold()
    const id=++token
    index=i
    rig=sources[i]
    values=null
    stage.removeAttribute('data-take')
    $('lens').textContent=i?'Far bank · 13 s':'Near bank · 13 s'
    $('firstTitle').textContent=i?'At impact':'In at the lip'
    $('secondTitle').textContent=i?'Landed':'To the trunk'
    $('audio').disabled=false
    $('videoError').hidden=true
    movie=true
    film.onloadedmetadata=snap
    film.onerror=unavailable
    film.src='../'+rig.name+'-mix.mp4'
    $('open').href=film.src
    $('measurements').href=rig.name+'.json'
    $('record').textContent='24 Hz   /   '+rig.action
    const marks=moments[i].map(([frame,title])=>{
        const el=document.createElement('button'),label=document.createElement('span')
        label.textContent=(frame/24).toFixed(1)
        el.append(label,title)
        el.onclick=()=>seek(frame)
        return el
    })
    $('events').replaceChildren(...marks)
    readings=chart()
    configure()
    update()
    note('Opening the measured motion…')
    $('metre').hidden=true
    const key=rig.name
    try{
       if(!player)player=motionStage(stage)
       const data=await load(rig)
       if(rig.name!==key)return
       values=data
       note('')
       draw()
    }catch(e){
       if(rig.name===key){values=null;note(e.message);console.error(e)}
    }
}
function setView(newPose){
    Object.assign(pose,newPose)
    configure();draw();link()
}
$('actions').onclick=e=>{const n=e.target.dataset.n;if(n!==undefined&&+n!==index)select(+n)}
$('views').onclick=e=>{
   const k=e.target.dataset.n
   if(k===undefined)return
   mode=+k;configure();readings=chart();draw();paintTrack();link()
}
$('net').onclick=()=>setView({mesh:!pose.mesh})
$('follow').onclick=()=>setView({follow:!pose.follow})
$('through').onclick=()=>setView({through:true})
$('visible').onclick=()=>setView({through:false})
$('side').onclick=()=>setView({yaw:0,pitch:0})
$('over').onclick=()=>setView({yaw:.038,pitch:1.41})
$('reset').onclick=()=>setView(defaults())
$('play').onclick=play
$('audio').onclick=()=>{
   muted=!muted;film.muted=muted
   $('audio').textContent=muted?'Sound off':'Sound on'
   active('audio',!muted)
}
$('flip').onclick=()=>{
   const state=$('upper').classList.toggle('flipped')
   active('flip',state)
   $('flip').textContent=state?'Larger stage':'Larger film'
   draw()
}
$('rate').onchange=()=>{
    if(playing)epoch=performance.now()-number/(.024*Number($('rate').value))
    film.playbackRate=Number($('rate').value)
}
$('back').onclick=()=>seek(number-1)
$('next').onclick=()=>seek(number+1)
timer.oninput=()=>seek(+timer.value)
const drag=new Map()
function span(){
   const [a,b]=drag.values()
   return Math.max(1,Math.hypot(a[0]-b[0],a[1]-b[1]))
}
function zoom(factor){pose.size=clamp(pose.size*factor,38,192);draw()}
stage.onpointerdown=e=>{
   stage.setPointerCapture(e.pointerId)
   drag.set(e.pointerId,[e.clientX,e.clientY])
}
stage.onpointermove=e=>{
   const p=drag.get(e.pointerId)
   if(!p)return
   const two=drag.size===2,first=two?span():0
   drag.set(e.pointerId,[e.clientX,e.clientY])
   if(two){zoom(first/span());return}
   pose.yaw=(pose.yaw-.008*(e.clientX-p[0]))%(Math.PI*2)
   pose.pitch=clamp(pose.pitch+.008*(e.clientY-p[1]),-1.46,1.46)
   draw()
}
stage.onlostpointercapture=e=>{drag.delete(e.pointerId);link()}
stage.addEventListener('wheel',e=>{e.preventDefault();zoom(Math.exp(e.deltaY*.001));link()},{passive:false})
stage.ondblclick=()=>setView(defaults())
stage.onkeydown=e=>{
   const inc={ArrowLeft:[.085,0],ArrowRight:[-.085,0],ArrowUp:[0,.085],ArrowDown:[0,-.085]}[e.key]
   if(!inc)return
   e.preventDefault()
   setView({yaw:(pose.yaw+inc[0])%(2*Math.PI),pitch:clamp(pose.pitch+inc[1],-1.46,1.46)})
}
function onCurve(e){const b=graph.getBoundingClientRect();seek(312*(e.clientX-b.left-54)/(b.width-82))}
graph.onpointerdown=e=>{graph.setPointerCapture(e.pointerId);onCurve(e)}
graph.onpointermove=e=>{if(graph.hasPointerCapture(e.pointerId))onCurve(e)}
graph.onkeydown=e=>{
   if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();seek(number+(e.key==='ArrowRight'?1:-1))}
}
new ResizeObserver(()=>{draw();paintTrack()}).observe(stage)
window.addEventListener('resize',paintTrack)
window.addEventListener('pagehide',hold)
document.querySelector('footer a[href="#top"]').onclick=e=>{e.preventDefault();$('top').scrollIntoView()}
$('position').onclick=e=>{e.preventDefault();seek(number)}
stage.addEventListener('webglcontextlost',e=>{e.preventDefault();player=null;note('The motion display paused. Waiting for the graphics context.')})
stage.addEventListener('webglcontextrestored',()=>{player=motionStage(stage);note('');draw()})
select(index)
})()
