// Use an owner's reference only for aggregate colour measurements.
// Neither the source nor any pixels enter a Loft scene or the atlas.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const n=300
const hex=c=>'#'+c.map(x=>Math.round(x).toString(16).padStart(2,'0')).join('')
export function lab(rgb){
  const [r,g,b]=rgb.map(x=>x<=10.31475?x/3294.6:Math.pow((x/255+.055)/1.055,2.4))
  const L=Math.cbrt(.41222147*r+.53633254*g+.05144599*b)
  const M=Math.cbrt(.2119035*r+.68069955*g+.10739696*b)
  const S=Math.cbrt(.08830246*r+.28171884*g+.6299787*b)
  return [.21045426*L+.79361779*M-.00407205*S,1.9779985*L-2.4285922*M+.4505937*S,.02590404*L+.78277177*M-.80867577*S].map(x=>100*x)
}
const gap=(a,b)=>Math.hypot(...a.map((x,i)=>x-b[i]))
const avg=list=>[0,1,2].map(k=>list.reduce((s,x)=>s+x[k],0)/list.length)
const y=c=>.25*c[0]+.65*c[1]+.10*c[2]
export function samples(src){
  const bytes=execFileSync('magick',['-limit','thread','1',src,'-colorspace','sRGB','-filter','Box','-resize',n+'x'+n+'!','-depth','8','rgb:-'])
  if(bytes.length!==3*n*n)throw Error('Unexpected raster')
  const region=(x0,x1,y0,y1)=>{
    const cells=[]
    for(let j=Math.round(n*y0);j<n*y1;j++)for(let i=Math.round(n*x0);i<n*x1;i++){
      const k=3*(i+j*n)
      cells.push([bytes[k],bytes[k+1],bytes[k+2]])
    }
    return cells
  }
  const air=[.05,.28,.49,.68].map(z=>region(.06,.32,z,z+.08))
  const face=region(.42,.9,.17,.73).sort((a,b)=>y(a)-y(b))
  const body=[[.03,.08],[.24,.32],[.52,.61]].map(([a,b])=>face.slice(a*face.length,b*face.length))
  return [...air,...body]
}
function measure(src){
  const colors=samples(src).map(avg)
  return {colors:colors.map(hex),lab:colors.map(lab),light:colors.map(y)}
}
if(fileURLToPath(import.meta.url)===resolve(process.argv[1])){
const target=process.env.REFERENCE?measure(resolve(process.env.REFERENCE)):JSON.parse(readFileSync(new URL('reference_tones.json',import.meta.url)))
const results=[]
for(const key of process.argv.slice(2)){
 const actual=measure(resolve(root,key))
 const delta=actual.lab.map((v,k)=>gap(v,target.lab[k]))
 const signed=actual.light.map((v,k)=>v-target.light[k])
 results.push({key,...actual,delta,signed})
}
console.log(['Target',...target.colors].join('  '))
for(const a of results)console.log(a.key,a.colors.join(' '),'  Δ',a.delta.map(x=>x.toFixed(1)).join(' '),'  luma',a.signed.map(Math.round).join(' '))
if(process.env.TONES)writeFileSync(resolve(root,'grades',process.env.TONES+'.json'),JSON.stringify({target,results},null,2))
}
