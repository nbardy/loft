// A spatial Fourier coefficient detects a repeated contact offset in
// the half-metre cells. An angle test is independent of the cell size.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {bed} from './bank.mjs'
import {trail} from './intersection.mjs'
const {abs,hypot,sin,cos,PI,floor,max,min,exp}=Math
const before=tables('deflectproof')
const after=tables('partingproof')
function examine({read,shot}){
 const f=read('Ledger','Flights'),q=read('Ledger','Detour')
 const bank=read('Ledger','Scour')
 const {wind_x,wind_z}=shot('Ledger','Flights').live
 const impulse=read('Ledger','Impulse')
 let sx=0,cx=0,sz=0,cz=0,along=0,turns=0,worst=0,missing=0,last=0
 for(let i=0;i<49152;i++){
    const j=12*(98304+i),t=f[j+3],a=f[j+7]
    assert.equal(f[j+10],8)
    sx+=sin(f[j]*4*PI);cx+=cos(f[j]*4*PI)
    sz+=sin(f[j+2]*4*PI);cz+=cos(f[j+2]*4*PI)
    if(impulse[4*i+3]<0||a<=0)missing++
    let x=0,z=0
    for(let r=i;r<q.length/4;r+=49152){
       const dx=q[4*r]-x,dz=q[4*r+2]-z
       if(q[4*r+3]>.02){
          if(min(abs(dx),abs(dz))<.015*hypot(dx,dz))along++
          turns++;break
       }
       x=q[4*r];z=q[4*r+2]
    }
    const w=a-1.6*(1-exp(-a/1.6)),[dx,dy,dz]=trail(q,i,t,a)
    const u=f[j]+a*f[j+4]+wind_x*w+dx
    const y=f[j+1]+a*(f[j+5]-4.905*a)+dy
    const v=f[j+2]+a*f[j+6]+wind_z*w+dz
    const tick=floor(24*(t+a)),weight=24*(t+a)-tick
    const h=bed(bank,tick,u,v)*(1-weight)+bed(bank,tick+1,u,v)*weight
    worst=max(worst,abs(y-h));last=max(last,t+a)
 }
 const grid=read('Ledger','LandingGrid',Uint32Array)
 const debit=new Uint32Array(bank.buffer,bank.byteOffset,bank.length)
 let withdrawal=0
 for(let k=1;k<debit.length;k+=2)withdrawal+=debit[k]
 assert.equal(withdrawal,50331648)
 assert.equal(grid.reduce((x,y)=>x+y,0),150994944)
 return {axis:along/turns,along,turns,x:hypot(sx,cx)/49152,z:hypot(sz,cz)/49152,worst,last,missing}
}
const a=examine(before),b=examine(after)
after.report({a,b})
assert.deepEqual(before.read('Ledger','Flights').subarray(0,98304*12),after.read('Ledger','Flights').subarray(0,98304*12))
assert(b.x<.15&&b.axis<.06&&b.missing===0&&b.worst<.001&&b.last<13)
