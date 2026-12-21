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
