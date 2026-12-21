// Verify the GPU result against a double precision evaluation directly
// from its measured panels. This catches per-row energy creation in a
// skewed cavity, using a stale shadow after a turn and applying rho twice.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','panelproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const bytes=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
const results=[],n=1920
function read(i,size){
 const raw=bytes(i)
 assert.equal(raw.length,n*4*size)
 const data=new Float32Array(raw.buffer,raw.byteOffset,raw.length/4)
 assert(data.every(Number.isFinite))
 return data
}
for(let start=0;start<jobs.length;start+=9){
 const {t,live}=jobs[start].args
 const panel=read(start,16),light=read(start+1,8),sums=read(start+2,8)
 assert(bytes(start).equals(bytes(start+3))&&bytes(start+1).equals(bytes(start+4)),'Camera affected energy')
 const thick=read(start+5,16),other=read(start+7,16)
 const second=read(start+6,8),rotated=read(start+8,8)
 const ff=(i,j)=>{
   const x=panel[j]-panel[i],y=panel[j+1]-panel[i+1],z=panel[j+2]-panel[i+2]
   const r=Math.max(1e-9,x*x+y*y+z*z)
   const a=x*panel[i+4]+y*panel[i+5]+z*panel[i+6]
   const b=-x*panel[j+4]-y*panel[j+5]-z*panel[j+6]
   if(a<=0||b<=0||panel[i+3]===0)return 0
   return a*b/r*panel[j+3]/(Math.PI*r+Math.max(panel[i+3],panel[j+3]))
 }
 const total=new Float64Array(n)
 for(let i=0;i<n;i++){
  for(let j=0;j<n;j++)total[i]+=ff(16*i,16*j)
 }
 const first=new Float64Array(n*3)
 let residual=0,coverage=0,maxRow=0,law=0,change=0,area=0,through=0,doubled=0
 const power=Array.from({length:3},()=>[0,0,0])
 for(let i=0;i<n;i++){
  const k=i*16,q=i*8
  const a=panel[k+3]
  assert(a>=0&&panel[k+15]>=0&&panel[k+15]<=1.00001)
  area+=a
  through+=a*panel[k+15];doubled+=a*thick[k+15]
  law=Math.max(law,Math.abs(thick[k+15]-panel[k+15]*Math.exp(-live.absorption*panel[k+7])))
  assert(Math.abs(sums[q+3]-total[i])<.0001)
  let row=0
  for(let j=0;j<n;j++){
   const f=ff(k,j*16)/Math.max(1,total[i],total[j])
   row+=f
   for(let c=0;c<3;c++)first[3*i+c]+=f*panel[j*16+12+c]
  }
  for(let c=0;c<3;c++){
   residual=Math.max(residual,Math.abs(light[q+c]-first[i*3+c]))
   assert(light[q+c]>=0&&light[q+c+4]>=0&&second[q+c]<=light[q+c]+.00001)
   change+=a*Math.abs(light[q+c]-rotated[q+c])
   power[c][0]+=a*panel[k+12+c]
   power[c][1]+=a*light[q+c]
   power[c][2]+=a*light[q+c+4]
  }
  coverage+=a*row
  maxRow=Math.max(maxRow,row)
  residual=Math.max(residual,Math.abs(row-light[q+3]),Math.abs(row-light[q+7]))
  assert(panel[k+3]===other[k+3])
 }
 for(let i=0;i<n;i++){
  const v=[0,0,0]
  for(let j=0;j<n;j++){
   const f=ff(i*16,j*16)/Math.max(1,total[i],total[j])
   for(let c=0;c<3;c++)v[c]+=f*panel[j*16+8+c]*first[j*3+c]
  }
  for(let c=0;c<3;c++)residual=Math.max(residual,Math.abs(v[c]-light[i*8+4+c]))
 }
 const report={t,area,power,law,residual,maxRow,coverage:coverage/area,through,doubled,change:change/area}
 console.log(JSON.stringify(report));results.push(report)
 assert(maxRow<=1.000001&&change/area>1e-5&&residual<.00005&&law<.00001)
 power.forEach(([out,once,twice],i)=>assert(once<=out+1e-5&&twice<=[.487,.129,.048][i]*once+.00001))
}
writeFileSync(resolve(root,'energy.json'),JSON.stringify(results,null,2))
