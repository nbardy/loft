import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','ivoryproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function raw(i){
 const path=resolve(dir,jobs[i].args.out)
 return execFileSync('magick',['-limit','thread','1',path,'-depth','8','rgb:-'],{maxBuffer:8000000})
}
const decode=Array.from({length:256},(_,q)=>q<=10?q/3294.6:((q/255+.055)/1.055)**2.4)
function metric(i,j){
 const a=raw(i),b=raw(j)
 let s=0,changed=0,first=0,second=0,bright1=0,bright2=0
 const n=a.length/3
 for(let k=0;k<a.length;k+=3){
  const x=Math.abs(a[k]-b[k]),y=Math.abs(a[k+1]-b[k+1]),z=Math.abs(a[k+2]-b[k+2])
  s+=x+y+z
  if(Math.max(x,y,z)>=3)changed++
  first+=decode[a[k]];second+=decode[b[k]]
  if(a[k+1]>186)bright1++
  if(b[k+1]>186)bright2++
 }
 return {changed:changed/n,meanCode:s/(3*n),redStart:first/n,redEnd:second/n,brightStart:bright1/n,brightEnd:bright2/n}
}
function measure(k){
 const [a,b]=[raw(k+3),raw(k+7)]
 let coating=0,cut=0,area=0
 for(let i=0;i<a.length;i+=3){
  assert.equal(a[i],b[i],'Mineral footprint changed with wear')
  if(b[i]>125)area++
  if(b[i+1]>125)coating++
  if(b[i+2]>125)cut++
 }
 const count=a.length/3
 return {region:jobs[k].label,coverage:area/count,polished:coating/count,cut:cut/count,beauty:metric(k,k+4),pigment:metric(k+1,k+5),rough:metric(k+2,k+6)}
}
const root=measure(0),edge=measure(8),portrait=metric(16,18)
const report={root,edge,portrait}
console.log(report)
writeFileSync(resolve(dir,'wear.json'),JSON.stringify(report,null,2))
assert(raw(17).equals(raw(19)),'Visible enamel changed with illumination')
assert(root.coverage>.25&&edge.coverage>.25)
assert(edge.polished>root.polished)
assert(edge.rough.redEnd<edge.rough.redStart)
assert(edge.beauty.meanCode>root.beauty.meanCode)
assert(portrait.changed<.01&&portrait.changed>0)
