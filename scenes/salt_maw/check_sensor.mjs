// Compare alternative positions under a common shutter, pupil, lens and
// camera trajectory. The ground estimate gets its own uniform time grid.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import {tables} from './tables.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=file=>JSON.parse(readFileSync(resolve(root,file+'.json')))
const orders=[['sensor',5],['circle',5],['sensor',7],['circle',7],['original',33]]
const source={taplight:'speedglass',tracing:'slowglass'}
async function plan(key){
  const {expose,checkPath}=await import('./shutter.mjs')
  const {sequence,weather}=await import('./edit.mjs')
  const {settings}=await import('./stages.mjs')
  const old=read(source[key])
  const defaults=settings('story.loft')
  const cases=[[0,21,11,120],[2,14,14,162],[6,31,17,144],[8,39,12,120],[9,26,6,147],[14,25,22,151]]
  const result=old.filter((_,i)=>i%5===0).flatMap((j,i)=>{
    const [cam,k,pupil,angle]=cases[i+(key==='tracing'?3:0)]
    return orders.map(([type,n],slot)=>{
      const data=expose(cam,k,sequence,{...weather,grain:0,diffusion:0},n,angle,pupil)
      if(type!=='original'){
         locate(data,read('checks/'+type)[n].pixel)
      }
      assert.equal(j.t,data.t)
      assert.equal(j.live.aperture_mm,data.live.aperture_mm)
      checkPath(data,defaults)
      const label=sequence[cam][0]+'  /  '+type+' '+n
      return {...data,label,id:key+String(i*5+slot).padStart(3,'0'),dump:'ViewFrame',ext:'.png',size:j.size}
    })
  })
  writeFileSync(resolve(root,key+'.json'),JSON.stringify(result,null,2))
}
function locate(j,points){
  j.live.subpixel=0
  assert.equal(points.length*2+1,j.path.length)
  for(const [k,p] of j.path.slice(0,-1).entries()){
     const [x,y]=points[k>>1],side=k&1?-1:1
     Object.assign(p.live,{sensor_x_px:side*x,sensor_y_px:side*y})
  }
}
function measure(key){
  const base=source[key]
  const open=(set,i)=>{
     const {label,args:{out,live,t}}=read(set+'/manifest')[i]
     const file=resolve(root,set,out)
     const pixels=execFileSync('magick',['-limit','thread','1',file,'-depth','8','rgb:-'],{maxBuffer:1728000})
     assert.equal(pixels.length,912*513*3)
     const probe=tables(set).read(label,'ViewFrame')
     assert.equal(probe.length,24*live.samples)
     const centre=probe.slice(-24,-2)
     for(const j of [16,17,20,21]){
       let sum=0
       for(let i=0;i<live.samples;i++)sum+=probe[24*i+j]
       assert(Math.abs(sum)<1.e-6&&centre[j]===0)
     }
     return {label,pixels,centre,t}
  }
  const all=[]
  for(let i=0;i<3;i++){
     const photos=[base,key].flatMap(set=>Array.from({length:5},(_,j)=>open(set,5*i+j)))
     const first=photos[0],last=photos.at(-1)
     const changed=[]
     const distance=(a,b,k)=>Math.max(Math.abs(a[k]-b[k]),Math.abs(a[k+1]-b[k+1]),Math.abs(a[k+2]-b[k+2]))
     for(let k=0;k<first.pixels.length;k+=3)if(distance(first.pixels,last.pixels,k)>=6)changed.push(k)
     const scores=photos.map(({label,pixels,centre,t})=>{
        assert.equal(t,first.t)
        assert.deepEqual(centre,first.centre)
        const err=changed.map(k=>distance(pixels,last.pixels,k)).sort((a,b)=>a-b)
        const rms=Math.sqrt(err.reduce((v,k)=>v+k*k,0)/err.length)
        return {label,rms,p95:err[Math.floor(.95*err.length)],n:err.length}
     })
     console.log(first.label,changed.length,scores.map(s=>s.rms.toFixed(2)+'('+s.p95+')').join('  '))
     all.push(scores)
  }
  writeFileSync(resolve(root,key,'results.json'),JSON.stringify(all,null,2))
}
for(const key of process.argv.slice(3)){
  assert(Object.hasOwn(source,key))
  if(process.argv[2]==='plan')await plan(key)
  else measure(key)
}
