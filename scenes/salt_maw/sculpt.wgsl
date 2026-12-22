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
@group(1) @binding(6) var<storage,read> LateBed:array<vec2f>;
{{AFTER}}
{{SCARP}}
{{PLANT}}
{{FANGS}}
@compute @workgroup_size(64) fn sculpt(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let pose=fitted_pose(0u,muscle_time());
    if i>=209162u {return;}
    if i<150721u {
        Shell[i]=plant(rest_on_bank(cast_vertex(i,pose),pose.time),pose.time);
    } else if i<200322u {
        let j=i-150721u;
        let grid=vec2f(f32(j%257u)-128.,f32(j/257u)-96.);
        let country={{COUNTRY}}();
        let ground=desert_position(grid,country);
        var change=displacement(ground,event_time())+overburden(ground);
        var plane=sand_base(ground);
        if leaping() {
            change=sand_patch_sample(ground,event_time()*.5,patch_domain())*bed_mix();
            plane=face_level(ground,{{CLIFF}}().x,plane);
            if stage_settings().x>6.5 {
                // Keep the mesh at the bed. Detached sand belongs to Flights.
                let m=arc_settings().w;
                let r=length((ground-vec2f(-24.,0.))*vec2f(.82,1.));
                let reach={{ROOF}}();
                if reach>0. {
                    let d=ground-vec2f(-27.,0.);
                    let n=grain3(vec3f(.26*ground,13.));
                    let chips=grain3(vec3f(.89*ground,4.));
                    let distance_m=length(d*vec2f(.91,1.))+2.7*(n-.5)+.8*(chips-.5);
                    let az=d/max(.05,length(d));
                    let block=grain3(vec3f(5.6*az,.29*distance_m));
                    let fissure=smoothstep(.025,.39,abs(block-.44));
                    // Match the depth band loaded by the rising skin.
                    // A compressed cap heaves, then fails outwards.
                    let travel=m+14.+.54*reach-1.14*distance_m+5.*(block-.5);
                    let area=1.-smoothstep(10.,19.,distance_m);
                    let lift=smoothstep(-12.,-2.,travel)*(1.-smoothstep(-2.,10.,travel));
                    let breakaway=smoothstep(-3.,7.,travel)*(1.-smoothstep(17.,36.,travel));
                    let lip=exp(-.063*sqr(distance_m-12.));
                    let hit=clamp(-change.x,0.,2.);
                    let slump=smoothstep(-6.,6.,m)*(1.-smoothstep(20.,138.,m));
                    let sag=(1.-smoothstep(7.,13.,distance_m))*slump;
                    if {{AIR_MODE}}()>.5 {
                        // A broad shearing shelf gives way as a unit.
                        // Keep the moving contact and the collapse on the
                        // same clock without an array of radial peaks.
                        let ramp=m+14.+.54*reach-1.06*distance_m+.31*d.y+2.3*(n-.5);
                        let shelf=smoothstep(-13.,-3.,ramp)*(1.-smoothstep(-3.,12.,ramp));
                        let fringe=smoothstep(-5.,5.,ramp)*(1.-smoothstep(10.,34.,ramp));
                        let heave=area*shelf*(3.25+1.42*n+.31*hit);
                        let rim=exp(-.034*sqr(distance_m-11.))*(1.1+1.28*block)*fringe;
                        plane+=min(1.,reach*.14)*(heave+rim-sag*(2.95+.69*n));
                    }else{
                        plane+=min(1.,reach*.14)*(area*lift*(2.45+2.05*fissure+.68*hit)
                            +lip*breakaway*(1.55+2.18*block)-sag*(2.85+1.45*n));
                    }
                    change.x=4.*tanh(change.x/4.);
                }else{
                    plane+=1.15*smoothstep(-22.,-13.,m)*(1.-smoothstep(-13.,-3.,m))*exp(-.012*r*r);
                    change.x=2.2*tanh(change.x/2.2);
                }
            }else if stage_settings().x>5.5 {
                // Lift a plug before the lip breaks free. The rim slumps
                // down both flanks while the centre opens for the jaw.
                let m=arc_settings().w;
                let delta=ground-vec2f(-24.+.49*clamp(m,-11.,8.),0.);
                let r=length(delta*vec2f(.83,1.));
                let rise=smoothstep(-25.,-4.,m);
                let release=smoothstep(-6.,9.,m);
                let skirt=exp(-.041*sqr(r-8.-.19*max(0.,m)));
                let rough=.75+.35*grain3(vec3f(.24*ground,.035*m));
                plane+=rise*rough*(10.6*exp(-.007*r*r)*(1.-release)
                    +4.2*skirt*(1.-smoothstep(1.,20.,m)));
            }
        }
        let y=scenic_height(ground,plane,country)+change.x;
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
    let throat=approach_frame(ar.x-1.7,0u);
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
