// Browser interaction and CLI photography share identical camera rows.
// Supply the position along the camera path independently of the drive.
// The simulation's heat, hinge and pressure stay in the resident Vessel.
function fittedRig() {
  const node=typeof module!=='undefined'
  const {fittedViews:presets,fittedAxes:axes}=node?require('./framing.js'):{fittedViews,fittedAxes}
  const lens=node?require('./preview.js'):orbitCamera
  const gear=node?require('./gear.js'):landingGear
  const {sin,cos,max,min}=Math
  const normalize=v=>v.map(n=>n/Math.hypot(...v))
  const [front,right,up]=axes(presets.Aft)
  const planet=normalize(front.map((x,i)=>x*.29-up[i]*.939+.18*right[i]))
  const views={
    Flight:{world:1,exposure:.98},
    ...presets,
    Hangar:{hangar:true,yaw:-1.084,pitch:.134,size:2.54,range:6.85,roll:0,aim:[0,-.033,.08],power:.18},
    Gear:{hangar:true,yaw:-1.412,pitch:-.029,size:1.42,range:4.31,roll:0,aim:[0,-.359,.167],power:.18}
  }
  views.Retracted={...views.Gear,fold:1}
  const smooth=(a,b,t)=>{const u=max(0,min(1,(t-a)/(b-a)));return u*u*(3-2*u)}
  function pose(view='Flight',time=10.25) {
    if(!Object.hasOwn(views,view))throw Error('Unknown camera '+view)
    const shot={view,near:.25,world:0,bus:1,aperture:0,finish:0,power:1,sun:0,pass:0,local:0,
      exposure:1,jet:0,dz:0,hangar:false,fold:0,time,flying:view==='Flight',...views[view]}
    if(shot.flying){
      const {front,eye,dz,tangent,roll,project}=lens(time,1,1,{})
      const range=project(0,0,-1.75)[2]
      Object.assign(shot,{yaw:Math.atan2(-front[0],-front[2]),pitch:Math.asin(-front[1]),
        aim:eye.map((v,i)=>v+range*front[i]),roll,range,dz,size:range*tangent,
        near:min(.24,.001+.038*max(0,range-.69)+.19*dz),
        jet:smooth(8.2,9.55,time)*(1-smooth(11.45,12.65,time)),sun:25+34*smooth(5,13,time)})
    }
    return shot
  }
  function pack(p,w,h) {
    const {aim,range,near,sun,roll}=p
    if(!Number.isInteger(p.local) || p.local<0 || p.local>3)throw RangeError('Expected local lighting mode 0–3')
    if(!Number.isInteger(p.pass) || p.pass<0 || p.pass>6)throw RangeError('Expected material channel 0–6')
    const [fwd,side,vertical]=axes(p)
    const eye=aim.map((v,i)=>v-range*fwd[i])
    const size=p.size*max(1,1.46*h/w)/(2*range)
    const nadir=p.world?normalize([.405,-.885,-.222]):planet
    const az=sun*Math.PI/180-.38,key=normalize(p.hangar?[-.379,.87,-.315]:[sin(az),.76,cos(az)])
    const a=normalize([key[2],0,-key[0]]),b=[a[2]*key[1],Math.hypot(key[0],key[2]),-a[0]*key[1]]
    const cabin=range<.36&&Math.abs(aim[0])<.221&&aim[2]>1.66&&aim[2]<2.15
    const close=cabin||p.size<1.16
    const center=cabin?[0,.423,1.91]:aim
    const scale=cabin||p.size<=.42?.125:.25
    const snap=5.44*scale/2048
    const project=axis=>snap*Math.round(axis.reduce((s,v,i)=>s+v*center[i],0)/snap)
    const crop=close?[project(a),project(b),scale]:[0,0,0]
    const far=max(25.25,range+6),A=far/(far-near),B=near*A
    const radius=p.aperture*.026*h/(2*size*range)
    const data=new Float32Array([
      p.exposure,p.pass,radius*(1-range*A/B),radius*range/B,
      ...eye,p.time,...side,p.bus,...vertical,p.finish,...fwd,range,
      size*w/h,size,A,B,...key,+p.flying,...nadir,p.world,
      w,h,p.dz,p.power,...crop,roll,p.jet,+p.hangar,p.fold,p.local])
    if(data.length!==44||!data.every(Number.isFinite))throw Error('Invalid camera '+p.view)
    return data
  }
  function gearRows(fold) {
    const {vertex:v}=gear(fold),rows=new Float32Array(16*v.length/11)
    for(let j=0,i=0;j<v.length;j+=11,i+=16){
      rows.set([v[j],v[j+1],v[j+2],v[j+9],v[j+3],v[j+4],v[j+5],v[j+10],
        v[j+6]/255,v[j+7]/255,v[j+8]/255,0,0,0,0,0],i)
    }
    return rows
  }
  // The filmed flight receives wall echoes even on the slow ripple preset.
  const settings={...(node?require('./fireflies.js').fireflyPatterns:fireflyPatterns).Ripple,echoes:true}
  const dials=({spawnRate,speed,radius,pull,bias,spin,echoes}=settings)=>new Float32Array([
    spawnRate,speed,radius,pull,+echoes,1,140,0,1,0,1.30,76,0,-1000,-1000,0,0,bias,spin,0])
  return {pose,pack,views,gearRows,dials,settings,steps:t=>140+Math.round(96*t)}
}
if(typeof module!=='undefined')module.exports=fittedRig
