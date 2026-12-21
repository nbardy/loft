// Local strokes can lean correctly and still run all the way through
// the dark end of the pad. Keep the original scale and centre conventions.
import {root,reading} from './umber.mjs'
import {filtered,gradient,n,cols} from './combing.mjs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
export const regions=[
 ['Pool',0,0,1],['Outer',-.54,-.12,.49],['Top',-.11,-.63,.48],
 ['Across',.59,-.18,.49],['Down',.36,.63,.52],['Heel',-.36,.64,.49]
]
const reference=[618,210,52,56],print=[554,188,40,45]
function analyse(file,[x,y,width,height]){
 const b=execFileSync('magick',['-limit','thread','1',file,'-crop',n+'x'+n+'+'+(x-n/2)+'+'+(y-n/2),'+repage','-depth','8','rgb:-'])
 assert.equal(b.length,cols*3)
 const a=Float64Array.from({length:cols},(_,i)=>b[3*i]-.27*b[3*i+1])
 return moments(a,width,height)
}
export function moments(a,width=40,height=45){
 const broad=filtered(a,1),small=filtered(a,.5)
 return regions.map(([label,u,v,r])=>{
    const X=n/2+width*u,Y=n/2+height*v
    const layer=b=>gradient(b,X,Y,r*width,r*height)
    const wide=layer(broad),fine=layer(small)
    return {label,wide,fine}
 })
}
export function report(label,rows){
 console.log(label)
 for(const {label,wide,fine} of rows){
    const fmt=q=>[q.angle,q.coherence,q.contrast].map(x=>x.toFixed(2)).join(' ')
    console.log(label.padEnd(7),fmt(wide),'  /  ',fmt(fine))
 }
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
if(!process.argv[2]){
 const goal=analyse(resolve(root,'reference/first.jpg'),reference)
 const prior=analyse(resolve(root,'topcoat/topcoat017.webp'),print)
 report('Reference',goal)
 report('Quiet shoulder',prior)
 writeFileSync(resolve(root,'grades/strokes.json'),JSON.stringify({goal,prior},null,2))
}
for(const set of process.argv.slice(2)){
 const home=resolve(root,set)
 const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
 const data=jobs.map(({label,args:{out,size}})=>{
    assert.equal(size,'967x995')
    const path=resolve(home,out)
    return {label,out,regions:analyse(path,print),...reading(path)}
 })
 writeFileSync(resolve(home,'strokes.json'),JSON.stringify(data,null,2))
 console.log(set,data.length)
}
}
