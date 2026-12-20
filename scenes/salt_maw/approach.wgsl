// All three stops are cut from the same rolled chart used by the sculpt.
// The positive part of the chart rides the straight terminal tangent.
// Test it in that local frame before making the arc of the neck.
struct BurrowFrame { p:vec3f, across:vec3f, front:vec3f, axis:vec3f }
struct BurrowDrive { curve:vec4f, base:vec4f, twist:vec4f }
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowPlan:array<BurrowDrive>;
@group(1) @binding(1) var<storage,read> SandHistory:array<vec2f>;
fn burrow_pose(q:f32,index:u32)->BurrowFrame {
    return BurrowFrame(vec3f(0,q,0),vec3f(1,0,0),vec3f(0,0,1),vec3f(0,1,0));
}
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn follow_tip(q:f32,s:f32,edge:f32,open:f32,axis:vec3f,t:f32)->vec3f{return vec3f(0);}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{SCORE}}
{{RUGAE}}
{{OVALIZE}}
{{ANATOMY}}
{{SAMPLE}}
{{NOISE}}
{{DEPOSIT}}

struct Seat {
    curve:vec4f, yaw:f32,
    across:vec3f, axis:vec3f, front:vec3f
}
// Solve the chord including the horizontal offset of the working tip.
// Three angular limits keep the approach on the near circular branch.
fn seat(n:vec3f,h:f32,stroke:f32,twist:f32)->Seat {
    let u=cos(twist);
    let v=sin(twist);
    let across=u*n.x-v*n.z;
    let front=v*n.x+u*n.z;
    let pitch=clamp(-asin(clamp(front,-1.,1.)),-.736,.736);
    let beta=-.5*TAU+clamp(atan2(across,-n.y),-.059,.413);
    let axis=vec3f(sin(beta),cos(beta)*cos(pitch),cos(beta)*sin(pitch));
    let side=vec3f(cos(beta),-sin(beta)*cos(pitch),-sin(beta)*sin(pitch));
    let face=vec3f(0,-sin(pitch),cos(pitch));
    let vertical=h/cos(pitch);
    let z=vertical*sin(pitch)+axis.z*stroke;
    let x=-sqrt(max(1.,dot(BITE,BITE)-z*z));
    let dx=x-stroke*axis.x;
    let mid=atan2(dx,vertical);
    let half_turn=mid-beta;
    let distance_m=length(vec2f(dx,vertical))*half_turn/max(.001,sin(half_turn));
    let yaw=atan2(BITE.x,BITE.y)-atan2(x,z);
    let curve=vec4f(distance_m,2.*mid-beta,beta,pitch);
    return Seat(curve,yaw,u*side+v*face,axis,u*face-v*side);
}
var<workgroup> rim:array<vec4f,240>;
var<workgroup> bearing:vec4f;
var<workgroup> plant:f32;
fn support_at(j:u32)->vec4f {
    return rim[j]+rim[j+1u]+rim[j+2u]+rim[j+3u]+rim[j+4u];
}
@compute @workgroup_size(240) fn lower(@builtin(local_invocation_index) i:u32,
                                         @builtin(workgroup_id) group:vec3u){
    let id=group.x;
    let t=select((f32(id)-1.)/24.,frame.eye.w,id==0u);
    let arc={{ARC}}(t);
    let control={{STANCE}}();
    let base={{BASE}}(t);
    var jaw=valve_at(t);
    let origin=vec4f(0,base.y,base.x,0);
    if i==0u {
        let feed=stage_settings().x>.5 && !diving();
        plant=select(0.,control.x*(smoothstep(5.11,7.29,t)-smoothstep(9.66,11.64,t)),feed);
    }
    let engagement=workgroupUniformLoad(&plant);
    if engagement<=0. {
        if i==0u {BurrowPlan[id]=BurrowDrive(arc,origin,vec4f(0,0,0,jaw.y));}
        return;
    }
    let roll=control.z;
    let stroke_m=min(jaw.y,7.4);
    let length_m=1.7+stroke_m;
    let distance_m=mix(jaw.y,stroke_m,engagement);
    jaw.y=stroke_m;
    // The quadrature turns with the chart. Picking the nearest angular
    // vertex in world space introduces a sharp change of support at a seam.
    let a=jaw.z/TAU+(f32(i)-39.5)/240.;
    let p=mantle(a,408.,Pose(vec4f(0),jaw,t,0u)).pos.xyz;
    var plane=vec4f(0,-1,0,length_m);
    for(var pass_id=0u;pass_id<5u;pass_id++){
        let s=seat(plane.xyz,plane.w,length_m,roll);
        let n=vec3f(s.across.y,s.axis.y,s.front.y);
        let d=s.across*p.x+s.axis*(p.y-length_m)+s.front*p.z;
        let r=vec2f(cos(s.yaw),sin(s.yaw));
        let xz=BITE+vec2f(dot(r,d.xz),dot(vec2f(-r.y,r.x),d.xz));
        // SandHistory precedes any launch. A load computed from the
        // final, already displaced bank would feed its own response back.
        let h=sand_base(xz)+sand_profile(1u,length(xz-BITE),t).x;
        let pinch=h-dot(n,p);
        let w=exp2(clamp(5.7*(pinch-7.),-96.,74.));
        rim[i]=w*vec4f(p.x,p.y-h/n.y,p.z,1.);
        workgroupBarrier();
        for(var stride=40u;stride>=5u;stride>>=1u){
            if i%80u<stride {rim[i]+=rim[i+stride];}
            workgroupBarrier();
        }
        if i==0u {
            let a0=support_at(0u);
            let a1=support_at(80u);
            let a2=support_at(160u);
            let anchor=a0.xyz/a0.w;
            let c=cross(a1.xyz/a1.w-anchor,a2.xyz/a2.w-anchor);
            let raw=select(-c,c,c.y<0.);
            let normal=normalize(vec3f(raw.x,min(-.08,raw.y),raw.z));
            let depth=7.+log2(a0.w+a1.w+a2.w)/5.7-.55-control.y;
            bearing=vec4f(normalize(mix(plane.xyz,normal,.842)),depth);
        }
        workgroupBarrier();
        plane=bearing;
        workgroupBarrier();
    }
    if i==0u {
        let s=seat(plane.xyz,plane.w,length_m,roll);
        let curve=mix(arc,s.curve,engagement);
        let entry=vec4f(origin.xyz,engagement*s.yaw);
        BurrowPlan[id]=BurrowDrive(curve,entry,vec4f(roll*engagement,engagement,length_m,distance_m));
    }
}
