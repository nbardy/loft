import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','rimproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const file=i=>resolve(dir,jobs[i].args.out)
const read=i=>readFileSync(file(i).replace('.png','.bin'))
const png=i=>execFileSync('magick',['-limit','thread','1',file(i),'-depth','8','rgb:-'],{maxBuffer:4e6})
// The later plates also have room for three survey rigs. This proof
// is uncrewed, so the extra light storage must all be dark.
const dim=jobs[0].args.live.skiffs===undefined?200322:220826
const mixed=(a,b,t)=>a.map((x,k)=>x+(b[k]-x)*t)
const norm=(a,b)=>Math.hypot(...a.map((x,k)=>x-b[k]))
function check(i){
 const a=read(i),b=read(i+1)
 assert.equal(a.length,dim*64)
 assert.equal(b.length,dim*96)
 assert(a.subarray(200322*64).every(x=>x===0)&&b.subarray(200322*96).every(x=>x===0))
 assert(b.equals(read(i+2)),'View-dependent edge illumination')
 const xyz=j=>[0,4,8].map(d=>a.readFloatLE(64*j+d))
 const value=j=>a.readFloatLE(64*j+44)
 let worst=0,total=0,highest=0,lowest=1,under=0,underCount=0
 const around=[]
 for(let x=0;x<=240;x++){
   const p=xyz(408*241+x)
   let sum=0,width=0
   for(let y=396;y<=420;y+=2){
     const j=241*y+x
     const d=norm(xyz(j-241),xyz(j+241))
     width+=d
     sum+=d*value(j)*Math.exp(-.86*norm(xyz(j),p))
   }
   const along=sum/width
   around.push(along)
   for(let y=400;y<560;y++){
     let pred=along
     const v=y*241+x
     if(y>416){
       const t=400-.16875/.16*(y-416)
       const j=Math.floor(t)*241+x,z=t%1
       const d=norm(xyz(v),mixed(xyz(j),xyz(j+241),z))
       pred=(value(j)+(value(j+241)-value(j))*z)*Math.exp(-.72*d)
       under=Math.max(under,pred)
       if(pred>.025)underCount++
     }
     const obs=b.readFloatLE(96*v+92)
     worst=Math.max(worst,Math.abs(obs-pred))
     highest=Math.max(highest,obs)
     lowest=Math.min(lowest,obs)
     total+=obs
   }
 }
 const old=png(i+3),now=png(i+1),chart=png(i+5),accent=png(i+6)
 const marks=[0,0,0]
 let changed=0,lit=0,step=0,darker=0
 for(let k=0;k<now.length;k+=3){
   for(let n=0;n<3;n++)if(chart[k+n]>127)marks[n]++
   const d=now[k]-old[k]
   if(d>=3)changed++
   if(d< -1)darker++
   if(accent[k]>80)lit++
   step=Math.max(step,d)
 }
 const n=now.length/3
 return {label:jobs[i].label,worst,lowest,highest,under,underCount,mean:total/(241*160),rim85:around[85],rim61:around[61],
  marks,lit,changed:changed/n,step,darker:darker/n,around}
}
const tests=[0,7,14].map(check)
writeFileSync(resolve(dir,'integration.json'),JSON.stringify(tests,null,2))
console.log(tests.map(({around,...r})=>r))
assert(tests.every(r=>r.worst<.00002&&r.lowest>=0&&r.highest<=1&&r.underCount>0))
assert(tests[0].marks[0]>30&&tests[0].marks[1]>30&&tests[0].step>=12)
assert(tests[0].changed<.03,'The accent fills the face')
