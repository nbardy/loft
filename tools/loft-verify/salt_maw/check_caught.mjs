// Intersect the grains delivered to the renderer with the triangles
// that actually make the picture. A proxy hull can hide its own errors.
import {section} from './intersection.mjs'
import {tables} from './tables.mjs'
import {cut} from './cut.mjs'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
const name=process.argv[2]||'caughtproof',dir=process.argv[3]||'caught'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const plan=JSON.parse(readFileSync(resolve(root,name+'.json')))
const path=resolve(root,dir)
mkdirSync(path,{recursive:true})
const {read,report}=tables(name)
const stats=[],images=[],meet=new Uint8Array(49152)
let total=0,skin=0,swallowed=0,odd=0,worst=0
const f=read('Ledger','Flights')
assert.equal(read('Ledger','LandingGrid',Uint32Array).reduce((a,b)=>a+b),100663296)
for(const {label,t} of plan.filter(x=>x.dump==='Shell')){
 const shell=read(label,'Shell'),a=read(label,'AirGrains')
 const X=section(shell,0,-40),Z=section(shell,2,-32),points=[]
 let hit=0,mouth=0,miss=0,coarse=0,fine=0,front=0
 for(let i=0;i<49152;i++){
    if(a[8*i+3]<=0)continue
    const x=a[8*i],y=a[8*i+1],z=a[8*i+2]
    const mask=X.contains(x,y,z),other=Z.contains(x,y,z)
    if(mask!==other)miss++
    if(mask&1)hit++
    else if(mask&2)mouth++
    if(mask!==0){
       if(f[12*i+10]===5)fine++
       else coarse++
       if(13*x+9*z>0)front++
       meet[i]|=mask
    }
    points.push({x,y,z,mask})
 }
 const n=points.length
 const fraction=(hit+mouth)/Math.max(1,n)
 total+=n;skin+=hit;swallowed+=mouth;odd+=miss
 worst=Math.max(worst,fraction)
 stats.push({t,n,hit,mouth,coarse,fine,front,miss,fraction})
 const level=t<1.96?4:t<2.3?7:11,z=t<1.96?1.5:4.5
 for(const top of [false,true]){
    const out=dir+String(images.length).padStart(3,'0')+'.webp'
    const size=cut(shell,X,points,top,resolve(path,out),6,z,level,19.6)
    const label=t.toFixed(3)+' s   /   '+(top?'Plan at '+level+' m':(fraction*100).toFixed(2)+'% inside')
    images.push({args:{out,t,size},label})
 }
}
writeFileSync(resolve(path,'manifest.json'),JSON.stringify(images,null,2))
const unique=meet.filter(x=>x!==0).length
report({total,skin,swallowed,odd,unique,worst,fraction:(skin+swallowed)/total,stats})
assert(total>100000&&odd<total*.0001)
if(name==='caughtproof')assert(worst>.5&&unique>30000)
if(name==='clearproof')assert((skin+swallowed)/total<.01)
if(name==='betweenproof')assert((skin+swallowed)/total<.02)
if(name==='freeproof')assert((skin+swallowed)/total<.01)
