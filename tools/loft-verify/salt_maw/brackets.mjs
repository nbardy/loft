import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {fit,eye,shell,plan} from './framing.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const roots=JSON.parse(readFileSync(resolve(root,'roots45.json')))
const heights=[
 ['Low',{yaw:.036,elevation:-.177,focal_mm:45.7},8.32],
 ['Saddle',{yaw:-.059,elevation:-.19,focal_mm:51.2},12.84],
 ['Under',{yaw:.172,elevation:-.212,focal_mm:59.3},12.61],
 ['Vane',{yaw:-.074,elevation:-.19,focal_mm:65.1},16.87]]
const lamps=[[.168,.416],[.369,.237],[.556,.307],[.873,.166]]
const gates=[],lights=[],rolls=[],measure=[]
function take(id,label,p,src){
 for(const channel of [0,68]){
    const live={...p,strength:0,grain:0,diffusion:0,channel}
    const a=eye(src,live)
    assert(a.gap>1.36,'Lens '+label+' left the field')
    measure.push({id,label,channel,...a})
    rolls.push({id:'light'+String(rolls.length).padStart(2,'0'),size:'784x816',label,live,t:0,ext:'.png'})
 }
}
for(const [i,[label,p]] of roots.entries()){
 const src=shell('rootproof',i)
 let choice
 for(const [index,[name,lens,minEye]] of heights.entries()){
    const gate={left:-.271,right:.393,pin:.145,top:.445,bottom:-.471,minEye}
    const angle=fit(src,lens,gate)
    const a=eye(src,angle)
    assert(a.gap>1.36)
    const art={...p,...angle,foredune:1.197,wind_x:-2.042,wind_z:1.1,dust_path_m:71,dust_height_m:2.51,
      sun:.423,altitude:.274,amber:1.39,vermilion:1.41,blowing_sand:.89,rim_mm:128}
    gates.push([label+'    /    '+name,art])
    if(index===[1,1,2,0,0,1][i])choice=art
 }
 for(const [j,[sun,altitude]] of lamps.entries()){
   const v={...choice,sun,altitude}
   const key=label+'    /    '+Math.round(57.296*sun)+' deg'
   lights.push([key,v])
   if(j===1||j===2)take(i,key,v,src)
 }
}
plan('flanks',gates,'891x927')
plan('keysun',lights,'891x927')
writeFileSync(resolve(root,'dyes.json'),JSON.stringify(rolls,null,2))
writeFileSync(resolve(root,'rootproof/eyes.json'),JSON.stringify(measure,null,2))
