// The extra flex translates vertices linearly. Reconstruct an
// intermediate cast in double precision before bounding the whole
// interval up to that weight, including its interior area minimum.
import {tables} from './tables.mjs'
import {faces} from './shell_faces.mjs'
import assert from 'node:assert/strict'
const values=[]
function check(table,i){
   const base=table.read('Held '+i,'Shell')
   const moved=table.read('Tied '+i,'Shell')
   const time=table.shot('Tied '+i,'Shell').t
   assert.equal(time,table.shot('Held '+i,'Shell').t)
   const point=new Float64Array(8*139057)
   for(let j=416*241*8;j<point.length;j++)point[j]=base[j]+.62*(moved[j]-base[j])
   const limited=faces(base,point)
   const full=faces(base,moved)
   values.push({frame:24*time,limited,full})
}
for(let i=21;i<=29;i++)check(tables('mooringproof'+12*Math.floor(i/12)),i)
for(let i=0;i<52;i+=13){
   const table=tables('strainproof'+i)
   for(let j=i;j<i+13;j++)check(table,j)
}
const frames=values.map(a=>a.frame).sort((a,b)=>a-b)
assert.equal(new Set(frames).size,61)
for(let i=172;i<=220;i++)assert(frames.includes(i))
const lowest=k=>values.reduce((a,b)=>a[k].least<b[k].least?a:b)
const result={lowest:lowest('full'),limited:lowest('limited'),
   folds:values.filter(a=>a.full.least<=0).map(a=>a.frame),
   tested:values.reduce((a,b)=>a+b.full.tried,0),values}
tables('strainproof0').report(result)
assert(values.every(({limited})=>limited.least>0&&limited.minimum>0&&limited.turn>0))
