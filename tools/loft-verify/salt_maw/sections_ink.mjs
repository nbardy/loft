// Pull the same impression with and without the crowns. The two cut
// masks must agree, even when one row projects across the near wall.
import {existsSync,readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {isDeepStrictEqual} from 'node:util'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const jobs=set=>JSON.parse(readFileSync(resolve(root,set+'.json')))
function save(name,list,size){
   const path=resolve(root,name+'.json')
   const plan=list.map(({live,t,label,ext,dump},i)=>({
      id:name+String(i).padStart(3,'0'),t,size,label,live,ext,dump,storage:dump?'zstd':undefined
   }))
   const body=JSON.stringify(plan,null,2)
   if(existsSync(resolve(root,name,'manifest.json')))assert(isDeepStrictEqual(jobs(name),JSON.parse(body)),name)
   else writeFileSync(path,body)
}
const [whole,slice]=[1,2].map(i=>jobs('intaglio')[i])
const red=jobs('redcut'),blue=jobs('underprint')
const samples=[
  {...whole,live:{...whole.live,section_m:98}},slice,
  ...[1,3,10,14,20,27].map(i=>red[i]),
  ...[2,11,17,21].map(i=>blue[i])
]
// The long cut needs a row of teeth in good light and a clear view to
// the second cleft. Avoid the open root of the trunk.
const longitudinal=[-1.436,-.857,-.415,.129,.643,1.014].flatMap(yaw=>
   [100,6.329,2.714,.119,-2.4].map(section_m=>({
      label:yaw+'   /   '+(section_m===100?'Undivided':section_m+' m'),t:whole.t,
      live:{...whole.live,height:44.516,section_m,yaw,elevation:.432,rise:.033,channel:81,
         ruling_m:.274,datum_m:-3.67,hatch_tilt:-.167,sun:-1.714,altitude:.45}
})))
save('longitudinal',longitudinal,'816x873')
const check=[...samples,...[3,7,11,13,16,22,24,27,29].map(i=>longitudinal[i])]
for(let i=0;i<11;i++){
   const yaw=-1.781+.281*i,section_m=-3.05+.847*i
   check.push({live:{...whole.live,yaw,section_m,elevation:.389+.204*Math.cos(1.737*i)},
      t:3.64+.285*i,label:'Shoulder '+(i+1)})
}
save('sectionstable',check.flatMap(({label,live,t})=>[85,86].map(channel=>({
    label:label+'   /   '+(channel===85?'All':'Soft tissue'),live:{...live,channel},t,ext:'.png'
}))),whole.size)
save('platecore',samples.flatMap(({live,t,label})=>[81,83].map(channel=>({
    label:label+'   /   '+(channel===81?'Ochre':'Blue'),live:{...live,channel},t
}))),whole.size)
save('sectionroot',[check[12],check[17]].flatMap(({live,t,label})=>
    ['ViewFrame','Shell'].map(dump=>({live,t,label,dump,ext:'.png'}))),whole.size)
const base=jobs('clasp')[12]
const table=[['Rest',{}],['Shoulder',{shoulder:1.08}],['Full',{shoulder:1.08,haunch:.942}],
   ['Partial',{shoulder:1.018,haunch:.674}]]
save('neckprobe',table.flatMap(([label,p])=>['Shell','ViewFrame'].map(dump=>({
   label,t:base.t,live:{...base.live,...p},ext:'.png',dump
}))),base.size)
const lining=jobs('intaglio')[4]
save('suture',[-.168,.012,.209,.412].flatMap(yawOffset=>[1.9,4.25,6.81,9.98,13.4,17.3].map(height=>({
   label:yawOffset+'   /   '+height+' m',t:lining.t,live:{...lining.live,
      channel:81,height,yaw:lining.live.yaw+yawOffset,ruling_m:.0057*height+.003,sun:1.677,altitude:.11}
}))), '914x645')
