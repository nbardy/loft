import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','mirrorproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function raw(i){
 const path=resolve(dir,jobs[i].args.out)
 return execFileSync('magick',['-limit','thread','1',path,'-depth','8','rgb:-'])
}
const linear=Array.from({length:256},(_,q)=>q<=10?q/3294.6:((q/255+.055)/1.055)**2.4)
function residual(a,b){
 let sq=0,den=0
 for(let i=0;i<a.length;i++){
   sq+=(linear[a[i]]-linear[b[i]])**2
   den++
 }
 return Math.sqrt(sq/den)
}
const records=[]
for(let i=0;i<jobs.length;i+=10){
 const [a,b,c,sum,probability,low,mid,high,before,after]=Array.from({length:10},(_,k)=>raw(i+k))
 assert(before.equals(after),'Light changed the substrate')
 const contributions=[0,0,0],mass=[0,0,0]
 let total=0,invalid=0,error=0,peak=0,covered=0
 for(let j=0;j<sum.length;j+=3){
   const m=linear[probability[j]]+linear[probability[j+1]]+linear[probability[j+2]]
   if(m>1.014){invalid++;continue}
   peak=Math.max(peak,m)
   covered++
   for(let k=0;k<3;k++){
      mass[k]+=linear[probability[j+k]]
      const f=j+k
      const channels=[a[f],b[f],c[f]]
      if(sum[f]===255||Math.max(...channels)===255)continue
      let v=0
      for(let d=0;d<3;d++){
        const value=linear[channels[d]]
        contributions[d]+=value
        v+=value
      }
      error=Math.max(error,Math.abs(v-linear[sum[f]]))
      total++
   }
 }
 const row={label:jobs[i].label,covered,peak,invalid,error,sky:mass[0]/covered,body:mass[1]/covered,sand:mass[2]/covered,
   skyL:contributions[0]/total,bodyL:contributions[1]/total,groundL:contributions[2]/total,rms2:residual(low,high),rms8:residual(mid,high)}
 records.push(row)
}
console.table(records)
writeFileSync(resolve(dir,'breakdown.json'),JSON.stringify(records,null,2))
assert(records.every(r=>r.error<.018&&r.invalid===0&&r.covered>70000))
assert(records.some(r=>r.bodyL>r.skyL))
assert(records.some(r=>r.groundL>0))
assert(records.every(r=>r.rms8<r.rms2))
