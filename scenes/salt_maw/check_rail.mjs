// Verify the principal ray and bed clearance at every distinct pose.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
const {read,shot,report}=tables('railproof')
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const results=[]
function check(label,points){
 const {live:p,t}=shot(label,'ViewFrame'),f=read(label,'ViewFrame')
 const axis=i=>f.slice(i,i+3)
 const x=axis(4),y=axis(8),z=axis(12)
 assert(f.every(Number.isFinite)&&f[19]===0)
 const o=axis(0).map((v,k)=>v+z[k]*f[3]*f[7])
 const floor=ground(points,o[0],o[2])
 assert(floor!==null,'Unmeasured terrain at '+label)
 const clearance=o[1]-floor,error=Math.abs(o[1]-p.eye_m)
 const orthogonal=Math.max(...[x,y,z].map(a=>Math.abs(dot(a,a)-1)),Math.abs(dot(x,z)),Math.abs(dot(x,y)),Math.abs(dot(y,z)))
 results.push({label,t,height:o[1],clearance,error,orthogonal})
}
for(let j=0;j<6;j++){
 const shape=read('Face'+j,'Shell')
 for(const side of ['Face','Left','Right'])check(side+j,shape)
}
for(let j=0;j<4;j++)check('Coat'+j,read('Coat'+j,'Shell'))
const rail=read('Face2','ViewFrame'),free=read('Free','ViewFrame')
for(let j=0;j<4;j++)assert.equal(rail[j],free[j])
const unavailable=read('Out of reach','ViewFrame')
assert(unavailable.every(Number.isFinite)&&unavailable[19]===3&&unavailable[13]===1)
report(results)
assert(results.every(r=>r.orthogonal<.000003&&r.error<.00005&&r.clearance>3))
