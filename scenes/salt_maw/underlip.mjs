// Choose the oblique angle on the rotating tooth, then open the lens.
// Brightness in the folded wall is fixed across the edit.
import {cutFrame,rushes} from './edit.mjs'
import {enamel} from './inserts.mjs'
import {atmosphere,framing} from './ridge.mjs'
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const out=resolve(process.env.OUT||'out/sandworm_atlas')
function strip(){
 const groups=[
   [1.075,0,0,0],
   [1.276,.136,-.106,.08],
   [1.492,-.057,.117,.167]
 ]
 const frames=[3.48,4].flatMap(exposure=>[20,22,31].flatMap(plate=>groups.flatMap(([scale,dYaw,dPitch,rise],j)=>{
    const list=framing(plate,2)
    const lens=enamel(plate,2)
    list[5]=['Plate '+plate+' · '+(j+1)+' · '+exposure,...list[5].slice(1,4),(t,u)=>{
       const p=lens(t,u)
       return {...p,height:scale*p.height,rise:p.rise+rise,yaw:p.yaw+dYaw,elevation:p.elevation+dPitch,exposure}
    }]
    return [0,14,28].map(k=>cutFrame(5,k,list,atmosphere))
 })))
 rushes('lamina',frames,9,3)
}
function score(name){
 const dir=resolve(out,name)
 const photos=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
 const scores=photos.map(({label,args})=>{
    const w=272,h=153
    const rgb=execFileSync('magick',['-limit','thread','1',resolve(dir,args.out),'-resize',w+'x'+h+'!','-depth','8','rgb:-'])
    assert.equal(rgb.length,3*w*h)
    const mids=[],rim=[]
    for(let k=0;k<w*h;k++){
       const x=(k%w+.5)/w,y=(Math.floor(k/w)+.5)/h
       const p=.213*rgb[3*k]+.715*rgb[3*k+1]+.072*rgb[3*k+2]
       if(x>.25&&x<.75&&y>.25&&y<.75)mids.push(p)
       else rim.push(p)
    }
    const q=(a,u)=>Math.round(a[Math.floor(a.length*u)])
    for(const a of [mids,rim])a.sort((x,y)=>x-y)
    const lo=q(mids,.1),hi=q(mids,.9),edge=q(rim,.975)
    return {label,lo,hi,edge,contrast:hi-lo,ok:hi>=60&&hi<=100&&hi-lo>=20}
 })
 const scoresAt=k=>scores.slice(k,k+3)
 for(let k=0;k<scores.length;k+=3){
    console.log(name,k,scores[k].label.split(' / ')[0],scoresAt(k).map(({lo,hi,edge,ok})=>lo+'–'+hi+' ('+edge+')'+(ok?'*':'')).join('   '))
 }
 writeFileSync(resolve(dir,'tones.json'),JSON.stringify(scores,null,2))
}
if(process.argv[2])process.argv.slice(2).forEach(score)
else strip()
