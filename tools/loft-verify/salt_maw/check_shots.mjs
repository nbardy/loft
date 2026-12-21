// A close insert may intentionally crop the animal or place the eye
// inside its mouth. Measure each shot before requiring a safe margin.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const keys=['left','right','top','bottom','nearest','clearance']
const min=a=>a.length?Math.min(...a):null
const margins=({lo,hi,inFront,count})=>inFront===count?[lo[0],lo[1],1-hi[0],1-hi[1]]:[]
const shotName=s=>s.split(' / ')[0]
const pct=x=>x==null?'—':Math.round(x*100)
for(const group of process.argv.slice(2)){
 const paths=resolve(root,group)
 const open=f=>JSON.parse(readFileSync(resolve(paths,f+'.json')))
 const image=open('manifest')
 const bounds=open('bounds')
 assert.equal(image.length,bounds.length)
 const byName=new Map()
 for(const [i,{label,args}] of image.entries()){
  const data=bounds[i],key=shotName(label)
  assert.equal(args.t,data.t)
  assert.equal(data.status,0)
  assert(data.screen&&data.screen.craft.length===args.live.skiffs)
  const row=byName.get(key)||[]
  if(row.length)assert(data.t>row.at(-1).t)
  const sail=data.screen.craft[0],face=data.screen.face[0]
  row.push({...data,i,sail:sail?min(margins(sail)):null,face:face?min(margins(face)):null})
  byName.set(key,row)
 }
 const summary=[]
 for(const [name,frames] of byName){
   const lows=[...keys,'sail','face'].map(k=>min(frames.map(g=>g[k]).filter(Number.isFinite)))
   const row=Object.fromEntries([...keys,'sail','face'].map((k,i)=>[k,lows[i]]))
   const walls=frames.map(g=>pct(g.top))
   const wings=frames.map(g=>pct(g.sail))
   const cropped=frames.filter(g=>g.above&&min(keys.slice(0,5).map(k=>g[k]))<0).map(g=>g.i)
   console.log(name,'roof',walls.join(' '),'sail',wings.join(' '),'ground',row.clearance?.toFixed(1),'cut',cropped.length)
   summary.push({name,n:frames.length,start:frames[0].i,first:frames[0].t,last:frames.at(-1).t,margins:row,cropped})
 }
 writeFileSync(resolve(paths,'shots.json'),JSON.stringify(summary,null,2))
}
