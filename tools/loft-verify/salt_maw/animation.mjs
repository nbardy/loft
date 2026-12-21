// Generate per-frame camera trajectories. Time is consumed by the Loft
// graph, so scrubbing and rendering a cut use exactly the same pose.
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const smooth=(a,b,t)=>{const u=Math.min(1,Math.max(0,(t-a)/(b-a)));return u*u*(3-2*u)}
export function wide(t) {
  const pivot=smooth(4.2,7.35,t),up=smooth(.8,3.25,t),sink=smooth(6,8.1,t)-smooth(9.2,12.4,t)
  return {height:53+9*up-20*sink,pan:-.08-.43*pivot,rise:-.095+.16*up-.21*sink,yaw:-.21+.4*pivot,elevation:-.019-.04*up+.34*pivot,closeup:0}
}
export function take(name,fps,start,duration,size,pose,options={}){
  const jobs=Array.from({length:Math.round(fps*duration)},(_,i)=>{
    const t=start+i/fps
    return {id:'f'+String(i).padStart(4,'0'),label:t.toFixed(2)+' s',size,t,ext:'.png',live:{action:1,...pose(t)},...options}
  })
  writeFileSync(resolve(root,name+'.json'),JSON.stringify(jobs))
}
