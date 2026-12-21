// Measure inside each silhouette in the direction of the grazing key.
// Do not reward a bright fringe belonging to a dune or the atmosphere.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {lab} from './check_colour.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const manifest=set=>JSON.parse(readFileSync(resolve(root,set,'manifest.json')))
const {min,max,abs,round,floor,hypot}=Math
const target=JSON.parse(readFileSync(new URL('./reference_tones.json',import.meta.url)))
const bytes=(dir,file)=>execFileSync('magick',['-limit','thread','1',resolve(root,dir,file),'-colorspace','sRGB','-depth','8','rgb:-'],{maxBuffer:64e6})
const avg=v=>v.reduce((x,y)=>x+y,0)/v.length
const q=(v,n=.5)=>v.sort((x,y)=>x-y)[floor(n*v.length)]
function measure(rgb,mask,w,h){
 const size=w*h
 assert(rgb.length===3*size&&mask.length===3*size)
 const shades=[],gold=[],difference=[]
 const y=k=>.25*rgb[k]+.65*rgb[k+1]+.1*rgb[k+2]
 let hot=0,face=0,all=0,teeth=0,upper=h,sides=w,foot=h
 const inside=new Uint8Array(size)
 for(let i=0;i<size;i++){
   const k=3*i
   if(mask[k]+mask[k+1]+mask[k+2]!==255)continue
   upper=min(upper,floor(i/w))
   sides=min(sides,i%w,w-1-i%w)
   foot=min(foot,h-1-floor(i/w))
   all++
   if(mask[k]===255)inside[i]=1
   if(mask[k+1]===255){
     face++
     if(rgb[k]>99&&rgb[k]>2.24*rgb[k+1]&&rgb[k]-rgb[k+2]>66)hot++
   }
   if(mask[k+2]===255)teeth++
 }
 for(let row=round(.29*h);row<.74*h;row++){
    const a=inside.subarray(row*w,(row+1)*w)
    const lo=a.indexOf(1),hi=a.lastIndexOf(1)
    if(hi-lo<.145*w)continue
    const band=(x,z)=>{
       const values=[]
       for(let k=lo+round((hi-lo)*x);k<=lo+round((hi-lo)*z);k++)if(a[k])values.push(y(3*(row*w+k)))
       return avg(values)
    }
    const right=band(.92,.997),left=band(.17,.49)
    if(!Number.isFinite(left+right))continue
    shades.push(left);gold.push(right);difference.push(right-left)
 }
 assert(shades.length>.23*h)
 const air=[.05,.28,.49,.68].map((v,i)=>{
    const c=[0,0,0]
    let count=0
    for(let j=round(h*v);j<h*(v+.08);j++)for(let m=round(.06*w);m<.32*w;m++){
      const k=3*(j*w+m)
      if(mask[k]+mask[k+1]+mask[k+2])continue
      for(let a=0;a<3;a++)c[a]+=rgb[k+a]
      count++
    }
    return count?hypot(...lab(c.map(x=>x/count)).map((x,k)=>x-target.lab[i][k])):100
 })
 const lift=q(difference),gap=upper/h
 // The last resting pose had the closest air colour while grazing
 // the right cut. Require a frame all the way round the silhouette.
 const margin=min(sides/w,foot/h)
 const accept=lift>24&&min(margin,gap)>=.025&&all>.17*size&&all<.38*size&&teeth<.0045*size&&hot>.007*size
 return {accept,gap,margin,body:all/size,face:face/size,hot:hot/size,teeth:teeth/size,shadow:q(shades),rim:q(gold),lift,air,airMean:avg(air)}
}
function assess(name,mat){
 const gates=manifest(mat),seen=new Map(),jobList=manifest(name),manifestSize=jobList.length
 const items=jobList.map(({args,label},i)=>{
    const m=gates[floor(i*gates.length/manifestSize)]
    const [w,h]=args.size.split('x').map(Number)
    assert.equal(m.args.size,args.size)
    assert.equal(m.args.t,args.t)
    for(const k of ['yaw','height','pan','rise','shorten','roll','jaw','reach','pitch','eye_m','focal_mm'])assert.equal(m.args.live[k],args.live[k])
    const id=m.args.out
    if(!seen.has(id))seen.set(id,bytes(mat,id))
    return {i,id:args.out,label,...measure(bytes(name,args.out),seen.get(id),w,h)}
 })
 writeFileSync(resolve(root,name,'report.json'),JSON.stringify(items,null,2))
 const eligible=items.filter(s=>s.accept).sort((a,b)=>a.airMean-b.airMean)
 console.log(name,eligible.length,eligible.slice(0,6).map(x=>[x.id,x.label,...[x.lift,x.airMean,x.hot,x.teeth].map(v=>+v.toFixed(4))]))
 return eligible.length
}
let valid=0
for(const pair of process.argv.slice(2)){
 const [name,mat]=pair.split('/')
 valid+=assess(name,mat)
}
assert(valid>0)
