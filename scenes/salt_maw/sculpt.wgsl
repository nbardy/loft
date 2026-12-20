{{PATH}}
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
{{NOISE}}
struct Node { pos: vec4f, uv: vec4f }
@group(1) @binding(0) var<storage,read_write> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> SandHistory:array<vec2f>;
fn arc_settings()->vec4f{return burrow_drive(0u).curve;}
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(3) var<storage,read> SandPatch:array<vec2f>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{LANDSCAPE}}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn muscle_time()->f32{return select(-12.,event_time(),stage_settings().x>.5);}
@group(1) @binding(4) var<storage,read> SpringLag:array<SpringSample>;
fn flex_settings()->vec4f{return {{FLEX}}();}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
@group(1) @binding(5) var<storage,read> Tension:array<f32>;
{{MEMBRANE}}
{{SETTLE}}
fn plant(d:Node,t:f32)->Node {
    if diving() || t<6.8 || t>10.65 || d.uv.y< -9. {return d;}
    let p=d.pos.xyz;
    let response={{FEEDING}}().x*smoothstep(-9.,-1.,d.uv.y)*smoothstep(6.8,7.44,t)*(1.-smoothstep(9.69,10.65,t));
    let gap=bed(p.xz,t)-p.y;
    let lift=.5*(gap+sqrt(gap*gap+.36))*response;
    let dist=p.xz-BITE;
    let spread=.49*dist*inverseSqrt(.21+dot(dist,dist))*min(3.,lift);
    let centre=p.xz+spread;
    let adjust=bed(centre,t)-bed(p.xz,t);
    // Ease the whole rolled sheet, including its inset enamel, against
    // the same local ground. A hard maximum would flatten its normals.
    return Node(vec4f(centre.x,p.y+lift+response*adjust,centre.y,d.pos.w),d.uv);
}
@compute @workgroup_size(64) fn sculpt(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let pose=fitted_pose(0u,muscle_time());
    if i>=209162u {return;}
    if i<150721u {
        Shell[i]=plant(rest_on_bank(animal_vertex(i,pose),pose.time),pose.time);
    } else if i<200322u {
        let j=i-150721u;
        let grid=vec2f(f32(j%257u)-128.,f32(j/257u)-96.);
        let country={{COUNTRY}}();
        let ground=desert_position(grid,country);
        let change=displacement(ground,event_time());
        let y=scenic_height(ground,sand_base(ground),country)+change.x;
        Shell[i]=Node(vec4f(ground.x,y,ground.y,3),vec4f(ground,change));
    } else {
        Shell[i]=intake(i-200322u);
    }
}

// Eight dense streams. The feeder cross section is Q / speed, split across
// the circumference. Advect the pulse along each path before closing it.
fn intake(index:u32)->Node {
    let branch=index/1105u;
    let u=f32((index/17u)%65u)/64.;
    let phi=6.2831853*f32(index%17u)/16.;
    let t=event_time();
    let time_in=t-.85*u;
    let age=saturate((time_in-7.03)/2.68);
    let flux=780.*6.*age*(1.-age)/2.68;
    let ar=arc_settings();
    let throat=burrow_frame(ar.x-1.7);
    let turn=f32(branch)*.78539816+.25*sin(f32(branch)*7.)+.093*sin(2.*time_in+f32(branch));
    let axis=vec2f(cos(turn),sin(turn));
    let root=BITE+axis*(9.+2.1*sin(f32(branch)*1.6));
    let base=vec3f(root.x,bed(root,t)-.38,root.y);
    let target_p=throat.p+1.9*(throat.across*(-axis.x)+throat.front*axis.y);
    let bend=vec3f(BITE.x+axis.x*4.6,1.0+1.4*rnd(branch+41u),BITE.y+axis.y*4.6);
    let p0=mix(base,bend,u);
    let p1=mix(bend,target_p,u);
    let path=mix(p0,p1,u);
    let velocity=2.*(p1-p0)/.85;
    let side=normalize(cross(velocity,vec3f(-axis.y,0,axis.x)));
    let cross_section=side*cos(phi)+normalize(cross(side,velocity))*sin(phi);
    // Loose material now carries most of the impression of mass. Pair
    // opposite branches so that their weights sum to two at emission.
    let share=1.+.75*sin(4.6*time_in+.78539816*f32(branch));
    let radius=sqrt(.19*flux*share/(8.*3.141593*max(length(velocity),6.)));
    let shape=1.+.28*sin(3.*phi+13.*u+f32(branch))+.21*sin(5.*phi+21.*time_in)+.17*sin(17.*time_in+f32(branch));
    let p=path+cross_section*radius*shape;
    return Node(vec4f(p,4.),vec4f(phi,u,f32(branch),flux));
}
