import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','edgeproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function frame(i){
 return execFileSync('magick',['-limit','thread','1',resolve(dir,jobs[i].args.out),'-depth','8','rgb:-'],{maxBuffer:4e6})
}
function measure(i){
 const [a,b,c,d]=[0,1,2,3].map(k=>frame(i+k))
 const peaks=new Array(240).fill(0),open=new Array(240).fill(0),seen=new Array(240).fill(0)
 let below=0,lowered=0,changed=0,lit=0,pixels=0,max=0
 for(let j=0;j<b.length;j+=3){
    const diff=b[j]-a[j]
    const x=(c[j]+239)%240
    if(diff< -1)lowered++
    if(diff>=3)changed++
    max=Math.max(max,diff)
    if(d[j]>1)lit++
    if(!c[j]){
       if(diff>1||d[j]>1)below++
       continue
    }
    pixels++
    peaks[x]=Math.max(peaks[x],diff)
    if(Math.abs(c[j+1]-127.5)<12){
       open[x]+=c[j+2]/255
       seen[x]++
    }
 }
 const edge=peaks.slice(55,81)
 const samples=[55,60,65,70,75,80].map(k=>open[k]/seen[k])
 return {label:jobs[i].label,pixels,below,lowered,changed,lit,max,clear:edge.filter(x=>x>=15).length,edge,samples}
}
const scores=[0,4,8].map(measure)
writeFileSync(resolve(dir,'band.json'),JSON.stringify(scores,null,2))
console.log(scores)
assert(scores.every(s=>s.below===0&&s.lowered===0&&s.max>=10))
assert(scores[0].clear>=14,'The visible edge of the lower hook has too little sky reflection')
const predicted=[.905,.939,.950,.940,.940,.887]
assert(scores[0].samples.every((x,k)=>Math.abs(x-predicted[k])<.055),'Wrong sky fraction at the rolled edge')
