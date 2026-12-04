{{SOLVE}}
{{RIG}}
@group(1) @binding(0) var<storage,read_write> MotionKeys: array<vec4f>;
const DT = 1./HZ;
const TAU = 0.34;
const PACE = 0.96;
fn ease(a:f32,b:f32,t:f32) -> f32 {
  let x = clamp((t-a)/(b-a),0.,1.);
  return x*x*x*(10.+x*(-15.+6.*x));
}
fn forward() -> vec2f { return vec2f(sin(TURN),cos(TURN)); }
fn crosswalk() -> vec2f { return vec2f(cos(TURN),-sin(TURN)); }
// Linear travel followed by a half-cosine deceleration. Position and tangent match at both joins.
fn travel(t:f32) -> vec2f {
  let u = clamp((t-1.70)/0.70,0.,1.);
  let d = min(t,1.70) + 0.35*(u+sin(3.14159265*u)/3.14159265);
  return vec2f(PACE*(d-2.05),PACE*0.5*(1.+cos(3.14159265*u)));
}
fn reference(t:f32) -> vec2f { return forward()*travel(t).x + vec2f(-0.12,-0.16); }
fn pin_home(i:u32,com:vec2f,angle:f32) -> vec2f {
  let tip = bind_chain(i).tip;
  return {{HOME}}(tip.x,tip.z,com,vec2f(cos(angle),sin(angle)),vec2f(0.));
}
fn lift_start(i:u32,t:f32) -> f32 {
  // Hind toe releases one eighth of a cycle before its opposite knuckle.
  let phase = array(0.15,0.70,0.58,0.03)[i];
  return phase + 1.10*floor((t-phase)/1.10);
}
fn hit_goal(t:f32,impact:f32) -> f32 {
  return ease(impact-0.265,impact-0.020,t)*(1.-ease(impact+0.035,impact+0.265,t))
       - 0.30*ease(impact-0.41,impact-0.30,t)*(1.-ease(impact-0.30,impact-0.18,t));
}
@compute @workgroup_size(1)
fn bake() {
  // This fixed authored score has no live inputs. A fresh table is zeroed on scene load.
  if MotionKeys[LAST*WORDS+28u].w == 1. { return; }
  var com = reference(0.);
  var velocity = forward()*PACE;
  var pins: array<vec2f,4>;
  var aims: array<vec2f,4>;
  var swing: array<f32,4>;
  var frames: array<SoftLimb,4>;
  var hand: array<vec2f,2>;
  var load = vec2f(0.); var shoulder = vec2f(0.); var jaw = vec2f(0.);
  var brow = vec2f(0.); var neck = vec2f(0.); var turn = vec2f(TURN,0.);
  var open = vec2f(0.); var recoil = vec2f(0.); var weight = vec2f(0.);
  var hull = 0u; var old_mask = 0xffffffffu;
  for (var i=0u;i<4u;i++) {
    let last_lift = lift_start(i,0.);
    let advance = clamp(last_lift+0.66,-0.24,0.27);
    pins[i] = pin_home(i,com+forward()*advance,TURN);
    aims[i] = pins[i]; swing[i] = -1.;
    let b = bind_chain(i);
    frames[i] = {{BIND}}({{ROTATE}}(yaw(TURN),b.hinge-b.socket),{{ROTATE}}(yaw(TURN),b.tip-b.hinge));
  }
  var stress={{BIND}}(vec3f(0.5,0.5,0.),vec3f(0.5,-0.5,0.));
  // Pre-roll the pose at rest so frame zero already bears weight on all four pins.
  for (var tick=-48;tick<=i32(LAST);tick++) {
    let t = max(0.,f32(tick)*DT);
    let base = u32(max(tick,0))*WORDS;
    let rise = ease(2.76,3.78,t);
    let roar = ease(3.79,4.07,t)*(1.-ease(4.82,5.27,t));
    let breath = ease(3.43,3.77,t)*(1.-ease(3.77,4.04,t));
    let guard = ease(4.90,5.45,t);
    let fan = ease(6.52,7.29,t);
    let impact = select(0.,1.,tick==544 || tick==580 || tick==612);
    var landing = 0.; var mask = 0u;
    var x = vec4f(0.); var z = vec4f(0.);
    var goals: array<vec3f,4>;
    var holds: array<f32,4>;
    for (var i=0u;i<4u;i++) {
      let b = bind_chain(i);
      let start = lift_start(i,t);
      let dt_swing = select(0.33,0.39,i<2u);
      let pivot_start = select(3.05,2.62,i==3u);
      let pivot_leg = i>=2u && t>=pivot_start && t<pivot_start+DT;
      if (tick>0 && start>=0. && start+dt_swing<2.40 && t-start<DT-0.000001) || pivot_leg {
        swing[i]=t;
        let future = min(2.40,t+0.68);
        let home = pin_home(i,reference(future),TURN);
        aims[i] = {{LANDING}}(home,com+TAU*velocity,com,forward()*travel(t).y,vec2f(0.),TAU,dt_swing,0.55);
        if pivot_leg { aims[i]=vec2f(select(-0.85,0.85,i==3u),select(-0.50,-0.58,i==3u)); }
      }
      var u=0.; var planar=pins[i]; var lift=0.;
      if swing[i]>=0. {
        u=clamp((t-swing[i])/dt_swing,0.,1.);
        planar=mix(pins[i],aims[i],ease(0.,1.,u));
        lift=select(0.20,0.30,i<2u)*16.*u*u*(1.-u)*(1.-u);
        if u>=0.99999 {
          pins[i]=aims[i]; swing[i]=-1.; landing+=select(0.46,1.,i<2u);
        } else { mask |= 1u<<(4u*i); }
      }
      let foot_height = b.tip.y-0.002-array(0.0070,0.0030,0.0020,0.0034)[i];
      goals[i]=vec3f(planar.x,foot_height+lift,planar.y);
      holds[i]=select(1.,0.,swing[i]>=0.);
      x[i]=pins[i].x; z[i]=pins[i].y;
    }
    if mask!=old_mask { hull={{HULL}}(x,vec4f(0.),z,vec4f(0.),4u,mask); old_mask=mask; }
    if tick>0 && t<=2.4 {
      let cmd=forward()*travel(t).y;
      let cmp={{TRACK}}(com+TAU*velocity,reference(t),cmd,TAU,0.19);
      let supported={{HOLD}}(x,vec4f(0.),z,vec4f(0.),hull,cmp,0.27);
      let next={{ADVANCE}}(com,velocity,supported.xy,TAU,DT);
      com=next.xy; velocity=next.zw;
    }
    let gait=1.-ease(2.06,2.59,t);
    let phase=6.2831853*(t-0.15)/1.10;
    let load_goal=0.045*gait*cos(2.*phase)-0.11*breath;
    load={{SPRING}}(load,load_goal,-1.80*landing-0.55*impact,2.45,0.42,DT);
    weight={{SPRING}}(weight,-0.132*gait*cos(phase)-0.28*ease(2.24,2.70,t)*(1.-ease(2.84,3.47,t)),0.,2.6,0.64,DT);
    let turn_goal=TURN-0.21*ease(2.28,2.67,t)+(0.21-TURN)*ease(2.63,3.40,t);
    turn={{SPRING}}(turn,turn_goal,0.,2.35,0.50,DT);
    open={{SPRING}}(open,fan-0.22*ease(6.40,6.60,t)*(1.-ease(6.60,6.89,t)),0.,1.85,0.36,DT);
    recoil={{SPRING}}(recoil,0.20*roar-0.13*breath,2.35*impact,2.85,0.38,DT);
    shoulder={{SPRING}}(shoulder,0.13*roar+0.10*breath+0.09*open.x,-1.15*landing+1.27*impact,2.8,0.43,DT);
    jaw={{SPRING}}(jaw,0.24*roar+0.012*roar*sin(21.*t)+0.014*open.x,0.42*impact,3.5,0.45,DT);
    brow={{SPRING}}(brow,0.015+0.067*breath-0.048*roar+0.035*guard-0.035*fan,-0.33*impact,3.3,0.46,DT);
    neck={{SPRING}}(neck,-0.34*roar+0.14*breath+0.095*fan-0.32*recoil.x+0.038*gait*sin(2.*phase),0.,3.05,0.50,DT);

    let centre=com + crosswalk()*weight.x + (-com+vec2f(0.,-0.12))*ease(2.40,3.60,t);
    let hip=HIPS+vec3f(centre.x,-0.11+0.12*rise+0.65*load.x,centre.y);
    let hip_q=orient(turn.x-0.052*gait*sin(phase),0.035*gait,0.025*gait*cos(phase));
    let chest_q=orient(turn.x+0.12*gait*sin(phase)-0.12*(hand[0].x-hand[1].x),
      0.115*gait-0.17*rise-recoil.x+0.12*breath,0.105*gait*cos(phase)+0.32*weight.x+0.065*(hand[0].x-hand[1].x));
    let chest=hip+vec3f(0.,-0.11*gait-0.035*(1.-ease(2.87,3.38,t))+0.40*load.x,-0.31*recoil.x);
    let head=chest+{{ROTATE}}(chest_q,NECK-HIPS);
    let head_q=orient(TURN*(1.-ease(2.44,3.15,t))+0.043*gait*sin(phase),neck.x,-0.035*gait*cos(phase)+0.075*open.x);
    MotionKeys[base]=vec4f(hip,1.); MotionKeys[base+1u]=hip_q;
    MotionKeys[base+2u]=vec4f(chest,1.); MotionKeys[base+3u]=chest_q;
    MotionKeys[base+4u]=vec4f(head,1.); MotionKeys[base+5u]=head_q;
    MotionKeys[base+6u]=vec4f(max(0.,jaw.x),brow.x,1.8+2.1*rise+0.22*roar*sin(10.*t),shoulder.x);
    MotionKeys[base+7u]=vec4f(com,velocity);

    for (var i=0u;i<4u;i++) {
      let b=bind_chain(i); let s=select(-1.,1.,(i&1u)==1u);
      var parent=hip_q; var socket=hip+{{ROTATE}}(parent,b.socket-HIPS);
      var desired=goals[i]; var end_rot=yaw(mix(TURN,s*0.12,ease(select(3.05,2.62,i==3u),select(3.38,2.95,i==3u),t)));
      var pole=vec3f(s*0.38,0.,0.94);
      if i<2u {
        parent=chest_q;
        socket=chest+{{ROTATE}}(parent,b.socket-HIPS+vec3f(s*(0.07*roar+0.03*fan),shoulder.x,0.));
        let release=ease(select(2.93,2.59,i==1u),select(3.68,3.48,i==1u),t);
        if release>0. { holds[i]=0.; }
        let strike=select(hit_goal(t,544./96.)+hit_goal(t,612./96.),hit_goal(t,580./96.),i==1u);
        hand[i]={{SPRING}}(hand[i],strike,0.,4.65,0.51,DT);
        let ready=vec3f(s*1.63,0.86,0.48);
        let flare=vec3f(s*2.11,1.57,0.28);
        let cock=vec3f(s*1.80,1.82,1.02);
        // Curled fingertips project behind the wrist at impact. Land their surfaces on the ribs.
        let hit=vec3f(s*0.45,1.45,select(1.314,1.319,i==1u));
        let punch={{ARC}}(cock,hit,vec3f(s*0.08,0.20,0.29),hand[i].x);
        let rest=mix(mix(ready,flare,roar),punch,guard);
        let wide=vec3f(s*2.62,select(2.57,2.36,i==1u),0.69);
        let action={{ARC}}(rest,wide,vec3f(s*0.31,-0.43,0.32),open.x);
        desired=mix(desired,chest+{{ROTATE}}(parent,action-HIPS),release);
        let hand_q=orient(s*mix(-1.80,-2.88,hand[i].x)*guard,-0.58-1.65*open.x,-s*0.49*open.x);
        end_rot={{SLERP}}(yaw(TURN),{{MUL}}(parent,hand_q),release);
        pole=mix(vec3f(s*0.60,-0.02,-0.84),vec3f(s*0.90,-0.70,-0.35),release);
      }
      let l1=distance(b.hinge,b.socket); let l2=distance(b.tip,b.hinge);
      frames[i]={{IK}}(frames[i],desired-socket,{{ROTATE}}(parent,normalize(pole)),l1,l2,8.,DT);
      let hinge=socket+l1*frames[i].upper;
      let tip=hinge+l2*frames[i].lower;
      let j=base+8u+5u*i;
      MotionKeys[j]=vec4f(socket,holds[i]); MotionKeys[j+1u]=vec4f(hinge,l1);
      MotionKeys[j+2u]=vec4f(tip,l2); MotionKeys[j+3u]=vec4f(desired,0.);
      MotionKeys[j+4u]=end_rot;
    }
    MotionKeys[base+28u]=vec4f(load.x,recoil.x,impact,1.);
    // Equal links encounter zero chord, full extension, a reversed pole and a desired teleport.
    let stress_goal=vec3f(1.8*sin(2.4*t)+select(0.,1.6,t>=4.),0.03*sin(t),0.);
    stress={{IK}}(stress,stress_goal,vec3f(1.,sin(3.*t),0.),0.7,0.7,8.,DT);
    MotionKeys[base+29u]=vec4f(stress.upper,0.); MotionKeys[base+30u]=vec4f(stress.lower,0.);
    MotionKeys[base+31u]=vec4f(stress_goal,0.);
  }
}
