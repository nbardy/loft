'use strict'
;(()=>{
const {w,h,side,series}=window.knife
const $=id=>document.getElementById(id)
const {abs,min,max,floor,ceil,round,hypot}=Math
const clamp=(x,a,b)=>max(a,min(x,b))
const two=x=>String(x).padStart(2,'0')
const sign=m=>(m<0?'−':'+')+abs(m).toFixed(2)+' m'
const size=series.length
const maxArea=max(...series.map(s=>s.area))
let desired=24,current=-1,marks=[],snap=null,request=0,timer,playing=false,direction=1
const cache=new Map(),field=new Uint8Array(w*h),byRow=[]
const overlay=$('paint')
overlay.width=w;overlay.height=h
const ctx=overlay.getContext('2d')
function active(id){return $(id).getAttribute('aria-pressed')==='true'}
function set(id,state){$(id).setAttribute('aria-pressed',String(state))}
function state(){
 const q=new URLSearchParams()
 q.set('cut',current+1)
 for(const id of ['tooth','isolate'])if(active(id))q.set(id,'1')
 if(marks.length)q.set('p',marks.flat().join(','))
 const hash='#'+q.toString()
 $('copy').href=hash
 if(location.hash!==hash)history.replaceState(null,'',hash)
}
function unpack(record){
 const bytes=atob(record.runs)
 const get=k=>bytes.charCodeAt(k)+256*bytes.charCodeAt(k+1)
 field.fill(0)
 byRow.length=0
 for(let i=0;i<bytes.length;i+=6){
    const y=get(i)&32767,start=get(i+2),end=get(i+4),code=get(i)&32768?2:1
    field.fill(code,y*w+start,y*w+end)
    if(code===1){
       const q=byRow[y]
       if(!q)byRow[y]=[start,end-1]
       else q[1]=end-1
    }
 }
}
function span(){
 let best=null
 byRow.forEach(([a,b],y)=>{
    if(!best||b-a>best[1][0]-best[0][0])best=[[a,y],[b,y]]
 })
 return best
}
function point(x,y){return x>=0&&x<w&&y>=0&&y<h&&field[y*w+x]===1}
function closest(px,py,r){
 let pair=null,score=r*r+1
 for(let y=max(0,py-r);y<=min(h-1,py+r);y++){
    const dy=(y-py)**2
    if(dy>score)continue
    for(let x=max(0,px-r);x<=min(w-1,px+r);x++){
       const value=(x-px)**2+dy
       if(value<score&&point(x,y)){pair=[x,y];score=value}
    }
 }
 return pair
}
function areaGraph(){
 const canvas=$('graph'),n=series.length
 canvas.width=10*n;canvas.height=154
 const c=canvas.getContext('2d')
 for(let i=0;i<n;i++){
    const height=2+136*series[i].area/maxArea
    c.fillStyle=i===current?'#a9472b':i<current?'#274452':'#8a9a90'
    c.fillRect(i*10,146-height,8,height)
 }
 c.fillStyle='#a9472b'
 c.fillRect(10*current,0,5,154)
}
function note(text){
 $('prompt').textContent=text
}
function normalNote(){
 if(!series[current].plane)return 'There is no measurable cut here. Move inward to reach the lip.'
 if(marks.length===1)return 'Place the other point on the red tissue. The line may cross an opening.'
 if(marks.length===2)return 'Straight distance in this plane. Tap again to start a new measurement.'
 return 'Mark two points on the red cut to measure the straight distance between them.'
}
function ink(){
 const s=series[current]
 ctx.clearRect(0,0,w,h)
 if(active('isolate')||active('tooth')){
   const image=ctx.createImageData(w,h)
   const paper=active('isolate'),ivory=active('tooth')
   for(let j=0;j<field.length;j++){
      if(ivory&&field[j]===2){
         image.data[j*4]=255;image.data[j*4+1]=190;image.data[j*4+2]=51;image.data[j*4+3]=240
      }else if(paper&&field[j]!==1){
         image.data[j*4]=235;image.data[j*4+1]=232;image.data[j*4+2]=211;image.data[j*4+3]=240
      }
   }
   ctx.putImageData(image,0,0)
 }
 draw(marks)
 $('measure').textContent=marks.length<2?'—':(s.pitch*hypot(marks[0][0]-marks[1][0],marks[0][1]-marks[1][1])).toFixed(2)+' m'
 $('reset').disabled=!marks.length
 note(normalNote())
 state()
}
function draw(points){
 if(!points.length)return
 // Keep both crosshairs visible on the light margin and the dark fold.
 if(points.length===2){
    ctx.beginPath()
    ctx.moveTo(points[0][0]+.5,points[0][1]+.5)
    ctx.lineTo(points[1][0]+.5,points[1][1]+.5)
    ctx.strokeStyle='#222b30';ctx.lineWidth=7;ctx.stroke()
    ctx.strokeStyle='#ffedab';ctx.lineWidth=3;ctx.stroke()
 }
 for(const [a,b] of points){
    const x=a+.5,y=b+.5
    ctx.beginPath();ctx.arc(x,y,13,0,2*Math.PI)
    ctx.moveTo(x-21,y);ctx.lineTo(x+21,y)
    ctx.moveTo(x,y-21);ctx.lineTo(x,y+21)
    ctx.strokeStyle='#202e32';ctx.lineWidth=6;ctx.stroke()
    ctx.strokeStyle='#fff0bc';ctx.lineWidth=3;ctx.stroke()
    ctx.fillStyle='#791b12';ctx.fillRect(x-2,y-2,4,4)
 }
}
const stops=[[0,'Whole'],[15,'Hook'],[24,'Tongues'],[45,'Throat']]
for(const [i,label] of stops){
 const b=document.createElement('button');b.textContent=label;b.dataset.index=i;b.title='Section '+(i+1)+', '+sign(series[i].z)
 b.onclick=()=>seek(i)
 $('stops').append(b)
}
function caption(s,i){
 if(s.area<.1)return 'At the front of the head the near lip hides the lower half of the throat. The teeth appear on the far side in a single low wave.'
 if(i<19)return 'A section through the hook. The tissue rolls over a thick edge before it turns in toward the crowns.'
 if(i<23)return 'The knife reaches the tip of the long tongue. The pale band of enamel still runs unbroken behind it.'
 if(i<30)return 'Three cuts at three heights. The long tongue rises on the left. The short valve holds the right edge while the hook cups the floor of the opening.'
 if(i<38)return 'Follow the narrow gaps in the red. The lower valve is joining the others at its two hinges.'
 if(i<45)return 'The walls close around the same hollow. The nearer teeth have gone. The crowns on the far wall are still visible.'
 if(s.blue>20)return 'Only a stretch of the last row catches the light. The shoulder thickens below the floor of the opening.'
 return 'The last of the plates has passed out of sight. The remaining triangular passage follows the turn of the neck.'
}
function file(i){
 const s=series[i]
 if(cache.has(i))return cache.get(i)
 const img=new Image()
 img.src=s.source
 const task=img.decode().then(()=>img,()=>{cache.delete(i);return null})
 cache.set(i,task)
 return task
}
function play(on){
 clearTimeout(timer)
 playing=on
 set('play',on)
 $('play').textContent=on?'Pause':'Play'
 if(!on)return
 if(desired>=size-1)direction=-1
 else if(desired<=0)direction=1
 else direction=1
 step()
}
function step(){
 if(playing&&desired===current){
    // Pause at the two limits and turn back. A delayed read cannot
    // make the engraving run ahead of its scale or its overlay.
    if((direction===1&&current===size-1)||(direction===-1&&current===0)){
       direction*=-1
       timer=setTimeout(()=>show(current+direction),1150)
    }else timer=setTimeout(()=>show(current+direction),260)
 }
}
function seek(i){play(false);show(i)}
async function show(i,pairs=[]){
 const ticket=++request
 desired=clamp(round(i),0,size-1)
 i=desired
 const s=series[i]
 $('plane').value=i+1
 $('plane').setAttribute('aria-valuetext','Section '+(i+1)+' of '+size+', '+sign(s.z))
 $('canvas').setAttribute('aria-busy','true')
 $('loading').textContent='Drawing…'
 const late=setTimeout(()=>{if(ticket===request)$('loading').hidden=false},170)
 const img=await file(i)
 clearTimeout(late)
 if(ticket!==request)return
 if(!img){
   play(false)
   $('loading').hidden=false
   $('loading').textContent='Could not open section '+(i+1)+'. Select another plane.'
   $('canvas').removeAttribute('aria-busy')
   return
 }
 current=i
 $('sheet').src=img.src
 $('sheet').alt='Section '+(i+1)+'. '+caption(s,i)
 $('loading').hidden=true
 $('canvas').removeAttribute('aria-busy')
 $('depth').textContent=sign(s.z)
 $('status').textContent=two(i+1)+' / '+size
 $('tab').textContent='Fig. '+two(i+1)
 $('section').style.left=100*(side.front-s.z)/side.width+'%'
 $('ruler').style.width=500/(w*s.pitch)+'%'
 $('scale').textContent=(1000*s.pitch).toFixed(1)+' mm / pixel'
 $('area').textContent=s.area.toFixed(1)+' m²'
 $('mask').textContent=!s.plane?'Before the first cut':s.edge?'Cut crosses the frame':'Cut fits inside the frame'
 $('explain').textContent=caption(s,i)
 $('back').href='trail.html#set='+s.source.split('/')[0]+'&frame='+(1+i%30)
 $('full').href=s.source
 $('proof').href=s.proof
 $('out').disabled=i===0
 $('into').disabled=i===size-1
 for(const button of $('stops').children)button.setAttribute('aria-pressed',String(+button.dataset.index===i))
 unpack(s)
 areaGraph()
 snap=span()
 $('span').disabled=!snap
 marks=pairs.filter(([a,b])=>Number.isInteger(a)&&Number.isInteger(b)&&point(a,b)).slice(0,2)
 ink()
 for(const k of cache.keys())if(abs(k-i)>3)cache.delete(k)
 for(const k of [i-1,i+1,i+2*direction])if(k>=0&&k<size)file(k)
 step()
}
$('canvas').addEventListener('click',e=>{
 if(current!==desired||current<0)return
 play(false)
 const rect=$('sheet').getBoundingClientRect()
 const a=floor((e.clientX-rect.left)*w/rect.width),b=floor((e.clientY-rect.top)*h/rect.height)
 const pick=closest(a,b,ceil(9*w/rect.width))
 if(!pick){
   if(field[b*w+a]===2)note('The pale enamel is behind the plane. Mark the red tissue instead.')
   else note('Only the red cut is in the measuring plane. Use Show width for an example.')
   return
 }
 if(marks.length===2)marks=[]
 marks.push(pick);ink()
})
$('plane').oninput=e=>seek(+e.target.value-1)
$('out').onclick=()=>seek(desired-1)
$('into').onclick=()=>seek(desired+1)
$('play').onclick=()=>play(!playing)
$('reset').onclick=()=>{play(false);marks=[];ink()}
$('span').onclick=()=>{if(!snap)return;play(false);marks=snap.slice();ink();note('Widest horizontal span between two visible points. Includes gaps.')}
for(const id of ['isolate','tooth'])$(id).onclick=()=>{
 if(current<0)return
 set(id,!active(id));ink()
}
$('copy').onclick=async e=>{
 e.preventDefault()
 play(false)
 try{
    await navigator.clipboard.writeText(location.href)
    $('copy').textContent='Copied'
 }catch{
    $('copy').textContent='Use address bar'
 }
 setTimeout(()=>{$('copy').textContent='Copy view'},2100)
}
document.addEventListener('keydown',e=>{
 if(e.metaKey||e.ctrlKey||e.altKey)return
 if(e.key==='Escape'){play(false);if(current>=0){marks=[];ink()}return}
 if(e.target===$('plane'))return
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
   e.preventDefault()
   seek(desired+(e.key==='ArrowLeft'?-1:1))
 }
 if(e.key===' '&&!e.target.closest('button,a')&&!$('play').matches('[hidden]')){
    e.preventDefault();play(!playing)
 }
})
document.addEventListener('visibilitychange',()=>{if(document.hidden)play(false)})
function restore(){
 const q=new URLSearchParams(location.hash.slice(1))
 const arg=Number(q.get('cut'))
 const i=Number.isInteger(arg)&&arg>0&&arg<=size?arg-1:24
 if(current>=0&&!q.has('cut'))return
 play(false)
 for(const id of ['isolate','tooth'])set(id,q.get(id)==='1')
 const positions=(q.get('p')||'').split(',').map(Number)
 const pairs=[]
 for(let j=0;j<=2&&j+1<positions.length;j+=2)pairs.push(positions.slice(j,j+2))
 show(i,pairs)
}
window.addEventListener('hashchange',restore)
restore()
})()
