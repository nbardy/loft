// Run with node --test extras/loft-web/tests/orbit.mjs. No GPU is required.
import assert from 'node:assert/strict'
import test from 'node:test'
import {orbitControls} from '../orbit.mjs'

function fixture(opts={}){
  const rafQueue=new Map()
  let nextRaf=1,now=1000
  const defaultView=Object.assign(new EventTarget(),{
    requestAnimationFrame(fn){
      const id=nextRaf++
      rafQueue.set(id,fn)
      return id
    },
    cancelAnimationFrame(id){rafQueue.delete(id)}
  })
  const canvas=Object.assign(new EventTarget(),{
    width:2400,height:1040,style:{touchAction:'auto'},ownerDocument:{defaultView},
    // Centered, 1200 x 520 CSS pixels with 90 pixels of letterboxing.
    getBoundingClientRect:()=>({left:50,top:80,width:1200,height:700}),
    focus(){},setPointerCapture(){},hasPointerCapture(){return true},releasePointerCapture(){}
  })
  const p={size:5.2,range:7,near:.25,aim:[0,0,0],yaw:0,pitch:0,roll:Math.PI/2,...opts.poseInit}
  const picks=[]
  let settles=0,changes=0
  const axes=opts.axes||(()=>[[0,0,-1],[0,1,0],[-1,0,0]])
  const {poseInit:_,...controlOpts}=opts
  const controls=orbitControls(canvas,{
    pose:()=>p,
    change:q=>{changes++;Object.assign(p,q)},
    axes,
    focus:(u,v)=>picks.push([u,v]),
    onSettle:()=>{settles++},
    ...controlOpts
  })
  const send=(type,x,y,options={})=>{
    const ev=Object.assign(new Event(type,{cancelable:true}),
      {pointerId:1,pointerType:'mouse',button:0,clientX:x,clientY:y,...options})
    return canvas.dispatchEvent(ev)
  }
  const stepFrame=(dt=1000/60)=>{
    now+=dt
    const entries=[...rafQueue.entries()]
    rafQueue.clear()
    for(const [,fn] of entries)fn(now)
    return entries.length
  }
  const flushFrames=(limit=300,dt=1000/60)=>{
    let frames=0
    while(rafQueue.size&&frames<limit){stepFrame(dt);frames++}
    return frames
  }
  return {
    p,picks,controls,canvas,defaultView,send,axes,
    stepFrame,flushFrames,
    get rafCount(){return rafQueue.size},
    get settles(){return settles},
    get changes(){return changes}
  }
}

function worldUnderCursor(p,axes,clientX,clientY){
  // Picture center is (650, 430), height h = 520.
  const [,right,up]=axes(p)
  const cx=clientX-650,cy=clientY-430,scale=p.size/520
  return [0,1,2].map(i=>p.aim[i]+(right[i]*cx-up[i]*cy)*scale)
}

test('a rolled pan uses picture pixels, preserves the pivot on orbit and respects reset',()=>{
  for(const binding of [{button:2},{shiftKey:true},{ctrlKey:true},{metaKey:true}]){
    const {p,send,controls,canvas}=fixture()
    send('pointerdown',650,430,binding)
    send('pointermove',698,442)
    assert.ok(Math.abs(p.aim[0]+.12)<1e-12&&Math.abs(p.aim[1]+.48)<1e-12)
    const pivot=[...p.aim]
    assert.equal(p.range,7)
    send('pointerup',698,442)
    send('pointerdown',700,420)
    send('pointermove',730,430)
    assert.ok(p.yaw<0&&p.pitch>0)
    assert.deepEqual(p.aim,pivot)
    const last={...p}
    controls.cancel()
    send('pointermove',100,200)
    assert.deepEqual(p,last)
    controls.dispose()
    assert.equal(canvas.style.touchAction,'auto')
    send('wheel',300,110,{deltaY:200})
    assert.deepEqual(p,last)
  }
})

test('an off-center two-finger gesture keeps the same world point under the moving midpoint',()=>{
  const {send,p}=fixture()
  const touch=(type,id,x,y)=>send(type,x,y,{pointerId:id,pointerType:'touch'})
  touch('pointerdown',1,700,430)
  touch('pointerdown',2,800,430)
  // From x=750, span=100 to x=775, span=200 and down 30.
  touch('pointermove',1,675,460)
  touch('pointermove',2,875,460)
  assert.ok(Math.abs(p.range-3.5)<1e-12)
  assert.ok(Math.abs(p.size-2.6)<1e-12)
  assert.ok(Math.abs(p.aim[0]+.15)<1e-12)
  assert.ok(Math.abs(p.aim[1]-.375)<1e-12)
  assert.equal(p.yaw,0)
  touch('pointercancel',2,875,460)
  touch('pointermove',1,685,460)
  assert.ok(Math.abs(p.yaw+2*Math.PI*10/520)<1e-12)
  touch('lostpointercapture',1,685,460)
  const last={...p}
  touch('pointermove',1,885,460)
  assert.deepEqual(p,last)
})

test('focus ignores the letterbox and a dolly preserves vertical field of view',()=>{
  const {p,picks,send}=fixture()
  send('dblclick',650,108)
  send('dblclick',950,300)
  assert.deepEqual(picks,[[.5,.5]])
  send('pointerdown',650,430,{button:1})
  send('pointermove',650,403)
  assert.ok(p.range<7)
  send('pointerup',650,403)
  const old=p.range
  assert.equal(send('wheel',650,403,{deltaMode:1,deltaY:2}),false)
  assert.ok(p.range>old)
  assert.ok(Math.abs(p.size/p.range-5.2/7)<1e-12)
  send('keydown',0,0,{key:'ArrowLeft'})
  assert.ok(Math.abs(p.aim[1]-8*p.size/520)<1e-12)
})

test('wheel zoom anchors the 3D point under the cursor and falls back cleanly',()=>{
  const {p,send,axes}=fixture()
  // Cursor inside the letterboxed picture at (950, 300) -> offset (+300, -130).
  const before=worldUnderCursor(p,axes,950,300)
  send('wheel',950,300,{deltaMode:0,deltaY:-180})
  assert.ok(p.range<7)
  const after=worldUnderCursor(p,axes,950,300)
  for(let i=0;i<3;i++)assert.ok(Math.abs(after[i]-before[i])<1e-12)
  // Cursor in the top letterbox bar (650, 108) falls back to viewport center (aim unchanged).
  const aimBar=[...p.aim]
  send('wheel',650,108,{deltaMode:0,deltaY:120})
  assert.deepEqual(p.aim,aimBar)
  // Missing coordinates fall back to viewport center.
  const aimMissing=[...p.aim]
  send('wheel',undefined,undefined,{deltaMode:0,deltaY:-120})
  assert.deepEqual(p.aim,aimMissing)
  // Explicit zoomToCursor: false keeps aim fixed for off-center cursor.
  const centerOnly=fixture({zoomToCursor:false})
  centerOnly.send('wheel',950,300,{deltaMode:0,deltaY:-180})
  assert.ok(centerOnly.p.range<7)
  assert.deepEqual(centerOnly.p.aim,[0,0,0])
})

test('damping integrates smoothly via rAF, settles to 0 idle GPU, and invokes onSettle once',()=>{
  const f=fixture({damping:true,dampingFactor:.2})
  f.send('pointerdown',650,430)
  f.send('pointermove',702,456)
  // Deferred until animation frame.
  assert.equal(f.p.yaw,0)
  assert.equal(f.rafCount,1)
  assert.equal(f.settles,0)
  f.stepFrame()
  const expectedYaw=-52*2*Math.PI/520,expectedPitch=26*2*Math.PI/520
  assert.ok(Math.abs(f.p.yaw-expectedYaw*.2)<1e-12)
  assert.ok(Math.abs(f.p.pitch-expectedPitch*.2)<1e-12)
  // While pointer is still held, finish coasting to rest: rAF stops (0% idle) without premature settle.
  const holdFrames=f.flushFrames()
  assert.ok(holdFrames>1&&holdFrames<200)
  assert.equal(f.rafCount,0)
  assert.equal(f.settles,0)
  assert.ok(Math.abs(f.p.yaw-expectedYaw)<1e-12)
  assert.ok(Math.abs(f.p.pitch-expectedPitch)<1e-12)
  // Releasing pointer fires onSettle immediately once.
  f.send('pointerup',702,456)
  assert.equal(f.settles,1)
  assert.equal(f.rafCount,0)

  // Flick and release while still moving: coasts after pointerup, then settles once.
  f.send('pointerdown',650,430,{button:2})
  f.send('pointermove',698,442)
  f.send('pointerup',698,442)
  assert.equal(f.settles,1)
  assert.equal(f.rafCount,1)
  const panFrames=f.flushFrames()
  assert.ok(panFrames>1&&panFrames<200)
  assert.equal(f.rafCount,0)
  assert.equal(f.settles,2)
  assert.ok(Math.abs(f.p.aim[0]+.12)<1e-12&&Math.abs(f.p.aim[1]+.48)<1e-12)

  // Damped zoom-to-cursor preserves the world point under the cursor on every single frame!
  const target=worldUnderCursor(f.p,f.axes,950,300)
  f.send('wheel',950,300,{deltaMode:0,deltaY:-200})
  let zoomFrames=0
  while(f.rafCount){
    f.stepFrame()
    zoomFrames++
    const cur=worldUnderCursor(f.p,f.axes,950,300)
    for(let i=0;i<3;i++)assert.ok(Math.abs(cur[i]-target[i])<1e-11)
  }
  assert.ok(zoomFrames>1&&zoomFrames<200)
  assert.equal(f.settles,3)
})

test('cancel, dblclick focus, and blur cleanly stop active damping loops',()=>{
  const f=fixture({damping:true,dampingFactor:.15})
  f.send('wheel',650,430,{deltaMode:0,deltaY:-200})
  assert.equal(f.rafCount,1)
  f.stepFrame()
  const snap={...f.p}
  // Programmatic cancel (reset/select) cancels rAF and does NOT fire stale onSettle.
  f.controls.cancel()
  assert.equal(f.rafCount,0)
  assert.equal(f.settles,0)
  assert.equal(f.stepFrame(),0)
  assert.deepEqual(f.p,snap)

  // Double-click focus cancels lingering coast velocity before focusing.
  f.send('wheel',650,430,{deltaMode:0,deltaY:-200})
  assert.equal(f.rafCount,1)
  f.send('dblclick',950,300)
  assert.equal(f.rafCount,0)
  assert.deepEqual(f.picks,[[.5,.5]])

  // Window blur mid-drag cancels pointers and rAF and settles so Cinema doesn't stay stuck Moving.
  f.send('pointerdown',650,430)
  f.send('pointermove',700,450)
  f.stepFrame()
  f.defaultView.dispatchEvent(new Event('blur'))
  assert.equal(f.rafCount,0)
  assert.equal(f.settles,1)
  const afterBlur={...f.p}
  f.send('pointermove',800,500)
  assert.deepEqual(f.p,afterBlur)
})

test('macOS trackpad pinch zooms to cursor while 2-finger scroll pans without breaking mouse wheel',()=>{
  // Default trackpadPan: 'auto'
  const f=fixture()
  // 1. Trackpad pinch (ctrlKey: true, deltaMode: 0) zooms to cursor with native pinch gain.
  const pin=worldUnderCursor(f.p,f.axes,850,350)
  f.send('wheel',850,350,{ctrlKey:true,deltaMode:0,deltaX:0,deltaY:-25})
  assert.ok(f.p.range<7)
  assert.ok(Math.abs(f.p.range-7*Math.exp(.008*-25))<1e-12)
  const pinAfter=worldUnderCursor(f.p,f.axes,850,350)
  for(let i=0;i<3;i++)assert.ok(Math.abs(pinAfter[i]-pin[i])<1e-12)

  // 2. Standard vertical mouse wheel (deltaMode: 1, deltaX: 0) still zooms!
  const beforeWheel=f.p.range
  f.send('wheel',650,430,{ctrlKey:false,deltaMode:1,deltaX:0,deltaY:3})
  assert.ok(f.p.range>beforeWheel)

  // 3. 2-finger trackpad pan (deltaMode: 0, deltaX !== 0) pans in 2D without changing range!
  const rangeBeforePan=f.p.range,aimBeforePan=[...f.p.aim]
  f.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:-48,deltaY:-12})
  assert.equal(f.p.range,rangeBeforePan)
  assert.notDeepEqual(f.p.aim,aimBeforePan)
  // Horizontal-only 2-finger swipe (deltaY === 0) also pans!
  const aimH=[...f.p.aim]
  f.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:-20,deltaY:0})
  assert.equal(f.p.range,rangeBeforePan)
  assert.notDeepEqual(f.p.aim,aimH)
  // Trailing vertical inertia frame immediately after horizontal pan stays in pan mode (no zoom glitch!).
  const aimTrail=[...f.p.aim]
  f.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:0,deltaY:-6})
  assert.equal(f.p.range,rangeBeforePan)
  assert.notDeepEqual(f.p.aim,aimTrail)

  // 4. Explicit trackpadPan: true -> non-ctrl vertical scroll pans; ctrlKey pinch still zooms!
  const tp=fixture({trackpadPan:true})
  tp.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:0,deltaY:-20})
  assert.equal(tp.p.range,7)
  assert.notDeepEqual(tp.p.aim,[0,0,0])
  tp.send('wheel',650,430,{ctrlKey:true,deltaMode:0,deltaX:0,deltaY:-20})
  assert.ok(tp.p.range<7)

  // 5. Explicit trackpadPan: false -> horizontal-only ignored, vertical zooms.
  const classic=fixture({trackpadPan:false})
  classic.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:-30,deltaY:0})
  assert.deepEqual(classic.p.aim,[0,0,0])
  assert.equal(classic.p.range,7)
  classic.send('wheel',650,430,{ctrlKey:false,deltaMode:0,deltaX:-30,deltaY:100})
  assert.ok(classic.p.range>7)
})

test('near plane shrinks on zoom-in and restores gracefully on zoom-out without ratcheting',()=>{
  const f=fixture({minDistance:.006,maxDistance:24})
  assert.equal(f.p.near,.25)
  // Zoom in deeply via repeated wheel steps.
  for(let i=0;i<14;i++)f.send('wheel',650,430,{deltaMode:0,deltaY:-240})
  assert.ok(f.p.range<.05)
  assert.ok(f.p.near<=f.p.range*.04+1e-12&&f.p.near<.002)
  // Zoom back out the exact same number of steps -> range returns to 7 and near restores to 0.25!
  for(let i=0;i<14;i++)f.send('wheel',650,430,{deltaMode:0,deltaY:240})
  assert.ok(Math.abs(f.p.range-7)<1e-9)
  assert.ok(Math.abs(f.p.near-.25)<1e-9)
  // Zoom further out -> near grows proportionally, bounded by range * 0.04.
  for(let i=0;i<3;i++)f.send('wheel',650,430,{deltaMode:0,deltaY:240})
  assert.ok(f.p.range>14)
  assert.ok(f.p.near>.25&&f.p.near<=f.p.range*.04+1e-12)

  // Tight authored near plane (cockpit Deck-like): preserves tight near at authored range and restores cleanly.
  const deck=fixture({poseInit:{range:.188,size:.259,near:.0025},minDistance:.006,maxDistance:24})
  for(let i=0;i<4;i++)deck.send('wheel',650,430,{deltaMode:0,deltaY:-240})
  assert.ok(deck.p.near<.0025)
  for(let i=0;i<4;i++)deck.send('wheel',650,430,{deltaMode:0,deltaY:240})
  assert.ok(Math.abs(deck.p.range-.188)<1e-9)
  assert.ok(Math.abs(deck.p.near-.0025)<1e-9)

  // External camera cut resets near tracking cleanly.
  Object.assign(deck.p,{range:7,size:5.2,near:.25})
  deck.send('wheel',650,430,{deltaMode:0,deltaY:-240})
  deck.send('wheel',650,430,{deltaMode:0,deltaY:240})
  assert.ok(Math.abs(deck.p.near-.25)<1e-9)
})

test('shift-arrows mode avoids ArrowLeft/ArrowRight focus conflict and supports WASD + roll',()=>{
  const f=fixture({keys:'shift-arrows'})
  // Plain ArrowLeft/ArrowRight are NOT consumed (neither preventDefault nor stopPropagation).
  const plain=Object.assign(new Event('keydown',{cancelable:true}),{key:'ArrowLeft',code:'ArrowLeft',shiftKey:false})
  let stopped=false
  plain.stopPropagation=()=>{stopped=true}
  assert.equal(f.canvas.dispatchEvent(plain),true)
  assert.equal(stopped,false)
  assert.deepEqual(f.p.aim,[0,0,0])

  // Shift+ArrowLeft DOES pan and stops propagation.
  const shifted=Object.assign(new Event('keydown',{cancelable:true}),{key:'ArrowLeft',code:'ArrowLeft',shiftKey:true})
  shifted.stopPropagation=()=>{stopped=true}
  assert.equal(f.canvas.dispatchEvent(shifted),false)
  assert.equal(stopped,true)
  assert.ok(Math.abs(f.p.aim[1]-32*f.p.size/520)<1e-12)

  // WASD pans cleanly.
  const aimAfterShift=[...f.p.aim]
  f.send('keydown',0,0,{key:'d',code:'KeyD'})
  assert.ok(Math.abs((f.p.aim[1]-aimAfterShift[1])+8*f.p.size/520)<1e-12)

  // Q/E and Alt+drag roll camera when pose.roll is finite.
  const roll0=f.p.roll
  f.send('keydown',0,0,{key:'q',code:'KeyQ'})
  assert.ok(Math.abs(f.p.roll-(roll0+.05))<1e-12)
  f.send('keydown',0,0,{key:'e',code:'KeyE'})
  assert.ok(Math.abs(f.p.roll-roll0)<1e-12)
  f.send('pointerdown',650,430,{altKey:true})
  f.send('pointermove',702,430)
  assert.ok(Math.abs(f.p.roll-(roll0+52*2*Math.PI/520))<1e-12)
  f.send('pointerup',702,430)

  // Camera without roll (viewer.mjs style) safely ignores Q/E and Alt+drag without NaN.
  const noRoll=fixture({keys:'shift-arrows',poseInit:{roll:undefined}})
  noRoll.send('keydown',0,0,{key:'q',code:'KeyQ'})
  assert.equal(noRoll.p.roll,undefined)
  noRoll.send('pointerdown',650,430,{altKey:true})
  noRoll.send('pointermove',700,430)
  assert.equal(noRoll.p.roll,undefined)
  assert.ok(noRoll.p.yaw<0)
})

test('damping stops immediately at pitch and distance limits without spinning rAF',()=>{
  const f=fixture({damping:true,dampingFactor:.2,minDistance:7,maxDistance:7,poseInit:{pitch:Math.PI/2-.0001}})
  f.send('wheel',650,430,{deltaMode:0,deltaY:-200})
  assert.equal(f.rafCount,1)
  f.stepFrame()
  assert.equal(f.rafCount,0)
  assert.equal(f.settles,0)
  assert.equal(f.p.range,7)
  // Dragging further past +pitch clamp also exits immediately on frame 1.
  f.send('pointerdown',650,430)
  f.send('pointermove',650,460)
  f.stepFrame()
  assert.equal(f.rafCount,0)
  f.send('pointerup',650,460)
  assert.equal(f.settles,0)
})

test('non-damped mode fires onSettle on pointerup and after wheel settleDelay',async()=>{
  const f=fixture({damping:false,settleDelay:15})
  // Click without moving does not spuriously settle.
  f.send('pointerdown',650,430)
  f.send('pointerup',650,430)
  assert.equal(f.settles,0)
  // Drag then release settles immediately on pointerup.
  f.send('pointerdown',650,430)
  f.send('pointermove',680,430)
  assert.equal(f.settles,0)
  f.send('pointerup',680,430)
  assert.equal(f.settles,1)
  // Wheel settles once after settleDelay.
  f.send('wheel',650,430,{deltaMode:0,deltaY:-100})
  assert.equal(f.settles,1)
  await new Promise(r=>setTimeout(r,35))
  assert.equal(f.settles,2)
  // Cancel suppresses pending wheel settle.
  f.send('wheel',650,430,{deltaMode:0,deltaY:100})
  f.controls.cancel()
  await new Promise(r=>setTimeout(r,35))
  assert.equal(f.settles,2)
})

test('orbitControls.toString() is completely self-contained for offline HTML packing',()=>{
  const standalone=new Function('return '+orbitControls.toString())()
  const canvas=Object.assign(new EventTarget(),{
    width:1200,height:600,style:{touchAction:'auto'},ownerDocument:{defaultView:new EventTarget()},
    getBoundingClientRect:()=>({left:0,top:0,width:1200,height:600}),
    focus(){},setPointerCapture(){},hasPointerCapture(){return true},releasePointerCapture(){}
  })
  const p={size:4,range:6,near:.2,aim:[0,0,0],yaw:0,pitch:0,roll:0}
  const nav=standalone(canvas,{
    pose:()=>p,axes:()=>[[0,0,-1],[1,0,0],[0,1,0]],change:q=>Object.assign(p,q),
    keys:'shift-arrows',trackpadPan:'auto'
  })
  canvas.dispatchEvent(Object.assign(new Event('wheel',{cancelable:true}),{clientX:900,clientY:150,deltaMode:0,deltaY:-100}))
  assert.ok(p.range<6)
  assert.ok(p.aim[0]>0&&p.aim[1]>0)
  nav.dispose()
})
