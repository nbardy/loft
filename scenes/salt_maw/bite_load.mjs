// Reuse every earlier time stamp. The twelve quarter-frames include
// the two changes of sign that were invisible at normal shutter speed.
import {save,jobs} from './vellum.mjs'
const original=[12,24].flatMap(i=>jobs('mooringproof'+i).filter(s=>{
    const [name,k]=s.label.split(' ')
    return ['Held','Tied'].includes(name)&&+k>=21&&+k<=29
})).concat([0,13,26,39].flatMap(i=>jobs('strainproof'+i)))
original.sort((a,b)=>a.t-b.t||a.live.brow_flex-b.live.brow_flex)
if(original.length!==122)throw Error('Incomplete turn')
for(let i=0;i<61;i+=16){
   const series=original.slice(2*i,2*(i+16)).map(({id,t,live,label})=>({
      t,label:(live.brow_flex?'Moving':'Rest')+' '+24*t,
      live:{...live,splay:.8,spread_soft_m:1.52,subframe:1,samples:1},
      dump:'Shell',ext:'.png',source:{id,label}
   }))
   save('softbite'+i,series,'208x214')
}
