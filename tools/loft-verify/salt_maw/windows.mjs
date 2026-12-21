// Low, high and reverse angles about the same unaltered surface.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {shell,eye,fit,plan} from './framing.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const poses=JSON.parse(readFileSync(resolve(root,'poses44.json')))
const cameras=[
 ['Below',{yaw:.071,elevation:-.168,focal_mm:53.8},{left:-.245,right:.409,pin:.23,top:.435,bottom:-.486,minEye:9.4},{sun:.365,altitude:.317}],
 ['Into the fold',{yaw:-.41,elevation:.297,focal_mm:69.3},{left:-.348,right:.366,pin:.52,top:.432,bottom:-.384,minEye:12,floor:-3.45},{sun:-.233,altitude:.67}],
 ['Edge',{yaw:.473,elevation:-.266,focal_mm:34.2},{left:-.34,right:.382,pin:.25,top:.427,bottom:-.45,minEye:6.2},{sun:.162,altitude:.156}],
 ['Reverse',{yaw:-2.392,elevation:-.116,focal_mm:49.9},{left:-.392,right:.247,pin:.85,top:.424,bottom:-.468,minEye:11},{sun:.741,altitude:.312}]]
const rows=[],masks=[],survey=[]
const width=793,height=851,size=width+'x'+height
for(const [i,[name,p]] of poses.entries()){
 const v=shell('gestureproof',i)
 for(const [label,lens,gate,sun] of cameras){
    const all={...p,...fit(v,lens,gate),...sun}
    const a=eye(v,all)
    assert(a.gap===null?a.y>8:a.gap>1.36)
    const j=rows.length
    const id='cut'+String(j).padStart(2,'0')
    rows.push([name+'    /    '+label,all])
    survey.push({name,label,...a})
    masks.push({id,label:name+'    /    '+label,t:0,live:{...all,dust_path_m:0,dust:0,transport:0,reflection:0,exit_dye:0,brow_gain:0,rim_gain:0,vermilion:0,mineral_depth:0,channel:68,grain:0,diffusion:0},size,ext:'.png'})
 }
}
plan('folded',rows.slice(0,20),size)
plan('spindles',rows.slice(20),size)
writeFileSync(resolve(root,'gestureproof/eyes.json'),JSON.stringify(survey,null,2))
writeFileSync(resolve(root,'silks.json'),JSON.stringify(masks,null,2))
console.log('Min clearance',Math.min(...survey.map(a=>a.gap??a.y)))
