{{STORAGE}}
{{RIG}}
@group(1) @binding(0) var<storage,read> MotionKeys: array<vec4f>;
@group(1) @binding(1) var<storage,read> CurrentAudio: array<vec4f>;
@group(1) @binding(2) var<storage,read_write> ActingParts: array<ActingPart>;

@compute @workgroup_size(64)
fn pose_parts(@builtin(global_invocation_id) thread: vec3u) {
  let id = thread.x;
  if id >= PARTS { return; }
  let k = u32(clamp(round(frame.eye.w*HZ),0.,f32(LAST))) * WORDS;
  var part: ActingPart;
  if id < SLABS {
    let bind = {{LAYOUT}}(id,0u).xyz;
    var anchor = HIPS;
    var at = MotionKeys[k+2u].xyz;
    var rot = MotionKeys[k+3u];
    if id==0u { at=MotionKeys[k].xyz; rot=MotionKeys[k+1u]; }
    // The long lumbar plate bridges the advancing rib cage and low pelvis.
    if id==1u { at=mix(at,MotionKeys[k].xyz,0.44*MotionKeys[k+31u].y); }
    if id>=15u {
      let right = id>=40u;
      let i = select(id,id-25u,right);
      let hind = i>=33u;
      let limb = u32(right)+select(0u,2u,hind);
      let b = bind_chain(limb);
      let j = k+8u+limb*5u;
      let socket=MotionKeys[j].xyz; let mid=MotionKeys[j+1u].xyz; let tip=MotionKeys[j+2u].xyz;
      let parent=MotionKeys[k+select(3u,1u,hind)];
      if i<17u { anchor=b.socket; at=socket; rot=parent; }
      else if (i>=21u && i<33u) || i>=36u { anchor=b.tip; at=tip; rot=MotionKeys[j+4u]; }
      else {
        let upper=i<19u || (i>=33u && i<35u);
        anchor=select(b.hinge,b.socket,upper); at=select(mid,socket,upper);
        // The projecting patella rides up the thigh, clearing the dais at deepest compression.
        if i==34u { at+=0.15*normalize(socket-mid); }
        let a={{ROTATE}}(parent,normalize(select(b.tip-b.hinge,b.hinge-b.socket,upper)));
        let d=normalize(select(tip-mid,mid-socket,upper));
        rot={{MUL}}(normalize(vec4f(cross(a,d),1.+dot(a,d))),parent);
      }
    }
    if (id>=23u && id<=32u) || (id>=48u && id<=57u) {
      // Rotate both phalanges about the same knuckle so the finger stays articulated.
      let right=id>=48u;
      let digit=(id-select(23u,48u,right))/2u;
      let proximal=id-(id-select(23u,48u,right))%2u;
      let pivot={{LAYOUT}}(proximal,0u).xyz-vec3f(0.,-0.025,0.12);
      let spread=array(0.43,0.14,-0.15,-0.46,0.53)[digit]*select(1.,-1.,right)*MotionKeys[k+31u].x;
      at+= {{ROTATE}}(rot,pivot-anchor); anchor=pivot;
      rot={{MUL}}(rot,yaw(spread));
    }
    let axis = {{LAYOUT}}(id,1u).xyz;
    let sizes = {{LAYOUT}}(id,2u);
    let uy = normalize(axis);
    let uz = normalize(cross(vec3f(1,0,0),uy));
    let ux = cross(uy,uz);
    part.rotation = rot;
    let center = at+{{ROTATE}}(rot,bind-anchor);
    let radius = 1.20 * max(sizes.x,max(sizes.y,sizes.z));
    part.center_radius = vec4f(center,radius);
    part.controls = vec4f(sizes.w,0.13 * min(sizes.x,min(sizes.y,sizes.z)),0.,0.);
    let a = {{ROTATE}}(part.rotation,ux) / sizes.x;
    let b = {{ROTATE}}(part.rotation,uy) / sizes.y;
    let c = {{ROTATE}}(part.rotation,uz) / sizes.z;
    for (var i = 0u; i < 11u; i++) {
      part.planes[i] = {{SUPPORT}}(a,b,c,i);
    }
  } else {
    part.rotation=MotionKeys[k+5u];
    let face=MotionKeys[k+6u];
    let bind=select({{EMBER_CENTER}}(min(1u,id-EYES)),SKULL,id==HEAD);
    let center=MotionKeys[k+4u].xyz+{{ROTATE}}(part.rotation,bind-NECK);
    part.center_radius=vec4f(center,select(0.135,1.04,id==HEAD));
    part.controls=vec4f(select(0.29,0.76,id==HEAD),face.y,face.x,face.z);
    let audio_row=CurrentAudio[0];
    let score=MotionKeys[k+31u];
    part.planes[0]=vec4f(score.z*(0.62+0.38*audio_row.x),
                         score.z*score.w*(0.60+0.40*audio_row.y),score.z,score.x);
  }
  ActingParts[id] = part;
}
