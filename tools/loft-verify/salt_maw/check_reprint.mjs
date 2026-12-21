// Print actual display RGB through the text .cube using an independent
// eight-corner sum. No access to masks, scene data or the GPU table.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const file=p=>readFileSync(resolve(root,p),'utf8')
const stock=JSON.parse(file('grades/swatches.json'))
const folder=process.argv[2]||'reproof'
const jobs=JSON.parse(file(folder+'/manifest.json'))
const cubes=stock.map(([name])=>Float64Array.from(file('grades/'+name+'.cube').trim().split('\n').slice(4).join(' ').split(' '),Number))
const raster=i=>execFileSync('magick',['-limit','thread','1',resolve(root,folder,jobs[i].args.out),'-depth','8','rgb:-'],{maxBuffer:6e6})
const report=[]
let negative
for(let i=0;i<jobs.length;i++){
 const {args:{live:p},label}=jobs[i]
 const image=raster(i)
 if(p.strength===0){negative=image;continue}
 const cube=cubes[p.stock]
 let peak=0,total=0,tail=0
 const value=new Float64Array(3)
 for(let j=0;j<image.length;j+=3){
   const x=32*negative[j]/255,y=32*negative[j+1]/255,z=32*negative[j+2]/255
   const a=Math.min(Math.floor(x),31),b=Math.min(Math.floor(y),31),c=Math.min(Math.floor(z),31)
   value.fill(0)
   for(let d=0;d<8;d++){
      const r=d&1,g=(d>>1)&1,h=d>>2
      const w=(1-Math.abs(x-a-r))*(1-Math.abs(y-b-g))*(1-Math.abs(z-c-h))
      const u=3*(a+r+33*(b+g+33*(c+h)))
      for(let k=0;k<3;k++)value[k]+=cube[u+k]*w
   }
   for(let k=0;k<3;k++){
      const error=Math.abs(Math.round(value[k]*255)-image[j+k])
      peak=Math.max(error,peak)
      total+=error
      if(error>3)tail++
   }
 }
 report.push({label,paper:stock[p.stock][0],samples:image.length,mean:total/image.length,peak,tail:tail/image.length})
}
console.table(report)
const target={reproof:15,umberproof:9}[folder]
assert(report.length===target&&report.every(x=>x.mean<1&&x.tail<.005))
writeFileSync(resolve(root,'grades',folder==='reproof'?'reprint.json':folder+'.json'),JSON.stringify(report,null,2))
