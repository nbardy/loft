// Measure the light the spectator sees on the left-facing shoulder.
// The outermost 1.5% can contain a bright sky pixel at the silhouette.
// Use fixed intervals on the original broad-shoulder projection for
// every lighting plan. A different camera invalidates that projection.
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {root,mean,avg,hex} from './umber.mjs'
const read=name=>JSON.parse(readFileSync(resolve(root,name+'.json')))
const {size,live,rows}=read('neckprobe/opposite')
const [w,h]=size.split('x').map(Number)
const luma=([r,g,b])=>.25*r+.65*g+.1*b
function sample(src,{hits,y}){
 const Y=Math.floor(h*y)
 function patch(u,v){
   const points=hits.slice(Math.round(u*hits.length),Math.round(v*hits.length))
   const rgb=avg(points.flatMap(({x})=>[-2,-1,0,1,2].map(d=>{
      const k=3*((Y+d)*w+x)
      return src.subarray(k,k+3)
   })))
   return {value:luma(rgb),hex:hex(rgb)}
 }
 const left=patch(.015,.118),back=patch(.125,.256),core=patch(.32,.53),edge=patch(.86,.973)
 return {y,left,back,core,edge,relief:left.value-core.value}
}
for(const set of process.argv.slice(2)){
 const results=[]
 for(const [i,{args,label}] of read(set+'/manifest').entries()){
    if(set==='parasol'&&(i<6||i>=12))continue
    assert.equal(args.size,size)
    for(const k of ['yaw','elevation','height','rise','pan','shoulder','haunch','focal_mm']){
       assert.equal(live[k],args.live[k],set+' '+k)
    }
    const pixels=execFileSync('magick',['-limit','thread','1',resolve(root,set,args.out),'-colorspace','sRGB','-depth','8','rgb:-'],{maxBuffer:4*w*h})
    assert.equal(pixels.length,3*w*h)
    const data=rows.map(row=>sample(pixels,row))
    const low=mean(data.slice(4,6).map(x=>x.relief))
    const mid=mean(data.slice(1,4).map(x=>x.core.value))
    const bleed=data[1].relief
    results.push({label,i,low,mid,bleed,data})
 }
 writeFileSync(resolve(root,set,'rake.json'),JSON.stringify(results,null,2))
 const show=({i,low,mid,bleed,data})=>console.log(set,i,'left',data.map(x=>x.left.value.toFixed(1)).join(' '),'core',mid.toFixed(1),'relief',low.toFixed(1),'spill',bleed.toFixed(1))
 for(const row of results.slice(0,1))show(row)
 for(const row of results.filter(r=>r.mid<48&&r.bleed<12).sort((a,b)=>b.low-a.low).slice(0,5))show(row)
}
