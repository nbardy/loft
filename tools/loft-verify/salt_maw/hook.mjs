// Put the same total increment on different sides of the wet edge.
import {jobs,save} from './vellum.mjs'
import {tables} from './tables.mjs'
const {live:p,t}=jobs('intrados')[17]
const rows=[
   ['Prior',0,.5],['Outside',.82,0],['Inside',.82,1],
   ['Both',.82,.5],['Shoulder',.82,.29],['Heavy',1.36,.5]
].map(([label,hook_m,hook_inset])=>[label,{hook_m,hook_inset}])
const stand={...p,channel:0}
const cases=rows.map(([label,v])=>[label,t,v,'FlightStamp Shell Through'])
cases.push(['Eye',t,{...rows[5][1],yaw:.55},'FlightStamp Shell'],
           ['Back',t,{},'FlightStamp Shell'],
           ['Early',2.686,{},'Shell'],['Early both',2.686,rows[3][1],'Shell'],
           ['Closed',6.891,{action:3},'Shell'],['Closed both',6.891,{...rows[3][1],action:3},'Shell'])
save('hookproof',cases.flatMap(([label,t,v,parts])=>parts.split(' ').map(dump=>({
   t,label,dump,ext:'.png',live:{...stand,...v}
}))), '332x336')
save('pivotproof',rows.flatMap(([label,v])=>['Shell','SpringTargets'].map(dump=>({
   label,t,dump,ext:'.png',live:{...stand,...v,inertia:0}
}))), '332x336')
save('upturn',[0,.18,.42,.64,.84,1].flatMap(hook_inset=>
   [.204,.427,.634,.82,1.212].map(hook_m=>({
      label:hook_m+' m   /   '+Math.round(100*hook_inset)+'% inside',
      heading:'Weight at the near tip',t,live:{...stand,hook_m,hook_inset}
   }))))
// Fix the lens to the original outer surface in WORLD space. Attaching
// to the skin itself would centre every new version of the hook.
const a=tables('tiedproof').read('Bridge','Shell')
const index=8*(241*393+95)
const [mark_x,mark_y,mark_z]=a.slice(index,index+3)
const mark={mount:4,mark_x,mark_y,mark_z,eye_m:-1,tripod_m:-1,pan:0,rise:0,focal_mm:118,height:14.72}
const angles=[['Under',-.068,-.14],['Slip',-.43,.086],['Inside',-.925,.3],['Across',.36,-.12],['Back',1.56,.56]]
save('hookface',rows.flatMap(([title,v])=>angles.map(([name,yaw,elevation])=>({
    label:title+'   /   '+name,heading:'A wet side and a dry side',t,
    live:{...stand,...mark,...v,yaw,elevation}
}))), '798x643')
