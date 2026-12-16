// Perspective camera with a movable target. Units are radians and world units.
// pose().size is the height of the picture at the aim point. axes(pose)
// supplies the actual forward, screen-right and screen-up unit vectors,
// including any roll. Apply change(patch) synchronously before drawing.
export function orbitControls(canvas,{pose,axes,change,start=()=>{},focus,minDistance=1e-6,maxDistance=Infinity}){
  if(!(minDistance>0&&maxDistance>=minDistance))throw RangeError('Invalid camera distance limits')
  const events=new AbortController()
  const on=(node,type,listener)=>node.addEventListener(type,listener,{signal:events.signal,passive:false})
  const pointers=new Map()
  const previousAction=canvas.style.touchAction
  canvas.style.touchAction='none'
  const clamp=(x,a,b)=>Math.max(a,Math.min(b,x))
  function picture(){
    const r=canvas.getBoundingClientRect()
    // object-fit:contain can leave black bars inside the element. Pointer
    // distances and lens coordinates use the visible picture in CSS pixels.
    const s=Math.min(r.width/canvas.width,r.height/canvas.height)
    return {x:r.left+r.width/2,y:r.top+r.height/2,w:canvas.width*s,h:canvas.height*s}
  }
  function orbit(dx,dy,h){
    const p=pose(),turn=2*Math.PI/h
    change({yaw:p.yaw-dx*turn,pitch:clamp(p.pitch+dy*turn,-Math.PI/2+.0001,Math.PI/2-.0001)})
  }
  function translate(dx,dy,h,ratio=1){
    const p=pose(),[,right,up]=axes(p)
    const patch={}
    if(dx||dy)patch.aim=p.aim.map((x,i)=>x+(up[i]*dy-right[i]*dx)*p.size/h)
    if(ratio!==1){
      patch.range=p.range*ratio
      patch.size=p.size*ratio
      patch.near=Math.min(p.near,patch.range*.04)
    }
    if(patch.aim||patch.range)change(patch)
  }
  function dolly(factor){
    const {range}=pose()
    // Preserve a distant authored camera on the first input, even if it is
    // beyond the usual inspection range.
    return clamp(range*factor,Math.min(range,minDistance),Math.max(range,maxDistance))/range
  }
  function pinch(a,b,r){
    return {x:(a.x+b.x)*.5-r.x,y:(a.y+b.y)*.5-r.y,span:Math.hypot(a.x-b.x,a.y-b.y)}
  }
  function end(e){pointers.delete(e.pointerId)}
  function clear(){
    for(const id of pointers.keys())if(canvas.hasPointerCapture(id))canvas.releasePointerCapture(id)
    pointers.clear()
  }
  on(canvas,'contextmenu',e=>e.preventDefault())
  on(canvas,'pointerdown',e=>{
    const touch=e.pointerType==='touch'
    const mode=touch?'touch':e.button===2||e.button===0&&(e.shiftKey||e.ctrlKey||e.metaKey)?'pan':
      e.button===1?'zoom':e.button===0?'orbit':null
    if(!mode||pointers.size&&(mode!=='touch'||[...pointers.values()][0].mode!=='touch'))return
    e.preventDefault()
    canvas.focus({preventScroll:true})
    canvas.setPointerCapture(e.pointerId)
    if(!pointers.size)start()
    pointers.set(e.pointerId,{x:e.clientX,y:e.clientY,mode})
  })
  on(canvas,'pointerup',end)
  on(canvas,'pointercancel',end)
  on(canvas,'lostpointercapture',end)
  on(canvas.ownerDocument.defaultView,'blur',clear)
  on(canvas,'pointermove',e=>{
    const last=pointers.get(e.pointerId)
    if(!last)return
    const r=picture(),dx=e.clientX-last.x,dy=e.clientY-last.y
    if(!r.h||(!dx&&!dy))return
    const pair=pointers.size===2?[...pointers.values()]:null
    const from=pair&&pinch(...pair,r)
    last.x=e.clientX;last.y=e.clientY
    if(pointers.size>2)return
    if(pair){
      const to=pinch(...pair,r)
      // Keep the point under the old midpoint under the new one, including
      // an off-centre pinch. The second finger changes both scale and aim.
      const k=from.span>1&&to.span>1?dolly(from.span/to.span):1
      translate(to.x*k-from.x,to.y*k-from.y,r.h,k)
      return
    }
    switch(last.mode){
      case 'pan':translate(dx,dy,r.h);break
      case 'zoom':translate(0,0,r.h,dolly(Math.exp(clamp(3*dy/r.h,-8,8))));break
      case 'touch':case 'orbit':orbit(dx,dy,r.h);break
    }
  })
  on(canvas,'wheel',e=>{
    const {h}=picture()
    if(!h||!e.deltaY)return
    e.preventDefault()
    start()
    const dy=e.deltaY*(e.deltaMode===1?16:e.deltaMode===2?h:1)
    translate(0,0,h,dolly(Math.exp(.002*clamp(dy,-240,240))))
  })
  on(canvas,'keydown',e=>{
    const delta={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[e.key]
    if(!delta||e.metaKey||e.ctrlKey||e.altKey)return
    const {h}=picture()
    if(!h)return
    e.preventDefault()
    e.stopPropagation()
    start()
    const step=e.shiftKey?32:8
    translate(delta[0]*step,delta[1]*step,h)
  })
  if(focus)on(canvas,'dblclick',e=>{
    if(e.button!==0||e.ctrlKey||e.shiftKey||e.metaKey)return
    const {x,y,w,h}=picture(),u=(e.clientX-x)*2/w,v=(y-e.clientY)*2/h
    if(Math.abs(u)<=1&&Math.abs(v)<=1){start();focus(u,v)}
  })
  return {cancel:clear,dispose(){clear();events.abort();canvas.style.touchAction=previousAction}}
}
