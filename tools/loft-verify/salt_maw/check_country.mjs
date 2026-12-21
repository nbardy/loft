import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
// Bound the support of the outlying dunes. Matching heights alone would
// miss a changed triangulation at the edge of the receiving patch.
const home=resolve(process.env.OUT||'out/sandworm_atlas','countryproof')
const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const bytes=i=>readFileSync(resolve(home,'ground'+i+'.bin'))
const shell=i=>{
 const b=bytes(i),v=new Float32Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
 assert(v.every(Number.isFinite))
 return v
}
const [area,free,stress]=[0,1,7].map(shell)
assert(bytes(0).equals(bytes(2)),'Camera motion moved the geometry')
assert(bytes(3).equals(bytes(4))&&bytes(5).equals(bytes(6)),'Scenery changed the landing history')
let width=0,depth=0,changed=0,floor=0
const xz=[]
for(let i=0;i<200322;i++){
 const k=8*i
 const inside=i<150721||(Math.abs(free[k]+8)<=49.5&&Math.abs(free[k+2])<=37.5)
 if(inside)floor++
 for(let j=k;j<k+8;j++)if(inside)assert(area[j]===free[j]&&stress[j]===free[j],'Changed the active surface')
 if(i<150721)continue
 width=Math.max(width,area[k])
 depth=Math.max(depth,-area[k+2])
 if(area[k+1]!==free[k+1])changed++
 if(area[k+2]>37&&area[k+2]<74)xz.push(area.slice(k,k+3))
}
const projection=({live:k,size})=>{
 const [w,h]=size.split('x').map(Number)
 const s=Math.sin,c=Math.cos,e=k.elevation,t=k.yaw
 const x=[c(t),0,-s(t)],y=[-s(t)*s(e),c(e),-c(t)*s(e)],z=[s(t)*c(e),s(e),c(t)*c(e)]
 const aim=[6,18,6].map((d,i)=>d+k.height*(k.pan*x[i]+k.rise*y[i]))
 const dot=(a,b)=>a.reduce((r,k,i)=>r+k*b[i],0)
 const result=[]
 for(const col of [.04,.18,.38,.53,.75,.97]){
  let top=1,point=null
  for(const p of xz){
   const d=p.map((v,i)=>v-aim[i])
   const zoom=1.95/(1.95*k.height-dot(z,d))
   if(zoom<=0||Math.abs(.5+zoom*dot(d,x)*h/w-col)>.019)continue
   const v=.5-zoom*dot(d,y)
   if(v<top){top=v;point=Array.from(p)}
  }
  result.push({col,top,point})
 }
 return result
}
const marks=[0,2].map(i=>projection(jobs[i].args))
const rise=marks[0][0].top-marks[1][0].top
console.log({width,depth,changed,floor,rise})
console.table(marks[0])
console.table(marks[1])
assert(width>390&&depth>360&&changed>5000&&rise>.03&&rise<.085)
writeFileSync(resolve(home,'profile.json'),JSON.stringify({width,depth,changed,floor,rise,marks},null,2))
