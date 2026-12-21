// The two controls use the same material grid. Exact float positions are
// kept in the file so the sign of a narrow fold survives the round trip.
;(()=>{
'use strict'
const {frames,chip,xyz}=window.BiteSurface
const {PI,cos,sin,atan2,max,min,hypot,round,floor,abs}=Math
const {w,h,x:ox,y:oy}=chip,n=w*h
const bytes=Uint8Array.from(atob(xyz),c=>c.charCodeAt(0))
const pos=new Float32Array(bytes.buffer)
if(pos.length!==frames.length*4*n*3)throw Error('Incomplete surface samples')
const $=id=>document.getElementById(id)
const paint=['#ff965f','#91cadd'],paper='#f7e7cd',quiet='#cdb8a4'
const border='#584738',ids=['old','now']
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]]
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const cross=([a,b,c],[d,e,f])=>[b*f-c*e,c*d-a*f,a*e-b*d]
const normal=(a,b,c)=>cross(sub(b,a),sub(c,a))
const unit=a=>a.map(v=>v/hypot(...a))
const limit=(v,a,b)=>max(a,min(v,b))
const fmt=v=>String(+v.toFixed(3))
const xcell=i=>i%w+ox,ycell=i=>floor(i/w)+oy
const nearest=f=>frames.reduce((i,v,j)=>abs(f-v.frame)<abs(f-frames[i].frame)?j:i,0)
const tris=[]
for(let y=0;y<h-1;y++)for(let x=0;x<w-1;x++){
   const i=x+y*w
   tris.push([i,i+1,i+w],[i+w+1,i+w,i+1])
}
const faceIndex=(x,y,sign)=>tris.findIndex(([i,j])=>xcell(i)===x&&ycell(i)===y&&Math.sign(j-i)===sign)
const firstFace=faceIndex(141,433,-1)
const choose=(a,b,d)=>a.includes(b)?b:d
const start=new URLSearchParams(location.hash.slice(1))
let time=nearest(Number(start.get('frame'))||178.25)
let face=firstFace,view=choose(['face','map','mesh'],start.get('view'),'face')
let line=choose(['angle','all'],start.get('line'),'angle')
const asked=faceIndex(...(start.get('cell')||'').split(',').map(Number))
if(asked>=0)face=asked
const turn={yaw:-.73,elev:.83,scale:1}
for(const [key,a,b] of [['yaw',-PI,PI],['elev',-1.54,1.54],['scale',.42,12]]){
  if(start.has(key)&&Number.isFinite(Number(start.get(key))))turn[key]=limit(Number(start.get(key)),a,b)
}
let raf=0,animating=false,series,angleCache
let dirty=false
const patch=(f,l,k)=>{
   const begin=3*n*(4*f+2*l+k)
   return Array.from({length:n},(_,i)=>{
      const p=begin+3*i
      return [pos[p],pos[p+1],pos[p+2]]
   })
}
function at(f,l,k,i){
   const p=3*(n*(4*f+2*l+k)+i)
   return [pos[p],pos[p+1],pos[p+2]]
}
function surface(f,l,t){
   const a=normal(...t.map(i=>at(f,l,0,i))),b=normal(...t.map(i=>at(f,l,1,i)))
   const angle=atan2(hypot(...cross(a,b)),dot(a,b))
   return {angle:angle*180/PI,ratio:dot(a,b)/dot(a,a),area:.5*hypot(...b)}
}
function values(){
   if(angleCache===face)return series
   angleCache=face
   series=frames.map((_,i)=>[0,1].map(k=>surface(i,k,tris[face])))
   return series
}
function stage(id){
   const el=$(id),r=el.getBoundingClientRect(),d=min(devicePixelRatio||1,2)
   const W=r.width,H=r.height
   if(el.width!==round(W*d)||el.height!==round(H*d)){
      el.width=round(W*d);el.height=round(H*d)
   }
   const c=el.getContext('2d')
   c.setTransform(d,0,0,d,0,0)
   c.clearRect(0,0,W,H)
   c.lineJoin='round';c.lineCap='round'
   c.font='12px "Avenir Next", Arial, sans-serif'
   c.textBaseline='middle'
   return {c,W,H}
}
function path(c,p,color,width=1,fill='',close=false){
   c.beginPath()
   c.moveTo(...p[0])
   for(let i=1;i<p.length;i++)c.lineTo(...p[i])
   if(close)c.closePath()
   if(fill){c.fillStyle=fill;c.fill()}
   if(color){c.strokeStyle=color;c.lineWidth=width;c.stroke()}
}
function text(c,s,x,y,color=quiet,align='left'){
   c.fillStyle=color;c.textAlign=align;c.fillText(s,x,y)
}
function disc(c,x,y,r,color){
   c.fillStyle=color;c.beginPath();c.arc(x,y,r,0,2*PI);c.fill()
}
function arc(c,x,y,r,a,b,color,width){
   c.strokeStyle=color;c.lineWidth=width;c.beginPath()
   c.arc(x,y,r,a,b);c.stroke()
}
function panel({c,W,H},k){
   const {angle}=values()[time][k],a=angle*PI/180
   const r=min(W*.413,H*.4),cx=W*.48,cy=H*.5
   const main=paint[k]
   const p=(v,d)=>[cx+r*d*sin(v),cy-r*d*cos(v)]
   // The two normals span a plane. In this plane the start face is
   // horizontal, and the signed normal angle is the visible rotation.
   const slab=(v,color,weight)=>{
      const u=p(v-PI/2,.94),b=p(v+PI/2,.94)
      path(c,[u,b],color,weight)
      const tip=p(v,.88)
      path(c,[[cx,cy],tip],color,2)
      path(c,[p(v-.07,.74),tip,p(v+.07,.74)],color,1,color,true)
   }
   for(let i=1;i<=3;i++)arc(c,cx,cy,r*i/3,-PI/2,PI/2,border,.75)
   for(let i=0;i<=36;i++){
      const q=i*PI/36
      path(c,[p(q,1),p(q,i%6===0?1.105:1.04)],i%6===0?quiet:border,i%6===0?1.25:1)
   }
   c.beginPath();c.moveTo(cx,cy);c.arc(cx,cy,r*.72,-PI/2,a-PI/2);c.closePath()
   c.fillStyle=main+'24';c.fill()
   c.setLineDash([5,4])
   path(c,[p(0,.95),[cx,cy],p(PI,.92)],'#887666',1)
   c.setLineDash([])
   slab(0,paper,2)
   arc(c,cx,cy,r*.715,-PI/2,a-PI/2,main,1.6)
   slab(a,main,4.2)
   disc(c,cx,cy,4,paper)
   if(W>206){
      text(c,'0°',cx-8,cy-r*1.04,quiet,'right')
      text(c,'90°',cx+r*1.13,cy-11,quiet,'center')
      if(H>212)text(c,'180°',cx-8,cy+r*1.045,quiet,'right')
   }
   if(W>278){
      text(c,'Held',max(2,cx-r*.9),cy-15,paper)
      text(c,angle>90?'Past 90°':'Under 90°',10,H-9,main)
   }
}
function mesh({c,W,H},k){
   const sample=patch(time,k,1)
   const base=patch(time,k,0)
   const mid=sample[tris[face][0]]
   const {yaw,elev,scale}=turn
   const l=[sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev)]
   const right=[cos(yaw),0,-sin(yaw)],up=cross(l,right)
   const v=min(W/15.5,H/9.5)*scale
   const project=p=>{
      const d=sub(p,mid)
      return [W/2+v*dot(d,right),H/2-v*dot(d,up)]
   }
   const xy=sample.map(project)
   const z=sample.map(p=>dot(sub(p,mid),l))
   const order=tris.map(([a,b,d],i)=>[i,z[a]+z[b]+z[d]]).sort((a,b)=>a[1]-b[1])
   const light=unit([-.34,.7,.48])
   for(const [j] of order){
     const t=tris[j],p=t.map(i=>xy[i])
     if(p.every(([x])=>x<0)||p.every(([x])=>x>W)||p.every(([,y])=>y<0)||p.every(([,y])=>y>H))continue
     const N=normal(...t.map(i=>sample[i])),N0=normal(...t.map(i=>base[i]))
     const d=abs(dot(light,unit(N))),strain=dot(N0,N)/dot(N0,N0)
     const value=round(16+42*d+13*limit(strain,0,1))
     const color=strain<=0?'#ff5535':'hsl('+(k?193:24)+' '+(k?32:47)+'% '+value+'%)'
     path(c,p,'#271c1888',.55,color,true)
   }
   const t=tris[face]
   c.setLineDash([4,3])
   path(c,t.map(i=>project(base[i])),paper,1.5,'',true)
   c.setLineDash([])
   path(c,t.map(i=>xy[i]),paper,2,'#ff9056',true)
   const x=xy[t[0]]
   arc(c,...x,10,0,2*PI,paper,1.25)
   const metres=v>85?.5:1
   path(c,[[12,H-15],[12+v*metres,H-15]],paper,2)
   text(c,metres+' m',12,H-30,paper)
}
function mapBox(W,H){
   const s=min(W/(w-1),H/(h-1))
   return {x:(W-s*(w-1))/2,y:(H-s*(h-1))/2,s}
}
function tile({c,W,H},k){
   const d=mapBox(W,H)
   const screen=i=>[d.x+i%w*d.s,d.y+floor(i/w)*d.s]
   const values=patch(time,k,1),held=patch(time,k,0)
   for(let j=0;j<tris.length;j++){
      const t=tris[j],a=normal(...t.map(i=>held[i])),b=normal(...t.map(i=>values[i]))
      const angle=atan2(hypot(...cross(a,b)),dot(a,b))*180/PI
      const hue=38-24*min(1,angle/75),brightness=20+min(45,angle*.82)
      const color=angle>90?'#93ebff':'hsl('+hue+' '+min(78,25+angle)+'% '+brightness+'%)'
      path(c,t.map(screen),color,.63,color,true)
   }
   const P=tris[face].map(screen)
   path(c,P,paper,1.5,'',true)
   arc(c,(P[0][0]+P[1][0]+P[2][0])/3,(P[0][1]+P[1][1]+P[2][1])/3,max(6,d.s*.86),0,2*PI,paper,1)
}
const draw={face:panel,mesh,map:tile}
function graph(){
   const {W,H,c}=stage('graph')
   const a=35,b=W-12,top=17,bottom=H-27
   const rows=values()
   const chart=(f,k)=>line==='all'?frames[f][ids[k]].least:rows[f][k].angle
   const low=line==='all'?-.5:0
   const high=line==='all'?1:max(120,30*Math.ceil(max(...rows.flatMap(r=>r.map(v=>v.angle)))/30))
   const x=frame=>a+(b-a)*(frame-172)/48
   const y=j=>bottom-(j-low)/(high-low)*(bottom-top)
   c.fillStyle='#35271e';c.fillRect(x(176.5),top,x(180.25)-x(176.5),bottom-top)
   for(const q of (line==='all'?[-.5,0,.5,1]:[0,45,90,high])){
      const highlight=line==='all'?q===0:q===90
      path(c,[[a,y(q)],[b,y(q)]],highlight?'#a88f76':border,highlight?1.25:.6)
      text(c,q+(line==='angle'?'°':''),a-6,y(q),quiet,'right')
   }
   for(let i=172;i<=220;i+=W<530?12:6)text(c,i,x(i),H-10,quiet,'center')
   path(c,[[x(frames[time].frame),top-5],[x(frames[time].frame),bottom]],paper)
   for(const k of [0,1]){
      const p=frames.map(({frame},i)=>[x(frame),y(chart(i,k))])
      path(c,p,paint[k],1.7)
      for(const q of p)disc(c,...q,W>520?1.8:1.2,paint[k])
      disc(c,...p[time],5,paint[k]);disc(c,...p[time],2,paper)
   }
}
function address(){
   const [i,j]=tris[face]
   const q=new URLSearchParams({frame:fmt(frames[time].frame),view})
   if(line==='all')q.set('line','all')
   if(face!==firstFace)q.set('cell',[xcell(i),ycell(i),Math.sign(j-i)].join(','))
   if(view==='mesh')for(const [key,v] of Object.entries(turn))q.set(key,fmt(v))
   const hash='#'+q.toString()
   if(hash!==location.hash)history.replaceState(null,'',hash)
   $('permalink').href=hash
}
function show(){
   document.body.dataset.mode=view
   const frame=frames[time].frame
   const [i,j]=tris[face]
   const t=values()[time]
   $('slide').value=time
   $('slide').setAttribute('aria-valuetext','Frame '+frame)
   $('clock').textContent='Frame '+fmt(frame)+'   /   '+(frame/24).toFixed(4)+' s'
   $('where').textContent='Column '+xcell(i)+'   /   Row '+ycell(i)+'   /   Triangle '+(i<j?'A':'B')
   $('orbit').style.display=view==='mesh'?'flex':'none'
   $('prev').disabled=time===0
   $('next').disabled=time===frames.length-1
   for(const el of document.querySelectorAll('[data-view]'))el.setAttribute('aria-pressed',el.dataset.view===view)
   for(const el of document.querySelectorAll('[data-line]'))el.setAttribute('aria-pressed',el.dataset.line===line)
   for(const [k,name] of ids.entries()){
     const v=t[k]
     $(k?'soft':'hard').textContent=v.angle.toFixed(1)+'°'
     $(name+'Ratio').textContent=(v.ratio*100).toFixed(1)+'% projected'
     $(name+'Area').textContent=(v.area*1e4).toFixed(1)+' cm²'
     draw[view](stage(name),k)
   }
   $('traceTitle').textContent=line==='angle'?'The angle of this face':'Least projected area  /  held area'
   $('help').textContent={
     face:'The lines show the two faces edge-on. Arrows point out from the skin. Watch the coloured arrow cross the horizontal.',
     mesh:'Drag either view to turn both. The white circle marks the chosen triangle. Its earlier position is dashed. Red marks a turn over 90°.',
     map:'Tap the same crease on either skin to compare it. Brighter orange shows a larger turn. Blue marks a turn over 90°. The rim is at the top.'
   }[view]
   graph()
   if(!animating)address()
}
function renderSoon(){
   if(dirty)return
   dirty=true
   requestAnimationFrame(()=>{dirty=false;show()})
}
function stop(){
   animating=false;cancelAnimationFrame(raf)
   $('play').textContent='Play';$('play').setAttribute('aria-pressed','false')
}
function setFrame(i){
   stop();time=limit(i,0,frames.length-1);show()
}
$('slide').oninput=()=>setFrame(+$('slide').value)
$('prev').onclick=()=>setFrame(time-1)
$('next').onclick=()=>setFrame(time+1)
$('first').onclick=()=>{face=faceIndex(140,431,-1);setFrame(nearest(177.75))}
$('second').onclick=()=>{face=firstFace;setFrame(nearest(178.25))}
$('reset').onclick=()=>{face=firstFace;view='face';line='angle';setFrame(nearest(178.25))}
$('pick').onclick=()=>{
   let angle=-1
   for(const [j,p] of tris.entries()){
      const a=surface(time,0,p).angle
      if(a>angle){face=j;angle=a}
   }
   setFrame(time)
}
$('play').onclick=()=>{
   if(animating){stop();show();return}
   if(time===frames.length-1)time=0
   const origin=performance.now(),base=frames[time].frame
   animating=true;$('play').textContent='Pause';$('play').setAttribute('aria-pressed','true')
   function next(ms){
      const i=nearest(base+(.003*(ms-origin)))
      if(i!==time){time=i;show()}
      if(i===frames.length-1){stop();show()}
      else raf=requestAnimationFrame(next)
   }
   show();raf=requestAnimationFrame(next)
}
for(const el of document.querySelectorAll('[data-view]'))el.onclick=()=>{view=el.dataset.view;setFrame(time)}
for(const el of document.querySelectorAll('[data-line]'))el.onclick=()=>{line=el.dataset.line;setFrame(time)}
function zoom(s){turn.scale=limit(turn.scale*s,.42,12);show()}
$('in').onclick=()=>zoom(1.7)
$('out').onclick=()=>zoom(1/1.7)
$('home').onclick=()=>{Object.assign(turn,{yaw:-.73,elev:.83,scale:1});show()}
function plot(e){
   const r=$('graph').getBoundingClientRect()
   setFrame(nearest(172+48*(e.clientX-r.left-35)/(r.width-47)))
}
$('graph').onpointerdown=e=>{$('graph').setPointerCapture(e.pointerId);plot(e)}
$('graph').onpointermove=e=>{if($('graph').hasPointerCapture(e.pointerId))plot(e)}
for(const id of ids){
  const el=$(id)
  let drag
  el.onpointerdown=e=>{
     if(view==='face')return
     stop()
     if(view==='map'){
        const r=el.getBoundingClientRect(),g=mapBox(r.width,r.height)
        const x=(e.clientX-r.left-g.x)/g.s,y=(e.clientY-r.top-g.y)/g.s
        if(x<0||y<0||x>=w-1||y>=h-1)return
        const ix=floor(x),iy=floor(y)
        face=2*(ix+(w-1)*iy)+Number(x-ix+y-iy>1)
        show();return
     }
     drag={x:e.clientX,y:e.clientY,...turn}
     el.setPointerCapture(e.pointerId)
  }
  el.onpointermove=e=>{
    if(!el.hasPointerCapture(e.pointerId)||!drag)return
    const theta=drag.yaw+(e.clientX-drag.x)*.012
    turn.yaw=atan2(sin(theta),cos(theta))
    turn.elev=limit(drag.elev+(e.clientY-drag.y)*.012,-1.54,1.54)
    renderSoon()
  }
  el.onwheel=e=>{
     if(view!=='mesh')return
     e.preventDefault();zoom(Math.exp(-.002*e.deltaY))
  }
}
$('save').onclick=()=>{
   const a=document.createElement('a'),t=values(),[i,j]=tris[face]
   const csv=['frame,seconds,column,row,triangle,hard_angle_deg,soft_angle_deg,hard_projected_ratio,soft_projected_ratio,hard_cm2,soft_cm2,hard_least_ratio,soft_least_ratio']
   for(const [k,{frame,old,now}] of frames.entries()){
       const [x,y]=t[k]
       csv.push([frame,frame/24,xcell(i),ycell(i),j>i?'A':'B',x.angle,y.angle,x.ratio,y.ratio,x.area*1e4,y.area*1e4,old.least,now.least].join(','))
   }
   a.href=URL.createObjectURL(new Blob([csv.join('\n')+'\n'],{type:'text/csv'}))
   a.download='Salt-Maw-fold-'+xcell(i)+'-'+ycell(i)+'.csv'
   a.click();setTimeout(()=>URL.revokeObjectURL(a.href),10000)
}
window.addEventListener('keydown',e=>{
   if(e.target.tagName==='INPUT'||e.ctrlKey||e.altKey||e.metaKey)return
   if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();setFrame(time+(e.key==='ArrowRight'?1:-1))}
})
window.addEventListener('resize',renderSoon)
document.addEventListener('visibilitychange',()=>{if(document.hidden){stop();address()}})
const minima=ids.map(k=>frames.reduce((a,b)=>a[k].least<b[k].least?a:b))
$('summary').textContent='The lowest reading moved from '+(100*minima[0].old.least).toFixed(1)+'% to +'+(100*minima[1].now.least).toFixed(1)+'%. The tightest turn with the new stop is at frame '+minima[1].frame+'.'
show()
})()
