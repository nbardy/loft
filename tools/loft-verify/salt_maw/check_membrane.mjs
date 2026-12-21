import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','wetproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function raw(i){
 const path=resolve(dir,jobs[i].args.out)
 return execFileSync('magick',['-limit','thread','1',path,'-depth','8','rgb:-'],{maxBuffer:4000000})
}
const decode=Array.from({length:256},(_,q)=>q<=10?q/3294.6:((q/255+.055)/1.055)**2.4)
function stats(i){
 const a=raw(i),hist=new Int32Array(256)
 let red=0,green=0,blue=0,clip=0
 for(let k=0;k<a.length;k+=3){
  red+=decode[a[k]];green+=decode[a[k+1]];blue+=decode[a[k+2]]
  hist[a[k+1]]++
  if(Math.max(a[k],a[k+1],a[k+2])===255)clip++
 }
 const count=a.length/3
 let s=0,peak=0
 for(let j=255;j>=0;j--){
  s+=hist[j]
  if(s>=count*.01){peak=decode[j];break}
 }
 return {r:red/count,g:green/count,b:blue/count,p99:peak,sat:clip/count}
}
function delta(i,j){
 const a=raw(i),b=raw(j)
 let total=0
 for(let k=0;k<a.length;k++)total+=Math.abs(a[k]-b[k])
 return total/a.length
}
const cells=[]
for(let i=0;i<60;i+=20){
 const row={label:jobs[i].label}
 assert(raw(i+1).equals(raw(i+7))&&raw(i+4).equals(raw(i+10)),'Film altered pigment or relief marks')
 for(let j=1;j<4;j++)assert(raw(i+12+j).equals(raw(i+16+j)),'Intrinsic changed under relighting')
 const gloss=[stats(i+3),stats(i+9)]
 const beauty=[stats(i),stats(i+6)]
 const rough=[stats(i+2).r,stats(i+8).r]
 const film=[stats(i+5).r,stats(i+11).r]
 cells.push({...row,gloss,beauty,film,rough,rakeChange:delta(i+12,i+16)})
}
const pores=[delta(60,61),delta(62,63),delta(64,65)]
console.table(cells.map(a=>({mark:a.label,f0:a.film[0],f1:a.film[1],r0:a.rough[0],r1:a.rough[1],g0:a.gloss[0].p99,g1:a.gloss[1].p99,clip:a.beauty[1].sat,rake:a.rakeChange})))
console.log({pores})
writeFileSync(resolve(dir,'film.json'),JSON.stringify({cells,pores},null,2))
assert(cells.every(r=>r.rough[1]<r.rough[0]&&r.film[1]>.15&&r.beauty[1].sat<.01))
assert(cells.every(r=>r.rakeChange>3))
assert(cells.some(r=>r.gloss[1].p99>r.gloss[0].p99))
assert(pores[0]>pores[2])
