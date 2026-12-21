// Fill the five missing frames between each of the nine first casts.
// Also take twelve quarter-frame samples around the tightest turn.
import {save,jobs} from './vellum.mjs'
const {live}=jobs('mooringproof12').find(p=>p.label==='Tied 22')
const samples=Array.from({length:40},(_,i)=>173+i+Math.floor(i/5))
for(let i=170;i<186;i++)if(i%4)samples.push(134+i/4)
for(let i=0;i<52;i+=13){
   save('strainproof'+i,samples.slice(i,i+13).flatMap((frame,j)=>[['Held',0],['Tied',1]].map(([title,brow_flex])=>({
      label:title+' '+(i+j),t:frame/24,live:{...live,brow_flex},dump:'Shell',ext:'.png'
   }))), '208x214')
}
