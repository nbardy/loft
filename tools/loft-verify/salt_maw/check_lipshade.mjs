import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const path=f=>resolve(root,'lipshade',f)
const manifest=JSON.parse(readFileSync(path('manifest.json')))
function get(i){
   const file=path(manifest[i].args.out)
   return execFileSync('magick',['-limit','thread','1',file,'-crop','225x245+468+68','+repage','-depth','8','rgb:-'])
}
function measure(i){
   const name=manifest[i].label.split('   /   ')[0]
   const sun=get(i),edge=get(i+1),light=get(i+2),color=get(i+4)
   const samples=[],runs=[]
   let length=0,litLength=0,area=0,intensity=0,pixels=0
   for(let x=0;x<225;x++){
      let best=20,row=-1
      for(let y=0;y<245;y++){
         const j=3*(225*y+x),v=edge[j+1]
         if(v>best){best=v;row=y}
         if(v>20){area+=v/255;intensity+=v*light[j]/(255*255);pixels++}
      }
      if(row<0){length=0;litLength=0;continue}
      const k=3*(225*row+x)
      length++
      litLength=light[k]>30?litLength+1:0
      runs.push([length,litLength])
      samples.push({x:x+468,y:row+68,edge:best,sun:sun[k],light:light[k],rgb:[...color.subarray(k,k+3)]})
   }
   const widest=i=>Math.max(0,...runs.map(v=>v[i]))
   assert(area>0)
   const anchors=[522,574,621,637].map(x=>samples.find(k=>k.x===x)?.y??null)
   const res={name,area,pixels,coverage:intensity/area,marks:widest(0),sunlit:widest(1),anchors}
   console.log(name,res.marks,res.sunlit,anchors,res.coverage.toFixed(3))
   return {...res,samples}
}
const rows=Array.from({length:8},(_,i)=>measure(i*5))
writeFileSync(path('report.json'),JSON.stringify(rows,null,2))
