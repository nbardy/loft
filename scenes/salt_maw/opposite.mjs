// Measure the broad direction across a ring where the eye meets it.
// This is independent of how many fine teeth a step in the ring has.
import {tables} from './tables.mjs'
import {dune} from './bank.mjs'
import {resolve} from 'node:path'
import {writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const {read,shot}=tables('neckprobe')
const name='Partial',chart=read(name,'Shell'),cam=read(name,'ViewFrame')
const {live,size}=shot(name,'ViewFrame')
const [w,h]=size.split('x').map(Number)
const dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0)
const minus=(a,b)=>a.map((v,i)=>v-b[i])
const unit=a=>a.map(x=>x/Math.hypot(...a))
const axes=k=>Array.from(cam.subarray(k,k+3))
const back=axes(12),right=axes(4),up=axes(8)
const eye=axes(0).map((x,i)=>x+back[i]*cam[3]*cam[7])
const at=i=>Array.from(chart.subarray(8*i,8*i+3))
const pts=Array.from({length:241*400},(_,i)=>{
  const p=at(i),d=minus(p,eye),depth=-dot(d,back)
  const j=i-i%241+(i%241+120)%240
  return [.5*w+h*cam[7]*dot(d,right)/depth,.5*h-h*cam[7]*dot(d,up)/depth,depth,
     ...p,...at(j),chart[8*i+5],Math.floor(i/241)]
})
const lines=[.41,.51,.62,.72,.81,.86,.89,.905]
const rows=lines.map(y=>({y:y*h,hits:[]}))
function tri(a,b,c){
 const A=pts[a],B=pts[b],C=pts[c]
 const x0=Math.max(0,Math.floor(Math.min(A[0],B[0],C[0])))
 const x1=Math.min(w,Math.ceil(Math.max(A[0],B[0],C[0])))
 const y0=Math.min(A[1],B[1],C[1])
 const y1=Math.max(A[1],B[1],C[1])
 if(y0>rows.at(-1).y||y1<rows[0].y)return
 const dx=B[0]-A[0],dy=B[1]-A[1],ex=C[0]-A[0],ey=C[1]-A[1],det=dx*ey-dy*ex
 for(const {y,hits} of rows){
    if(y<y0||y>y1)continue
    for(let x=x0;x<x1;x++){
       const i=((x+.5-A[0])*ey-(y-A[1])*ex)/det
       const j=((y-A[1])*dx-(x+.5-A[0])*dy)/det
       if(i<0||j<0||i+j>1)continue
       const z=1/((1-i-j)/A[2]+i/B[2]+j/C[2])
       if(hits[x]?.z<=z)continue
       const interp=k=>z*((1-i-j)*A[k]/A[2]+i*B[k]/B[2]+j*C[k]/C[2])
       const p=[3,4,5].map(interp)
       const n=unit(minus(p,[6,7,8].map(interp)))
       const v=unit(minus(eye,p))
       hits[x]={x,z,p,n,v,s:interp(9),row:interp(10),clearance:p[1]-dune(p[0],p[2])}
    }
 }
}
for(let j=0;j<399;j++)for(let i=0;i<240;i++){
  const a=241*j+i
  tri(a,a+1,a+241)
  tri(a+1,a+242,a+241)
}
const result=rows.map(({y,hits})=>{
 const surface=hits.filter(Boolean)
 assert(surface.length>25)
 const samples=[.015,.105,.25,.45,.65,.89,.98].map(t=>surface[Math.floor(surface.length*t)])
 const item=prop=>samples.map(p=>prop(p).toFixed(2)).join(' ')
 console.log((y/h).toFixed(3),'rows',item(p=>p.row),'height',item(p=>p.p[1]))
 console.log('  normals',samples.map(({n})=>n.map(x=>x.toFixed(2)).join(',')).join(' | '))
 return {y:y/h,hits:surface}
})
writeFileSync(resolve(process.env.OUT||'out/sandworm_atlas','neckprobe/opposite.json'),JSON.stringify({size,live,rows:result}))
