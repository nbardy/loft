// A plane fit that hits with the wrong end, an arc that misses its
// centre while twisting or history that slides after a seek.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {measure} from './geometry.mjs'
const {read,shot,same,report}=tables('bearingproof')
for(const f of ['BurrowPlan','BurrowSpine','JawPrint','Pressure','Shell'])same('Main','Again',f)
for(const f of ['BurrowSpine','JawPrint','Pressure'])same('Main','Turn',f)
same('Down','Dive','BurrowSpine')
same('Main','Bare','LandingGrid')
const base=read('Bare','BurrowSpine')
const main=read('Main','BurrowSpine')
assert.equal(main.length,322*314*12)
assert.deepEqual(read('Main','BurrowPlan'),main.subarray(321*314*12))
assert.deepEqual(main.subarray(321*12,321*122*12),base.subarray(321*12,321*122*12))
const shell=read('Main','Shell')
const chart=measure(shell.buffer.slice(shell.byteOffset,shell.byteOffset+shell.byteLength),shot('Main','Shell'))
const delta=(a,b)=>a.map((x,i)=>x-b[i])
function track(label){
  const spine=read(label,'BurrowSpine')
  assert(spine.every(Number.isFinite))
  let lockError=0,live=0,step=0,radius=Infinity,maximum=0,speed=0,jerk=0,at=0,jump=0
  let target,velocity,accel,observed=0
  const sync=321*(1+Math.round(shot(label,'BurrowSpine').t*24))*12
  const samples=[]
  const trace=[]
  for(let i=0;i<321*12;i++)live=Math.max(live,Math.abs(spine[i]-spine[i+sync]))
  for(let tick=0;tick<=312;tick++){
    const k=(321*314+tick+1)*12
    const length=spine[k],stroke=spine[k+10],locked=spine[k+9]>.99999
    const start=321*12*(tick+1)
    maximum=Math.max(maximum,length)
    for(let i=1;i<=320;i++){
      const j=start+12*i
      const dx=spine[j]-spine[j-12],dy=spine[j+1]-spine[j-11],dz=spine[j+2]-spine[j-10]
      step=Math.max(step,Math.abs(.25-Math.hypot(dx,dy,dz)))
      if(tick>120)radius=Math.min(radius,1/Math.hypot(spine[j+7],spine[j+11]))
    }
    const end=start+320*12
    const atHead=q=>[0,1,2].map(i=>spine[end+i]+(length+q-80)*spine[end+4+i])
    const aim=atHead(stroke)
    const root=atHead(0)
    if(locked){
      lockError=Math.max(lockError,Math.hypot(aim[0]+31.5,aim[2]-1.1))
      observed++
    }
    if(tick>121){
      const v=delta(root,target)
      const a=velocity&&delta(v,velocity)
      if(tick>125){
        const j=delta(a,accel)
        if(jerk<Math.hypot(...j)){jerk=Math.hypot(...j);at=tick/24}
        jump=Math.max(jump,Math.hypot(...a))
        speed=Math.max(speed,24*Math.hypot(...v))
      }
      accel=a
      velocity=v
    }
    target=root
    if(tick%6===0&&tick>=138&&tick<=270)trace.push([tick/24,length,...spine.slice(k+1,k+4),root[1],aim[1]])
  }
  return {label,step,live,maximum,lockError,observed,radius,speed,jerk,at,jump,trace}
}
function contacts(label){
  const jaw=read(label,'JawPrint')
  assert(jaw.every(Number.isFinite))
  let peak=0,load=0,first=13,last=0,count=0,where=0,feet=0
  const depths=[]
  for(let tick=156;tick<=264;tick++){
    let max=0,sites=[0,0,0]
    for(let i=0;i<2880;i++){
      const k=((tick-156)*2880+i)*4
      max=Math.max(max,jaw[k+3])
      const lobe=Math.floor(((i%240)+129+40)%240/80)
      sites[lobe]=Math.max(sites[lobe],jaw[k+3])
      if(jaw[k+3]>0){count++;load+=jaw[k+3]}
    }
    if(sites.every(x=>x>.05))feet++
    if(max>peak){peak=max;where=tick/24}
    if(max>.25){first=Math.min(first,tick/24);last=tick/24}
    if(tick%3===0)depths.push([tick/24,max,...sites])
  }
  return {label,peak,where,first,last,count,feet,load,depths}
}
const body=['Main','Short','Long','Unturned'].map(track)
const bite=['Bare','Main','Short','Long','Low','High','Unturned'].map(contacts)
report({chart,body,bite})
for(const a of body){
  assert(a.maximum<80&&a.step<.0001&&a.live<.001)
  assert(a.lockError<.003&&a.observed>50)
}
for(const b of bite.slice(1,4))assert(b.peak<3&&b.last-b.first>1)
assert(bite[4].load<bite[1].load&&bite[5].load>bite[1].load)
