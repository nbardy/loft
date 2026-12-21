// Draw on the same rest chart in every pose. A cut advances in metres
// from the eye toward the chosen point on the animal.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {enamel} from './inserts.mjs'
import {morning,feeding,plunge} from './dawn.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const line=n=>Array.from({length:n},(_,i)=>i)
const first=JSON.parse(readFileSync(resolve(root,'clasp.json')))[12].live
const head={...first,closeup:1,pan:0,rise:-.036,height:35.116,elevation:.261,yaw:-.713,
            eye_m:-1,tripod_m:-1,sun:-2.261,altitude:.689,datum_m:-90,ruling_m:.209}
const body={...first,height:67.925,datum_m:0,ruling_m:.331,sun:-2.398,altitude:.58}
const enamelplate={...morning,...feeding,...enamel(20,2)(4.53,.49),height:3.95,focal_mm:30,
          sun:-.62,altitude:.69,datum_m:-90,ruling_m:.0191}
const inks=['Ochre','Carbon','Iron','Gold']
function save(name,shots,size='832x868'){
 const data=shots.map(([label,live,t],i)=>({id:name+String(i).padStart(3,'0'),label,live,t,size}))
 writeFileSync(resolve(root,name+'.json'),JSON.stringify(data,null,2))
}
const views=[
   ['Full length',body,3.924],
   ['Crown',head,3.924],
   ['Section',{...head,section_m:3.73},3.924],
   ['Arch',{...head,section_m:-.83,yaw:.823,elevation:.627},3.924],
   ['Tooth',enamelplate,4.53],
   ['Draw',{...morning,...feeding,closeup:1,yaw:-1.73,pan:0,rise:0,height:34.2,ruling_m:.178,
            sun:1.87,altitude:.29,elevation:-.056,section_m:2.61},7.57]
]
save('intaglio',inks.flatMap((name,i)=>views.map(([label,live,t])=>[name+'   /   '+label,{...live,channel:i+81},t])))
save('redcut',[-1.75,-.81,-.12,.651,1.561].flatMap(yaw=>[100,7.66,3.581,.278,-1.85,-5.843].map(section_m=>[
   yaw+'   /   '+(section_m===100?'Whole':section_m+' m'),{...head,yaw,section_m,channel:81},3.924])))
save('silverpoint',[.133,.21,.284,.398,.583].flatMap(ruling_m=>[-.39,-.177,.032,.188,.377].map(hatch_tilt=>[
   ruling_m+' m   /   '+hatch_tilt,{...body,channel:82,ruling_m,hatch_tilt},3.924])))
save('underprint',line(5).flatMap(i=>[100,5.9,.97,-2.1,-7.45].map(section_m=>{
   const [name,t,action]=[['Arrival',2.484,feeding],['Crest',3.924,feeding],['Bend',5.84,feeding],
      ['Feeding',7.07,feeding],['Dive',6.322,plunge]][i]
   return [name+'   /   '+(section_m===100?'Whole':section_m+' m'),{...head,...action,yaw:-.196,channel:83,
      sun:.27,altitude:.71,height:39.07,elevation:.108,rise:.053,section_m},t]
})))
