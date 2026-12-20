import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
// Match the crown and the scissor edge in the portrait rather than
// rewarding a larger tip that the camera cannot see.
const home=resolve(process.env.OUT||'out/sandworm_atlas',process.argv[2]||'cutproof')
const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const reports=[]
for(const {label,args} of jobs.filter(j=>j.args.t===0)){
 const k=args.live
 const a=readFileSync(resolve(home,args.out.replace('.webp','.bin')))
 const f=new Float32Array(a.buffer,a.byteOffset,a.length/4)
 const s=Math.sin,c=Math.cos,e=k.elevation,t=k.yaw
 const r=[c(t),0,-s(t)],u=[-s(t)*s(e),c(e),-c(t)*s(e)],b=[s(t)*c(e),s(e),c(t)*c(e)]
 const aim=[6,18,6].map((d,i)=>d+k.height*(k.pan*r[i]+k.rise*u[i]))
 const dot=(a,b)=>a.reduce((r,k,i)=>r+k*b[i],0)
 const point=(x,y)=>f.slice(8*(241*y+x),8*(241*y+x)+3)
 const log=[]
 for(let x=0;x<240;x++){
   const q=2*Math.PI*x/240-k.roll
   const phi=Math.atan2(s(q),c(q))
   const p=point(x,408)
   const d=p.map((w,j)=>w-aim[j])
   const scale=1.95/(1.95*k.height-dot(d,b))
   const y=.5-dot(d,u)*scale
   const thickness=Math.hypot(...point(x,400).map((v,j)=>v-point(x,416)[j]))
   const reach=f[8*(241*408+x)+5]
   log.push({x,phi,y,reach,thickness})
 }
 const tip=log.filter(a=>a.phi< -1.5&&a.phi> -2.4).sort((a,b)=>b.reach-a.reach)[0]
 const crotch=log.filter(a=>Math.abs(a.phi)>2.79).sort((a,b)=>a.reach-b.reach)[0]
 const tall=log.filter(a=>Math.abs(a.phi)<.78).sort((a,b)=>b.reach-a.reach)[0]
 const min=Math.min(...log.map(x=>x.thickness))
 reports.push({label,tip:tip.y,tip_m:tip.reach,clearance:crotch.y-tip.y,thick_m:tip.thickness,min,top:tall.y})
}
console.table(reports)
const [round,beak]=reports
const lift=beak.clearance-round.clearance
console.log({lift})
writeFileSync(resolve(home,'profile.json'),JSON.stringify(reports,null,2))
assert(reports.every(a=>a.min>.29&&a.top>0),'Clipped crest or a collapsing lip')
assert(lift>.026&&beak.thick_m<.7*round.thick_m,'Taper failed to read in the actual lens')
