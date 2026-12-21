'use strict'
function mount(take){
 const $=id=>document.getElementById(id)
 const {max,min,hypot,floor,sin,cos,PI,round,abs}=Math
 const clamp=(v,a,b)=>min(b,max(a,v))
 function unpack(s){
    const binary=atob(s),bytes=new Uint8Array(binary.length)
    for(let i=0;i<bytes.length;i++)bytes[i]=binary.charCodeAt(i)
    return new Float32Array(bytes.buffer)
 }
 const {at,state,conduit,n,span,lane,source}=grainPath(unpack(take.source),unpack(take.channel),take.settings)
 const q=new URLSearchParams(location.hash.slice(1))
 let selected=clamp(Math.floor(Number(q.get('packet'))||take.check.examples[0][0]+1)-1,0,n-1)
 let t=clamp(Number(q.get('t'))||8.924,7,12),wide=q.get('wide')==='1'
 const sep=new Intl.NumberFormat('en-US')
 const num=v=>sep.format(v)
 const live=new Float64Array(6)
 const colours=[[156,40,18],[10,84,94],[66,44,32]]
 const contrast=['#ac331b','#145864','#4e2e1a']
 const muted=[150,110,73],ink='#4a281b',bone='#fff9df'
 const W=960,H=720
 const ground=new Uint8ClampedArray(4*W*H)
 let seed=7437
 for(let i=0;i<W*H;i++){
   seed=(Math.imul(seed,1664525)+1013904223)>>>0
   const variation=((seed>>>24)-128)*.078
   const x=i%W,y=floor(i/W)
   const weather=variation-.000047*(x-408)**2-.000087*(y-277)**2+2*sin(.03*y+.004*x)
   ground.set([241+weather,219+weather,178+weather,255],4*i)
 }
 function chart(id){
   const ctx=$(id).getContext('2d',{alpha:false})
   const page=ctx.createImageData(W,H),d=page.data
   let scale,left,top,invert
   const X=x=>(x-left)*scale
   const Y=y=>(y-top)*scale*invert
   function clear(cx,cy,w,sign){
     scale=W/w;left=cx-.5*w;top=cy-.375*w*sign;invert=sign
     d.set(ground)
   }
   function screen(u,v){return [left+W*u/scale,top+H*v*invert/scale]}
   // Accumulate directly on the paper. Tens of thousands of separate
   // canvas paths would otherwise dominate a sweep through the clock.
   function mark(x,y,p,amount,large){
     const i=floor(X(x)),j=floor(Y(y))
     if(i<2||i>=W-2||j<2||j>=H-2)return
     const k=4*(j*W+i)
     function hit(at,a){
       d[at]+=(p[0]-d[at])*a;d[at+1]+=(p[1]-d[at+1])*a;d[at+2]+=(p[2]-d[at+2])*a
     }
     hit(k,amount);hit(k+4,.77*amount);hit(k+4*W,.77*amount);hit(k+4*W+4,.49*amount)
     if(large){hit(k-4,.4*amount);hit(k-4*W,.4*amount);hit(k+4-4*W,.24*amount);hit(k-4+4*W,.24*amount)}
   }
   function paint(){
     ctx.putImageData(page,0,0)
     ctx.strokeStyle='rgba(82,51,27,.16)';ctx.lineWidth=1.2
     ctx.beginPath()
     for(let x=5*Math.ceil(left/5);X(x)<W;x+=5){ctx.moveTo(X(x),0);ctx.lineTo(X(x),H)}
     for(let y=5*Math.ceil(top*invert/5);Y(y*invert)<H;y+=5){ctx.moveTo(0,Y(y*invert));ctx.lineTo(W,Y(y*invert))}
     ctx.stroke()
     ctx.strokeStyle=ink;ctx.fillStyle=ink;ctx.lineWidth=2.4
     ctx.beginPath();ctx.moveTo(31,H-36);ctx.lineTo(31,H-24);ctx.lineTo(31+scale*5,H-24);ctx.lineTo(31+scale*5,H-36);ctx.stroke()
     ctx.font='600 22px Arial';ctx.textAlign='center';ctx.fillText('5 m',31+2.5*scale,H-45)
   }
   function draw(path,colour,size,dash=[]){
      ctx.strokeStyle=colour;ctx.lineWidth=size;ctx.lineCap='round';ctx.lineJoin='round'
      ctx.setLineDash(dash);ctx.beginPath()
      for(const [x,y] of path)ctx.lineTo(X(x),Y(y))
      ctx.stroke();ctx.setLineDash([])
   }
   function pin([x,y],colour,text,r=13){
      ctx.beginPath();ctx.arc(X(x),Y(y),r,0,2*PI)
      ctx.fillStyle=colour;ctx.fill()
      ctx.strokeStyle=bone;ctx.lineWidth=3;ctx.stroke()
      if(text){
        ctx.font='600 21px Arial';ctx.textAlign='center'
        ctx.fillStyle=bone;ctx.fillText(text,X(x),Y(y)+7)
      }
   }
   return {clear,draw,pin,paint,mark,screen}
 }
 const plan=chart('bank'),section=chart('throat')
 const gate=new Float64Array(12)
 function grid(){
   const a=conduit(t,2,0,gate),x=a[0],y=a[1]
   const b=conduit(t,-14,0,gate)
   plan.clear(-31,1,wide?56:28,1)
   section.clear((x+b[0])/2,(y+b[1])/2,31,-1)
 }
 function rings(){
   const axis=.33+.427*take.settings.ribbons
   const line=[[],[],[]]
   for(let k=0;k<=32;k++){
     const main=conduit(t,2-.5*k,0,gate)
     // The three measured radii describe three routes, not a closed
     // outer wall. Draw their shared inscribed circle as a guide.
     const radius=min(main[7],conduit(t,2-.5*k,1,gate)[7],conduit(t,2-.5*k,2,gate)[7])
     if(k%2===0){
       const ring=[]
       for(let i=0;i<=64;i++){
          const a=radius*cos(i*PI/32),b=radius*sin(i*PI/32)
          ring.push([gate[0]+a*gate[4]+b*gate[8],gate[1]+a*gate[5]+b*gate[9]])
       }
       section.draw(ring,k===0||k===32?ink:'rgba(98,57,28,.49)',k===0||k===32?2.9:1.5)
     }
     for(let l=0;l<3;l++){
       const d=conduit(t,2-.5*k,l,gate),r=axis*d[7]
       const x=d[0]+r*d[4],y=d[1]+r*d[5],z=d[2]+r*d[6]
       line[l].push([x,y])
       if(k===0)plan.pin([x,z],contrast[l],String(l+1),18)
     }
   }
   for(let l=0;l<3;l++)section.draw(line[l],contrast[l],1.9,[3,9])
 }
 const times=()=>{const i=4*selected,a=source[i+2],b=a+source[i+3];return [a,b,b+span]}
 function point(age){
    const o=new Float64Array(6)
    at(selected,age,o)
    return o
 }
 function trace(){
    const [start,mouth,end]=times()
    const current=point(clamp(t,start,end))
    const keys=[[plan,start,mouth,2],[section,mouth,end,1]]
    for(const [paper,a,b,axis] of keys){
       const path=[]
       for(let j=0;j<=96;j++){
          const p=point(a+(b-a)*j/96)
          path.push([p[0],p[axis]])
       }
       paper.draw(path,'rgba(31,19,13,.85)',8)
       paper.draw(path,bone,3.8)
       paper.pin(path[0],ink,'',6)
       if(t>=a&&t<=b)paper.pin([current[0],current[axis]],contrast[lane[selected]],'',14)
       if(t<a&&paper===plan)paper.pin(path[0],contrast[lane[selected]],'',14)
       if(t>b&&paper===section)paper.pin(path.at(-1),contrast[lane[selected]],'',14)
    }
    return current
 }
 const bar=[...$('measure').children],totals=[...$('counts').children],arms=[...$('branches').children]
 const timing=['begin','entry','exit']
 const places=['On the bank','Drawing inward','In the throat','Through the last ring']
 function portrait(){
    grid()
    const counts=[0,0,0,0],lanes=[0,0,0]
    for(let j=0;j<n;j++){
       const s=state(j,t)
       counts[s]++
       const i=4*j
       plan.mark(source[i],source[i+1],muted,s===0?.33:.106,false)
       if(s===0||s===3)continue
       const l=lane[j]
       lanes[l]++
       at(j,t,live)
       if(s===1)plan.mark(live[0],live[2],colours[l],.71,true)
       else section.mark(live[0],live[1],colours[l],.77,true)
    }
    plan.paint();section.paint();rings()
    const p=trace()
    const phase=state(selected,t),l=lane[selected]
    $('clock').value=t.toFixed(3)+' s'
    $('time').value=t
    for(let k=0;k<4;k++){
       totals[k].querySelector('span').textContent=num(counts[k])+' packets'
       totals[k].querySelector('output').value=(780*counts[k]/n).toFixed(1)+' m³'
       bar[k].style.width=(100*counts[k]/n)+'%'
    }
    arms.forEach((el,k)=>{
       el.querySelector('span').textContent=num(lanes[k])
       el.setAttribute('aria-pressed',String(l===k))
    })
    $('id').textContent='Packet '+num(selected+1)
    $('position').textContent='Gap '+(l+1)+'   ·   '+places[phase]+'   ·   '+(phase<2?
       'Source at '+source[selected*4].toFixed(2)+', '+source[selected*4+1].toFixed(2)+' m in plan':
       (phase===2?max(0,2-p[3]).toFixed(2):'16.00')+' m along the channel')
    const steps=times()
    timing.forEach((name,k)=>$(name).querySelector('span').textContent=steps[k].toFixed(3)+' s')
    $('wide').textContent=wide?'Closer view':'All sources'
    $('wide').setAttribute('aria-pressed',String(wide))
 }
 const video=$('movie')
 const cameras=take.movies.concat({key:'frames',label:'Storyboard'})
 cameras.forEach(({key,label})=>$('camera').add(new Option(label,key)))
 let film=cameras.find(f=>f.key===q.get('camera'))||cameras[0]
 let running=false,serial=0,loop=0,bound=12,saveTimer=0,frame=-1
 function stamp(){
    clearTimeout(saveTimer)
    const next=new URLSearchParams({packet:String(selected+1),t:String(t),camera:film.key})
    if(wide)next.set('wide','1')
    history.replaceState(null,'','#'+next)
 }
 function update(){
    clearTimeout(saveTimer)
    saveTimer=setTimeout(stamp,120)
 }
 function camera(){
    $('camera').value=film.key
    $('movie').hidden=!film.src;$('still').hidden=!!film.src
    video.pause()
    frame=-1
    if(film.src){video.src=film.src;video.load()}
    else {video.removeAttribute('src');video.load()}
 }
 function nearest(values,goal){
    let i=0,j=values.length-1
    while(j-i>1){
       const k=(i+j)>>1
       if(values[k]<goal)i=k
       else j=k
    }
    return abs(values[i]-goal)<abs(values[j]-goal)?i:j
 }
 const dailies=take.dailies.map(d=>d.t)
 function movie(seek){
    if(!film.src){
       const shot=take.dailies[nearest(dailies,t)]
       if($('still').getAttribute('src')!==shot.out)$('still').src=shot.out
       $('cut').textContent='Nearest storyboard picture · '+shot.label
       $('open').href=shot.out
       return
    }
    const index=nearest(film.times,t)
    if(seek&&index!==frame){
       // Seek inside the chosen presentation interval. A seek just
       // before a tick can show the preceding picture on some players.
       video.currentTime=(index+.12)/24
    }
    frame=index
    $('cut').textContent=film.label+'   ·   '+film.times[index].toFixed(3)+' s   ·   '+(index+1)+(film.key==='draught'?'   /   Earlier spray':'   /   Edited frame')
    $('open').href=film.src+'#t='+((frame+.12)/24).toFixed(4)
 }
 function halt(){
    serial++;running=false
    video.pause()
    cancelAnimationFrame(loop)
    $('play').textContent=t>=12?'Replay':'Play'
    update()
 }
 function seek(to){
    halt()
    t=clamp(to,7,12)
    $('play').textContent=t>=12?'Replay':'Play'
    portrait();movie(true)
 }
 function storyboard(){
    halt()
    film=cameras.at(-1);camera();seek(t)
 }
 video.addEventListener('error',()=>{if(film.src)storyboard()})
 async function play(to){
    const turn=++serial
    bound=to
    running=true
    $('play').textContent='Pause'
    const speed=Number($('rate').value)
    if(film.src){
       video.playbackRate=speed
       try{await video.play()}catch(e){if(turn===serial)storyboard();return}
    }
    let started=performance.now(),start=t,last=-1
    function tick(now){
       if(turn!==serial||!running)return
       const i=film.src?clamp(floor(video.currentTime*24+1e-6),0,film.times.length-1):floor((now-started)*.024*speed)
       if(last!==i){
          last=i
          t=film.src?film.times[i]:start+i/24
          if(t>=bound||video.ended&&film.src){seek(bound);return}
          t=max(7,t)
          portrait();movie(false)
       }
       loop=requestAnimationFrame(tick)
    }
    loop=requestAnimationFrame(tick)
 }
 $('play').onclick=()=>{
    if(running)halt()
    else{if(t>=12)seek(7);play(12)}
 }
 $('ride').onclick=()=>{const [a,,b]=times();seek(a-.095);play(min(12,b+.08))}
 $('rate').onchange=()=>{if(running){halt();play(bound)}}
 $('camera').onchange=()=>{
    halt()
    film=cameras.find(f=>f.key===$('camera').value)
    camera();seek(t)
 }
 $('time').oninput=()=>seek(Number($('time').value))
 timing.forEach((key,i)=>$(key).onclick=()=>seek(times()[i]))
 $('wide').onclick=()=>{wide=!wide;portrait();update()}
 function pick(j){
    selected=j
    const [a,b,end]=times()
    $('share').textContent=''
    if(abs(source[4*j]+31)>13.85||abs(source[4*j+1]-1)>10.35)wide=true
    seek(t<a||t>end?b-.2:t)
 }
 arms.forEach((button,k)=>{
    const examples=take.check.examples[k]
    button.onclick=()=>pick(examples[(examples.indexOf(selected)+1)%examples.length])
 })
 function find(x,z,dx=0,dz=0){
    let nearest=selected,low=Infinity
    for(let j=0;j<n;j++){
       const a=source[j*4]-x,b=source[j*4+1]-z
       const along=dx*a+dz*b,across=dx*b-dz*a
       if((dx||dz)&&(along<=.18||abs(across)>along))continue
       const d=a*a+b*b+4*across*across
       if(d<low){nearest=j;low=d}
    }
    pick(nearest)
 }
 $('bank').onclick=e=>{
    const r=$('bank').getBoundingClientRect()
    find(...plan.screen((e.clientX-r.left)/r.width,(e.clientY-r.top)/r.height))
 }
 $('bank').onkeydown=e=>{
    const d={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[e.key]
    if(!d)return
    e.preventDefault();find(source[selected*4],source[selected*4+1],...d)
 }
 $('trace').onclick=()=>{
    halt()
    const [a,b,c]=times()
    const rows=['packet,gap,scene_s,stage,x_m,y_m,z_m,along_channel_m']
    for(const [start,end,inside] of [[a,b,false],[b,c,true]]){
       const count=Math.ceil((end-start)*120)
       for(let j=0;j<count+Number(inside);j++){
          const time=start+(end-start)*j/count
          const [x,y,z,s]=point(time)
          rows.push([selected+1,lane[selected]+1,time.toFixed(8),inside?'throat':'approach',
             x.toFixed(6),inside?y.toFixed(6):'',z.toFixed(6),inside?(2-s).toFixed(6):''].join(','))
       }
    }
    const link=document.createElement('a')
    link.href=URL.createObjectURL(new Blob([rows.join('\r\n')+'\r\n'],{type:'text/csv'}))
    link.download='Salt-Maw-packet-'+(selected+1)+'.csv'
    link.click();setTimeout(()=>URL.revokeObjectURL(link.href),2000)
 }
 $('copy').onclick=async()=>{
    halt();stamp()
    try{
       await navigator.clipboard.writeText(location.href)
       $('share').textContent='Link copied'
    }catch{$('share').textContent=location.href}
 }
 $('print').onclick=()=>{halt();window.print()}
 document.addEventListener('visibilitychange',()=>{if(document.hidden)halt()})
 camera()
 const i=4*selected
 if(abs(source[i]+31)>13.85||abs(source[i+1]-1)>10.35)wide=true
 seek(t)
}
