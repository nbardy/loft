import {take} from './animation.mjs'
import {draw,spring} from './camera_runs.mjs'
// Each view is rendered from the full 3D scene at the recorded shutter time.
const fps=24
take('performance',fps,0,13,'1600x900',()=>({action:2}))
take('orbit',fps,0,6,'1152x864',t=>{
  const a=2*Math.PI*t/6
  return {action:0,height:34,closeup:1,pan:0,rise:.03,yaw:-.76+1.38*Math.sin(a),elevation:.42+.43*Math.cos(a),channel:1,sun:-.4,altitude:.86,jaw:.78+.21*Math.sin(a-.38)}
})
take('feed',fps,6.75,4.5,'1440x810',t=>{
  const u=(t-6.75)/4.5
  return {height:30,closeup:1,pan:0,rise:0,yaw:-1.5-.67*u,elevation:.123+.042*Math.cos(u*Math.PI),sun:-.4,dust:.65}
})
take('draught',fps,0,13,'1920x1080',draw,{bounds:true,movement:true})
take('descent',fps,0,13,'1920x1080',spring,{bounds:true,movement:true})
