import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const p=resolve(process.env.OUT||'out/sandworm_atlas','grades')
const swatches=JSON.parse(readFileSync(resolve(p,'swatches.json')))
const report=[]
for(const [i,[name]] of swatches.entries()){
 const lines=readFileSync(resolve(p,name+'.cube'),'utf8').trim().split('\n')
 const colors=lines.slice(4).map(l=>l.split(' ').map(Number))
 if(colors.length!==35937||colors.some(c=>c.length!==3||c.some(v=>!Number.isFinite(v)||v<0||v>1)))throw Error('Malformed stock '+name)
 let last=-1
 for(let i=0;i<=32;i++){
  const [r,g,b]=colors[1123*i]
  const l=.25*r+.65*g+.1*b
  if(l<=last)throw Error('Reversed neutral ramp '+name)
  last=l
 }
 if(name==='Silver'&&colors.some(c=>c[0]!==c[1]||c[1]!==c[2]))throw Error('Tinted silver')
 if(name==='Camera'&&colors.some((c,j)=>c.some((x,k)=>x!==Math.floor(j/33**k)%33/32)))throw Error('Camera plate is not neutral')
 let worst=null
 if(process.argv.includes('--gpu')){
   const file=resolve(p,'../cubeproof/cubeproof'+String(i).padStart(3,'0')+'.bin')
   const packed=readFileSync(file)
   if(packed.length!==colors.length*4)throw Error('Wrong GPU grade size')
   worst=0
   colors.forEach((c,j)=>{
     const q=packed.readUInt32LE(j*4)
     c.forEach((x,axis)=>{
       const code=(q>>>(10*axis))&1023
       worst=Math.max(worst,Math.abs(x-code/1023))
     })
   })
   // A packed 10-bit channel can differ by half a code, plus rounding
   // in the GPU f32 multiply-add and the decimal text writer.
   if(worst>.5/1023+.000002)throw Error(name+' stock changed on GPU, max error '+worst)
 }
 report.push({name,nodes:colors.length,neutralIncreasing:true,maxGpuError:worst})
}
console.table(report)
if(process.argv.includes('--gpu'))writeFileSync(resolve(p,'agreement.json'),JSON.stringify(report,null,2))
