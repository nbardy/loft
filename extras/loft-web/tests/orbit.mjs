// Run with node --test extras/loft-web/tests/orbit.mjs. No GPU is required.
import assert from 'node:assert/strict'
import test from 'node:test'
import {orbitControls} from '../orbit.mjs'

function fixture(){
  const canvas=Object.assign(new EventTarget(),{
    width:2400,height:1040,style:{touchAction:'auto'},ownerDocument:{defaultView:new EventTarget()},
    // Centered, 1200 x 520 CSS pixels with 90 pixels of letterboxing.
    getBoundingClientRect:()=>({left:50,top:80,width:1200,height:700}),
    focus(){},setPointerCapture(){},hasPointerCapture(){return true},releasePointerCapture(){}
  })
  const p={size:5.2,range:7,near:.25,aim:[0,0,0],yaw:0,pitch:0,roll:Math.PI/2}
  const picks=[]
  const controls=orbitControls(canvas,{pose:()=>p,change:q=>Object.assign(p,q),
    axes:()=>[[0,0,-1],[0,1,0],[-1,0,0]],focus:(u,v)=>picks.push([u,v])})
  const send=(type,x,y,options={})=>canvas.dispatchEvent(Object.assign(new Event(type,{cancelable:true}),
    {pointerId:1,pointerType:'mouse',button:0,clientX:x,clientY:y,...options}))
  return {p,picks,controls,canvas,send}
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
