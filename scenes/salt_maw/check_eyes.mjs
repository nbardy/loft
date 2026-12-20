import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=resolve(root,'eyeproof')
const jobs=JSON.parse(readFileSync(resolve(root,'eyeproof.json')))
let mesh
const survey=[]
for(const job of jobs){
 const data=readFileSync(resolve(dir,job.id+'.bin'))
 const f=new Float32Array(data.buffer.slice(data.byteOffset,data.byteOffset+data.length))
 if(job.dump==='Shell'){mesh=f;continue}
 const eye=Array.from(f.slice(0,3),(p,k)=>p+f[3]*f[7]*f[12+k]+f[16]*f[4+k]+f[17]*f[8+k])
 const point=(x,y)=>{
   const i=8*(150721+y*257+x)
   return mesh.subarray(i,i+3)
 }
 function bracket(n,p,component,along){
   const coord=i=>point(along?i:0,along?0:i)[component]
   if(p<coord(0)||p>coord(n))return null
   let k=1
   while(k<n&&coord(k)<p)k++
   return [k-1,(p-coord(k-1))/(coord(k)-coord(k-1))]
 }
 const x=bracket(256,eye[0],0,true),z=bracket(192,eye[2],2,false)
 let gap=null
 if(x&&z){
   const [i,u]=x,[j,v]=z
   const a=point(i,j)[1],b=point(i+1,j)[1],c=point(i,j+1)[1],d=point(i+1,j+1)[1]
   gap=eye[1]-(u+v<1?a*(1-u-v)+b*u+c*v:d*(u+v-1)+c*(1-u)+b*(1-v))
 }
 if(!job.label.startsWith('lipride')){
   const h=job.label.startsWith('level')?14.5:[8.95,11.61,14.5,19.02,24.76][Math.floor(Number(job.label.slice(-3))/4)]
   assert(Math.abs(eye[1]-h)<.0001)
 }
 survey.push({id:job.label,y:eye[1],status:f[19],gap})
}
const covered=survey.filter(s=>s.gap!=null)
console.log('Checked',survey.length,'on terrain',covered.length,'minimum clearance',Math.min(...covered.map(s=>s.gap)))
console.table(survey.filter(d=>d.status||d.gap!==null&&d.gap<.17))
assert(survey.every(s=>s.status===0&&(s.gap===null?s.y>8:s.gap>.05)))
writeFileSync(resolve(dir,'clearance.json'),JSON.stringify(survey,null,2))
