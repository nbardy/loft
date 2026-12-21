// Measure shadows and the light at the flank without tracing a source
// outline. The statistic is independent of the width of the anatomy.
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {root,mean,hex,avg,gap,reading} from './umber.mjs'
const cuts=[.41,.51,.62,.72,.81]
const luma=([r,g,b])=>.25*r+.65*g+.10*b
function read(file){
   const n=384
   const data=execFileSync('magick',['-limit','thread','1',file,'-colorspace','sRGB','-filter','Box','-resize',n+'x'+n+'!','-depth','8','rgb:-'])
   assert.equal(data.length,3*n*n)
   function point(x,y){let k=3*(x+n*y);return [data[k],data[k+1],data[k+2]]}
   return cuts.map(h=>{
       const mid=Math.round(h*n)
       const belt=[]
       let light=0,total=0
       for(let y=mid-4;y<=mid+4;y++){
          let hits=[],part=[]
          for(let x=0;x<n;x++){
             const v=point(x,y)
             if(luma(v)<130){
                part.push(v)
             }else{
                if(part.length>hits.length)hits=part
                part=[]
             }
          }
          if(part.length>hits.length)hits=part
          if(hits.length<28)throw Error('Missing shadow at '+h+' on '+file)
          for(const v of hits){
             if(luma(v)>=76)light++
             total++
             belt.push(v)
          }
       }
       belt.sort((a,b)=>luma(a)-luma(b))
       const values=[[.08,.28],[.31,.59],[.69,.82],[.88,.97]].map(([a,b])=>avg(belt.slice(a*total,b*total)))
       return {h,dark:luma(values[0]),bright:luma(values[3]),light:light/total,colours:values.map(hex)}
   })
}
const target=resolve(root,'grades/turn.json')
if(process.env.REFERENCE)writeFileSync(target,JSON.stringify(read(process.env.REFERENCE),null,2))
const goal=JSON.parse(readFileSync(target))
function compare(profile){
    const slope=profile[4].dark-profile[2].dark
    const turn=mean(profile.slice(0,3).map(o=>o.light))
    const shadow=mean(profile.map(({colours},i)=>mean(colours.map((s,j)=>
       gap([0,2,4].map(k=>parseInt(s.slice(k,k+2),16)),goal[i].colours[j])))))
    return {slope,turn,shadow}
}
function show(label,profile){
  console.log(label,profile.map(x=>x.dark.toFixed(1)).join(' '),'/',profile.map(x=>x.bright.toFixed(1)).join(' '),'/',Object.values(compare(profile)).map(x=>x.toFixed(3)).join(' '))
}
show('Indication',goal)
for(const name of process.argv.slice(2)){
    if(name.endsWith('.webp')){
       const profile=read(resolve(root,name))
       show(name,profile)
       continue
    }
    const path=resolve(root,name)
    const manifest=JSON.parse(readFileSync(resolve(path,'manifest.json')))
    const rows=manifest.map(({args,label},i)=>{
       const file=resolve(path,args.out)
       const profile=read(file)
       const {patch,haze}=reading(file)
       const {slope,turn,shadow}=compare(profile)
       return {label,i,profile,slope,turn,shadow,patch,haze,file:args.out}
    })
    writeFileSync(resolve(path,'belly.json'),JSON.stringify(rows))
    const ranked=rows.filter(x=>x.patch<3.6&&x.haze<2.4).sort((a,b)=>a.shadow-b.shadow)
    show(rows[0].file,rows[0].profile)
    for(const x of ranked.slice(0,4))show(x.file,x.profile)
}
