// Build the complete contact field from raw unloaded world positions.
// Then reconstruct the signed transfer on each undirected edge.
import {tables} from './tables.mjs'
import {bed,smooth} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,same,shot,report}=tables('scoopproof')
const size=3072,levels=313,rows=size*levels
const bare=read('Unloaded','SandPatch'),held=read('Main','SandPatch')
const jaw=read('Main','JawPrint'),pressure=read('Main','Pressure',Uint32Array)
const cells=read('Main','ForcedGrid',Int32Array),land=read('Main','LandingGrid',Uint32Array)
const load=shot('Main','JawPrint').live.jaw_load
const force=new Uint32Array(rows)
assert.equal(jaw.length,4*109*2880)
for(const f of ['LandingGrid','Sources'])same('Unloaded','Main',f)
for(const f of ['Pressure','JawPrint','SandPatch'])for(const label of ['Strain','Again'])same('Main',label,f)
for(const f of ['Pressure','AirGrains'])same('Main','Turn',f)
same('Again','Main','AirGrains')
same('Lighter','Main','JawPrint')
assert(read('Unloaded','Pressure',Uint32Array).every(x=>x===0))
let miss=0,n=0,peakGap=0,contacts=0,first=13,last=0
for(let j=0;j<jaw.length;j+=4){
 const tick=156+Math.floor(j/(4*2880)),t=tick/24
 const x=jaw[j],y=jaw[j+1],z=jaw[j+2],d=jaw[j+3]
 const measured=bed(bare,tick,x,z)-y
 miss=Math.max(miss,Math.abs(measured-d))
 n++
 if(d<=0)continue
 contacts++
 first=Math.min(t,first)
 last=Math.max(t,last)
 peakGap=Math.max(d,peakGap)
 const px=(x+8)/1.5+31.5,pz=z/1.5+23.5
 const envelope=smooth((t-6.76)/.36)-smooth((t-9.91)/.72)
 const depth=-2.4*Math.expm1(-d/2.4)
 for(let i=-1;i<=1;i++)for(let k=-1;k<=1;k++){
    const a=Math.round(px)+i,b=Math.round(pz)+k
    if(a<0||a>=64||b<0||b>=48)continue
    const dist=1.5*Math.hypot(a-px,b-pz)
    const key=tick*size+b*64+a
    force[key]=Math.max(force[key],Math.round(8192*2.25*load*depth*envelope*(1-smooth((dist-.43)/1.78))))
 }
}
const lighter=read('Lighter','Pressure',Uint32Array)
const delta=i=>pressure[i]-pressure[i-size]
let maxForce=0,work=0,scaleError=0,maxDeviation=0,rise=0,fall=0,balance=0,displaced=0,half=0,residual=0
let riseTime=0,deepTime=0
for(let tick=0;tick<levels;tick++){
 let change=0,up=0,cost=0
 for(let j=0;j<size;j++){
   const i=tick*size+j
   const v=pressure[i],d=held[2*i]-bare[2*i]
   maxForce=Math.max(maxForce,v/65536)
   maxDeviation=Math.max(maxDeviation,Math.abs(v-force[i]))
   scaleError=Math.max(scaleError,Math.abs(.5*v-lighter[i]))
   change+=d*2.25
   up+=Math.max(0,d)*2.25
   if(d>rise){rise=d;riseTime=tick/24}
   if(d<fall){fall=d;deepTime=tick/24}
   assert.equal(land[i],cells[2*i])
   const transfer=cells[2*i+1]
   let expect=0
   if(tick>=156&&tick<=306){
      const col=j%64,row=Math.floor(j/64)
      for(let a=-2;a<=2;a+=2)for(let b=-2;b<=2;b+=2){
         if(col+a<0||col+a>=64||row+b<0||row+b>=48)continue
         expect+=delta(i+a+64*b)-delta(i)
      }
   }
   assert.equal(transfer,expect)
   cost+=transfer
   work+=Math.max(0,transfer)/65536
 }
 balance=Math.max(balance,Math.abs(change))
 displaced=Math.max(displaced,up)
 residual=up
 assert.equal(cost,0)
}
const stress=['Short','Lighter','Main','Long'].map(label=>{
 const field=read(label,'Pressure',Uint32Array)
 const sum=field.reduce((a,b)=>a+b,0)
 if(label==='Lighter')half=sum
 return {label,sum,active:field.filter(x=>x>0).length}
})
const plume=read('Main','AirGrains')
let hopping=0
for(let i=147456;i<221184;i++)if(plume[8*i+3]>0)hopping++
const check={n,miss,contacts,peakGap,first,last,stress,maxForce,maxDeviation,scaleError,work,rise,riseTime,fall,deepTime,balance,displaced,residual,hopping}
report(check)
assert(miss<.0002&&maxDeviation<=1&&scaleError<=.5&&maxForce<=.56702)
assert(half>0&&hopping>0&&stress[0].sum<half&&stress[3].sum>2*half)
assert(rise>.15&&fall<-.4&&balance<.002)
