import {jobs,save} from './vellum.mjs'
const {live:old,t}=jobs('rimarc')[21]
const high={...old,arc_range_m:21,arc_height_m:30.8,arc_soft_m:9,arc_gain:.96}
const cases=[
  ['Clear',{arc_range_m:0}],['Below',{arc_height_m:-48}],['High',{}],
  ['Lower',{arc_height_m:24}],['Higher',{arc_height_m:38}],
  ['Blank',{arc_height_m:110}],['Sharp',{arc_soft_m:.42}],
  ['Wide',{arc_half:1.32,arc_turn:1.072,arc_rays:19}],
  ['Behind',{yaw:1.5,elevation:.23}],['Steep',{altitude:1.5,arc_turn:.19,arc_rays:11}],
  ['Low sun',{altitude:-.031,arc_turn:.19,arc_rays:11}],['Again',{}]
]
save('pallproof',cases.flatMap(([label,p])=>(label==='High'
    ?['Shell','VertexLamps','QuadBvh','ArcExposure']:['ArcExposure']).map(dump=>({
       label,t,dump,ext:'.png',live:{...high,...p,channel:24}
    }))), '332x320')
save('highdust',[25,28,30.8,31.65,33.2,36.8].flatMap(arc_height_m=>[.268,.52,.74,.96,1.41].map(arc_gain=>({
   heading:'The top of the suspended dust',
   label:arc_height_m+' m  /  '+arc_gain,t,live:{...high,arc_height_m,arc_gain}
}))))
save('slantarc',[[.335,1.66,32],[.465,1.4,32],[.571,1.66,33.2],[.684,.96,30.8],[.684,.96,31.65],[.816,.96,32]]
   .flatMap(([arc_turn,arc_gain,arc_height_m])=>[1.65,4.5,6.8,9,11].map(arc_soft_m=>({
      heading:'Low rays through a ragged horizon',label:arc_turn+' rad  /  ±'+arc_soft_m+' m',
      t,live:{...high,arc_turn,arc_gain,arc_height_m,arc_soft_m}
   }))))
save('scarp',[0,1,2,3,4,5,6].flatMap(i=>{
   const view=jobs('westward')[4*i+1].live
   return [
      ['Old strip',old],['Clear',{...high,arc_range_m:0}],
      ['Through dust',high],['Hard edge',{...high,arc_soft_m:.42}]
   ].map(([title,p])=>({
      heading:'Follow the horizon around the bend',label:view.yaw+' rad  /  '+title,t,
      live:{...p,yaw:view.yaw,pan:view.pan,height:view.height}
   }))
}),'770x793')
