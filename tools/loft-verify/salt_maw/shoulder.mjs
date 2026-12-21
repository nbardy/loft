import {save} from './vellum.mjs'
import {reference,motion} from './swing_profile.mjs'
const {live:rest,t}=reference
const still={...rest,...motion,swing_rad:0}
const high={...rest,...motion}
const cases=[
 ['Still',still,t,'BurrowSpine Shell RunoffSurface'],
 ['Right',high,t,'BurrowSpine Shell RunoffSurface'],
 ['Left',{...high,swing_rad:-.55},t,'BurrowSpine'],
 ['Large',{...high,swing_rad:.93},t,'BurrowSpine'],
 ['Odd',{...high,swing_rad:-.74,swing_start_m:2.25,swing_end_m:39},t,'BurrowSpine'],
 ['No span',{...high,swing_start_m:31,swing_end_m:2},t,'BurrowSpine'],
 ['Release',high,3.5,'BurrowSpine'],
 ['Rewind',{...high,yaw:1.24},t,'BurrowSpine Shell RunoffSurface'],
 ['After',high,8.62,'BurrowSpine']
]
save('spanproof',cases.flatMap(([label,live,t,tables])=>tables.split(' ').map(dump=>({
    label,live:{...live,channel:74},t,dump,ext:'.png'
}))), '461x475')
const waves=[-.93,-.55,0,.55,.93]
const positions=[
   ['From the right',1.192],['From the wind',.493],['From the bank',rest.yaw],
   ['From the left',-1.292],['From behind',-2.231],['Looking down',.06]
]
save('shoulderturn',positions.flatMap(([name,yaw],i)=>waves.map(swing_rad=>({
   label:name+'   /   '+swing_rad+' rad',t,live:{...high,swing_rad,
     yaw,height:i===5?84:76,pan:0,rise:.042,eye_m:-1,tripod_m:-1,
     elevation:i===5?1.11:-.104,channel:74}
}))), '693x728')
save('halfswing',[-.93,-.55,0,.55,.93].flatMap(swing_rad=>[
  ['Portrait',{}],['Ash',{sun:1.396,yaw:-1.07,rise:.087,pan:.074,height:71.12}],
  ['Dust',{sun:1.948,yaw:-1.89,rise:.082,pan:.009,height:70.38}],
  ['Skirt',{sun:.252,yaw:1.05,rise:.074,pan:.025,height:72.4}]
].map(([key,p])=>({
    label:swing_rad+' rad   /   '+key,t,live:{...high,...p,swing_rad}
}))), '967x995')
save('swayline',[-.93,0,.93].flatMap(swing_rad=>[
   2.86,3.064,3.268,3.472,3.676,3.88,4.084,4.288,4.492,4.696,4.9,5.104
].map(t=>({
    label:swing_rad+' rad   /   '+t+' s',live:{...high,swing_rad,swing_hz:.468,
       yaw:-1.206,pan:.057,rise:.072,tripod_m:1.416,height:73.5,sun:1.497,altitude:.252},t
}))), '782x718')
