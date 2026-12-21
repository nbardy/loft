// Project the captured 3D surface at the hero angle and fit a direction
// in its deformed rest chart. The final measurements use lit Loft shots.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {root} from './umber.mjs'
import {brush,n,cols} from './combing.mjs'
import {level} from './pleat_height.mjs'
import {padChart} from './crest_chart.mjs'
const {abs}=Math
const data=path=>JSON.parse(readFileSync(resolve(root,path)))
const {read}=tables('portproof')
const shell=read('Fold 3.924','Shell')
const {live:l,size}=data('terra/manifest.json')[8].args
const {px,U,V,eye,count,hidden}=padChart(shell,{live:l,size})
const a=new Float64Array(cols)
console.log({eye,count,hidden,u:U[n*n/2+n/2],v:V[n*n/2+n/2]})
assert.equal(hidden,0)
function score(p){
 const settings={...l,...p}
 for(const [k,x,y] of px)a[k]=level(x,y,settings)
 return {...p,...brush(a)}
}
const prior=data('velour/direction.json').map(({pleat_slope,slack_m,pleat_m,branches,wide,fine,out})=>{
 const estimate=score({pleat_slope,slack_m,pleat_m,branches})
 return {out,estimate,wide,fine}
})
const delta=(x,y)=>((x-y+270)%180)-90
const report=prior.filter(q=>q.wide.coherence>.45)
const dev=report.map(q=>delta(q.estimate.wide.angle,q.wide.angle))
const mae=dev.reduce((s,x)=>s+abs(x),0)/dev.length
console.log('Earlier strong strokes',dev.length,'mean absolute error',mae.toFixed(2))
console.log('Earlier print',prior[10].estimate.wide,prior[10].wide)
const grid=[]
for(const pleat_m of [.408,.488,.581])for(const branches of [.286,.833]){
  for(const slack_m of [-.41,.43,1.08,1.76,2.52])
  for(const pleat_slope of [-.678,-.514,-.347,-.179,0,.171,.36,.54,.677]){
    const v=score({pleat_m,branches,slack_m,pleat_slope})
    v.loss=abs(delta(v.wide.angle,-25))+.54*abs(delta(v.fine.angle,-26))+
       .25*abs(delta(v.upper.angle,v.foot.angle))+31*abs(v.wide.coherence-.65)+14*abs(v.fine.coherence-.6)
    grid.push(v)
  }
}
grid.sort((a,b)=>a.loss-b.loss)
for(const q of grid.slice(0,9)){
 console.log(q.pleat_m,q.branches,q.slack_m,q.pleat_slope,...[q.wide.angle,q.fine.angle,q.wide.coherence,q.loss].map(a=>a.toFixed(2)))
}
writeFileSync(resolve(root,'grades/pleat_direction.json'),JSON.stringify({eye,count,hidden,mae,prior,grid},null,2))
