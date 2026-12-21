import {jobs,save} from './vellum.mjs'
const bench=jobs('strainproof39')[1].live
const film=jobs('dailies1')[12].live
const {brow_bridge,brow_slope_m,brim_m}=bench
const timed={...film,brow_bridge,brow_slope_m,brim_m}
function pair(frame,label,live){
   return [0,1].map(brow_flex=>({
      label:label+' '+brow_flex,t:frame/24,ext:'.png',dump:'Shell',
      live:{...live,brow_flex,channel:62,samples:1,subframe:1}
   }))
}
save('yieldproof',[177.75,178.25].flatMap(frame=>[
   ...[0,.44,.65,.8].flatMap(splay=>pair(frame,frame+' at '+splay,{...bench,splay})),
   ...pair(frame,frame+' planted',timed),
   ...pair(frame,frame+' free',{...timed,splay:0})
]),'208x214')
save('roundproof',[177.75,178.25].flatMap(frame=>
   [0,.26,.48,.93,1.52,2.41,3].flatMap(spread_soft_m=>
      pair(frame,frame+' at '+spread_soft_m,{...bench,splay:.8,spread_soft_m}))),
   '208x214')
save('printproof',[['Clean',bench,0],['Change',bench,1.52],['Coated',timed,0],
   ['Spread',timed,1.52],['Twice',timed,1.52],['Again',timed,0]].map(([label,p,spread_soft_m])=>({
    label,t:178.25/24,ext:'.png',dump:'FlightStamp',
    live:{...p,spread_soft_m,channel:62,samples:1,subframe:1}
   })), '208x214')
