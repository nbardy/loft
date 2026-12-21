// Slice the outer triangle chart at a material station. Use the largest
// projected span of the ring, so the lean does not enlarge its width.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {resolve} from 'node:path'
import {writeFileSync} from 'node:fs'
const {read,shot}=tables('neckprobe')
const dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0)
const dist=(a,b)=>Math.hypot(...a.map((v,i)=>v-b[i]))
const avg=a=>a.reduce((s,v)=>s+v,0)/a.length
const point=(s,k,c)=>s[(241*k+c)*8+5]
function crossSection(name){
 const shell=read(name,'Shell'),view=read(name,'ViewFrame')
 const [w,h]=shot(name,'ViewFrame').size.split('x').map(Number)
 assert.equal(view.length,24)
 assert(shell.length>=139057*8)
 const axes=n=>Array.from(view.subarray(n,n+3))
 const aim=axes(0),right=axes(4),up=axes(8),back=axes(12)
 const focus=view[18],f=view[7]
 const eye=aim.map((q,i)=>q+back[i]*view[3]*f+right[i]*view[16]+up[i]*view[17])
 function project(p){
    const d=p.map((v,i)=>v-eye[i])
    const depth=-dot(d,back)
    assert(depth>0)
    const coord=(axis,k)=>f*(dot(d,axis)/depth+view[k]/focus)-view[k+4]
    return [.5*w+h*coord(right,16),.5*h-h*coord(up,17)]
 }
 function ring(s){
    const points=Array.from({length:240},(_,x)=>{
        let i=1
        while(i<400&&point(shell,i,x)<s)i++
        assert(i<400)
        const a=point(shell,i-1,x),b=point(shell,i,x)
        const t=(s-a)/(b-a)
        assert(t>=0&&t<=1)
        const k=8*((i-1)*241+x)
        return [0,1,2].map(j=>shell[k+j]*(1-t)+shell[k+1928+j]*t)
    })
    const screen=points.map(project)
    let px=0
    for(const [j,p] of screen.entries()){
       for(let k=j+1;k<screen.length;k++)px=Math.max(px,dist(p,screen[k]))
    }
    return {s,points,px}
 }
 return [-36,-30,-26,-22,-17,-12,-7,-3,0].map(ring)
}
const rest=crossSection('Rest')
const changes={}
for(const name of ['Shoulder','Full','Partial']){
 const rows=crossSection(name)
 const data=rows.map(({s,points,px},i)=>{
    const motion=points.map((p,j)=>dist(p,rest[i].points[j]))
    const centre=[0,1,2].map(k=>avg(points.map(p=>p[k])))
    return {s,px,delta:px-rest[i].px,mean:avg(motion),lo:Math.min(...motion),hi:Math.max(...motion),centre}
 })
 changes[name]=data
 console.log(name,'s  span_px  gain_px  movement_m  low  high')
 for(const v of data)console.log(v.s,...['px','delta','mean','lo','hi'].map(k=>v[k].toFixed(3)))
}
writeFileSync(resolve(process.env.OUT||'out/sandworm_atlas','neckprobe/width.json'),JSON.stringify(changes,null,2))
assert(changes.Shoulder.at(-1).hi<.001)
