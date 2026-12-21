// Convergence on moving pixels and centring of the aperture, from
// actual readbacks of every subframe. Keep all image inputs lossless.
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {sequence,weather} from './edit.mjs'
import {expose,checkPath} from './shutter.mjs'
import {settings} from './stages.mjs'
import {tables} from './tables.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const groups=['speedglass','slowglass']
const cases=[[0,21,11,120],[2,14,14,162],[6,31,17,144],[8,39,12,120],[9,26,6,147],[14,25,22,151]]
const counts=[1,3,5,7,11]
const w=912,h=513
const defaults=settings('story.loft')
function plan(){
  const list=cases.flatMap(([j,k,pupil,angle])=>counts.map(count=>{
    const q=expose(j,k,sequence,{...weather,grain:0,diffusion:0},count,angle,pupil)
    q.label=sequence[j][0]+'   /   '+count
    if(q.path)checkPath(q,defaults)
    return {...q,ext:'.png',dump:'ViewFrame',size:w+'x'+h}
  }))
  for(const [i,name] of groups.entries()){
     const jobs=list.slice(i*15,(i+1)*15).map((job,k)=>({...job,id:name+String(k).padStart(3,'0')}))
     writeFileSync(resolve(root,name+'.json'),JSON.stringify(jobs,null,2))
  }
}
function check(name){
   const {read}=tables(name)
   const path=resolve(root,name)
   const jobs=JSON.parse(readFileSync(resolve(path,'manifest.json')))
   const summary=[]
   for(let i=0;i<3;i++){
     const readings=counts.map((n,j)=>{
         const {label,args}=jobs[5*i+j]
         assert.equal(n,args.live.samples)
         const camera=read(label,'ViewFrame')
         assert.equal(camera.length,24*n)
         const shift=[0,0,0,0]
         for(let k=0;k<n;k++){
            const span=camera.subarray(24*k,24*(k+1))
            assert.equal(span[19],0)
            assert.equal(span[22],k+1)
            assert.equal(span[23],n)
            for(const [band,s] of [16,17,20,21].entries())shift[band]+=span[s]
         }
         assert(Math.hypot(...shift)<1e-6)
         const centre=camera.slice(-24,-2)
         assert([16,17,20,21].every(t=>centre[t]===0))
         const img=execFileSync('magick',['-limit','thread','1',resolve(path,args.out),'-depth','8','rgb:-'],{maxBuffer:4*w*h})
         assert.equal(img.length,3*w*h)
         return {centre,img,n}
     })
     const first=readings[0],last=readings.at(-1)
     const changed=[]
     for(let k=0;k<first.img.length;k+=3){
        const count=j=>Math.abs(first.img[k+j]-last.img[k+j])
        if(Math.max(count(0),count(1),count(2))>=6)changed.push(k)
     }
     assert(changed.length>=100)
     const exposure=jobs[5*i].label.split('   /   ')[0]
     const scores=readings.map(({centre,img,n})=>{
        assert.deepEqual(centre,first.centre)
        const error=changed.map(k=>{
           const diff=i=>Math.abs(img[k+i]-last.img[k+i])
           return Math.max(diff(0),diff(1),diff(2))
        }).sort((a,b)=>a-b)
        const p95=error[Math.floor(.95*error.length)]
        const rms=Math.sqrt(error.reduce((s,v)=>s+v*v,0)/error.length)
        return {n,p95,rms}
     })
     summary.push({exposure,changed:changed.length,scores})
     console.log(exposure,changed.length,scores.map(s=>s.n+' '+s.rms.toFixed(2)+' ('+s.p95+')').join(' | '))
   }
   writeFileSync(resolve(path,'convergence.json'),JSON.stringify(summary,null,2))
}
if(process.argv[2]==='plan')plan()
else for(const name of process.argv.slice(2))check(name)
