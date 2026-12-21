import {jobs,save} from './vellum.mjs'
const {live:prior,t}=jobs('saddlecrease')[27]
const arch={brow_bridge:1,brim_m:3.05,brow_slope_m:-.34}
const fall={...arch,brow_flex:1}
const tests=[
   ['Old',{},t,'Shell'],
   ['Bridge',arch,t,'Shell SpringLag FlightStamp'],
   ['Lift',fall,t,'FlightStamp Shell SpringLag'],
   ['Eye',{...fall,yaw:.92},t,'Shell FlightStamp'],
   ['Release',arch,t,'FlightStamp Shell'],
   ['Reach',{...arch,brow_slope_m:1.62},t,'FlightStamp Shell'],
   ['Again',fall,t,'Shell'],
   ['Early',arch,2.686,'Shell'],
   ['Late',arch,5.468,'Shell'],
   ['Diving',{...arch,action:3},5.831,'Shell SpringLag'],
   ['Shut',{...arch,action:3},6.891,'Shell'],
   ['Early lift',fall,2.686,'Shell'],
   ['Late lift',fall,5.468,'Shell'],
   ['Diving lift',{...fall,action:3},5.831,'Shell'],
   ['Shut lift',{...fall,action:3},6.891,'Shell']
]
save('tiedproof',tests.flatMap(([label,p,t,list])=>list.split(' ').map(dump=>({
  label,live:{...prior,...p,channel:62},t,dump,ext:'.png'
}))), '340x349')
function paint(name,heading,rows){
   save(name,rows.map(([label,p])=>({label,t,live:{...prior,...p},heading})))
}
paint('archivolt','The high fold from edge to arch',
   [2.37,2.83,3.05,3.251,3.56,3.96].flatMap(brim_m=>[0,.38,.66,.82,1].map(brow_bridge=>[
     brim_m+' m   /   '+Math.round(100*brow_bridge)+'%',{brow_bridge,brim_m}
   ])))
paint('intrados','Slope from the first hinge to the second',
   [-2.84,-1.62,-.34,.28,1.23,2.71].flatMap(brow_slope_m=>[2.22,2.706,3.05,3.55,4.085].map(brim_m=>[
      brow_slope_m+'   /   '+brim_m+' m',{...arch,brim_m,brow_slope_m}
   ])))
const supports=[
   ['Old',{}],
   ['Flat',{...arch,brow_slope_m:0,brim_m:prior.brim_m}],
   ['High',{...arch,brim_m:2.37}],
   ['Deep',{...arch,brim_m:3.96}],
   ['Left',{...arch,brow_slope_m:-2.84}],
   ['Right',{...arch,brow_slope_m:2.71}],
   ['Still',arch],['Loaded',fall]
]
save('lipshade',supports.flatMap(([name,p])=>[
   ['Visibility',61],['Edges',62],['Rake',63],['Chart',76],['In light',0]
].map(([mode,channel])=>({
   heading:'Which part of the lip sees the light',label:name+'   /   '+mode,
   t,ext:'.png',live:{...prior,...p,channel}
}))))
const window=jobs('dailies0')[27].live
const samples=[3.667,3.91,4.128,4.29,4.56,4.74]
save('turnhood',[
   ['Old',{}],['Bridge',arch],['Light',{...arch,brow_flex:.51}],['Full',fall],
   ['Slow',{...fall,spring_hz:.64}],['Fast',{...fall,spring_hz:1.184}]
].flatMap(([name,p])=>samples.map(t=>({
   heading:'How the inner fold moves between the tips',
   label:name+'   /   '+t+' s',t,live:{...window,...p}
}))),'954x537')
const motion=Array.from({length:48},(_,i)=>i<30
   ?[1,(46+6*i)/24]
   :[3,(113+2*(i-30))/24])
// Keep the two conditions of each cast in the same reservation.
// Four short rolls also let the hinge test resume at a complete pair.
for(let i=0;i<48;i+=12){
   save('mooringproof'+i,motion.slice(i,i+12).flatMap(([action,t],j)=>[['Held',0],['Tied',1]].map(([title,brow_flex])=>({
      t,label:title+' '+(i+j),live:{...prior,...arch,brow_flex,channel:62,action},dump:'Shell',ext:'.png'
   }))), '208x214')
}
