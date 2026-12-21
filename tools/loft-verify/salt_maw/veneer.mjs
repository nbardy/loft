// Keep the silhouette from 542.16. Vary the bulk of the absorbing
// material, then let all three rows go through one complete turn.
import {jobs,save} from './vellum.mjs'
const lenses=jobs('shingle').slice(15,20)
const close=lenses[2]
const checks=[]
function point(label,change,channels,shot=close){
   for(const channel of channels)checks.push({
      label:label+' '+channel,t:shot.t,ext:'.png',
      live:{...shot.live,transport:1,mineral_depth:.736,samples:1,subframe:1,subpixel:0,dentine:1,channel,...change}
   })
}
const full=[57,58,59,60,89,90,91,92]
point('Solid',{dentine:0},full)
point('Core',{},full)
point('Thick',{dentine:.86,mineral_depth:3.48,tooth_cycle:.19+1/3},full)
point('Shade',{dentine:.56,tooth_cycle:.19+2/3},full,lenses[1])
point('Wrap',{tooth_cycle:0},[0,57,89,92])
point('Return',{tooth_cycle:1},[0,57,89,92])
point('Before',{tooth_cycle:.99997},[0,57,89,92])
point('Absent',{mineral_depth:0},[0,89,92])
point('Off',{dentine:0,mineral_depth:0},[0])
save('veneerproof',checks,'392x273')
save('corecast',[
   ['Solid',0,.19],['Core',1,.19],['Wrap',1,0],['Return',1,1]
].map(([label,dentine,tooth_cycle])=>({
   label,t:close.t,dump:'Shell',ext:'.png',
   live:{...close.live,channel:34,samples:1,subframe:1,dentine,tooth_cycle}
})),'276x212')
const material={transport:1,mineral_depth:.736,samples:4,subframe:1,subpixel:1}
const title=['In the fold','Along the lip','Across the row','Down the seam','Window']
save('innerivory',[0,.27,.52,.74,1].flatMap(dentine=>lenses.map(({t,live},i)=>({
   t,label:Math.round(dentine*100)+'%  /  '+title[i],heading:'Warm ivory on the red seam',
   live:{...live,...material,dentine}
}))),close.size)
save('succession',[0,.55,1].flatMap(dentine=>[.19,.19+1/6,.19+1/3,.69,.19+2/3,.19-1/6]
   .map(tooth_cycle=>({
      t:close.t,label:Math.round(100*dentine)+'%  /  '+Math.round(tooth_cycle*360)+'°',
      heading:'Changing colour between ranks',live:{...close.live,...material,dentine,tooth_cycle}
   }))),'848x600')
