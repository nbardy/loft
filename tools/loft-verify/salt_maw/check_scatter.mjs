import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','sheetproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const bytes=i=>readFileSync(resolve(dir,jobs[i].args.out.replace('.webp','.bin')))
const count=240*144
function read(i,n=4){
 const b=bytes(i)
 const data=new Float32Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength))
 assert.equal(data.length,n*count)
 assert(data.every(Number.isFinite))
 return data
}
function summary(points,field) {
 const sum=[0,0,0],lo=[1e6,1e6,1e6],hi=[0,0,0],squared=[0,0,0]
 for(let i=0;i<count;i++){
  const area=points[8*i+3]
  assert(area>0)
  for(let c=0;c<3;c++){
    const x=field===points?points[8*i+4+c]:field[4*i+c]
    sum[c]+=area*x
    squared[c]+=area*x*x
    lo[c]=Math.min(lo[c],x);hi[c]=Math.max(hi[c],x)
  }
 }
 return {sum,squared,lo,hi}
}
function check(before,after){
 return before.sum.map((value,c)=>{
  const delta=Math.abs(after.sum[c]-value)/Math.max(1e-10,value)
  assert(delta<.00002,'Power drift '+delta)
  assert(after.lo[c]>=before.lo[c]-1e-6&&after.hi[c]<=before.hi[c]+1e-6)
  assert(after.squared[c]<=before.squared[c]+1e-6)
  return delta
 })
}
// Independently compute the Gaussian receiver and each neighbouring
// denominator, including the wrap at column 239 and sealed end rows.
function verify(points,rim,blur,radius){
 let error=0
 const p=i=>points.subarray(8*i,8*i+3)
 const dist=(a,b)=>Math.hypot(...p(a).map((x,c)=>x-p(b)[c]))
 for(const ring of [true,false])for(const [c,r] of [radius,.51*radius,.27*radius].entries()){
   const neighbours=i=>{
     const out=[]
     for(const step of [-1,1]){
       let gap=0,j=i
       for(let k=1;k<=40;k++){
         const h=ring?i-i%240+(i%240+k*step+240)%240:i+240*k*step
         if(h<0||h>=count)break
         gap+=dist(j,h);j=h
         if(gap>4*radius)break
         out.push([j,Math.exp(-.5*(gap/r)**2)])
       }
     }
     return out
   }
   const den=i=>neighbours(i).reduce((sum,[j,w])=>sum+points[8*j+3]*w,points[8*i+3])
   const src=i=>ring?points[8*i+4+c]:rim[4*i+c]
   const dst=ring?rim:blur
   for(const i of [0,1,239,240,562,4311,4958,5107,6437,9162,14357,34559]){
     let value=src(i)
     const d=den(i)
     for(const [j,w] of neighbours(i))value+=(src(j)-src(i))*points[8*j+3]*w/Math.max(d,den(j))
     error=Math.max(error,Math.abs(dst[4*i+c]-value))
   }
 }
 assert(error<.00005,'Unexpected pairwise diffusion '+error)
 return error
}
const report=[]
for(let i=0;i<12;i+=3){
 const points=read(i,8),rim=read(i+1),blur=read(i+2)
 const initial=summary(points,points),middle=summary(points,rim),final=summary(points,blur)
 const first=check(initial,middle),last=check(middle,final)
 const maxPowerDrift=Math.max(...first,...last)
 const maxKernelError=verify(points,rim,blur,jobs[i].args.live.scatter_m)
 const line={name:jobs[i].label,maxPowerDrift,maxKernelError,red:initial.sum[0],peak:[initial.hi[0],final.hi[0]]}
 console.log(line);report.push(line)
}
const p=read(0,8),identity=read(12)
for(let i=0;i<count;i++)for(let c=0;c<3;c++)assert.equal(p[8*i+4+c],identity[4*i+c])
check(summary(p,p),summary(p,read(14)))
assert(bytes(13).equals(bytes(2)),'Reseek altered the distribution')
assert(bytes(15).equals(bytes(17))&&!bytes(15).equals(bytes(16)),'Abrasion did not invalidate the flight field')
writeFileSync(resolve(dir,'power.json'),JSON.stringify(report,null,2))
