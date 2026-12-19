// Perspective camera with a movable target. Units are radians and world units.
// pose().size is the height of the picture at the aim point. axes(pose)
// supplies the actual forward, screen-right and screen-up unit vectors,
// including any roll. Apply change(patch) synchronously before drawing.
// Keep this function self-contained: offline packers embed orbitControls.toString().
export function orbitControls(canvas,{
  pose,axes,change,start=()=>{},onSettle=null,focus,
  minDistance=1e-6,maxDistance=Infinity,
  damping=false,dampingFactor=.12,
  zoomToCursor=true,
  trackpadPan='auto',
  keys='arrows',
  roll=true,
  settleDelay=150
}){
  if(!(minDistance>0&&maxDistance>=minDistance))throw RangeError('Invalid camera distance limits')
  if(!(dampingFactor>0&&dampingFactor<=1))throw RangeError('Invalid dampingFactor')
  const keyMode=keys===false?{arrows:false,wasd:false,roll:false}:
    keys==='arrows'?{arrows:'always',wasd:false,roll:false}:
    keys==='shift-arrows'?{arrows:'shift',wasd:true,roll:Boolean(roll)}:
    keys==='wasd'?{arrows:false,wasd:true,roll:Boolean(roll)}:
    typeof keys==='object'&&keys?{arrows:keys.arrows??false,wasd:Boolean(keys.wasd),roll:Boolean(keys.roll??roll)}:
    (()=>{throw RangeError('Invalid keys mode')})()
  const MAX_PITCH=Math.PI/2-.0001
  const events=new AbortController()
  const on=(node,type,listener)=>node.addEventListener(type,listener,{signal:events.signal,passive:false})
  const win=canvas.ownerDocument?.defaultView||globalThis
  const raf=fn=>(win.requestAnimationFrame||globalThis.requestAnimationFrame||(cb=>setTimeout(()=>cb(nowMs()),16)))(fn)
  const caf=id=>(win.cancelAnimationFrame||globalThis.cancelAnimationFrame||clearTimeout)(id)
  const nowMs=()=>typeof performance!=='undefined'&&performance.now?performance.now():Date.now()
  const pointers=new Map()
  const previousAction=canvas.style.touchAction
  canvas.style.touchAction='none'
  const clamp=(x,a,b)=>Math.max(a,Math.min(b,x))
  let nearRef=null,lastNear=NaN
  let vYaw=0,vPitch=0,vRoll=0,vLogZoom=0,vPan=[0,0,0],zoomAnchor=null
  let rafId=0,lastTime=0,settleTimer=0,dirtyMotion=false,lastPanTime=-Infinity
  function picture(){
    const r=canvas.getBoundingClientRect()
    // object-fit:contain can leave black bars inside the element. Pointer
    // distances and lens coordinates use the visible picture in CSS pixels.
    const s=Math.min(r.width/canvas.width,r.height/canvas.height)
    return {x:r.left+r.width/2,y:r.top+r.height/2,w:canvas.width*s,h:canvas.height*s}
  }
  function cursorOffset(e,r){
    if(!zoomToCursor||!Number.isFinite(e.clientX)||!Number.isFinite(e.clientY))return [0,0]
    const cx=e.clientX-r.x,cy=e.clientY-r.y
    if(Math.abs(cx)>r.w*.5||Math.abs(cy)>r.h*.5)return [0,0]
    return [cx,cy]
  }
  function dolly(factor,range=pose().range){
    // Preserve a distant authored camera on the first input, even if it is
    // beyond the usual inspection range.
    return clamp(range*factor,Math.min(range,minDistance),Math.max(range,maxDistance))/range
  }
  function nextNear(p,nextRange){
    if(!(Number.isFinite(p.near)&&p.near>0))return undefined
    // Track the authored near budget so zooming in shrinks near safely and
    // zooming back out restores near instead of ratcheting downward forever.
    if(!nearRef||p.near!==lastNear)nearRef={near:p.near,ratio:Math.min(.04,p.near/Math.max(p.range,1e-9))}
    const near=Math.min(nextRange*.04,Math.max(nearRef.near,nextRange*nearRef.ratio))
    lastNear=near
    return near
  }
  function applyDelta({yaw=0,pitch=0,roll:dRoll=0,pan=null,dx=0,dy=0,h=0,ratio=1,anchor=null}){
    const p=pose(),patch={}
    if(yaw)patch.yaw=p.yaw+yaw
    if(pitch){
      const next=clamp(p.pitch+pitch,-MAX_PITCH,MAX_PITCH)
      if(next!==p.pitch)patch.pitch=next
    }
    if(dRoll&&Number.isFinite(p.roll))patch.roll=p.roll+dRoll
    let aimX=0,aimY=0,aimZ=0
    if(pan&&(pan[0]||pan[1]||pan[2])){aimX+=pan[0];aimY+=pan[1];aimZ+=pan[2]}
    let basis=null
    const getBasis=()=>basis||(basis=axes(p))
    if(ratio!==1){
      const k=dolly(ratio,p.range)
      if(k!==1){
        patch.range=p.range*k
        patch.size=p.size*k
        const near=nextNear(p,patch.range)
        if(near!==undefined)patch.near=near
        if(anchor&&anchor.h){
          const [,right,up]=getBasis(),scale=p.size/anchor.h
          const adx=anchor.cx*(k-1),ady=anchor.cy*(k-1)
          aimX+=(up[0]*ady-right[0]*adx)*scale
          aimY+=(up[1]*ady-right[1]*adx)*scale
          aimZ+=(up[2]*ady-right[2]*adx)*scale
        }
      }
    }
    if((dx||dy)&&h){
      const [,right,up]=getBasis(),scale=p.size/h
      aimX+=(up[0]*dy-right[0]*dx)*scale
      aimY+=(up[1]*dy-right[1]*dx)*scale
      aimZ+=(up[2]*dy-right[2]*dx)*scale
    }
    if(aimX||aimY||aimZ)patch.aim=[p.aim[0]+aimX,p.aim[1]+aimY,p.aim[2]+aimZ]
    if(Object.keys(patch).length){
      dirtyMotion=true
      change(patch)
      return patch
    }
    return null
  }
  function settleNow(){
    if(settleTimer){clearTimeout(settleTimer);settleTimer=0}
    if(!dirtyMotion)return
    dirtyMotion=false
    if(onSettle)onSettle()
  }
  function scheduleSettle(){
    if(!onSettle||!dirtyMotion)return
    if(settleTimer)clearTimeout(settleTimer)
    settleTimer=setTimeout(()=>{settleTimer=0;if(!pointers.size&&!rafId)settleNow()},settleDelay)
  }
  function scheduleDamp(){
    if(settleTimer){clearTimeout(settleTimer);settleTimer=0}
    if(!rafId)rafId=raf(stepDamping)
  }
  function queueOrbit(dx,dy,h){
    const turn=2*Math.PI/h
    vYaw-=dx*turn
    vPitch+=dy*turn
    scheduleDamp()
  }
  function queueRoll(dRoll){
    if(!Number.isFinite(pose().roll))return
    vRoll+=dRoll
    scheduleDamp()
  }
  function queuePan(dx,dy,h){
    const p=pose(),[,right,up]=axes(p),scale=p.size/h
    vPan[0]+=(up[0]*dy-right[0]*dx)*scale
    vPan[1]+=(up[1]*dy-right[1]*dx)*scale
    vPan[2]+=(up[2]*dy-right[2]*dx)*scale
    scheduleDamp()
  }
  function queueZoom(logFactor,anchor){
    vLogZoom+=logFactor
    zoomAnchor=anchor
    scheduleDamp()
  }
  function stepDamping(now){
    rafId=0
    const t=Number.isFinite(now)?now:nowMs()
    const dt=lastTime?clamp((t-lastTime)/1000,1/240,1/20):1/60
    lastTime=t
    const alpha=1-Math.pow(1-dampingFactor,60*dt)
    const p=pose()
    if((p.pitch>=MAX_PITCH&&vPitch>0)||(p.pitch<=-MAX_PITCH&&vPitch<0))vPitch=0
    if(vLogZoom&&dolly(Math.exp(vLogZoom),p.range)===1)vLogZoom=0
    const panEps=1e-4*Math.max(p.size||1,1e-6),angEps=1e-4,rem=1-alpha
    const done=Math.abs(vYaw*rem)<angEps&&Math.abs(vPitch*rem)<angEps&&Math.abs(vRoll*rem)<angEps&&
      Math.abs(vLogZoom*rem)<angEps&&Math.hypot(vPan[0],vPan[1],vPan[2])*rem<panEps
    const frac=done?1:alpha
    const dYaw=vYaw*frac,dPitch=vPitch*frac,dRoll=vRoll*frac,dLog=vLogZoom*frac
    const dPan=[vPan[0]*frac,vPan[1]*frac,vPan[2]*frac]
    const anchor=dLog?zoomAnchor:null
    if(done){
      vYaw=vPitch=vRoll=vLogZoom=0;vPan=[0,0,0];zoomAnchor=null;lastTime=0
    }else{
      vYaw-=dYaw;vPitch-=dPitch;vRoll-=dRoll;vLogZoom-=dLog
      vPan[0]-=dPan[0];vPan[1]-=dPan[1];vPan[2]-=dPan[2]
    }
    const patch=applyDelta({
      yaw:dYaw,pitch:dPitch,roll:dRoll,pan:dPan,
      ratio:dLog?Math.exp(dLog):1,anchor
    })
    if(patch){
      if(patch.pitch!==undefined&&((patch.pitch>=MAX_PITCH&&vPitch>0)||(patch.pitch<=-MAX_PITCH&&vPitch<0)))vPitch=0
      if(patch.range!==undefined&&vLogZoom&&dolly(Math.exp(vLogZoom),patch.range)===1)vLogZoom=0
    }
    const more=!done&&(Math.abs(vYaw)>=angEps||Math.abs(vPitch)>=angEps||Math.abs(vRoll)>=angEps||
      Math.abs(vLogZoom)>=angEps||Math.hypot(vPan[0],vPan[1],vPan[2])>=panEps)
    if(more){
      rafId=raf(stepDamping)
    }else{
      vYaw=vPitch=vRoll=vLogZoom=0;vPan=[0,0,0];zoomAnchor=null;lastTime=0
      if(!pointers.size)settleNow()
    }
  }
  function pinch(a,b,r){
    return {x:(a.x+b.x)*.5-r.x,y:(a.y+b.y)*.5-r.y,span:Math.hypot(a.x-b.x,a.y-b.y)}
  }
  function end(e){
    if(!pointers.delete(e.pointerId))return
    if(!pointers.size&&!rafId&&dirtyMotion)settleNow()
  }
  function clear(){
    for(const id of pointers.keys())if(canvas.hasPointerCapture(id))canvas.releasePointerCapture(id)
    pointers.clear()
    if(rafId){caf(rafId);rafId=0}
    if(settleTimer){clearTimeout(settleTimer);settleTimer=0}
    vYaw=vPitch=vRoll=vLogZoom=0
    vPan=[0,0,0]
    zoomAnchor=null
    lastTime=0
    dirtyMotion=false
    nearRef=null
    lastNear=NaN
    lastPanTime=-Infinity
  }
  on(canvas,'contextmenu',e=>e.preventDefault())
  on(canvas,'pointerdown',e=>{
    const touch=e.pointerType==='touch'
    const mode=touch?'touch':
      e.button===2||e.button===0&&(e.shiftKey||e.ctrlKey||e.metaKey)?'pan':
      e.button===0&&e.altKey&&roll&&Number.isFinite(pose().roll)?'roll':
      e.button===1?'zoom':
      e.button===0?'orbit':null
    if(!mode||pointers.size&&(mode!=='touch'||[...pointers.values()][0].mode!=='touch'))return
    e.preventDefault()
    canvas.focus({preventScroll:true})
    canvas.setPointerCapture(e.pointerId)
    if(settleTimer){clearTimeout(settleTimer);settleTimer=0}
    if(!pointers.size)start()
    pointers.set(e.pointerId,{x:e.clientX,y:e.clientY,mode})
  })
  on(canvas,'pointerup',end)
  on(canvas,'pointercancel',end)
  on(canvas,'lostpointercapture',end)
  on(win,'blur',()=>{
    const hadMotion=dirtyMotion
    clear()
    if(hadMotion&&onSettle)onSettle()
  })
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
      const rawRatio=from.span>1&&to.span>1?from.span/to.span:1
      if(damping){
        if(to.x!==from.x||to.y!==from.y)queuePan(to.x-from.x,to.y-from.y,r.h)
        if(rawRatio!==1)queueZoom(Math.log(rawRatio),{cx:to.x,cy:to.y,h:r.h})
      }else{
        applyDelta({dx:to.x-from.x,dy:to.y-from.y,h:r.h,ratio:rawRatio,anchor:{cx:to.x,cy:to.y,h:r.h}})
      }
      return
    }
    switch(last.mode){
      case 'pan':
        if(damping)queuePan(dx,dy,r.h)
        else applyDelta({dx,dy,h:r.h})
        break
      case 'zoom':{
        const logFactor=clamp(3*dy/r.h,-8,8)
        if(damping)queueZoom(logFactor,null)
        else applyDelta({ratio:Math.exp(logFactor)})
        break
      }
      case 'roll':{
        const dRoll=dx*2*Math.PI/r.h
        if(damping)queueRoll(dRoll)
        else applyDelta({roll:dRoll})
        break
      }
      case 'touch':case 'orbit':
        if(damping)queueOrbit(dx,dy,r.h)
        else applyDelta({yaw:-dx*2*Math.PI/r.h,pitch:dy*2*Math.PI/r.h})
        break
    }
  })
  on(canvas,'wheel',e=>{
    const r=picture(),rawX=e.deltaX||0,rawY=e.deltaY||0
    if(!r.h||(!rawX&&!rawY))return
    const unit=e.deltaMode===1?16:e.deltaMode===2?r.h:1
    const dx=rawX*unit,dy=rawY*unit,now=nowMs()
    const isPinch=Boolean(e.ctrlKey)
    const isPan=!isPinch&&(
      trackpadPan===true||trackpadPan==='always'||
      (trackpadPan==='auto'&&e.deltaMode===0&&(rawX!==0||(now-lastPanTime<220&&Math.abs(rawY)<60)))
    )
    if(isPan){
      if(e.deltaMode===0&&rawX!==0)lastPanTime=now
      e.preventDefault()
      start()
      const px=clamp(-dx,-240,240),py=clamp(-dy,-240,240)
      if(damping)queuePan(px,py,r.h)
      else{applyDelta({dx:px,dy:py,h:r.h});scheduleSettle()}
      return
    }
    if(!dy)return
    e.preventDefault()
    start()
    const gain=isPinch&&e.deltaMode===0?.008:.002
    const logFactor=gain*clamp(dy,-240,240)
    const [cx,cy]=cursorOffset(e,r)
    const anchor=(cx||cy)?{cx,cy,h:r.h}:null
    if(damping)queueZoom(logFactor,anchor)
    else{applyDelta({ratio:Math.exp(logFactor),anchor});scheduleSettle()}
  })
  on(canvas,'keydown',e=>{
    if(e.metaKey||e.ctrlKey||e.altKey)return
    const {h}=picture()
    if(!h)return
    const k=e.key,code=e.code
    if(keyMode.roll&&(code==='KeyQ'||code==='KeyE'||k==='q'||k==='Q'||k==='e'||k==='E')){
      if(!Number.isFinite(pose().roll))return
      e.preventDefault()
      e.stopPropagation()
      start()
      const dir=(code==='KeyQ'||k==='q'||k==='Q')?1:-1
      const step=(e.shiftKey?.15:.05)*dir
      if(damping)queueRoll(step)
      else{applyDelta({roll:step});scheduleSettle()}
      return
    }
    let delta=null
    if(keyMode.arrows==='always'||(keyMode.arrows==='shift'&&e.shiftKey)){
      delta={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[k]
    }
    if(!delta&&keyMode.wasd){
      delta={KeyA:[-1,0],KeyD:[1,0],KeyW:[0,-1],KeyS:[0,1]}[code]||
        {a:[-1,0],A:[-1,0],d:[1,0],D:[1,0],w:[0,-1],W:[0,-1],s:[0,1],S:[0,1]}[k]
    }
    if(!delta)return
    e.preventDefault()
    e.stopPropagation()
    start()
    const step=e.shiftKey?32:8
    if(damping)queuePan(delta[0]*step,delta[1]*step,h)
    else{applyDelta({dx:delta[0]*step,dy:delta[1]*step,h});scheduleSettle()}
  })
  if(focus)on(canvas,'dblclick',e=>{
    if(e.button!==0||e.ctrlKey||e.shiftKey||e.metaKey||e.altKey)return
    const {x,y,w,h}=picture(),u=(e.clientX-x)*2/w,v=(y-e.clientY)*2/h
    if(Math.abs(u)<=1&&Math.abs(v)<=1){clear();start();focus(u,v)}
  })
  return {cancel:clear,dispose(){clear();events.abort();canvas.style.touchAction=previousAction}}
}
