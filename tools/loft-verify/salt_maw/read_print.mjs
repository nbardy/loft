// A quiet area should survive a thumbnail. Measure the range in each
// 5 by 5 patch on a box-filtered miniature. Measure the visible parts
// at source resolution, where a sliver of enamel still has an address.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=f=>JSON.parse(readFileSync(resolve(root,f)))
const run=args=>execFileSync('magick',['-limit','thread','1',...args],{maxBuffer:64e6})
export function quiet(image){
 const data=run([image,'-filter','Box','-resize','120x128!','-depth','8','rgb:-'])
 const y=Float32Array.from({length:120*128},(_,i)=>.25*data[i*3]+.65*data[i*3+1]+.10*data[i*3+2])
 let still=0
 for(let j=0;j<124;j++)for(let i=0;i<116;i++){
    let low=255,high=0
    for(let b=j;b<j+5;b++)for(let a=i;a<i+5;a++){
       const value=y[b*120+a]
       low=Math.min(value,low)
       high=Math.max(value,high)
    }
    if(high-low<18)still++
 }
 return still/(124*116)
}
export function measure(print,mask,width,height){
 const image=run([print,'-depth','8','rgb:-']),parts=run([mask,'-depth','8','rgb:-'])
 assert(image.length===width*height*3&&image.length===parts.length)
 const n=width*height
 let total=0,outer=0,tongue=0,teeth=0,hot=0,margin=Infinity,upper=Infinity,fleck=0
 const flat=Buffer.alloc(n)
 for(let i=0;i<n;i++){
   const k=3*i,r=parts[k],g=parts[k+1],b=parts[k+2]
   if(!r&&!g&&!b){
      assert(i<n-width,'Open bottom edge '+print+' at '+(i%width))
      continue
   }
   if(r===255&&g===255&&b===0){flat[i]=4;continue}
   assert((r===255||g===255||b===255)&&r+g+b===255,'Lost mask codes')
   flat[i]=r?1:g?2:3
   total++
   const x=i%width,y=Math.floor(i/width)
   margin=Math.min(margin,x,width-1-x)
   upper=Math.min(upper,y)
   if(r)outer++
   if(g){
      tongue++
      if(image[k]-image[k+1]>71&&image[k+1]<87)hot++
   }
   if(b){
      teeth++
      if(image[k+1]>134)fleck++
   }
 }
 const q=quiet(print)
 return {flat,stats:{body:total/n,outer:outer/n,lining:tongue/n,enamel:teeth/n,bright:fleck/n,red:hot/n,margin:margin/width,upper:upper/height,quiet:q}}
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const masks=read('silks/manifest.json')
 const all=[]
 const pct=(x,n=1)=>(100*x).toFixed(n)
 const folder=resolve(root,'stencils')
 mkdirSync(folder,{recursive:true})
 const jobs=[]
 for(const [i,{label,args}] of masks.entries()){
   const dir=i<20?'folded':'spindles'
   const print=read(dir+'/manifest.json')[i%20]
   assert.equal(label,print.label)
   const [w,h]=args.size.split('x').map(Number)
   const {stats,flat}=measure(resolve(root,dir,print.args.out),resolve(root,'silks',args.out),w,h)
   all.push({label,dir,key:print.args.out,...stats})
   // Translate the five diagnostic labels to flat press colours. Use
   // the measured categorical image directly without re-tracing edges.
   const inks=[[231,207,159],[50,33,24],[180,60,31],[255,251,216],[198,142,82]]
   const out='stamp'+String(i).padStart(2,'0')+'.webp'
   const rgb=Buffer.alloc(w*h*3)
   for(let j=0;j<flat.length;j++){
      const c=inks[flat[j]]
      for(let k=0;k<3;k++)rgb[3*j+k]=c[k]
   }
   execFileSync('magick',['-limit','thread','1','-size',w+'x'+h,'-depth','8','rgb:-','-quality','95',resolve(folder,out)],{input:rgb})
   jobs.push({label:label.split(' ')[0]+'     /     '+[pct(stats.body),pct(stats.lining),pct(stats.enamel,3),pct(stats.quiet)].join('    '),args:{...args,out}})
 }
 assert.equal(all.length,40)
 for(const a of all)assert(a.body>.05&&a.upper>.02&&a.margin>.02,JSON.stringify(a))
 writeFileSync(resolve(root,'silks/areas.json'),JSON.stringify(all,null,2))
 writeFileSync(resolve(folder,'manifest.json'),JSON.stringify(jobs,null,2))
 for(let i=0;i<10;i++){
   const cut=all.slice(i*4,i*4+4)
   console.log(cut[0].label.split(' ')[0].padEnd(9),cut.map(x=>[pct(x.body),pct(x.lining),pct(x.enamel,3),pct(x.quiet)].join('/')).join('   '))
 }
}
