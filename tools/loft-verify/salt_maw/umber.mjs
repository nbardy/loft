// A fixed patch inside the original Loft valve, as framed on 396.
// The reference contributes ten aggregate colours only.
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {lab,samples} from './check_colour.mjs'
import {readFileSync} from 'node:fs'
export const root=resolve(process.env.OUT||'out/sandworm_atlas')
export const goal='372b1a 3a2a1a 3d2a1a 41291a 482a19 552b19 6a2d1a 89311a ad391d c9401e'.split(' ')
export const sky=JSON.parse(readFileSync(new URL('reference_tones.json',import.meta.url))).colors
export const rgb=h=>[0,2,4].map(i=>parseInt(h.replace('#','').slice(i,i+2),16))
export const hex=v=>v.map(x=>Math.round(x).toString(16).padStart(2,'0')).join('')
export const mean=v=>v.reduce((a,b)=>a+b,0)/v.length
export const avg=v=>[0,1,2].map(j=>mean(v.map(c=>c[j])))
export const gap=(v,h)=>Math.hypot(...lab(v).map((x,i)=>x-lab(rgb(h))[i]))
const hull=[[111,122],[130,108],[179,102],[213,124],[265,185],[306,236],[290,292],[184,300],[143,288],[116,211]].map(([x,y])=>[422+x/1.24,48+y/1.24])
const pos=[]
for(let y=101;y<310;y++)for(let x=471;x<680;x++){
 let n=0
 hull.forEach(([u,v],i)=>{
   const [a,b]=hull[(i+1)%hull.length]
   if((y>v)!=(y>b)&&x<u+(y-v)*(a-u)/(b-v))n++
 })
 if(n%2)pos.push(3*(x+y*967))
}
export function cushion(path){
 const a=execFileSync('magick',['-limit','thread','1',path,'-colorspace','sRGB','-depth','8','rgb:-'],{maxBuffer:5e6})
 if(a.length!==3*967*995)throw Error('The inner patch needs a matched camera')
 const v=pos.map(k=>[a[k],a[k+1],a[k+2]])
 v.sort(([r,g],[a,b])=>(r-g)-(a-b))
 return goal.map((_,i)=>v.slice(i*v.length/10,(i+1)*v.length/10))
}
export function reading(path){
 const inner=cushion(path).map(avg)
 const outside=samples(path).map(avg)
 const err=inner.map((v,i)=>gap(v,goal[i]))
 const air=outside.map((v,i)=>gap(v,sky[i]))
 return {colors:inner.map(hex),outside:outside.map(hex),err,air,patch:mean(err),haze:mean(air.slice(0,4)),shadow:mean(air.slice(4))}
}
