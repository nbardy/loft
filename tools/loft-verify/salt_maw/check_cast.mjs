// The same rise must feed both stories. The second half of the body
// score and the sand receipts diverge, the early anatomy must match.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,report}=tables('kinproof')
const {max,abs,floor,hypot}=Math
const sum=a=>a.reduce((s,x)=>s+x,0)
const heads=['Saddle','Trowel','Long','Barb','Basin','Keel']
const anatomy=[]
for(const t of [1.623,2.438,3.924,4.49]){
 const a=read('Feed '+t,'Shell'),b=read('Dive '+t,'Shell')
 let jaw=0,land=0,normal=0,where=-1
 for(let i=0;i<200322;i++){
    const k=8*i,gap=hypot(a[k]-b[k],a[k+1]-b[k+1],a[k+2]-b[k+2])
    if(i>=150721)land=max(land,gap)
    else{
      if(gap>jaw){jaw=gap;where=i}
      for(let j=3;j<8;j++)normal=max(normal,abs(a[k+j]-b[k+j]))
    }
 }
 anatomy.push({t,jaw,where,normal,land})
}
const rows=heads.map(name=>{
 const a='Feed '+name,b='Dive '+name
 const food=read(a,'Meal'),c=read(a,'Correction')
 let packets=0,retained=0,raw=0,total=0
 for(let j=0;j<512;j++){
    packets+=food[4*j]/256
    raw+=food[4*j+1]
    total+=food[4*j+3]
 }
 assert(read(b,'Meal').every(x=>x===0))
 const feed=read(a,'BurrowPlan'),dive=read(b,'BurrowPlan')
 let lock=0,together=0,tension=0,count=0
 for(let i=1;i<314;i++){
    if(feed[12*i+9]===1)lock++
    if(i<=110)for(let j=0;j<12;j++)together=max(together,abs(feed[i*12+j]-dive[i*12+j]))
 }
 for(const r of read(a,'Tension')){tension=max(tension,abs(r));if(abs(r)>.001)count++}
 const ledgers=[a,b].map(tag=>{
   const grid=read(tag,'LandingGrid',Uint32Array)
   return {volume:sum(grid)*1360/100663296,exported:sum(grid.subarray(961536))*1360/100663296}
 })
 const e=read(b,'BankError'),s=7*4*49152
 const fit=[0,1,2].map(d=>{
    const v=Float32Array.from({length:d?49152:23040},(_,i)=>abs(e[s+4*i+d])).sort()
    return [v[floor(.95*v.length)],v[v.length-1]]
 })
 const g=read(a,'Girth')
 for(let j=0;j<257;j++)retained+=g[8*j+7]
 return {name,lock,together,tension,count,packets,raw,total,retained,residual:c[1],ledgers,fit}
})
report({anatomy,rows})
console.table(rows.map(r=>({head:r.name,lock:r.lock,together:r.together,tension:r.tension,count:r.count,
 packets:r.packets,retained:r.retained,dive95:r.fit[2][0],diveMax:r.fit[2][1]})))
for(const r of rows){
 assert(r.lock>50&&r.tension>0&&r.count>100)
 assert(r.packets===49152&&abs(r.total-780)<.003&&abs(r.raw-780)<.003)
 assert(abs(r.residual)<.003&&r.ledgers[0].volume===1360&&r.ledgers[1].volume===2040)
}
for(const v of anatomy)assert(v.jaw<.0004&&v.normal<.0001)
