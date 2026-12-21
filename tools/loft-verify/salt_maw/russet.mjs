// Five strips across the posed animal, from the quiet shadow into
// the warm edge. The target stores only 25 coarse colour samples.
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {root,mean,avg,hex} from './umber.mjs'
import assert from 'node:assert/strict'
const read=name=>JSON.parse(readFileSync(resolve(root,name+'.json')))
const {size,live,rows}=read('neckprobe/opposite')
const [w,h]=size.split('x').map(Number)
const ranges=[[.29,.53],[.59,.69],[.69,.79],[.79,.89],[.89,.965]]
const light=([r,g,b])=>.25*r+.65*g+.1*b
const target=[
 [[48,35,21],[76,40,23],[120,48,24],[145,51,25],[201,70,28]],
 [[46,35,21],[82,41,22],[86,42,23],[104,45,23],[152,57,26]],
 [[46,35,21],[50,36,22],[50,36,21],[87,43,23],[92,44,23]],
 [[50,36,22],[52,37,22],[54,37,22],[56,39,23],[75,43,23]],
 [[56,38,22],[55,37,22],[61,37,22],[65,38,22],[82,44,23]]
]
const pixels=path=>execFileSync('magick',['-limit','thread','1',resolve(root,path),'-depth','8','rgb:-'],{maxBuffer:4*w*h})
const base=pixels('topcoat/topcoat017.webp')
function analyse(src){
   assert.equal(src.length,w*h*3)
   const bands=rows.slice(0,5).map(({y,hits})=>{
      const lo=hits[0].x,W=hits.at(-1).x+1-lo
      return ranges.map(([u,v])=>{
        const points=[]
        for(let j=-9;j<=9;j++)for(let x=Math.round(lo+u*W);x<lo+v*W;x++){
            const k=3*(x+w*(Math.round(y*h)+j))
            points.push(src.subarray(k,k+3))
        }
        const color=avg(points),value=light(color)
        return {color,value,spread:Math.sqrt(mean(points.map(p=>(light(p)-value)**2)))}
      })
   })
   const errors=bands.map((row,i)=>row.map((q,k)=>{
      const other=target[i][k],d=q.color.map((x,b)=>x-other[b])
      // Two equal brightnesses can stand on opposite sides of a hue
      // change. Check the thermal turn in the red and green separately.
      return .54*light(d)**2+.115*d[0]**2+.26*d[1]**2+.085*d[2]**2
   }))
   const score=Math.sqrt(mean(errors.flat()))
   const middle=mean(bands.slice(0,3).map(a=>a[0].value))
   const heat=mean(bands.slice(0,2).map(a=>a[2].value))
   let delta=0,taps=0
   for(let y=122;y<233;y++)for(let x=517;x<620;x++)for(let c=0;c<3;c++){
      const i=3*(x+w*y)+c
      delta+=Math.abs(src[i]-base[i]);taps++
   }
   return {score,middle,heat,pad:delta/taps,bands}
}
function log({name,score,middle,heat,pad,bands}){
   const describe=bands.map(a=>a.map(b=>Math.round(b.value)).join('/'))
   console.log(name,score.toFixed(2),middle.toFixed(1),heat.toFixed(1),pad.toFixed(3),describe.join(' '),hex(bands[0][2].color))
}
log({name:'Prior',...analyse(base)})
for(const set of process.argv.slice(2)){
   const data=read(set+'/manifest').map(({label,args},i)=>{
      assert.equal(size,args.size)
      for(const k of ['yaw','elevation','height','rise','pan','shoulder','haunch','focal_mm']){
          assert.equal(live[k],args.live[k],set+' '+k)
      }
      const src=pixels(set+'/'+args.out)
      if(set==='rimarc'&&args.live.arc_gain===0)assert(src.equals(base))
      return {name:args.out,label,i,...analyse(src)}
   })
   writeFileSync(resolve(root,set,'fire.json'),JSON.stringify(data,null,2))
   for(const entry of data.sort((a,b)=>a.score-b.score).slice(0,6))log(entry)
   log(data.at(-1))
}
