import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const views=JSON.parse(readFileSync(resolve(home,'rollproof.json')))
let previous,turn=0
for(const entry of views){
 const d=readFileSync(resolve(home,'rollproof',entry.id+'.bin'))
 const view=new Float32Array(d.buffer.slice(d.byteOffset,d.byteOffset+d.byteLength))
 assert(view.every(Number.isFinite)&&view[19]===0)
 if(previous){
  for(const i of [4,8,12]){
   const c=view[i]*previous[i]+view[i+1]*previous[i+1]+view[i+2]*previous[i+2]
   turn=Math.max(turn,Math.acos(Math.min(1,c))*180/Math.PI)
  }
 }
 previous=view
}
console.log('Largest interframe rotation of any axis',turn)
assert(turn<12)
const dir=resolve(home,'boxproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function raw(i){
 const p=resolve(dir,jobs[i].args.out)
 return execFileSync('magick',['-limit','thread','1',p,'-depth','8','rgb:-'],{maxBuffer:4096000})
}
const linear=Array.from({length:256},(_,i)=>i<=10?i/3294.6:((i/255+.055)/1.055)**2.4)
function energy(f){
 let s=0,m=0,clips=0
 for(let i=0;i<f.length;i+=3){
   const v=.2126*linear[f[i]]+.7152*linear[f[i+1]]+.0722*linear[f[i+2]]
   s+=v;m=Math.max(m,v)
   if(Math.max(f[i],f[i+1],f[i+2])===255)clips++
 }
 return {mean:s*3/f.length,peak:m,clipped:3*clips/f.length}
}
function difference(a,b){
 let max=0,s=0,sq=0
 for(let i=0;i<a.length;i++){
  const d=Math.abs(linear[a[i]]-linear[b[i]])
  max=Math.max(max,d);s+=d;sq+=d*d
 }
 return {max,mean:s/a.length,rms:Math.sqrt(sq/a.length)}
}
const rows=[]
for(let i=0;i<jobs.length;i+=14){
 const files=jobs.slice(i,i+14).map((_,j)=>raw(i+j))
 for(let j=0;j<3;j++)assert(files[j].equals(files[j+4]),jobs[i].label+' intrinsics moved on relight')
 const reversal=difference(files[3],files[7])
 const [d,g,c]=files.slice(8,11)
 let error=0,count=0
 for(let j=0;j<c.length;j++)if(Math.max(c[j],d[j],g[j])<255){
   error=Math.max(error,Math.abs(linear[d[j]]+linear[g[j]]-linear[c[j]]))
   count++
 }
 const [open,nine,dense]=files.slice(11,14).map(energy)
 const shadow=difference(files[12],files[13])
 const row={mark:jobs[i].label,reversal,composite:energy(c),specular:energy(g),error,count,open,nine,dense,shadow}
 console.log(row)
 rows.push(row)
 assert(error<=.014&&count>.9*c.length)
 assert(reversal.mean>.0005)
 assert(dense.mean<=open.mean+.0001)
}
assert(rows[0].open.mean>rows[0].dense.mean)
writeFileSync(resolve(dir,'energy.json'),JSON.stringify({turn,rows},null,2))
