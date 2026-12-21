import {tables} from './tables.mjs'
import './grain_path.js'
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const {abs,hypot,max,min}=Math
function test(set,name,steps,positions){
 const {read,shot}=tables(set)
 const source=read(name,'Sources'),channels=read(name,'Channels')
 const path=grainPath(source,channels,shot(name,'Passage').live)
 if(set==='cinemaproof'){
   const earlier=tables('portproof').read('Draw','Sources')
   assert.deepEqual(source,earlier)
   assert.equal(source.byteLength+channels.byteLength,1642512)
 }
 const report={set,name,lanes:[0,0,0],range:[Infinity,-Infinity],frames:[],close:0,wide:0}
 const examples=[[],[],[]]
 function inside(x,z,width){return abs(x+31)<.5*width&&abs(z-1)<.375*width}
 for(let j=0;j<path.n;j++){
   report.lanes[path.lane[j]]++
   const i=4*j,a=source[i+2],b=a+source[i+3]+path.span
   report.range[0]=min(report.range[0],a)
   report.range[1]=max(report.range[1],b)
   if(inside(source[i],source[i+1],28))report.close++
   if(inside(source[i],source[i+1],56))report.wide++
   const t=shot(name,'Passage').t
   if(abs(t-(a+source[i+3]+.224))<.026&&inside(source[i],source[i+1],27))
      examples[path.lane[j]].push(j)
 }
 report.examples=examples.map(list=>list.toSorted((j,k)=>{
    const d=i=>hypot(source[4*i]+31.5,source[4*i+1]-1.1)
    return d(k)-d(j)
 }).slice(0,6))
 const out=new Float64Array(6)
 for(const label of steps){
   const {t}=shot(label,'Passage')
   const actual=read(label,'Passage'),sand=positions?read(label,'AirGrains'):null
   const states=[0,0,0,0],lanes=[0,0,0]
   let mismatch=0,channel=0,station=0,ratio=0,rho=0,plan=0,xyz=0,inner=0,visible=0
   for(let j=0;j<path.n;j++){
      const k=j*4,idx=8*(j+98304),phase=path.state(j,t)
      states[phase]++
      const active=phase===1||phase===2
      if((actual[k]>0)!==active)mismatch++
      if(!active)continue
      visible++
      const l=path.lane[j]
      lanes[l]++
      if(actual[k]!==l+1)channel++
      path.at(j,t,out)
      station=max(station,abs(actual[k+1]-out[3]))
      ratio=max(ratio,abs(actual[k+2]-out[5]))
      rho=max(rho,abs(actual[k+3]-out[4]))
      if(sand){
         assert(sand[idx+3]>0)
         const x=out[0]-sand[idx],z=out[2]-sand[idx+2]
         plan=max(plan,hypot(x,z))
         if(phase===2){
            inner++
            xyz=max(xyz,hypot(x,z,out[1]-sand[idx+1]))
         }
      }
   }
   report.frames.push({label,t,states,lanes,visible,inner,mismatch,channel,station,ratio,rho,plan,xyz})
 }
 return report
}
const checks=[test('cinemaproof','Draw',['Draw'],false),test('courseproof','Main',['Main','Previous','Late','Last'],true)]
const record=JSON.stringify(checks,null,2)
console.log(record)
writeFileSync(resolve(root,'cinemaproof','packets.json'),record)
for(const q of checks){
   assert.equal(q.close,48487)
   assert.equal(q.wide,49152)
   for(const r of q.frames){
      assert.equal(r.mismatch,0)
      assert.equal(r.channel,0)
      assert(r.station<.0005&&r.ratio<.00003&&r.rho<.00005)
      assert(r.plan<.0005&&r.xyz<.0005)
   }
}
assert.deepEqual(checks[0].frames[0].states,[10204,22346,15583,1019])
assert.deepEqual(checks[0].frames[0].lanes,[16005,4570,17354])
