// A moving silhouette can leave a carefully framed still between poses.
// The semantic material pass is unfiltered, including the horizon line.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
export function frame(name,{label,args}){
 const [w,h]=args.size.split('x').map(Number)
 const pixels=execFileSync('magick',['-limit','thread','1',resolve(root,name,args.out),'-depth','8','rgb:-'],{maxBuffer:64e6})
 assert.equal(pixels.length,3*w*h)
 let top=h,left=w,right=w,last=-1,hole=0,bed=0,outer=0,lining=0,ivory=0
 for(let i=0;i<w*h;i++){
   const k=i*3,r=pixels[k],g=pixels[k+1],b=pixels[k+2]
   if(r+g+b===0){if(i>=w*(h-1))hole++;continue}
   if(r===255&&g===255&&b===0){bed++;continue}
   assert((r===255||g===255||b===255)&&r+g+b===255,'Fractional mask')
   if(r)outer++
   if(g)lining++
   if(b)ivory++
   const x=i%w,y=Math.floor(i/w)
   left=Math.min(left,x)
   right=Math.min(right,w-1-x)
   last=Math.max(last,y)
   top=Math.min(top,y)
 }
 const n=w*h
 return {label,time:args.t,top:top/h,left:left/w,right:right/w,bottom:1-(last+1)/h,hole,bed:bed/n,
    body:(outer+lining+ivory)/n,lining:lining/n,ivory:ivory/n}
}
export function checkGate(name){
 const manifest=JSON.parse(readFileSync(resolve(root,name,'manifest.json')))
 const data=manifest.map(job=>frame(name,job))
 writeFileSync(resolve(root,name,'framing.json'),JSON.stringify(data,null,2))
 const worst=key=>data.reduce((a,b)=>a[key]<b[key]?a:b)
 const summary=Object.fromEntries(['top','left','right','bottom','bed'].map(k=>[k,[worst(k)[k],worst(k).time]]))
 console.log(name,summary)
 assert(data.every(d=>d.hole===0),'No sky below the bed')
 assert(data.every(d=>d.left>0&&d.right>0&&d.bottom>0&&d.top>.025),'Gate has too little headroom')
 assert(summary.top[0]<.1,'Unused upper gate')
 return data
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1]))checkGate(process.argv[2]||'panproof')
