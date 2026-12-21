// Check against the encoded part order. Never accept an unordered list
// of sidecars since the final segment often has a different duration.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const name=process.argv[2]
const dir=resolve(root,name)
const read=path=>JSON.parse(readFileSync(resolve(dir,path)))
const frames=read('manifest.json')
const files=readFileSync(resolve(dir,'concat.txt'),'utf8').trim().split('\n')
const all=[]
for(const line of files){
 const [,number]=line.match(/^file 'part-(\d+)\.mp4'$/)
 assert.equal(+number,all.length)
 all.push(...read('bounds-'+number+'.json'))
}
assert.equal(all.length,frames.length)
const length=a=>Math.hypot(...a)
const delta=(a,b)=>a.map((x,i)=>x-b[i])
const unit=a=>assert(Math.abs(length(a)-1)<1e-5)
let maxShift=0,maxPan=0,maxArea=0,maxJump=0,maxHeadSpeed=0,clearance=Infinity
let minArea=Infinity,minRange=Infinity,maxRange=0
const velocity=[],ranges=[]
for(const [i,view] of all.entries()){
 const {camera,t,tube,panAxis,back,vents,runners}=view
 const {args,label}=frames[i]
 assert.equal(t,args.t)
 assert.equal(i,args.frame)
 assert.equal(view.status,0)
 assert.equal(vents.length,2)
 assert.equal(runners.length,args.live.skiffs)
 assert.equal(tube.length,5)
 for(const v of [camera,...vents,...runners])assert(v.every(Number.isFinite))
 for(const s of tube){
    assert(s.centre.every(Number.isFinite))
    assert(s.area>0&&s.area<4000&&s.open>=0&&s.open<=1)
    unit(s.axis)
 }
 unit(panAxis)
 unit(back)
 const lip=tube[0]
 const range=length(delta(camera,lip.centre))
 minArea=Math.min(minArea,lip.area)
 maxArea=Math.max(maxArea,lip.area)
 minRange=Math.min(minRange,range)
 maxRange=Math.max(maxRange,range)
 if(view.clearance!==null)clearance=Math.min(clearance,view.clearance)
 const prev=all[i-1]
 const cut=!prev||label.split(' / ')[0]!==frames[i-1].label.split(' / ')[0]&&label.includes(' / ')
 const v=cut?[0,0,0]:delta(camera,prev.camera)
 const pan=cut?0:length(delta(back,prev.back))
 const speed=cut?0:24*length(delta(lip.centre,prev.tube[0].centre))
 const jump=cut?0:length(delta(v,velocity.at(-1)))
 maxShift=Math.max(maxShift,length(v))
 maxPan=Math.max(maxPan,pan)
 maxJump=Math.max(maxJump,jump)
 maxHeadSpeed=Math.max(maxHeadSpeed,speed)
 velocity.push(v)
 ranges.push({i,t,cut,range,speed,shift:length(v),pan,jump})
}
const summary={name,frames:all.length,minArea,maxArea,minRange,maxRange,clearance,maxPan,maxShift,maxJump,maxHeadSpeed}
console.log(summary)
writeFileSync(resolve(dir,'bounds.json'),JSON.stringify(all))
writeFileSync(resolve(dir,'path.json'),JSON.stringify({summary,ranges}))
