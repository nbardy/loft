// Inspect quiet sky, away from the subject. Equalise the field of view,
// then compare local luma differences across several separations.
import {execFileSync} from 'node:child_process'
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const report=[]
for(const file of process.argv.slice(2)){
 const n=832
 const rgb=execFileSync('magick',['-limit','thread','2',resolve(root,file),'-colorspace','sRGB','-resize',n+'x'+n+'!','-depth','8','rgb:-'],{maxBuffer:n*n*4})
 const l=i=>.25*rgb[3*i]+.65*rgb[3*i+1]+.1*rgb[3*i+2]
 const scale=[1,2,4,8,16,32].map(step=>{
    let sum=0,count=0
    for(let y=21;y<148;y++)for(let x=42;x<268;x++){
       let d=l(y*n+x)-l(y*n+x+step)
       sum+=d*d;count++
    }
    return Math.sqrt(sum/count)
 })
 console.log(file,scale.map(x=>x.toFixed(2)).join('   '))
 report.push({file,scale})
}
if(process.env.FIBRE)writeFileSync(resolve(root,'grades',process.env.FIBRE+'.json'),JSON.stringify(report,null,2))
