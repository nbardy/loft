{{SOLVE}}
{{RIG}}
@group(1) @binding(0) var<storage,read_write> MotionKeys: array<vec4f>;
const DT = 1./HZ;
const PERIOD = 1.;
const SPEED = 1.70;
fn ease(a:f32,b:f32,t:f32) -> f32 {
  let x = clamp((t-a)/(b-a),0.,1.);
  return x*x*x*(10.+x*(-15.+6.*x));
}
fn forward() -> vec2f { return vec2f(sin(TURN),cos(TURN)); }
// Preserve full walking speed to 2.4 s, then integrate a cosine brake.
fn distance_run(t:f32) -> f32 {
  let u=clamp((t-2.4)/0.30,0.,1.);
  return SPEED*(min(t,2.4)+0.15*(u+sin(3.14159265*u)/3.14159265)-2.55);
}
fn reference(t:f32) -> vec2f { return forward()*distance_run(t)+vec2f(-0.12,-0.16); }
fn support_pin(i:u32,touchdown:f32) -> vec2f {
  let b=bind_chain(i);
  let stance=select(0.61,0.62,i<2u);
  let local_z=select(-0.07,2.31,i<2u);
  return {{HOME}}(b.tip.x,local_z,reference(touchdown+0.5*stance)+HIPS.xz,
                  vec2f(cos(TURN),sin(TURN)),vec2f(0.));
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
  var velocity = vec2f(0.);
  var frames: array<SoftLimb,4>;
  var hand: array<vec2f,2>;
  var load = vec2f(0.); var shoulder = vec2f(0.); var jaw = vec2f(0.);
  var brow = vec2f(0.); var neck = vec2f(0.); var turn = vec2f(TURN,0.);
  var open = vec2f(0.); var recoil = vec2f(0.);
  for (var i=0u;i<4u;i++) {
    let b = bind_chain(i);
    frames[i] = {{BIND}}({{ROTATE}}(yaw(TURN),b.hinge-b.socket),{{ROTATE}}(yaw(TURN),b.tip-b.hinge));
  }
  var stress={{BIND}}(vec3f(0.5,0.5,0.),vec3f(0.5,-0.5,0.));
  // Pre-roll the pose at rest so frame zero already bears weight on all four pins.
  for (var tick=-48;tick<=i32(LAST);tick++) {
    let t = max(0.,f32(tick)*DT);
    let base = u32(max(tick,0))*WORDS;
    let rise = ease(2.76,3.78,t);
    let roar = ease(3.89,4.12,t)*(1.-ease(4.97,5.30,t));
    let breath = ease(3.38,3.78,t)*(1.-ease(3.83,4.05,t));
    let guard = ease(4.90,5.45,t);
    let fan = ease(6.52,7.29,t);
    let impact = select(0.,1.,tick==544 || tick==580 || tick==612);
    let walk_time=t;
    let gait=1.-ease(2.94,3.70,t);
    let phase=6.2831853*walk_time/PERIOD;
    var goals: array<vec3f,4>;
    var holds: array<f32,4>;
    var scapula: array<f32,2>;
    var wrist_flex: array<f32,2>;
    for (var i=0u;i<4u;i++) {
      let b=bind_chain(i);
      // Close each independent track on its last real touchdown before the pivot.
      let lag=array(0.75,0.25,0.50,0.)[i];
      let stance=select(0.61,0.62,i<2u);
      let last=lag+ceil((2.4-stance-lag)/PERIOD)*PERIOD;
      let touchdown=min(last,lag+floor((t-lag)/PERIOD)*PERIOD);
      let age=t-touchdown;
      let u=select(clamp((age-stance)/(PERIOD-stance),0.,1.),0.,touchdown>=last);
      let bump=16.*u*u*(1.-u)*(1.-u);
      var planar=mix(support_pin(i,touchdown),support_pin(i,touchdown+PERIOD),ease(0.,1.,u));
      var lift=select(0.18,0.29,i<2u)*bump;
      if i<2u {
        let l=0.991*(distance(b.socket,b.hinge)+distance(b.hinge,b.tip));
        let mid=distance_run(touchdown+stance*0.5);
        let next_touch=touchdown+PERIOD;
        // The braking step lands closer to its shoulder. Carry its new arc
        // height through recovery so the socket has no jump on touchdown.
        let recovery=mix(distance_run(touchdown+stance)-mid,
                         distance_run(next_touch)-distance_run(next_touch+stance*0.5),ease(0.,1.,u));
        let offset=select(distance_run(t)-mid,recovery,u>0.);
        // A loaded shoulder describes the top of a long circle over a fixed fist.
        scapula[i]=b.tip.y-0.008+sqrt(l*l-offset*offset-0.30*0.30);
        wrist_flex[i]=0.30*bump;
      }
      let pivot_start=select(3.05,2.62,i==3u);
      var plant=age<=stance || touchdown>=last;
      if i>=2u && t>=pivot_start {
        let v=clamp((t-pivot_start)/0.34,0.,1.);
        let mark=vec2f(select(-0.85,0.85,i==3u),select(-0.50,-0.58,i==3u));
        planar=mix(planar,mark,ease(0.,1.,v)); lift=0.19*16.*v*v*(1.-v)*(1.-v);
        plant=v>=1.;
      }
      let sole=b.tip.y-0.002-array(0.0070,0.0030,0.0020,0.0034)[i];
      goals[i]=vec3f(planar.x,sole+lift,planar.y);
      holds[i]=select(0.,1.,plant);
    }
    let next=reference(walk_time);
    velocity=(next-com)/DT;
    com=next;
    load={{SPRING}}(load,-0.12*breath,-0.55*impact,2.45,0.42,DT);
    let turn_goal=TURN*(1.-ease(2.93,3.51,t));
    turn={{SPRING}}(turn,turn_goal,0.,2.35,0.50,DT);
    open={{SPRING}}(open,fan-0.22*ease(6.40,6.60,t)*(1.-ease(6.60,6.89,t)),0.,1.85,0.36,DT);
    recoil={{SPRING}}(recoil,0.20*roar-0.13*breath,2.35*impact,2.85,0.38,DT);
    shoulder={{SPRING}}(shoulder,0.13*roar+0.10*breath+0.09*open.x,1.27*impact,2.8,0.43,DT);
    jaw={{SPRING}}(jaw,0.34*roar+0.012*roar*sin(21.*t)+0.014*open.x,0.42*impact,3.5,0.45,DT);
    brow={{SPRING}}(brow,0.015+0.067*breath-0.048*roar+0.035*guard-0.035*fan,-0.33*impact,3.3,0.46,DT);
    neck={{SPRING}}(neck,-0.16*roar+0.15*ease(3.35,3.54,t)*(1.-ease(3.54,3.74,t))-0.42*breath+0.095*fan-0.32*recoil.x+0.038*gait*sin(2.*phase),0.,3.05,0.50,DT);

    let centre=mix(com,vec2f(0.,-0.12),ease(2.40,3.60,t));
    let hip=HIPS+vec3f(centre.x,mix(-0.11+0.12*rise,0.13+0.014*cos(2.*phase),gait)+0.65*load.x,centre.y);
    let hip_q=orient(turn.x,0.075*gait,0.);
    let chest_q=orient(turn.x-0.12*(hand[0].x-hand[1].x),
      gait*0.80-0.17*rise-recoil.x+0.20*breath,0.065*(hand[0].x-hand[1].x));
    let mid_socket=(bind_chain(0u).socket+bind_chain(1u).socket)*0.5;
    let chest_y=0.5*(scapula[0]+scapula[1])-{{ROTATE}}(chest_q,mid_socket-HIPS).y;
    let reach=0.96*gait*vec2f(sin(turn.x),cos(turn.x));
    let chest=vec3f(hip.x+reach.x,mix(hip.y-0.035*(1.-ease(2.87,3.38,t)),chest_y,gait)+0.40*load.x,
                    hip.z+reach.y-0.31*recoil.x);
    let head=chest+{{ROTATE}}(chest_q,NECK-HIPS)+gait*vec3f(-0.19*forward().x,0.75,-0.19*forward().y);
    let head_q=orient(TURN*(1.-ease(2.44,3.15,t))+0.043*gait*sin(phase),neck.x,0.075*open.x);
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
        socket.y=mix(socket.y,scapula[i],gait);
        let release=ease(select(2.93,2.59,i==1u),select(3.68,3.48,i==1u),t);
        if release>0. { holds[i]=0.; }
        let strike=select(hit_goal(t,544./96.)+hit_goal(t,612./96.),hit_goal(t,580./96.),i==1u);
        hand[i]={{SPRING}}(hand[i],strike,0.,4.65,0.51,DT);
        let ready=vec3f(s*1.63,0.86,0.48);
        let flare=vec3f(s*2.11,1.57,0.28);
        let counter=select(hit_goal(t,580./96.),hit_goal(t,544./96.)+hit_goal(t,612./96.),i==1u);
        let cock=vec3f(s*(1.80+0.22*counter),1.82+0.13*counter,1.02-0.18*counter);
        // Curled fingertips project behind the wrist at impact. Land their surfaces on the ribs.
        let hit=vec3f(s*0.45,1.45,select(1.314,1.319,i==1u));
        let punch={{ARC}}(cock,hit,vec3f(s*0.08,0.20,0.29),hand[i].x);
        let rest=mix(mix(ready,flare,roar),punch,guard);
        let wide=vec3f(s*2.62,select(2.57,2.36,i==1u),0.69);
        let action={{ARC}}(rest,wide,vec3f(s*0.31,-0.43,0.32),open.x);
        desired=mix(desired,chest+{{ROTATE}}(parent,action-HIPS),release);
        let hand_q=orient(s*mix(-1.80,-2.88,hand[i].x)*guard,-0.58-1.65*open.x,-s*0.49*open.x);
        end_rot={{SLERP}}({{MUL}}(yaw(TURN),pitch(wrist_flex[i])),{{MUL}}(parent,hand_q),release);
        pole=mix(vec3f(s*0.60,-0.02,-0.84),vec3f(s*0.90,-0.70,-0.35),release);
      }
      let l1=distance(b.hinge,b.socket); let l2=distance(b.tip,b.hinge);
      frames[i]={{IK}}(frames[i],desired-socket,{{ROTATE}}(parent,normalize(pole)),l1,l2,8.,DT,select(0.06,mix(0.06,0.004,gait),i<2u));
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
    stress={{IK}}(stress,stress_goal,vec3f(1.,sin(3.*t),0.),0.7,0.7,8.,DT,0.06);
    MotionKeys[base+29u]=vec4f(stress.upper,0.); MotionKeys[base+30u]=vec4f(stress.lower,0.);
    MotionKeys[base+31u]=vec4f(open.x,gait,ease(3.35,3.83,t)*(1.-ease(4.98,5.28,t)),roar);
  }
}
