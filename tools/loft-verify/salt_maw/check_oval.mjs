// Polygon area in the plane normal to a straight vertical spine.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {shell} from './framing.mjs'
const home=resolve(process.env.OUT||'out/sandworm_atlas','sectionproof')
const manifest=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const contours=[]
let maxArea=0,worstEdge=0
function cross(f,y){
 let area=0,max=0,min=Infinity
 const points=[]
 const station=-55+.16*y
 if(y<=306){
   for(let x=0;x<240;x++){
     const j=8*(241*y+x)
     points.push([f[j],f[j+2]])
   }
 }else{
   // Above the root, one mesh row follows the cuts of three separate
   // lobes. Slice all three edge directions at a common world height.
   const h=manifest[0].args.live.travel+station
   const add=(i,j)=>{
     if((f[i+1]<h)===(f[j+1]<h))return
     const t=(h-f[i+1])/(f[j+1]-f[i+1])
     points.push([f[i]+t*(f[j]-f[i]),f[i+2]+t*(f[j+2]-f[i+2])])
   }
   for(let row=305;row<400;row++)for(let x=0;x<240;x++){
     const j=8*(241*row+x)
     add(j,j+8)
     add(j,j+8*241)
     add(j+8,j+8*241)
   }
   points.sort((a,b)=>Math.atan2(a[1],a[0])-Math.atan2(b[1],b[0]))
   assert(points.length>=240)
 }
 for(let x=0;x<points.length;x++){
    const [u,v]=points[x]
    const [p,q]=points[(x+1)%points.length]
    const r=Math.hypot(u,v)
    max=Math.max(max,r)
    min=Math.min(min,r)
    const a=u*q-v*p
    assert(a>=0,'Angular reversal at '+[x,y])
    area+=.5*a
 }
 return {station,area,points,ratio:max/min}
}
const baseline=shell('sectionproof',0)
for(let i=0;i<manifest.length;i++){
 const f=shell('sectionproof',i)
 const label=manifest[i].label
 const data=[]
 let swell=1
 for(let y=43;y<=343;y+=3){
    const v=cross(f,y)
    const ref=cross(baseline,y)
    const ratio=v.area/ref.area
    if(i!==9)maxArea=Math.max(maxArea,Math.abs(ratio-1))
    swell=Math.max(swell,ratio)
    if([61,145,220,262,304,334].includes(y))data.push({row:y,...v})
 }
 for(let j=400*241*8;j<417*241*8;j++)worstEdge=Math.max(worstEdge,Math.abs(f[j]-baseline[j]))
 contours.push({label,swell,data})
}
const log={maxArea,worstEdge,contours}
writeFileSync(resolve(home,'sections.json'),JSON.stringify(log))
const ratio=contours[9].swell
console.log({relative:maxArea,worstEdge,ratio,axes:contours.map(c=>+c.data[3].ratio.toFixed(3))})
assert(worstEdge<1e-5,'Section changed a valve')
assert(maxArea<.0015,'Change exceeds the chord tolerance')
assert(ratio>1.29&&ratio<1.45,'Collar area')
