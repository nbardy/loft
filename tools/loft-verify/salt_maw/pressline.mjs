// Work in angular moments. Average directions cannot tell two parallel
// strokes from two crossing strokes whose bisector has the same tilt.
import {root} from './umber.mjs'
import {moments,report} from './crosslight.mjs'
import {level} from './pleat_height.mjs'
import {padChart} from './crest_chart.mjs'
import {cols} from './combing.mjs'
import {tables} from './tables.mjs'
import {jobs,save} from './vellum.mjs'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {cos,sin,PI,min,max,log,sqrt,round,abs}=Math
const read=p=>JSON.parse(readFileSync(resolve(root,p)))
const record=(p,d)=>writeFileSync(resolve(root,p),JSON.stringify(d,null,2))
const base=jobs('topcoat')[17],t=base.t
const lens=read('topcoat/manifest.json')[17].args
const {prior,goal}=read('grades/strokes.json')
const fields=['pleat_m','slack_m','pleat_slope','branches','fold_ease_m','deep_branches']
const profile=l=>Object.fromEntries(fields.map(k=>[k,l[k]??0]))
const start=profile(base.live)
const tensor=({angle,coherence})=>[coherence*cos(PI*angle/90),coherence*sin(PI*angle/90)]
function loss(test,baseline){
 let energy=0,weight=0
 for(let i=0;i<6;i++)for(const key of ['wide','fine']){
    const w=[2.3,1,1,1,1.2,1.1][i]*(key==='wide'?1:.64)
    const a=test[i][key],b=goal[i][key]
    const r=tensor(a),q=tensor(b)
    let x=r[0]-q[0],y=r[1]-q[1],contrast=a.contrast/b.contrast
    if(baseline){
       const before=prior[i][key],rest=baseline[i][key]
       const v=tensor(before),z=tensor(rest)
       x+=v[0]-z[0]
       y+=v[1]-z[1]
       contrast*=before.contrast/rest.contrast
    }
    energy+=w*(x*x+y*y+.1*log(contrast)**2)
    weight+=w
 }
 return sqrt(energy/weight)
}
const coarse=[.441,.468,.488,.514,.54]
const round4=x=>round(x*10000)/10000
function fit(){
 const {px,hidden,count}=padChart(tables('spanproof').read('Still','Shell'),lens)
 assert(hidden===0&&count===5635)
 const a=new Float64Array(cols)
 function scalar(p){
    const l={...lens.live,...p}
    for(const [k,x,y] of px)a[k]=level(x,y,l)
    return moments(a)
 }
 const zero=scalar(start)
 const grid=[]
 function sample(p){
    const estimated=scalar(p)
    const score=loss(estimated,zero)
    grid.push({p,score})
 }
 sample(start)
 for(const pleat_m of coarse)for(const slack_m of [1.39,1.72,2.1,2.46]){
    for(const fold_ease_m of [0,.82,1.47,1.85])for(const deep_branches of [0,.39,.82]){
       for(const tilt of [-.062,0,.062]){
          const pleat_slope=round4(-.208-.092*(slack_m-1.08)+.041*fold_ease_m+tilt)
          sample({...start,pleat_m,slack_m,pleat_slope,fold_ease_m,deep_branches})
       }
    }
 }
 const sort=()=>grid.sort((a,b)=>a.score-b.score)
 sort()
 const original=coarse.map(m=>grid.find(r=>r.p.pleat_m===m))
 for(const {p} of original){
    for(const arc of [-.14,0,.14])for(const tilt of [-.026,0,.026])for(const gap of [-.008,0,.008]){
       sample({...p,pleat_m:round4(p.pleat_m+gap),pleat_slope:round4(p.pleat_slope+tilt),slack_m:round4(p.slack_m+arc)})
    }
 }
 sort()
 const family=coarse.map(m=>grid.find(r=>abs(r.p.pleat_m-m)<.009))
 const winner=grid[0]
 assert(abs(loss(prior)-.298327122)<.000001)
 console.log('Control',loss(prior),'Tests',grid.length,'Predictions',family.map(r=>r.score.toFixed(4)))
 console.log('Strongest estimate',winner)
 report('New shape before lighting',scalar(winner.p))
 record('grades/pressline.json',{initial:loss(prior),winner,family,grid})
}
function proof(){
 const p={...start,fold_ease_m:1.85,deep_branches:.87,slack_m:1.92,pleat_slope:-.27,pleat_mm:34}
 save('gougeproof',jobs('forkproof').map(({label,live,t,ext})=>({label,t,live:{...live,...p},ext})), '417x337')
 const controls=[{},p]
 save('presscontrol',controls.flatMap((p,i)=>[0,77].map(channel=>({
    label:(i?'Deep':'Existing')+(channel?'   /   relief':'   /   print'),t,live:{...base.live,...p,channel}
 }))))
}
function plans(){
 const {winner:{p},family}=read('grades/pressline.json')
 const expose=(label,p)=>({label,t,live:{...base.live,...p}})
 const stages=[{p:start},...family]
 save('turnpad',stages.flatMap(({p})=>[0,.29,.61,.93,1.38].map(deep_branches=>expose(
   p.pleat_m+' m   /   '+p.slack_m+' m   /   '+deep_branches,{...p,deep_branches}
 ))))
 const {fold_ease_m:e,deep_branches:b}=p
 const profiles=[
    ['Original',start],['Curve',{...p,fold_ease_m:0,deep_branches:0}],
    ['Release',{...p,fold_ease_m:max(.84,e),deep_branches:0}],
    ['Cross',{...p,fold_ease_m:0,deep_branches:max(.63,b)}],
    ['Both',{...p,fold_ease_m:max(.84,e),deep_branches:max(.63,b)}],['Predicted',p]
 ]
 save('saddlecrease',profiles.flatMap(([name,k])=>[29,39,46,53,61].map(pleat_mm=>
   expose(name+'   /   '+pleat_mm+' mm',{...k,pleat_mm})
 )))
 const studio=jobs('finelines')
 save('uppercut',profiles.flatMap(([name,k])=>[0,2,6,13,18].map(n=>{
    const {live,t}=studio[n]
    return {label:name+'   /   '+live.height+' m',live:{...live,...k,pleat_mm:46},t}
 })),studio[0].size)
 const confirm=profiles.map(([label,p])=>({label,p}))
 record('grades/pressline-profiles.json',confirm)
}
function judge(){
 const score=[]
 for(const key of ['turnpad','saddlecrease']){
    const samples=read(key+'/strokes.json')
    for(const [i,{label,out,regions,patch,colors}] of samples.entries()){
       const p=jobs(key)[i].live
       score.push({key,i,label,out,...profile(p),mm:p.pleat_mm,score:loss(regions),patch,red:colors.at(-1)})
    }
 }
 score.sort((a,b)=>a.score-b.score)
 for(const r of score.slice(0,8))console.log(r.out,r.label,r.score.toFixed(4),r.patch.toFixed(2),r.red)
 const baseline=score.find(r=>r.out==='turnpad000.webp')
 assert(abs(baseline.score-loss(prior))<.00001)
 console.log('Baseline',baseline.score.toFixed(4),baseline.patch.toFixed(2),baseline.red)
 const top=score[0]
 report(top.out,read(top.key+'/strokes.json')[top.i].regions)
 record('grades/pressline-reading.json',score)
}
for(const name of process.argv.slice(2)){
 const run={proof,fit,plans,judge}[name]
 assert(run,'Unknown phase '+name)
 run()
}
