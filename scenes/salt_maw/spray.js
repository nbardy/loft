'use strict'
async function openSpray(lenses){
 const $=id=>document.getElementById(id)
 try{
   const {settings,packed}=window.sprayTake
   const arrays={}
   const types={Float32Array,Int16Array,Uint8Array,Uint32Array}
   for(const [key,[name,count,s]] of Object.entries(packed)){
      const bytes=atob(s),a=new Uint8Array(bytes.length)
      for(let i=0;i<bytes.length;i++)a[i]=bytes.charCodeAt(i)
      const plain=new Blob([a]).stream().pipeThrough(new DecompressionStream('deflate'))
      const body=new types[name](await new Response(plain).arrayBuffer())
      if(body.length!==count)throw Error('Short '+key+' column')
      arrays[key]=body;delete packed[key]
   }
   drawing(flightField(settings,arrays),settings,arrays,lenses)
   $('loading').hidden=true
   document.querySelector('main').hidden=false
 }catch(e){
   $('loading').textContent='Could not open the flight records. '+e.message
   throw e
 }
}
function drawing(f,settings,data,lenses){
 const {sqrt,min,max,floor,ceil,round,abs,hypot,sin,cos,PI}=Math
 const $=id=>document.getElementById(id)
 const fix=(n,a,b)=>max(a,min(b,n))
 const smooth=t=>{const s=fix(t,0,1);return s*s*(3-2*s)}
 const sep=new Intl.NumberFormat('en-US')
 const num=n=>sep.format(n)
 const q=new URLSearchParams(location.hash.slice(1))
 const aerial=['First sheet','Loose grain','Off the skin','Far bank']
 const palette=[[247,180,96],[249,97,57],[107,222,241],[251,146,96]]
 const locationName=['On the bank','On the skin','In flight','Returned to the bank']
 const cells=[...$('counts').children],keys=[...$('layers').children],bar=[...$('measure').children]
 const {examples,rings}=settings
 const group=i=>i>=2*f.count?3:f.type(i)-4
 const start=Number($('time').min),end=Number($('time').max)
 let id=fix(floor(Number(q.get('packet'))||examples[4][0]+1)-1,0,f.n-1)
 let t=fix(Number(q.get('t'))||(group(id)===3?8.924:2.25),start,end)
 let wide=q.get('wide')==='1',free=q.get('free')!=='0'
 const rotation=$('rotate')
 rotation.value=[...rotation.options].some(o=>o.value===q.get('view'))?q.get('view'):'0'
 const canvas=$('map'),c=canvas.getContext('2d',{alpha:false})
 const W=canvas.width,H=canvas.height
 const ground=new Uint8ClampedArray(W*H*4),image=c.createImageData(W,H)
 const spread=new Float32Array(f.n*2),active=new Uint32Array(f.n)
 let amount=0,seed=685299
 for(let i=0;i<W*H;i++){
   seed=(Math.imul(seed,1664525)+1013904223)>>>0
   const u=i%W/W-.5,v=floor(i/W)/H-.44
   const light=1-.7*u*u-v*v,grain=5*((seed>>>24)/255-.5)
   ground[4*i]=14*light+grain;ground[4*i+1]=23*light+grain
   ground[4*i+2]=30*light+grain;ground[4*i+3]=255
 }
 const path=[],ghost=[],scratch=new Float64Array(3)
 let middle,top,hit,displaced=false,historyTimer,raf=0,playing=false,stopAt=end
 function makePath(){
   path.length=0;ghost.length=0
   const a=f.time(id),b=f.last(id),steps=ceil((b-a)*240)
   const k=f.first(id)
   const dates=new Set([a,b])
   for(let j=1;j<steps;j++)dates.add(a+(b-a)*j/steps)
   for(let j=ceil(a*24);j/24<b;j++)dates.add(j/24)
   if(k>=a&&k<=b)dates.add(k)
   top=-Infinity;displaced=false;hit=null
   for(const date of [...dates].sort((a,b)=>a-b)){
      const p=f.at(id,date,[0,0,0]),q=f.at(id,date,[0,0,0],false)
      path.push([date,...p]);ghost.push([date,...q])
      if(date===k)hit=p
      if(hypot(p[0]-q[0],p[1]-q[1],p[2]-q[2])>.025)displaced=true
      if(p[1]>top){top=p[1];middle=date}
   }
   if(hit)middle=k
   $('address').value=id+1
   $('id').textContent='Packet '+num(id+1)
   $('report').textContent=''
   $('turn').querySelector('strong').textContent=hit?'Impact':'Highest'
   for(const [key,d] of [['begin',a],['turn',middle],['end',b]]){
       $(key).querySelector('span').textContent=d.toFixed(3)+' s'
       $(key).onclick=()=>seek(d)
   }
 }
 let hor,vert,left,scale,sky,above
 const xz=(x,z)=>x*hor+z*vert
 const X=(x,z)=>(xz(x,z)-left)*scale
 const Y=(y,z)=>(sky-(above?-z:y))*scale
 function camera(){
   const angle=rotation.value
   above=angle==='top'
   const yaw=above?0:Number(angle)*PI/180
   hor=cos(yaw);vert=sin(yaw)
   const mix=smooth((t-5.81)/.79)
   const width=wide?132:above?88:75-7*mix
   left=xz(wide?-16:-31*mix,mix)-.5*width
   sky=(above?-mix:14-5*mix)+.5*width*H/W
   scale=W/width
   image.data.set(ground);amount=0
   $('read').textContent=(t<6.2?'Breach':'Dive')+'   /   '+Math.round(width)+' m across'
   $('free').setAttribute('aria-pressed',free)
   $('wide').setAttribute('aria-pressed',wide)
 }
 const d=image.data
 function blend(k,p,s){
   d[k]+=(p[0]-d[k])*s;d[k+1]+=(p[1]-d[k+1])*s;d[k+2]+=(p[2]-d[k+2])*s
 }
 function point(p,which,i){
   const x=X(p[0],p[2]),y=Y(p[1],p[2])
   if(x<2||x>=W-2||y<2||y>=H-2)return
   active[amount++]=i;spread[2*i]=x;spread[2*i+1]=y
   const a=floor(x),b=floor(y),u=x-a,v=y-b,k=4*(b*W+a)
   const colour=palette[which],gain=which===2?.55:.94
   blend(k,colour,gain*(1-u)*(1-v));blend(k+4,colour,gain*u*(1-v))
   blend(k+4*W,colour,gain*(1-u)*v);blend(k+4*W+4,colour,gain*u*v)
   blend(k-4,colour,.13*gain);blend(k-4*W,colour,.13*gain)
   blend(k+4,colour,.17*gain);blend(k+4*W,colour,.17*gain)
 }
 function grid(){
   c.putImageData(image,0,0)
   c.beginPath()
   for(let i=ceil(left/10);(i*10-left)*scale<W;i++){
      const x=(10*i-left)*scale
      c.moveTo(x,0);c.lineTo(x,H)
   }
   for(let i=floor(sky/10);(sky-i*10)*scale<H;i--){
      const y=(sky-10*i)*scale
      c.moveTo(0,y);c.lineTo(W,y)
   }
   c.lineWidth=1;c.strokeStyle='#a4d0dc2c';c.stroke()
   if(!above){
      c.setLineDash([4,10]);c.beginPath();c.moveTo(0,sky*scale);c.lineTo(W,sky*scale)
      c.lineWidth=1.6;c.strokeStyle='#ffe6bf90';c.stroke();c.setLineDash([])
   }
   c.strokeStyle='#f4dead';c.fillStyle='#f4dead';c.lineWidth=2.3
   c.beginPath();c.moveTo(38,H-50);c.lineTo(38,H-36);c.lineTo(38+10*scale,H-36);c.lineTo(38+10*scale,H-50);c.stroke()
   c.font='500 26px Arial';c.textAlign='left';c.fillText('10 m',38,H-62)
   c.textAlign='right';c.font='26px ui-monospace, monospace'
   c.fillText(t.toFixed(3)+' s',W-32,H-33)
 }
 function body(){
   const {rows,sides,unit,stride}=rings
   const step=round(t*24)
   const pos=data.rings
   function knot(v){
      const k=step*stride+v*3,z=pos[k+2]/unit
      c.lineTo(X(pos[k]/unit,z),Y(pos[k+1]/unit,z))
   }
   c.lineWidth=1.4
   for(let i=0;i<rows;i++){
      c.beginPath()
      for(let j=0;j<sides;j++)knot(i*sides+j)
      c.closePath()
      c.strokeStyle=i===rows-1?'#d1f2f9ac':i%3===0?'#98c1cf73':'#79aabd4e'
      c.stroke()
   }
   c.strokeStyle='#88b4c74a';c.beginPath()
   for(let j=0;j<sides;j+=2){
      c.moveTo(X(pos[step*stride+3*j]/unit,pos[step*stride+3*j+2]/unit),
         Y(pos[step*stride+3*j+1]/unit,pos[step*stride+3*j+2]/unit))
      for(let i=1;i<rows;i++)knot(i*sides+j)
   }
   c.stroke()
   $('body').href='motion/movement.html#take=descent&frame='+step+'&plot=2'
 }
 function track(points,ink,width,dash=[]){
    c.strokeStyle=ink;c.lineWidth=width;c.setLineDash(dash);c.beginPath()
    for(const [,x,y,z] of points)c.lineTo(X(x,z),Y(y,z))
    c.stroke();c.setLineDash([])
 }
 function mark(x,y,z,r,ink){
    c.beginPath();c.arc(X(x,z),Y(y,z),r,0,PI*2)
    c.fillStyle=ink;c.strokeStyle='#0e1218';c.lineWidth=3;c.fill();c.stroke()
 }
 function paint(){
    camera()
    const {number,vol,types}=f.exposure(t,point)
    grid();body()
    const visible=wide||(group(id)===3?t>5.82:t<6.58)
    if(visible){
       if(free&&displaced)track(ghost,'#fc8292',4.4,[14,10])
       track(path,'#0e171cd1',8.5);track(path,'#fff7d7',3.9)
       mark(...path[0].slice(1),7,'#edb878');mark(...path.at(-1).slice(1),7,'#ffc57d')
       if(hit){
          const [x,y,z]=hit,u=X(x,z),v=Y(y,z)
          c.strokeStyle='#6de6ff';c.lineWidth=5;c.beginPath()
          c.moveTo(u-21,v);c.lineTo(u+21,v);c.moveTo(u,v-21);c.lineTo(u,v+21);c.stroke()
       }
       if(f.state(id,t)===2)mark(...f.at(id,t,scratch),14,'#fffefa')
    }
    $('key').textContent=visible?
       'Pale rings follow the body. White shows the selected flight.'+(hit?' Blue marks first contact.':'')+(free&&displaced?' Pink shows the uncorrected path.':''):
       'The chosen packet belongs to the other bank. Select a point of light here or use Both banks.'
    $('clock').value=t.toFixed(3)+' s';$('time').value=t
    cells.forEach((e,j)=>{
       e.querySelector('output').value=vol[j].toFixed(1)+' m³'
       e.querySelector('span').textContent=num(number[j])+' packets'
       bar[j].style.width=100*vol[j]/2040+'%'
       keys[j].querySelector('span').textContent=num(types[j])
       keys[j].setAttribute('aria-pressed',String(j===group(id)))
    })
    const stage=f.state(id,t)
    const h=stage===2?'   ·   '+scratch[1].toFixed(2)+' m elevation':''
    $('position').textContent=aerial[group(id)]+'   ·   '+(1000*f.volume(id)).toFixed(2)+' L   ·   '+locationName[stage]+h+
       (hit?'   ·   '+data.contact[id*4+1].toFixed(2)+' m/s at impact':'')
 }
 const video=$('movie')
 const lens=$('lens')
 for(const {key,title} of lenses)lens.add(new Option(title,key))
 let take=lenses.find(x=>x.key===q.get('lens'))||lenses[0],frame=-1
 function cameraSource(){
    lens.value=take.key;frame=-1;video.pause()
    video.hidden=!take.src;$('still').hidden=!video.hidden
    if(take.src)video.src=take.src
    else video.removeAttribute('src')
    video.load()
 }
 function expose(force){
    const shots=take.frames
    let left=0,right=shots.length-1
    while(right-left>1){
       const m=(left+right)>>1
       if(shots[m][0]<t)left=m
       else right=m
    }
    const i=t-shots[left][0]<shots[right][0]-t?left:right
    if(!force&&i===frame)return
    const [date,num,title]=shots[i]
    if(take.src){
       const step=shots[right][1]===shots[left][1]+1?24*(shots[right][0]-shots[left][0]):1
       video.playbackRate=fix(Number($('rate').value)/step,.125,4)
       // Skip from the first movement to the second at their common
       // pose. A second of scene time can span many film exposures.
       const target=(num+.12)/24
       if(force||!video.seeking&&abs(target-video.currentTime)>.125)video.currentTime=target
    }else $('still').src=num
    $('caption').textContent=(take.key==='descent'?'Earlier spray':title)+'   ·   '+date.toFixed(3)+' s'
    frame=i
 }
 function stamp(){
    clearTimeout(historyTimer)
    const hash=new URLSearchParams({packet:String(id+1),t:String(t),view:rotation.value,lens:take.key})
    if(wide)hash.set('wide','1')
    if(!free)hash.set('free','0')
    history.replaceState(null,'','#'+hash)
 }
 function update(){clearTimeout(historyTimer);historyTimer=setTimeout(stamp,130)}
 function stop(){
    playing=false;cancelAnimationFrame(raf);video.pause();$('play').textContent='Play'
    expose(true);update()
 }
 function seek(date){
    t=fix(date,start,end)
    stop();paint()
 }
 function play(until){
    playing=true;stopAt=until;clearTimeout(historyTimer)
    $('play').textContent='Pause'
    const speed=Number($('rate').value)
    const origin=performance.now(),from=t
    // Do not let buffering erase scene time. If a browser cannot play
    // the AV1 take, keep the exact trajectory on its original clock.
    if(take.src)video.play().catch(()=>{
        if(!playing||!take.src||!video.error)return
        take=lenses.at(-1);cameraSource();expose(true)
    })
    let prev=-1
    function draw(now){
       if(!playing)return
       const step=floor((now-origin)*.024*speed)
       const date=from+.001*max(0,now-origin)*speed
       if(date>=until){seek(until);return}
       if(step!==prev){
          prev=step;t=date
          paint();expose(false)
       }
       raf=requestAnimationFrame(draw)
    }
    raf=requestAnimationFrame(draw)
 }
 function pick(index,date){
    id=index;makePath()
    seek(date??(f.state(id,t)===2?t:f.time(id)+(f.last(id)-f.time(id))*.44))
 }
 function example(which){
    const set=examples[which]
    const next=set[(set.indexOf(id)+1)%set.length]
    pick(next,which===3?8.924:2.25)
 }
 keys.forEach((e,j)=>e.onclick=()=>example(j))
 $('strike').onclick=()=>{
    free=true;rotation.value='0';wide=false;example(4)
    seek(f.first(id))
 }
 $('play').onclick=()=>{
    if(playing)stop()
    else {if(t>=end)seek(start);play(end)}
 }
 $('time').oninput=()=>seek(Number($('time').value))
 $('ride').onclick=()=>{
    seek(f.time(id)-.09)
    play(min(end,f.last(id)+.085))
 }
 $('rate').onchange=()=>{if(playing){stop();play(stopAt)}}
 rotation.onchange=()=>{paint();update()}
 $('wide').onclick=()=>{wide=!wide;paint();update()}
 $('free').onclick=()=>{free=!free;paint();update()}
 lens.onchange=()=>{
    if(playing)stop()
    take=lenses.find(x=>x.key===lens.value)
    cameraSource();seek(t)
 }
 document.querySelector('form').onsubmit=e=>{
    e.preventDefault()
    pick(Number($('address').value)-1)
 }
 function closest(x,y,direction=0){
    let best=Infinity,selected=-1
    for(let j=0;j<amount;j++){
       const i=active[j]
       if(i===id)continue
       const dx=spread[i*2]-x,dy=spread[i*2+1]-y
       if(direction&&direction*dx<10)continue
       const v=dx*dx+dy*dy*(direction?3:1)
       if(v<best){best=v;selected=i}
    }
    if(selected>=0)pick(selected)
 }
 canvas.onclick=e=>{
    const r=canvas.getBoundingClientRect()
    closest(W*(e.clientX-r.left)/r.width,H*(e.clientY-r.top)/r.height)
 }
 canvas.onkeydown=e=>{
    const dir={ArrowLeft:-1,ArrowRight:1}[e.key]
    if(!dir)return
    e.preventDefault()
    const [x,y,z]=f.at(id,t,scratch)
    closest(X(x,z),Y(y,z),dir)
 }
 $('print').onclick=()=>{stop();window.print()}
 $('copy').onclick=async()=>{
    stop();stamp()
    try{await navigator.clipboard.writeText(location.href);$('report').textContent='Link copied'}
    catch{$('report').textContent=location.href}
 }
 function save(file,ext){
    const a=document.createElement('a')
    a.href=URL.createObjectURL(file)
    a.download='Salt-Maw-flight-'+(id+1)+'.'+ext
    a.click();setTimeout(()=>URL.revokeObjectURL(a.href),3000)
 }
 $('save').onclick=()=>{
    stop()
    canvas.toBlob(blob=>{
      if(blob&&blob.type==='image/webp')save(blob,'webp')
      else $('report').textContent='This browser cannot encode a WebP. Print the page to keep the view.'
    },'image/webp',.95)
 }
 $('trace').onclick=()=>{
    stop()
    const rows=['packet,scene_s,x_m,y_m,z_m,free_x_m,free_y_m,free_z_m,first_hit']
    for(const [j,[date,x,y,z]] of path.entries())
       rows.push([id+1,date,x,y,z,...ghost[j].slice(1),Number(date===f.first(id))].join(','))
    save(new Blob([rows.join('\r\n')+'\r\n'],{type:'text/csv'}),'csv')
 }
 document.addEventListener('visibilitychange',()=>{if(document.hidden&&playing)stop()})
 cameraSource();makePath();seek(t)
}
